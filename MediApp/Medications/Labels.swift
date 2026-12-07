import Foundation

// The app's text is Turkish only, so dates and day names are too, whatever the phone's language is.
nonisolated private let turkish = Locale(identifier: "tr")
nonisolated private let dayFormat = Date.FormatStyle(
    date: .abbreviated, time: .omitted, locale: turkish, timeZone: .gmt
)

nonisolated extension LocalDate {
    /// "1 Ara 2026".
    var display: String {
        startOfDay(in: .gmt).formatted(dayFormat)
    }

    /// "Aralık 2026": the month this day is in.
    var monthDisplay: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = turkish
        return "\(calendar.standaloneMonthSymbols[month - 1]) \(year)"
    }
}

/// "Pazartesi", or "Pzt" when `short`. 1 is Monday, as in the schedule rules.
nonisolated func weekdayName(_ isoWeekday: Int, short: Bool = false) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = turkish
    // Calendar's lists start on Sunday.
    return (short ? calendar.shortWeekdaySymbols : calendar.weekdaySymbols)[isoWeekday % 7]
}

nonisolated extension Schedule {
    /// "1 tablet · Her gün · 08:00, 20:00".
    var summary: String {
        let times = { (times: [LocalTime]) in times.map(\.description).joined(separator: ", ") }
        let plan: String = switch rule {
        case .daily(let rule):
            "Her gün · \(times(rule.times))"
        case .weekly(let rule):
            rule.weekdays.sorted().map { weekdayName($0, short: true) }.joined(separator: ", ")
                + " · " + times(rule.times)
        case .everyNDays(let rule):
            "\(rule.n) günde bir · \(times(rule.times))"
        case .interval(let rule):
            if let max = rule.maxDosesPerDay {
                "\(rule.everyHours) saatte bir · günde \(max) doz · ilk doz \(rule.firstDoseAt)"
            } else {
                "\(rule.everyHours) saatte bir · ilk doz \(rule.firstDoseAt)"
            }
        case .asNeeded(let rule):
            [
                "Gerektiğinde",
                rule.minHoursBetween.map { "en az \($0) saat arayla" },
                rule.maxPerDay.map { "24 saatte en fazla \($0)" },
            ].compactMap(\.self).joined(separator: " · ")
        }
        return "\(formatAmount(doseAmount)) \(doseUnit) · \(plan)"
    }
}

nonisolated extension MedicationForm {
    var label: String {
        switch self {
        case .tablet: "Tablet"
        case .capsule: "Kapsül"
        case .syrup: "Şurup"
        case .drops: "Damla"
        case .spray: "Sprey"
        case .inhaler: "İnhaler"
        case .injection: "İğne"
        case .cream: "Krem"
        case .patch: "Bant"
        case .suppository: "Fitil"
        case .other: "Diğer"
        }
    }

    /// The list's icon. Tablet and capsule are both swallowed, but their shapes differ.
    var icon: String {
        switch self {
        case .tablet: "tablet_fill"
        case .capsule: "pill_fill"
        case .syrup: "syrup_fill"
        case .drops: "drop_fill"
        case .spray: "spray_fill"
        case .inhaler: "inhaler_fill"
        case .injection: "syringe_fill"
        case .cream: "cream_fill"
        case .patch: "bandaid_fill"
        case .suppository: "suppository_fill"
        case .other: "question_fill"
        }
    }

    var defaultUnit: String {
        switch self {
        case .tablet: "tablet"
        case .capsule: "kapsül"
        case .syrup: "ml"
        case .drops: "damla"
        case .spray: "fıs"
        case .inhaler: "puf"
        case .injection, .other: "doz"
        case .cream: "uygulama"
        case .patch: "bant"
        case .suppository: "fitil"
        }
    }
}

nonisolated extension RuleKind {
    var label: String {
        switch self {
        case .daily: "Her gün"
        case .weekly: "Haftanın belli günleri"
        case .everyNDays: "Birkaç günde bir"
        case .interval: "Birkaç saatte bir"
        case .asNeeded: "Gerektiğinde"
        }
    }
}
