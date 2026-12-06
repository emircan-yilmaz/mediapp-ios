import CoreText
import SwiftUI

@main
struct MediAppApp: App {
    init() {
        // Registering every bundled font here saves listing each file in Info.plist.
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        assert(UIFont(name: "Figtree-SemiBold", size: 17) != nil, "Figtree is not in the app bundle")
    }

    var body: some Scene {
        WindowGroup {
            Home()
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
    @AppStorage("themeMode") private var themeMode = ThemeMode.system
    @State private var tab = HomeTab.today

    var body: some View {
        TabView(selection: $tab) {
            ForEach(HomeTab.allCases, id: \.self) { t in
                Tab(t.title, image: t.icon(selected: t == tab), value: t) {
                    VStack(alignment: .leading, spacing: 24) {
                        Text(t.title).font(.figtree(.title, .semibold))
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
    }
}
