import AppIntents

/// "Log a beer" from Siri, the Action button, or the Smart Stack (spec §30).
/// Runs in the watch app's process, against the same mirror as the button.
struct LogBeerIntent: AppIntent {
    static let title: LocalizedStringResource = "Log a Beer"
    static let description = IntentDescription("Adds a beer to your tab.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = WatchStore.shared
        guard store.isSetUp else {
            return .result(dialog: "Finish setting up Beer Debt on your iPhone first.")
        }
        let op = store.logBeer()
        guard let ledger = store.ledger,
              let statement = BalanceEngine.report(for: ledger, at: .now).statement(for: op.beerID) else {
            return .result(dialog: "Beer added.")
        }
        if statement.settledByCredit { return .result(dialog: "Beer added. Covered by your credit.") }
        let units = Units(payment: ledger.payment)
        return .result(dialog: "Beer added. That's +\(units.amount(statement.principalMiles)).")
    }
}

struct BeerDebtShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: LogBeerIntent(),
            phrases: [
                "Log a beer in \(.applicationName)",
                "Add a beer to \(.applicationName)",
            ],
            shortTitle: "Log a Beer",
            systemImageName: "mug.fill"
        )
    }
}
