import Foundation

/// Rough, on-device feedback for a spoken answer, used until the AI judge is connected (docs/09 §5).
/// It checks which rubric points the transcript touches by their key terms. It can't judge correctness,
/// so the app presents it as coverage ("you mentioned…"), never as a grade.
public struct OfflineFeedback: Sendable, Hashable {
    public struct Item: Sendable, Hashable, Identifiable {
        public let id: String
        public let text: String
        public let weight: Int
        public let core: Bool
        public let covered: Bool
    }

    public let items: [Item]
    /// Share of rubric weight touched, 0...1.
    public let coverage: Double
    public let wordCount: Int
    /// Words per minute, when a duration was given.
    public let pace: Int?
    public let fillerCount: Int

    public var missedCore: [Item] { items.filter { $0.core && !$0.covered } }
}

public enum OfflineFeedbackEngine {
    /// Words that carry no meaning on their own in a rubric line.
    static let stopwords: Set<String> = [
        "the", "and", "that", "this", "with", "from", "into", "when", "what", "which", "about", "least", "such",
        "explains", "explain", "mentions", "mention", "describes", "describe", "gives", "give", "names", "name",
        "states", "state", "uses", "chooses", "choose", "notes", "considers", "handles", "proposes", "identifies",
        "correctly", "concrete", "specific", "least", "their", "them", "they", "then", "than", "there", "while",
        "using", "other", "each", "e.g", "etc", "both", "also", "only", "more", "most", "like", "your", "does",
    ]

    static let fillers: Set<String> = ["um", "uh", "erm", "like", "basically", "actually", "literally", "so", "right"]

    /// Key terms for one rubric line: lowercase words of four or more letters, minus stopwords, crudely stemmed.
    static func terms(in text: String) -> Set<String> {
        Set(words(in: text).filter { $0.count >= 4 && !stopwords.contains($0) }.map(stem))
    }

    public static func words(in text: String) -> [String] {
        text.lowercased()
            .split { !($0.isLetter || $0.isNumber || $0 == "-") }
            .map(String.init)
    }

    static func stem(_ word: String) -> String {
        for suffix in ["ing", "ies", "es", "ed", "s"] where word.count > suffix.count + 3 && word.hasSuffix(suffix) {
            return String(word.dropLast(suffix.count))
        }
        return word
    }

    /// A keyword counts when it appears as a phrase, or when every one of its words appears somewhere.
    static func mentions(_ keyword: String, flat: String, terms: Set<String>) -> Bool {
        let parts = words(in: keyword)
        guard !parts.isEmpty else { return false }
        if flat.contains(" " + parts.joined(separator: " ")) { return true }
        return parts.allSatisfy { terms.contains(stem($0)) }
    }

    public static func evaluate(
        transcript: String,
        rubric: [ContentBundle.RubricItem],
        duration: TimeInterval? = nil
    ) -> OfflineFeedback {
        let spoken = words(in: transcript)
        let spokenTerms = Set(spoken.map(stem))
        let flat = " " + spoken.joined(separator: " ") + " "
        let items = rubric.map { item -> OfflineFeedback.Item in
            let covered: Bool
            if item.keywords.isEmpty {
                // No curated keywords: two shared terms, or a third of them for short lines.
                let wanted = terms(in: item.text)
                let hits = wanted.intersection(spokenTerms).count
                covered = !wanted.isEmpty && (hits >= 2 || Double(hits) / Double(wanted.count) >= 0.34)
            } else {
                covered = item.keywords.contains { mentions($0, flat: flat, terms: spokenTerms) }
            }
            return .init(id: item.id, text: item.text, weight: item.weight, core: item.core, covered: covered)
        }
        let total = items.reduce(0) { $0 + $1.weight }
        let got = items.filter(\.covered).reduce(0) { $0 + $1.weight }
        let pace = duration.flatMap { $0 >= 10 ? Int(Double(spoken.count) / ($0 / 60)) : nil }
        // "like" and "so" are only fillers when repeated; count single-word fillers but discount the first two.
        let fillerCount = max(0, spoken.filter { fillers.contains($0) }.count - 2)
        return OfflineFeedback(
            items: items,
            coverage: total == 0 ? 0 : Double(got) / Double(total),
            wordCount: spoken.count,
            pace: pace,
            fillerCount: fillerCount
        )
    }
}
