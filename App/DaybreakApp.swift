import DaybreakCore
import SwiftUI

@main
struct DaybreakApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private var model: AppModel { appDelegate.model }

    /// SF Symbol `rays` (a ring of light). Its rays sit inside more empty space than most symbols, so it's
    /// drawn a little larger and heavier to match the height and weight of the system's menu-bar icons.
    static let menuBarIcon: NSImage = {
        let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        let image = NSImage(systemSymbolName: "rays", accessibilityDescription: "Daybreak")?
            .withSymbolConfiguration(config) ?? NSImage()
        image.isTemplate = true // follows the menu bar's light/dark appearance
        return image
    }()

    var body: some Scene {
        MenuBarExtra {
            ResumePanel()
                .environmentObject(model)
        } label: {
            Image(nsImage: Self.menuBarIcon)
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
    static let shortTabTitles = "shortTabTitles"
    static let morningReminder = "morningReminder"
    static let lastReminderDay = "lastReminderDay"
}

extension View {
    /// The system's default-action button: filled with the accent colour, white text, as in system dialogs.
    func prominentButtonStyle() -> some View {
        buttonStyle(.borderedProminent)
    }
}
