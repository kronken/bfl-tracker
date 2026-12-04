import Foundation
import SwiftData
import Testing
@testable import BuyItForLife

struct AddOnRuleTests {
    private let coat = UUID()
    private let lining = UUID()
    private let mittens = UUID()
    private let liners = UUID()
    private var mainOf: [UUID: UUID] { [lining: coat, liners: mittens] }

    @Test func tickingAnAddOnTicksItsMainItem() {
        #expect(AddOnRules.toggle(lining, in: [], mainOf: mainOf) == [lining, coat])
        #expect(AddOnRules.toggle(lining, in: [coat], mainOf: mainOf) == [lining, coat])
    }

    @Test func untickingAMainItemUnticksItsAddOns() {
        #expect(AddOnRules.toggle(coat, in: [coat, lining, mittens, liners], mainOf: mainOf) == [mittens, liners])
    }

    @Test func untickingAnAddOnKeepsItsMainItem() {
        #expect(AddOnRules.toggle(lining, in: [coat, lining], mainOf: mainOf) == [coat])
    }

    @Test func aMainItemIsTickedAlone() {
        // No automatic ticking of add-ons, whatever the weather.
        #expect(AddOnRules.toggle(coat, in: [], mainOf: mainOf) == [coat])
    }

    @Test func anAddOnNeverCountsWithoutItsMainItem() {
        #expect(AddOnRules.withoutOrphans([lining, mittens, liners], mainOf: mainOf) == [mittens, liners])
    }

    @Test func theWarmestAddOnSetsTheLowestTemperature() {
        #expect(AddOnRules.lowestTempC(main: 5, addOnMins: [nil]) == 5)
        #expect(AddOnRules.lowestTempC(main: 5, addOnMins: [-5, nil, 0]) == -5)
        // An add-on above the main item's own lowest changes nothing.
        #expect(AddOnRules.lowestTempC(main: 5, addOnMins: [10]) == 5)
    }
}

@MainActor
struct AddOnModelTests {
    private let context: ModelContext

    init() throws {
        let schema = Schema(AppSchema.models)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        context = ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func item(_ name: String, monthsAgo: Int = 24) -> Item {
        let date = Calendar.current.date(byAdding: .month, value: -monthsAgo, to: .now)!
        let item = Item(name: name, purchaseDate: date, purchasePriceCents: 10_000, minTempC: 5, maxTempC: 15)
        item.createdAt = date
        context.insert(item)
        return item
    }

    @Test func linksBothWays() throws {
        let coat = item("Rain shell")
        let lining = item("Quilted lining")
        lining.addOnTo = coat
        try context.save()
        #expect(coat.addOns?.map(\.id) == [lining.id])
        #expect(lining.isAddOn)
        #expect(!coat.isAddOn)
    }

    @Test func deletingTheMainItemFreesItsAddOns() throws {
        let coat = item("Rain shell")
        let lining = item("Quilted lining")
        lining.addOnTo = coat
        try context.save()
        context.delete(coat)
        try context.save()
        #expect(lining.addOnTo == nil)
    }

    @Test func onlyOneLevelOfAddOns() throws {
        let coat = item("Rain shell")
        let lining = item("Quilted lining")
        let vest = item("Fleece vest")
        lining.addOnTo = coat
        try context.save()
        // An add-on can't have add-ons, and an item with add-ons can't become one.
        #expect(!vest.canBecomeAddOn(of: lining))
        #expect(!coat.canBecomeAddOn(of: vest))
        #expect(!coat.canBecomeAddOn(of: coat))
        #expect(vest.canBecomeAddOn(of: coat))
        #expect(!lining.canHaveAddOns)
    }

    @Test func soldItemsArentOffered() throws {
        let coat = item("Rain shell")
        let vest = item("Fleece vest")
        vest.soldDate = .now
        vest.soldPriceCents = 0
        #expect(!vest.canBecomeAddOn(of: coat))
        #expect(!coat.canBecomeAddOn(of: vest))
    }

    @Test func addOnsArentSuggestedForSelling() throws {
        let coat = item("Rain shell")
        let lining = item("Quilted lining")
        lining.addOnTo = coat
        try context.save()
        // Neither has been worn for two years; only the main item is suggested.
        #expect(coat.isSellSuggestion(months: 12))
        #expect(!lining.isSellSuggestion(months: 12))
    }

    @Test func aWarmAddOnStretchesTheWeather() throws {
        let coat = item("Rain shell")
        let lining = item("Quilted lining")
        lining.addOnTo = coat
        lining.addOnMinTempC = -5
        let lowest = coat.lowestTempC(with: [lining])
        #expect(lowest == -5)
        #expect(!coat.suits(temperatureC: -3, conditions: .all))
        #expect(coat.suits(temperatureC: -3, conditions: .all, lowestTempC: lowest))
        #expect(coat.unsuitedReason(temperatureC: -8, conditions: .all, lowestTempC: lowest) == "Best above \(Temperature.format(celsius: -5))")
    }
}

struct AddOnDraftTests {
    @Test func warmthStepsBelowTheMainItemAndBackToNoChange() {
        var draft = ItemDraft()
        draft.addOnToID = UUID()
        #expect(draft.addOnMinTempC == nil)
        draft.lowerAddOnMin(mainMin: 5)
        #expect(draft.addOnMinTempC == 0)
        draft.lowerAddOnMin(mainMin: 5)
        #expect(draft.addOnMinTempC == -5)
        draft.raiseAddOnMin(mainMin: 5)
        draft.raiseAddOnMin(mainMin: 5)
        #expect(draft.addOnMinTempC == nil)
        #expect(!draft.canRaiseAddOnMin(mainMin: 5))
    }

    @Test func stopsAtTheColdestSetting() {
        var draft = ItemDraft()
        draft.addOnToID = UUID()
        for _ in 0..<20 { draft.lowerAddOnMin(mainMin: 5) }
        #expect(draft.addOnMinTempC == ItemDraft.tempLowest)
        #expect(!draft.canLowerAddOnMin(mainMin: 5))
    }
}
