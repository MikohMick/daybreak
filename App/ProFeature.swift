import Foundation

/// Features planned for Daybreak Pro, shown as "Coming Soon" while demand is being tested.
struct ProFeature {
    let title: String
    let detail: String
    let symbol: String

    static let ranges = ["Last 7 Days", "Last 30 Days", "Custom Range…"]

    static let all = [
        ProFeature(title: "Any day or range", detail: "Last 7 or 30 days, or pick your own dates", symbol: "calendar"),
        ProFeature(title: "Search and filter", detail: "Find a session by project or title", symbol: "magnifyingglass"),
        ProFeature(title: "Codex and Gemini CLI", detail: "Resume every agent, not just Claude Code", symbol: "square.stack.3d.up"),
        ProFeature(title: "Pinned projects", detail: "Always show the projects you care about", symbol: "pin"),
    ]

    /// The Pro waitlist form (Tally).
    static let waitlistURL: URL? = URL(string: "https://tally.so/r/Kp1gpz")
}
