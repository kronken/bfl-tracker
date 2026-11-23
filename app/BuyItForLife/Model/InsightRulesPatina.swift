import Foundation

// Daily insight rules for items with a patina journal. Same voice as
// InsightRules.swift: short, dry, warm. Anniversaries and wear milestones of
// these items come from here, not from the general rules, so the card can
// show then and now.

extension InsightRules {
    static let patina: [any InsightRule] = [PatinaAnniversaryRule(), PatinaMilestoneRule(), PatinaNudgeRule()]
}

nonisolated extension InsightItem {
    /// Tracked and with at least one journal photo.
    var hasPatinaJournal: Bool { tracksPatina && !patina.isEmpty }
}

/// The purchase anniversary of a journal item, on the day or in the week
/// after, so it isn't missed when another insight wins the day.
nonisolated struct PatinaAnniversaryRule: InsightRule {
    let id = "patinaAnniversary"
    let category = InsightCategory.patina
    let minimumData = DataRequirement.none
    static let window = 0...6

    func evaluate(_ c: InsightContext) -> InsightCandidate? {
        let found = c.owned.filter(\.hasPatinaJournal).compactMap { item -> (InsightItem, years: Int, offset: Int)? in
            let bought = c.calendar.startOfDay(for: item.purchaseDate)
            let years = c.calendar.dateComponents([.year], from: bought, to: c.startOfToday).year ?? 0
            guard years >= 1, let date = c.calendar.date(byAdding: .year, value: years, to: bought) else { return nil }
            let offset = c.days(between: date, and: c.startOfToday)
            return Self.window.contains(offset) ? (item, years, offset) : nil
        }
        guard let pick = found.min(by: { $0.offset != $1.offset ? $0.offset < $1.offset : $0.years > $1.years })
        else { return nil }
        let age = InsightCopy.spelled(pick.years)
        let wears = InsightCopy.count(pick.0.stats.wearCount, "wear", "wears")
        return InsightCandidate(
            ruleId: id, category: category, key: "patinaAnniversary:\(pick.0.id):\(pick.years)",
            title: "\(age.prefix(1).uppercased() + age.dropFirst()) \(pick.years == 1 ? "year" : "years") with the \(pick.0.name).",
            detail: pick.0.patina.count >= 2 ? "\(wears) since you bought it. Here’s then and now." : "\(wears) since you bought it.",
            score: 45, isTimely: pick.offset == 0, isMilestone: true, relatedItemId: pick.0.id)
    }
}

/// A journal item passed a round number of wears in the last week.
nonisolated struct PatinaMilestoneRule: InsightRule {
    let id = "patinaMilestone"
    let category = InsightCategory.patina
    let minimumData = DataRequirement.none

    /// The highest round number passed with the wears of the last seven days.
    static func milestone(wears: Int, recent: Int) -> Int? {
        guard recent > 0 else { return nil }
        return ((wears - recent + 1)...wears).last { RoundWearsRule.isRound($0) }
    }

    func evaluate(_ c: InsightContext) -> InsightCandidate? {
        let weekAgo = DayKey.make(for: c.calendar.date(byAdding: .day, value: -7, to: c.startOfToday) ?? c.now,
                                  calendar: c.calendar)
        let found = c.owned.filter(\.hasPatinaJournal).compactMap { item -> (InsightItem, Int)? in
            let recent = item.stats.loggedDayKeys.count { $0 > weekAgo && $0 <= c.todayKey }
            return Self.milestone(wears: item.stats.wearCount, recent: recent).map { (item, $0) }
        }
        guard let pick = found.max(by: { $0.1 < $1.1 }) else { return nil }
        return InsightCandidate(
            ruleId: id, category: category, key: "patinaMilestone:\(pick.0.id):\(pick.1)",
            title: "The \(pick.0.name) just passed \(pick.1.formatted()) wears.",
            detail: pick.0.patina.count >= 2 ? "Here’s how it looked at the start." : nil,
            score: 40, isTimely: pick.0.wasWorn(on: c.todayKey), isMilestone: true, relatedItemId: pick.0.id)
    }
}

/// Worn a lot, or for a long time, since the last journal photo.
nonisolated struct PatinaNudgeRule: InsightRule {
    let id = "patinaNudge"
    let category = InsightCategory.patina
    let minimumData = DataRequirement.none

    static func isDue(wearsSince: Int, monthsSince: Int) -> Bool {
        wearsSince >= PatinaMath.nudgeWears
            || (monthsSince >= PatinaMath.nudgeMonths && wearsSince >= PatinaMath.minimumWearsForTime)
    }

    func evaluate(_ c: InsightContext) -> InsightCandidate? {
        let found = c.owned.filter(\.hasPatinaJournal).compactMap { item -> (InsightItem, since: Int, latest: InsightItem.PatinaPoint)? in
            guard let latest = item.patina.max(by: { $0.date < $1.date }) else { return nil }
            let since = item.stats.wearCount - latest.wearCount
            let months = c.calendar.dateComponents([.month], from: latest.date, to: c.now).month ?? 0
            return Self.isDue(wearsSince: since, monthsSince: months) ? (item, since, latest) : nil
        }
        guard let pick = found.max(by: { $0.since < $1.since }) else { return nil }
        return InsightCandidate(
            ruleId: id, category: category, key: "patinaNudge:\(pick.0.id):\(pick.latest.id)",
            // No verb agreeing with the name: "boots" and "jacket" both read right.
            title: "\(InsightCopy.count(pick.since, "wear", "wears")) since the last patina photo of the \(pick.0.name).",
            detail: "Worth a new one?",
            score: 20, relatedItemId: pick.0.id, isSlow: true)
    }
}
