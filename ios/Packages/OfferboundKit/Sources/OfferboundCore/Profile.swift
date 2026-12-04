import Foundation

/// What onboarding learns about the user. Saved on device; synced once accounts exist.
public struct UserProfile: Codable, Sendable, Hashable {
    public var roleID: String
    public var trackID: String
    public var level: Role.Level
    public var interviewDate: Date?
    /// Self rating per domain, 0 (never used it) ... 3 (use it daily).
    public var selfRatings: [String: Int]
    /// Relative weight per domain; higher means asked more often.
    public var focus: [String: Double]
    public var jobPost: String
    public var targetReadiness: Int
    public var createdAt: Date

    public init(
        roleID: String,
        trackID: String,
        level: Role.Level = .mid,
        interviewDate: Date? = nil,
        selfRatings: [String: Int] = [:],
        focus: [String: Double] = [:],
        jobPost: String = "",
        targetReadiness: Int = 75,
        createdAt: Date = .now
    ) {
        self.roleID = roleID
        self.trackID = trackID
        self.level = level
        self.interviewDate = interviewDate
        self.selfRatings = selfRatings
        self.focus = focus
        self.jobPost = jobPost
        self.targetReadiness = targetReadiness
        self.createdAt = createdAt
    }

    public func daysLeft(from now: Date = .now, calendar: Calendar = .current) -> Int? {
        guard let interviewDate else { return nil }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: interviewDate)).day ?? 0
        return max(0, days)
    }
}

/// How much each domain should be practised, from the job post (docs/09 §3.3, on-device version).
public enum FocusMix {
    public struct Share: Sendable, Hashable, Identifiable {
        public let id: String
        public let title: String
        public let percent: Int
        /// Terms from the job post that pushed this domain up.
        public let reasons: [String]

        public init(id: String, title: String, percent: Int, reasons: [String] = []) {
            self.id = id
            self.title = title
            self.percent = percent
            self.reasons = reasons
        }
    }

    /// Technology names that point at a domain even when the rubric doesn't use them.
    static let extraTerms: [String: [String]] = [
        "databases": ["postgres", "postgresql", "mysql", "sql", "database", "databases", "oracle", "sql server", "dynamodb", "mongodb"],
        "caching": ["redis", "memcached", "cache", "caching", "cdn"],
        "messaging": ["kafka", "rabbitmq", "sqs", "pub/sub", "pubsub", "event-driven", "event driven", "queue", "queues", "streaming", "kinesis"],
        "resilience": ["reliability", "resilience", "sre", "on-call", "on call", "availability", "fault tolerance", "high availability"],
        "distributed": ["distributed", "microservices", "micro-services", "consistency", "scalability", "scale"],
        "api": ["rest", "api", "apis", "grpc", "graphql", "openapi"],
        "concurrency": ["concurrency", "multithreading", "multi-threading", "threads", "async", "go", "golang", "java"],
        "networking": ["http", "tcp", "load balancer", "nginx", "networking"],
        "security": ["oauth", "jwt", "security", "authentication", "authorization", "sso"],
        "observability": ["observability", "monitoring", "prometheus", "grafana", "datadog", "tracing", "opentelemetry", "logging"],
        "system-design": ["system design", "architecture", "design systems", "large-scale", "large scale"],
        // AI engineer track
        "llm-foundations": ["llm", "llms", "large language model", "large language models", "gpt", "claude", "transformer", "transformers", "prompt engineering", "embeddings", "nlp"],
        "rag": ["rag", "retrieval", "retrieval-augmented", "vector database", "vector databases", "pinecone", "weaviate", "pgvector", "elasticsearch", "semantic search", "search"],
        "agents": ["agent", "agents", "agentic", "tool calling", "function calling", "langchain", "langgraph", "llamaindex", "mcp", "workflow", "workflows"],
        "evals": ["evals", "evaluation", "evaluations", "benchmark", "benchmarks", "quality", "a/b", "experimentation", "metrics"],
        "production": ["production", "latency", "cost", "inference", "serving", "scalable", "safety", "guardrails", "reliability", "monitoring"],
    ]

    public static func suggest(for track: ContentBundle.Track, jobPost: String) -> [Share] {
        let text = " " + jobPost.lowercased().replacingOccurrences(of: "\n", with: " ") + " "
        let scored = track.domains.map { domain -> (ContentBundle.Domain, Double, [String]) in
            let reasons = (extraTerms[domain.id] ?? []).filter { term in
                // Whole-word match so "go" doesn't match "good".
                text.range(of: "(?<![a-z])\(NSRegularExpression.escapedPattern(for: term))(?![a-z])", options: .regularExpression) != nil
            }
            // Every domain keeps a base weight; each matching term adds to it, with diminishing returns.
            let weight = 1 + 1.5 * sqrt(Double(reasons.count))
            return (domain, weight, Array(reasons.prefix(3)))
        }
        let total = scored.reduce(0) { $0 + $1.1 }
        let mix = InterviewMix(shares: scored.map { .init(id: $0.0.id, name: $0.0.title, weight: $0.1 / total * 100, reasons: $0.2) })
        let percents = mix.percentages()
        return scored
            .map { Share(id: $0.0.id, title: $0.0.title, percent: percents[$0.0.id] ?? 0, reasons: $0.2) }
            .sorted { $0.percent > $1.percent }
    }
}

/// The plan shown at the end of onboarding: where the user starts and what to practise first.
public struct StarterPlan: Sendable, Hashable {
    public let startReadiness: Int
    public let target: Int
    public let daysLeft: Int?
    public let firstPoints: [ContentBundle.Point]

    /// Starting readiness from self ratings, weighted by focus. Ratings 0...3 map to 10...60, so nobody
    /// starts "ready" from a self-assessment alone. A diagnostic coverage, when present, pulls it toward
    /// what the answer showed.
    public static func make(profile: UserProfile, library: ContentLibrary, diagnosticCoverage: Double? = nil) -> StarterPlan {
        let track = library.track(profile.trackID)
        let domains = (track?.domains ?? []).filter { $0.points.contains(where: \.available) }
        let weights = domains.map { profile.focus[$0.id] ?? 1 }
        let totalWeight = max(weights.reduce(0, +), 0.0001)
        let rated = zip(domains, weights).reduce(0.0) { sum, pair in
            let rating = Double(min(3, max(0, profile.selfRatings[pair.0.id] ?? 1)))
            return sum + (10 + rating * 50 / 3) * pair.1
        } / totalWeight
        var start = rated
        if let diagnosticCoverage { start = start * 0.6 + diagnosticCoverage * 100 * 0.4 }

        // First points: the most-asked points in the heaviest, least-confident domains.
        let ranked = domains.sorted {
            let a = (profile.focus[$0.id] ?? 1) * Double(4 - (profile.selfRatings[$0.id] ?? 1))
            let b = (profile.focus[$1.id] ?? 1) * Double(4 - (profile.selfRatings[$1.id] ?? 1))
            return a > b
        }
        var first: [ContentBundle.Point] = []
        for domain in ranked {
            let best = domain.points
                .compactMap { library.point($0.id) }
                .filter { $0.levels.contains(profile.level) }
                .max { $0.importance < $1.importance }
            if let best { first.append(best) }
            if first.count == 3 { break }
        }
        return StarterPlan(
            startReadiness: Int(start.rounded()),
            target: profile.targetReadiness,
            daysLeft: profile.daysLeft(),
            firstPoints: first
        )
    }
}
