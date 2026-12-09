import Foundation

nonisolated enum RuleKind: CaseIterable {
    case daily, weekly, everyNDays, interval, asNeeded

    /// The kinds planned at clock times.
    var isTimed: Bool {
        self == .daily || self == .weekly || self == .everyNDays
    }
}

/// What the edit screen holds while the user types. Numbers stay as typed text until saving, and the fields of
/// every rule kind are kept, so switching the kind back and forth loses nothing.
nonisolated struct MedicationDraft: Equatable {
    var name = ""
    var strength = ""
    var form = MedicationForm.tablet
    var kind = RuleKind.daily
    /// In the order they were added, so a row does not jump while its time is being changed. Sorted when saved.
    var times = [LocalTime(hour: 8, minute: 0)]
    /// ISO weekdays: 1 is Monday.
    var weekdays: Set<Int> = []
    var everyNDays = "2"
    var everyHours = "8"
    var firstDoseAt = LocalTime(hour: 8, minute: 0)
    /// Blank means no daily limit: the interval keeps going through the night.
    var maxDosesPerDay = ""
    var shiftOnLateDose = true
    var minHoursBetween = ""
    var maxPerDay = ""
    var doseAmount = "1"
    var doseUnit: String
    var startDate: LocalDate
    var endDate: LocalDate?
    /// The day the next schedule version starts; set while editing a schedule that has already begun.
    var changeDate: LocalDate?
    var instructions = ""
}

nonisolated enum DraftError {
    case name, times, weekdays, everyNDays, everyHours, maxDosesPerDay, minHoursBetween, maxPerDay, doseAmount,
         doseUnit, endDate, changeDate
}

/// A dose in the form's interval preview; `dayOffset` is 1 for a dose after midnight of the first day.
nonisolated struct IntervalDose: Equatable {
    let dayOffset: Int
    let time: LocalTime
}

nonisolated extension MedicationDraft {
    /// Opens a saved medication and its schedule in the form. A change to a started schedule begins today, or
    /// tomorrow when a dose was `answeredToday`: that day stays on the old plan.
    init(medication: Medication, schedule: Schedule, today: LocalDate = .today, answeredToday: Bool = false) {
        self.init(
            name: medication.name,
            strength: medication.strength ?? "",
            form: medication.form,
            doseAmount: formatAmount(schedule.doseAmount),
            doseUnit: schedule.doseUnit,
            startDate: schedule.startDate,
            endDate: schedule.endDate,
            changeDate: schedule.startDate <= today ? today.adding(days: answeredToday ? 1 : 0) : nil,
            instructions: schedule.instructions ?? ""
        )
        switch schedule.rule {
        case .daily(let rule):
            kind = .daily
            times = rule.times.sorted()
        case .weekly(let rule):
            kind = .weekly
            weekdays = Set(rule.weekdays)
            times = rule.times.sorted()
        case .everyNDays(let rule):
            kind = .everyNDays
            everyNDays = String(rule.n)
            times = rule.times.sorted()
        case .interval(let rule):
            kind = .interval
            everyHours = String(rule.everyHours)
            firstDoseAt = rule.firstDoseAt
            shiftOnLateDose = rule.shiftOnLateDose
            maxDosesPerDay = rule.maxDosesPerDay.map(String.init) ?? ""
        case .asNeeded(let rule):
            kind = .asNeeded
            minHoursBetween = rule.minHoursBetween.map(String.init) ?? ""
            maxPerDay = rule.maxPerDay.map(String.init) ?? ""
        }
    }

    /// Same limits as the backend, so a saved medication is never rejected there. `versioning` is true when saving
    /// will start a new schedule version on `changeDate`, which can be `earliestChangeDate` at the soonest.
    func errors(versioning: Bool = false, earliestChangeDate: LocalDate = .today) -> Set<DraftError> {
        var errors = Set<DraftError>()
        if name.trimmed.isEmpty { errors.insert(.name) }
        if kind.isTimed && times.isEmpty { errors.insert(.times) }
        if kind == .weekly && weekdays.isEmpty { errors.insert(.weekdays) }
        if kind == .everyNDays && number(everyNDays, in: 2...365) == nil { errors.insert(.everyNDays) }
        if kind == .interval {
            let hours = number(everyHours, in: 1...72)
            if hours == nil { errors.insert(.everyHours) }
            if let hours, !maxDosesPerDay.isEmpty, dailyLimit(every: hours) == nil { errors.insert(.maxDosesPerDay) }
        }
        if kind == .asNeeded {
            if !minHoursBetween.isEmpty && number(minHoursBetween, in: 1...72) == nil {
                errors.insert(.minHoursBetween)
            }
            if !maxPerDay.isEmpty && number(maxPerDay, in: 1...24) == nil { errors.insert(.maxPerDay) }
        }
        if parseAmount(doseAmount) == nil { errors.insert(.doseAmount) }
        if doseUnit.trimmed.isEmpty { errors.insert(.doseUnit) }
        if let endDate, endDate < startDate { errors.insert(.endDate) }
        if versioning {
            if let changeDate {
                // Days already passed, and a day with an answer, keep the plan they were on.
                if changeDate < earliestChangeDate { errors.insert(.changeDate) }
                if let endDate, endDate < changeDate { errors.insert(.endDate) }
            } else {
                errors.insert(.changeDate)
            }
        }
        return errors
    }

    /// Whether the rule or the dose differs from `schedule`; these changes start a new schedule version.
    func planChanged(_ schedule: Schedule) -> Bool {
        errors().isEmpty
            && (rule != schedule.rule || parseAmount(doseAmount) != schedule.doseAmount
                || doseUnit.trimmed != schedule.doseUnit)
    }

    /// The rule to save. Call only when `errors()` is empty.
    var rule: ScheduleRule {
        let times = Set(times).sorted()
        switch kind {
        case .daily:
            return .daily(.init(times: times))
        case .weekly:
            return .weekly(.init(weekdays: weekdays.sorted(), times: times))
        case .everyNDays:
            return .everyNDays(.init(n: Int(everyNDays)!, times: times))
        case .interval:
            // A daily limit keeps the times fixed, so a late dose cannot move the plan.
            let max = Int(maxDosesPerDay)
            let rule = ScheduleRule.Interval(
                everyHours: Int(everyHours)!,
                firstDoseAt: firstDoseAt,
                shiftOnLateDose: shiftOnLateDose && max == nil,
                maxDosesPerDay: max
            )
            return .interval(rule)
        case .asNeeded:
            return .asNeeded(.init(minHoursBetween: Int(minHoursBetween), maxPerDay: Int(maxPerDay)))
        }
    }

    /// The clock times one day's interval plan would use, for the form's preview. With no daily limit the pattern
    /// covers the 24 hours from `firstDoseAt`, so a dose that falls into the night shows up.
    var intervalPattern: [IntervalDose] {
        guard let hours = number(everyHours, in: 1...72) else { return [] }
        let count: Int
        if maxDosesPerDay.isEmpty {
            // More than a day between doses has no daily pattern; a "daily doses" preview would mislead.
            guard hours <= 24 else { return [] }
            count = (24 + hours - 1) / hours
        } else {
            guard let max = dailyLimit(every: hours) else { return [] }
            count = max
        }
        let first = firstDoseAt.hour * 60 + firstDoseAt.minute
        return (0..<count).map { i in
            let total = first + i * hours * 60
            let time = LocalTime(hour: total / 60 % 24, minute: total % 60)
            return IntervalDose(dayOffset: total / (24 * 60), time: time)
        }
    }

    /// The rows to save. `medication` and `schedule` are the saved rows when editing and nil when adding; their
    /// fields that the screen does not show (notes, archive date...) are kept as they are. Call only when `errors()`
    /// is empty.
    ///
    /// When the rule or the dose changes and the plan has days before `changeDate`, the old row ends the day before
    /// it and a new row starts on it, so past doses keep the plan they were taken under. Moving the start of a version
    /// also moves `previous`'s end, so the two plans stay in order.
    func rows(
        profileId: String, medication: Medication?, schedule: Schedule?, now: Date, previous: Schedule? = nil
    ) -> (Medication, [Schedule]) {
        let rule = self.rule
        let amount = parseAmount(doseAmount)!
        let unit = doseUnit.trimmed
        let instructions = self.instructions.trimmed.isEmpty ? nil : self.instructions.trimmed
        var m = medication
            ?? Medication(id: newId(), profileId: profileId, name: "", form: form, createdAt: now, updatedAt: now)
        m.name = name.trimmed
        m.strength = strength.trimmed.isEmpty ? nil : strength.trimmed
        m.form = form
        m.updatedAt = now

        func newSchedule(startDate: LocalDate) -> Schedule {
            Schedule(
                id: newId(), medicationId: m.id, startDate: startDate, endDate: endDate, doseAmount: amount,
                doseUnit: unit, instructions: instructions, rule: rule, createdAt: now, updatedAt: now
            )
        }
        // The previous version ends the day before `start`.
        func previousEnding(before start: LocalDate) -> Schedule? {
            guard var previous else { return nil }
            previous.endDate = start.adding(days: -1)
            previous.updatedAt = now
            return previous
        }

        guard let schedule else { return (m, [newSchedule(startDate: startDate)]) }

        let planChanged = schedule.rule != rule || schedule.doseAmount != amount || schedule.doseUnit != unit
        let startMoved = schedule.startDate != startDate
        let changed = planChanged || schedule.endDate != endDate || schedule.instructions != instructions || startMoved
        guard changed else { return (m, [schedule]) }

        // A start moved to the change date or later leaves no day for the old plan; the whole plan moves instead.
        if planChanged, let changeDate, startDate < changeDate {
            // A start move made before the rule change still applies to the days the old plan keeps.
            var ended = schedule
            ended.startDate = startDate
            ended.endDate = min(schedule.endDate ?? changeDate, changeDate.adding(days: -1))
            ended.updatedAt = now
            let previousEnd = startMoved ? previousEnding(before: startDate) : nil
            return (m, [previousEnd, ended, newSchedule(startDate: changeDate)].compactMap(\.self))
        }

        var updated = schedule
        updated.startDate = startDate
        updated.endDate = endDate
        updated.doseAmount = amount
        updated.doseUnit = unit
        updated.instructions = instructions
        updated.rule = rule
        updated.updatedAt = now
        let previousEnd = startMoved ? previousEnding(before: startDate) : nil
        return (m, [previousEnd, updated].compactMap(\.self))
    }

    /// The daily limit when it fits: the interval is a day at most and the doses fit within a day.
    private func dailyLimit(every hours: Int) -> Int? {
        guard let max = number(maxDosesPerDay, in: 1...24), hours <= 24, max <= 24 / hours else { return nil }
        return max
    }
}

/// "0,5" and "0.5" are both accepted; Turkish keyboards type a comma.
nonisolated func parseAmount(_ text: String) -> Double? {
    guard let value = Double(text.trimmed.replacing(",", with: ".")), (0.01...1000).contains(value) else { return nil }
    return value
}

/// 1 → "1", 0.5 → "0,5".
nonisolated func formatAmount(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...5)).grouping(.never).locale(Locale(identifier: "tr")))
}

/// The typed number when it is one and in `range`.
nonisolated private func number(_ text: String, in range: ClosedRange<Int>) -> Int? {
    Int(text).flatMap { range.contains($0) ? $0 : nil }
}

nonisolated private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
