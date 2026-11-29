import AppKit
import ServiceManagement
import UserNotifications

/// App-level wiring: the ⌥⌘R shortcut, the morning reminder and its notification actions.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let model = AppModel()
    private var hotKey: HotKey?
    private var observers: [NSObjectProtocol] = []

    static let morningCategory = "MORNING"
    static let resumeAllAction = "RESUME_ALL"
    static let chooseAction = "CHOOSE"

    func applicationDidFinishLaunching(_ notification: Notification) {
        hotKey = HotKey { MenuBarPanel.toggle() }

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([
            UNNotificationCategory(
                identifier: Self.morningCategory,
                actions: [
                    UNNotificationAction(identifier: Self.resumeAllAction, title: "Resume All", options: [.foreground]),
                    UNNotificationAction(identifier: Self.chooseAction, title: "Choose…", options: [.foreground]),
                ],
                intentIdentifiers: []
            ),
        ])
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        // Coming back to the Mac: waking from sleep, the screen waking, or switching back to this user.
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            observers.append(workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.model.offerMorningReminder() }
            })
        }
        let simulate = CommandLine.arguments.contains("--simulate-morning")
        Task {
            try? await Task.sleep(for: .seconds(3)) // let notification permission settle first
            model.offerMorningReminder(force: simulate)
        }
    }

    // Show the reminder even if Daybreak happens to be the active app.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let action = response.actionIdentifier
        await MainActor.run {
            switch action {
            case Self.resumeAllAction:
                model.resumeAll()
            default: // "Choose…" or a click on the notification itself
                MenuBarPanel.open()
            }
        }
    }
}

/// Opens Daybreak's menu-bar panel from code (the shortcut, a notification). SwiftUI has no API for this,
/// so it clicks the app's own status-bar button.
@MainActor
enum MenuBarPanel {
    static func toggle() {
        statusButton()?.performClick(nil)
    }

    static func open() {
        // Don't close it if it's already showing.
        let panelVisible = NSApp.windows.contains {
            $0.isVisible && $0.className.contains("MenuBarExtraWindow")
        }
        if !panelVisible { toggle() }
    }

    private static func statusButton() -> NSStatusBarButton? {
        for window in NSApp.windows where window.className.contains("NSStatusBarWindow") {
            if let button = find(in: window.contentView) { return button }
        }
        return nil
    }

    private static func find(in view: NSView?) -> NSStatusBarButton? {
        guard let view else { return nil }
        if let button = view as? NSStatusBarButton { return button }
        for sub in view.subviews { if let found = find(in: sub) { return found } }
        return nil
    }
}

/// Open at login, via the system's login-item service.
enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }
}
