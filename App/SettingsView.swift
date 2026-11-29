import DaybreakCore
import SwiftUI

/// Preferences, laid out like System Settings.
struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(Prefs.terminal) private var terminalRaw = TerminalApp.terminal.rawValue
    @AppStorage(Prefs.terminalTabs) private var terminalTabs = true
    @AppStorage(Prefs.reuseModel) private var reuseModel = false
    @AppStorage(Prefs.selectAll) private var selectAll = true
    @AppStorage(Prefs.dayStartHour) private var dayStartHour = 5
    @AppStorage(Prefs.shortTabTitles) private var shortTabTitles = true
    @AppStorage(Prefs.morningReminder) private var morningReminder = true
    @State private var openAtLogin = LoginItem.isEnabled
    @State private var loginError: String?

    var body: some View {
        Form {
            Section("Agents") {
                LabeledContent("Claude Code") {
                    Text(model.allSessionCount == 1 ? "1 recent session" : "\(model.allSessionCount) recent sessions")
                }
                LabeledContent("Codex") {
                    Text("Coming soon").foregroundStyle(.secondary)
                }
            }

            Section {
                Picker("Open sessions in", selection: $terminalRaw) {
                    ForEach(TerminalApp.allCases, id: \.rawValue) { Text($0.displayName).tag($0.rawValue) }
                }
                Toggle("Use tabs in Terminal", isOn: $terminalTabs)
                Toggle("Name tabs after the project", isOn: $shortTabTitles)
                Toggle("Tick all sessions by default", isOn: $selectAll)
                Toggle("Reuse each session’s model", isOn: $reuseModel)
            } header: {
                Text("Opening Sessions")
            } footer: {
                HStack {
                    Text("Tabs in Terminal need Accessibility permission.")
                    Button("Open Accessibility Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                    .buttonStyle(.link)
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Section {
                Toggle("Morning reminder", isOn: $morningReminder)
                LabeledContent("Open the panel") {
                    Text("⌥⌘R")
                        .monospaced()
                        .foregroundStyle(.secondary)
                }
                Toggle("Open at login", isOn: $openAtLogin)
                    .onChange(of: openAtLogin) { _, on in
                        do {
                            try LoginItem.set(on)
                            loginError = LoginItem.needsApproval
                                ? "Allow Daybreak in System Settings → General → Login Items."
                                : nil
                        } catch {
                            loginError = error.localizedDescription
                            openAtLogin = LoginItem.isEnabled
                        }
                    }
            } header: {
                Text("Mornings")
            } footer: {
                Text(loginError ?? "Once a day, when you come back to your Mac, Daybreak offers to reopen yesterday’s sessions.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                Picker("My day starts at", selection: $dayStartHour) {
                    ForEach(0...12, id: \.self) { hour in
                        Text(Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Date())!
                            .formatted(date: .omitted, time: .shortened)).tag(hour)
                    }
                }
            } header: {
                Text("Day")
            } footer: {
                Text("Work after midnight counts as the day before, until this time.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section {
                ForEach(ProFeature.all, id: \.title) { feature in
                    Label {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(feature.title)
                            Text(feature.detail).font(.caption).foregroundStyle(.secondary)
                        }
                    } icon: {
                        Image(systemName: feature.symbol)
                    }
                }
                if let url = ProFeature.waitlistURL {
                    Link("Join the Pro Waitlist", destination: url)
                }
            } header: {
                Text("Daybreak Pro · Coming Soon")
            }

            Section {
                Label("Daybreak only reads ~/.claude on this Mac. Nothing is uploaded.", systemImage: "lock")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        // A normal window height; the form scrolls inside it, like System Settings.
        .frame(width: 480, height: 640)
        // For screenshots: `--settings-bottom` opens scrolled to the Pro section.
        .defaultScrollAnchor(CommandLine.arguments.contains("--settings-bottom") ? .bottom : .top)
        .onAppear {
            NSApp.activate()
            model.refresh() // fills the session count even if the panel hasn't been opened yet
        }
    }
}
