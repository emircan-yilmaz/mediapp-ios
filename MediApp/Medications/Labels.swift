import Foundation

nonisolated private let turkish = Locale(identifier: "tr")
nonisolated private let dayFormat = Date.FormatStyle(
    date: .abbreviated, time: .omitted, locale: turkish, timeZone: .gmt
)

nonisolated extension LocalDate {
    var display: String {
        startOfDay(in: .gmt).formatted(dayFormat)
    }

    // "1 Aralık"
    var dayMonthDisplay: String {
        startOfDay(in: .gmt).formatted(Date.FormatStyle(locale: turkish, timeZone: .gmt).day().month(.wide))
    }

    var monthDisplay: String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = turkish
        return "\(calendar.standaloneMonthSymbols[month - 1]) \(year)"
    }
}

nonisolated func weekdayName(_ isoWeekday: Int, short: Bool = false) -> String {
    var calendar = Calendar(identifier: .gregorian)
    calendar.locale = turkish
    // Calendar's lists start on Sunday.
    return (short ? calendar.shortWeekdaySymbols : calendar.weekdaySymbols)[isoWeekday % 7]
}

// "Yarın 10:30", the weekday within the week ("Cuma 10:30"), later the date ("16 Aralık 10:30").
nonisolated func dayAndTime(_ date: Date, today: LocalDate, zone: TimeZone) -> String {
    let day = LocalDate(date, in: zone)
    let name = switch today.days(to: day) {
    case 1: "Yarın"
    case 2...6: weekdayName(day.isoWeekday)
    default: day.year == today.year ? day.dayMonthDisplay : "\(day.dayMonthDisplay) \(day.year)"
    }
    return "\(name) \(LocalTime(date, in: zone))"
}

// "Yarın · 14:30", "18 Aralık Cuma · 14:30"
nonisolated func appointmentTime(_ at: Date, today: LocalDate, zone: TimeZone) -> String {
    let day = LocalDate(at, in: zone)
    let name: String
    if day == today {
        name = "Bugün"
    } else if day == today.adding(days: 1) {
        name = "Yarın"
    } else {
        let date = day.year == today.year ? day.dayMonthDisplay : "\(day.dayMonthDisplay) \(day.year)"
        name = "\(date) \(weekdayName(day.isoWeekday))"
    }
    return "\(name) · \(LocalTime(at, in: zone))"
}

// "Yok", "2 saat önce · 12:30". The clock time shows that six hours before nine is the middle of the night.
nonisolated func reminderLabel(_ minutes: Int?, start: Date?, zone: TimeZone) -> String {
    guard let minutes else { return "Yok" }
    let before: String
    if minutes % (24 * 60) == 0 {
        before = "\(minutes / (24 * 60)) gün önce"
    } else if minutes % 60 == 0 {
        before = "\(minutes / 60) saat önce"
    } else {
        before = "\(minutes) dakika önce"
    }
    guard let start else { return before }
    return "\(before) · \(LocalTime(start.addingTimeInterval(-Double(minutes) * 60), in: zone))"
}

nonisolated extension Schedule {
    // "1 tablet · tok karnına"
    var doseDetails: String {
        ["\(formatAmount(doseAmount)) \(doseUnit)", instructions].compactMap(\.self).joined(separator: " · ")
    }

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
