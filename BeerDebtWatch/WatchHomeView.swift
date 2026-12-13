import SwiftUI

/// The tab on the wrist (spec §30): the balance, what leaving it costs, the
/// streak, and one button. Everything else stays on the phone.
struct WatchHomeView: View {
    @Environment(WatchStore.self) private var store
    @State private var logged: WatchOp?

    var body: some View {
        NavigationStack {
            // Re-render each minute so interest posts on the wrist too. Dated
            // from the clock, not the tick, as on the phone's Home.
            TimelineView(.periodic(from: .now, by: 60)) { context in
                let now = max(context.date, .now)
                if store.isSetUp, let ledger = store.ledger {
                    balance(WatchCopy(ledger: ledger, at: now))
                } else {
                    setUp
                }
            }
            .containerBackground(
                LinearGradient(colors: [Theme.forest, Theme.forestDeep], startPoint: .top, endPoint: .bottom),
                for: .navigation
            )
        }
        .sheet(item: $logged) { op in
            BeerLoggedView(op: op)
        }
        // On a new beer only, not when its sheet closes.
        .sensoryFeedback(.success, trigger: logged) { _, new in new != nil }
        #if DEBUG
        .onAppear { logged = WatchDebug.apply(to: store) }
        #endif
    }

    private func balance(_ copy: WatchCopy) -> some View {
        ScrollView {
            VStack(spacing: 3) {
                Text(copy.hero)
                    .font(.system(size: 44, weight: .black, design: .rounded))
                    .foregroundStyle(Theme.cream)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Text(copy.caption)
                    .font(copy.balance.state == .even ? .caption.weight(.bold) : .headline)
                    .tracking(copy.balance.state == .even ? 1.5 : 0)
                    .foregroundStyle(copy.color)

                if let interest = copy.interestLine {
                    Label(interest, systemImage: copy.report.streak.todayProtected ? "flame.fill" : "chart.line.uptrend.xyaxis")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(copy.report.streak.todayProtected ? Theme.gold : Theme.cream.opacity(0.75))
                }
                if let streak = copy.streakLine {
                    Label(streak, systemImage: "flame.fill")
                        .font(.footnote)
                        .foregroundStyle(Theme.gold)
                }

                Button {
                    logged = store.logBeer()
                } label: {
                    Label("Beer", systemImage: "plus")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Theme.ink)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.gold)
                .handGestureShortcut(.primaryAction)
                .padding(.top, 4)

                if store.isSyncing {
                    Text("Sending to iPhone…")
                        .font(.caption2)
                        .foregroundStyle(Theme.cream.opacity(0.55))
                }
            }
            .frame(maxWidth: .infinity)
        }
        .navigationTitle("Beer Debt")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var setUp: some View {
        VStack(spacing: 8) {
            Image(systemName: "iphone")
                .font(.title2)
                .foregroundStyle(Theme.gold)
            Text(store.ledger == nil ? "Open Beer Debt on your iPhone." : "Finish setting up on your iPhone.")
                .font(.headline)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.cream)
            Text("Your tab shows up here once the books are open.")
                .font(.footnote)
                .multilineTextAlignment(.center)
                .foregroundStyle(Theme.cream.opacity(0.65))
        }
        .padding(.horizontal, 4)
    }
}

/// Brief feedback after a beer (spec §11): what it cost, and a way to take
/// it back. Closes itself; adding a beer must stay fast enough for a bar.
struct BeerLoggedView: View {
    let op: WatchOp
    @Environment(WatchStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    /// Long enough to read and reach Undo, short enough not to linger.
    static let autoDismiss: Duration = .seconds(4)

    var body: some View {
        ScrollView {
        VStack(spacing: 4) {
            Text("🍺").font(.system(size: 34))
            Text("Beer added!")
                .font(.headline)
                .foregroundStyle(Theme.cream)
            Text(costLine)
                .font(.footnote)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .foregroundStyle(Theme.cream.opacity(0.75))
            Button {
                store.undo(op)
                dismiss()
            } label: {
                Label("Remove it", systemImage: "arrow.uturn.backward")
            }
            .font(.footnote)
            .padding(.top, 4)
        }
        }
        .task {
            try? await Task.sleep(for: Self.autoDismiss)
            dismiss()
        }
    }

    /// From the beer's own line on the books, so credit cover reads right.
    private var costLine: String {
        guard let ledger = store.ledger else { return "" }
        let copy = WatchCopy(ledger: ledger, at: .now)
        guard let statement = copy.report.statement(for: op.beerID) else { return copy.beerCost }
        if statement.settledByCredit { return "Covered by your credit." }
        return "That's +\(copy.units.amount(statement.principalMiles))\n(for now...)"
    }
}
