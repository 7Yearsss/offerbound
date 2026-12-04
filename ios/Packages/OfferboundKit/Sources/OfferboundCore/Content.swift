import Foundation

/// The question bank as bundled with the app (built from /content by tools/content/build.mjs).
public struct ContentBundle: Codable, Sendable {
    public let version: Int
    public let tracks: [Track]
    public let points: [Point]

    public struct Track: Codable, Sendable, Identifiable, Hashable {
        public enum Kind: String, Codable, Sendable { case technical, behavioral }
        public let id: String
        public let title: String
        public let kind: Kind
        public let levels: [Role.Level]
        public let domains: [Domain]
    }

    public struct Domain: Codable, Sendable, Identifiable, Hashable {
        public let id: String
        public let title: String
        public let points: [Entry]

        public struct Entry: Codable, Sendable, Hashable {
            public let id: String
            public let priority: String
            /// False while the point is still being written: shown on the path as "coming soon".
            public let available: Bool
        }
    }

    public struct Point: Codable, Sendable, Identifiable, Hashable {
        public let id: String
        public let track: String
        public let title: String
        public let domain: String
        public let levels: [Role.Level]
        public let importance: Int
        public let prerequisites: [String]
        public let card: Card
        public let rubric: [RubricItem]
        public let commonMistakes: [String]
        public let followUps: [String]
        public let questions: [Question]
    }

    public struct Card: Codable, Sendable, Hashable {
        public let summary: String
        public let keyPoints: [String]
        public let example: String?
    }

    public struct RubricItem: Codable, Sendable, Identifiable, Hashable {
        public let id: String
        public let text: String
        public let weight: Int
        public let core: Bool
        /// Phrases that show the point was touched; also speech-recognition hot words.
        public let keywords: [String]

        public init(id: String, text: String, weight: Int, core: Bool, keywords: [String] = []) {
            self.id = id
            self.text = text
            self.weight = weight
            self.core = core
            self.keywords = keywords
        }

        public init(from decoder: any Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decode(String.self, forKey: .id)
            text = try c.decode(String.self, forKey: .text)
            weight = try c.decode(Int.self, forKey: .weight)
            core = try c.decode(Bool.self, forKey: .core)
            keywords = try c.decodeIfPresent([String].self, forKey: .keywords) ?? []
        }
    }

    public struct Question: Codable, Sendable, Identifiable, Hashable {
        public let id: String
        public let prompt: String
        public let difficulty: Int
        public let timeSec: Int
        public let rubric: [String]
        public let referenceAnswer: String
    }
}

/// Fast lookups over the bundle. Built once at launch.
public struct ContentLibrary: Sendable {
    public let bundle: ContentBundle
    private let pointsByID: [String: ContentBundle.Point]

    public init(bundle: ContentBundle) {
        self.bundle = bundle
        self.pointsByID = Dictionary(bundle.points.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    public init(data: Data) throws {
        try self.init(bundle: JSONDecoder().decode(ContentBundle.self, from: data))
    }

    /// The bank that ships inside the app.
    public static func bundled() throws -> ContentLibrary {
        guard let url = Bundle.module.url(forResource: "content", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try ContentLibrary(data: Data(contentsOf: url))
    }

    public var tracks: [ContentBundle.Track] { bundle.tracks }

    public func track(_ id: String) -> ContentBundle.Track? { bundle.tracks.first { $0.id == id } }

    public func point(_ id: String) -> ContentBundle.Point? { pointsByID[id] }

    /// Every written point in a track, in path order.
    public func points(in trackID: String) -> [ContentBundle.Point] {
        guard let track = track(trackID) else { return [] }
        return track.domains.flatMap(\.points).compactMap { pointsByID[$0.id] }
    }

    /// Domains practised for a role: its own, then the shared behavioral ones (every interview has them).
    public func practiceDomains(for trackID: String) -> [ContentBundle.Domain] {
        guard let track = track(trackID) else { return [] }
        guard track.kind == .technical else { return track.domains }
        return track.domains + bundle.tracks.filter { $0.kind == .behavioral }.flatMap(\.domains)
    }

    /// Whether a track has anything written to practise yet.
    public func hasContent(_ trackID: String) -> Bool {
        track(trackID)?.domains.contains { $0.points.contains(where: \.available) } ?? false
    }

    /// Whether a domain belongs to a behavioral track.
    public func isBehavioral(domain id: String) -> Bool {
        bundle.tracks.contains { $0.kind == .behavioral && $0.domains.contains { $0.id == id } }
    }

    /// Rubric items a question is scored on, in rubric order.
    public func rubric(for question: ContentBundle.Question, in point: ContentBundle.Point) -> [ContentBundle.RubricItem] {
        let wanted = Set(question.rubric)
        return point.rubric.filter { wanted.contains($0.id) }
    }
}

extension ContentLibrary {
    /// The path for a track: every written knowledge point grouped by domain, with progress from `states`.
    /// A domain's percent counts solid points fully and familiar ones half; points never practised are `.new`.
    public func path(for trackID: String, states: [String: KnowledgePoint.State]) -> [DomainProgress] {
        return practiceDomains(for: trackID).compactMap { domain in
            let points = domain.points.compactMap { entry -> KnowledgePoint? in
                guard let point = point(entry.id) else { return nil }
                return KnowledgePoint(id: point.id, title: point.title, state: states[point.id] ?? .new)
            }
            guard !points.isEmpty else { return nil }
            let earned = points.reduce(0.0) { total, point in
                switch point.state {
                case .solid: total + 1
                case .familiar: total + 0.5
                case .new, .weak: total
                }
            }
            return DomainProgress(
                id: domain.id,
                name: domain.title,
                percent: Int((earned / Double(points.count) * 100).rounded()),
                weakCount: points.filter { $0.state == .weak }.count,
                points: points
            )
        }
    }
}
