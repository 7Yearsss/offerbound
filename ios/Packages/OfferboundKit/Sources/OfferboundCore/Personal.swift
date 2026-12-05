import Foundation

/// A question the server wrote about the candidate's own work (docs/13, P2). Graded like a catalog question, under
/// `PersonalQuestion.pointID`.
public struct PersonalQuestion: Codable, Sendable, Identifiable, Hashable {
    public enum Kind: String, Codable, Sendable { case deepDive = "deep_dive", behavioral }

    public let id: String
    public let kind: Kind
    public let project: String?
    public let prompt: String
    public let referenceAnswer: String
    public let rubric: [ContentBundle.RubricItem]

    public static let pointID = "personal"

    public init(id: String, kind: Kind, project: String?, prompt: String, referenceAnswer: String,
                rubric: [ContentBundle.RubricItem]) {
        self.id = id
        self.kind = kind
        self.project = project
        self.prompt = prompt
        self.referenceAnswer = referenceAnswer
        self.rubric = rubric
    }

    var question: ContentBundle.Question {
        ContentBundle.Question(id: id, prompt: prompt, difficulty: 2, timeSec: kind == .behavioral ? 150 : 120,
                               rubric: rubric.map(\.id), referenceAnswer: referenceAnswer)
    }
}

extension ContentBundle.Point {
    /// The whole personal set as one practice point, so answers flow from one question to the next. Rubric ids are
    /// unique across the set.
    public static func personal(_ questions: [PersonalQuestion]) -> ContentBundle.Point {
        ContentBundle.Point(
            id: PersonalQuestion.pointID, track: PersonalQuestion.pointID, title: "For you", domain: "",
            levels: Role.Level.allCases, importance: 3, prerequisites: [],
            card: ContentBundle.Card(summary: "", keyPoints: [], example: nil),
            rubric: questions.flatMap(\.rubric), commonMistakes: [], followUps: [],
            questions: questions.map(\.question)
        )
    }

    public func question(_ id: String) -> ContentBundle.Question? { questions.first { $0.id == id } }
}
