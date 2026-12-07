import SwiftUI

/// A dose as a card: its time, medication, amount and instructions, and its state.
struct DoseRow: View {
    let time: String
    let medication: Medication
    let details: String?
    let icon: String
    let label: String
    let color: Color

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            Text(time)
                .font(.figtree(.title2))
                // Equal-width digits, so the names line up whatever the time is.
                .monospacedDigit()
            VStack(alignment: .leading, spacing: 2) {
                Text([medication.name, medication.strength].compactMap(\.self).joined(separator: " "))
                    .font(.figtree(.headline, .semibold))
                if let details {
                    Text(details)
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                }
                // Each state has its own icon and words too, never color alone.
                HStack(spacing: 6) {
                    Image(icon).resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                    Text(label).font(.figtree(.subheadline, .medium))
                }
                .foregroundStyle(color)
                .padding(.top, 4)
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(minHeight: 80)
        .background(Color(.card), in: .rect(cornerRadius: 20))
        // VoiceOver reads the card as one line: "08:00, Beloc 50 mg, 1 tablet, Alındı · 08:07".
        .accessibilityElement(children: .combine)
    }
}

extension DoseRow {
    /// A planned dose and the answer given to it.
    init(_ dose: PlannedDose, zone: TimeZone) {
        let schedule = dose.dose.schedule
        var label = dose.status.label
        if dose.status == .taken, let takenAt = dose.takenAt {
            label += " · \(LocalTime(takenAt, in: zone))"
        }
        self.init(
            time: LocalTime(dose.dose.at, in: zone).description,
            medication: dose.medication,
            details: ["\(formatAmount(schedule.doseAmount)) \(schedule.doseUnit)", schedule.instructions]
                .compactMap(\.self).joined(separator: " · "),
            icon: dose.status.icon,
            label: label,
            color: dose.status.color
        )
    }

    /// A dose taken outside the plan, at the time it was taken.
    init(_ extra: ExtraDose, zone: TimeZone) {
        self.init(
            time: LocalTime(extra.event.occurredAt, in: zone).description,
            medication: extra.medication,
            details: nil,
            icon: DoseStatus.taken.icon,
            label: "Plan dışında alındı",
            color: DoseStatus.taken.color
        )
    }
}

/// How each state looks, on a dose card and in the calendar.
extension DoseStatus {
    var label: String {
        switch self {
        case .taken: "Alındı"
        case .skipped: "Atlandı"
        case .unmarked: "İşaretlenmedi"
        case .upcoming: "Bekliyor"
        }
    }

    var icon: String {
        switch self {
        case .taken: "check_circle_fill"
        case .skipped: "minus_circle_fill"
        case .unmarked: "question_fill"
        case .upcoming: "clock_fill"
        }
    }

    var color: Color {
        switch self {
        case .taken: Color(.doseTaken)
        case .unmarked: Color(.doseUnmarked)
        case .skipped, .upcoming: Color(.secondaryText)
        }
    }
}
