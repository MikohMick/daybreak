import DaybreakCore
import SwiftUI

/// The menu-bar panel: yesterday's (or today's) sessions with checkboxes, and a button to reopen them.
/// Sessions that are already open are marked, so more can be added later as tabs in the same window.
struct ResumePanel: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(Prefs.terminal) private var terminalRaw = TerminalApp.terminal.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, 14)
                .padding(.top, 14)
                .padding(.bottom, 10)
            Divider()
            content
            Divider()
            footer
                .padding(12)
        }
        .frame(width: 400)
        .onAppear { model.refresh() }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Resume My Day")
                    .font(.headline)
                Text([model.dayTitle, model.dayRange].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Menu {
                Picker("Show", selection: $model.scope) {
                    ForEach(AppModel.Scope.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
                Section("Daybreak Pro · Coming Soon") {
                    ForEach(ProFeature.ranges, id: \.self) { range in
                        Button(range) {}.disabled(true)
                    }
                }
            } label: {
                Text(model.scope.title)
            }
            .menuStyle(.button)
            .fixedSize()
            .help("Choose which day to show")
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.sessions.isEmpty {
            Group {
                if model.loading {
                    ProgressView().controlSize(.small)
                } else {
                    ContentUnavailableView(
                        "No Sessions",
                        systemImage: "moon.zzz",
                        description: Text("Nothing to resume from \(model.scope.title.lowercased()).")
                    )
                }
            }
            .frame(maxWidth: .infinity, minHeight: 150)
        } else {
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(model.sessions) { session in
                        SessionRow(
                            session: session,
                            lastActive: model.lastActive(session),
                            isOpen: model.isOpen(session),
                            isOn: Binding(
                                get: { model.selected.contains(session.id) },
                                set: { on in
                                    if on { model.selected.insert(session.id) } else { model.selected.remove(session.id) }
                                }
                            ),
                            onShow: { model.show(session) }
                        )
                    }
                }
                .padding(6)
            }
            .frame(maxHeight: 360)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Picker("Open In", selection: $terminalRaw) {
                    ForEach(TerminalApp.allCases, id: \.rawValue) { app in
                        Text(app.displayName).tag(app.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .help("Terminal app to open sessions in")

                Menu {
                    Button("Refresh") { model.refresh() }
                        .keyboardShortcut("r")
                    Button("Show Morning Reminder") { model.offerMorningReminder(force: true) }
                    SettingsLink { Text("Settings…") }
                        .keyboardShortcut(",")
                    Divider()
                    Button("Quit Daybreak") { NSApp.terminate(nil) }
                        .keyboardShortcut("q")
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More")

                Spacer()

                Button(buttonTitle) { model.resume() }
                    .keyboardShortcut(.defaultAction)
                    .prominentButtonStyle()
                    .disabled(model.chosen.isEmpty)
            }
            if let status = model.status {
                Text(status)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if model.needsAccessibility {
                Button("Open Accessibility Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
                .buttonStyle(.link)
                .font(.caption)
            }
        }
    }

    private var buttonTitle: String {
        let n = model.chosen.count
        if n == 0 && !model.sessions.isEmpty && model.sessions.allSatisfy(model.isOpen) { return "All Sessions Open" }
        if n == 0 { return "Resume" }
        if model.hasOpenSessions && n > 0 { return n == 1 ? "Add 1 Tab" : "Add \(n) Tabs" }
        return n == 1 ? "Resume 1 Session" : "Resume \(n) Sessions"
    }
}

struct SessionRow: View {
    let session: AgentSession
    let lastActive: Date
    let isOpen: Bool
    @Binding var isOn: Bool
    let onShow: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            if isOpen {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .help("Already open")
                    .accessibilityLabel("Open")
            } else {
                Toggle(session.cwd.lastPathComponent, isOn: $isOn)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(session.cwd.lastPathComponent)
                        .fontWeight(.semibold)
                        .lineLimit(1)
                    Spacer(minLength: 8)
                    Text(lastActive.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                if let title = session.title {
                    Text(title)
                        .font(.callout)
                        .lineLimit(1)
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            if isOpen {
                Button("Show", action: onShow)
                    .buttonStyle(.link)
                    .font(.caption)
            }
        }
        .padding(.vertical, 7)
        .padding(.horizontal, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(hovering ? AnyShapeStyle(.quaternary) : AnyShapeStyle(.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { if !isOpen { isOn.toggle() } }
        .help(session.cwd.path)
    }

    private var detail: String {
        var parts = [session.agent == .claude ? "Claude" : "Codex"]
        if let model = session.shortModel { parts.append(model) }
        var text = parts.joined(separator: " · ")
        if let prompt = session.lastUserPrompt { text += " — “\(prompt)”" }
        return text
    }
}
