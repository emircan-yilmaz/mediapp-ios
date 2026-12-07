import GRDB
import SwiftUI

/// The planned doses of today and what was answered to each.
struct TodayScreen: View {
    let database: AppDatabase
    // nil until the first query runs, so the doses do not show as unmarked first.
    @State private var tables: DoseTables?

    var body: some View {
        // Past and upcoming change with the clock, not only with the tables; every half minute is close enough.
        TimelineView(.periodic(from: .now, by: 30)) { context in
            if let tables {
                let zone = TimeZone.current
                let today = LocalDate(context.date, in: zone)
                list(
                    plannedDoses(
                        from: today, to: today, medications: tables.medications, schedules: tables.schedules,
                        events: tables.events, now: context.date, zone: zone
                    ),
                    today: today,
                    zone: zone
                )
            }
        }
        .task {
            do {
                for try await value in database.doseTables() {
                    tables = value
                }
            } catch {
                assertionFailure("Today's doses could not be read: \(error)")
            }
        }
    }

    private func list(_ doses: [PlannedDose], today: LocalDate, zone: TimeZone) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(today.display), \(weekdayName(today.isoWeekday))")
                        .foregroundStyle(Color(.secondaryText))
                    if !doses.isEmpty {
                        Text("\(doses.count { $0.status == .taken }) / \(doses.count) doz alındı")
                            .font(.figtree(.headline, .semibold))
                    }
                }
                .padding(.bottom, 4)
                if doses.isEmpty {
                    Text("Bugün için planlı doz yok.")
                    Text("İlaç ekleyince dozları burada görürsün.")
                        .font(.figtree(.subheadline))
                        .foregroundStyle(Color(.secondaryText))
                }
                ForEach(doses) { DoseRow($0, zone: zone) }
            }
        }
    }
}
