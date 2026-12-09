import Foundation
import Testing
@testable import MediApp

struct MedicationDraftTests {
    @Test func aNewDraftOnlyNeedsAName() {
        #expect(draft().errors().isEmpty)
        #expect(draft { $0.name = " " }.errors() == [.name])
    }

    @Test func amountsAcceptACommaAndStayWithinTheBackendsRange() {
        #expect(parseAmount("0,5") == 0.5)
        #expect(parseAmount(" 2.5 ") == 2.5)
        #expect(parseAmount("0") == nil)
        #expect(parseAmount("1001") == nil)
        #expect(parseAmount("bir") == nil)
        #expect(formatAmount(0.5) == "0,5")
        #expect(formatAmount(1) == "1")
        #expect(formatAmount(1000) == "1000")
        #expect(formatAmount(0.33333) == "0,33333")
    }

    @Test func eachKindChecksOnlyItsOwnFields() {
        #expect(draft { $0.kind = .weekly }.errors() == [.weekdays])
        #expect(draft { $0.times = [] }.errors() == [.times])
        #expect(draft { $0.kind = .interval; $0.times = [] }.errors().isEmpty)
        #expect(draft { $0.kind = .everyNDays; $0.everyNDays = "1" }.errors() == [.everyNDays])
        #expect(draft { $0.kind = .interval; $0.everyHours = "" }.errors() == [.everyHours])
        #expect(draft { $0.endDate = today.adding(days: -1) }.errors() == [.endDate])
    }

    @Test func aDailyLimitMustFitTheIntervalAndTurnsTheShiftOff() {
        let interval = draft { $0.kind = .interval; $0.everyHours = "8"; $0.maxDosesPerDay = "2" }
        #expect(interval.errors().isEmpty)
        let rule = ScheduleRule.Interval(
            everyHours: 8, firstDoseAt: LocalTime(hour: 8, minute: 0), shiftOnLateDose: false, maxDosesPerDay: 2
        )
        #expect(interval.rule == .interval(rule))
        #expect(changed(interval) { $0.maxDosesPerDay = "4" }.errors() == [.maxDosesPerDay])
        #expect(changed(interval) { $0.maxDosesPerDay = "0" }.errors() == [.maxDosesPerDay])
        #expect(changed(interval) { $0.everyHours = "25"; $0.maxDosesPerDay = "1" }.errors() == [.maxDosesPerDay])
        #expect(changed(interval) { $0.maxDosesPerDay = "" }.errors().isEmpty)
        #expect(changed(interval) { $0.everyHours = "25"; $0.maxDosesPerDay = "" }.errors().isEmpty)
    }

    @Test func theIntervalPreviewShowsTheNightDoseAndTheDailyLimitRemovesIt() {
        let interval = draft {
            $0.kind = .interval
            $0.firstDoseAt = LocalTime(hour: 12, minute: 0)
        }
        let noon = IntervalDose(dayOffset: 0, time: LocalTime(hour: 12, minute: 0))
        let evening = IntervalDose(dayOffset: 0, time: LocalTime(hour: 20, minute: 0))
        let night = IntervalDose(dayOffset: 1, time: LocalTime(hour: 4, minute: 0))
        #expect(interval.intervalPattern == [noon, evening, night])
        #expect(changed(interval) { $0.maxDosesPerDay = "2" }.intervalPattern == [noon, evening])
        #expect(changed(interval) { $0.maxDosesPerDay = "4" }.intervalPattern.isEmpty)
        #expect(changed(interval) { $0.everyHours = "25" }.intervalPattern.isEmpty)
    }

    @Test func asNeededLimitsAreOptionalButCheckedWhenGiven() {
        let asNeeded = draft { $0.kind = .asNeeded }
        #expect(asNeeded.errors().isEmpty)
        #expect(asNeeded.rule == .asNeeded(.init(minHoursBetween: nil, maxPerDay: nil)))
        #expect(changed(asNeeded) { $0.minHoursBetween = "6"; $0.maxPerDay = "4" }.rule
            == .asNeeded(.init(minHoursBetween: 6, maxPerDay: 4)))
        #expect(changed(asNeeded) { $0.minHoursBetween = "0"; $0.maxPerDay = "25" }.errors()
            == [.minHoursBetween, .maxPerDay])
    }

    @Test func timesAreSavedInOrderAndOnce() {
        let times = [LocalTime(hour: 20, minute: 0), LocalTime(hour: 8, minute: 0), LocalTime(hour: 20, minute: 0)]
        let sorted = [LocalTime(hour: 8, minute: 0), LocalTime(hour: 20, minute: 0)]
        #expect(draft { $0.times = times }.rule == .daily(.init(times: sorted)))
    }

    @Test(arguments: [
        draft { $0.times = [LocalTime(hour: 8, minute: 0), LocalTime(hour: 20, minute: 0)]; $0.strength = "500 mg"
            $0.instructions = "Tok karnına" },
        draft { $0.kind = .weekly; $0.weekdays = [1, 5]; $0.endDate = today.adding(days: 10) },
        draft { $0.kind = .everyNDays; $0.everyNDays = "3"; $0.doseAmount = "0,5" },
        draft { $0.kind = .interval; $0.everyHours = "12"; $0.firstDoseAt = LocalTime(hour: 9, minute: 30)
            $0.shiftOnLateDose = false },
        draft { $0.kind = .interval; $0.firstDoseAt = LocalTime(hour: 12, minute: 0); $0.maxDosesPerDay = "2" },
        draft { $0.kind = .asNeeded; $0.minHoursBetween = "6" },
    ])
    func everyKindComesBackTheSameAfterSavingAndOpeningAgain(_ draft: MedicationDraft) throws {
        let (medication, schedules) = draft.rows(profileId: "profile", medication: nil, schedule: nil, now: now)
        let schedule = try #require(schedules.first)
        #expect(schedules.count == 1)
        #expect(schedule.medicationId == medication.id)
        // Saving the reopened draft over the same rows must change nothing.
        let reopened = opened(medication, schedule)
        let saved = reopened.rows(profileId: "profile", medication: medication, schedule: schedule, now: now)
        #expect(saved == (medication, [schedule]))
    }

    @Test func editingKeepsTheIdsAndTheFieldsTheScreenDoesNotShow() {
        let (medication, schedule) = saved()
        var withNotes = medication
        withNotes.notes = "Buzdolabında"
        withNotes.color = "#F4A7B9"
        let (edited, schedules) = draft { $0.name = "Parol 500" }
            .rows(profileId: "other", medication: withNotes, schedule: schedule, now: later)
        var expected = withNotes
        expected.name = "Parol 500"
        expected.updatedAt = later
        #expect(edited == expected)
        // Only the medication changed; its schedule is left untouched.
        #expect(schedules == [schedule])
    }

    @Test func onlyARuleOrDoseChangeStartsANewVersion() {
        let (medication, schedule) = saved()
        let draft = opened(medication, schedule)
        #expect(!changed(draft) { $0.name = "Parol 500"; $0.instructions = "Tok karnına" }.planChanged(schedule))
        #expect(changed(draft) { $0.doseAmount = "2" }.planChanged(schedule))
        #expect(changed(draft) { $0.times = [LocalTime(hour: 9, minute: 0)] }.planChanged(schedule))
    }

    @Test func aDoseChangeEndsTheOldScheduleAndStartsANewOneToday() throws {
        let (medication, started) = saved(startedDaysAgo: 10)
        let draft = opened(medication, started)
        #expect(draft.changeDate == today)

        let (_, schedules) = changed(draft) { $0.doseAmount = "2" }
            .rows(profileId: "profile", medication: medication, schedule: started, now: later)

        try #require(schedules.count == 2)
        var ended = started
        ended.endDate = today.adding(days: -1)
        ended.updatedAt = later
        #expect(schedules[0] == ended)
        #expect(schedules[1].startDate == today)
        #expect(schedules[1].doseAmount == 2)
        #expect(schedules[1].id != started.id)
    }

    @Test func aScheduleThatStartedTodayChangesInPlace() {
        let (medication, started) = saved()
        let draft = opened(medication, started)
        #expect(draft.changeDate == today)

        let (_, schedules) = changed(draft) { $0.doseAmount = "2" }
            .rows(profileId: "profile", medication: medication, schedule: started, now: later)

        var expected = started
        expected.doseAmount = 2
        expected.updatedAt = later
        #expect(schedules == [expected])
    }

    @Test func aTimeChangeStartsANewVersionToo() {
        let (medication, started) = saved(startedDaysAgo: 10)
        let (_, schedules) = changed(opened(medication, started)) { $0.times = [LocalTime(hour: 9, minute: 0)] }
            .rows(profileId: "profile", medication: medication, schedule: started, now: later)
        #expect(schedules.map(\.rule) == [
            .daily(.init(times: [LocalTime(hour: 8, minute: 0)])),
            .daily(.init(times: [LocalTime(hour: 9, minute: 0)])),
        ])
    }

    @Test func changingTheEndDateOrInstructionsStaysOnTheSameSchedule() {
        let (medication, started) = saved(startedDaysAgo: 10)
        let (_, schedules) = changed(opened(medication, started)) {
            $0.endDate = today.adding(days: 20)
            $0.instructions = "Tok karnına"
        }
        .rows(profileId: "profile", medication: medication, schedule: started, now: later)

        var expected = started
        expected.endDate = today.adding(days: 20)
        expected.instructions = "Tok karnına"
        expected.updatedAt = later
        #expect(schedules == [expected])
    }

    @Test func aScheduleThatHasNotStartedChangesInPlace() {
        let (medication, future) = saved(startedDaysAgo: -5)
        let draft = opened(medication, future)
        #expect(draft.changeDate == nil)

        let (_, schedules) = changed(draft) { $0.startDate = today.adding(days: 6); $0.doseAmount = "2" }
            .rows(profileId: "profile", medication: medication, schedule: future, now: later)

        var expected = future
        expected.startDate = today.adding(days: 6)
        expected.doseAmount = 2
        expected.updatedAt = later
        #expect(schedules == [expected])
    }

    @Test func movingTheOnlySchedulesStartChangesTheSameRow() {
        let (medication, started) = saved(startedDaysAgo: 10)
        let (_, schedules) = changed(opened(medication, started)) { $0.startDate = today.adding(days: -5) }
            .rows(profileId: "profile", medication: medication, schedule: started, now: later)

        var expected = started
        expected.startDate = today.adding(days: -5)
        expected.updatedAt = later
        #expect(schedules == [expected])
    }

    @Test func movingAVersionsStartShiftsThePreviousEnd() {
        let (medication, first) = saved(startedDaysAgo: 10)
        var second = first
        second.id = "second"
        second.startDate = today.adding(days: -2)
        second.rule = .daily(.init(times: [LocalTime(hour: 9, minute: 0)]))
        second.doseAmount = 2

        let (_, schedules) = changed(opened(medication, second)) { $0.startDate = today.adding(days: 1) }
            .rows(profileId: "profile", medication: medication, schedule: second, now: later, previous: first)

        var firstEnded = first
        firstEnded.endDate = today
        firstEnded.updatedAt = later
        var moved = second
        moved.startDate = today.adding(days: 1)
        moved.updatedAt = later
        #expect(schedules == [firstEnded, moved])
    }

    @Test func movingAVersionsStartBackShiftsThePreviousEndBackToo() {
        let (medication, first) = saved(startedDaysAgo: 10)
        var second = first
        second.id = "second"
        second.startDate = today.adding(days: -2)
        second.doseAmount = 2
        let earlier = today.adding(days: -5)

        let (_, schedules) = changed(opened(medication, second)) { $0.startDate = earlier }
            .rows(profileId: "profile", medication: medication, schedule: second, now: later, previous: first)

        var firstEnded = first
        firstEnded.endDate = earlier.adding(days: -1)
        firstEnded.updatedAt = later
        var moved = second
        moved.startDate = earlier
        moved.updatedAt = later
        #expect(schedules == [firstEnded, moved])
    }

    @Test func aStartMoveAndARuleChangeAreSavedTogether() throws {
        let (medication, first) = saved(startedDaysAgo: 10)
        var second = first
        second.id = "second"
        second.startDate = today.adding(days: -2)
        second.doseAmount = 2
        let newStart = today.adding(days: -4)

        let (_, schedules) = changed(opened(medication, second)) { $0.startDate = newStart; $0.doseAmount = "3" }
            .rows(profileId: "profile", medication: medication, schedule: second, now: later, previous: first)

        try #require(schedules.count == 3)
        var firstEnded = first
        firstEnded.endDate = newStart.adding(days: -1)
        firstEnded.updatedAt = later
        #expect(schedules[0] == firstEnded)
        var secondEnded = second
        secondEnded.startDate = newStart
        secondEnded.endDate = today.adding(days: -1)
        secondEnded.updatedAt = later
        #expect(schedules[1] == secondEnded)
        #expect(schedules[2].startDate == today)
        #expect(schedules[2].doseAmount == 3)
    }

    @Test func aStartMovedPastTheChangeMovesTheWholePlan() {
        let (medication, started) = saved(startedDaysAgo: 10)
        let (_, schedules) = changed(opened(medication, started)) {
            $0.startDate = today.adding(days: 1)
            $0.doseAmount = "2"
        }
        .rows(profileId: "profile", medication: medication, schedule: started, now: later)

        // No day before the new start keeps a plan, so nothing is left for an old version.
        var expected = started
        expected.startDate = today.adding(days: 1)
        expected.doseAmount = 2
        expected.updatedAt = later
        #expect(schedules == [expected])
    }

    @Test func aChangeCannotStartBeforeToday() {
        #expect(draft { $0.changeDate = today }.errors(versioning: true, earliestChangeDate: today).isEmpty)
        #expect(
            draft { $0.changeDate = today.adding(days: -1) }.errors(versioning: true, earliestChangeDate: today)
                == [.changeDate]
        )
        #expect(draft().errors(versioning: true, earliestChangeDate: today) == [.changeDate])
        // Without a new version the date is not used, so it is not checked.
        #expect(draft { $0.changeDate = today.adding(days: -1) }.errors(earliestChangeDate: today).isEmpty)
    }

    @Test func aDoseAnsweredTodayMovesTheChangeToTomorrow() {
        let (medication, started) = saved(startedDaysAgo: 3)
        let opened = MedicationDraft(medication: medication, schedule: started, today: today, answeredToday: true)

        #expect(opened.changeDate == today.adding(days: 1))
        // A new time waits for tomorrow too: today's 08:00 was answered, so today gets no 20:00 dose.
        let (_, schedules) = changed(opened) { $0.times = [LocalTime(hour: 20, minute: 0)] }
            .rows(profileId: "profile", medication: medication, schedule: started, now: later)
        #expect(schedules.map(\.endDate) == [today, nil])
        #expect(schedules[1].startDate == today.adding(days: 1))
        #expect(schedules[1].rule == .daily(.init(times: [LocalTime(hour: 20, minute: 0)])))
        #expect(
            changed(opened) { $0.changeDate = today }.errors(versioning: true, earliestChangeDate: today.adding(days: 1))
                == [.changeDate]
        )
    }

    @Test func aNewVersionCannotEndBeforeItStarts() {
        let draft = draft { $0.changeDate = today.adding(days: 2); $0.endDate = today.adding(days: 1) }
        #expect(draft.errors(versioning: true, earliestChangeDate: today) == [.endDate])
    }
}

private let today = LocalDate(year: 2026, month: 12, day: 1)
private let now = Date(timeIntervalSince1970: 1_796_115_600)
private let later = now.addingTimeInterval(60)

private func draft(_ change: (inout MedicationDraft) -> Void = { _ in }) -> MedicationDraft {
    changed(MedicationDraft(name: "Parol", doseUnit: "tablet", startDate: today), change)
}

private func changed(_ draft: MedicationDraft, _ change: (inout MedicationDraft) -> Void) -> MedicationDraft {
    var draft = draft
    change(&draft)
    return draft
}

/// The rows of a saved medication whose only schedule started `days` days before today.
private func saved(startedDaysAgo days: Int = 0) -> (Medication, Schedule) {
    let (medication, schedules) = draft().rows(profileId: "profile", medication: nil, schedule: nil, now: now)
    var schedule = schedules[0]
    schedule.startDate = today.adding(days: -days)
    return (medication, schedule)
}

private func opened(_ medication: Medication, _ schedule: Schedule) -> MedicationDraft {
    MedicationDraft(medication: medication, schedule: schedule, today: today)
}
