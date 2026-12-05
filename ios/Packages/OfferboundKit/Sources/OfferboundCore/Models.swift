import Foundation

/// The job someone is preparing for. One is active at a time; each keeps its own plan and progress.
public struct Role: Sendable, Hashable, Identifiable {
    public enum Level: String, Codable, Sendable, CaseIterable {
        case junior, mid, senior
        public var title: String { rawValue.prefix(1).uppercased() + rawValue.dropFirst() }
    }

    public let id: String
    public let name: String
    public let level: Level
    public let readiness: Int
    public let note: String

    public init(id: String, name: String, level: Level, readiness: Int, note: String) {
        self.id = id
        self.name = name
        self.level = level
        self.readiness = readiness
        self.note = note
    }
}

/// Readiness is 0–100: how likely this person is to do well in the interview today.
public struct Readiness: Sendable, Hashable {
    public let current: Int
    public let target: Int
    public let weeklyChange: Int
    /// Nil when no interview date is set.
    public let daysLeft: Int?

    public init(current: Int, target: Int, weeklyChange: Int, daysLeft: Int?) {
        self.current = current
        self.target = target
        self.weeklyChange = weeklyChange
        self.daysLeft = daysLeft
    }

    /// Fraction of the ring to fill, clamped to 0...1.
    public var fraction: Double { Double(min(max(current, 0), 100)) / 100 }
    public var targetFraction: Double { Double(min(max(target, 0), 100)) / 100 }
    public var gap: Int { max(target - current, 0) }
}

public struct PlanItem: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let domain: String
    public let minutes: Int
    public let isWeak: Bool
    public let isDone: Bool
    /// Missed in the last mock interview.
    public let fromMock: Bool

    public init(id: String, title: String, domain: String, minutes: Int, isWeak: Bool = false, isDone: Bool = false, fromMock: Bool = false) {
        self.id = id
        self.title = title
        self.domain = domain
        self.minutes = minutes
        self.isWeak = isWeak
        self.isDone = isDone
        self.fromMock = fromMock
    }
}

/// The latest mock interview, as the planner needs it: when it ended and the bank points whose key points were missed.
public struct LastMock: Sendable, Hashable {
    public let date: Date
    public let pointIDs: [String]

    public init(date: Date, pointIDs: [String]) {
        self.date = date
        self.pointIDs = pointIDs
    }
}

public struct TodaySnapshot: Sendable, Hashable {
    public let role: Role
    public let readiness: Readiness
    public let plan: [PlanItem]

    public init(role: Role, readiness: Readiness, plan: [PlanItem]) {
        self.role = role
        self.readiness = readiness
        self.plan = plan
    }

    public var doneCount: Int { plan.filter(\.isDone).count }
    /// The first unfinished item, weak ones first.
    public var upNext: PlanItem? { remaining.first(where: \.isWeak) ?? remaining.first }
    public var remaining: [PlanItem] { plan.filter { !$0.isDone } }
    /// Unfinished items other than the one shown as "up next".
    public var later: [PlanItem] { remaining.filter { $0.id != upNext?.id } }
}

/// One area on the Path, such as Databases or Caching.
public struct DomainProgress: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let percent: Int
    public let weakCount: Int
    public let points: [KnowledgePoint]

    public init(id: String, name: String, percent: Int, weakCount: Int = 0, points: [KnowledgePoint] = []) {
        self.id = id
        self.name = name
        self.percent = percent
        self.weakCount = weakCount
        self.points = points
    }
}

public struct KnowledgePoint: Sendable, Hashable, Identifiable {
    public enum State: String, Codable, Sendable { case new, weak, familiar, solid }
    public let id: String
    public let title: String
    public let state: State

    public init(id: String, title: String, state: State) {
        self.id = id
        self.title = title
        self.state = state
    }
}
