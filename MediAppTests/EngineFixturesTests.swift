import Foundation
import Testing
@testable import MediApp

/// The engine against the fixtures shared with the backend and Android, one test case per file.
struct EngineFixturesTests {
    @Test func fixturesAreFound() {
        #expect(fixtureNames("schedules").count == 22)
        #expect(fixtureNames("as-needed").count == 10)
    }

    @Test(arguments: fixtureNames("schedules"))
    func schedule(_ name: String) throws {
        let c = try fixture(ScheduleCase.self, "schedules", name)
        let zone = try #require(TimeZone(identifier: c.timeZone))
        let actual = c.schedule.rule.occurrences(
            startDate: c.schedule.startDate,
            endDate: c.schedule.endDate,
            zone: zone,
            from: c.from,
            to: c.to,
            takenAt: Dictionary(uniqueKeysWithValues: (c.taken ?? []).map { ($0.scheduledFor, $0.takenAt) })
        )
        // Compared as local time and offset, so a failure reads like the file.
        let local = { (dates: [Date]) in dates.map { $0.formatted(Date.ISO8601FormatStyle(timeZone: zone)) } }
        #expect(local(actual) == local(c.expected))
    }

    @Test(arguments: fixtureNames("as-needed"))
    func asNeeded(_ name: String) throws {
        let c = try fixture(AsNeededCase.self, "as-needed", name)
        guard case .asNeeded(let rule) = c.rule else {
            Issue.record("The rule is not asNeeded")
            return
        }
        let e = c.expected
        let expected = AsNeededStatus(
            lastTakenAt: e.lastTakenAt,
            nextAllowedAt: e.nextAllowedAt,
            takenInLast24Hours: e.takenInLast24Hours,
            canTakeNow: e.canTakeNow
        )
        #expect(rule.status(at: c.now, takenAt: c.takenAt) == expected)
    }

    /// Writing a rule gives back the JSON it was read from, field for field: a limit left out stays out.
    @Test(arguments: ["schedules", "as-needed"].flatMap { folder in fixtureNames(folder).map { (folder, $0) } })
    func ruleSurvivesARoundTrip(folder: String, name: String) throws {
        let root = try #require(JSONSerialization.jsonObject(with: fixtureData(folder, name)) as? [String: Any])
        let original = try #require((root["schedule"] as? [String: Any])?["rule"] ?? root["rule"])
        let rule = try JSONDecoder().decode(ScheduleRule.self, from: JSONSerialization.data(withJSONObject: original))
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let written = try encoder.encode(rule)
        let read = try JSONSerialization.data(withJSONObject: original, options: .sortedKeys)
        #expect(String(decoding: written, as: UTF8.self) == String(decoding: read, as: UTF8.self))
    }
}

// shortcut: the fixtures are read from the repository, which only the simulator can reach (it reads the Mac's files);
// copy them into the test bundle if the tests ever run on a device.
private let fixturesFolder = URL(filePath: #filePath)
    .deletingLastPathComponent()
    .deletingLastPathComponent()
    .appending(path: "fixtures")

private func fixtureNames(_ folder: String) -> [String] {
    let path = fixturesFolder.appending(path: folder).path(percentEncoded: false)
    let names = (try? FileManager.default.contentsOfDirectory(atPath: path)) ?? []
    return names.filter { $0.hasSuffix(".json") }.sorted()
}

private func fixtureData(_ folder: String, _ name: String) throws -> Data {
    try Data(contentsOf: fixturesFolder.appending(path: "\(folder)/\(name)"))
}

private func fixture<Case: Decodable>(_ type: Case.Type, _ folder: String, _ name: String) throws -> Case {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    return try decoder.decode(type, from: fixtureData(folder, name))
}

private struct ScheduleCase: Decodable {
    struct Schedule: Decodable {
        let startDate: LocalDate
        let endDate: LocalDate?
        let rule: ScheduleRule
    }

    struct Taken: Decodable {
        let scheduledFor: Date
        let takenAt: Date
    }

    let timeZone: String
    let schedule: Schedule
    let from: LocalDate
    let to: LocalDate
    let taken: [Taken]?
    let expected: [Date]
}

private struct AsNeededCase: Decodable {
    struct Expected: Decodable {
        let lastTakenAt: Date?
        let nextAllowedAt: Date?
        let takenInLast24Hours: Int
        let canTakeNow: Bool?
    }

    let rule: ScheduleRule
    let takenAt: [Date]
    let now: Date
    let expected: Expected
}
