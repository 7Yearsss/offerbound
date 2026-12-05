import Foundation

/// On-device mock interview (docs/09 §2, offline version): a fixed set of questions spread over the
/// user's focus mix, one follow-up when an answer misses a key point, and a report at the end.
/// The server interviewer (D-phase) replaces the follow-up rule and the judge; the flow stays the same.
public enum MockInterview {
    public enum Length: Int, CaseIterable, Sendable, Codable {
        case short = 10, standard = 15, long = 25
        public var questionCount: Int {
            switch self {
            case .short: 3
            case .standard: 5
            case .long: 8
            }
        }
    }

    /// What the session concentrates on; chosen before the call.
    public enum Focus: String, CaseIterable, Sendable, Codable {
        /// A real first round: the opener, the user's focus mix, a behavioral question and their projects.
        case full
        case behavioral
        case technical
        /// Weak points first, then ones never tried.
        case weakSpots = "weak"
        /// Deep dives on the candidate's own projects, topped up from the bank.
        case projects
    }

    /// How hard the interviewer pushes. The server interviewer reads it too.
    public enum Pressure: String, CaseIterable, Sendable, Codable {
        case supportive, standard, demanding
    }

    /// The choices made before a call; remembered between sessions.
    public struct Setup: Sendable, Hashable, Codable {
        public var focus: Focus
        public var length: Length
        public var pressure: Pressure

        public init(focus: Focus = .full, length: Length = .standard, pressure: Pressure = .standard) {
            self.focus = focus
            self.length = length
            self.pressure = pressure
        }
    }

    public struct Slot: Sendable, Hashable, Identifiable {
        public let point: ContentBundle.Point
        public let question: ContentBundle.Question
        /// Question ids are only unique within a point ("q1", "q2"), so identity includes the point.
        public var id: String { point.id + "/" + question.id }

        public init(point: ContentBundle.Point, question: ContentBundle.Question) {
            self.point = point
            self.question = question
        }
    }

    /// Questions for one session. Points are drawn in proportion to focus, favouring ones not solid yet;
    /// difficulty follows the level. `seed` makes the pick repeatable in tests.
    public static func pick(
        profile: UserProfile,
        library: ContentLibrary,
        states: [String: KnowledgePoint.State],
        length: Length,
        focus: Focus = .full,
        personal: [PersonalQuestion] = [],
        seed: UInt64 = UInt64(Date.now.timeIntervalSince1970)
    ) -> [Slot] {
        let bank = pickFromBank(profile: profile, library: library, states: states, length: length, focus: focus, seed: seed)
        switch focus {
        case .full: return withPersonal(bank, personal: personal, length: length, seed: seed)
        case .projects: return withPersonal(bank, personal: personal, length: length, wanted: length.questionCount, seed: seed)
        case .behavioral, .technical, .weakSpots: return bank
        }
    }

    /// Interviewers ask about the candidate's own projects early, right after the opener: up to one, two or three
    /// of the personal deep dives replace the bank's last (hardest) questions.
    /// `wanted` overrides how many deep dives to use; the projects focus asks for as many as there are.
    static func withPersonal(_ slots: [Slot], personal: [PersonalQuestion], length: Length, wanted: Int? = nil, seed: UInt64) -> [Slot] {
        let dives = personal.filter { $0.kind == .deepDive }
        guard !dives.isEmpty else { return slots }
        var rng = SplitMix64(seed: seed ^ 0x9E37_79B9)
        let byLength: Int = switch length {
        case .short: 1
        case .standard: 2
        case .long: 3
        }
        let wanted = wanted ?? byLength
        let hasOpener = slots.first?.point.id == "beh-tell-me-about-yourself"
        let count = min(dives.count, wanted, length.questionCount - (hasOpener ? 1 : 0))
        let point = ContentBundle.Point.personal(personal)
        let chosen = dives.shuffled(using: &rng).prefix(count).map { Slot(point: point, question: $0.question) }
        let opener = hasOpener ? [slots[0]] : []
        let rest = Array(slots.dropFirst(opener.count).prefix(max(0, length.questionCount - opener.count - chosen.count)))
        return opener + chosen + rest
    }

    private static func pickFromBank(
        profile: UserProfile,
        library: ContentLibrary,
        states: [String: KnowledgePoint.State],
        length: Length,
        focus: Focus,
        seed: UInt64
    ) -> [Slot] {
        var rng = SplitMix64(seed: seed)
        let points = library.practiceDomains(for: profile.trackID).flatMap { $0.points.filter(\.available).compactMap { library.point($0.id) } }
            .filter { $0.levels.contains(profile.level) && !$0.questions.isEmpty }
            .filter { point in
                switch focus {
                case .behavioral: library.isBehavioral(domain: point.domain)
                case .technical: !library.isBehavioral(domain: point.domain)
                case .full, .weakSpots, .projects: true
                }
            }
        let planner = DailyPlanner(profile: profile, library: library, log: PracticeLog(attempts: []))

        let preferred: ClosedRange<Int> = switch profile.level {
        case .junior: 1...2
        case .mid: 2...3
        case .senior: 2...5
        }

        func weight(_ p: ContentBundle.Point) -> Double {
            let domainFocus = planner.focus(p.domain)
            let state: Double = switch (states[p.id] ?? .new, focus == .weakSpots) {
            case (.weak, false): 1.6
            case (.new, false): 1.2
            case (.familiar, false): 1.0
            case (.solid, false): 0.4
            case (.weak, true): 8
            case (.new, true): 1.5
            case (.familiar, true): 1.5
            case (.solid, true): 0.1
            }
            return max(domainFocus, 1) * state * Double(p.importance)
        }

        // Real interviews open with "tell me about yourself"; so do the full-round focuses, when the bank has it.
        var pool = points
        var slots: [Slot] = []
        let opens = focus == .full || focus == .projects || focus == .behavioral
        if let opener = pool.firstIndex(where: { $0.id == "beh-tell-me-about-yourself" }) {
            let point = pool.remove(at: opener)
            if opens { slots.append(Slot(point: point, question: point.questions[0])) }
        }
        // At most one further behavioral question per session, unless behavioral is the point.
        if focus != .behavioral {
            pool = pool.filter { !library.isBehavioral(domain: $0.domain) } + Array(pool.filter { library.isBehavioral(domain: $0.domain) }.shuffled(using: &rng).prefix(length == .short ? 0 : 1))
        }
        var perDomain: [String: Int] = [:]
        let cap = focus == .behavioral ? length.questionCount : max(2, length.questionCount / 2)
        while slots.count < length.questionCount, !pool.isEmpty {
            let weights = pool.map { perDomain[$0.domain, default: 0] >= cap ? 0 : weight($0) }
            let total = weights.reduce(0, +)
            guard total > 0 else { break }
            var target = Double(rng.next() % 1_000_000) / 1_000_000 * total
            var index = 0
            for (i, w) in weights.enumerated() {
                target -= w
                if target <= 0 { index = i; break }
                index = i
            }
            let point = pool.remove(at: index)
            let fitting = point.questions.filter { preferred.contains($0.difficulty) }
            let options = fitting.isEmpty ? point.questions : fitting
            let question = options[Int(rng.next() % UInt64(options.count))]
            slots.append(Slot(point: point, question: question))
            perDomain[point.domain, default: 0] += 1
        }
        // Warm up with the opener and the easiest question, then let difficulty climb.
        let opener = slots.first { $0.point.id == "beh-tell-me-about-yourself" }
        let rest = slots.filter { $0.point.id != "beh-tell-me-about-yourself" }.sorted { $0.question.difficulty < $1.question.difficulty }
        return (opener.map { [$0] } ?? []) + rest
    }

    /// The follow-up to ask, if any, when the point has follow-ups: supportive asks only when most key points
    /// were missed, standard when any was, demanding after every answer.
    public static func followUp(for slot: Slot, feedback: OfflineFeedback, pressure: Pressure = .standard) -> String? {
        guard !slot.point.followUps.isEmpty else { return nil }
        let core = feedback.items.filter(\.core).count
        let missed = feedback.missedCore.count
        let asks = switch pressure {
        case .supportive: missed > 0 && missed * 2 >= max(core, 1)
        case .standard: missed > 0
        case .demanding: true
        }
        guard asks else { return nil }
        guard let index = stableIndex(slot.id, count: slot.point.followUps.count) else { return nil }
        return slot.point.followUps[index]
    }

    static func stableIndex(_ text: String, count: Int) -> Int? {
        guard count > 0 else { return nil }
        let sum = text.unicodeScalars.reduce(0) { $0 &+ Int($1.value) }
        return sum % count
    }

    public struct Turn: Sendable, Hashable, Identifiable {
        public let slot: Slot
        public let answer: String
        public let followUp: String?
        public let followUpAnswer: String
        public let duration: TimeInterval
        public let feedback: OfflineFeedback
        public var id: String { slot.id }

        /// `spoken` false for typed answers: their duration says nothing about speaking pace, so none is reported.
        public init(slot: Slot, answer: String, followUp: String?, followUpAnswer: String, duration: TimeInterval, rubric: [ContentBundle.RubricItem], spoken: Bool = true) {
            self.slot = slot
            self.answer = answer
            self.followUp = followUp
            self.followUpAnswer = followUpAnswer
            self.duration = duration
            // The follow-up gets a second chance at the same rubric.
            self.feedback = OfflineFeedbackEngine.evaluate(transcript: answer + " " + followUpAnswer, rubric: rubric, duration: spoken && duration > 0 ? duration : nil)
        }
    }

    public struct Report: Sendable, Hashable {
        public let turns: [Turn]
        public let score: Int
        public let strengths: [String]
        public let gaps: [String]
        public let pace: Int?
        public let fillers: Int
        public let duration: TimeInterval

        /// Bank points whose key points were missed, in the order they were asked; questions written for the
        /// candidate aren't in the bank, so they're left out.
        public var missedPointIDs: [String] {
            var seen = Set<String>()
            return turns.filter { !$0.feedback.missedCore.isEmpty && $0.slot.point.id != PersonalQuestion.pointID }
                .map(\.slot.point.id)
                .filter { seen.insert($0).inserted }
        }

        public init(turns: [Turn]) {
            self.turns = turns
            let answered = turns.filter { !$0.answer.trimmingCharacters(in: .whitespaces).isEmpty }
            score = answered.isEmpty ? 0 : Int((turns.reduce(0) { $0 + $1.feedback.coverage } / Double(turns.count) * 100).rounded())
            strengths = Array(turns.flatMap { $0.feedback.items.filter { $0.core && $0.covered }.map(\.text) }.prefix(3))
            gaps = Array(turns.flatMap { $0.feedback.missedCore.map(\.text) }.prefix(4))
            let paces = turns.compactMap(\.feedback.pace)
            pace = paces.isEmpty ? nil : paces.reduce(0, +) / paces.count
            fillers = turns.reduce(0) { $0 + $1.feedback.fillerCount }
            duration = turns.reduce(0) { $0 + $1.duration }
        }
    }
}

/// Small deterministic generator so picks are testable.
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
