import Foundation

/// Built-in example content so the app runs before the backend exists (docs/06-ios.md §2).
public enum SampleData {
    public static let roles: [Role] = [
        Role(id: "backend", name: "Backend", level: .mid, readiness: 62, note: "Interview in 12 days"),
        Role(id: "ai", name: "AI engineer", level: .junior, readiness: 18, note: "No date yet"),
    ]

    public static let today = TodaySnapshot(
        role: roles[0],
        readiness: Readiness(current: 62, target: 75, weeklyChange: 4, daysLeft: 12),
        plan: [
            PlanItem(id: "cache-aside", title: "Cache-aside basics", domain: "Caching", minutes: 4, isDone: true),
            PlanItem(id: "read-committed", title: "Read committed", domain: "Databases", minutes: 3, isDone: true),
            PlanItem(id: "mq-idempotent-consumers", title: "Idempotent consumers", domain: "Messaging", minutes: 5, isWeak: true),
            PlanItem(id: "db-transaction-isolation", title: "Isolation levels", domain: "Databases", minutes: 3),
            PlanItem(id: "resilience-retries-backoff", title: "Retries & backoff", domain: "Reliability", minutes: 4),
        ]
    )

    public static let path: [DomainProgress] = [
        DomainProgress(id: "databases", name: "Databases", percent: 80),
        DomainProgress(id: "caching", name: "Caching", percent: 45, weakCount: 2, points: [
            KnowledgePoint(id: "cache-aside", title: "Cache-aside vs write-through", state: .familiar),
            KnowledgePoint(id: "invalidation", title: "Invalidation", state: .weak),
            KnowledgePoint(id: "stampede", title: "Stampedes & hot keys", state: .weak),
            KnowledgePoint(id: "eviction", title: "Eviction & TTL", state: .new),
        ]),
        DomainProgress(id: "messaging", name: "Messaging", percent: 20, weakCount: 1),
        DomainProgress(id: "reliability", name: "Reliability", percent: 0),
        DomainProgress(id: "ai-engineering", name: "AI engineering", percent: 0),
    ]

    public static let mix = InterviewMix(shares: [
        .init(id: "backend", name: "Backend fundamentals", weight: 55, reasons: ["Role: Backend", "Redis", "Kafka"]),
        .init(id: "ai", name: "AI engineering", weight: 30, reasons: ["RAG project", "Job post: LangGraph"]),
        .init(id: "behavioral", name: "Behavioral", weight: 15, reasons: ["Every role"]),
    ])
}
