import Foundation

/// A day of work: all activity within one "day" that starts at `dayStartHour` (default 5 am), so work
/// after midnight still counts as the evening before.
public struct Workday: Sendable, Equatable {
    /// First and last activity inside the day.
    public let start: Date
    public let end: Date
    /// Sessions with activity that day, most recently active first.
    public let sessions: [AgentSession]
}

/// Finds "yesterday's work". Days run from `dayStartHour` to `dayStartHour` (5 am by default), not
/// midnight to midnight: people work past midnight, and sessions often run for weeks, so a session
/// belongs to every day it had activity in.
public struct WorkdayDetector: Sendable {
    public var dayStartHour: Int
    public var calendar: Calendar

    public init(dayStartHour: Int = 5, calendar: Calendar = .current) {
        self.dayStartHour = dayStartHour
        self.calendar = calendar
    }

    /// When the day containing `date` started (e.g. 5 am; 01:30 belongs to the day before).
    public func dayStart(of date: Date) -> Date {
        let shifted = date.addingTimeInterval(-Double(dayStartHour) * 3600)
        return calendar.startOfDay(for: shifted).addingTimeInterval(Double(dayStartHour) * 3600)
    }

    /// The most recent day with activity at or before `before` (default: no limit).
    public func lastWorkday(in sessions: [AgentSession], before: Date? = nil) -> Workday? {
        let allowed: (Date) -> Bool = { before == nil || $0 <= before! }
        guard let newest = sessions.flatMap(\.activity).filter(allowed).max() else { return nil }
        let from = dayStart(of: newest)
        let to = calendar.date(byAdding: .day, value: 1, to: from) ?? from.addingTimeInterval(86_400)
        let inDay: (Date) -> Bool = { $0 >= from && $0 < to && allowed($0) }
        let points = sessions.flatMap(\.activity).filter(inDay)
        let included = sessions
            .filter { $0.activity.contains(where: inDay) }
            .sorted { $0.lastActivityAt > $1.lastActivityAt }
        return Workday(start: points.min() ?? newest, end: points.max() ?? newest, sessions: included)
    }

    /// The day to offer resuming at `now`: the latest day with activity, unless that's today (work has
    /// already started), in which case the one before it. Either way, the last finished day.
    public func workdayToResume(in sessions: [AgentSession], now: Date = Date()) -> Workday? {
        guard let latest = lastWorkday(in: sessions, before: now) else { return nil }
        let today = dayStart(of: now)
        guard dayStart(of: latest.end) == today else { return latest }
        return lastWorkday(in: sessions, before: today.addingTimeInterval(-1))
    }
}
