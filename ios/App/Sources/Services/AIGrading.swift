import Foundation
import Observation
import OfferboundCore

/// One answer's AI feedback as it streams in. Offline feedback is already on screen; this layers on top and simply
/// stops if anything goes wrong.
@MainActor
@Observable
final class AIGrading {
    enum Status: Equatable {
        case off, grading, coaching, done, failed
        case quotaUsed(resetsAt: Date?)
    }

    private(set) var feedback = AIFeedback()
    private(set) var status: Status = .off
    private var task: Task<Void, Never>?

    static var available: Bool { AIClient.shared.isConfigured || DemoAI.isOn }

    var isActive: Bool { status == .grading || status == .coaching }

    func start(pointID: String, question: ContentBundle.Question, answer: String, rubric: [ContentBundle.RubricItem]) {
        cancel()
        guard Self.available else { return }
        feedback = AIFeedback()
        status = .grading
        task = Task { await run(pointID: pointID, questionID: question.id, answer: answer, rubric: rubric) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        status = .off
    }

    private func receive(_ event: ServerSentEvent) {
        guard !Task.isCancelled, isActive else { return }
        do {
            try feedback.apply(event)
        } catch {
            return  // A malformed event is skipped; the rest of the stream still counts.
        }
        if feedback.graded && status == .grading {
            status = .coaching
            if feedback.missedCore.isEmpty && (feedback.fraction ?? 0) >= 0.8 { Haptics.success() } else { Haptics.soft() }
        }
    }

    private func run(pointID: String, questionID: String, answer: String, rubric: [ContentBundle.RubricItem]) async {
        let onEvent: @Sendable (ServerSentEvent) async -> Void = { [weak self] event in await self?.receive(event) }
        do {
            if DemoAI.isOn {
                try await DemoAI.play(answer: answer, rubric: rubric, onEvent: onEvent)
            } else {
                try await AIClient.shared.feedback(pointID: pointID, questionID: questionID, answer: answer, onEvent: onEvent)
            }
            guard !Task.isCancelled else { return }
            status = feedback.failure == nil && feedback.graded ? .done : .failed
        } catch AIClient.Failure.quotaExhausted(let resetsAt) {
            status = .quotaUsed(resetsAt: resetsAt)
        } catch {
            if !Task.isCancelled { status = feedback.graded ? .done : .failed }
        }
    }
}
