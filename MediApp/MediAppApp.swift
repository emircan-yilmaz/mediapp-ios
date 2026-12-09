import AlarmKit
import CoreText
import GRDB
import SwiftUI

@main
struct MediAppApp: App {
    /// A single connection for every screen, open as long as the app runs.
    private let database: AppDatabase

    /// The person whose medications are kept on this phone. Made once on first use, before any account exists;
    /// signing up later will have to move the rows to the profile the backend creates.
    private let profileId: String = {
        if let id = UserDefaults.standard.string(forKey: "profileId") { return id }
        let id = newId()
        UserDefaults.standard.set(id, forKey: "profileId")
        return id
    }()

    init() {
        // Registering every bundled font here saves listing each file in Info.plist.
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        assert(UIFont(name: "Figtree-SemiBold", size: 17) != nil, "Figtree is not in the app bundle")
        // Nothing works without it, and failing to open it means a broken install, not something to work around.
        database = try! AppDatabase.onDisk()
    }

    var body: some Scene {
        WindowGroup {
            Home(database: database, profileId: profileId)
                // The app's text is Turkish only, so the pickers' months and clocks are too.
                .environment(\.locale, Locale(identifier: "tr"))
        }
    }
}

private enum HomeTab: CaseIterable {
    case today, calendar, medications, profile

    var title: String {
        switch self {
        case .today: "Bugün"
        case .calendar: "Takvim"
        case .medications: "İlaçlar"
        case .profile: "Profil"
        }
    }

    /// Filled when selected, bold outline otherwise.
    func icon(selected: Bool) -> String {
        let name = switch self {
        case .today: "house"
        case .calendar: "calendar"
        case .medications: "pill"
        case .profile: "user"
        }
        return name + (selected ? "_fill" : "_bold")
    }
}

/// The four tabs. Switching is a single state value; tabs are not screens stacked on each other.
private struct Home: View {
    let database: AppDatabase
    let profileId: String
    @AppStorage("themeMode") private var themeMode = ThemeMode.system
    @State private var tab = HomeTab.today
    @State private var ringingWindow = RingingAlarmWindow()
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $tab) {
            ForEach(HomeTab.allCases, id: \.self) { t in
                Tab(t.title, image: t.icon(selected: t == tab), value: t) {
                    VStack(alignment: .leading, spacing: 24) {
                        Text(t.title).font(.figtree(.title, .semibold))
                        if t == .today {
                            TodayScreen(database: database)
                        }
                        if t == .calendar {
                            CalendarScreen(database: database)
                        }
                        if t == .medications {
                            MedicationsScreen(database: database, profileId: profileId)
                        }
                        if t == .profile {
                            ProfileScreen(themeMode: $themeMode)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .foregroundStyle(Color(.text))
                    .background(Color(.background))
                }
            }
        }
        .font(.figtree(.body))
        .preferredColorScheme(themeMode.colorScheme)
        .task {
            // Every change to medications, schedules or answers sets the alarms again, wherever it is made.
            do {
                for try await _ in database.doseTables() {
                    syncAlarms(database)
                }
            } catch {
                assertionFailure("The doses for the alarms could not be read: \(error)")
            }
        }
        .task {
            // While the app is in front the system shows a ringing alarm nowhere, so the app shows it itself.
            for await alarms in AlarmManager.shared.alarmUpdates {
                let alerting = alarms.first { $0.state == .alerting }
                ringingWindow.show(alerting, database: database, colorScheme: themeMode.colorScheme)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            // Alarms that rang while the app was away make room for the next ones, and the time zone may have changed.
            if phase == .active { syncAlarms(database) }
        }
    }
}
