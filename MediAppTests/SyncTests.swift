import Foundation
import GRDB
import Testing
@testable import MediApp

struct SyncTests {
    // 2026-12-20 10:00 UTC
    private let ten = Date(timeIntervalSince1970: 1_797_760_800)
    private var eleven: Date { ten.addingTimeInterval(3600) }
    private var noon: Date { ten.addingTimeInterval(7200) }

    @Test func aPulledCopyReplacesWhatThePhoneHasSentButNotANewerUnsentEdit() {
        #expect(!keepsLocal(updatedAt: ten, serverUpdatedAt: ten, deletedAt: nil, pulledUpdatedAt: eleven, pulledDeletedAt: nil))
        #expect(keepsLocal(updatedAt: noon, serverUpdatedAt: ten, deletedAt: nil, pulledUpdatedAt: eleven, pulledDeletedAt: nil))
        #expect(!keepsLocal(updatedAt: eleven, serverUpdatedAt: ten, deletedAt: nil, pulledUpdatedAt: noon, pulledDeletedAt: nil))
        // The phone's own row coming back.
        #expect(!keepsLocal(updatedAt: eleven, serverUpdatedAt: ten, deletedAt: nil, pulledUpdatedAt: eleven, pulledDeletedAt: nil))
    }

    @Test func aDeletionWinsEitherWay() {
        #expect(!keepsLocal(updatedAt: noon, serverUpdatedAt: ten, deletedAt: nil, pulledUpdatedAt: eleven, pulledDeletedAt: eleven))
        #expect(keepsLocal(updatedAt: eleven, serverUpdatedAt: ten, deletedAt: eleven, pulledUpdatedAt: noon, pulledDeletedAt: nil))
    }

    @Test func aPlanChangedOnOnePhoneIsLeftAsItIs() {
        let first = schedule("a", start: "2026-12-01", end: "2026-12-19", created: ten)
        let second = schedule("b", start: "2026-12-20", created: eleven)

        #expect(tidyPlans([first, second], now: noon).isEmpty)
    }

    @Test func whenTwoPhonesChangedAPlanTheNewestChangeHoldsFromItsStart() throws {
        let old = schedule("a", start: "2026-12-01", end: "2026-12-20", created: ten)
        let fromToday = schedule("b", start: "2026-12-21", created: eleven)
        let fromTomorrow = schedule("c", start: "2026-12-22", created: noon)

        let tidied = try #require(tidyPlans([old, fromToday, fromTomorrow], now: noon).only)

        #expect(tidied.id == "b")
        #expect(tidied.endDate?.description == "2026-12-21")
    }

    @Test func anOlderChangeStartingTheSameDayOrLaterGoesAndTiesGoByID() throws {
        let later = schedule("b", start: "2026-12-22", created: eleven)
        let newest = schedule("c", start: "2026-12-21", created: noon)
        #expect(try #require(tidyPlans([later, newest], now: noon).only).deletedAt == noon)

        let one = schedule("a", start: "2026-12-21", created: noon)
        let other = schedule("b", start: "2026-12-21", created: noon)
        #expect(try #require(tidyPlans([other, one], now: noon).only).id == "a")
    }

    @Test(arguments: [
        ("2026-12-20T10:00:00Z", Int64(1_797_760_800_000)),
        ("2026-12-20T10:00:00+00:00", 1_797_760_800_000),
        ("2026-12-20T10:00:00.123+00:00", 1_797_760_800_123),
        ("2026-12-20T10:00:00.1234567+00:00", 1_797_760_800_123),
        ("2026-12-20T13:00:00.5+03:00", 1_797_760_800_500),
    ])
    func timesFromTheApiReadToTheMillisecond(text: String, milliseconds: Int64) throws {
        #expect(try #require(SyncJSON.parse(text)).milliseconds == milliseconds)
    }

    @Test func aTimeWithOtherDigitsIsNotATime() {
        #expect(SyncJSON.parse("2026-12-20T10:00:00.١٢٣+00:00") == nil)
    }

    @Test func aPageFromTheApiReadsIntoTheTablesRows() throws {
        let page = try SyncJSON.decoder.decode(Changes.self, from: Data("""
            {
              "medications": [{ "id": "m", "name": "Parol", "form": "tablet", "strength": null, "notes": null, "color": null,
                "expiryDate": "2027-01-31", "openedOn": null, "discardDaysAfterOpening": null, "archivedAt": null,
                "createdAt": "2026-12-20T10:00:00.123+00:00", "updatedAt": "2026-12-20T10:00:00.123+00:00", "deletedAt": null }],
              "schedules": [{ "id": "s", "medicationId": "m", "startDate": "2026-12-01", "endDate": null, "doseAmount": 0.5,
                "doseUnit": "tablet", "instructions": null, "rule": { "kind": "daily", "times": ["08:00"] },
                "createdAt": "2026-12-20T10:00:00+00:00", "updatedAt": "2026-12-20T10:00:00+00:00", "deletedAt": null }],
              "doseEvents": [{ "id": "e", "medicationId": "m", "scheduleId": "s", "scheduledFor": "2026-12-20T05:00:00+00:00",
                "action": "taken", "occurredAt": "2026-12-20T05:10:00+00:00", "previousEventId": null, "source": "notification",
                "createdAt": "2026-12-20T05:10:00+00:00" }],
              "appointments": [],
              "cursor": 4,
              "hasMore": false
            }
            """.utf8))

        let medication = try #require(page.medications.only).medication(profileId: "p")
        #expect(medication.form == .tablet)
        #expect(medication.updatedAt.milliseconds == 1_797_760_800_123)
        #expect(medication.serverUpdatedAt == medication.updatedAt)
        #expect(try #require(page.schedules.only).schedule.doseAmount == 0.5)
        #expect(try #require(page.doseEvents.only).doseEvent(profileId: "p").synced)
        #expect(page.cursor == 4)
    }

    @Test func aPushedRowHasTheApisNamesAndMillisecondTimes() throws {
        let appointment = Appointment(id: "a", profileId: "p", title: "Diş", startsAt: ten, createdAt: ten, updatedAt: ten.addingTimeInterval(0.1234))

        let json = try #require(String(data: SyncJSON.encoder.encode(
            Push(medications: [], schedules: [], doseEvents: [], appointments: [appointment])
        ), encoding: .utf8))

        #expect(json.contains(#""updatedAt":"2026-12-20T10:00:00.123Z""#))
        // The API requires the list even when it's empty.
        #expect(json.contains(#""reminders":[]"#))
    }

    @Test func aSentRowComingBackFromTheServerCountsAsSentAgainAndAgain() throws {
        let database = try AppDatabase(DatabaseQueue())
        // Microseconds, as a fresh edit has them.
        let parol = Medication(id: "m", profileId: "p", name: "Parol", form: .tablet, createdAt: .now, updatedAt: .now)
        try database.queue.write { try parol.insert($0) }
        #expect(try database.unsentRows().medications.count == 1)

        for _ in 1...3 {
            // What the phone sends is what the server stores and sends back.
            let stored = try #require(try database.queue.read { try Medication.fetchOne($0, key: "m") })
            let echo = try SyncJSON.decoder.decode(MedicationRow.self, from: SyncJSON.encoder.encode(stored))
            try database.apply(changes(medications: [echo]), profileId: "p", now: .now)
            #expect(try database.unsentRows().medications.isEmpty)
        }
    }

    @Test func aPulledRowLandsUnlessThePhonesUnsentEditIsNewer() throws {
        let database = try AppDatabase(DatabaseQueue())
        try database.queue.write { db in
            try Medication(id: "sent", profileId: "p", name: "Phone", form: .tablet, createdAt: ten, updatedAt: ten, serverUpdatedAt: ten).insert(db)
            try Medication(id: "unsent", profileId: "p", name: "Phone", form: .tablet, createdAt: ten, updatedAt: noon, serverUpdatedAt: ten).insert(db)
        }

        try database.apply(changes(medications: [row("sent", "Server", eleven), row("unsent", "Server", eleven)]), profileId: "p", now: noon)

        try database.queue.read { db in
            #expect(try Medication.fetchOne(db, key: "sent")?.name == "Server")
            let unsent = try #require(try Medication.fetchOne(db, key: "unsent"))
            // Sent again next time, now against the server's newer copy.
            #expect(unsent.name == "Phone")
            #expect(unsent.serverUpdatedAt?.milliseconds == eleven.milliseconds)
        }
    }

    @Test func aDoseAnotherPhoneMarkedFirstReplacesThisPhonesUnsentMark() throws {
        let database = try AppDatabase(DatabaseQueue())
        let dose = ten
        try database.queue.write { db in
            try Medication(id: "m", profileId: "p", name: "Parol", form: .tablet, createdAt: ten, updatedAt: ten, serverUpdatedAt: ten).insert(db)
            try schedule("s", start: "2026-12-01", created: ten, medicationId: "m").insert(db)
            try DoseEvent(id: "here", profileId: "p", medicationId: "m", scheduleId: "s", scheduledFor: dose, action: .skipped,
                          occurredAt: ten, source: .app, createdAt: ten).insert(db)
        }
        let there = try SyncJSON.decoder.decode(DoseEventRow.self, from: Data("""
            { "id": "there", "medicationId": "m", "scheduleId": "s", "scheduledFor": "\(SyncJSON.encoder.dateString(dose))",
              "action": "taken", "occurredAt": "2026-12-20T10:00:00Z", "source": "app", "createdAt": "2026-12-20T10:00:00Z" }
            """.utf8))

        try database.apply(changes(doseEvents: [there]), profileId: "p", now: noon)

        let kept = try #require(try database.queue.read { try DoseEvent.fetchAll($0) }.only)
        #expect(kept.id == "there")
        #expect(kept.synced)
    }

    @Test func anotherAccountsRecordsLeaveThePhone() throws {
        let database = try AppDatabase(DatabaseQueue())
        try database.queue.write { db in
            try Medication(id: "m", profileId: "p", name: "Parol", form: .tablet, createdAt: ten, updatedAt: ten).insert(db)
            try Appointment(id: "a", profileId: "p", title: "Diş", startsAt: ten, createdAt: ten, updatedAt: ten).insert(db)
        }

        try database.deleteAllRecords()

        #expect(try !database.hasRecords())
    }

    private func schedule(_ id: String, start: String, end: String? = nil, created: Date, medicationId: String = "m") -> Schedule {
        Schedule(
            id: id, medicationId: medicationId, startDate: day(start), endDate: end.map(day), doseAmount: 1,
            doseUnit: "tablet", rule: .daily(.init(times: [LocalTime(hour: 8, minute: 0)])), createdAt: created, updatedAt: created
        )
    }

    private func row(_ id: String, _ name: String, _ updatedAt: Date) throws -> MedicationRow {
        try SyncJSON.decoder.decode(MedicationRow.self, from: SyncJSON.encoder.encode(
            Medication(id: id, profileId: "p", name: name, form: .tablet, createdAt: ten, updatedAt: updatedAt)
        ))
    }

    private func changes(medications: [MedicationRow] = [], doseEvents: [DoseEventRow] = []) -> Changes {
        Changes(medications: medications, schedules: [], doseEvents: doseEvents, appointments: [], cursor: 0, hasMore: false)
    }
}

private func day(_ text: String) -> LocalDate {
    let parts = text.split(separator: "-").map { Int($0)! }
    return LocalDate(year: parts[0], month: parts[1], day: parts[2])
}

private extension Array {
    var only: Element? { count == 1 ? first : nil }
}

private extension JSONEncoder {
    func dateString(_ date: Date) throws -> String {
        try String(decoding: encode([date]), as: UTF8.self).trimmingCharacters(in: CharacterSet(charactersIn: "[]\""))
    }
}
