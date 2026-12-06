import Foundation

/// A time of day, like 08:00, with no date and no time zone. Schedule rules use hours and minutes only.
nonisolated struct LocalTime: Hashable, Comparable {
    let hour: Int
    let minute: Int

    static func < (a: LocalTime, b: LocalTime) -> Bool {
        (a.hour, a.minute) < (b.hour, b.minute)
    }
}

nonisolated extension LocalTime {
    /// The clock time of `date` in `zone`.
    init(_ date: Date, in zone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        self.init(hour: parts.hour!, minute: parts.minute!)
    }
}

/// "08:00", the form schedule rules use in JSON.
nonisolated extension LocalTime: Codable, CustomStringConvertible {
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let match = text.wholeMatch(of: /(\d{2}):(\d{2})/),
              let hour = Int(match.1), let minute = Int(match.2), hour < 24, minute < 60
        else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "'\(text)' is not an HH:mm time.")
        }
        self.init(hour: hour, minute: minute)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }

    var description: String {
        String(format: "%02d:%02d", hour, minute)
    }
}
