import Foundation

/// Builds Today from the profile, the question bank and the practice log (docs/09 §6, on-device version).
///
/// - Readiness starts at the onboarding estimate and moves as points are answered.
/// - The plan is chosen from what was known at the start of the day, so it stays put while it's worked
///   through; points answered today are ticked off.
/// - Order: weak points due for another go, reviews whose spacing interval has passed, then new points
///   from the heaviest, least-confident domains. At most two per domain, so a day is never one topic.
public struct DailyPlanner: Sendable {
    public let profile: UserProfile
    public let library: ContentLibrary
    public let log: PracticeLog
    let calendar: Calendar
    /// Points the candidate's target job is likely to be interviewed on, most important first (docs/13, P4).
    public let jobFocus: [String]
    /// The latest mock interview's misses: they lead the plan for a week, until each is practised again.
    public let lastMock: LastMock?

    public init(profile: UserProfile, library: ContentLibrary, log: PracticeLog, calendar: Calendar = .current,
                jobFocus: [String] = [], lastMock: LastMock? = nil) {
        self.profile = profile
        self.library = library
        self.log = log
        self.calendar = calendar
        self.jobFocus = jobFocus
        self.lastMock = lastMock
    }

    /// Points from the last mock that still need another go, with when the mock ended. Answers given during the
    /// mock come before its end, so they don't count; a point practised after it on an earlier day drops out.
    func openMockPoints(startOfDay: Date) -> (end: Date, ids: [String])? {
        guard let mock = lastMock,
              let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: mock.date), to: startOfDay).day,
              days <= 7 else { return nil }
        let ids = mock.pointIDs.filter { id in
            !log.attempts.contains { $0.pointID == id && $0.date > mock.date && $0.date < startOfDay }
        }
        return ids.isEmpty ? nil : (mock.date, ids)
    }

    /// A boost for new points the job asks about, larger for the ones near the top of the list.
    func jobBoost(_ pointID: String) -> Double {
        guard let rank = jobFocus.firstIndex(of: pointID) else { return 0 }
        return 25 - Double(min(rank, 10))
    }

    /// Days to wait before a point comes back, by its state.
    public static func interval(for state: KnowledgePoint.State) -> Int {
        switch state {
        case .new: 0
        case .weak: 1
        case .familiar: 3
        case .solid: 7
        }
    }

    /// Points the profile can practise: written, and at the profile's level.
    var points: [ContentBundle.Point] {
        library.practiceDomains(for: profile.trackID).flatMap { domain in
            domain.points.filter(\.available).compactMap { library.point($0.id) }
        }
        .filter { $0.levels.contains(profile.level) }
    }

    /// Focus weight for a domain. Behavioral domains aren't set in onboarding; they get half the
    /// average technical weight, so stories come up regularly without crowding out the role's topics.
    func focus(_ domain: String) -> Double {
        if let value = profile.focus[domain] { return value }
        guard library.isBehavioral(domain: domain), !profile.focus.isEmpty else { return 1 }
        return profile.focus.values.reduce(0, +) / Double(profile.focus.count) * 0.5
    }

    // MARK: Readiness

    static func score(_ state: KnowledgePoint.State) -> Double {
        switch state {
        case .new: 0
        case .weak: 0.25
        case .familiar: 0.6
        case .solid: 1
        }
    }

    /// Readiness from a set of states. A point not yet answered counts at the self-rated prior for its
    /// domain, so practice moves the number from the onboarding estimate rather than from zero.
    func readiness(states: [String: KnowledgePoint.State]) -> Int {
        let points = points
        guard !points.isEmpty else { return 0 }
        let byDomain = Dictionary(grouping: points, by: \.domain)
        var weighted = 0.0, totalWeight = 0.0
        for (domain, list) in byDomain {
            let weight = focus(domain)
            let rating = Double(min(3, max(0, profile.selfRatings[domain] ?? 1)))
            let prior = (10 + rating * 50 / 3) / 100
            let importance = list.reduce(0.0) { $0 + Double($1.importance) }
            let earned = list.reduce(0.0) { sum, point in
                let state = states[point.id] ?? .new
                return sum + Double(point.importance) * (state == .new ? prior : Self.score(state))
            }
            weighted += weight * (importance > 0 ? earned / importance : 0)
            totalWeight += weight
        }
        return Int((totalWeight > 0 ? weighted / totalWeight * 100 : 0).rounded())
    }

    public func readiness(now: Date = .now) -> Readiness {
        let current = readiness(states: log.replayedStates())
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: now) ?? now
        let before = readiness(states: PracticeLog(attempts: log.attempts.filter { $0.date < weekAgo }, calendar: calendar).replayedStates())
        return Readiness(current: current, target: profile.targetReadiness, weeklyChange: current - before, daysLeft: profile.daysLeft(from: now, calendar: calendar))
    }

    /// Readiness at the end of each of the last `days` days, oldest first. Today is "now".
    public func readinessTrend(days: Int = 30, now: Date = .now) -> [(day: Date, value: Int)] {
        let today = calendar.startOfDay(for: now)
        return (0..<days).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: today),
                  let end = calendar.date(byAdding: .day, value: 1, to: day) else { return nil }
            let states = PracticeLog(attempts: log.attempts.filter { $0.date < end }, calendar: calendar).replayedStates()
            return (day, readiness(states: states))
        }
    }

    /// How many of the practisable points are in each state.
    public func masteryCounts() -> [KnowledgePoint.State: Int] {
        let states = log.replayedStates()
        return points.reduce(into: [:]) { counts, point in counts[states[point.id] ?? .new, default: 0] += 1 }
    }

    // MARK: Plan

    /// How many points a day: more as the interview gets close.
    func dailyCount(now: Date) -> Int {
        switch profile.daysLeft(from: now, calendar: calendar) {
        case .some(let d) where d <= 3: 7
        case .some(let d) where d <= 10: 6
        default: 5
        }
    }

    public func plan(now: Date = .now) -> [PlanItem] {
        let startOfDay = calendar.startOfDay(for: now)
        let before = PracticeLog(attempts: log.attempts.filter { $0.date < startOfDay }, calendar: calendar)
        let states = before.replayedStates()
        let lastPractised = Dictionary(before.attempts.map { ($0.pointID, $0.date) }, uniquingKeysWith: max)
        let doneToday = Set(log.attempts.filter { $0.date >= startOfDay }.map(\.pointID))
        let titles = Dictionary(library.practiceDomains(for: profile.trackID).map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })
        let mock = openMockPoints(startOfDay: startOfDay)
        let doneSinceMock = Set(log.attempts.filter { $0.date >= startOfDay && $0.date > (mock?.end ?? .distantFuture) }.map(\.pointID))

        let scored: [(ContentBundle.Point, Double, Bool, Bool)] = points.compactMap { point in
            let state = states[point.id] ?? .new
            if let rank = mock?.ids.firstIndex(of: point.id) {
                return (point, 150 + Double(point.importance) - Double(rank), state == .weak, true)
            }
            let focus = self.focus(point.domain) / 10
            let rating = Double(profile.selfRatings[point.domain] ?? 1)
            let prerequisitesMet = point.prerequisites.allSatisfy { (states[$0] ?? .new) != .new || library.point($0) == nil }
            switch state {
            case .new:
                return (point, 30 + Double(point.importance) * 4 + focus * 3 + (3 - rating) * 2 - (prerequisitesMet ? 0 : 15)
                    + jobBoost(point.id), false, false)
            default:
                guard let last = lastPractised[point.id] else { return nil }
                let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: last), to: startOfDay).day ?? 0
                let overdue = days - Self.interval(for: state)
                guard overdue >= 0 || doneToday.contains(point.id) else { return nil }
                let base: Double = state == .weak ? 100 : (state == .familiar ? 60 : 45)
                return (point, base + Double(min(overdue, 7)) + Double(point.importance), state == .weak, false)
            }
        }

        var perDomain: [String: Int] = [:]
        var chosen: [PlanItem] = []
        for (point, _, weak, fromMock) in scored.sorted(by: { $0.1 > $1.1 }) {
            guard perDomain[point.domain, default: 0] < 2 else { continue }
            perDomain[point.domain, default: 0] += 1
            let seconds = point.questions.first?.timeSec ?? 120
            chosen.append(PlanItem(
                id: point.id,
                title: point.title,
                domain: titles[point.domain] ?? point.domain,
                minutes: max(2, Int((Double(seconds) * 1.6 / 60).rounded())),
                isWeak: weak,
                isDone: fromMock ? doneSinceMock.contains(point.id) : doneToday.contains(point.id),
                fromMock: fromMock
            ))
            if chosen.count == dailyCount(now: now) { break }
        }
        return chosen
    }

    public func today(now: Date = .now) -> TodaySnapshot {
        let readiness = readiness(now: now)
        let title = library.track(profile.trackID)?.title ?? profile.trackID
        let note = readiness.daysLeft.map { "Interview in \($0) days" } ?? "No date yet"
        return TodaySnapshot(
            role: Role(id: profile.roleID, name: title, level: profile.level, readiness: readiness.current, note: note),
            readiness: readiness,
            plan: plan(now: now)
        )
    }
}
