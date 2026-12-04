import AVFoundation
import Observation

/// The interviewer's voice: the best installed English voice, with a callback when a line ends
/// so the next turn can start without a tap.
@MainActor
@Observable
final class InterviewerVoice: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    private let synthesizer = AVSpeechSynthesizer()
    private var onFinish: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// Premium, then enhanced, then the default US voice.
    private static let voice: AVSpeechSynthesisVoice? = {
        let english = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == "en-US" }
        return english.first { $0.quality == .premium }
            ?? english.first { $0.quality == .enhanced }
            ?? AVSpeechSynthesisVoice(language: "en-US")
    }()

    func speak(_ text: String, then onFinish: (() -> Void)? = nil) {
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.96 * Float(Preferences.voiceRate)
        utterance.postUtteranceDelay = 0.15
        self.onFinish = onFinish
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func toggle(_ text: String) {
        if isSpeaking { stop() } else { speak(text) }
    }

    func stop() {
        onFinish = nil
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.finished() }
    }

    private func finished() {
        isSpeaking = false
        let next = onFinish
        onFinish = nil
        next?()
    }
}
