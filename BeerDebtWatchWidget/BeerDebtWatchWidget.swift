import SwiftUI
import WidgetKit

@main
struct BeerDebtWatchWidgetBundle: WidgetBundle {
    var body: some Widget {
        BalanceComplication()
    }
}

/// The tab on a watch face and in the Smart Stack (spec §30). Reads the
/// watch's mirror of the phone's books and replays it, so the number matches
/// the app; entries land on each upcoming interest posting, as on the phone.
struct BalanceComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "BalanceComplication", provider: WatchBalanceProvider()) { entry in
            BalanceComplicationView(entry: entry)
        }
        .configurationDisplayName("Beer Debt")
        .description("Your tab, at a glance.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}

struct ComplicationEntry: TimelineEntry {
    let date: Date
    /// Nil until the phone has sent finished books.
    let copy: WatchCopy?
}

struct WatchBalanceProvider: TimelineProvider {
    func placeholder(in context: Context) -> ComplicationEntry {
        ComplicationEntry(date: .now, copy: WatchCopy(ledger: Self.sample(now: .now), at: .now))
    }

    func getSnapshot(in context: Context, completion: @escaping (ComplicationEntry) -> Void) {
        let now = Date.now
        // The sample is for the face gallery only. Anywhere else, missing
        // books must not read as a real balance.
        let ledger = context.isPreview ? Self.sample(now: now) : Self.books()
        completion(ComplicationEntry(date: now, copy: ledger.map { WatchCopy(ledger: $0, at: now) }))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ComplicationEntry>) -> Void) {
        let now = Date.now
        let refresh = BalanceTimeline.refresh(after: now)
        guard let ledger = Self.books() else {
            completion(Timeline(entries: [ComplicationEntry(date: now, copy: nil)], policy: .after(refresh)))
            return
        }
        let dates = BalanceTimeline.entryDates(
            now: now,
            nextInterestAt: BalanceEngine.report(for: ledger, at: now).nextInterestAt
        )
        completion(Timeline(
            entries: dates.map { ComplicationEntry(date: $0, copy: WatchCopy(ledger: ledger, at: $0)) },
            policy: .after(refresh)
        ))
    }

    /// The mirror's books, once the phone has finished setting them up.
    private static func books() -> Ledger? {
        guard let mirror = WatchMirror.load(), mirror.isSetUp else { return nil }
        return mirror.ledger
    }

    private static func sample(now: Date) -> Ledger {
        var ledger = Ledger(openedAt: now.addingTimeInterval(-10 * 86_400))
        ledger.beers = [3, 2, 0.25].map { BeerEntry(createdAt: now.addingTimeInterval(-$0 * 86_400)) }
        return ledger
    }
}

struct BalanceComplicationView: View {
    @Environment(\.widgetFamily) private var family
    let entry: ComplicationEntry

    var body: some View {
        Group {
            switch family {
            case .accessoryInline: inline
            case .accessoryCorner: corner
            case .accessoryRectangular: rectangular
            default: circular
            }
        }
        .containerBackground(for: .widget) { AccessoryWidgetBackground() }
    }

    private var copy: WatchCopy? { entry.copy }

    private var inline: some View {
        Text("🍺 \(copy?.standing ?? "Open on iPhone")")
    }

    private var circular: some View {
        VStack(spacing: -2) {
            Image(systemName: "mug.fill")
                .font(.system(size: 11))
                .widgetAccentable()
            Text(copy?.compactHero ?? "–")
                .font(.system(size: 20, weight: .black, design: .rounded))
                .minimumScaleFactor(0.5)
                .lineLimit(1)
            Text(copy?.shortCaption ?? "")
                .font(.system(size: 9, weight: .semibold))
        }
    }

    private var corner: some View {
        Text(copy?.compactHero ?? "–")
            .font(.system(size: 22, weight: .black, design: .rounded))
            .widgetCurvesContent()
            .widgetLabel {
                Text(copy.map { $0.balance.state == .debt ? "\($0.units.symbol) owed" : $0.shortCaption } ?? "Beer Debt")
            }
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text("🍺 Beer Debt")
                .font(.headline)
                .widgetAccentable()
            if let copy {
                Text(copy.standing)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(copy.color)
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                if let line = copy.interestLine ?? copy.streakLine {
                    Text(line)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } else {
                Text("Open Beer Debt on your iPhone")
                    .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
