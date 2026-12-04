import Foundation
import SwiftData
import Testing
@testable import BuyItForLife

struct WishMathTests {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Helsinki")!
        return c
    }

    private func date(_ day: Int, hour: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 11, day: day, hour: hour))!
    }

    @Test func pricesShowTheChangeAndTheLowest() {
        let facts = WishPriceFacts(prices: [(date(1), 42_000), (date(10), 38_900), (date(20), 34_900)])
        #expect(facts.current == 34_900)
        #expect(facts.first == 42_000)
        #expect(facts.change == -7_100)
        #expect(facts.isLowestSeen)
    }

    @Test func aSinglePriceHasNoChange() {
        let facts = WishPriceFacts(prices: [(date(1), 28_900)])
        #expect(facts.change == nil)
        #expect(!facts.isLowestSeen)
        #expect(WishPriceFacts(prices: []).current == nil)
    }

    @Test func aRiseIsNotTheLowest() {
        let facts = WishPriceFacts(prices: [(date(1), 13_900), (date(10), 15_900)])
        #expect(facts.change == 2_000)
        #expect(!facts.isLowestSeen)
    }

    @Test func waitingCountsWholeDays() {
        #expect(WishMath.daysWanted(since: date(1, hour: 23), now: date(24, hour: 8), calendar: calendar) == 23)
        #expect(WishMath.daysLeft(waitDays: 30, since: date(1), now: date(24), calendar: calendar) == 7)
        #expect(WishMath.daysLeft(waitDays: 30, since: date(1), now: date(30) + 86_400, calendar: calendar) == nil)
        #expect(WishMath.daysLeft(waitDays: nil, since: date(1), now: date(2), calendar: calendar) == nil)
    }

    @Test func wearsToTheTarget() {
        #expect(WishMath.wearsToTarget(priceCents: 34_900, targetCents: 100) == 349)
        #expect(WishMath.wearsToTarget(priceCents: 34_950, targetCents: 100) == 350)
        #expect(WishMath.wearsToTarget(priceCents: 0, targetCents: 100) == nil)
    }

    @Test func paceIsPerItemPerWeek() {
        let now = date(28)
        // Two pairs of shoes, 26 and 0 wears in the last 182 days: 13 per pair over 26 weeks.
        let worn = Set((1...26).map { DayKey.make(for: calendar.date(byAdding: .day, value: -$0, to: now)!, calendar: calendar) })
        let pace = WishMath.weeklyPace(loggedDayKeys: [worn, []], now: now, calendar: calendar)
        #expect(pace.map { abs($0 - 0.5) < 0.001 } == true)
        #expect(WishMath.weeklyPace(loggedDayKeys: [[]], now: now, calendar: calendar) == nil)
        #expect(WishMath.weeklyPace(loggedDayKeys: [], now: now, calendar: calendar) == nil)
    }

    @Test func durations() {
        #expect(WishMath.durationText(weeks: 1) == "about a week")
        #expect(WishMath.durationText(weeks: 3) == "about 3 weeks")
        #expect(WishMath.durationText(weeks: 35) == "about 8 months")
        #expect(WishMath.durationText(weeks: 104) == "about 2 years")
    }

    @Test func budgetAfterBuying() {
        #expect(WishMath.leftAfterBuying(limit: 50_000, spent: 29_000, priceCents: 34_900) == -13_900)
        #expect(WishMath.leftAfterBuying(limit: 200_000, spent: 76_000, priceCents: 34_900) == 89_100)
        // A no-buy month: all of it is over.
        #expect(WishMath.leftAfterBuying(limit: 0, spent: 0, priceCents: 34_900) == -34_900)
    }

    @Test func originLine() {
        #expect(WishOrigin.priceLine(first: 42_000, last: 34_900)
                == "\(Money.format(cents: 42_000)) → \(Money.format(cents: 34_900)) · saved \(Money.format(cents: 7_100))")
        #expect(WishOrigin.priceLine(first: 34_900, last: 34_900) == Money.format(cents: 34_900))
        #expect(WishOrigin.priceLine(first: nil, last: nil) == nil)
    }

    @Test func headingCountsAndTotals() {
        #expect(WishlistCopy.summary(count: 4, totalCents: 93_700, hidesTotals: false)
                == "4 wishes · \(Money.format(cents: 93_700)) if you bought them all")
        #expect(WishlistCopy.summary(count: 4, totalCents: 93_700, hidesTotals: true) == "4 wishes")
        #expect(WishlistCopy.summary(count: 0, totalCents: 0, hidesTotals: false) == "Nothing on your wishlist")
    }
}

@MainActor
struct WishModelTests {
    private let context: ModelContext

    init() throws {
        let schema = Schema(AppSchema.models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    @Test func deletingAWishDeletesItsPricesAndPhotos() throws {
        let wish = WishItem(name: "Chelsea boots")
        context.insert(wish)
        let price = WishPrice(date: .now, priceCents: 34_900)
        context.insert(price)
        price.wish = wish
        let photo = WishPhoto(sortOrder: 0)
        context.insert(photo)
        photo.wish = wish
        try context.save()
        context.delete(wish)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<WishPrice>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WishPhoto>()) == 0)
    }

    @Test func wishesDontCountAsSpending() throws {
        let wish = WishItem(name: "Chelsea boots")
        context.insert(wish)
        let price = WishPrice(date: .now, priceCents: 34_900)
        context.insert(price)
        price.wish = wish
        try context.save()
        let items = try context.fetch(FetchDescriptor<Item>())
        #expect(items.isEmpty)
        #expect(wish.priceFacts.current == 34_900)
    }
}
