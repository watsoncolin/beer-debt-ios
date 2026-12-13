import SwiftUI

@main
struct BeerDebtApp: App {
    @State private var store: LedgerStore
    @State private var sync: HealthSync
    /// Held for the app's lifetime; it hooks itself onto the store.
    private let watch: WatchBridge

    init() {
        // First, so a ledger that fails to load is reported.
        Telemetry.configure()
        let store = LedgerStore()
        let sync = HealthSync(store: store, health: HealthKitService())
        _store = State(initialValue: store)
        _sync = State(initialValue: sync)
        // Before the first sync, so the watch hears about every change. Also
        // what a background launch to deliver a beer from the watch needs.
        watch = WatchBridge(store: store)
        // Runs on background launches too (HealthKit background delivery),
        // which is what keeps a closed app able to pay the tab and notify.
        sync.startBackgroundObserving()
        Theme.applyAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(sync)
        }
    }
}
