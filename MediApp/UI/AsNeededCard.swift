import SwiftUI

struct AsNeededCard: View {
    let item: AsNeededMedication
    let zone: TimeZone
    let onTake: () -> Void
    @State private var early = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At the largest text sizes the button goes under the text, or names break mid-word.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HStack(spacing: 12) {
                FormIcon(form: item.medication.form)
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
            }
            Button {
                if item.status.nextAllowedAt == nil { onTake() } else { early = true }
            } label: {
                Text("Aldım")
                    .font(.figtree(.headline, .semibold))
                    .foregroundStyle(Color(.onAccent))
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(16)
        .background(Color(.card), in: .rect(cornerRadius: 20))
        .alert("Henüz erken", isPresented: $early) {
            Button("Yine de aldım", action: onTake)
            Button("Vazgeç", role: .cancel) {}
        } message: {
            Text("\(item.medication.name) için en erken \(moment(item.status.nextAllowedAt ?? .now, zone: zone)). "
                + "Yine de aldıysan kaydedebilirsin.")
        }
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

private func moment(_ date: Date, zone: TimeZone) -> String {
    let day = LocalDate(date, in: zone)
    let time = LocalTime(date, in: zone).description
    return day == LocalDate(.now, in: zone) ? time : "\(day.display) \(time)"
}
