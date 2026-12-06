import SwiftUI

@main
public struct AkselApp: App {
    @StateObject private var ctx = AppContext()
    @AppStorage("aksel_theme_mode") private var themeMode: String = "system"

    public init() {}

    private var resolvedScheme: ColorScheme? {
        switch themeMode {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }

    public var body: some Scene {
        WindowGroup {
            RootRouterView()
                .environmentObject(ctx)
                .preferredColorScheme(resolvedScheme)
        }
    }
}
