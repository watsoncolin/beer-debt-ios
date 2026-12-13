import Foundation
import WatchConnectivity

/// The phone's end of the Apple Watch link (spec §30). Sends the books to the
/// watch whenever `LedgerStore` refreshes the widgets, and applies the beers
/// the watch logs.
///
/// Created in `BeerDebtApp.init`, like `HealthSync`, so a background launch
/// to deliver a beer from the watch finds the session already delegated.
@MainActor
final class WatchBridge: NSObject {
    private let store: LedgerStore
    private let session: WCSession?
    private let defaults: UserDefaults
    /// The last snapshot handed to WatchConnectivity, minus its timestamp, so
    /// an unchanged ledger isn't re-sent on every app activation.
    private var lastSent: WatchSnapshot?

    static let handledKey = "watchHandledOpIDs"
    /// `@AppStorage` key `RootView` sets when onboarding finishes.
    static let setUpKey = "onboardingComplete"

    /// - Parameter connect: false in tests, which exercise `receive` without
    ///   a real session.
    init(store: LedgerStore, defaults: UserDefaults = .standard, connect: Bool = true) {
        self.store = store
        self.defaults = defaults
        session = connect && WCSession.isSupported() ? WCSession.default : nil
        super.init()
        store.onRefresh = { [weak self] ledger in self?.send(ledger) }
        session?.delegate = self
        session?.activate()
    }

    /// Op ids already applied and on disk, newest last.
    private(set) var handledOpIDs: [UUID] {
        get { (defaults.stringArray(forKey: Self.handledKey) ?? []).compactMap(UUID.init(uuidString:)) }
        set { defaults.set(newValue.suffix(WatchSnapshot.handledLimit).map(\.uuidString), forKey: Self.handledKey) }
    }

    /// Sends the books to the watch, if there is one with the app on it.
    func send(_ ledger: Ledger? = nil) {
        guard let session, session.activationState == .activated,
              session.isPaired, session.isWatchAppInstalled else { return }
        var snapshot = WatchSnapshot(
            ledger: ledger ?? store.ledger,
            isSetUp: defaults.bool(forKey: Self.setUpKey),
            handledOpIDs: handledOpIDs,
            sentAt: .distantPast
        )
        guard snapshot != lastSent else { return }
        let unstamped = snapshot
        snapshot.sentAt = .now
        do {
            let data = try WatchLink.encode(snapshot)
            if data.count <= WatchLink.contextByteLimit {
                try session.updateApplicationContext([WatchLink.snapshotKey: data])
            } else {
                // A long-lived ledger. Only the newest file matters.
                session.outstandingFileTransfers.forEach { $0.cancel() }
                let url = FileManager.default.temporaryDirectory
                    .appendingPathComponent("watch-snapshot-\(UUID().uuidString).lzfse")
                try data.write(to: url, options: .atomic)
                session.transferFile(url, metadata: [WatchLink.snapshotKey: true])
            }
            lastSent = unstamped
        } catch {
            // Not reported: the next change or activation sends it again, and
            // a watch out of reach is the common reason this throws.
        }
    }

    /// Applies ops from the watch, in the order given, and records them as
    /// handled. An op the store declines (a duplicate, a beer written off by
    /// a Fresh Start) is handled too: the watch only needs to know it can
    /// stop showing it.
    ///
    /// An op already handled is skipped. The same op can arrive twice, once
    /// in a live message and once in a queued transfer, and a stale copy of a
    /// beer must not come back after its undo.
    ///
    /// Recorded only once the books are on disk. The watch's queued op is the
    /// only other copy of that beer, and the watch drops it when it sees the
    /// id here.
    func receive(_ ops: [WatchOp]) {
        let handled = Set(handledOpIDs)
        let fresh = ops.filter { !handled.contains($0.id) }
        guard !fresh.isEmpty else { return send() }
        for op in fresh { store.apply(op) }
        guard store.persist() else { return }
        handledOpIDs += fresh.map(\.id)
        send()
    }

    /// Decodes and applies a payload from either route, on the main actor and
    /// before returning: a delivery can be a background launch, and the
    /// system may suspend the app as soon as the callback returns.
    nonisolated fileprivate func receive(payload: [Data]) {
        let ops = payload.compactMap { try? WatchLink.decodeOp($0) }
        guard !ops.isEmpty else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated { self.receive(ops) }
        } else {
            DispatchQueue.main.sync {
                MainActor.assumeIsolated { self.receive(ops) }
            }
        }
    }
}

extension WatchBridge: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        Task { @MainActor in self.send() }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    /// Switching to another watch: activate again for the new one.
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
        Task { @MainActor in self.lastSent = nil }
    }

    /// Paired, installed, or the app newly added to a watch: it has nothing yet.
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.lastSent = nil
            self.send()
        }
    }

    /// The queued route: one op per transfer.
    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let data = userInfo[WatchLink.opKey] as? Data else { return }
        receive(payload: [data])
    }

    /// The live route: everything the watch still has pending, in order.
    nonisolated func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        receive(payload: message[WatchLink.opsKey] as? [Data] ?? [])
        replyHandler([:])
    }
}
