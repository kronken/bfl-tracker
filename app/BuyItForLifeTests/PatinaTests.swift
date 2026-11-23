import Foundation
import SwiftData
import Testing
@testable import BuyItForLife

struct PatinaMathTests {
    private let calendar = Calendar.current
    private func day(_ y: Int, _ m: Int, _ d: Int) -> Date { calendar.date(from: DateComponents(year: y, month: m, day: d, hour: 12))! }

    @Test func countsLoggedDaysUpToAndIncludingTheDate() {
        let keys: Set = ["2026-01-01", "2026-01-02", "2026-01-03"]
        #expect(PatinaMath.wears(at: day(2026, 1, 2), loggedDayKeys: keys, priorWearCount: 0,
                                 purchaseDate: day(2025, 1, 1), createdAt: day(2025, 1, 1)) == 2)
    }

    @Test func spreadsTheEarlierGuessBetweenPurchaseAndAdding() {
        // Bought 1 Jan, added 1 Mar 2025 with 100 wears guessed (59 days).
        let bought = day(2025, 1, 1), added = day(2025, 3, 1)
        func wears(_ date: Date) -> Int {
            PatinaMath.wears(at: date, loggedDayKeys: [], priorWearCount: 100, purchaseDate: bought, createdAt: added)
        }
        #expect(wears(bought) == 0)
        #expect(wears(day(2024, 12, 1)) == 0)
        #expect(wears(day(2025, 1, 30)) == 49) // 29 of 59 days
        #expect(wears(added) == 100)
        #expect(wears(day(2026, 1, 1)) == 100)
    }
}

struct PatinaRuleTests {
    private let calendar = Calendar.current
    private let now = Calendar.current.date(from: DateComponents(year: 2026, month: 11, day: 23, hour: 12))!
    private func date(daysAgo: Int) -> Date { calendar.date(byAdding: .day, value: -daysAgo, to: calendar.startOfDay(for: now))! }
    private func key(daysAgo: Int) -> String { DayKey.make(for: date(daysAgo: daysAgo)) }

    private func item(bought: Date, prior: Int = 0, wornDaysAgo: [Int] = [], patina: [(daysAgo: Int, wears: Int)],
                      tracks: Bool = true) -> InsightItem {
        var item = InsightItem(id: UUID(), name: "boots", createdAt: bought,
                               stats: ItemStats(purchaseDate: bought, purchasePriceCents: 30_000, priorWearCount: prior,
                                                loggedDayKeys: Set(wornDaysAgo.map { key(daysAgo: $0) }),
                                                soldDate: nil, soldPriceCents: nil))
        item.tracksPatina = tracks
        item.patina = patina.map { .init(id: UUID(), date: date(daysAgo: $0.daysAgo), wearCount: $0.wears) }
        return item
    }

    private func context(_ items: [InsightItem]) -> InsightContext {
        InsightContext(items: items, days: [], now: now, calendar: calendar)
    }

    @Test func anniversaryCountsFromPurchaseWithinAWeekAfter() {
        let twoYears = calendar.date(byAdding: .year, value: -2, to: date(daysAgo: 3))!
        let boots = item(bought: twoYears, prior: 400, patina: [(700, 0), (10, 380)])
        let found = PatinaAnniversaryRule().evaluate(context([boots]))
        #expect(found?.title == "Two years with the boots.")
        #expect(found?.detail == "400 wears since you bought it. Here’s then and now.")
        #expect(found?.isTimely == false)

        let tooLate = item(bought: calendar.date(byAdding: .year, value: -2, to: date(daysAgo: 8))!, patina: [(10, 0)])
        #expect(PatinaAnniversaryRule().evaluate(context([tooLate])) == nil)
        let notTracked = item(bought: twoYears, patina: [(10, 0)], tracks: false)
        #expect(PatinaAnniversaryRule().evaluate(context([notTracked])) == nil)
    }

    @Test func generalRulesLeaveJournalItemsToPatinaRules() {
        let today = calendar.date(byAdding: .year, value: -1, to: date(daysAgo: 0))!
        let boots = item(bought: today, patina: [(30, 0)])
        #expect(AnniversaryRule().evaluate(context([boots])) == nil)
        #expect(PatinaAnniversaryRule().evaluate(context([boots]))?.isTimely == true)
    }

    @Test func milestonePassedInTheLastWeek() {
        #expect(PatinaMilestoneRule.milestone(wears: 252, recent: 4) == 250)
        #expect(PatinaMilestoneRule.milestone(wears: 255, recent: 4) == nil)
        #expect(PatinaMilestoneRule.milestone(wears: 100, recent: 0) == nil)
        let boots = item(bought: date(daysAgo: 500), prior: 248, wornDaysAgo: [0, 2, 9], patina: [(400, 0), (20, 200)])
        let found = PatinaMilestoneRule().evaluate(context([boots]))
        #expect(found?.title == "The boots just passed 250 wears.")
        #expect(found?.detail == "Here’s how it looked at the start.")
    }

    @Test func nudgeAfterManyWearsOrHalfAYear() {
        #expect(PatinaNudgeRule.isDue(wearsSince: 50, monthsSince: 0))
        #expect(!PatinaNudgeRule.isDue(wearsSince: 49, monthsSince: 5))
        #expect(PatinaNudgeRule.isDue(wearsSince: 10, monthsSince: 6))
        #expect(!PatinaNudgeRule.isDue(wearsSince: 9, monthsSince: 12))
        let jacket = item(bought: date(daysAgo: 600), prior: 120, patina: [(300, 56)])
        let found = PatinaNudgeRule().evaluate(context([jacket]))
        #expect(found?.title == "64 wears since the last patina photo of the boots.")
        #expect(found?.isSlow == true)
    }
}

struct PatinaPairTests {
    @MainActor @Test func defaultsToFirstAndNewestAndSwapsTheNearerSide() throws {
        let schema = Schema(AppSchema.models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        let context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
        let journal = (0..<5).map { index in
            let entry = PatinaEntry(date: Date(timeIntervalSince1970: Double(index) * 86_400), wearCount: index * 10)
            context.insert(entry)
            return entry
        }
        var pair = PatinaPair()
        #expect(pair.resolve(in: journal)?.older.id == journal[0].id)
        #expect(pair.resolve(in: journal)?.newer.id == journal[4].id)
        pair.choose(journal[1], in: journal)
        #expect(pair.resolve(in: journal)?.older.id == journal[1].id)
        pair.choose(journal[3], in: journal)
        #expect(pair.resolve(in: journal)?.newer.id == journal[3].id)
        #expect(PatinaPair().resolve(in: [journal[0]]) == nil)
    }
}

@MainActor
struct PatinaModelTests {
    private let context: ModelContext

    init() throws {
        let schema = Schema(AppSchema.models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    @Test func newestJournalPhotoBecomesTheItemPhotoOnlyWhileTracking() {
        let boots = Item(name: "Boots", starter: .footwear, purchaseDate: .now, purchasePriceCents: 30_000)
        boots.photoOriginal = Data([0])
        context.insert(boots)
        let old = PatinaEntry(date: Date(timeIntervalSinceNow: -86_400 * 30), wearCount: 1)
        let new = PatinaEntry(date: Date(timeIntervalSinceNow: -86_400), wearCount: 9)
        for (entry, byte) in [(old, UInt8(1)), (new, UInt8(2))] {
            context.insert(entry)
            entry.photoOriginal = Data([byte])
            entry.item = boots
        }

        boots.applyLatestPatinaPhoto()
        #expect(boots.photoOriginal == Data([0]))

        boots.tracksPatina = true
        boots.applyLatestPatinaPhoto()
        #expect(boots.photoOriginal == Data([2]))
        #expect(boots.patinaJournal.map(\.wearCount) == [1, 9])

        // Turning it off keeps the photo and the journal.
        boots.tracksPatina = false
        #expect(boots.photoOriginal == Data([2]))
        #expect(boots.patinaJournal.count == 2)
    }

    @Test func existingItemsStartWithTrackingOff() {
        let item = Item(name: "Socks", starter: .underwear, purchaseDate: .now, purchasePriceCents: 1_000)
        context.insert(item)
        #expect(!item.tracksPatina)
        #expect((item.patinaEntries ?? []).isEmpty)
    }
}
