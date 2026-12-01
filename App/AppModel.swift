import AppKit
import ApplicationServices
import DaybreakCore
import SwiftUI
import UserNotifications

@MainActor
final class AppModel: ObservableObject {
    enum Scope: String, CaseIterable, Identifiable {
        case yesterday, today
        var id: String { rawValue }
        var title: String { self == .yesterday ? "Yesterday" : "Today" }
    }

    @Published private(set) var day: Workday?
    @Published private(set) var running: [String: String] = [:]
    @Published private(set) var loading = false
    @Published private(set) var allSessionCount = 0
    @Published var selected: Set<String> = []
    @Published var status: String?
    /// Tabs need Accessibility permission (Daybreak presses ⌘T in Terminal) and it hasn't been given yet.
    @Published private(set) var needsAccessibility = false
    @Published var scope: Scope = .yesterday {
        didSet { if scope != oldValue && !loading { refresh() } }
    }

    /// Sessions the panel has shown before, so a session the user unticked isn't ticked again on refresh.
    private var seen: Set<String> = []
    /// Every recent session, for matching running processes to sessions by folder.
    private var recent: [AgentSession] = []
    private let defaults = UserDefaults.standard

    var sessions: [AgentSession] { day?.sessions ?? [] }
    var terminal: TerminalApp { TerminalApp(rawValue: defaults.string(forKey: Prefs.terminal) ?? "") ?? .terminal }
    var detector: WorkdayDetector { WorkdayDetector(dayStartHour: defaults.object(forKey: Prefs.dayStartHour) as? Int ?? 5) }

    func isOpen(_ session: AgentSession) -> Bool { running[session.id] != nil }

    /// The session's last activity within the shown day (it may have been used again since).
    func lastActive(_ session: AgentSession) -> Date {
        guard let day else { return session.lastActivityAt }
        return session.activity.filter { $0 >= day.start && $0 <= day.end }.max() ?? session.lastActivityAt
    }

    /// Ticked sessions that aren't open yet.
    var chosen: [AgentSession] { sessions.filter { selected.contains($0.id) && !isOpen($0) } }

    /// True when some of this day's sessions are already open, so new ones join their window as tabs.
    var hasOpenSessions: Bool { sessions.contains(where: isOpen) }

    var dayTitle: String {
        guard let day else { return scope.title }
        let detector = detector
        let start = detector.dayStart(of: day.end)
        let today = detector.dayStart(of: Date())
        if start == today { return "Today" }
        if let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: today), start == yesterday { return "Yesterday" }
        return start.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }

    var dayRange: String? {
        guard let day else { return nil }
        let time = Date.FormatStyle(date: .omitted, time: .shortened)
        return "\(day.start.formatted(time)) – \(day.end.formatted(time))"
    }

    func refresh() {
        Task { await load(scope: scope) }
    }

    /// Reads sessions off the main thread, then shows `scope`.
    func load(scope: Scope) async {
        loading = true
        if self.scope != scope { self.scope = scope }
        let detector = detector
        let (day, running, all) = await Task.detached(priority: .userInitiated) {
            // Sessions untouched for 10 days can't be in yesterday's or today's work.
            let all = ClaudeReader().readSessions(modifiedSince: Date().addingTimeInterval(-10 * 86_400))
            let running = RunningSessions.current(matching: all)
            let day = scope == .today ? detector.lastWorkday(in: all) : detector.workdayToResume(in: all)
            return (day, running, all)
        }.value
        apply(day: day, running: running, all: all)
    }

    private func apply(day: Workday?, running: [String: String], all: [AgentSession]) {
        self.day = day
        self.running = running
        recent = all
        allSessionCount = all.count
        loading = false
        let selectAll = defaults.object(forKey: Prefs.selectAll) as? Bool ?? true
        for session in day?.sessions ?? [] where !seen.contains(session.id) {
            seen.insert(session.id)
            if selectAll && running[session.id] == nil { selected.insert(session.id) }
        }
    }

    func refreshRunning() {
        running = RunningSessions.current(matching: recent)
    }

    func resume() {
        let chosen = chosen
        guard !chosen.isEmpty else { return }
        let builder = CommandBuilder(reuseModel: defaults.bool(forKey: Prefs.reuseModel),
                                     shortTabTitles: defaults.object(forKey: Prefs.shortTabTitles) as? Bool ?? true)
        var resumer = Resumer(terminal: terminal, builder: builder)
        resumer.terminalTabs = defaults.object(forKey: Prefs.terminalTabs) as? Bool ?? true
        // New sessions join the window of one that's already open, as extra tabs.
        let joining = sessions.lazy.compactMap { self.running[$0.id] }.first
        let usesTabs = terminal == .terminal && resumer.terminalTabs && (chosen.count > 1 || joining != nil)
        if usesTabs && !AXIsProcessTrusted() {
            // Shows macOS's own "allow in Accessibility" prompt; nothing opens until it's allowed.
            _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue(): true] as CFDictionary)
            needsAccessibility = true
            status = "To open tabs, allow Daybreak in Privacy & Security → Accessibility, then try again."
            watchAccessibility()
            return
        }
        needsAccessibility = false
        do {
            let (items, skipped) = try resumer.resume(chosen, joining: joining)
            selected.subtract(items.map(\.session.id))
            var parts = ["Opened \(items.count) \(items.count == 1 ? "session" : "sessions") in \(terminal.displayName)."]
            if !skipped.isEmpty { parts.append("\(skipped.count) skipped: folder not found.") }
            if resumer.fellBackToWindows {
                parts.append("To open tabs, allow Daybreak in Accessibility and in Automation → System Events.")
            }
            status = parts.joined(separator: " ")
        } catch {
            status = "\(error)"
        }
        // The new processes take a moment to start.
        Task {
            try? await Task.sleep(for: .seconds(2.5))
            refreshRunning()
        }
    }

    /// Ticks every session that isn't open yet and opens them (the notification's Resume All).
    func resumeAll() {
        Task {
            await load(scope: .yesterday)
            selected.formUnion(sessions.filter { !isOpen($0) }.map(\.id))
            resume()
        }
    }

    /// Once a day, when the Mac is back in use: a notification offering yesterday's sessions, unless they're
    /// already open or the reminder is off. `force` ignores "once a day" (testing).
    func offerMorningReminder(force: Bool = false) {
        guard defaults.object(forKey: Prefs.morningReminder) as? Bool ?? true else { return }
        let today = detector.dayStart(of: Date())
        if !force, let last = defaults.object(forKey: Prefs.lastReminderDay) as? Date, last >= today { return }
        Task {
            await load(scope: .yesterday)
            let waiting = sessions.filter { !isOpen($0) }
            guard !waiting.isEmpty else { return }
            defaults.set(today, forKey: Prefs.lastReminderDay)
            let content = UNMutableNotificationContent()
            content.title = "Good Morning"
            // One short line, so the banner doesn't wrap.
            content.body = waiting.count == 1
                ? "\(waiting[0].cwd.lastPathComponent) is waiting."
                : "\(waiting.count) sessions are waiting."
            content.categoryIdentifier = AppDelegate.morningCategory
            content.sound = .default
            try? await UNUserNotificationCenter.current()
                .add(UNNotificationRequest(identifier: "morning", content: content, trigger: nil))
        }
    }

    func show(_ session: AgentSession) {
        guard let tty = running[session.id] else { return }
        do { try Resumer(terminal: terminal).show(tty: tty) } catch { status = "\(error)" }
    }

    /// After the Accessibility prompt, notices when it's switched on so the next Resume just works.
    private func watchAccessibility() {
        Task { @MainActor in
            for _ in 0..<120 {
                try? await Task.sleep(for: .seconds(1))
                guard needsAccessibility else { return }
                if AXIsProcessTrusted() {
                    needsAccessibility = false
                    status = "Accessibility is on. Press Resume again."
                    return
                }
            }
            if needsAccessibility {
                status = "Still not allowed. If Daybreak is switched on in Accessibility, remove it with −, quit Daybreak, open it again and allow it once more."
            }
        }
    }
}
