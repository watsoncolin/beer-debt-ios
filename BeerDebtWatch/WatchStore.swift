import Foundation
import Observation
import WatchConnectivity
import WidgetKit

/// The watch's end of the link (spec §30): holds the mirror of the phone's
/// books, logs beers into it, and sends them to the phone.
///
/// One instance per process, because `LogBeerIntent` runs without the app's
/// view hierarchy and must reach the same mirror and session.
@MainActor
@Observable
final class WatchStore: NSObject {
    static let shared = WatchStore()

    private(set) var mirror: WatchMirror
    @ObservationIgnored private let session: WCSession?
    #if DEBUG
    /// Demo books: nothing logged against them reaches the real phone, and
    /// nothing from the phone replaces them until the next launch.
    @ObservationIgnored private var isSeeded = false
    #endif

    override private init() {
        var mirror = WatchMirror.load() ?? WatchMirror()
        // Demo books from a DEBUG `-debugWatch` launch (the only snapshot
        // ever dated `.distantPast`). Their pending beers are demo beers too
        // and must never reach the phone; the real books arrive on activation.
        if mirror.snapshot?.sentAt == .distantPast { mirror = WatchMirror() }
        self.mirror = mirror
        session = WCSession.isSupported() ? WCSession.default : nil
        super.init()
        session?.delegate = self
        session?.activate()
    }

    /// The books as the wrist shows them, or nil before the phone has sent any.
    var ledger: Ledger? { mirror.ledger }
    var isSetUp: Bool { mirror.isSetUp }
    var isSyncing: Bool { mirror.isSyncing }

    /// Logs a beer now. Returns the op, so the caller can take it back.
    @discardableResult
    func logBeer(at date: Date = .now) -> WatchOp {
        let op = mirror.logBeer(at: date)
        save()
        deliver()
        return op
    }

    /// Takes back a beer logged here.
    func undo(_ logged: WatchOp) {
        _ = mirror.removeBeer(id: logged.beerID, at: .now)
        save()
        deliver()
    }

    // MARK: Phone

    /// Gets every op the phone hasn't confirmed on its way there.
    ///
    /// With the phone reachable, all of them go in one live message, oldest
    /// first, so a beer and its undo arrive in order whichever route earlier
    /// copies took. Otherwise each goes as a queued `transferUserInfo`, which
    /// survives the phone being out of reach and delivers in order; an op a
    /// transfer is already carrying isn't queued twice. If the message fails
    /// the queue takes over. The phone skips ops it has already handled, so
    /// a copy arriving by both routes lands once.
    ///
    /// Called on every new op, on activation (catching ops logged before the
    /// session was ready, or that reached a phone that couldn't write), and
    /// whenever the phone becomes reachable.
    private func deliver() {
        #if DEBUG
        if isSeeded { return }
        #endif
        guard let session, session.activationState == .activated, !mirror.pending.isEmpty else { return }
        let ops = mirror.pending
        guard session.isReachable else { return queue(ops) }
        let payload = ops.compactMap { try? WatchLink.encode($0) }
        session.sendMessage([WatchLink.opsKey: payload], replyHandler: { _ in }) { _ in
            Task { @MainActor in self.queue(ops) }
        }
    }

    private func queue(_ ops: [WatchOp]) {
        guard let session, session.activationState == .activated else { return }
        let inFlight = Set(session.outstandingUserInfoTransfers.compactMap { transfer in
            (transfer.userInfo[WatchLink.opKey] as? Data).flatMap { try? WatchLink.decodeOp($0).id }
        })
        for op in ops where !inFlight.contains(op.id) {
            guard let data = try? WatchLink.encode(op) else { continue }
            session.transferUserInfo([WatchLink.opKey: data])
        }
    }

    fileprivate func receive(_ snapshot: WatchSnapshot) {
        #if DEBUG
        if isSeeded { return }
        #endif
        guard mirror.receive(snapshot) else { return }
        save()
    }

    fileprivate func activated() {
        if let data = session?.receivedApplicationContext[WatchLink.snapshotKey] as? Data,
           let snapshot = try? WatchLink.decodeSnapshot(data) {
            receive(snapshot)
        }
        deliver()
    }

    #if DEBUG
    /// Screenshots and manual testing without a paired phone: shows these
    /// books as if the phone had sent them.
    /// Dated `.distantPast`, which marks them as demo books: the next launch
    /// discards them along with anything logged against them.
    func seed(_ ledger: Ledger, isSetUp: Bool = true) {
        isSeeded = true
        mirror = WatchMirror(snapshot: WatchSnapshot(ledger: ledger, isSetUp: isSetUp, handledOpIDs: [], sentAt: .distantPast))
        save()
    }
    #endif

    // MARK: Disk

    /// Written whole to the App Group container, where the complications
    /// read it, then they are asked to reload. A failed write costs the
    /// complications freshness, not data: the phone keeps the books.
    private func save() {
        try? mirror.write()
        WidgetCenter.shared.reloadAllTimelines()
    }
}

extension WatchStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        guard state == .activated else { return }
        Task { @MainActor in self.activated() }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        guard let data = context[WatchLink.snapshotKey] as? Data,
              let snapshot = try? WatchLink.decodeSnapshot(data) else { return }
        Task { @MainActor in self.receive(snapshot) }
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) {
        guard session.isReachable else { return }
        Task { @MainActor in self.deliver() }
    }

    /// A ledger too large for the application context. The file is deleted
    /// when this returns, so it is read here.
    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard file.metadata?[WatchLink.snapshotKey] != nil,
              let data = try? Data(contentsOf: file.fileURL),
              let snapshot = try? WatchLink.decodeSnapshot(data) else { return }
        Task { @MainActor in self.receive(snapshot) }
    }
}
