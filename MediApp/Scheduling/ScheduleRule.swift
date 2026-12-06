import Foundation

/// When a medication is taken. The JSON form ("kind" plus the fields below) is the same as in the API and in
/// fixtures/; the backend's counterpart is MediApp.Scheduling/ScheduleRule.cs.
nonisolated enum ScheduleRule: Hashable {
    case daily(Daily)
    case weekly(Weekly)
    case everyNDays(EveryNDays)
    case interval(Interval)
    case asNeeded(AsNeeded)

    /// Every day at the same times.
    struct Daily: Hashable, Codable {
        var times: [LocalTime]
    }

    /// On the given weekdays at the same times. Weekdays are ISO numbers: 1 is Monday, 7 is Sunday.
    struct Weekly: Hashable, Codable {
        var weekdays: [Int]
        var times: [LocalTime]
    }

    /// Every n days, counted from the schedule's start date.
    struct EveryNDays: Hashable, Codable {
        var n: Int
        var times: [LocalTime]
    }

    /// "Every x hours", counted in real elapsed time. When `maxDosesPerDay` is set, the plan starts again at
    /// `firstDoseAt` every day and stops after that many doses, so the night dose can be left out. A daily limit fixes
    /// the times, so it cannot be combined with `shiftOnLateDose`.
    struct Interval: Hashable, Codable {
        var everyHours: Int
        var firstDoseAt: LocalTime
        var shiftOnLateDose: Bool
        var maxDosesPerDay: Int?
    }

    /// Taken when needed. A limit left out is not written to JSON and is not applied.
    struct AsNeeded: Hashable, Codable {
        var minHoursBetween: Int?
        var maxPerDay: Int?
    }
}

nonisolated extension ScheduleRule: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind
    }

    // The fields sit next to "kind" in the same JSON object, so each case reads them from the same decoder.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "daily": self = .daily(try Daily(from: decoder))
        case "weekly": self = .weekly(try Weekly(from: decoder))
        case "everyNDays": self = .everyNDays(try EveryNDays(from: decoder))
        case "interval": self = .interval(try Interval(from: decoder))
        case "asNeeded": self = .asNeeded(try AsNeeded(from: decoder))
        case let kind:
            let message = "Unknown schedule rule kind '\(kind)'."
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: message)
        }
    }

    func encode(to encoder: Encoder) throws {
        let (kind, fields): (String, any Encodable) = switch self {
        case .daily(let rule): ("daily", rule)
        case .weekly(let rule): ("weekly", rule)
        case .everyNDays(let rule): ("everyNDays", rule)
        case .interval(let rule): ("interval", rule)
        case .asNeeded(let rule): ("asNeeded", rule)
        }
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try fields.encode(to: encoder)
    }
}
