import Foundation
import Testing
@testable import BeerDebt

/// The iPhone ↔ Apple Watch contract (spec §30): the watch's mirror, the
/// wire format, and how the phone's books take the watch's ops.
@MainActor
struct WatchLinkTests {
    private func tempDir() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("beerdebt-watch-tests-\(UUID().uuidString)", isDirectory: true)
    }

    private func snapshot(_ ledger: Ledger, handled: [UUID] = [], sentAt: Date = t0, isSetUp: Bool = true) -> WatchSnapshot {
        WatchSnapshot(ledger: ledger, isSetUp: isSetUp, handledOpIDs: handled, sentAt: sentAt)
    }

    // MARK: Mirror

    @Test func mirrorHasNoBooksUntilThePhoneSendsSome() {
        var mirror = WatchMirror()
        #expect(mirror.ledger == nil)
        #expect(!mirror.isSetUp)
        _ = mirror.logBeer(at: at(hour))
        #expect(mirror.ledger == nil)
    }

    @Test func aBeerLoggedOnTheWatchShowsBeforeThePhoneConfirmsIt() {
        var mirror = WatchMirror(snapshot: snapshot(ledger()))
        let op = mirror.logBeer(at: at(hour))
        #expect(mirror.isSyncing)
        #expect(mirror.ledger?.beers.map(\.id) == [op.beerID])
        #expect(mirror.ledger?.beers.first?.createdAt == at(hour))
        // Same number the phone will show once it lands there.
        let onPhone = ledger(beers: [BeerEntry(id: op.beerID, createdAt: at(hour), recordedAt: at(hour))])
        #expect(BalanceEngine.report(for: mirror.ledger!, at: at(2 * day))
            == BalanceEngine.report(for: onPhone, at: at(2 * day)))
    }

    @Test func aHandledOpStopsBeingPendingAndTheBeerStays() {
        var mirror = WatchMirror(snapshot: snapshot(ledger()))
        let op = mirror.logBeer(at: at(hour))
        let phone = ledger(beers: [BeerEntry(id: op.beerID, createdAt: at(hour), recordedAt: at(hour))])
        let changed = mirror.receive(snapshot(phone, handled: [op.id], sentAt: at(hour + 5)))
        #expect(changed)
        #expect(!mirror.isSyncing)
        #expect(mirror.ledger?.beers.count == 1)
    }

    @Test func anUnhandledOpSurvivesASnapshotThatPredatesIt() {
        var mirror = WatchMirror(snapshot: snapshot(ledger()))
        let op = mirror.logBeer(at: at(hour))
        // The phone sent this before the beer reached it.
        mirror.receive(snapshot(ledger(beers: [beer(at(10))]), sentAt: at(hour + 1)))
        #expect(mirror.pending.map(\.id) == [op.id])
        #expect(mirror.ledger?.beers.count == 2)
    }

    @Test func anOlderSnapshotNeverReplacesANewerOne() {
        var mirror = WatchMirror(snapshot: snapshot(ledger(beers: [beer(at(10)), beer(at(20))]), sentAt: at(day)))
        let changed = mirror.receive(snapshot(ledger(), sentAt: at(hour)))
        #expect(!changed)
        #expect(mirror.ledger?.beers.count == 2)
    }

    @Test func undoTakesTheBeerOffTheWristAtOnce() {
        var mirror = WatchMirror(snapshot: snapshot(ledger()))
        let add = mirror.logBeer(at: at(hour))
        let remove = mirror.removeBeer(id: add.beerID, at: at(hour + 3))
        #expect(remove.kind == .removeBeer)
        #expect(mirror.pending.map(\.id) == [add.id, remove.id])
        #expect(mirror.ledger?.beers.isEmpty == true)
    }

    @Test func undoAlsoCoversABeerThePhoneAlreadyHas() {
        var mirror = WatchMirror(snapshot: snapshot(ledger()))
        let add = mirror.logBeer(at: at(hour))
        let phone = ledger(beers: [BeerEntry(id: add.beerID, createdAt: at(hour), recordedAt: at(hour))])
        mirror.receive(snapshot(phone, handled: [add.id], sentAt: at(hour + 1)))
        _ = mirror.removeBeer(id: add.beerID, at: at(hour + 3))
        #expect(mirror.ledger?.beers.isEmpty == true)
    }

    @Test func aBeerFromBeforeAFreshStartNeverShowsOnTheNewBooks() {
        var mirror = WatchMirror(snapshot: snapshot(ledger(beers: [beer(at(10))])))
        _ = mirror.logBeer(at: at(hour))
        // Bankruptcy filed on the phone after the tap, before the beer arrived.
        mirror.receive(snapshot(ledger(openedAt: at(2 * hour)), sentAt: at(2 * hour)))
        #expect(mirror.ledger?.beers.isEmpty == true)
    }

    @Test func mirrorRoundTripsThroughItsFile() throws {
        let dir = tempDir()
        var mirror = WatchMirror(snapshot: snapshot(ledger(beers: [beer(at(10))])))
        _ = mirror.logBeer(at: at(hour))
        try mirror.write(to: dir)
        #expect(WatchMirror.load(from: dir) == mirror)
    }

    // MARK: Wire

    @Test func snapshotSurvivesTheWire() throws {
        var books = ledger(beers: (0..<50).map { beer(at(Double($0) * hour)) },
                           runs: [run(3, endedAt: at(day))])
        books.payment = PaymentBasis(mode: .calories, caloriesPerMile: 120)
        let sent = snapshot(books, handled: [UUID(), UUID()], sentAt: at(day))
        let data = try WatchLink.encode(sent)
        #expect(try WatchLink.decodeSnapshot(data) == sent)
        #expect(data.count < WatchLink.contextByteLimit)
    }

    @Test func opSurvivesTheWireInWholeSeconds() throws {
        let op = WatchOp(kind: .addBeer, beerID: UUID(), at: at(hour).addingTimeInterval(0.7))
        #expect(op.at == at(hour))
        #expect(try WatchLink.decodeOp(WatchLink.encode(op)) == op)
    }

    // MARK: Phone

    @Test func phoneAddsAWatchBeerOnceWithItsIDAndTime() {
        let store = LedgerStore(directory: tempDir(), now: t0)
        let op = WatchOp(kind: .addBeer, beerID: UUID(), at: at(hour))
        #expect(store.apply(op, now: at(2 * hour)))
        #expect(!store.apply(op, now: at(2 * hour)))
        #expect(store.ledger.beers == [BeerEntry(id: op.beerID, createdAt: at(hour), recordedAt: at(hour))])
        #expect(store.ledger.beers.first?.isBackdated == false)
    }

    @Test func phoneAppliesABeerAndItsUndoInOrder() {
        let store = LedgerStore(directory: tempDir(), now: t0)
        let id = UUID()
        store.apply(WatchOp(kind: .addBeer, beerID: id, at: at(hour)), now: at(hour))
        #expect(store.apply(WatchOp(kind: .removeBeer, beerID: id, at: at(hour + 3)), now: at(hour + 3)))
        #expect(store.ledger.beers.isEmpty)
        // Taking back a beer the books don't have changes nothing.
        #expect(!store.apply(WatchOp(kind: .removeBeer, beerID: id, at: at(hour + 4)), now: at(hour + 4)))
    }

    @Test func phoneDropsAWatchBeerWrittenOffByAFreshStart() {
        let store = LedgerStore(directory: tempDir(), now: t0)
        let op = WatchOp(kind: .addBeer, beerID: UUID(), at: at(hour))
        store.declareBankruptcy(now: at(2 * hour))
        #expect(!store.apply(op, now: at(3 * hour)))
        #expect(store.ledger.beers.isEmpty)
    }

    @Test func phoneNeverLetsTheWatchClockDateABeerInTheFuture() {
        let store = LedgerStore(directory: tempDir(), now: t0)
        store.apply(WatchOp(kind: .addBeer, beerID: UUID(), at: at(hour + 90)), now: at(hour))
        #expect(store.ledger.beers.first?.createdAt == at(hour))
    }

    private func bridge() -> (WatchBridge, LedgerStore) {
        let store = LedgerStore(directory: tempDir(), now: t0)
        let defaults = UserDefaults(suiteName: "watch-tests-\(UUID().uuidString)")!
        return (WatchBridge(store: store, defaults: defaults, connect: false), store)
    }

    @Test func bridgeAppliesAPendingListInOrderAndRemembersIt() {
        let (bridge, store) = bridge()
        let add = WatchOp(kind: .addBeer, beerID: UUID(), at: at(hour))
        let keep = WatchOp(kind: .addBeer, beerID: UUID(), at: at(hour + 60))
        let undo = WatchOp(kind: .removeBeer, beerID: add.beerID, at: at(hour + 5))
        bridge.receive([add, undo, keep])
        #expect(store.ledger.beers.map(\.id) == [keep.beerID])
        #expect(bridge.handledOpIDs == [add.id, undo.id, keep.id])
    }

    @Test func aStaleCopyOfABeerNeverComesBackAfterItsUndo() {
        let (bridge, store) = bridge()
        let add = WatchOp(kind: .addBeer, beerID: UUID(), at: at(hour))
        let undo = WatchOp(kind: .removeBeer, beerID: add.beerID, at: at(hour + 5))
        // Both went live; the queued copy of the add turns up afterwards.
        bridge.receive([add, undo])
        bridge.receive([add])
        #expect(store.ledger.beers.isEmpty)
        #expect(bridge.handledOpIDs == [add.id, undo.id])
    }

    @Test func phoneTellsTheWatchOnEveryRefresh() {
        let store = LedgerStore(directory: tempDir(), now: t0)
        var heard: [Ledger] = []
        store.onRefresh = { heard.append($0) }
        store.addBeer(at: at(hour))
        store.refreshWidgets()
        #expect(heard.count == 2)
        #expect(heard.last?.beers.count == 1)
    }
}
