#if DEBUG
import Foundation

/// `-debugWatch debt|credit|even|setup|beerAdded` as a launch argument seeds
/// the mirror with demo books, so the watch can be screenshotted without a
/// paired phone. The complications read the seeded mirror too. Nothing logged
/// against demo books reaches the phone.
///
/// `-debugWatch logBeer` seeds nothing: it presses + Beer against the real
/// books, for testing the link on paired simulators, which can't be tapped
/// from the command line.
@MainActor
enum WatchDebug {
    static var mode: String? { UserDefaults.standard.string(forKey: "debugWatch") }

    /// Seeds the store; returns a beer to show as just logged, for `beerAdded`.
    static func apply(to store: WatchStore, now: Date = .now) -> WatchOp? {
        guard let mode else { return nil }
        if mode == "logBeer" { return store.logBeer(at: now) }
        let day = 86_400.0
        var ledger = Ledger(openedAt: now.addingTimeInterval(-12 * day).flooredToSecond)
        func beer(_ ago: TimeInterval) -> BeerEntry {
            let at = now.addingTimeInterval(-ago).flooredToSecond
            return BeerEntry(createdAt: at, recordedAt: at)
        }
        func run(_ ago: TimeInterval, miles: Double) -> RunEntry {
            RunEntry(healthKitWorkoutID: UUID(), startedAt: now.addingTimeInterval(-ago - 1_800),
                     endedAt: now.addingTimeInterval(-ago), distanceMeters: miles * RunEntry.metersPerMile,
                     importedAt: now, sourceName: "Apple Watch")
        }
        switch mode {
        case "credit":
            ledger.beers = [beer(6 * day)]
            ledger.runs = [run(2 * day, miles: 3.2), run(1 * day, miles: 1.1), run(3_600, miles: 1.4)]
        case "even":
            break
        default:
            ledger.beers = [beer(5 * day), beer(3 * day), beer(2 * day + 3_600), beer(2 * day), beer(6 * 3_600)]
            ledger.runs = [run(4 * day, miles: 1.2), run(1 * day, miles: 1.0)]
        }
        store.seed(ledger, isSetUp: mode != "setup")
        return mode == "beerAdded" ? store.logBeer(at: now) : nil
    }
}
#endif
