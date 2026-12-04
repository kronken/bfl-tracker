import Foundation
import SwiftData

/// Something on the wishlist: considered, not bought. Kept apart from `Item`
/// so no wardrobe figure (spending, cost per day, Today) can count it.
/// Every property is optional or defaulted, as required for CloudKit sync.
@Model
final class WishItem {
    var id: UUID = UUID()
    var name: String = ""
    var createdAt: Date = Date.now
    var notes: String = ""
    /// The store page, as typed.
    var link: String?
    /// The size tried on, e.g. "43".
    var size: String?
    /// How it fit: "A bit tight at the toe".
    var fitNote: String?
    /// Days to wait before buying, counted from `createdAt`. nil = no waiting.
    var waitDays: Int?

    var category: ClothingCategory?
    var brand: Brand?
    var store: Store?

    @Relationship(deleteRule: .cascade, inverse: \WishPhoto.wish) var photos: [WishPhoto]? = []
    @Relationship(deleteRule: .cascade, inverse: \WishPrice.wish) var prices: [WishPrice]? = []

    init(name: String) {
        self.name = name
    }
}

/// One photo of a wish. Same fields as an item's photo, so the first one
/// can become the item's photo when it's bought.
@Model
final class WishPhoto {
    var id: UUID = UUID()
    var createdAt: Date = Date.now
    var sortOrder: Int = 0
    @Attribute(.externalStorage) var photoOriginal: Data?
    @Attribute(.externalStorage) var photoCutout: Data?
    @Attribute(.externalStorage) var thumbnail: Data?
    var usesCutout: Bool = false
    var tintHex: String?
    var wish: WishItem?

    init(sortOrder: Int) {
        self.sortOrder = sortOrder
    }
}

/// A price seen on a day, typed in by hand.
@Model
final class WishPrice {
    var id: UUID = UUID()
    var date: Date = Date.now
    var priceCents: Int = 0
    /// Where it was seen: "Brand site", a shop's name.
    var place: String?
    var wish: WishItem?

    init(date: Date, priceCents: Int, place: String? = nil) {
        self.date = date
        self.priceCents = priceCents
        self.place = place
    }
}

extension WishItem {
    /// Prices, oldest first.
    var sortedPrices: [WishPrice] {
        (prices ?? []).sorted { $0.date != $1.date ? $0.date < $1.date : $0.priceCents > $1.priceCents }
    }

    var sortedPhotos: [WishPhoto] {
        (photos ?? []).sorted { $0.sortOrder != $1.sortOrder ? $0.sortOrder < $1.sortOrder : $0.createdAt < $1.createdAt }
    }

    var priceFacts: WishPriceFacts { WishPriceFacts(prices: sortedPrices.map { ($0.date, $0.priceCents) }) }

    /// "Hollis & Vane · 43".
    var tagline: String? { ItemText.tagline(brand: brand?.name, size: size) }
    var listName: String { ItemText.listName(name, brand: brand?.name) }

    var waitUntil: Date? {
        waitDays.flatMap { Calendar.current.date(byAdding: .day, value: $0, to: Calendar.current.startOfDay(for: createdAt)) }
    }

    var thumbnailContent: ItemImageContent {
        let photo = sortedPhotos.first
        return ItemImageContent(imageData: photo?.thumbnail, isCutout: photo?.usesCutout ?? false,
                                tintHex: photo?.tintHex, name: name,
                                iconName: category?.iconName ?? ClothingCategory.genericIcon)
    }
}

/// Price figures for a wish, worked out from its price log.
nonisolated struct WishPriceFacts: Equatable, Sendable {
    /// Oldest first.
    var prices: [(date: Date, cents: Int)]

    static func == (a: WishPriceFacts, b: WishPriceFacts) -> Bool {
        a.prices.map(\.cents) == b.prices.map(\.cents) && a.prices.map(\.date) == b.prices.map(\.date)
    }

    var current: Int? { prices.last?.cents }
    var first: Int? { prices.first?.cents }
    var lowest: Int? { prices.map(\.cents).min() }
    /// Current minus first: negative when it got cheaper.
    var change: Int? {
        guard let current, let first, prices.count > 1 else { return nil }
        return current - first
    }
    /// The current price is the lowest seen, and it has been higher.
    var isLowestSeen: Bool {
        guard let current, let lowest, prices.count > 1 else { return false }
        return current == lowest && prices.contains { $0.cents > current }
    }
}

/// Figures for a wish's page and card.
nonisolated enum WishMath {
    /// Whole days between the wish being added and `now`.
    static func daysWanted(since createdAt: Date, now: Date = .now, calendar: Calendar = .current) -> Int {
        max(0, calendar.dateComponents([.day], from: calendar.startOfDay(for: createdAt),
                                       to: calendar.startOfDay(for: now)).day ?? 0)
    }

    /// Days left of the waiting period, or nil when there is none or it's over.
    static func daysLeft(waitDays: Int?, since createdAt: Date, now: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let waitDays else { return nil }
        let left = waitDays - daysWanted(since: createdAt, now: now, calendar: calendar)
        return left > 0 ? left : nil
    }

    /// Wears needed to bring the price down to `targetCents` per wear.
    static func wearsToTarget(priceCents: Int, targetCents: Int) -> Int? {
        guard priceCents > 0, targetCents > 0 else { return nil }
        return Int((Double(priceCents) / Double(targetCents)).rounded(.up))
    }

    /// How many times a week one item of a kind gets worn: logged wear days of
    /// those items over the last `days` days, per item owned all that time.
    /// nil when there is too little to go on.
    static func weeklyPace(loggedDayKeys: [Set<String>], days: Int = 182, now: Date = .now,
                           calendar: Calendar = .current) -> Double? {
        guard !loggedDayKeys.isEmpty,
              let start = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now))
        else { return nil }
        let startKey = DayKey.make(for: start, calendar: calendar)
        let wears = loggedDayKeys.reduce(0) { total, keys in total + keys.count { $0 >= startKey } }
        let pace = Double(wears) / Double(loggedDayKeys.count) / (Double(days) / 7)
        return pace >= 0.1 ? pace : nil
    }

    /// What's left of a limit after buying for `priceCents`; negative means
    /// that much over. A limit of 0 is a no-buy month or year.
    static func leftAfterBuying(limit: Int, spent: Int, priceCents: Int) -> Int {
        limit - spent - priceCents
    }

    /// "about 8 months", "about 2 years".
    static func durationText(weeks: Double) -> String {
        let months = weeks / 4.345
        if months < 1.5 { return weeks < 1.5 ? "about a week" : "about \(Int(weeks.rounded())) weeks" }
        if months < 18 { return "about \(Int(months.rounded())) months" }
        let years = months / 12
        let rounded = (years * 2).rounded() / 2
        return rounded == rounded.rounded() ? "about \(Int(rounded)) years" : "about \(rounded.formatted()) years"
    }
}
