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

enum Store {
    /// The on-device container. Falls back to memory so a damaged store never blocks the app.
    @MainActor
    static func makeContainer(inMemory: Bool = false) -> ModelContainer {
        let schema = Schema([Attempt.self])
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
