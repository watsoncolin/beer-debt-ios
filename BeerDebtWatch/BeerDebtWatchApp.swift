import SwiftUI

@main
struct BeerDebtWatchApp: App {
    @State private var store = WatchStore.shared

    var body: some Scene {
        WindowGroup {
            WatchHomeView()
                .environment(store)
                .tint(Theme.gold)
        }
    }
}
