import AlarmKit
import CoreText
import GRDB
import SwiftUI
import UserNotifications

@main
struct MediAppApp: App {
    private let database: AppDatabase
    private let account: Account
    private let sync: Sync

    // This phone's profile; sync takes the account's profile from the URL, so the two may differ.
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
        account = Account()
        sync = Sync(database: database, account: account, profileId: profileId)
    }

    var body: some Scene {
        WindowGroup {
            Home(database: database, profileId: profileId, account: account, sync: sync)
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
    let account: Account
    let sync: Sync
    @AppStorage("themeMode") private var themeMode = ThemeMode.system
    @State private var tab = HomeTab.today
    @State private var ringingWindow = RingingAlarmWindow()
    @State private var alarmPermission = AlarmManager.shared.authorizationState
    @State private var notificationPermission = UNAuthorizationStatus.notDetermined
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
                            TodayScreen(database: database, profileId: profileId, alarmPermission: alarmPermission, notificationPermission: $notificationPermission)
                        }
                        if t == .calendar {
                            CalendarScreen(database: database, profileId: profileId, alarmPermission: $alarmPermission, notificationPermission: $notificationPermission)
                        }
                        if t == .medications {
                            MedicationsScreen(database: database, profileId: profileId, alarmPermission: $alarmPermission, notificationPermission: $notificationPermission)
                        }
                        if t == .profile {
                            ProfileScreen(themeMode: $themeMode, account: account, sync: sync)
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
            do {
                for try await _ in database.appointments() {
                    syncAlarms(database)
                }
            } catch {
                assertionFailure("The appointments for the alarms could not be read: \(error)")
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
        .task {
            // Poll notification permission periodically since there's no async sequence for it.
            while !Task.isCancelled {
                notificationPermission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .task {
            do {
                for try await _ in database.appointments() {
                    try? await scheduleAppointmentNotifications(database)
                }
            } catch {
                assertionFailure("The appointments for notifications could not be read: \(error)")
            }
        }
        .task {
            sync.request()
            await sync.watch()
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            sync.request()
            // Rung alarms free up slots, and the time zone may have changed.
            syncAlarms(database)
            // Alarms may have been allowed in Settings meanwhile.
            alarmPermission = AlarmManager.shared.authorizationState
            // Notifications may have been allowed in Settings meanwhile.
            Task {
                notificationPermission = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
                try? await scheduleAppointmentNotifications(database)
            }
        }
    }
}