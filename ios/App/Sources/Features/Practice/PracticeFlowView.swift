import SwiftUI
import AVFoundation
import OfferboundCore

/// Single-question practice: read or hear the question, answer out loud hands-free (or type), check the
/// transcript, then see which rubric points the answer touched. Questions of the same point follow on.
struct PracticeFlowView: View {
    let point: ContentBundle.Point
    @State private var index: Int
    @State private var phase: Phase = .question
    @State private var speech = SpeechSession()
    @State private var typed = ""
    @State private var answer = ""
    @State private var duration: TimeInterval = 0
    @State private var feedback: OfflineFeedback?
    @State private var reader = QuestionReader()
    @FocusState private var typing: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    enum Phase: Equatable { case question, answering, typing, review, feedback, denied }

    init(point: ContentBundle.Point, question: ContentBundle.Question) {
        self.point = point
        _index = State(initialValue: point.questions.firstIndex(of: question) ?? 0)
    }

    private var question: ContentBundle.Question { point.questions[index] }
    private var rubric: [ContentBundle.RubricItem] {
        let wanted = Set(question.rubric)
        return point.rubric.filter { wanted.contains($0.id) }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AmbientBackground()
            VStack(alignment: .leading, spacing: 0) {
                topBar
                ScrollView {
                    content
                        .padding(.horizontal, 20)
                        .padding(.top, 20)
                        .padding(.bottom, 140)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
            bottomBar
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
                .background(alignment: .bottom) {
                    LinearGradient(colors: [Palette.paper.opacity(0), Palette.paper], startPoint: .top, endPoint: .center)
                        .frame(height: 130)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
        }
        .motion(Motion.smooth, value: phase)
        .sensoryFeedback(.impact(weight: .light), trigger: phase)
        .onAppear { speech.onTurnEnd = { finishAnswer(from: .speech) } }
        .onDisappear {
            speech.reset()
            reader.stop()
        }
        .onChange(of: speech.phase) { _, new in
            if new == .denied { phase = .denied }
        }
    }

    // MARK: Top

    private var topBar: some View {
        HStack(spacing: 14) {
            CircleIconButton(systemImage: "xmark", label: "Close", style: .glass, size: 40) { dismiss() }
            HStack(spacing: 4) {
                ForEach(point.questions.indices, id: \.self) { i in
                    Capsule()
                        .fill(i < index || (i == index && phase == .feedback) ? Palette.ink : (i == index ? Palette.ink.opacity(0.35) : Palette.mute))
                        .frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("Question \(index + 1) of \(point.questions.count)")
            Text("\(index + 1)/\(point.questions.count)")
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(Palette.sub)
        }
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            if phase != .feedback { questionBlock }
            switch phase {
            case .question: EmptyView()
            case .answering: liveTranscript
            case .typing: typingField
            case .review: reviewCard
            case .feedback: if let feedback { FeedbackView(question: question, answer: answer, feedback: feedback) }
            case .denied: deniedCard
            }
        }
    }

    private var questionBlock: some View {
        let compact = phase != .question
        return VStack(alignment: .leading, spacing: 14) {
            if !compact {
                HStack(spacing: 8) {
                    DifficultyDots(level: question.difficulty)
                    Chip(text: point.title)
                    Chip(text: Duration.seconds(question.timeSec).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                }
                .transition(.opacity)
            }
            Text(question.prompt)
                .font(compact ? .headline : .question)
                .foregroundStyle(compact ? Palette.sub : Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .id(question.id)
                .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .opacity))
            if !compact {
                Button {
                    reader.toggle(question.prompt)
                } label: {
                    Label(reader.isSpeaking ? "Stop" : "Listen", systemImage: reader.isSpeaking ? "stop.fill" : "speaker.wave.2.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                        .contentTransition(.symbolEffect(.replace))
                        .padding(.horizontal, 14)
                        .frame(height: 38)
                        .glassCapsule()
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
    }

    private var liveTranscript: some View {
        VStack(alignment: .leading, spacing: 14) {
            if speech.transcript.isEmpty {
                Circle()
                    .fill(Palette.coral)
                    .frame(width: 10, height: 10)
                    .phaseAnimator([0.35, 1]) { dot, value in dot.opacity(value) } animation: { _ in .easeInOut(duration: 0.9) }
                    .padding(.top, 8)
                    .accessibilityLabel("Listening")
            } else {
                Text(speech.transcript)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .contentTransition(.interpolate)
                    .animation(Motion.snappy, value: speech.transcript)
            }
            if speech.isPausing {
                Label("Still listening", systemImage: "ellipsis")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Palette.sub)
                    .padding(.horizontal, 12)
                    .frame(height: 30)
                    .background(Palette.chip, in: Capsule())
                    .transition(.opacity.combined(with: .scale(scale: 0.9)))
            }
        }
        .animation(Motion.smooth, value: speech.isPausing)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var typingField: some View {
        TextField("Your answer", text: $typed, axis: .vertical)
            .font(.title3)
            .foregroundStyle(Palette.ink)
            .lineLimit(6...)
            .focused($typing)
            .padding(18)
            .cardSurface(radius: 22, sheen: false)
            .onAppear { typing = true }
    }

    private var reviewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("\(OfflineFeedbackEngine.words(in: answer).count) words")
                Text("·")
                Text(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
            }
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Palette.sub)
            TextField("Your answer", text: $answer, axis: .vertical)
                .font(.body)
                .foregroundStyle(Palette.ink)
                .lineLimit(4...)
        }
        .padding(18)
        .cardSurface(radius: 22, sheen: false)
    }

    private var deniedCard: some View {
        VStack(spacing: 14) {
            Image(systemName: "mic.slash.fill")
                .font(.system(size: 36, weight: .semibold))
                .foregroundStyle(Palette.coral)
                .symbolEffect(.bounce, value: phase)
            Text("Microphone is off")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.ink)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(Palette.coralText)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .cardSurface(radius: 22, sheen: false)
    }

    // MARK: Bottom

    @ViewBuilder
    private var bottomBar: some View {
        switch phase {
        case .question:
            HStack(spacing: 10) {
                CircleIconButton(systemImage: "keyboard", label: "Type instead") { startTyping() }
                PrimaryButton(title: "Start answering", systemImage: "mic.fill") { startSpeaking() }
            }
        case .answering:
            ListeningBar(level: speech.level, elapsed: speech.elapsed, isMuted: $speech.isMuted) {
                finishAnswer(from: .speech)
            }
            .transition(.move(edge: .bottom).combined(with: .opacity))
        case .typing:
            PrimaryButton(title: "Done", systemImage: "checkmark") { finishAnswer(from: .typing) }
                .disabled(typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        case .review:
            HStack(spacing: 10) {
                CircleIconButton(systemImage: "arrow.counterclockwise", label: "Answer again") { retry() }
                PrimaryButton(title: "Get feedback", systemImage: "sparkles") { showFeedback() }
            }
        case .feedback:
            HStack(spacing: 10) {
                CircleIconButton(systemImage: "arrow.counterclockwise", label: "Try again") { retry() }
                if index + 1 < point.questions.count {
                    PrimaryButton(title: "Next question", systemImage: "arrow.right") { next() }
                } else {
                    PrimaryButton(title: "Done") { dismiss() }
                }
            }
        case .denied:
            PrimaryButton(title: "Type instead", systemImage: "keyboard") { startTyping() }
        }
    }

    // MARK: Actions

    private enum Source { case speech, typing }

    private func startSpeaking() {
        reader.stop()
        phase = .answering
        let hotWords = rubric.flatMap(\.keywords) + [point.title]
        Task { await speech.start(hotWords: hotWords) }
    }

    private func startTyping() {
        reader.stop()
        speech.reset()
        typed = ""
        phase = .typing
    }

    private func finishAnswer(from source: Source) {
        switch source {
        case .speech:
            duration = speech.elapsed
            speech.finish()
            answer = speech.transcript
            Haptics.soft()
        case .typing:
            typing = false
            answer = typed
            duration = 0
        }
        phase = answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .question : .review
    }

    private func showFeedback() {
        let result = OfflineFeedbackEngine.evaluate(transcript: answer, rubric: rubric, duration: duration > 0 ? duration : nil)
        feedback = result
        model.record(pointID: point.id, questionID: question.id, feedback: result, duration: duration, transcript: answer)
        phase = .feedback
        if result.coverage >= 0.8 && result.missedCore.isEmpty { Haptics.success() } else { Haptics.soft() }
    }

    private func retry() {
        speech.reset()
        answer = ""
        feedback = nil
        phase = .question
    }

    private func next() {
        retry()
        index += 1
    }
}

/// Reads the question aloud with the system voice.
@MainActor
@Observable
final class QuestionReader: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(_ text: String) {
        if isSpeaking { stop(); return }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        synthesizer.speak(utterance)
        isSpeaking = true
    }

    func stop() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.isSpeaking = false }
    }
}
