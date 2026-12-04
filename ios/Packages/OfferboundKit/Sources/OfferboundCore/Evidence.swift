import Foundation

/// Ties feedback to words: the sentence of the user's answer that earned a rubric point, and the
/// sentence of the reference answer that shows how to make a missed one.
public enum Evidence {
    /// Splits text into sentences on . ? ! and line breaks; spoken transcripts without punctuation
    /// fall back to chunks of about 25 words so a quote never becomes the whole answer.
    public static func sentences(in text: String) -> [String] {
        let rough = text
            .split(whereSeparator: { ".?!\n".contains($0) })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return rough.flatMap { sentence -> [String] in
            let words = sentence.split(separator: " ")
            guard words.count > 40 else { return [sentence] }
            return stride(from: 0, to: words.count, by: 25).map { words[$0..<min($0 + 25, words.count)].joined(separator: " ") }
        }
    }

    static func matches(_ item: ContentBundle.RubricItem, sentence: String) -> Bool {
        let spoken = OfflineFeedbackEngine.words(in: sentence)
        let terms = Set(spoken.map(OfflineFeedbackEngine.stem))
        let flat = " " + spoken.joined(separator: " ") + " "
        if item.keywords.isEmpty {
            let wanted = OfflineFeedbackEngine.terms(in: item.text)
            return wanted.intersection(terms).count >= 2
        }
        return item.keywords.contains { OfflineFeedbackEngine.mentions($0, flat: flat, terms: terms) }
    }

    /// The first sentence of the answer that covers the item.
    public static func quote(for item: ContentBundle.RubricItem, in answer: String) -> String? {
        sentences(in: answer).first { matches(item, sentence: $0) }
    }

    /// The reference sentence that best shows the item: the one matching the most keywords.
    public static func example(for item: ContentBundle.RubricItem, in reference: String) -> String? {
        let scored = sentences(in: reference).map { sentence -> (String, Int) in
            let spoken = OfflineFeedbackEngine.words(in: sentence)
            let terms = Set(spoken.map(OfflineFeedbackEngine.stem))
            let flat = " " + spoken.joined(separator: " ") + " "
            return (sentence, item.keywords.filter { OfflineFeedbackEngine.mentions($0, flat: flat, terms: terms) }.count)
        }
        return scored.filter { $0.1 > 0 }.max { $0.1 < $1.1 }?.0
    }
}
