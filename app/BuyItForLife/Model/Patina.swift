import Foundation
import SwiftData

/// One photo in an item's patina journal. Every property is optional or
/// defaulted, as required for CloudKit sync.
@Model
final class PatinaEntry {
    var id: UUID = UUID()
    /// When the photo was taken; never in the future.
    var date: Date = Date.now
    /// Wears by that date: calculated when added, editable.
    var wearCount: Int = 0
    var note: String = ""
    var createdAt: Date = Date.now

    // Photo, stored like `Item`'s.
    @Attribute(.externalStorage) var photoOriginal: Data?
    @Attribute(.externalStorage) var photoCutout: Data?
    @Attribute(.externalStorage) var thumbnail: Data?
    var usesCutout: Bool = false
    var tintHex: String?

    var item: Item?

    init(date: Date, wearCount: Int, note: String = "") {
        self.date = date
        self.wearCount = wearCount
        self.note = note
    }
}

extension PatinaEntry {
    /// Full-size data of the chosen version.
    var chosenPhoto: Data? { usesCutout ? (photoCutout ?? photoOriginal) : photoOriginal }

    func imageContent(name: String, iconName: String, full: Bool = false) -> ItemImageContent {
        ItemImageContent(imageData: full ? chosenPhoto : thumbnail, isCutout: usesCutout, tintHex: tintHex,
                         name: name, iconName: iconName)
    }

    /// Copies a photo from the item form or the patina sheet.
    func setPhoto(_ photo: DraftPhoto) {
        photoOriginal = photo.original
        photoCutout = photo.cutout
        usesCutout = photo.usesCutout
        thumbnail = photo.chosenThumbnail
        tintHex = photo.chosenTint
    }

    /// Copies the item's current photo, to start a journal with it.
    func copyPhoto(from item: Item) {
        photoOriginal = item.photoOriginal
        photoCutout = item.photoCutout
        usesCutout = item.usesCutout
        thumbnail = item.thumbnail
        tintHex = item.tintHex
    }
}

extension Item {
    /// Journal entries, oldest first.
    var patinaJournal: [PatinaEntry] {
        (patinaEntries ?? []).sorted { $0.date != $1.date ? $0.date < $1.date : $0.createdAt < $1.createdAt }
    }

    /// Makes the newest journal photo the item's photo, so every list shows
    /// it. Only while tracking; turning it off keeps whatever photo it has.
    func applyLatestPatinaPhoto() {
        guard tracksPatina, let latest = patinaJournal.last, latest.photoOriginal != nil else { return }
        if photoOriginal != latest.photoOriginal { photoOriginal = latest.photoOriginal }
        if photoCutout != latest.photoCutout { photoCutout = latest.photoCutout }
        usesCutout = latest.usesCutout
        thumbnail = latest.thumbnail
        tintHex = latest.tintHex
    }

    /// Wears by the end of `date`, from the log and the "Worn so far" guess.
    func patinaWears(at date: Date, calendar: Calendar = .current) -> Int {
        PatinaMath.wears(at: date, loggedDayKeys: loggedDayKeys, priorWearCount: priorWearCount,
                         purchaseDate: purchaseDate, createdAt: createdAt, calendar: calendar)
    }
}

nonisolated enum PatinaMath {
    /// Wears by the end of `date`: logged days up to and including it, plus
    /// the "Worn so far" guess. That guess covers the time before the item was
    /// added, so it counts in full from then and is spread evenly between
    /// purchase and adding before that.
    static func wears(at date: Date, loggedDayKeys: Set<String>, priorWearCount: Int, purchaseDate: Date,
                      createdAt: Date, calendar: Calendar = .current) -> Int {
        let key = DayKey.make(for: date, calendar: calendar)
        let logged = loggedDayKeys.count { $0 <= key }
        let day = calendar.startOfDay(for: date)
        let added = calendar.startOfDay(for: createdAt)
        let bought = calendar.startOfDay(for: purchaseDate)
        let prior: Int
        if priorWearCount <= 0 || day <= bought {
            prior = 0
        } else if day >= added {
            prior = priorWearCount
        } else {
            let whole = calendar.dateComponents([.day], from: bought, to: added).day ?? 0
            let part = calendar.dateComponents([.day], from: bought, to: day).day ?? 0
            prior = whole > 0 ? Int((Double(priorWearCount) * Double(part) / Double(whole)).rounded()) : priorWearCount
        }
        return logged + prior
    }

    /// The nudge for a new photo: this many wears since the last one, or half
    /// a year with at least `minimumWearsForTime` wears.
    static let nudgeWears = 50
    static let nudgeMonths = 6
    static let minimumWearsForTime = 10
}
