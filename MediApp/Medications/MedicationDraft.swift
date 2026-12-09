import Foundation

nonisolated enum RuleKind: CaseIterable {
    case daily, weekly, everyNDays, interval, asNeeded

    var isTimed: Bool {
        self == .daily || self == .weekly || self == .everyNDays
    }
}

nonisolated struct MedicationDraft: Equatable {
    var name = ""
    var strength = ""
    var form = MedicationForm.tablet
    var kind = RuleKind.daily
    // Kept unsorted so a row doesn't jump while editing. Sorted on save.
    var times = [LocalTime(hour: 8, minute: 0)]
    var weekdays: Set<Int> = []
    var everyNDays = "2"
    var everyHours = "8"
    var firstDoseAt = LocalTime(hour: 8, minute: 0)
    var maxDosesPerDay = ""
    var shiftOnLateDose = true
    var minHoursBetween = ""
    var maxPerDay = ""
    var doseAmount = "1"
    var doseUnit: String
    var startDate: LocalDate
    var endDate: LocalDate?
    // Start of the next version. nil unless the schedule has already begun.
    var changeDate: LocalDate?
    var instructions = ""
}

nonisolated enum DraftError {
    case name, times, weekdays, everyNDays, everyHours, maxDosesPerDay, minHoursBetween, maxPerDay, doseAmount,
         doseUnit, endDate, changeDate
}

nonisolated struct IntervalDose: Equatable {
    let dayOffset: Int
    let time: LocalTime
}

nonisolated extension MedicationDraft {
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

    // Same limits as the backend.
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
                if changeDate < earliestChangeDate { errors.insert(.changeDate) }
                if let endDate, endDate < changeDate { errors.insert(.endDate) }
            } else {
                errors.insert(.changeDate)
            }
        }
        return errors
    }

    func planChanged(_ schedule: Schedule) -> Bool {
        errors().isEmpty
            && (rule != schedule.rule || parseAmount(doseAmount) != schedule.doseAmount
                || doseUnit.trimmed != schedule.doseUnit)
    }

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
            // A daily limit fixes the times, so no shifting.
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

    var intervalPattern: [IntervalDose] {
        guard let hours = number(everyHours, in: 1...72) else { return [] }
        let count: Int
        if maxDosesPerDay.isEmpty {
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

    // A plan change ends the old version the day before changeDate. Past doses keep their plan.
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

        // Start on or after changeDate leaves the old plan no days, so the whole plan moves.
        if planChanged, let changeDate, startDate < changeDate {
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

    private func dailyLimit(every hours: Int) -> Int? {
        guard let max = number(maxDosesPerDay, in: 1...24), hours <= 24, max <= 24 / hours else { return nil }
        return max
    }
}

// Turkish keyboards type a comma.
nonisolated func parseAmount(_ text: String) -> Double? {
    guard let value = Double(text.trimmed.replacing(",", with: ".")), (0.01...1000).contains(value) else { return nil }
    return value
}

nonisolated func formatAmount(_ value: Double) -> String {
    value.formatted(.number.precision(.fractionLength(0...5)).grouping(.never).locale(Locale(identifier: "tr")))
}

nonisolated private func number(_ text: String, in range: ClosedRange<Int>) -> Int? {
    Int(text).flatMap { range.contains($0) ? $0 : nil }
}

nonisolated private extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
