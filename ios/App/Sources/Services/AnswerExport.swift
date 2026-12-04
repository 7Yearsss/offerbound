import Foundation
import SwiftData
import CoreTransferable
import UniformTypeIdentifiers
import OfferboundCore

/// Everything the user said, as a Markdown file they can keep or share: answers grouped by day with
/// the question, coverage and transcript, then mock interview scores. Written only when shared.
struct AnswerExport: Transferable {
    let markdown: String

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { export in
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("Offerbound answers.md")
            try export.markdown.write(to: url, atomically: true, encoding: .utf8)
            return SentTransferredFile(url)
        }
        .suggestedFileName("Offerbound answers.md")
    }

    @MainActor
    static func make(model: AppModel, now: Date = .now) -> AnswerExport {
        let context = model.container.mainContext
        let attempts = (try? context.fetch(FetchDescriptor<Attempt>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        var lines = ["# Offerbound", ""]
        if let profile = model.profile {
            lines.append("\(model.library.track(profile.trackID)?.title ?? profile.trackID) · \(profile.level.title)")
        }
        lines.append("Exported \(now.formatted(date: .long, time: .shortened))")

        let calendar = Calendar.current
        let days = Dictionary(grouping: attempts) { calendar.startOfDay(for: $0.date) }
        for day in days.keys.sorted(by: >) {
            lines += ["", "## \(day.formatted(date: .complete, time: .omitted))"]
            for attempt in days[day] ?? [] {
                let point = model.library.point(attempt.pointID)
                let prompt = point?.questions.first { $0.id == attempt.questionID }?.prompt ?? attempt.questionID
                lines += [
                    "",
                    "### \(prompt)",
                    "\(point?.title ?? attempt.pointID) · \(Int((attempt.coverage * 100).rounded()))% · \(Duration.seconds(attempt.duration).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))",
                    "",
                    attempt.transcript.isEmpty ? "—" : attempt.transcript,
                ]
            }
        }

        if !model.mocks.isEmpty {
            lines += ["", "## Mock interviews", ""]
            for mock in model.mocks {
                lines.append("- \(mock.date.formatted(date: .abbreviated, time: .shortened)) · \(mock.score) · \(mock.questionIDs.count) questions")
            }
        }
        return AnswerExport(markdown: lines.joined(separator: "\n") + "\n")
    }
}
