import GRDB
import SwiftUI

/// The medications on this phone, and the way to add one.
struct MedicationsScreen: View {
    let database: AppDatabase
    let profileId: String
    // nil while the first query runs, so the empty message does not flash before the list.
    @State private var medications: [Medication]?
    @State private var schedules: [String: Schedule] = [:]
    @State private var openForm: FormTarget?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if medications?.isEmpty == true {
                    Text("Henüz ilaç eklenmedi.")
                    Text("Eklediğin ilaçlar burada listelenir.")
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                }
                ForEach(medications ?? []) { medication in
                    Button { openForm = FormTarget(medicationId: medication.id) } label: {
                        MedicationCard(medication: medication, schedule: schedules[medication.id])
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button { openForm = FormTarget(medicationId: nil) } label: {
                Label { Text("İlaç ekle") } icon: { Image("plus_bold") }
                    .font(.figtree(.headline, .semibold))
                    .foregroundStyle(Color(.onAccent))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .frame(maxWidth: .infinity, alignment: .trailing)
            .padding(.top, 8)
        }
        .sheet(item: $openForm) { target in
            MedicationEditScreen(database: database, profileId: profileId, medicationId: target.medicationId)
        }
        .task {
            // A new value comes with every change to the tables, wherever it is made.
            let observation = ValueObservation.tracking { db in
                (
                    try Medication
                        .filter(Column("deletedAt") == nil)
                        .order(Column("name").collating(.localizedStandardCompare))
                        .fetchAll(db),
                    try Schedule.filter(Column("deletedAt") == nil).fetchAll(db)
                )
            }
            do {
                for try await (rows, plans) in observation.values(in: database.queue) {
                    medications = rows
                    // The newest version of each medication's schedule.
                    schedules = Dictionary(plans.map { ($0.medicationId, $0) }) { a, b in
                        a.startDate >= b.startDate ? a : b
                    }
                }
            } catch {
                assertionFailure("The medication list could not be read: \(error)")
            }
        }
    }
}

/// Which medication the form opens; nil adds a new one.
private struct FormTarget: Identifiable {
    let medicationId: String?

    var id: String {
        medicationId ?? ""
    }
}

private struct MedicationCard: View {
    let medication: Medication
    let schedule: Schedule?

    var body: some View {
        HStack(spacing: 16) {
            Image(medication.form.icon)
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .background(Color(.accentContainer), in: .circle)
                .accessibilityLabel(medication.form.label)
            VStack(alignment: .leading, spacing: 2) {
                Text([medication.name, medication.strength].compactMap(\.self).joined(separator: " "))
                    .font(.figtree(.headline, .semibold))
                if let schedule {
                    Text(schedule.summary)
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                    if schedule.startDate > .today {
                        Text("\(schedule.startDate.display) tarihinden itibaren")
                            .font(.figtree(.footnote, .medium))
                            .foregroundStyle(.tint)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(minHeight: 72)
        .background(Color(.card), in: .rect(cornerRadius: 20))
        .contentShape(.rect(cornerRadius: 20))
    }
}
