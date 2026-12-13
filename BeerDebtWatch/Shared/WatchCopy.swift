import SwiftUI

/// The words and colours for the tab on the wrist (spec §30), shared by the
/// watch app and its complications so the two never disagree. Same voice as
/// the phone's Home and widget (spec §19).
struct WatchCopy {
    let report: Report
    let units: Units

    init(report: Report, units: Units) {
        self.report = report
        self.units = units
    }

    init(ledger: Ledger, at now: Date) {
        self.init(report: BalanceEngine.report(for: ledger, at: now), units: Units(payment: ledger.payment))
    }

    var balance: Balance { report.balance }

    /// The big number: miles owed, beers banked, or zero.
    var hero: String {
        switch balance.state {
        case .debt: units.hero(balance.debtMiles)
        case .credit: Format.beers(balance.creditBeers)
        case .even: "0"
        }
    }

    /// Shorter, for the circular and corner complications.
    var compactHero: String {
        switch balance.state {
        case .debt: units.compact(balance.debtMiles)
        case .credit: Format.beers(balance.creditBeers)
        case .even: "0"
        }
    }

    /// Under the hero: "mi owed", "beers banked", "BOOKS ARE CLEAN".
    var caption: String {
        switch balance.state {
        case .debt: "\(units.symbol) owed"
        case .credit: balance.creditBeers < 1.05 ? "beer banked" : "beers banked"
        case .even: "BOOKS ARE CLEAN"
        }
    }

    /// One word, for the circular complication.
    var shortCaption: String {
        switch balance.state {
        case .debt: "owed"
        case .credit: "banked"
        case .even: "clean"
        }
    }

    /// "7.3 mi owed", "2 beers banked", "Books are clean".
    var standing: String {
        switch balance.state {
        case .debt: "\(units.compactAmount(balance.debtMiles)) owed"
        case .credit: "\(Format.beersLabel(balance.creditBeers)) banked"
        case .even: "Books are clean"
        }
    }

    var color: Color {
        switch balance.state {
        case .debt: Theme.debt
        case .credit: Theme.credit
        case .even: Theme.gold
        }
    }

    /// Interest on the tab, or nil when there isn't any to speak of.
    var interestLine: String? {
        guard balance.state == .debt, report.rules.interestEnabled else { return nil }
        if report.streak.todayProtected { return "Interest paused" }
        return "+\(units.charge(balance.interestPerPeriodMiles)) \(report.rules.interestPeriod.perLabel)"
    }

    /// "3 day streak", or nil before there is one.
    var streakLine: String? {
        let days = report.streak.currentStreakDays
        guard days > 0 else { return nil }
        return days == 1 ? "1 day streak" : "\(days) day streak"
    }

    /// What one more beer costs right now, for the button's feedback.
    var beerCost: String { "+\(units.amount(report.rules.milesPerBeer))" }
}
