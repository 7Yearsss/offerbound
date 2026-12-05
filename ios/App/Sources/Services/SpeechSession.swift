import AVFoundation
import Observation
import Speech

/// Hands-free answering: microphone in, live transcript and level out, and a guess at when the speaker is done.
///
/// Turn ending follows docs/09 §3.2 in its on-device form: silence alone isn't enough, because people pause to
/// think. The wait gets longer when the last words sound unfinished ("and", "because", "first"), and the
/// speaker can always end the turn with Done.
@MainActor
@Observable
final class SpeechSession {
    enum Phase: Equatable {
        case idle
        case requesting
        case listening
        case finished
        case denied
        case failed(String)
    }

    private(set) var phase: Phase = .idle
    /// Committed text plus the live partial, as one string.
    private(set) var transcript = ""
    /// 0...1, smoothed microphone level.
    private(set) var level: Double = 0
    private(set) var elapsed: TimeInterval = 0
    /// True while the speaker has gone quiet mid-answer (drives the "thinking" look).
    private(set) var isPausing = false
    var isMuted = false {
        didSet { if isMuted { level = 0 } }
    }

    /// Called once when the turn ends on its own (not when `finish()` is called).
    var onTurnEnd: (() -> Void)?

    private let engine = AVAudioEngine()
    private var recognizer: SFSpeechRecognizer?
    private var requestBox: RequestBox?
    private var task: SFSpeechRecognitionTask?
    private var ticker: Task<Void, Never>?
    private var startedAt: Date?
    private var lastVoiceAt: Date?
    /// Transcript from recognition segments that already ended (the recognizer restarts after long pauses).
    private var committed = ""
    private var partial = ""

    static let voiceThreshold = 0.08
    static let unfinishedEndings: Set<String> = [
        "and", "but", "so", "because", "or", "then", "first", "second", "the", "a", "an", "to", "of", "with",
        "like", "which", "that", "if", "when", "um", "uh", "is", "are", "would", "i'd", "we",
    ]

    // MARK: Lifecycle

    func start(hotWords: [String]) async {
        guard phase == .idle || phase == .finished || phase == .denied else { return }
        phase = .requesting
        guard await Self.requestPermissions() else {
            phase = .denied
            return
        }
        do {
            try begin(hotWords: hotWords)
            phase = .listening
            startTicker()
        } catch {
            teardown()
            phase = .failed(error.localizedDescription)
        }
    }

    /// Ends the turn now (the Done button).
    func finish() {
        guard phase == .listening else { return }
        teardown()
        phase = .finished
    }

    func reset() {
        teardown()
        transcript = ""
        committed = ""
        partial = ""
        elapsed = 0
        level = 0
        isPausing = false
        isMuted = false
        phase = .idle
    }

    // MARK: Audio and recognition

    private func begin(hotWords: [String]) throws {
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "en-US"))
        guard let recognizer, recognizer.isAvailable else { throw SessionError.recognizerUnavailable }
        self.recognizer = recognizer

        let audio = AVAudioSession.sharedInstance()
        try audio.setCategory(.playAndRecord, mode: .measurement, options: [.duckOthers, .defaultToSpeaker])
        try audio.setActive(true, options: .notifyOthersOnDeactivation)

        let box = makeRequest(hotWords: hotWords, onDevice: recognizer.supportsOnDeviceRecognition)
        requestBox = box
        startRecognition(box)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: Self.tapBlock(box: box, onLevel: levelHandler()))
        engine.prepare()
        try engine.start()
        startedAt = .now
        lastVoiceAt = .now
    }

    private func makeRequest(hotWords: [String], onDevice: Bool) -> RequestBox {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        request.contextualStrings = Array(hotWords.prefix(100))
        if onDevice { request.requiresOnDeviceRecognition = true }
        return RequestBox(request: request)
    }

    private func startRecognition(_ box: RequestBox) {
        guard let recognizer else { return }
        let handler: @Sendable (String?, Bool, Bool) -> Void = { [weak self] text, isFinal, failed in
            Task { @MainActor [weak self] in self?.recognized(text: text, isFinal: isFinal, failed: failed) }
        }
        task = recognizer.recognitionTask(with: box.request, resultHandler: Self.resultBlock(handler))
    }

    private func recognized(text: String?, isFinal: Bool, failed: Bool) {
        guard phase == .listening else { return }
        if let text {
            partial = text
            transcript = [committed, partial].filter { !$0.isEmpty }.joined(separator: " ")
            lastVoiceAt = .now
        }
        // The recognizer ends a segment after a long silence or about a minute of audio. Keep listening
        // with a fresh request so long answers aren't cut off.
        if isFinal || failed {
            committed = transcript
            partial = ""
            let box = makeRequest(hotWords: requestBox?.request.contextualStrings ?? [], onDevice: recognizer?.supportsOnDeviceRecognition ?? false)
            requestBox = box
            restartTap(with: box)
            startRecognition(box)
        }
    }

    private func restartTap(with box: RequestBox) {
        let input = engine.inputNode
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0), block: Self.tapBlock(box: box, onLevel: levelHandler()))
    }

    private func levelHandler() -> @Sendable (Double) -> Void {
        { [weak self] rms in Task { @MainActor [weak self] in self?.heard(rms: rms) } }
    }

    // The audio tap and recognition callbacks run on Apple's background threads. They are built in
    // nonisolated functions so Swift doesn't treat them as main-actor code and trap when they run elsewhere.
    nonisolated private static func tapBlock(box: RequestBox, onLevel: @escaping @Sendable (Double) -> Void) -> AVAudioNodeTapBlock {
        { buffer, _ in
            box.request.append(buffer)
            onLevel(rms(buffer))
        }
    }

    nonisolated private static func resultBlock(_ handler: @escaping @Sendable (String?, Bool, Bool) -> Void) -> (SFSpeechRecognitionResult?, (any Error)?) -> Void {
        { result, error in
            handler(result?.bestTranscription.formattedString, result?.isFinal ?? false, error != nil)
        }
    }

    private func heard(rms: Double) {
        guard phase == .listening, !isMuted else { return }
        // Speech sits roughly between -50 dB and -10 dB; map that onto 0...1.
        let db = 20 * log10(max(rms, 0.000_01))
        let target = min(1, max(0, (db + 50) / 40))
        level = level * 0.6 + target * 0.4
        if level > Self.voiceThreshold { lastVoiceAt = .now }
    }

    nonisolated private static func rms(_ buffer: AVAudioPCMBuffer) -> Double {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
        return Double(sqrt(sum / Float(buffer.frameLength)))
    }

    // MARK: Turn ending

    private func startTicker() {
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(200))
                self?.tick()
            }
        }
    }

    private func tick() {
        guard phase == .listening, let startedAt, let lastVoiceAt else { return }
        elapsed = Date.now.timeIntervalSince(startedAt)
        let silence = Date.now.timeIntervalSince(lastVoiceAt)
        isPausing = silence > 1.2 && !transcript.isEmpty
        if isMuted || !Preferences.handsFree { return }
        if silence >= Self.endOfTurnWait(after: transcript) {
            teardown()
            phase = .finished
            onTurnEnd?()
        }
    }

    /// How long a pause must last before the turn counts as over.
    static func endOfTurnWait(after transcript: String) -> TimeInterval {
        let words = transcript.lowercased().split { !$0.isLetter && $0 != "'" }
        guard words.count >= 8 else { return words.isEmpty ? 12 : 6 }
        if let last = words.last, unfinishedEndings.contains(String(last)) { return 5 }
        return transcript.hasSuffix("?") ? 2 : 2.8
    }

    private func teardown() {
        ticker?.cancel()
        ticker = nil
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        requestBox?.request.endAudio()
        task?.finish()
        task = nil
        requestBox = nil
        level = 0
        isPausing = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    // MARK: Permissions

    /// Nonisolated on purpose: Speech calls the authorization handler on a background queue. Written inside this
    /// main-actor class, the handler would be inferred as main-actor code and Swift 6 traps the moment it runs
    /// off the main thread, which crashed the app on the first tap of Start answering.
    nonisolated static func requestPermissions() async -> Bool {
        let speech = await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            SFSpeechRecognizer.requestAuthorization(Self.authorizationHandler(done))
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    nonisolated private static func authorizationHandler(_ done: CheckedContinuation<Bool, Never>) -> @Sendable (SFSpeechRecognizerAuthorizationStatus) -> Void {
        { status in done.resume(returning: status == .authorized) }
    }

    enum SessionError: LocalizedError {
        case recognizerUnavailable
        var errorDescription: String? { "Speech recognition isn't available right now." }
    }
}

/// The recognition request is fed from the audio thread. Apple documents `append` as safe to call there.
private final class RequestBox: @unchecked Sendable {
    let request: SFSpeechAudioBufferRecognitionRequest
    init(request: SFSpeechAudioBufferRecognitionRequest) { self.request = request }
}
