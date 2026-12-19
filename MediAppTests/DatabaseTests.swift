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
            let row = try #require(try Row.fetchOne(db, sql: "SELECT action, source FROM dose_events"))
            #expect(row["action"] == "taken")
            #expect(row["source"] == "app")
        }
        var again = event
        again.id = newId()
        #expect(throws: DatabaseError.self) {
            try database.queue.write { try again.insert($0) }
        }
    }

    @Test func anAppointmentComesBackAsWrittenWithItsRemindersAsJson() throws {
        let database = try AppDatabase(DatabaseQueue())
        let appointment = Appointment(
            id: newId(), profileId: newId(), seriesId: "series", title: "Göz kontrolü",
            location: "Şehir Hastanesi, 2. kat", notes: "Aç karnına", startsAt: now,
            reminders: [
                AppointmentReminder(minutesBefore: 1440, kind: .notification),
                AppointmentReminder(minutesBefore: 60, kind: .alarm),
            ],
            createdAt: now, updatedAt: now
        )
        try database.save([appointment])

        try database.queue.read { db in
            #expect(try Appointment.fetchOne(db, key: appointment.id) == appointment)
            let row = try #require(try Row.fetchOne(db, sql: "SELECT reminders FROM appointments"))
            let reminders: String? = row["reminders"]
            #expect(
                reminders
                    == #"[{"kind":"notification","minutesBefore":1440},{"kind":"alarm","minutesBefore":60}]"#
            )
        }
    }

    @Test func deletingAnAppointmentMarksItAndDeletingASeriesKeepsEarlierOnes() throws {
        let database = try AppDatabase(DatabaseQueue())
        let first = Appointment(
            id: "a1", profileId: "p", seriesId: "a1", title: "Aşı", startsAt: now, createdAt: now, updatedAt: now
        )
        let second = Appointment(
            id: "a2", profileId: "p", seriesId: "a1", title: "Aşı", startsAt: now + 7 * 86_400,
            createdAt: now, updatedAt: now
        )
        let third = Appointment(
            id: "a3", profileId: "p", seriesId: "a1", title: "Aşı", startsAt: now + 14 * 86_400,
            createdAt: now, updatedAt: now
        )
        let other = Appointment(
            id: "b1", profileId: "p", title: "Kontrol", startsAt: now + 86_400, createdAt: now, updatedAt: now
        )
        try database.save([first, second, third, other])

        let later = now.addingTimeInterval(60)
        try database.deleteSeries(from: "a1", startsAt: second.startsAt, now: later)
        try database.queue.read { db in
            let a1 = try #require(try Appointment.fetchOne(db, key: "a1"))
            let a2 = try #require(try Appointment.fetchOne(db, key: "a2"))
            let a3 = try #require(try Appointment.fetchOne(db, key: "a3"))
            let b1 = try #require(try Appointment.fetchOne(db, key: "b1"))
            #expect(a1.deletedAt == nil)
            #expect(a2.deletedAt == later && a2.updatedAt == later)
            #expect(a3.deletedAt == later && a3.updatedAt == later)
            #expect(b1.deletedAt == nil)
        }

        try database.delete(first)
        try database.queue.read { db in
            let a1 = try #require(try Appointment.fetchOne(db, key: "a1"))
            #expect(a1.deletedAt != nil)
            #expect(a1.updatedAt == a1.deletedAt)
        }
    }

    @Test func archivingAndReplacingASeriesStartsAtTheEditedRow() throws {
        let database = try AppDatabase(DatabaseQueue())
        let first = Appointment(
            id: "a1", profileId: "p", seriesId: "a1", title: "Aşı", startsAt: now, createdAt: now, updatedAt: now
        )
        let second = Appointment(
            id: "a2", profileId: "p", seriesId: "a1", title: "Aşı", startsAt: now + 7 * 86_400,
            createdAt: now, updatedAt: now
        )
        let third = Appointment(
            id: "a3", profileId: "p", seriesId: "a1", title: "Aşı", startsAt: now + 14 * 86_400,
            createdAt: now, updatedAt: now
        )
        let other = Appointment(
            id: "b1", profileId: "p", title: "Kontrol", startsAt: now + 86_400, createdAt: now, updatedAt: now
        )
        try database.save([first, second, third, other])

        let archived = try database.setArchived(second, archived: true, later: true)
        #expect(archived.archivedAt != nil)
        try database.queue.read { db in
            let a1 = try #require(try Appointment.fetchOne(db, key: "a1"))
            let a2 = try #require(try Appointment.fetchOne(db, key: "a2"))
            let a3 = try #require(try Appointment.fetchOne(db, key: "a3"))
            let b1 = try #require(try Appointment.fetchOne(db, key: "b1"))
            #expect(a1.archivedAt == nil)
            #expect(a2.archivedAt != nil && a2.archivedAt == a3.archivedAt)
            #expect(a2.updatedAt == a2.archivedAt && a3.updatedAt == a3.archivedAt)
            #expect(b1.archivedAt == nil)
        }

        let later = now.addingTimeInterval(60)
        var edited = second
        edited.title = "Kontrol"
        edited.updatedAt = later
        try database.replaceSeriesFrom(seriesId: "a1", from: second.startsAt, rows: [edited], now: later)
        try database.queue.read { db in
            let a1 = try #require(try Appointment.fetchOne(db, key: "a1"))
            let a2 = try #require(try Appointment.fetchOne(db, key: "a2"))
            let a3 = try #require(try Appointment.fetchOne(db, key: "a3"))
            let b1 = try #require(try Appointment.fetchOne(db, key: "b1"))
            #expect(a1.deletedAt == nil && a1.title == "Aşı")
            #expect(a2.deletedAt == nil && a2.title == "Kontrol" && a2.updatedAt == later)
            #expect(a3.deletedAt == later && a3.updatedAt == later)
            #expect(b1.deletedAt == nil)
        }
        let series = try database.series("a1")
        #expect(series.map(\.id) == ["a1", "a2"])
    }

    @Test func theAppointmentListPagesEachSectionInItsOwnOrder() throws {
        let database = try AppDatabase(DatabaseQueue())
        let todayStart = Date(timeIntervalSince1970: 1_797_000_000)
        let day: TimeInterval = 86_400
        func row(_ id: String, _ startsAt: Date, archivedAt: Date? = nil, deletedAt: Date? = nil) -> Appointment {
            Appointment(
                id: id, profileId: "p", title: id, startsAt: startsAt, archivedAt: archivedAt,
                createdAt: now, updatedAt: now, deletedAt: deletedAt
            )
        }
        try database.save([
            row("u-late", todayStart + 2 * day),
            row("u-soon", todayStart + day),
            row("u-today", todayStart),
            row("u-tie-b", todayStart),
            row("p-old", todayStart - 2 * day),
            row("p-tie-b", todayStart - 60),
            row("p-tie-a", todayStart - 60),
            row("p-new", todayStart - 1),
            row("a-newer", todayStart + 30 * day, archivedAt: now + 60),
            row("a-batch-later", todayStart - 10 * day, archivedAt: now + 20),
            row("a-batch-earlier", todayStart - 20 * day, archivedAt: now + 20),
            row("a-older", todayStart - 30 * day, archivedAt: now),
            row("gone", todayStart, deletedAt: now),
        ])

        let first = try database.queue.read { db in
            try AppointmentList.fetch(
                db, todayStart: todayStart, limits: AppointmentLimits(upcoming: 3, past: 3, archived: 3)
            )
        }
        #expect(first.upcoming.total == 4)
        #expect(first.upcoming.rows.map(\.id) == ["u-tie-b", "u-today", "u-soon"])
        #expect(first.past.total == 4)
        #expect(first.past.rows.map(\.id) == ["p-new", "p-tie-b", "p-tie-a"])
        #expect(first.archived.total == 4)
        #expect(first.archived.rows.map(\.id) == ["a-newer", "a-batch-earlier", "a-batch-later"])

        let all = try database.queue.read { db in
            try AppointmentList.fetch(
                db, todayStart: todayStart, limits: AppointmentLimits(upcoming: 20, past: 20, archived: 20)
            )
        }
        #expect(all.upcoming.rows.map(\.id) == ["u-tie-b", "u-today", "u-soon", "u-late"])
        #expect(all.past.rows.map(\.id) == ["p-new", "p-tie-b", "p-tie-a", "p-old"])
        #expect(all.archived.rows.map(\.id) == ["a-newer", "a-batch-earlier", "a-batch-later", "a-older"])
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

// Whole seconds, since the database drops anything below a millisecond.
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
