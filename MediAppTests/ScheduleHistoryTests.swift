import Foundation
import Testing
@testable import MediApp

struct ScheduleHistoryTests {
    @Test func todaysAnswersComeBackInTimeOrderAndUndoneOnesAreLeftOut() {
        let plan = schedule("a", startingOn: 1)
        let events = [
            event(plan, 5, 20, .skipped),
            event(plan, 5, 8),
            event(plan, 4, 8),
            event(plan, 5, 12, .undone),
        ]

        #expect(
            answeredTimes(of: plan, on: day(5), events: events, zone: zone)
                == [LocalTime(hour: 8, minute: 0), LocalTime(hour: 20, minute: 0)]
        )
    }

    @Test func aVersionsStartMustLeaveThePreviousPlanItsFirstDay() {
        let range = startRange(
            of: schedule("cur", startingOn: 3), previous: schedule("prev", startingOn: 1), events: [], zone: zone
        )

        #expect(range.from == day(2))
        #expect(range.through == nil)
    }

    @Test func aVersionsStartCannotMoveOverARecordedDose() {
        let previous = schedule("prev", startingOn: 1)
        let current = schedule("cur", startingOn: 3)

        // Moving later would give the current version's answered first day to the previous plan.
        #expect(startRange(of: current, previous: previous, events: [event(current, 3, 8)], zone: zone).through == day(3))
        // Moving earlier would take an answered day from the previous plan.
        #expect(startRange(of: current, previous: previous, events: [event(previous, 2, 8)], zone: zone).from == day(3))
    }

    @Test func theFirstScheduleCanMoveEarlierButNotOverAnAnswer() {
        let only = schedule("only", startingOn: 3)

        #expect(startRange(of: only, previous: nil, events: [], zone: zone) == (nil, nil))
        #expect(startRange(of: only, previous: nil, events: [event(only, 4, 8)], zone: zone) == (nil, day(4)))
    }

    @Test func aDoseTakenAndThenUndoneDoesNotHoldADayInPlace() {
        let current = schedule("cur", startingOn: 3)
        let events = [event(current, 3, 8), event(current, 3, 8, .undone, answeredAt: 9)]

        #expect(startRange(of: current, previous: nil, events: events, zone: zone).through == nil)
    }
}

private let zone = TimeZone(identifier: "Europe/Istanbul")!
private let epoch = Date(timeIntervalSince1970: 0)

private func day(_ day: Int) -> LocalDate {
    LocalDate(year: 2026, month: 12, day: day)
}

private func schedule(_ id: String, startingOn start: Int) -> Schedule {
    Schedule(
        id: id, medicationId: "m", startDate: day(start), doseAmount: 1, doseUnit: "tablet",
        rule: .daily(.init(times: [LocalTime(hour: 8, minute: 0)])), createdAt: epoch, updatedAt: epoch
    )
}

/// The answer to `schedule`'s dose planned on day `d` at `hour`, given at that hour or at `answeredAt`.
private func event(
    _ schedule: Schedule, _ d: Int, _ hour: Int, _ action: DoseAction = .taken, answeredAt: Int? = nil
) -> DoseEvent {
    let planned = day(d).at(LocalTime(hour: hour, minute: 0), in: zone)
    let answered = day(d).at(LocalTime(hour: answeredAt ?? hour, minute: 0), in: zone)
    return DoseEvent(
        id: newId(), profileId: "p", medicationId: "m", scheduleId: schedule.id, scheduledFor: planned,
        action: action, occurredAt: answered, source: .app, createdAt: answered
    )
}
