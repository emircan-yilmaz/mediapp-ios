import Foundation

nonisolated enum ScheduleRule: Hashable {
    case daily(Daily)
    case weekly(Weekly)
    case everyNDays(EveryNDays)
    case interval(Interval)
    case asNeeded(AsNeeded)

    struct Daily: Hashable, Codable {
        var times: [LocalTime]
    }

    // ISO weekdays, 1 is Monday.
    struct Weekly: Hashable, Codable {
        var weekdays: [Int]
        var times: [LocalTime]
    }

    struct EveryNDays: Hashable, Codable {
        var n: Int
        var times: [LocalTime]
    }

    struct Interval: Hashable, Codable {
        var everyHours: Int
        var firstDoseAt: LocalTime
        var shiftOnLateDose: Bool
        var maxDosesPerDay: Int?
    }

    // A nil limit is left out of the JSON and not applied.
    struct AsNeeded: Hashable, Codable {
        var minHoursBetween: Int?
        var maxPerDay: Int?
    }
}

nonisolated extension ScheduleRule: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind
    }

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
