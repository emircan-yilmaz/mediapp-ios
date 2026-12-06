import Foundation

/// A day on the calendar, like 2026-12-01, with no time of day and no time zone. Date cannot stand in for it: a Date is
/// an instant, and the same instant falls on different days in different time zones.
nonisolated struct LocalDate: Hashable, Comparable {
    let year: Int
    let month: Int
    let day: Int

    static func < (a: LocalDate, b: LocalDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

nonisolated extension LocalDate {
    /// The day `date` falls on in `zone`.
    init(_ date: Date, in zone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    /// Today on this phone.
    static var today: LocalDate {
        LocalDate(.now, in: .current)
    }

    /// The day `days` later, or earlier when negative.
    func adding(days: Int) -> LocalDate {
        LocalDate(Self.utc.date(byAdding: .day, value: days, to: midnightUTC)!, in: .gmt)
    }

    /// Whole days from this day to `other`; negative when `other` comes first.
    func days(to other: LocalDate) -> Int {
        Self.utc.dateComponents([.day], from: midnightUTC, to: other.midnightUTC).day!
    }

    /// 1 is Monday and 7 is Sunday, as in the schedule rules. Calendar counts from 1 = Sunday.
    var isoWeekday: Int {
        (Self.utc.component(.weekday, from: midnightUTC) + 5) % 7 + 1
    }

    /// The instant `time` happens on this day in `zone`. A time skipped by a daylight saving change moves forward by
    /// the length of the gap (02:30 becomes 03:30), and a time that happens twice is taken the first time.
    func at(_ time: LocalTime, in zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)
        // Foundation resolves skipped and repeated times this way on its own; the fixtures check that it still does.
        return calendar.date(from: parts)!
    }

    /// The first instant of this day in `zone`.
    func startOfDay(in zone: TimeZone) -> Date {
        at(LocalTime(hour: 0, minute: 0), in: zone)
    }

    // Day arithmetic happens at midnight UTC, where every day is exactly 24 hours long.
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private var midnightUTC: Date {
        Self.utc.date(from: DateComponents(year: year, month: month, day: day))!
    }
}

/// "2026-12-01", the form the API and the fixtures use.
nonisolated extension LocalDate: Codable, CustomStringConvertible {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        let invalid = DecodingError.dataCorruptedError(
            in: container, debugDescription: "'\(text)' is not a yyyy-MM-dd date.")
        guard let match = text.wholeMatch(of: /(\d{4})-(\d{2})-(\d{2})/),
              let year = Int(match.1), let month = Int(match.2), let day = Int(match.3)
        else { throw invalid }
        let date = LocalDate(year: year, month: month, day: day)
        // Calendar rolls a day that does not exist (2026-02-30) over into the next month instead of failing.
        guard LocalDate(date.midnightUTC, in: .gmt) == date else { throw invalid }
        self = date
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    var description: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }
}
