import Foundation
import Testing
@testable import BuyItForLife

struct WardrobeFilterTests {
    private let brandA = UUID()
    private let brandB = UUID()
    private let store = UUID()

    private func facts(gift: Bool = false, secondHand: Bool = false, brand: UUID? = nil, madeIn: String? = nil,
                       store: UUID? = nil) -> WardrobeFacts {
        WardrobeFacts(isGift: gift, boughtSecondHand: secondHand, brandID: brand, madeInCountryCode: madeIn, storeID: store)
    }

    @Test func everyItemIsExactlyOneOfNewSecondHandOrGift() {
        #expect(facts().acquisition == .new)
        #expect(facts(secondHand: true).acquisition == .secondHand)
        #expect(facts(gift: true).acquisition == .gift)
        // A gift wins, as on the card's tag.
        #expect(facts(gift: true, secondHand: true).acquisition == .gift)
    }

    @Test func noFiltersMatchEverything() {
        let filters = WardrobeFilters()
        #expect(filters.isEmpty)
        #expect(filters.matches(facts()))
        #expect(filters.matches(facts(gift: true, brand: brandA, madeIn: "IT", store: store)))
    }

    @Test func filtersCombine() {
        let filters = WardrobeFilters(acquisition: .secondHand, brandID: nil, madeInCountryCode: "IT", storeID: nil)
        #expect(filters.activeCount == 2)
        #expect(filters.matches(facts(secondHand: true, madeIn: "IT")))
        #expect(!filters.matches(facts(madeIn: "IT")))
        #expect(!filters.matches(facts(secondHand: true, madeIn: "JP")))
        #expect(!filters.matches(facts(secondHand: true)))
        // A list counts its own options with the other filters still on.
        #expect(filters.matches(facts(secondHand: true, madeIn: "JP"), ignoring: .madeIn))
        #expect(!filters.matches(facts(madeIn: "JP"), ignoring: .madeIn))
    }

    @Test func countsApplyTheOtherFilters() {
        let all = [facts(brand: brandA, store: store), facts(brand: brandA), facts(brand: brandB, store: store), facts()]
        var filters = WardrobeFilters()
        filters.storeID = store
        filters.brandID = brandB
        let brands = WardrobeFilters.counts(all, filters: filters, facet: .brand) { $0.brandID }
        #expect(brands == [brandA: 1, brandB: 1])
        let stores = WardrobeFilters.counts(all, filters: filters, facet: .store) { $0.storeID }
        #expect(stores == [store: 1])
    }

    @Test func occasionsMatchAnyOfAnItemsOccasions() {
        let office = UUID(), gym = UUID(), everyday = UUID()
        var filters = WardrobeFilters()
        filters.occasionID = office
        #expect(filters.activeCount == 1)
        #expect(filters.matches(WardrobeFacts(occasionIDs: [everyday, office])))
        #expect(!filters.matches(WardrobeFacts(occasionIDs: [gym])))
        let all = [WardrobeFacts(occasionIDs: [everyday, office]), WardrobeFacts(occasionIDs: [everyday]),
                   WardrobeFacts(occasionIDs: [gym])]
        // Each item counts once for every occasion it has.
        let counts = WardrobeFilters.counts(all, filters: filters, facet: .occasion) { $0.occasionIDs }
        #expect(counts == [everyday: 2, office: 1, gym: 1])
    }

    private struct Entry { var name: String; var day: Int; var cost: Int; var wears: Int }

    private func order(_ sort: WardrobeSort, _ entries: [Entry]) -> [String] {
        sort.sorted(entries) {
            WardrobeSortKey(name: $0.name, purchaseDate: Date(timeIntervalSince1970: Double($0.day) * 86_400),
                            costCents: $0.cost, wears: $0.wears)
        }.map(\.name)
    }

    @Test func sortsAndBreaksTiesNewestFirst() {
        let entries = [Entry(name: "Boots", day: 1, cost: 300, wears: 400),
                       Entry(name: "Jacket", day: 3, cost: 200, wears: 50),
                       Entry(name: "Jeans", day: 2, cost: 200, wears: 400),
                       Entry(name: "Shirt", day: 3, cost: 80, wears: 0)]
        #expect(order(.newest, entries) == ["Jacket", "Shirt", "Jeans", "Boots"])
        #expect(order(.oldest, entries) == ["Boots", "Jeans", "Jacket", "Shirt"])
        #expect(order(.priceHigh, entries) == ["Boots", "Jacket", "Jeans", "Shirt"])
        #expect(order(.priceLow, entries) == ["Shirt", "Jacket", "Jeans", "Boots"])
        #expect(order(.mostWorn, entries) == ["Jeans", "Boots", "Jacket", "Shirt"])
        #expect(order(.leastWorn, entries) == ["Shirt", "Jacket", "Jeans", "Boots"])
    }

    @Test func sortRawValuesStayStable() {
        // Stored per device; renaming a case would reset people's choice.
        #expect(WardrobeSort.allCases.map(\.rawValue) == ["newest", "oldest", "priceHigh", "priceLow", "mostWorn", "leastWorn"])
        #expect(WardrobeSort.groups.flatMap { $0 } == WardrobeSort.allCases)
    }
}
