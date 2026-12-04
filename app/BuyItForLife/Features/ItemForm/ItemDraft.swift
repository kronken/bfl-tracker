import Foundation
import UIKit

/// The photo being edited in the item form.
struct DraftPhoto: Equatable {
    var original: Data
    var cutout: Data?
    var usesCutout: Bool
    // Filled in when the photo is processed in this form; nil for a version
    // that was never made into a thumbnail (only the chosen one is stored).
    var originalThumbnail: Data?
    var cutoutThumbnail: Data?
    var originalTint: String?
    var cutoutTint: String?

    init(_ processed: ProcessedPhoto) {
        original = processed.original
        cutout = processed.cutout
        usesCutout = processed.cutout != nil
        originalThumbnail = processed.originalThumbnail
        cutoutThumbnail = processed.cutoutThumbnail
        originalTint = processed.originalTint
        cutoutTint = processed.cutoutTint
    }

    init?(item: Item) {
        guard let original = item.photoOriginal else { return nil }
        self.init(original: original, cutout: item.photoCutout, usesCutout: item.usesCutout && item.photoCutout != nil,
                  thumbnail: item.thumbnail, tint: item.tintHex)
    }

    /// A stored photo: the thumbnail and tint belong to the chosen version.
    init(original: Data, cutout: Data?, usesCutout: Bool, thumbnail: Data?, tint: String?) {
        self.original = original
        self.cutout = cutout
        self.usesCutout = usesCutout
        if usesCutout {
            cutoutThumbnail = thumbnail
            cutoutTint = tint
        } else {
            originalThumbnail = thumbnail
            originalTint = tint
        }
    }

    /// Full-size data of the chosen version.
    var chosen: Data { usesCutout ? (cutout ?? original) : original }
    var chosenThumbnail: Data? { usesCutout ? cutoutThumbnail : originalThumbnail }
    var chosenTint: String? { usesCutout ? cutoutTint : originalTint }
}

/// Everything the New item / Edit item form edits, kept apart from the
/// `Item` until the user taps Add or Save.
struct ItemDraft: Equatable {
    var name = ""
    var brandID: UUID?
    /// Kept while "Received as a gift" is on, but saved only for non-gifts.
    var storeID: UUID?
    var madeInCountryCode: String?
    var sizeText = ""
    var priceText = ""
    var purchaseDate = Date.now
    var priorWearCount = 0
    var boughtSecondHand = false
    var isGift = false
    var isFavorite = false
    var isDailyDriver = false
    var isInactive = false
    /// One item for several identical pieces (socks, boxers).
    var isMultiPiece = false
    /// Pieces in the first purchase when the switch is turned on.
    var pieceCount = 5
    /// The item already keeps a pieces log: price and date are managed there.
    var hasPieceLog = false
    /// More than one log entry: the switch can no longer be turned off.
    var pieceLogLocked = false
    /// `ClothingCategory.id`.
    var categoryID: UUID?
    /// `ItemType.id`, one of the category's types.
    var typeID: UUID?
    /// `CareAction.id`s turned on for the item.
    var careActionIDs: Set<UUID> = []
    /// `Occasion.id`s. Empty only until the form fills in the default.
    var occasionIDs: Set<UUID> = []
    var minTempC = -30
    var maxTempC = 35
    var conditions: WeatherConditions = .all
    var notes = ""
    var photo: DraftPhoto?

    /// Patina journal. While on, the form shows the journal's photo instead
    /// of the photo picker.
    var tracksPatina = false
    var hasPatinaEntries = false
    /// How a new journal starts, chosen when tracking is turned on for an
    /// item that has a photo but no entries yet.
    var journalStart: JournalStart?

    enum JournalStart: Equatable {
        /// The current photo becomes the first entry.
        case currentPhoto(date: Date, wears: Int)
        /// The current photo stays until the first journal photo.
        case empty
    }

    /// `Item.id` of the main item when this is an add-on.
    var addOnToID: UUID?
    /// How cold the main item can be worn with this add-on; nil = no change.
    var addOnMinTempC: Int?
    /// The item has add-ons of its own, so it can't become one.
    var hasAddOns = false

    var isAddOn: Bool { addOnToID != nil }

    var isSold = false
    var soldPriceText = ""
    var soldDate = Date.now

    static let tempLowest = -30
    static let tempHighest = 35
    static let tempStep = 5

    init() {}

    init(item: Item) {
        name = item.name
        brandID = item.brand?.id
        storeID = item.store?.id
        madeInCountryCode = item.madeInCountryCode
        sizeText = item.size ?? ""
        priceText = Money.inputText(cents: item.purchasePriceCents)
        purchaseDate = item.purchaseDate
        priorWearCount = item.priorWearCount
        boughtSecondHand = item.boughtSecondHand
        isGift = item.isGift
        isFavorite = item.isFavorite
        isDailyDriver = item.isDailyDriver
        isInactive = item.isInactive
        isMultiPiece = item.isMultiPiece
        let events = item.pieceEvents ?? []
        hasPieceLog = item.isMultiPiece && !events.isEmpty
        pieceLogLocked = item.isMultiPiece && events.count > 1
        categoryID = item.category?.id
        typeID = item.itemType?.id
        careActionIDs = Set((item.enabledCareActions ?? []).map(\.id))
        occasionIDs = Set((item.occasions ?? []).map(\.id))
        minTempC = item.minTempC
        maxTempC = item.maxTempC
        conditions = item.conditions
        notes = item.notes
        photo = DraftPhoto(item: item)
        tracksPatina = item.tracksPatina
        hasPatinaEntries = !(item.patinaEntries ?? []).isEmpty
        addOnToID = item.addOnTo?.id
        addOnMinTempC = item.addOnMinTempC
        hasAddOns = !(item.addOns ?? []).isEmpty
        if let soldDate = item.soldDate {
            isSold = true
            self.soldDate = soldDate
            soldPriceText = Money.inputText(cents: item.soldPriceCents ?? 0)
        }
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    var priceCents: Int? { Money.parseCents(priceText) }
    var soldPriceCents: Int? { Money.parseCents(soldPriceText) }

    var isValid: Bool {
        // A gift's value may be left empty (counts as 0).
        !trimmedName.isEmpty && categoryID != nil && (priceCents != nil || isGift) && (!isSold || soldPriceCents != nil)
    }

    // MARK: Temperature range, in 5° steps, at least 5° wide

    var canLowerMin: Bool { minTempC > Self.tempLowest }
    var canRaiseMin: Bool { minTempC + Self.tempStep <= maxTempC - Self.tempStep }
    var canLowerMax: Bool { maxTempC - Self.tempStep >= minTempC + Self.tempStep }
    var canRaiseMax: Bool { maxTempC < Self.tempHighest }

    mutating func lowerMin() { minTempC = max(Self.tempLowest, minTempC - Self.tempStep) }
    mutating func raiseMin() { if canRaiseMin { minTempC += Self.tempStep } }
    mutating func lowerMax() { if canLowerMax { maxTempC -= Self.tempStep } }
    mutating func raiseMax() { maxTempC = min(Self.tempHighest, maxTempC + Self.tempStep) }

    // MARK: Add-on warmth: below the main item's lowest, in 5° steps

    func canLowerAddOnMin(mainMin: Int) -> Bool { (addOnMinTempC ?? mainMin) - Self.tempStep >= Self.tempLowest }
    func canRaiseAddOnMin(mainMin: Int) -> Bool { addOnMinTempC != nil }

    mutating func lowerAddOnMin(mainMin: Int) {
        guard canLowerAddOnMin(mainMin: mainMin) else { return }
        addOnMinTempC = min(addOnMinTempC ?? mainMin, mainMin) - Self.tempStep
    }

    /// Back up to the main item's own lowest means no change.
    mutating func raiseAddOnMin(mainMin: Int) {
        guard let current = addOnMinTempC else { return }
        let next = current + Self.tempStep
        addOnMinTempC = next >= mainMin ? nil : next
    }

    // MARK: Saving

    /// Writes the draft to `item`. Async because switching between original
    /// and cutout on an existing photo may need a new thumbnail.
    func apply(to item: Item) async {
        item.name = trimmedName
        item.madeInCountryCode = madeInCountryCode
        item.size = BrandRules.cleaned(sizeText)
        item.purchasePriceCents = priceCents ?? 0
        item.purchaseDate = purchaseDate
        item.priorWearCount = max(0, priorWearCount)
        item.boughtSecondHand = boughtSecondHand
        item.isGift = isGift
        item.isFavorite = isFavorite
        // An add-on is worn only with its main item, never by default.
        item.isDailyDriver = isDailyDriver && !isAddOn
        item.addOnMinTempC = isAddOn ? addOnMinTempC : nil
        item.isInactive = isInactive
        item.isMultiPiece = isMultiPiece
        item.minTempC = minTempC
        item.maxTempC = maxTempC
        item.conditions = conditions
        item.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        item.tracksPatina = tracksPatina

        if isSold {
            item.soldDate = soldDate
            item.soldPriceCents = soldPriceCents ?? 0
        } else {
            item.soldDate = nil
            item.soldPriceCents = nil
        }

        guard let photo else {
            item.photoOriginal = nil
            item.photoCutout = nil
            item.thumbnail = nil
            item.usesCutout = false
            item.tintHex = nil
            return
        }

        var thumbnail = photo.chosenThumbnail
        if thumbnail == nil {
            thumbnail = await PhotoProcessor.thumbnail(from: photo.chosen, hasAlpha: photo.usesCutout)
        }
        var tint = photo.chosenTint
        if tint == nil {
            tint = await PhotoProcessor.tintHex(from: photo.chosen)
        }

        if item.photoOriginal != photo.original { item.photoOriginal = photo.original }
        if item.photoCutout != photo.cutout { item.photoCutout = photo.cutout }
        item.usesCutout = photo.usesCutout
        item.thumbnail = thumbnail
        item.tintHex = tint
    }
}
