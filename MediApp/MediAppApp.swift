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
        .onChange(of: scenePhase) { _, phase in
            // Rung alarms free up slots, and the time zone may have changed.
            if phase == .active { syncAlarms(database) }
        }
    }
}
