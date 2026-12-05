import Foundation
import SwiftData
import OfferboundCore

/// Launch arguments used by UI tests and screenshot runs. Never set in a normal launch.
enum LaunchMode {
    /// `-demo`: in-memory store and a throwaway defaults suite, filled with three weeks of practice.
    static var isDemo: Bool { ProcessInfo.processInfo.arguments.contains("-demo") }
    /// `-onboarding`: with `-demo`, start on onboarding instead of a finished profile.
    static var startsAtOnboarding: Bool { ProcessInfo.processInfo.arguments.contains("-onboarding") }
}

@MainActor
enum DemoSeed {
    static func model(library: ContentLibrary) -> AppModel {
        let suite = "offerbound.demo"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defaults.removePersistentDomain(forName: suite)
        let container = Store.makeContainer(inMemory: true)
        if !LaunchMode.startsAtOnboarding {
            fill(container.mainContext, library: library)
        }
        let model = AppModel(library: library, trackID: "backend", defaults: defaults, container: container)
        if !LaunchMode.startsAtOnboarding {
            model.completeOnboarding(UserProfile(
                roleID: "backend",
                trackID: "backend",
                level: .mid,
                interviewDate: Calendar.current.date(byAdding: .day, value: 12, to: .now),
                selfRatings: [:],
                focus: [:],
                createdAt: Calendar.current.date(byAdding: .day, value: -21, to: .now) ?? .now
            ))
        }
        return model
    }

    /// Answers are prefixes of each reference answer, so the offline scorer gives honest, varied coverage.
    private static func fill(_ context: ModelContext, library: ContentLibrary) {
        let points = library.practiceDomains(for: "backend")
            .flatMap { $0.points.filter(\.available) }
            .compactMap { library.point($0.id) }
            .filter { !$0.questions.isEmpty }
        guard !points.isEmpty else { return }

        let fractions: [Double] = [0.3, 0.55, 0.8, 1.0, 0.45, 0.95, 0.65]
        let calendar = Calendar.current
        var step = 0
        // Skip a few days so the streak and calendar look lived-in rather than perfect.
        let restDays: Set<Int> = [17, 13, 9, 4]

        for daysAgo in stride(from: 20, through: 0, by: -1) where !restDays.contains(daysAgo) {
            let perDay = daysAgo == 0 ? 2 : 1 + step % 3
            for slot in 0..<perDay {
                let point = points[(step * 3 + slot) % min(points.count, 14)]
                let question = point.questions[step % point.questions.count]
                let fraction = fractions[(step + slot) % fractions.count]
                let answer = prefix(of: question.referenceAnswer, fraction: fraction)
                let duration = Double(question.timeSec) * (0.5 + fraction * 0.4)
                let feedback = OfflineFeedbackEngine.evaluate(
                    transcript: answer,
                    rubric: library.rubric(for: question, in: point),
                    duration: duration
                )
                var date = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
                date = calendar.date(bySettingHour: 8 + (step % 12), minute: (step * 17) % 60, second: 0, of: date) ?? date
                if date > .now { date = .now.addingTimeInterval(-Double(600 * (slot + 1))) }
                context.insert(Attempt(pointID: point.id, questionID: question.id, date: date, feedback: feedback, duration: duration, transcript: answer))
            }
            step += 1
        }

        for (index, daysAgo) in [9, 3].enumerated() {
            let slots = Array(points.dropFirst(index * 3).prefix(3)).compactMap { point in
                point.questions.first.map { MockInterview.Slot(point: point, question: $0) }
            }
            let turns = slots.enumerated().map { offset, slot in
                let answer = prefix(of: slot.question.referenceAnswer, fraction: index == 0 ? 0.45 + Double(offset) * 0.1 : 0.7 + Double(offset) * 0.1)
                return MockInterview.Turn(
                    slot: slot,
                    answer: answer,
                    followUp: nil,
                    followUpAnswer: "",
                    duration: Double(slot.question.timeSec) * 0.8,
                    rubric: library.rubric(for: slot.question, in: slot.point)
                )
            }
            let date = calendar.date(byAdding: .day, value: -daysAgo, to: .now) ?? .now
            context.insert(MockSession(report: MockInterview.Report(turns: turns), minutes: MockInterview.Length.short.rawValue, focus: .full, pressure: .standard, date: date))
        }
        try? context.save()
    }

    private static func prefix(of text: String, fraction: Double) -> String {
        let words = text.split(separator: " ")
        let count = max(8, Int(Double(words.count) * fraction))
        return words.prefix(count).joined(separator: " ")
    }
}
