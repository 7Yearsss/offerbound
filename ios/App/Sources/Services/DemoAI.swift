import Foundation
import OfferboundCore

/// `-demoAI`: a scripted AI feedback stream, so screenshots and UI tests show the AI layer without a server.
enum DemoAI {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-demoAI") }

    static func play(answer: String, rubric: [ContentBundle.RubricItem],
                     onEvent: @Sendable (ServerSentEvent) async -> Void) async throws {
        for event in events(answer: answer, rubric: rubric) {
            try await Task.sleep(for: .milliseconds(event.event == "rewrite" ? 60 : 380))
            await onEvent(event)
        }
    }

    /// In rubric order: the first item clear, the second vague, the rest missing.
    private static func events(answer: String, rubric: [ContentBundle.RubricItem]) -> [ServerSentEvent] {
        let quote = answer.split(separator: " ").prefix(6).joined(separator: " ")
        var events: [ServerSentEvent] = []
        for (index, item) in rubric.enumerated() {
            let score = index == 0 ? 2 : (index == 1 ? 1 : 0)
            let evidence = score > 0 ? "\"\(quote)\"" : "null"
            let reason = ["Not covered.", "Mentioned, but without the why.", "Stated clearly with a concrete example."][score]
            events.append(ServerSentEvent(event: "item", data: """
            {"id":"\(item.id)","text":\(json(item.text)),"weight":\(item.weight),"core":\(item.core),"score":\(score),"evidence":\(evidence),"reason":"\(reason)","evidenceRejected":false}
            """))
        }
        events.append(ServerSentEvent(event: "overall", data: #"{"overall":2.9,"samples":2}"#))
        let rewrite = "I'd start with the direct answer, then the reason it holds. In my last project at [company], we hit exactly this when [the situation], so we chose the simpler option and measured [the result]. The trade-off is cost against latency, and I'd revisit it once traffic doubles."
        for word in rewrite.split(separator: " ") {
            events.append(ServerSentEvent(event: "rewrite", data: "{\"delta\":\(json(word + " "))}"))
        }
        let tips = rubric.dropFirst().prefix(2).map { "{\"rubricId\":\"\($0.id)\",\"title\":\(json("Cover: " + $0.text.prefix(40))),\"detail\":\"Say it in one sentence, then give the reason it matters here.\"}" }
            + ["{\"rubricId\":null,\"title\":\"Lead with the answer\",\"detail\":\"Your first sentence should answer the question; context comes after.\"}"]
        events.append(ServerSentEvent(event: "tips", data: "{\"tips\":[\(tips.prefix(3).joined(separator: ","))]}"))
        events.append(ServerSentEvent(event: "done", data: "{}"))
        return events
    }

    private static func json<S: StringProtocol>(_ text: S) -> String {
        let data = (try? JSONEncoder().encode(String(text))) ?? Data("\"\"".utf8)
        return String(decoding: data, as: UTF8.self)
    }
}
