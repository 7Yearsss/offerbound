import AVFoundation
import Foundation
import Observation
import LiveKit
import OfferboundCore

/// A real-time voice interview: the server's interviewer in a LiveKit room (docs/12 §4.8). The room speaks and
/// listens; this turns its events into the same turns the on-device interview produces.
@MainActor
@Observable
final class LiveInterview {
    enum AgentState: Equatable { case joining, listening, thinking, speaking }

    enum Event: Equatable {
        case question(index: Int)
        case answer(index: Int, text: String, followUp: Bool)
        case followUp(index: Int, text: String)
        /// The interviewer's closing line, as it said it.
        case done(closing: String?)
        case dropped
    }

    private(set) var agentState = AgentState.joining
    private(set) var micLevel: Double = 0
    private(set) var agentLevel: Double = 0
    var onEvent: ((Event) -> Void)?

    private let room = Room()
    private var sampler: Task<Void, Never>?
    private var ended = false

    static let topic = "offerbound.mock"
    static var isAvailable: Bool { AIClient.shared.isConfigured && !DemoAI.isOn && !ProcessInfo.processInfo.arguments.contains("-demo") }

    /// Joins a room for these questions; throws if voice is off or the room can't be reached, and the caller then
    /// runs the interview on the phone instead.
    static func start(slots: [MockInterview.Slot], pressure: MockInterview.Pressure) async throws -> LiveInterview {
        let access = try await AIClient.shared.voiceSession(slots: slots.map { ($0.point.id, $0.question.id) }, pressure: pressure)
        let live = LiveInterview()
        var stage = "connect"
        do {
            try await live.join(url: access.url, token: access.token, stage: &stage)
        } catch {
            live.ended = true
            await live.room.disconnect()
            Task { await AIClient.shared.reportVoiceFailure(room: access.room, stage: stage, error: String(reflecting: error)) }
            throw error
        }
        return live
    }

    private func join(url: String, token: String, stage: inout String) async throws {
        try await room.registerTextStreamHandler(for: Self.topic) { @Sendable [weak self] reader, _ in
            let text = try await reader.readAll()
            await self?.receive(text)
        }
        try await room.connect(url: url, token: token)
        stage = "microphone"
        do {
            _ = try await room.localParticipant.setMicrophone(enabled: true)
        } catch {
            // The on-device recognizer may have left the audio session in a mode WebRTC can't take over: release it, retry.
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            try await Task.sleep(for: .milliseconds(300))
            stage = "microphone-retry"
            _ = try await room.localParticipant.setMicrophone(enabled: true)
        }
        sampler = Task { [weak self] in
            while !Task.isCancelled {
                self?.sample()
                try? await Task.sleep(for: .milliseconds(80))
            }
        }
    }

    func end() async {
        ended = true
        sampler?.cancel()
        sampler = nil
        await room.disconnect()
    }

    private func sample() {
        micLevel = Double(room.localParticipant.audioLevel)
        let agent = room.remoteParticipants.values.first { $0.attributes["lk.agent.state"] != nil }
        agentLevel = Double(agent?.audioLevel ?? 0)
        let state: AgentState = switch agent?.attributes["lk.agent.state"] {
        case "speaking": .speaking
        case "thinking": .thinking
        case "listening": .listening
        default: .joining
        }
        if state != agentState { agentState = state }
        if !ended, room.connectionState == .disconnected {
            ended = true
            onEvent?(.dropped)
        }
    }

    private func receive(_ text: String) {
        guard !ended, let event = Self.event(from: text) else { return }
        if case .done = event { ended = true }
        onEvent?(event)
    }

    nonisolated static func event(from text: String) -> Event? {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else { return nil }
        let index = object["index"] as? Int ?? 0
        switch type {
        case "question": return .question(index: index)
        case "answer": return .answer(index: index, text: object["text"] as? String ?? "", followUp: object["followUp"] as? Bool ?? false)
        case "followUp": return .followUp(index: index, text: object["text"] as? String ?? "")
        case "done": return .done(closing: object["text"] as? String)
        default: return nil
        }
    }
}
