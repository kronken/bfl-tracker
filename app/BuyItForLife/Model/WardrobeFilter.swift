import Foundation

/// Order of the Wardrobe grid. Stored per device, so the raw values must not change.
nonisolated enum WardrobeSort: String, CaseIterable, Sendable {
    case newest, oldest, priceHigh, priceLow, mostWorn, leastWorn

    /// The menu's groups, one pair each.
    static let groups: [[WardrobeSort]] = [[.newest, .oldest], [.priceHigh, .priceLow], [.mostWorn, .leastWorn]]

    /// In the menu.
    var menuTitle: String {
        switch self {
        case .newest: "Newest first"
        case .oldest: "Oldest first"
        case .priceHigh: "Highest price"
        case .priceLow: "Lowest price"
        case .mostWorn: "Most worn"
        case .leastWorn: "Least worn"
        }
    }

    /// On the Sort button.
    var shortTitle: String {
        switch self {
        case .newest: "Newest"
        case .oldest: "Oldest"
        default: menuTitle
        }
    }

    /// What the cards should highlight, if anything.
    var emphasis: WardrobeCardEmphasis? {
        switch self {
        case .newest, .oldest: nil
        case .priceHigh, .priceLow: .price
        case .mostWorn, .leastWorn: .wears
        }
    }

    /// Sorts by this order; ties go newest first, then by name.
    func sorted<T>(_ values: [T], key: (T) -> WardrobeSortKey) -> [T] {
        let keyed = values.map { ($0, key($0)) }
        return keyed.sorted { a, b in areInOrder(a.1, b.1) }.map(\.0)
    }

    private func areInOrder(_ a: WardrobeSortKey, _ b: WardrobeSortKey) -> Bool {
        switch self {
        case .oldest where a.purchaseDate != b.purchaseDate: return a.purchaseDate < b.purchaseDate
        case .priceHigh where a.costCents != b.costCents: return a.costCents > b.costCents
        case .priceLow where a.costCents != b.costCents: return a.costCents < b.costCents
        case .mostWorn where a.wears != b.wears: return a.wears > b.wears
        case .leastWorn where a.wears != b.wears: return a.wears < b.wears
        default:
            if a.purchaseDate != b.purchaseDate { return a.purchaseDate > b.purchaseDate }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
}

/// The numbers an item is sorted by. Built once per item, since `Item.stats` is not cheap.
nonisolated struct WardrobeSortKey: Sendable {
    var name: String
    var purchaseDate: Date
    /// What the card shows as the cost: purchases plus repairs (a gift's value).
    var costCents: Int
    var wears: Int
}

/// Which figure a Wardrobe card brightens, so the order can be read off the grid.
nonisolated enum WardrobeCardEmphasis: Sendable { case price, wears }

/// How an item was got. Every item is exactly one of new, second-hand or gift.
nonisolated enum Acquisition: String, CaseIterable, Sendable {
    case any, new, secondHand, gift

    var title: String {
        switch self {
        case .any: "Any"
        case .new: "New"
        case .secondHand: "Second-hand"
        case .gift: "Gift"
        }
    }
}

/// What the Wardrobe filters look at, copied out of an `Item`.
nonisolated struct WardrobeFacts: Sendable {
    var isGift = false
    var boughtSecondHand = false
    var brandID: UUID?
    var madeInCountryCode: String?
    var storeID: UUID?
    /// Occasions it's worn for; none tagged counts as the built-in Everyday.
    var occasionIDs: Set<UUID> = []

    var acquisition: Acquisition {
        if isGift { return .gift }
        return boughtSecondHand ? .secondHand : .new
    }
}

/// The Wardrobe's filter sheet. Lives for the session only.
nonisolated struct WardrobeFilters: Equatable, Sendable {
    enum Facet: Hashable, Sendable { case acquisition, brand, madeIn, store, occasion }

    var acquisition: Acquisition = .any
    var brandID: UUID?
    var madeInCountryCode: String?
    var storeID: UUID?
    var occasionID: UUID?

    var isEmpty: Bool { activeCount == 0 }

    var activeCount: Int {
        (acquisition == .any ? 0 : 1) + (brandID == nil ? 0 : 1)
            + (madeInCountryCode == nil ? 0 : 1) + (storeID == nil ? 0 : 1) + (occasionID == nil ? 0 : 1)
    }

    /// True if the item passes every filter, leaving out `ignoring` so a
    /// list can count its own options.
    func matches(_ facts: WardrobeFacts, ignoring: Facet? = nil) -> Bool {
        if ignoring != .acquisition, acquisition != .any, facts.acquisition != acquisition { return false }
        if ignoring != .brand, let brandID, facts.brandID != brandID { return false }
        if ignoring != .madeIn, let madeInCountryCode, facts.madeInCountryCode != madeInCountryCode { return false }
        if ignoring != .store, let storeID, facts.storeID != storeID { return false }
        if ignoring != .occasion, let occasionID, !facts.occasionIDs.contains(occasionID) { return false }
        return true
    }

    /// Items per value of one facet, counted with the other filters applied.
    /// Items with no value for the facet are left out.
    static func counts<Value: Hashable>(_ facts: [WardrobeFacts], filters: WardrobeFilters, facet: Facet,
                                        value: (WardrobeFacts) -> Value?) -> [Value: Int] {
        var counts: [Value: Int] = [:]
        for fact in facts where filters.matches(fact, ignoring: facet) {
            if let v = value(fact) { counts[v, default: 0] += 1 }
        }
        return counts
    }

    /// The same for a facet an item can have several values of (occasions).
    static func counts<Value: Hashable>(_ facts: [WardrobeFacts], filters: WardrobeFilters, facet: Facet,
                                        values: (WardrobeFacts) -> Set<Value>) -> [Value: Int] {
        var counts: [Value: Int] = [:]
        for fact in facts where filters.matches(fact, ignoring: facet) {
            for v in values(fact) { counts[v, default: 0] += 1 }
        }
        return counts
    }
}

extension Item {
    /// - Parameter builtInID: the built-in Everyday occasion, which untagged
    ///   items count as. An add-on follows its main item's occasions.
    func wardrobeFacts(builtInID: UUID?) -> WardrobeFacts {
        WardrobeFacts(isGift: isGift, boughtSecondHand: boughtSecondHand, brandID: brand?.id,
                      madeInCountryCode: madeInCountryCode, storeID: store?.id,
                      occasionIDs: (addOnTo ?? self).occasionIDs(builtInID: builtInID))
    }
}
