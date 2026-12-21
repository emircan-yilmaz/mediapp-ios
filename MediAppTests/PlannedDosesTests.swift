import Foundation
import GRDB
import Testing
import UserNotifications
@testable import MediApp

struct PlannedDosesTests {
    @Test func todaysDosesShowTakenSkippedUnmarkedAndUpcomingInTimeOrder() {
        let doses = plannedDoses(
            from: day(2), to: day(2),
            medications: [medication("m", "Beloc"), medication("a", "Eski ilaç", archived: true)],
            schedules: [daily("m", of: "m", hours: [8, 12, 14, 20]), daily("a", of: "a", hours: [9])],
            events: [
                event("m", for: at(2, 8), .taken, at(2, 8, 7)),
                event("m", for: at(2, 12), .skipped, at(2, 12, 2)),
            ],
            now: at(2, 15), zone: zone
        )

        #expect(doses.map { LocalTime($0.dose.at, in: zone).description } == ["08:00", "12:00", "14:00", "20:00"])
        #expect(doses.map(\.status) == [.taken, .skipped, .unmarked, .upcoming])
        #expect(doses[0].takenAt == at(2, 8, 7))
        #expect(doses[1].takenAt == nil)
    }

    @Test func archivedMedicationsKeepDosesBeforeTheyWereArchived() {
        let archived = Medication(
            id: "a", profileId: "p", name: "Eski ilaç", form: .tablet, archivedAt: at(2, 12),
            createdAt: epoch, updatedAt: epoch
        )
        let doses = plannedDoses(
            from: day(2), to: day(2),
            medications: [archived],
            schedules: [daily("a", of: "a", hours: [8, 12, 20])],
            events: [],
            now: at(2, 21), zone: zone
        )
        #expect(doses.map { LocalTime($0.dose.at, in: zone).description } == ["08:00"])

        let extras = extraDoses(
            from: day(2), to: day(2),
            medications: [archived],
            events: [
                event("s", for: nil, .taken, at(2, 9), medicationId: "a", id: "1"),
                event("s", for: nil, .taken, at(2, 13), medicationId: "a", id: "2"),
            ],
            zone: zone
        )
        #expect(extras.map(\.event.id) == ["1"])
    }

    @Test func anIntervalDoseTakenLateMovesTheDosesShownToday() {
        let doses = plannedDoses(
            from: day(2), to: day(2),
            medications: [medication("m", "Antibiyotik")],
            schedules: [twiceADay("i", of: "m")],
            events: [event("i", for: at(2, 8), .taken, at(2, 8, 30))],
            now: at(2, 21), zone: zone
        )

        #expect(doses.map(\.dose.at) == [at(2, 8), at(2, 20, 30)])
        #expect(doses.map(\.status) == [.taken, .unmarked])
    }

    @Test func aLateDoseOfOneScheduleDoesNotMoveAnother() {
        let doses = plannedDoses(
            from: day(2), to: day(2),
            medications: [medication("m", "Antibiyotik"), medication("n", "Başka antibiyotik")],
            schedules: [twiceADay("a", of: "m"), twiceADay("b", of: "n")],
            events: [event("a", for: at(2, 8), .taken, at(2, 8, 30))],
            now: at(2, 21), zone: zone
        )

        #expect(doses.map(\.dose.at) == [at(2, 8), at(2, 8), at(2, 20), at(2, 20, 30)])
        #expect(doses.map(\.dose.schedule.id) == ["a", "b", "b", "a"])
    }

    @Test func aRangeKeepsEveryDaysDosesAndTheirState() {
        var schedule = daily("m", of: "m", hours: [8])
        schedule.startDate = day(1)
        let doses = plannedDoses(
            from: day(1), to: day(3),
            medications: [medication("m", "Beloc")],
            schedules: [schedule],
            events: [event("m", for: at(2, 8), .taken, at(2, 8, 5))],
            now: at(2, 12), zone: zone
        )

        #expect(doses.map(\.dose.at) == [at(1, 8), at(2, 8), at(3, 8)])
        #expect(doses.map(\.status) == [.unmarked, .taken, .upcoming])
    }

    @Test func aDaysMarkShowsTheStateThatNeedsAttention() {
        func doses(_ statuses: DoseStatus...) -> [PlannedDose] {
            statuses.map { status in
                PlannedDose(
                    medication: medication("m", "Beloc"),
                    dose: Dose(schedule: daily("m", of: "m", hours: [8]), at: at(2, 8)),
                    status: status,
                    takenAt: status == .taken ? epoch : nil
                )
            }
        }

        #expect(dayMark([]) == nil)
        #expect(dayMark(doses(.taken, .unmarked, .upcoming)) == .unmarked)
        #expect(dayMark(doses(.taken, .upcoming)) == .upcoming)
        #expect(dayMark(doses(.skipped, .taken)) == .taken)
        #expect(dayMark(doses(.skipped)) == .skipped)
    }

    @Test func theAnswerCardAsksAboutThePickedDoseOrElseTheLatestUnmarkedOne() {
        let doses = plannedDoses(
            from: day(2), to: day(2),
            medications: [medication("m", "Beloc")],
            schedules: [daily("m", of: "m", hours: [8, 12, 14, 20])],
            events: [event("m", for: at(2, 8), .taken, at(2, 8, 7))],
            now: at(2, 15), zone: zone
        )
        func asking(_ picked: Date?) -> Date? {
            answeringDose(doses, selected: picked.map { DoseKey(scheduleId: "m", at: $0) })?.dose.at
        }

        #expect(asking(nil) == at(2, 14))
        #expect(asking(at(2, 12)) == at(2, 12))
        #expect(asking(at(2, 20)) == at(2, 20))
        #expect(asking(at(2, 8)) == at(2, 14))
        #expect(answeringDose(doses.filter { $0.status != .unmarked }, selected: nil) == nil)
    }

    @Test func theLookAheadShowsOnlyTheNextDoseOfMedicationsWithNoneToday() {
        var later = daily("l", of: "l", hours: [9])
        later.startDate = day(14)
        var shots = schedule("e", of: "e", .everyNDays(.init(n: 15, times: [LocalTime(hour: 9, minute: 0)])))
        shots.startDate = day(1)
        let next = nextDoses(
            after: day(2),
            medications: [
                medication("d", "Beloc"), medication("w", "Alerji aşısı"), medication("e", "B12 iğnesi"),
                medication("l", "Yeni ilaç"), medication("a", "Parol"), medication("x", "Eski ilaç", archived: true),
            ],
            schedules: [
                daily("d", of: "d", hours: [8]),
                schedule("w", of: "w", .weekly(.init(weekdays: [4], times: [LocalTime(hour: 10, minute: 30)]))),
                shots,
                later,
                schedule("a", of: "a", .asNeeded(.init(minHoursBetween: 6, maxPerDay: 4))),
                schedule("x", of: "x", .weekly(.init(weekdays: [5], times: [LocalTime(hour: 9, minute: 0)]))),
            ],
            events: [],
            now: at(2, 15), zone: zone
        )

        #expect(next.map(\.medication.name) == ["Alerji aşısı", "Yeni ilaç", "B12 iğnesi"])
        #expect(next.map(\.dose.at) == [at(3, 10, 30), at(14, 9), at(16, 9)])
    }

    @Test func aLaterDoseSaysTomorrowTheWeekdayOrTheDate() {
        let nextYear = LocalDate(year: 2027, month: 1, day: 5).at(LocalTime(hour: 9, minute: 0), in: zone)

        #expect(dayAndTime(at(3, 10, 30), today: day(2), zone: zone) == "Yarın 10:30")
        #expect(dayAndTime(at(8, 9), today: day(2), zone: zone) == "Salı 09:00")
        #expect(dayAndTime(at(9, 9), today: day(2), zone: zone) == "9 Aralık 09:00")
        #expect(dayAndTime(nextYear, today: day(2), zone: zone) == "5 Ocak 2027 09:00")
    }

    @Test func extraDosesAreTheTakenOnesOutsideThePlanInTimeOrder() {
        let extras = extraDoses(
            from: day(2), to: day(2),
            medications: [medication("m", "Parol"), medication("a", "Eski ilaç", archived: true)],
            events: [
                event("s", for: nil, .taken, at(2, 13), id: "1"),
                event("s", for: nil, .taken, at(2, 9), id: "2"),
                event("s", for: at(2, 8), .taken, at(2, 8, 5), id: "3"),
                event("s", for: nil, .skipped, at(2, 10), id: "4"),
                event("s", for: nil, .taken, at(2, 11), medicationId: "a", id: "5"),
                event("s", for: nil, .taken, at(1, 23), id: "6"),
            ],
            zone: zone
        )

        #expect(extras.map(\.event.id) == ["2", "1"])
    }
}

struct AsNeededMedicationsTests {
    @Test func limitsCountEveryTakenDoseOfTheMedicationPlannedOrNot() {
        let cards = asNeededMedications(
            today: day(2),
            medications: [medication("m", "Parol")],
            schedules: [
                daily("d", of: "m", hours: [8]),
                schedule("a", of: "m", .asNeeded(.init(minHoursBetween: 6, maxPerDay: 4))),
            ],
            events: [
                event("d", for: at(2, 8), .taken, at(2, 8, 5)),
                event("a", for: nil, .taken, at(2, 13)),
            ],
            now: at(2, 15)
        )

        #expect(cards.map(\.status) == [
            AsNeededStatus(lastTakenAt: at(2, 13), nextAllowedAt: at(2, 19), takenInLast24Hours: 2, canTakeNow: false),
        ])
    }

    @Test func withoutLimitsThereIsNoEarliestTimeToPromise() {
        let cards = asNeededMedications(
            today: day(2),
            medications: [medication("m", "Parol")],
            schedules: [schedule("a", of: "m", .asNeeded(.init()))],
            events: [],
            now: at(2, 15)
        )

        #expect(cards.map(\.status) == [
            AsNeededStatus(lastTakenAt: nil, nextAllowedAt: nil, takenInLast24Hours: 0, canTakeNow: nil),
        ])
    }

    @Test func archivedMedicationsAndSchedulesOutsideTheirDatesAreLeftOut() {
        func cards(_ medication: Medication, start: LocalDate = day(2), end: LocalDate? = nil) -> Int {
            var plan = schedule("a", of: "m", .asNeeded(.init()))
            plan.startDate = start
            plan.endDate = end
            return asNeededMedications(
                today: day(2), medications: [medication], schedules: [plan], events: [], now: at(2, 15)
            ).count
        }

        #expect(cards(medication("m", "Parol", archived: true)) == 0)
        #expect(cards(medication("m", "Parol"), start: day(3)) == 0)
        #expect(cards(medication("m", "Parol"), end: day(1)) == 0)
        // Start and end days are inclusive.
        #expect(cards(medication("m", "Parol"), start: day(2), end: day(2)) == 1)
    }

    @Test func aDoseTakenWhenNeededIsSavedWithoutAPlannedTime() throws {
        let database = try AppDatabase(DatabaseQueue())
        let parol = medication("m", "Parol")
        let plan = schedule("a", of: "m", .asNeeded(.init()))
        try database.queue.write { db in
            try parol.insert(db)
            try plan.insert(db)
        }
        let item = try #require(asNeededMedications(
            today: day(2), medications: [parol], schedules: [plan], events: [], now: at(2, 15)
        ).first)

        let event = try database.takeAsNeeded(item)

        let saved = try #require(try database.queue.read { try DoseEvent.fetchOne($0, key: event.id) })
        #expect(saved.scheduledFor == nil)
        #expect(saved.scheduleId == "a")
        #expect(saved.medicationId == "m")
        #expect(saved.profileId == "p")
        #expect(saved.action == .taken)
        #expect(saved.source == .app)
        #expect(abs(saved.occurredAt.timeIntervalSinceNow) < 5)
    }
}

struct DoseAlarmsTests {
    @Test func dosesDueAtTheSameMomentRingAsOneAlarm() {
        var beloc = medication("b", "Beloc")
        beloc.strength = "50 mg"
        let alarms = appointmentAlarms(
            appointments: [],
            medications: [beloc, medication("c", "Coraspin")],
            schedules: [daily("b", of: "b", hours: [8, 20]), daily("c", of: "c", hours: [8])],
            events: [],
            now: at(2, 7), zone: zone
        )

        #expect(alarms.prefix(3).map(\.at) == [at(2, 8), at(2, 20), at(3, 8)])
        #expect(alarms[0].title == "Beloc 50 mg, Coraspin")
        #expect(alarms[1].title == "Beloc 50 mg · 1 tablet")
    }

    @Test func pastAndAnsweredDosesGetNoAlarm() {
        let alarms = doseAlarms(
            medications: [medication("m", "Beloc")],
            schedules: [daily("m", of: "m", hours: [8, 12, 20])],
            // 12:00 answered early, at 09:00.
            events: [event("m", for: at(2, 12), .taken, at(2, 9))],
            now: at(2, 9), zone: zone
        )

        #expect(alarms.prefix(2).map(\.at) == [at(2, 20), at(3, 8)])
    }

    @Test func archivedMedicationsAndThoseTakenWhenNeededGetNoAlarm() {
        let alarms = doseAlarms(
            medications: [medication("a", "Eski ilaç", archived: true), medication("p", "Parol")],
            schedules: [daily("a", of: "a", hours: [8]), schedule("p", of: "p", .asNeeded(.init()))],
            events: [],
            now: at(2, 7), zone: zone
        )

        #expect(alarms.isEmpty)
    }

    @Test func atMostThirtyAlarmsAreSetTheEarliestFirst() {
        let hourly = ScheduleRule.Interval(
            everyHours: 1, firstDoseAt: LocalTime(hour: 0, minute: 0), shiftOnLateDose: false, maxDosesPerDay: nil
        )
        let alarms = doseAlarms(
            medications: [medication("m", "Antibiyotik")],
            schedules: [schedule("m", of: "m", .interval(hourly))],
            events: [],
            now: at(2, 7, 30), zone: zone
        )

        #expect(alarms.count == 30)
        #expect(alarms.first?.at == at(2, 8))
        #expect(alarms.last?.at == at(3, 13))
    }

    @Test func anIntervalDoseTakenLateMovesTheNextAlarm() {
        let alarms = doseAlarms(
            medications: [medication("m", "Antibiyotik")],
            schedules: [twiceADay("i", of: "m")],
            events: [event("i", for: at(2, 8), .taken, at(2, 8, 30))],
            now: at(2, 9), zone: zone
        )

        #expect(alarms.first?.at == at(2, 20, 30))
    }

    @Test func theNextDoseIsFoundEvenAYearAway() {
        let yearly = schedule("y", of: "m", .everyNDays(.init(n: 365, times: [LocalTime(hour: 10, minute: 0)])))
        let alarms = doseAlarms(
            medications: [medication("m", "Aşı")], schedules: [yearly], events: [], now: at(2, 11), zone: zone
        )

        #expect(alarms.map(\.at) == [
            LocalDate(year: 2027, month: 12, day: 2).at(LocalTime(hour: 10, minute: 0), in: zone),
        ])
    }

    @Test func anAlarmKeepsItsIdUntilWhatItShowsChanges() {
        func alarm(name: String = "Beloc", hour: Int = 8) -> AppointmentAlarm? {
            appointmentAlarms(
                appointments: [], medications: [medication("m", name)], schedules: [daily("m", of: "m", hours: [hour])],
                events: [], now: at(2, 7), zone: zone
            ).first
        }

        #expect(alarm()?.id == alarm()?.id)
        #expect(alarm(name: "Coraspin")?.id != alarm()?.id)
        #expect(alarm(hour: 9)?.id != alarm()?.id)
    }

    @Test func aRingingAlarmIsTheOneThatWasSet() {
        let medications = [medication("b", "Beloc"), medication("c", "Coraspin")]
        let schedules = [daily("b", of: "b", hours: [8, 20]), daily("c", of: "c", hours: [8])]
        let set = appointmentAlarms(
            appointments: [], medications: medications, schedules: schedules, events: [], now: at(2, 7), zone: zone
        )
        let ringing = appointmentAlarm(
            ringingAt: at(2, 8), appointments: [], medications: medications, schedules: schedules, events: [], zone: zone
        )

        #expect(ringing == set.first)
        #expect(ringing?.id == set.first?.id)
    }

    @Test func aRingingAlarmLeavesOutWhatWasAnswered() {
        let medications = [medication("b", "Beloc"), medication("c", "Coraspin")]
        let schedules = [daily("b", of: "b", hours: [8]), daily("c", of: "c", hours: [8])]
        func ringing(_ events: [DoseEvent]) -> AppointmentAlarm? {
            appointmentAlarm(
                ringingAt: at(2, 8), appointments: [], medications: medications, schedules: schedules, events: events,
                zone: zone
            )
        }

        #expect(ringing([event("b", for: at(2, 8), .taken, at(2, 7, 50))])?.title == "Coraspin · 1 tablet")
        #expect(ringing([
            event("b", for: at(2, 8), .taken, at(2, 7, 50)), event("c", for: at(2, 8), .skipped, at(2, 7, 55)),
        ]) == nil)
    }

    @Test func anAnswerIsSavedOncePerDoseAndTheFirstOneStays() throws {
        let database = try AppDatabase(DatabaseQueue())
        let medications = [medication("b", "Beloc"), medication("c", "Coraspin")]
        let schedules = [daily("b", of: "b", hours: [8]), daily("c", of: "c", hours: [8])]
        try database.queue.write { db in
            for row in medications { try row.insert(db) }
            for row in schedules { try row.insert(db) }
        }
        let alarm = try #require(appointmentAlarm(
            ringingAt: at(2, 8), appointments: [], medications: medications, schedules: schedules, events: [], zone: zone
        ))

        try database.answer(alarm.doses, .taken, source: .notification)
        try database.answer(alarm.doses, .taken, source: .app)
        try database.answer(Array(alarm.doses.prefix(1)), .skipped, source: .app)

        let saved = try database.queue.read { try DoseEvent.fetchAll($0) }
        #expect(saved.count == 2)
        #expect(Set(saved.compactMap(\.scheduleId)) == ["b", "c"])
        #expect(Set(saved.map(\.medicationId)) == ["b", "c"])
        #expect(saved.allSatisfy {
            $0.scheduledFor == at(2, 8) && $0.action == .taken && $0.source == .notification && $0.profileId == "p"
        })
    }
}

struct AppointmentAlarmsTests {
    @Test func doseAndAppointmentAtSameTimeMergeIntoOneAlarm() {
        var beloc = medication("b", "Beloc")
        beloc.strength = "50 mg"
        let appt = Appointment(
            id: "a1", profileId: "p", seriesId: nil, title: "Göz kontrolü",
            location: nil, notes: nil,
            startsAt: at(2, 14, 0),
            reminders: [AppointmentReminder(minutesBefore: 0, kind: .alarm)],
            createdAt: epoch, updatedAt: epoch, deletedAt: nil
        )
        let alarms = appointmentAlarms(
            appointments: [appt],
            medications: [beloc],
            schedules: [daily("b", of: "b", hours: [14])],
            events: [],
            now: at(2, 7), zone: zone
        )

        #expect(alarms.count == 30)
        #expect(alarms[0].at == at(2, 14, 0))
        #expect(alarms[0].hasDoses)
        #expect(alarms[0].appointments.count == 1)
        #expect(alarms[0].appointments[0].title == "Göz kontrolü")
        #expect(alarms[0].doses.count == 1)
        #expect(alarms[0].title.contains("Beloc 50 mg"))
        #expect(alarms[0].title.contains("Randevun var: Göz kontrolü"))
        #expect(alarms[1].hasDoses)
        #expect(alarms[1].appointments.isEmpty)
    }

    @Test func appointmentAlarmOnlyShowsAppointmentTitle() {
        let appt = Appointment(
            id: "a1", profileId: "p", seriesId: nil, title: "Göz kontrolü",
            location: nil, notes: nil,
            startsAt: at(2, 14, 0),
            reminders: [AppointmentReminder(minutesBefore: 0, kind: .alarm)],
            createdAt: epoch, updatedAt: epoch, deletedAt: nil
        )
        let alarms = appointmentAlarms(
            appointments: [appt],
            medications: [],
            schedules: [],
            events: [],
            now: at(2, 7), zone: zone
        )

        #expect(alarms.count == 1)
        #expect(!alarms[0].hasDoses)
        #expect(alarms[0].appointments.count == 1)
        #expect(alarms[0].title == "Randevun var: Göz kontrolü")
    }

    @Test func archivedAppointmentsGetNoAlarmOrNotification() {
        let appt = Appointment(
            id: "a1", profileId: "p", title: "Göz kontrolü",
            startsAt: at(2, 14, 30),
            reminders: [
                AppointmentReminder(minutesBefore: 60, kind: .alarm),
                AppointmentReminder(minutesBefore: 30, kind: .notification),
            ],
            archivedAt: epoch,
            createdAt: epoch, updatedAt: epoch
        )
        let alarms = appointmentAlarms(
            appointments: [appt], medications: [], schedules: [], events: [], now: at(2, 7), zone: zone
        )

        #expect(alarms.isEmpty)
        #expect(appointmentNotifications(appointments: [appt], now: at(2, 7)).isEmpty)
    }

    @Test func aNotificationIsLeftOutWhenAnAlarmRingsAtTheSameMinute() {
        let sameMinute = Appointment(
            id: "a1", profileId: "p", title: "Göz kontrolü", startsAt: at(3, 14, 30),
            reminders: [
                AppointmentReminder(minutesBefore: 60, kind: .alarm),
                AppointmentReminder(minutesBefore: 60, kind: .notification),
            ],
            createdAt: epoch, updatedAt: epoch
        )
        let dayBefore = Appointment(
            id: "a2", profileId: "p", title: "Diş", startsAt: at(3, 9),
            reminders: [AppointmentReminder(minutesBefore: 1440, kind: .notification)],
            createdAt: epoch, updatedAt: epoch
        )

        let notifications = appointmentNotifications(appointments: [sameMinute, dayBefore], now: at(2, 7))

        #expect(notifications.map(\.id) == ["a2-1440-notification"])
        #expect(notifications.map(\.at) == [at(2, 9)])
    }

    @Test func atMost64NotificationsAreSetTheSoonestFirst() {
        let weekly = (0..<70).map { week in
            Appointment(
                id: "a\(week)", profileId: "p", title: "Fizik tedavi",
                startsAt: at(3, 10).addingTimeInterval(Double(69 - week) * 7 * 24 * 3600),
                reminders: [AppointmentReminder(minutesBefore: 60, kind: .notification)],
                createdAt: epoch, updatedAt: epoch
            )
        }

        let notifications = appointmentNotifications(appointments: weekly, now: at(2, 7))

        #expect(notifications.count == 64)
        #expect(notifications.first?.at == at(3, 9))
    }

    @Test func aNotificationGivesTheDateAndTimeOfTheAppointment() {
        let appt = Appointment(
            id: "a1", profileId: "p", title: "Göz kontrolü", location: "Acıbadem", startsAt: at(11, 14, 30),
            reminders: [AppointmentReminder(minutesBefore: 60, kind: .notification)],
            createdAt: epoch, updatedAt: epoch
        )

        let content = appointmentNotificationContent(for: appt, zone: zone)

        #expect(content.title == "Göz kontrolü")
        #expect(content.body == "11 Aralık Cuma · 14:30\nAcıbadem")
    }

    @Test func appointmentWith30MinReminderMatchesDoseAtSameTime() {
        var beloc = medication("b", "Beloc")
        beloc.strength = "50 mg"
        let appt = Appointment(
            id: "a1", profileId: "p", seriesId: nil, title: "Diş kontrolü",
            location: nil, notes: nil,
            startsAt: at(2, 14, 30),
            reminders: [AppointmentReminder(minutesBefore: 30, kind: .alarm)],
            createdAt: epoch, updatedAt: epoch, deletedAt: nil
        )
        let alarms = appointmentAlarms(
            appointments: [appt],
            medications: [beloc],
            schedules: [daily("b", of: "b", hours: [14])],
            events: [],
            now: at(2, 7), zone: zone
        )

        #expect(alarms.count == 30)
        #expect(alarms[0].at == at(2, 14, 0))
        #expect(alarms[0].hasDoses)
        #expect(alarms[0].appointments.count == 1)
        #expect(alarms[0].title.contains("Randevun var: Diş kontrolü"))
        #expect(alarms[1].hasDoses)
        #expect(alarms[1].appointments.isEmpty)
    }
}

private let zone = TimeZone(identifier: "Europe/Istanbul")!
private let epoch = Date(timeIntervalSince1970: 0)

private func day(_ day: Int) -> LocalDate {
    LocalDate(year: 2026, month: 12, day: day)
}

private func at(_ d: Int, _ hour: Int, _ minute: Int = 0) -> Date {
    day(d).at(LocalTime(hour: hour, minute: minute), in: zone)
}

private func medication(_ id: String, _ name: String, archived: Bool = false) -> Medication {
    Medication(
        id: id, profileId: "p", name: name, form: .tablet, archivedAt: archived ? epoch : nil,
        createdAt: epoch, updatedAt: epoch
    )
}

private func schedule(_ id: String, of medicationId: String, _ rule: ScheduleRule) -> Schedule {
    Schedule(
        id: id, medicationId: medicationId, startDate: day(2), doseAmount: 1, doseUnit: "tablet", rule: rule,
        createdAt: epoch, updatedAt: epoch
    )
}

private func daily(_ id: String, of medicationId: String, hours: [Int]) -> Schedule {
    schedule(id, of: medicationId, .daily(.init(times: hours.map { LocalTime(hour: $0, minute: 0) })))
}

private func twiceADay(_ id: String, of medicationId: String) -> Schedule {
    let rule = ScheduleRule.Interval(
        everyHours: 12, firstDoseAt: LocalTime(hour: 8, minute: 0), shiftOnLateDose: true, maxDosesPerDay: nil
    )
    return schedule(id, of: medicationId, .interval(rule))
}

private func event(
    _ scheduleId: String,
    for scheduledFor: Date?,
    _ action: DoseAction,
    _ occurredAt: Date,
    medicationId: String = "m",
    id: String = newId()
) -> DoseEvent {
    DoseEvent(
        id: id, profileId: "p", medicationId: medicationId, scheduleId: scheduleId, scheduledFor: scheduledFor,
        action: action, occurredAt: occurredAt, source: .app, createdAt: occurredAt
    )
}
