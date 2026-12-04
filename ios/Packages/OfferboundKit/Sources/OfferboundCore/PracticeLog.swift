import Foundation

/// One answered question, as the rest of the app sees it. Persistence lives in the app (SwiftData);
/// this is the value the statistics below work on, so they run on Linux CI too.
public struct AttemptRecord: Sendable, Hashable, Identifiable {
    public let id: UUID
    public let pointID: String
    public let questionID: String
    public let date: Date
    public let coverage: Double
    public let missedCore: Int
    public let duration: TimeInterval
    public let wordCount: Int

    public init(id: UUID = UUID(), pointID: String, questionID: String, date: Date, coverage: Double, missedCore: Int, duration: TimeInterval, wordCount: Int) {
        self.id = id
        self.pointID = pointID
        self.questionID = questionID
        self.date = date
        self.coverage = coverage
        self.missedCore = missedCore
        self.duration = duration
        self.wordCount = wordCount
    }
}

/// Streaks, weekly activity and per-point history from a list of attempts.
public struct PracticeLog: Sendable {
    public let attempts: [AttemptRecord]
    let calendar: Calendar

    public init(attempts: [AttemptRecord], calendar: Calendar = .current) {
        self.attempts = attempts.sorted { $0.date < $1.date }
        self.calendar = calendar
    }

    private var days: Set<Date> { Set(attempts.map { calendar.startOfDay(for: $0.date) }) }

    /// Consecutive days with practice, ending today, or yesterday if today has none yet
    /// (the streak isn't lost until the day is over).
    public func streak(now: Date = .now) -> Int {
        let days = days
        var day = calendar.startOfDay(for: now)
        if !days.contains(day) {
            guard let yesterday = calendar.date(byAdding: .day, value: -1, to: day), days.contains(yesterday) else { return 0 }
            day = yesterday
        }
        var count = 0
        while days.contains(day) {
            count += 1
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return count
    }

    public func practisedToday(now: Date = .now) -> Bool { days.contains(calendar.startOfDay(for: now)) }

    /// Answers per day for the last `count` days, oldest first.
    public func activity(days count: Int = 7, now: Date = .now) -> [(day: Date, answers: Int)] {
        let today = calendar.startOfDay(for: now)
        let byDay = Dictionary(grouping: attempts) { calendar.startOfDay(for: $0.date) }
        return (0..<count).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today) else { return nil }
            return (day, byDay[day]?.count ?? 0)
        }
    }

    /// Minutes spent answering over the last 7 days.
    public func minutesThisWeek(now: Date = .now) -> Int {
        guard let start = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: now)) else { return 0 }
        let seconds = attempts.filter { $0.date >= start }.reduce(0) { $0 + $1.duration }
        return Int((seconds / 60).rounded())
    }

    public func history(of pointID: String) -> [AttemptRecord] { attempts.filter { $0.pointID == pointID } }

    /// Best coverage per question, for ticking off questions already answered well.
    public func bestCoverage(byQuestionIn pointID: String) -> [String: Double] {
        history(of: pointID).reduce(into: [:]) { best, a in best[a.questionID] = max(best[a.questionID] ?? 0, a.coverage) }
    }

    /// Mastery replayed from the attempts in order; the persisted states should always equal this.
    public func replayedStates() -> [String: KnowledgePoint.State] {
        attempts.reduce(into: [:]) { states, a in
            states[a.pointID] = MasteryRule.next(after: states[a.pointID] ?? .new, coverage: a.coverage, missedCore: a.missedCore)
        }
    }
}
