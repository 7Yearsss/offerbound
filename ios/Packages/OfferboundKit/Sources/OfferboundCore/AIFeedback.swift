import Foundation

/// One server-sent event. The server sends single-line JSON `data`, so a `data:` line completes an event.
public struct ServerSentEvent: Sendable, Equatable {
    public let event: String
    public let data: String

    public init(event: String, data: String) {
        self.event = event
        self.data = data
    }
}

/// Turns the lines of an event stream into events. Comments (keep-alive pings) and blank lines are skipped, so it
/// works with line sequences that drop empty lines.
public struct EventStreamParser: Sendable {
    private var event = "message"

    public init() {}

    public mutating func feed(_ rawLine: String) -> ServerSentEvent? {
        let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
        if line.isEmpty || line.hasPrefix(":") { return nil }
        let (field, value) = Self.split(line)
        switch field {
        case "event":
            event = value
            return nil
        case "data":
            defer { event = "message" }
            return ServerSentEvent(event: event, data: value)
        default:
            return nil
        }
    }

    private static func split(_ line: String) -> (String, String) {
        guard let colon = line.firstIndex(of: ":") else { return (line, "") }
        var value = line[line.index(after: colon)...]
        if value.first == " " { value = value.dropFirst() }
        return (String(line[..<colon]), String(value))
    }
}

/// The AI's grading and coaching of one answer, built up event by event as the stream arrives (docs/12 §2.1).
public struct AIFeedback: Sendable, Equatable {
    public struct Item: Sendable, Equatable, Decodable, Identifiable {
        public let id: String
        public let text: String
        public let weight: Int
        public let core: Bool
        /// 0 missing, 1 vague, 2 clear.
        public let score: Int
        public let evidence: String?
        public let reason: String
        public let evidenceRejected: Bool
    }

    public struct Tip: Sendable, Equatable, Decodable, Identifiable {
        public let rubricId: String?
        public let title: String
        public let detail: String
        public var id: String { title }
    }

    public enum Failure: String, Sendable, Equatable {
        case disabled, unavailable, invalidOutput = "invalid_output", internalError = "internal"
    }

    public private(set) var items: [Item] = []
    /// 0–5, weighted by the rubric.
    public private(set) var overall: Double?
    public private(set) var rewrite = ""
    public private(set) var tips: [Tip] = []
    public private(set) var coachFailed = false
    public private(set) var failure: Failure?
    public private(set) var done = false

    public init() {}

    public var graded: Bool { overall != nil }
    /// Overall as 0...1, for the same ring the offline result fills.
    public var fraction: Double? { overall.map { min(max($0 / 5, 0), 1) } }
    public var missedCore: [Item] { items.filter { $0.core && $0.score < 2 } }
    public func item(_ id: String) -> Item? { items.first { $0.id == id } }

    private struct Overall: Decodable { let overall: Double }
    private struct Delta: Decodable { let delta: String }
    private struct TipList: Decodable { let tips: [Tip] }
    private struct Code: Decodable { let code: String }

    /// Applies one event. Unknown events are ignored so the server can add new ones.
    public mutating func apply(_ event: ServerSentEvent) throws {
        let data = Data(event.data.utf8)
        let decoder = JSONDecoder()
        switch event.event {
        case "item": items.append(try decoder.decode(Item.self, from: data))
        case "overall": overall = try decoder.decode(Overall.self, from: data).overall
        case "rewrite": rewrite += try decoder.decode(Delta.self, from: data).delta
        case "tips": tips = try decoder.decode(TipList.self, from: data).tips
        case "coach_error": coachFailed = true
        case "error":
            failure = Failure(rawValue: try decoder.decode(Code.self, from: data).code) ?? .internalError
            done = true
        case "done": done = true
        default: break
        }
    }

    /// The rewrite split into plain text and `[placeholders]` the candidate fills in from their own experience.
    public static func segments(of text: String) -> [(text: String, placeholder: Bool)] {
        var result: [(String, Bool)] = []
        var rest = Substring(text)
        while let open = rest.firstIndex(of: "["), let close = rest[open...].firstIndex(of: "]") {
            if open > rest.startIndex { result.append((String(rest[..<open]), false)) }
            result.append((String(rest[open...close]), true))
            rest = rest[rest.index(after: close)...]
        }
        if !rest.isEmpty { result.append((String(rest), false)) }
        return result
    }
}
