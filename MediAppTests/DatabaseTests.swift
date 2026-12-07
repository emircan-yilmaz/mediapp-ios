import Foundation
import GRDB
import Testing
@testable import MediApp

struct DatabaseTests {
    @Test func aMedicationAndItsScheduleComeBackAsWritten() throws {
        let database = try AppDatabase(DatabaseQueue())
        let medication = medication()
        let schedule = schedule(of: medication.id)
        try database.queue.write { db in
            try medication.insert(db)
            try schedule.insert(db)
        }

        try database.queue.read { db in
            #expect(try Medication.fetchOne(db, key: medication.id) == medication)
            #expect(try Schedule.fetchOne(db, key: schedule.id) == schedule)
            // The day is plain text and the rule the same JSON as the API's, as on the other platforms.
            let row = try #require(try Row.fetchOne(db, sql: "SELECT startDate, rule FROM schedules"))
            #expect(row["startDate"] == "2026-12-01")
            let rule: String? = row["rule"]
            #expect(rule == #"{"everyHours":8,"firstDoseAt":"12:00","kind":"interval","maxDosesPerDay":3,"#
                + #""shiftOnLateDose":false}"#)
        }
    }

    @Test func aScheduleNeedsItsMedication() throws {
        let database = try AppDatabase(DatabaseQueue())
        #expect(throws: DatabaseError.self) {
            try database.queue.write { try schedule(of: newId()).insert($0) }
        }
    }

    @Test func deletingOnlyMarksTheMedicationAndItsSchedules() throws {
        let database = try AppDatabase(DatabaseQueue())
        let medication = medication()
        let schedule = schedule(of: medication.id)
        try database.queue.write { db in
            try medication.insert(db)
            try schedule.insert(db)
        }

        try database.delete(medication)

        try database.queue.read { db in
            let m = try #require(try Medication.fetchOne(db, key: medication.id))
            let s = try #require(try Schedule.fetchOne(db, key: schedule.id))
            #expect(m.deletedAt != nil)
            #expect(m.updatedAt == m.deletedAt)
            #expect(s.deletedAt == m.deletedAt)
            #expect(s.updatedAt == m.deletedAt)
        }
    }

    @Test func aDoseEventComesBackAsWrittenAndADoseIsAnsweredOnce() throws {
        let database = try AppDatabase(DatabaseQueue())
        let medication = medication()
        let schedule = schedule(of: medication.id)
        let event = DoseEvent(
            id: newId(), profileId: medication.profileId, medicationId: medication.id, scheduleId: schedule.id,
            scheduledFor: now, action: .taken, occurredAt: now + 420, source: .app, createdAt: now + 420
        )
        try database.queue.write { db in
            try medication.insert(db)
            try schedule.insert(db)
            try event.insert(db)
        }

        try database.queue.read { db in
            #expect(try DoseEvent.fetchOne(db, key: event.id) == event)
            // The API's names, as for the medication's form.
            let row = try #require(try Row.fetchOne(db, sql: "SELECT action, source FROM dose_events"))
            #expect(row["action"] == "taken")
            #expect(row["source"] == "app")
        }
        // A button tapped twice must not answer the same dose twice.
        var again = event
        again.id = newId()
        #expect(throws: DatabaseError.self) {
            try database.queue.write { try again.insert($0) }
        }
    }

    @Test func idsAreVersion7WithTheTimeFirst() throws {
        let id = newId()
        #expect(UUID(uuidString: id) != nil)
        #expect(id == id.lowercased())
        #expect(Array(id)[14] == "7")
        #expect("89ab".contains(Array(id)[19]))
        let milliseconds = try #require(UInt64(id.prefix(13).replacing("-", with: ""), radix: 16))
        #expect(abs(Double(milliseconds) / 1000 - Date.now.timeIntervalSince1970) < 5)
    }
}

// Whole seconds: the database keeps instants to the millisecond.
private let now = Date(timeIntervalSince1970: 1_796_000_000)

private func medication() -> Medication {
    Medication(
        id: newId(), profileId: newId(), name: "Parol", strength: "500 mg", form: .tablet, notes: nil, color: nil,
        expiryDate: LocalDate(year: 2027, month: 3, day: 1), openedOn: nil, discardDaysAfterOpening: nil,
        archivedAt: nil, createdAt: now, updatedAt: now, deletedAt: nil
    )
}

private func schedule(of medicationId: String) -> Schedule {
    let rule = ScheduleRule.Interval(
        everyHours: 8, firstDoseAt: LocalTime(hour: 12, minute: 0), shiftOnLateDose: false, maxDosesPerDay: 3
    )
    return Schedule(
        id: newId(), medicationId: medicationId, startDate: LocalDate(year: 2026, month: 12, day: 1), endDate: nil,
        doseAmount: 1, doseUnit: "tablet", instructions: "Tok karnına", rule: .interval(rule),
        createdAt: now, updatedAt: now, deletedAt: nil
    )
}
