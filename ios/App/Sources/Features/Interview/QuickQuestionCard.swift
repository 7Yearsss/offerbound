import SwiftUI
import OfferboundCore

/// One question, ready to answer: shuffle for another, tap the mic to start.
/// Picks lean toward weak and untried topics in the active track.
struct QuickQuestionCard: View {
    @Environment(AppModel.self) private var model
    @State private var pick: Pick?
    @State private var practising: Pick?
    @State private var shuffles = 0

    struct Pick: Identifiable, Equatable {
        let point: ContentBundle.Point
        let question: ContentBundle.Question
        var id: String { point.id + "/" + question.id }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ZStack(alignment: .topLeading) {
                if let pick {
                    content(pick)
                        .id(pick.id)
                        .transition(.asymmetric(
                            insertion: .offset(x: 28).combined(with: .opacity),
                            removal: .offset(x: -28).combined(with: .opacity)
                        ))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .clipped()
            controls
        }
        .padding(20)
        .cardSurface(radius: 28, sheen: true)
        .motion(Motion.smooth, value: pick)
        .onAppear { if pick == nil { pick = next(excluding: nil) } }
        .onChange(of: model.trackID) { pick = next(excluding: nil) }
        .fullScreenCover(item: $practising, onDismiss: { pick = next(excluding: pick?.id) }) { pick in
            PracticeFlowView(point: pick.point, question: pick.question)
        }
    }

    private func content(_ pick: Pick) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 6) {
                Chip(text: domainName(pick.point.domain))
                Chip(text: "\(max(1, pick.question.timeSec / 60)) min")
                if model.state(of: pick.point.id) == .weak { Chip(text: "Weak", tone: .coral) }
                Spacer(minLength: 0)
                DifficultyDots(level: pick.question.difficulty)
            }
            Text(pick.question.prompt)
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(pick.point.title)
                .font(.subheadline)
                .foregroundStyle(Palette.sub)
        }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                practising = pick
            } label: {
                Label("Answer", systemImage: "mic.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.paper)
                    .padding(.horizontal, 20)
                    .frame(height: 46)
                    .background(Palette.ink, in: Capsule())
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("Answer this question")
            .disabled(pick == nil)
            Spacer()
            CircleIconButton(systemImage: "shuffle", label: "Another question", style: .glass, size: 46) {
                shuffles += 1
                pick = next(excluding: pick?.id)
            }
            .symbolEffect(.bounce, value: shuffles)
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
            point.questions.map { Pick(point: point, question: $0) }.filter { $0.id != current }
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
