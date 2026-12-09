import AlarmKit
import CoreText
import GRDB
import SwiftUI

@main
struct MediAppApp: App {
    private let database: AppDatabase

    // Local profile until sign-up, which will have to move its rows to the backend's profile.
    private let profileId: String = {
        if let id = UserDefaults.standard.string(forKey: "profileId") { return id }
        let id = newId()
        UserDefaults.standard.set(id, forKey: "profileId")
        return id
    }()

    init() {
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        assert(UIFont(name: "Figtree-SemiBold", size: 17) != nil, "Figtree is not in the app bundle")
        database = .shared
    }

    var body: some Scene {
        WindowGroup {
            Home(database: database, profileId: profileId)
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

private struct Home: View {
    let database: AppDatabase
    let profileId: String
    @AppStorage("themeMode") private var themeMode = ThemeMode.system
    @State private var tab = HomeTab.today
    @State private var ringingWindow = RingingAlarmWindow()
    @State private var alarmPermission = AlarmManager.shared.authorizationState
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        TabView(selection: $tab) {
            ForEach(HomeTab.allCases, id: \.self) { t in
                Tab(t.title, image: t.icon(selected: t == tab), value: t) {
                    VStack(alignment: .leading, spacing: 24) {
                        // Today puts its title under the date.
                        if t != .today {
                            Text(t.title).font(.figtree(.title, .semibold))
                        }
                        if t == .today {
                            TodayScreen(database: database, alarmPermission: alarmPermission)
                        }
                        if t == .calendar {
                            CalendarScreen(database: database)
                        }
                        if t == .medications {
                            MedicationsScreen(database: database, profileId: profileId, alarmPermission: $alarmPermission)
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
            do {
                for try await _ in database.doseTables() {
                    syncAlarms(database)
                }
            } catch {
                assertionFailure("The doses for the alarms could not be read: \(error)")
            }
        }
        .task {
            // iOS shows no ringing alarm while the app is in front.
            for await alarms in AlarmManager.shared.alarmUpdates {
                let alerting = alarms.first { $0.state == .alerting }
                ringingWindow.show(alerting, database: database, colorScheme: themeMode.colorScheme)
            }
        }
        .task {
            // Watched here for the app's whole life: a new watcher's first value is the one from launch.
            for await state in AlarmManager.shared.authorizationUpdates {
                alarmPermission = state
            }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            // Rung alarms free up slots, and the time zone may have changed.
            syncAlarms(database)
            // Alarms may have been allowed in Settings meanwhile.
            alarmPermission = AlarmManager.shared.authorizationState
        }
    }
}
