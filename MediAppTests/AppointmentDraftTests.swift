import Foundation
import Testing
@testable import MediApp

struct AppointmentDraftTests {
    @Test func aNewDraftNeedsATitleADayAndATime() {
        #expect(AppointmentDraft().errors() == [.title, .date, .time])
        #expect(valid.errors().isEmpty)
    }

    @Test func repeatsAreCheckedOnlyWhenTurnedOn() {
        let unusable = copy(valid) {
            $0.everyDays = "0"
            $0.count = "1"
        }
        #expect(unusable.errors().isEmpty)
        let repeating = copy(unusable) { $0.repeats = true }
        #expect(repeating.errors() == [.everyDays, .count])
        #expect(repeating.lastDate() == nil)
    }

    @Test func aSeriesKeepsTheClockTimeAcrossDaylightSaving() throws {
        let draft = copy(valid) {
            $0.repeats = true
            $0.everyDays = "7"
            $0.count = "3"
            $0.reminders = [.alarm: 120]
        }

        let rows = draft.toRows(profileId: "p", saved: nil, zone: berlin, now: now)

        // Berlin moves its clocks forward on 28 March 2027.
        #expect(
            rows.map(\.startsAt)
                == ["2027-03-16T09:00:00Z", "2027-03-23T09:00:00Z", "2027-03-30T08:00:00Z"].map(instant)
        )
        let first = try #require(rows.first)
        #expect(rows.map(\.seriesId) == Array(repeating: first.id, count: 3))
        #expect(Set(rows.map(\.id)).count == 3)
        #expect(
            rows.map(\.reminders)
                == Array(repeating: [AppointmentReminder(minutesBefore: 120, kind: .alarm)], count: 3)
        )
        #expect(draft.lastDate() == LocalDate(year: 2027, month: 3, day: 30))
    }

    @Test func savingAnOpenedAppointmentChangesOnlyWhatWasEdited() {
        let saved = Appointment(
            id: "a", profileId: "p", seriesId: "s", title: "Alerji aşısı", location: "Aile hekimi",
            startsAt: instant("2027-03-16T09:00:00Z"),
            reminders: [
                AppointmentReminder(minutesBefore: 60, kind: .alarm),
                AppointmentReminder(minutesBefore: 1440, kind: .notification),
            ],
            createdAt: now, updatedAt: now
        )
        let later = now.addingTimeInterval(60)

        var unchanged = saved
        unchanged.updatedAt = later
        #expect(draftOf(saved, zone: berlin).toRows(profileId: "other", saved: saved, zone: berlin, now: later) == [unchanged])

        var edited = saved
        edited.location = nil
        edited.startsAt = instant("2027-03-18T09:00:00Z")
        edited.updatedAt = later
        let draft = copy(draftOf(saved, zone: berlin)) {
            $0.location = " "
            $0.date = LocalDate(year: 2027, month: 3, day: 18)
        }
        #expect(draft.toRows(profileId: "other", saved: saved, zone: berlin, now: later) == [edited])
    }

    @Test func aReminderWhoseTimeHasGoneByIsNoticedOnlyWhileTheAppointmentIsAhead() {
        let draft = copy(valid) { $0.reminders = [.alarm: 60] }
        func passedAt(_ text: String) -> Bool {
            draft.reminderPassed(kind: .alarm, zone: berlin, now: instant(text))
        }

        // It starts at 09:00 UTC.
        #expect(!passedAt("2027-03-16T07:59:59Z"))
        #expect(passedAt("2027-03-16T08:00:00Z"))
        #expect(!passedAt("2027-03-16T09:00:00Z"))
        #expect(!draft.reminderPassed(kind: .notification, zone: berlin, now: instant("2027-03-16T08:30:00Z")))
        #expect(!copy(draft) { $0.time = nil }.reminderPassed(
            kind: .alarm, zone: berlin, now: instant("2027-03-16T08:30:00Z")
        ))
    }

    @Test func todayShowsAllOfTodaysAppointmentsOtherwiseTheNextOne() {
        let today = LocalDate(year: 2026, month: 12, day: 10)
        func at(_ title: String, _ date: LocalDate, _ hour: Int) -> Appointment {
            Appointment(
                id: title, profileId: "p", title: title,
                startsAt: date.at(LocalTime(hour: hour, minute: 0), in: berlin), createdAt: now, updatedAt: now
            )
        }
        let past = at("past", today.adding(days: -1), 23)
        let morning = at("morning", today, 0)
        let evening = at("evening", today, 23)
        let next = at("next", today.adding(days: 3), 9)
        let later = at("later", today.adding(days: 9), 9)

        #expect(nearest([past, morning, evening, next], today: today, zone: berlin) == [morning, evening])
        #expect(nearest([past, next, later], today: today, zone: berlin) == [next])
        #expect(nearest([past], today: today, zone: berlin).isEmpty)
    }
}

private let berlin = TimeZone(identifier: "Europe/Berlin")!
private let now = instant("2026-12-01T09:00:00Z")
private let valid = AppointmentDraft(
    title: "Alerji aşısı", date: LocalDate(year: 2027, month: 3, day: 16), time: LocalTime(hour: 10, minute: 0)
)

private func copy(_ base: AppointmentDraft, _ change: (inout AppointmentDraft) -> Void) -> AppointmentDraft {
    var draft = base
    change(&draft)
    return draft
}

private func instant(_ text: String) -> Date {
    ISO8601DateFormatter().date(from: text)!
}
