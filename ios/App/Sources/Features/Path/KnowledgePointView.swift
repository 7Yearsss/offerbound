import SwiftUI
import OfferboundCore

/// One knowledge point: the card to read, then its questions to practise.
struct KnowledgePointView: View {
    let point: ContentBundle.Point
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var practising: ContentBundle.Question?
    @State private var showMistakes = false

    var body: some View {
        ZStack(alignment: .bottom) {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    header.entrance(0)
                    Text(point.card.summary)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .entrance(1)
                    keyPoints.entrance(2)
                    if let example = point.card.example { exampleCard(example).entrance(3) }
                    if !point.commonMistakes.isEmpty { mistakes.entrance(4) }
                    questions.entrance(5)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)

            if let next = nextQuestion {
                PrimaryButton(title: best.isEmpty ? "Practice" : "Continue", systemImage: "mic.fill") { practising = next }
                    .padding(.horizontal, 20)
                    .padding(.bottom, 12)
                    .background(alignment: .bottom) {
                        LinearGradient(colors: [Palette.paper.opacity(0), Palette.paper], startPoint: .top, endPoint: .center)
                            .frame(height: 120)
                            .ignoresSafeArea()
                            .allowsHitTesting(false)
                    }
            }
        }
        .toolbarVisibility(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .fullScreenCover(item: $practising) { question in
            PracticeFlowView(point: point, question: question)
        }
    }

    private var best: [String: Double] { model.log.bestCoverage(byQuestionIn: point.id) }

    private var nextQuestion: ContentBundle.Question? { model.nextQuestion(in: point) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Chip(text: point.levels.map(\.title).joined(separator: " · "))
                if point.importance == 3 { Chip(text: "Asked often", tone: .coral) }
            }
            Text(point.title)
                .font(.display)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var keyPoints: some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(point.card.keyPoints.enumerated()), id: \.offset) { index, text in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.footnote.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.sub)
                        .frame(width: 18, alignment: .trailing)
                    Text(text)
                        .font(.body)
                        .foregroundStyle(Palette.ink2)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(18)
        .cardSurface(radius: 22)
    }

    private func exampleCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "lightbulb.fill")
                .foregroundStyle(Palette.coral)
                .accessibilityHidden(true)
            Text(text)
                .font(.callout)
                .foregroundStyle(Palette.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Palette.tint, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    private var mistakes: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(Motion.smooth) { showMistakes.toggle() }
            } label: {
                HStack {
                    Label("Common mistakes", systemImage: "exclamationmark.triangle")
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Text("\(point.commonMistakes.count)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.sub)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Palette.faint)
                        .rotationEffect(.degrees(showMistakes ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            if showMistakes {
                ForEach(point.commonMistakes, id: \.self) { mistake in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "xmark")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Palette.coral)
                        Text(mistake)
                            .font(.subheadline)
                            .foregroundStyle(Palette.ink2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
        .padding(18)
        .cardSurface(radius: 22, sheen: false)
        .sensoryFeedback(.selection, trigger: showMistakes)
    }

    private var questions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Questions")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Palette.ink)
            ForEach(point.questions) { question in
                Button { practising = question } label: {
                    HStack(alignment: .top, spacing: 14) {
                        DifficultyDots(level: question.difficulty)
                            .padding(.top, 6)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(question.prompt)
                                .font(.body.weight(.medium))
                                .foregroundStyle(Palette.ink)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(Duration.seconds(question.timeSec).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                                .font(.footnote)
                                .foregroundStyle(Palette.sub)
                        }
                        Spacer(minLength: 0)
                        QuestionBadge(best: best[question.id])
                            .padding(.top, 2)
                    }
                    .padding(16)
                    .cardSurface(radius: 20, sheen: false)
                }
                .buttonStyle(PressStyle())
            }
        }
    }
}

/// One to three filled dots.
/// Best coverage so far as a small ring, a check once it's strong, or a mic when not tried.
private struct QuestionBadge: View {
    let best: Double?

    var body: some View {
        Group {
            if let best, best >= 0.8 {
                Image(systemName: "checkmark.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Palette.green)
                    .transition(.scale.combined(with: .opacity))
            } else if let best {
                ZStack {
                    Circle().stroke(Palette.mute, lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: best)
                        .stroke(Palette.coral, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 20, height: 20)
            } else {
                Image(systemName: "mic.fill")
                    .font(.footnote)
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 2)
            }
        }
        .accessibilityLabel(best.map { "Best \(Int($0 * 100)) percent" } ?? "Not tried")
    }
}

struct DifficultyDots: View {
    let level: Int

    var body: some View {
        // Ascending bars, like signal strength: reads as "how hard", never as a "more" menu.
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...3, id: \.self) { i in
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(i <= level ? Palette.ink : Palette.mute)
                    .frame(width: 4, height: 4 + CGFloat(i) * 3)
            }
        }
        .frame(height: 13, alignment: .bottom)
        .accessibilityElement()
        .accessibilityLabel(["Easy", "Medium", "Hard"][max(0, min(2, level - 1))])
    }
}
