import SwiftUI
import OfferboundCore

/// The mock interview: a lobby to pick the length, then a voice call with the interviewer.
/// Turns run hands-free: the interviewer speaks, listening starts by itself, a pause ends the answer.
struct MockRoomView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var length: MockInterview.Length = .standard
    @State private var phase: Phase = .lobby
    @State private var slots: [MockInterview.Slot] = []
    @State private var index = 0
    @State private var caption = ""
    @State private var pendingAnswer = ""
    @State private var pendingFollowUp: String?
    @State private var answerTime: TimeInterval = 0
    @State private var turns: [MockInterview.Turn] = []
    @State private var report: MockInterview.Report?
    @State private var startedAt = Date.now
    @State private var confirmEnd = false
    @State private var voice = InterviewerVoice()
    @State private var speech = SpeechSession()
    /// Typed answers instead of speech; stays on for the rest of the call once chosen.
    @State private var typing = false
    @State private var typed = ""
    @State private var typedThisTurn = false
    @State private var listenStart = Date.now
    @FocusState private var typingFocus: Bool
    /// The server's real-time interviewer, when voice is configured; nil runs the interview on the phone.
    @State private var live: LiveInterview?
    @State private var pendingFollowUpAnswer = ""

    enum Phase: Equatable { case lobby, connecting, speaking, listening, thinking, denied, report }

    private var slot: MockInterview.Slot? { slots.indices.contains(index) ? slots[index] : nil }

    var body: some View {
        ZStack {
            RoomBackground(phase: phase, level: live?.micLevel ?? speech.level)
            switch phase {
            case .lobby: lobby.transition(.opacity)
            case .report:
                if let report {
                    MockReportView(report: report) { dismiss() }
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            default: call.transition(.opacity)
            }
        }
        .environment(\.colorScheme, phase == .report ? .light : .dark)
        .motion(Motion.smooth, value: phase)
        .motion(Motion.smooth, value: typing)
        .sensoryFeedback(.impact(weight: .light), trigger: phase)
        .statusBarHidden(phase != .lobby && phase != .report)
        .persistentSystemOverlays(phase == .lobby || phase == .report ? .automatic : .hidden)
        .onChange(of: speech.phase) { _, new in
            if new == .denied { voice.stop(); phase = .denied }
        }
        .onChange(of: live?.agentState) { _, state in
            guard live != nil, phase != .report, let state else { return }
            switch state {
            case .speaking: phase = .speaking
            case .listening: phase = .listening; listenStart = .now
            case .thinking: phase = .thinking
            case .joining: break
            }
        }
        .onDisappear {
            if let live { Task { await live.end() } }
            voice.stop()
            speech.reset()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .confirmationDialog("End the interview?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End and see report", role: .destructive) { wrapUp(early: true) }
            Button("Leave without saving", role: .destructive) { dismiss() }
        }
    }

    // MARK: Lobby

    private var lobby: some View {
        VStack(spacing: 0) {
            HStack {
                CircleIconButton(systemImage: "xmark", label: "Close", style: .glass, size: 40) { dismiss() }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            Spacer()
            InterviewerOrb(speaking: false, listening: false, level: 0)
                .frame(width: 180, height: 180)
            Text("Alex")
                .font(.system(size: 34, weight: .bold))
                .foregroundStyle(.white)
                .padding(.top, 28)
            Text(model.track?.title ?? "Interview")
                .font(.title3.weight(.medium))
                .foregroundStyle(.white.opacity(0.6))
                .padding(.top, 4)
            Spacer()
            HStack(spacing: 8) {
                ForEach(MockInterview.Length.allCases, id: \.self) { option in
                    Button {
                        Haptics.selection()
                        withAnimation(Motion.snappy) { length = option }
                    } label: {
                        VStack(spacing: 2) {
                            Text("\(option.rawValue)").font(.title2.weight(.bold)).monospacedDigit()
                            Text("min").font(.caption.weight(.semibold)).opacity(0.7)
                        }
                        .foregroundStyle(length == option ? Palette.mockBackground : .white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 68)
                        .background {
                            RoundedRectangle(cornerRadius: 20, style: .continuous)
                                .fill(length == option ? Color.white : Color.white.opacity(0.08))
                        }
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("\(option.rawValue) minutes, \(option.questionCount) questions")
                    .accessibilityAddTraits(length == option ? .isSelected : [])
                }
            }
            .padding(.horizontal, 20)
            Button {
                begin()
            } label: {
                Label("Start", systemImage: "phone.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(Palette.green, in: Capsule())
            }
            .buttonStyle(PressStyle())
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 12)
        }
    }

    // MARK: Call

    private var call: some View {
        VStack(spacing: 0) {
            callTop
            Spacer()
            InterviewerOrb(speaking: phase == .speaking || phase == .connecting, listening: phase == .listening, level: live.map { phase == .speaking ? $0.agentLevel : $0.micLevel } ?? speech.level)
                .frame(width: typing ? 110 : 200, height: typing ? 110 : 200)
                .scaleEffect(phase == .listening ? 0.82 : 1)
                .motion(Motion.smooth, value: phase)
            Spacer()
            captions
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
                .frame(minHeight: typing ? 120 : 200, alignment: .top)
            controls
                .padding(.horizontal, 28)
                .padding(.bottom, 16)
        }
    }

    private var callTop: some View {
        VStack(spacing: 12) {
            HStack(spacing: 4) {
                ForEach(slots.indices, id: \.self) { i in
                    Capsule()
                        .fill(.white.opacity(i < index ? 0.9 : (i == index ? 0.5 : 0.15)))
                        .frame(height: 3)
                }
            }
            HStack {
                Text("Alex")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                Spacer()
                TimelineView(.periodic(from: startedAt, by: 1)) { context in
                    Text(Duration.seconds(context.date.timeIntervalSince(startedAt)).formatted(.time(pattern: .minuteSecond)))
                        .font(.subheadline.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 12)
    }

    @ViewBuilder
    private var captions: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch phase {
            case .connecting:
                Text("Connecting…")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.white.opacity(0.6))
            case .denied:
                VStack(alignment: .leading, spacing: 14) {
                    Label("Microphone is off", systemImage: "mic.slash.fill")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                    HStack(spacing: 20) {
                        Button("Type instead") { startTyping() }
                            .foregroundStyle(.white)
                        Button("Open Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .foregroundStyle(Palette.coral)
                    }
                    .font(.body.weight(.semibold))
                }
            default:
                Text(caption)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white.opacity(phase == .listening ? 0.45 : 1))
                    .fixedSize(horizontal: false, vertical: true)
                    .id(caption)
                    .transition(.asymmetric(insertion: .opacity.combined(with: .move(edge: .bottom)), removal: .opacity))
                if typing && phase == .listening {
                    TextField("Your answer", text: $typed, axis: .vertical)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.white)
                        .tint(.white)
                        .lineLimit(2...5)
                        .focused($typingFocus)
                        .padding(14)
                        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                } else if phase == .listening || phase == .thinking {
                    Text(speech.transcript.isEmpty ? " " : lastWords(speech.transcript))
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.white)
                        .lineLimit(3)
                        .contentTransition(.interpolate)
                        .animation(Motion.snappy, value: speech.transcript)
                }
            }
        }
        .animation(Motion.smooth, value: caption)
    }

    private var controls: some View {
        HStack {
            CallButton(systemImage: typing ? "keyboard.fill" : "keyboard", label: typing ? "Speak answers" : "Type answers", tint: typing ? .white : .white.opacity(0.14), foreground: typing ? .black : .white) {
                if typing { stopTyping() } else { startTyping() }
            }
            .opacity(live == nil ? 1 : 0)
            .disabled(live != nil)
            Spacer()
            if !typing {
                CallButton(systemImage: speech.isMuted ? "mic.slash.fill" : "mic.fill", label: speech.isMuted ? "Unmute" : "Mute", tint: speech.isMuted ? .white : .white.opacity(0.14), foreground: speech.isMuted ? .black : .white) {
                    speech.isMuted.toggle()
                }
                .disabled(phase != .listening)
                .opacity(phase == .listening ? 1 : 0.4)
                .transition(.scale.combined(with: .opacity))
                Spacer()
            }
            CallButton(systemImage: typing ? "arrow.up" : "checkmark", label: "Done answering", tint: typing && canSend ? .white : .white.opacity(0.14), foreground: typing && canSend ? .black : .white) {
                answered()
            }
            .disabled(phase != .listening || (typing && !canSend))
            .opacity(phase == .listening && (!typing || canSend) ? 1 : 0.4)
            Spacer()
            CallButton(systemImage: "phone.down.fill", label: "End", tint: Color(red: 1, green: 0.23, blue: 0.19), foreground: .white) {
                if turns.isEmpty { dismiss() } else { confirmEnd = true }
            }
        }
    }

    private var canSend: Bool { !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    private func startTyping() {
        typing = true
        speech.reset()
        if phase == .denied, slot != nil { phase = .speaking; listen() }
        if phase == .listening {
            typed = speech.transcript
            listenStart = .now
            typingFocus = true
        }
    }

    private func stopTyping() {
        typing = false
        typingFocus = false
        if phase == .listening, let slot {
            let rubric = model.library.rubric(for: slot.question, in: slot.point)
            Task { await speech.start(hotWords: rubric.flatMap(\.keywords) + [slot.point.title]) }
        }
    }

    private func lastWords(_ text: String) -> String {
        let words = text.split(separator: " ")
        return words.count > 30 ? "…" + words.suffix(30).joined(separator: " ") : text
    }

    // MARK: Flow

    private func begin() {
        guard let profile = model.profile else { return }
        slots = MockInterview.pick(profile: profile, library: model.library, states: model.states, length: length,
                                   personal: PersonalCache.questions)
        guard !slots.isEmpty else { return }
        UIApplication.shared.isIdleTimerDisabled = true
        index = 0
        turns = []
        startedAt = .now
        Haptics.tap()
        phase = .connecting
        Task {
            let shown = Date.now
            if LiveInterview.isAvailable, let session = try? await LiveInterview.start(slots: slots) {
                guard phase == .connecting else { return await session.end() }
                session.onEvent = { liveEvent($0) }
                live = session
                return
            }
            let wait = (reduceMotion ? 0.2 : 1.4) - Date.now.timeIntervalSince(shown)
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard phase == .connecting, let slot else { return }
            ask(slot.question.prompt, spoken: "Hi, I'm Alex. Let's get started. " + slot.question.prompt)
        }
    }

    /// The live interviewer speaks and decides; the phone keeps the turns for the report.
    private func liveEvent(_ event: LiveInterview.Event) {
        switch event {
        case .question(let i):
            if i > index, let slot { commitLive(slot) }
            index = i
            if let slot { caption = slot.question.prompt }
        case .answer(_, let text, let followUp):
            answerTime += Date.now.timeIntervalSince(listenStart)
            if followUp { pendingFollowUpAnswer = text } else { pendingAnswer = text }
            Haptics.soft()
        case .followUp(_, let text):
            pendingFollowUp = text
            caption = text
        case .done:
            if let slot { commitLive(slot) }
            caption = "That's all from me. Thanks for your time."
            after(4) { finishLive() }
        case .dropped:
            if let slot, !pendingAnswer.isEmpty { commitLive(slot) }
            finishLive()
        }
    }

    private func commitLive(_ slot: MockInterview.Slot) {
        let rubric = model.library.rubric(for: slot.question, in: slot.point)
        commit(slot: slot, answer: pendingAnswer, followUp: pendingFollowUp, followUpAnswer: pendingFollowUpAnswer,
               rubric: rubric, advance: false)
        pendingFollowUpAnswer = ""
    }

    private func finishLive() {
        guard phase != .report, let session = live else { return }
        Task { await session.end() }
        let result = MockInterview.Report(turns: turns)
        report = result
        if !turns.isEmpty { model.saveMock(result, length: length) }
        UIApplication.shared.isIdleTimerDisabled = false
        Haptics.success()
        phase = .report
    }

    private func ask(_ text: String, spoken: String? = nil) {
        speech.reset()
        caption = text
        phase = .speaking
        voice.speak(spoken ?? text) { listen() }
    }

    private func listen() {
        guard phase == .speaking, let slot else { return }
        phase = .listening
        listenStart = .now
        if typing {
            typed = ""
            typingFocus = true
            return
        }
        speech.onTurnEnd = { answered() }
        let rubric = model.library.rubric(for: slot.question, in: slot.point)
        Task { await speech.start(hotWords: rubric.flatMap(\.keywords) + [slot.point.title]) }
    }

    private func answered() {
        guard phase == .listening, let slot else { return }
        let text = (typing ? typed : speech.transcript).trimmingCharacters(in: .whitespacesAndNewlines)
        answerTime += typing ? Date.now.timeIntervalSince(listenStart) : speech.elapsed
        if typing { typed = ""; typedThisTurn = true } else { speech.finish() }
        Haptics.soft()
        phase = .thinking
        let rubric = model.library.rubric(for: slot.question, in: slot.point)

        if let followUp = pendingFollowUp {
            commit(slot: slot, answer: pendingAnswer, followUp: followUp, followUpAnswer: text, rubric: rubric)
            return
        }
        let offline = MockInterview.followUp(for: slot, feedback: OfflineFeedbackEngine.evaluate(transcript: text, rubric: rubric))
        guard !text.isEmpty else {
            commit(slot: slot, answer: text, followUp: nil, followUpAnswer: "", rubric: rubric)
            return
        }
        guard AIClient.shared.isConfigured else {
            decide(slot: slot, answer: text, followUp: offline, rubric: rubric, delay: 0.7)
            return
        }
        // The AI interviewer decides while the orb thinks; if it's slow or unreachable, the offline rule does.
        let asked = Date.now
        Task {
            let ai = await Self.aiFollowUp(slot: slot, answer: text)
            guard phase == .thinking, self.slot?.id == slot.id else { return }
            let waited = Date.now.timeIntervalSince(asked)
            decide(slot: slot, answer: text, followUp: ai ?? offline, rubric: rubric, delay: max(0.2, 0.7 - waited))
        }
    }

    private func decide(slot: MockInterview.Slot, answer: String, followUp: String?, rubric: [ContentBundle.RubricItem], delay: TimeInterval) {
        if let followUp {
            pendingAnswer = answer
            pendingFollowUp = followUp
            after(delay) { ask(followUp) }
        } else {
            commit(slot: slot, answer: answer, followUp: nil, followUpAnswer: "", rubric: rubric)
        }
    }

    /// `.some(nil)` means the AI chose to move on; `nil` means no decision within 4 seconds.
    private static func aiFollowUp(slot: MockInterview.Slot, answer: String) async -> String?? {
        let point = slot.point.id, question = slot.question.id
        return await withTaskGroup(of: String??.self) { group in
            group.addTask {
                // Not `try?`: it would flatten "move on" (nil) into "no answer".
                do { return .some(try await AIClient.shared.followUp(pointID: point, questionID: question, answer: answer)) }
                catch { return nil }
            }
            group.addTask {
                try? await Task.sleep(for: .seconds(4))
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    private func commit(slot: MockInterview.Slot, answer: String, followUp: String?, followUpAnswer: String,
                        rubric: [ContentBundle.RubricItem], advance: Bool = true) {
        let turn = MockInterview.Turn(slot: slot, answer: answer, followUp: followUp, followUpAnswer: followUpAnswer, duration: answerTime, rubric: rubric, spoken: !typedThisTurn)
        typedThisTurn = false
        turns.append(turn)
        if !answer.isEmpty {
            model.record(pointID: slot.point.id, questionID: slot.question.id, feedback: turn.feedback, duration: answerTime, transcript: [answer, followUpAnswer].joined(separator: " "))
        }
        pendingAnswer = ""
        pendingFollowUp = nil
        answerTime = 0
        guard advance else { return }
        index += 1
        if let next = self.slot {
            let lead = ["Okay. ", "Got it. ", "Thanks. ", "Alright, next one. "][index % 4]
            after(0.7) { ask(next.question.prompt, spoken: lead + next.question.prompt) }
        } else {
            wrapUp(early: false)
        }
    }

    private func wrapUp(early: Bool) {
        if live != nil {
            if let slot, !pendingAnswer.isEmpty { commitLive(slot) }
            return finishLive()
        }
        speech.reset()
        voice.stop()
        let result = MockInterview.Report(turns: turns)
        report = result
        if !turns.isEmpty { model.saveMock(result, length: length) }
        UIApplication.shared.isIdleTimerDisabled = false
        if early {
            phase = .report
        } else {
            caption = "That's all from me. Thanks for your time."
            phase = .speaking
            voice.speak(caption) {
                Haptics.success()
                phase = .report
            }
        }
    }

    private func after(_ seconds: Double, _ action: @escaping @MainActor () -> Void) {
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            action()
        }
    }
}

// MARK: - Pieces

private struct CallButton: View {
    let systemImage: String
    let label: String
    let tint: Color
    let foreground: Color
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(foreground)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: 72, height: 72)
                .background(tint, in: Circle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }
}

/// The interviewer: soft layered light that drifts while speaking and answers the user's voice while listening.
struct InterviewerOrb: View {
    let speaking: Bool
    let listening: Bool
    let level: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let energy = speaking ? 1.0 : (listening ? 0.25 + level * 1.4 : 0.15)
            // The canvas is drawn at twice the orb's size, centered on it. A blur is clipped to its canvas,
            // so at the orb's own size the drifting, blurred light was cut off in a visible square.
            GeometryReader { proxy in
            Canvas { ctx, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let r = min(size.width, size.height) / 4
                let blobs: [(Color, Double, Double)] = [
                    (Color(red: 0.91, green: 0.33, blue: 0.23), 0.0, 1.0),
                    (Color(red: 0.43, green: 0.55, blue: 0.78), 2.1, 0.92),
                    (Color(red: 0.98, green: 0.72, blue: 0.55), 4.2, 0.8),
                ]
                ctx.addFilter(.blur(radius: r * 0.18))
                for (color, phase, scale) in blobs {
                    let wobble = 1 + 0.08 * energy * sin(t * 2.3 + phase)
                    let dx = cos(t * 0.7 + phase) * r * 0.16 * (0.4 + energy)
                    let dy = sin(t * 0.9 + phase) * r * 0.16 * (0.4 + energy)
                    let radius = r * 0.62 * scale * wobble
                    let rect = CGRect(x: center.x + dx - radius, y: center.y + dy - radius, width: radius * 2, height: radius * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(color.opacity(0.85)))
                }
            }
            .frame(width: proxy.size.width * 2, height: proxy.size.height * 2)
            .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
            .allowsHitTesting(false)
            }
        }
        .overlay {
            Circle()
                .strokeBorder(.white.opacity(listening ? 0.35 : 0), lineWidth: 1.5)
                .scaleEffect(1 + level * 0.25)
                .animation(.easeOut(duration: 0.12), value: level)
        }
        .accessibilityHidden(true)
    }
}

private struct RoomBackground: View {
    let phase: MockRoomView.Phase
    let level: Double

    var body: some View {
        ZStack {
            if phase == .report {
                Palette.paper
            } else {
                Palette.mockBackground
                RadialGradient(colors: [Color(red: 0.27, green: 0.38, blue: 0.55).opacity(0.55), .clear], center: .top, startRadius: 0, endRadius: 520)
                RadialGradient(colors: [Color(red: 0.91, green: 0.33, blue: 0.23).opacity(phase == .listening ? 0.2 + level * 0.3 : 0.18), .clear], center: .bottom, startRadius: 0, endRadius: 460)
                    .animation(.easeOut(duration: 0.2), value: level)
            }
        }
        .ignoresSafeArea()
    }
}
