import SwiftUI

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
                .monospacedDigit()
            VStack(alignment: .leading, spacing: 2) {
                Text([medication.name, medication.strength].compactMap(\.self).joined(separator: " "))
                    .font(.figtree(.headline, .semibold))
                if let details {
                    Text(details)
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                }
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
        .accessibilityElement(children: .combine)
    }
}

extension DoseRow {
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
