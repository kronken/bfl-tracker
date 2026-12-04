import Foundation

/// A calendar day stored as "yyyy-MM-dd". A day stays the same day even if the
/// user later changes time zone.
nonisolated enum DayKey {
    static func make(for date: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Start of the day in `calendar`'s time zone, or nil for a malformed key.
    static func date(from key: String, calendar: Calendar = .current) -> Date? {
        let parts = key.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}

/// Keeps Today on today when the date changes while the app is open or in
/// the background overnight.
nonisolated enum DayRollover {
    /// The day Today should show now, or nil to keep `selected`.
    /// - Parameters:
    ///   - selected: the day on screen.
    ///   - lastSeenToday: the start of "today" when the app last checked.
    ///   - now: the current time.
    static func day(selected: Date, lastSeenToday: Date, now: Date, calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        // A new day started since the last check: show it, even if an older
        // day was picked yesterday.
        if today != lastSeenToday, selected != today { return today }
        // The selected day is in the future, e.g. after a time zone change.
        if selected > today { return today }
        return nil
    }
}
