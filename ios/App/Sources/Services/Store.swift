import Foundation
import SwiftData
import OfferboundCore

/// One answered question, kept on device. Mastery is replayed from these, so there is one source of truth.
@Model
final class Attempt {
    @Attribute(.unique) var id: UUID
    var pointID: String
    var questionID: String
    var date: Date
    var coverage: Double
    var missedCore: Int
    var duration: TimeInterval
    var wordCount: Int
    var transcript: String
    var coveredRubricIDs: [String]

    init(pointID: String, questionID: String, date: Date = .now, feedback: OfflineFeedback, duration: TimeInterval, transcript: String) {
        self.id = UUID()
        self.pointID = pointID
        self.questionID = questionID
        self.date = date
        self.coverage = feedback.coverage
        self.missedCore = feedback.missedCore.count
        self.duration = duration
        self.wordCount = feedback.wordCount
        self.transcript = transcript
        self.coveredRubricIDs = feedback.items.filter(\.covered).map(\.id)
    }

    var record: AttemptRecord {
        AttemptRecord(id: id, pointID: pointID, questionID: questionID, date: date, coverage: coverage, missedCore: missedCore, duration: duration, wordCount: wordCount)
    }
}

/// One finished mock interview.
@Model
final class MockSession {
    @Attribute(.unique) var id: UUID
    var date: Date
    var minutes: Int
    var score: Int
    var duration: TimeInterval
    var questionIDs: [String]
    var gaps: [String]
    /// Every turn, so the full report can be opened again later. Nil for sessions saved before this existed.
    var turnsData: Data? = nil
    /// `MockInterview.Focus` and `.Pressure` raw values; nil for sessions saved before they existed.
    var focusRaw: String? = nil
    var pressureRaw: String? = nil

    var focus: MockInterview.Focus? { focusRaw.flatMap(MockInterview.Focus.init(rawValue:)) }
    var pressure: MockInterview.Pressure? { pressureRaw.flatMap(MockInterview.Pressure.init(rawValue:)) }

    init(report: MockInterview.Report, minutes: Int, focus: MockInterview.Focus? = nil, pressure: MockInterview.Pressure? = nil, date: Date = .now) {
        id = UUID()
        self.date = date
        self.minutes = minutes
        focusRaw = focus?.rawValue
        pressureRaw = pressure?.rawValue
        score = report.score
        duration = report.duration
        questionIDs = report.turns.map(\.slot.question.id)
        gaps = report.gaps
        turnsData = try? JSONEncoder().encode(report.turns.map(SavedTurn.init))
    }

    /// The report rebuilt from saved turns and the current bank; nil if nothing was saved.
    func report(in library: ContentLibrary) -> MockInterview.Report? {
        guard let turnsData, let saved = try? JSONDecoder().decode([SavedTurn].self, from: turnsData) else { return nil }
        let turns = saved.compactMap { turn -> MockInterview.Turn? in
            let point = turn.personal.map { ContentBundle.Point.personal([$0]) } ?? library.point(turn.pointID)
            guard let point, let question = point.questions.first(where: { $0.id == turn.questionID }) else { return nil }
            return MockInterview.Turn(
                slot: MockInterview.Slot(point: point, question: question),
                answer: turn.answer,
                followUp: turn.followUp,
                followUpAnswer: turn.followUpAnswer,
                duration: turn.duration,
                rubric: library.rubric(for: question, in: point),
                spoken: turn.spoken
            )
        }
        return turns.isEmpty ? nil : MockInterview.Report(turns: turns)
    }

    private struct SavedTurn: Codable {
        let pointID: String
        let questionID: String
        let answer: String
        let followUp: String?
        let followUpAnswer: String
        let duration: TimeInterval
        let spoken: Bool
        /// A question written for the candidate isn't in the bank, so it's kept whole.
        var personal: PersonalQuestion? = nil

        init(_ turn: MockInterview.Turn) {
            if turn.slot.point.id == PersonalQuestion.pointID,
               let question = turn.slot.point.question(turn.slot.question.id) {
                personal = PersonalQuestion(
                    id: question.id, kind: .deepDive, project: nil, prompt: question.prompt,
                    referenceAnswer: question.referenceAnswer,
                    rubric: turn.slot.point.rubric.filter { question.rubric.contains($0.id) })
            }
            pointID = turn.slot.point.id
            questionID = turn.slot.question.id
            answer = turn.answer
            followUp = turn.followUp
            followUpAnswer = turn.followUpAnswer
            duration = turn.duration
            spoken = turn.feedback.pace != nil
        }
    }
}

enum Store {
    /// The on-device container. Falls back to memory so a damaged store never blocks the app.
    @MainActor
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema([Attempt.self, MockSession.self])
        if !inMemory, let container = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema)) {
            return container
        }
        do {
            return try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        } catch {
            preconditionFailure("In-memory SwiftData container failed: \(error)")
        }
    }
}
