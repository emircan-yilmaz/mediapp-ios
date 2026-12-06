import Foundation
import Testing
@testable import MediApp

struct MedicationDraftTests {
    @Test func aNewDraftOnlyNeedsAName() {
        #expect(draft().errors.isEmpty)
        #expect(draft { $0.name = " " }.errors == [.name])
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
        #expect(draft { $0.kind = .weekly }.errors == [.weekdays])
        #expect(draft { $0.times = [] }.errors == [.times])
        #expect(draft { $0.kind = .interval; $0.times = [] }.errors.isEmpty)
        #expect(draft { $0.kind = .everyNDays; $0.everyNDays = "1" }.errors == [.everyNDays])
        #expect(draft { $0.kind = .interval; $0.everyHours = "" }.errors == [.everyHours])
        #expect(draft { $0.endDate = today.adding(days: -1) }.errors == [.endDate])
    }

    @Test func aDailyLimitMustFitTheIntervalAndTurnsTheShiftOff() {
        let interval = draft { $0.kind = .interval; $0.everyHours = "8"; $0.maxDosesPerDay = "2" }
        #expect(interval.errors.isEmpty)
        let rule = ScheduleRule.Interval(
            everyHours: 8, firstDoseAt: LocalTime(hour: 8, minute: 0), shiftOnLateDose: false, maxDosesPerDay: 2
        )
        #expect(interval.rule == .interval(rule))
        #expect(changed(interval) { $0.maxDosesPerDay = "4" }.errors == [.maxDosesPerDay])
        #expect(changed(interval) { $0.maxDosesPerDay = "0" }.errors == [.maxDosesPerDay])
        #expect(changed(interval) { $0.everyHours = "25"; $0.maxDosesPerDay = "1" }.errors == [.maxDosesPerDay])
        #expect(changed(interval) { $0.maxDosesPerDay = "" }.errors.isEmpty)
        #expect(changed(interval) { $0.everyHours = "25"; $0.maxDosesPerDay = "" }.errors.isEmpty)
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
        #expect(asNeeded.errors.isEmpty)
        #expect(asNeeded.rule == .asNeeded(.init(minHoursBetween: nil, maxPerDay: nil)))
        #expect(changed(asNeeded) { $0.minHoursBetween = "6"; $0.maxPerDay = "4" }.rule
            == .asNeeded(.init(minHoursBetween: 6, maxPerDay: 4)))
        #expect(changed(asNeeded) { $0.minHoursBetween = "0"; $0.maxPerDay = "25" }.errors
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
    func everyKindComesBackTheSameAfterSavingAndOpeningAgain(_ draft: MedicationDraft) {
        let (medication, schedule) = draft.rows(profileId: "profile", medication: nil, schedule: nil, now: now)
        #expect(schedule.medicationId == medication.id)
        // Saving the reopened draft over the same rows must change nothing.
        let reopened = MedicationDraft(medication: medication, schedule: schedule)
        let saved = reopened.rows(profileId: "profile", medication: medication, schedule: schedule, now: now)
        #expect(saved == (medication, schedule))
    }

    @Test func editingKeepsTheIdsAndTheFieldsTheScreenDoesNotShow() {
        let (medication, schedule) = draft().rows(profileId: "profile", medication: nil, schedule: nil, now: now)
        var withNotes = medication
        withNotes.notes = "Buzdolabında"
        withNotes.color = "#F4A7B9"
        let later = now.addingTimeInterval(60)
        let (edited, editedSchedule) = draft { $0.name = "Parol 500" }
            .rows(profileId: "other", medication: withNotes, schedule: schedule, now: later)
        var expected = withNotes
        expected.name = "Parol 500"
        expected.updatedAt = later
        #expect(edited == expected)
        // Only the medication changed; its schedule is left untouched.
        #expect(editedSchedule == schedule)
    }

    @Test func aChangedScheduleStaysOnTheSameRow() {
        let (medication, schedule) = draft().rows(profileId: "profile", medication: nil, schedule: nil, now: now)
        let later = now.addingTimeInterval(60)
        let (_, edited) = draft { $0.doseAmount = "2"; $0.startDate = today.adding(days: 1) }
            .rows(profileId: "profile", medication: medication, schedule: schedule, now: later)
        var expected = schedule
        expected.doseAmount = 2
        expected.startDate = today.adding(days: 1)
        expected.updatedAt = later
        #expect(edited == expected)
    }
}

private let today = LocalDate(year: 2026, month: 12, day: 1)
private let now = Date(timeIntervalSince1970: 1_796_115_600)

private func draft(_ change: (inout MedicationDraft) -> Void = { _ in }) -> MedicationDraft {
    changed(MedicationDraft(name: "Parol", doseUnit: "tablet", startDate: today), change)
}

private func changed(_ draft: MedicationDraft, _ change: (inout MedicationDraft) -> Void) -> MedicationDraft {
    var draft = draft
    change(&draft)
    return draft
}
