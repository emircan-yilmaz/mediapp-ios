import Foundation

// Not Date, since one instant falls on different days in different time zones.
nonisolated struct LocalDate: Hashable, Comparable {
    let year: Int
    let month: Int
    let day: Int

    static func < (a: LocalDate, b: LocalDate) -> Bool {
        (a.year, a.month, a.day) < (b.year, b.month, b.day)
    }
}

nonisolated extension LocalDate {
    init(_ date: Date, in zone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    static var today: LocalDate {
        LocalDate(.now, in: .current)
    }

    func adding(days: Int) -> LocalDate {
        LocalDate(Self.utc.date(byAdding: .day, value: days, to: midnightUTC)!, in: .gmt)
    }

    func days(to other: LocalDate) -> Int {
        Self.utc.dateComponents([.day], from: midnightUTC, to: other.midnightUTC).day!
    }

    // ISO, 1 is Monday. Calendar counts from 1 = Sunday.
    var isoWeekday: Int {
        (Self.utc.component(.weekday, from: midnightUTC) + 5) % 7 + 1
    }

    func at(_ time: LocalTime, in zone: TimeZone) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = DateComponents(year: year, month: month, day: day, hour: time.hour, minute: time.minute)
        // Foundation moves a DST-skipped time forward and takes a repeated one the first time.
        return calendar.date(from: parts)!
    }

    func startOfDay(in zone: TimeZone) -> Date {
        at(LocalTime(hour: 0, minute: 0), in: zone)
    }

    // Day math at midnight UTC, where every day is 24 hours.
    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private var midnightUTC: Date {
        Self.utc.date(from: DateComponents(year: year, month: month, day: day))!
    }
}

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
        // Calendar rolls 2026-02-30 into March instead of failing.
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
