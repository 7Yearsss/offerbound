import SwiftUI
import OfferboundCore

/// The round microphone tab: one question, ready to answer. Shuffle for another; tap the mic to start.
/// Picks lean toward weak and untried topics in the active track.
struct QuickPracticeView: View {
    @Environment(AppModel.self) private var model
    @State private var pick: Pick?
    @State private var practising: Pick?
    @State private var shuffles = 0

    struct Pick: Identifiable, Equatable {
        let point: ContentBundle.Point
        let question: ContentBundle.Question
        var id: String { question.id }
    }

    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(spacing: 0) {
                Spacer(minLength: 24)
                if let pick {
                    card(pick)
                        .id(pick.id)
                        .transition(.asymmetric(
                            insertion: .offset(y: 24).combined(with: .opacity).combined(with: .scale(scale: 0.97)),
                            removal: .offset(y: -24).combined(with: .opacity).combined(with: .scale(scale: 0.97))
                        ))
                }
                Spacer(minLength: 24)
                controls
                    .padding(.bottom, 28)
            }
            .padding(.horizontal, 20)
        }
        .motion(Motion.smooth, value: pick)
        .onAppear { if pick == nil { pick = next(excluding: nil) } }
        .onChange(of: model.trackID) { pick = next(excluding: nil) }
        .fullScreenCover(item: $practising, onDismiss: { pick = next(excluding: pick?.id) }) { pick in
            PracticeFlowView(point: pick.point, question: pick.question)
        }
    }

    private func card(_ pick: Pick) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 6) {
                Chip(text: domainName(pick.point.domain))
                Chip(text: "\(max(1, pick.question.timeSec / 60)) min")
                if model.state(of: pick.point.id) == .weak { Chip(text: "Weak", tone: .coral) }
            }
            Text(pick.question.prompt)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Text(pick.point.title)
                    .font(.subheadline)
                    .foregroundStyle(Palette.sub)
                Spacer()
                DifficultyDots(level: pick.question.difficulty)
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 28, sheen: true)
    }

    private var controls: some View {
        HStack(spacing: 28) {
            CircleIconButton(systemImage: "shuffle", label: "Another question", style: .glass, size: 52) {
                shuffles += 1
                pick = next(excluding: pick?.id)
            }
            .symbolEffect(.bounce, value: shuffles)
            Button {
                Haptics.tap()
                practising = pick
            } label: {
                Image(systemName: "mic.fill")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Palette.paper)
                    .frame(width: 84, height: 84)
                    .background(Palette.ink, in: Circle())
                    .shadow(color: Palette.ink.opacity(0.25), radius: 16, y: 8)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Answer this question")
            .disabled(pick == nil)
            // Keeps the mic centred.
            Color.clear.frame(width: 52, height: 52)
        }
    }

    private func domainName(_ id: String) -> String {
        model.library.practiceDomains(for: model.trackID).first { $0.id == id }?.title ?? id
    }

    /// Weighted draw: weak 4, new 3, familiar 2, solid 1. Never repeats the current question.
    private func next(excluding current: String?) -> Pick? {
        let points = model.library.practiceDomains(for: model.trackID)
            .flatMap { $0.points.filter(\.available) }
            .compactMap { model.point($0.id) }
            .filter { !$0.questions.isEmpty }
        let options = points.flatMap { point in
            point.questions.filter { $0.id != current }.map { Pick(point: point, question: $0) }
        }
        guard !options.isEmpty else { return nil }
        func weight(_ pick: Pick) -> Double {
            switch model.state(of: pick.point.id) {
            case .weak: 4
            case .new: 3
            case .familiar: 2
            case .solid: 1
            }
        }
        let total = options.reduce(0) { $0 + weight($1) }
        var roll = Double.random(in: 0..<total)
        for option in options {
            roll -= weight(option)
            if roll < 0 { return option }
        }
        return options.last
    }
}

private struct DifficultyDots: View {
    let level: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(1...3, id: \.self) { i in
                Circle()
                    .fill(i <= tier ? Palette.ink : Palette.mute)
                    .frame(width: 6, height: 6)
            }
        }
        .accessibilityElement()
        .accessibilityLabel(["Easy", "Medium", "Hard"][tier - 1])
    }

    /// Difficulty 1-2 easy, 3 medium, 4-5 hard.
    private var tier: Int {
        level <= 2 ? 1 : level == 3 ? 2 : 3
    }
}
