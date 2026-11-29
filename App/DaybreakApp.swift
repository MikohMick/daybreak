import DaybreakCore
import SwiftUI

@main
struct DaybreakApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra {
            ResumePanel()
                .environmentObject(model)
        } label: {
            Image(systemName: "sun.horizon")
                .accessibilityLabel("Daybreak")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environmentObject(model)
        }
    }
}

enum Prefs {
    static let terminal = "terminal"
    static let dayStartHour = "dayStartHour"
    static let terminalTabs = "terminalTabs"
    static let reuseModel = "reuseModel"
    static let selectAll = "selectAllByDefault"
}

extension View {
    /// The system's prominent button: Liquid Glass on macOS 26, the standard filled button before.
    @ViewBuilder
    func prominentButtonStyle() -> some View {
        if #available(macOS 26.0, *) {
            buttonStyle(.glassProminent)
        } else {
            buttonStyle(.borderedProminent)
        }
    }
}
