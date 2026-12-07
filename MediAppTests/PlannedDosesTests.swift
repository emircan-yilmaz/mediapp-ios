import Foundation
import GRDB
import Testing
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
        // The first and last days of a schedule are in use.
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

/// Every 12 hours from 08:00, moving after a late dose.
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
