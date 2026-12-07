import GRDB
import SwiftUI

/// The calendar tab: a month at a glance, the chosen day's planned and off-plan doses, and the medications taken when
/// needed.
struct CalendarScreen: View {
    let database: AppDatabase
    // nil until the first query runs, so the doses do not show as unmarked first.
    @State private var tables: DoseTables?
    /// The first day of the month on screen.
    @State private var month = LocalDate(year: LocalDate.today.year, month: LocalDate.today.month, day: 1)
    @State private var selected = LocalDate.today
    /// The medication whose "Aldım" came before its earliest time, waiting for an answer to the warning.
    @State private var early: AsNeededMedication?
    /// The dose just saved, confirmed at the bottom for a while.
    @State private var saved: ExtraDose?
    @State private var failed = false

    var body: some View {
        // Past and upcoming change with the clock, not only with the tables; every half minute is close enough.
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            if let tables {
                // The clock rather than the timeline's last tick: a dose just saved must count at once, or a second
                // "Aldım" would not be warned about.
                let now = Date.now
                let zone = TimeZone.current
                // The grid shows whole weeks around the month, so it always starts on a Monday.
                let gridStart = month.adding(days: 1 - month.isoWeekday)
                let gridEnd = gridStart.adding(days: 41)
                let doses = plannedDoses(
                    from: gridStart, to: gridEnd, medications: tables.medications, schedules: tables.schedules,
                    events: tables.events, now: now, zone: zone
                )
                let extras = extraDoses(
                    from: gridStart, to: gridEnd, medications: tables.medications, events: tables.events, zone: zone
                )
                let today = LocalDate(now, in: zone)
                content(
                    gridStart: gridStart,
                    dosesByDay: Dictionary(grouping: doses) { LocalDate($0.dose.at, in: zone) },
                    extrasByDay: Dictionary(grouping: extras) { LocalDate($0.event.occurredAt, in: zone) },
                    asNeeded: asNeededMedications(
                        today: today, medications: tables.medications, schedules: tables.schedules,
                        events: tables.events, now: now
                    ),
                    today: today,
                    zone: zone
                )
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let saved {
                Text("\(saved.medication.name) alındı olarak kaydedildi.")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                    .background(Color(.accentContainer), in: .rect(cornerRadius: 16))
                    .padding(.top, 8)
            }
        }
        .task(id: saved) {
            try? await Task.sleep(for: .seconds(4))
            if !Task.isCancelled { saved = nil }
        }
        .alert(
            "Henüz erken",
            isPresented: Binding { early != nil } set: { if !$0 { early = nil } },
            presenting: early
        ) { item in
            Button("Yine de aldım") { take(item) }
            Button("Vazgeç", role: .cancel) {}
        } message: { item in
            Text("\(item.medication.name) için en erken \(moment(item.status.nextAllowedAt ?? .now, zone: .current)). "
                + "Yine de aldıysan kaydedebilirsin.")
        }
        .alert("Yapılamadı. Bir daha dene.", isPresented: $failed) {}
        .task {
            do {
                for try await value in database.doseTables() {
                    tables = value
                }
            } catch {
                assertionFailure("The calendar's doses could not be read: \(error)")
            }
        }
    }

    private func content(
        gridStart: LocalDate,
        dosesByDay: [LocalDate: [PlannedDose]],
        extrasByDay: [LocalDate: [ExtraDose]],
        asNeeded: [AsNeededMedication],
        today: LocalDate,
        zone: TimeZone
    ) -> some View {
        let doses = dosesByDay[selected] ?? []
        let extras = extrasByDay[selected] ?? []
        return ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                monthHeader(today: today)
                // Each day's cell says its full date to VoiceOver, so the column names would only repeat it.
                HStack(spacing: 0) {
                    ForEach(1...7, id: \.self) { weekday in
                        Text(weekdayName(weekday, short: true)).frame(maxWidth: .infinity)
                    }
                }
                .font(.figtree(.footnote, .medium))
                .foregroundStyle(Color(.secondaryText))
                .accessibilityHidden(true)
                VStack(spacing: 0) {
                    ForEach(0..<6) { row in
                        HStack(spacing: 0) {
                            ForEach(0..<7) { column in
                                let date = gridStart.adding(days: row * 7 + column)
                                DayCell(
                                    date: date,
                                    inMonth: date.month == month.month,
                                    isToday: date == today,
                                    isSelected: date == selected,
                                    mark: dayMark(dosesByDay[date] ?? []),
                                    hasExtra: extrasByDay[date] != nil
                                ) { select(date) }
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(selected.display), \(weekdayName(selected.isoWeekday))")
                        .font(.figtree(.headline, .semibold))
                    if !doses.isEmpty {
                        Text(selected > today
                            ? "\(doses.count) doz planlı"
                            : "\(doses.count { $0.status == .taken }) / \(doses.count) doz alındı")
                            .font(.figtree(.subheadline))
                            .foregroundStyle(Color(.secondaryText))
                    }
                }
                .padding(.top, 12)
                .padding(.bottom, 4)
                if doses.isEmpty && extras.isEmpty {
                    Text("Bu gün için planlı doz yok.").foregroundStyle(Color(.secondaryText))
                }
                ForEach(doses) { DoseRow($0, zone: zone) }
                if !extras.isEmpty {
                    sectionTitle("Plan dışında alınan dozlar")
                    ForEach(extras) { DoseRow($0, zone: zone) }
                }
                if selected == today && !asNeeded.isEmpty {
                    sectionTitle("Gerektiğinde alınan ilaçlar")
                    ForEach(asNeeded) { item in
                        AsNeededCard(item: item, zone: zone) {
                            if item.status.nextAllowedAt == nil { take(item) } else { early = item }
                        }
                    }
                }
            }
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.figtree(.headline, .semibold))
            .padding(.top, 12)
            .padding(.bottom, 4)
    }

    private func take(_ item: AsNeededMedication) {
        do {
            saved = ExtraDose(medication: item.medication, event: try database.takeAsNeeded(item))
            AccessibilityNotification.Announcement("\(item.medication.name) alındı olarak kaydedildi.").post()
        } catch {
            failed = true
        }
    }

    private func monthHeader(today: LocalDate) -> some View {
        HStack(spacing: 0) {
            Text(month.monthDisplay)
                .font(.figtree(.title2, .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button { move(-1, today: today) } label: {
                Image("arrow_left_bold").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Önceki ay")
            Button { move(1, today: today) } label: {
                Image("arrow_left_bold").rotationEffect(.degrees(180)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Sonraki ay")
        }
        .foregroundStyle(Color(.text))
    }

    /// Another month opens on today if it holds today, otherwise on its first day.
    private func move(_ months: Int, today: LocalDate) {
        let index = month.year * 12 + month.month - 1 + months
        month = LocalDate(year: index / 12, month: index % 12 + 1, day: 1)
        selected = (today.year, today.month) == (month.year, month.month) ? today : month
    }

    /// A day from the weeks around the month opens its own month.
    private func select(_ date: LocalDate) {
        selected = date
        month = LocalDate(year: date.year, month: date.month, day: 1)
    }
}

/// A day of the month grid: its number and one mark for its planned doses.
private struct DayCell: View {
    let date: LocalDate
    let inMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let mark: DoseStatus?
    /// A day with only doses taken outside the plan still gets a mark.
    let hasExtra: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 2) {
                Text("\(date.day)")
                    .font(.figtree(.body, isToday ? .semibold : .regular))
                    .foregroundStyle(numberColor)
                // The space is kept even without a mark so the day numbers line up.
                Color.clear.frame(height: 18).overlay {
                    if let mark {
                        Image(mark.icon).resizable().frame(width: 16, height: 16).foregroundStyle(mark.color)
                    } else if hasExtra {
                        Image("pill_fill").resizable().frame(width: 16, height: 16).foregroundStyle(.tint)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(isSelected ? Color(.accentContainer) : .clear, in: .rect(cornerRadius: 12))
            .overlay {
                if isToday && !isSelected {
                    RoundedRectangle(cornerRadius: 12).stroke(.tint, lineWidth: 1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            [date.display, isToday ? "bugün" : nil, mark?.label, hasExtra ? "plan dışında doz alındı" : nil]
                .compactMap(\.self).joined(separator: ", ")
        )
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var numberColor: Color {
        if isSelected { return Color(.text) }
        if !inMonth { return Color(.secondaryText).opacity(0.45) }
        return isToday ? .accentColor : Color(.text)
    }
}

/// A medication taken when needed: where it stands against its limits, and the button to record a dose.
private struct AsNeededCard: View {
    let item: AsNeededMedication
    let zone: TimeZone
    let onTake: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text([item.medication.name, item.medication.strength].compactMap(\.self).joined(separator: " "))
                    .font(.figtree(.headline, .semibold))
                Text(status).font(.figtree(.subheadline))
                Text("\(formatAmount(item.schedule.doseAmount)) \(item.schedule.doseUnit) · \(lastDose)")
                    .font(.figtree(.subheadline))
                    .foregroundStyle(Color(.secondaryText))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
            Button(action: onTake) {
                Text("Aldım")
                    .font(.figtree(.headline, .semibold))
                    .foregroundStyle(Color(.onAccent))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(16)
        .background(Color(.card), in: .rect(cornerRadius: 20))
    }

    private var status: String {
        let count = item.status.takenInLast24Hours
        let next = item.status.nextAllowedAt.map { moment($0, zone: zone) }
        switch (next, item.rule.maxPerDay) {
        case (nil, nil) where item.rule.minHoursBetween == nil: return "Son 24 saatte \(count) doz"
        case (let next?, let max?): return "En erken \(next) · 24 saatte \(count)/\(max)"
        case (let next?, nil): return "En erken \(next)"
        case (nil, let max?): return "Şimdi alabilirsin · 24 saatte \(count)/\(max)"
        case (nil, nil): return "Şimdi alabilirsin"
        }
    }

    private var lastDose: String {
        item.status.lastTakenAt.map { "son doz \(moment($0, zone: zone))" } ?? "henüz alınmadı"
    }
}

/// "19:20" today, or "3 Ara 2026 09:00" on another day, so a time never points at the wrong day.
private func moment(_ date: Date, zone: TimeZone) -> String {
    let day = LocalDate(date, in: zone)
    let time = LocalTime(date, in: zone).description
    return day == LocalDate(.now, in: zone) ? time : "\(day.display) \(time)"
}
