import SwiftUI
import OfferboundCore

/// What the answer covered: a ring that fills, delivery stats, then each rubric point appearing in turn.
struct FeedbackView: View {
    let question: ContentBundle.Question
    let answer: String
    let feedback: OfflineFeedback
    var rubric: [ContentBundle.RubricItem] = []
    @State private var shownPercent = 0
    @State private var revealed = 0
    @State private var showReference = false
    @State private var showAnswer = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var percent: Int { Int((feedback.coverage * 100).rounded()) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            header
            stats
            VStack(spacing: 10) {
                ForEach(Array(feedback.items.enumerated()), id: \.element.id) { index, item in
                    RubricRow(item: item, note: note(for: item))
                        .opacity(index < revealed ? 1 : 0)
                        .offset(y: index < revealed || reduceMotion ? 0 : 12)
                }
            }
            Disclosure(title: "Reference answer", systemImage: "text.quote", isOpen: $showReference) {
                Text(question.referenceAnswer)
                    .font(.body)
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Disclosure(title: "Your answer", systemImage: "waveform", isOpen: $showAnswer) {
                Text(answer)
                    .font(.body)
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await play() }
    }

    private var header: some View {
        HStack(spacing: 20) {
            ZStack {
                Circle().stroke(Palette.mute, lineWidth: 10)
                Circle()
                    .trim(from: 0, to: Double(shownPercent) / 100)
                    .stroke(tint, style: StrokeStyle(lineWidth: 10, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                RollingNumber(value: shownPercent, font: .score(34))
                    .foregroundStyle(Palette.ink)
            }
            .frame(width: 104, height: 104)
            VStack(alignment: .leading, spacing: 6) {
                Text(headline)
                    .font(.title2.weight(.bold))
                    .foregroundStyle(Palette.ink)
                Text("\(feedback.items.filter(\.covered).count) of \(feedback.items.count) points")
                    .font(.subheadline)
                    .foregroundStyle(Palette.sub)
                    .monospacedDigit()
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(headline). Covered \(feedback.items.filter(\.covered).count) of \(feedback.items.count) points.")
    }

    /// For a covered point, the words that earned it; for a missed one, how the reference makes it.
    private func note(for item: OfflineFeedback.Item) -> RubricNote? {
        guard let rubricItem = rubric.first(where: { $0.id == item.id }) else { return nil }
        if item.covered {
            return Evidence.quote(for: rubricItem, in: answer).map { .quote($0) }
        }
        return Evidence.example(for: rubricItem, in: question.referenceAnswer).map { .example($0) }
    }

    private var headline: String {
        if !feedback.missedCore.isEmpty { return "Missing a key point" }
        if feedback.coverage >= 0.8 { return "Strong answer" }
        return "Good start"
    }

    private var tint: Color {
        if !feedback.missedCore.isEmpty { return Palette.coral }
        return feedback.coverage >= 0.8 ? Palette.green : Palette.ink
    }

    private var stats: some View {
        HStack(spacing: 8) {
            StatPill(value: "\(feedback.wordCount)", label: "words")
            if let pace = feedback.pace { StatPill(value: "\(pace)", label: "wpm", warn: pace > 190 || pace < 100) }
            StatPill(value: "\(feedback.fillerCount)", label: feedback.fillerCount == 1 ? "filler" : "fillers", warn: feedback.fillerCount > 4)
        }
    }

    private func play() async {
        if reduceMotion {
            shownPercent = percent
            revealed = feedback.items.count
            return
        }
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(Motion.fill) { shownPercent = percent }
        try? await Task.sleep(for: .milliseconds(500))
        for i in feedback.items.indices {
            withAnimation(Motion.bouncy) { revealed = i + 1 }
            if feedback.items[i].covered { Haptics.selection() }
            try? await Task.sleep(for: .milliseconds(110))
        }
    }
}

enum RubricNote: Hashable {
    case quote(String)
    case example(String)
}

struct RubricRow: View {
    let item: OfflineFeedback.Item
    var note: RubricNote?

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: item.covered ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3)
                .foregroundStyle(item.covered ? Palette.green : (item.core ? Palette.coral : Palette.ring))
                .symbolEffect(.bounce, value: item.covered)
            VStack(alignment: .leading, spacing: 6) {
                Text(item.text)
                    .font(.subheadline.weight(item.covered ? .regular : .medium))
                    .foregroundStyle(item.covered ? Palette.ink2 : Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                switch note {
                case .quote(let text):
                    Text("“\(text)”")
                        .font(.footnote)
                        .italic()
                        .foregroundStyle(Palette.sub)
                        .lineLimit(3)
                case .example(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "arrow.turn.down.right")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Palette.coral)
                        Text(text)
                            .font(.footnote)
                            .foregroundStyle(Palette.ink2)
                            .lineLimit(4)
                    }
                    .padding(10)
                    .background(Palette.tint, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                case nil:
                    EmptyView()
                }
                if item.core && !item.covered { Chip(text: "Key point", tone: .coral) }
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 18, sheen: false)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(item.covered ? "Covered" : "Missed")\(item.core ? ", key point" : ""): \(item.text)")
    }
}

private struct StatPill: View {
    let value: String
    let label: String
    var warn = false

    var body: some View {
        HStack(spacing: 4) {
            Text(value).font(.subheadline.weight(.bold)).monospacedDigit()
            Text(label).font(.subheadline)
        }
        .foregroundStyle(warn ? Palette.coralText : Palette.ink)
        .padding(.horizontal, 12)
        .frame(height: 32)
        .background(warn ? Palette.tint : Palette.chip, in: Capsule())
    }
}

/// A card that opens in place.
struct Disclosure<Content: View>: View {
    let title: String
    let systemImage: String
    @Binding var isOpen: Bool
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button {
                withAnimation(Motion.smooth) { isOpen.toggle() }
            } label: {
                HStack {
                    Label(title, systemImage: systemImage)
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Palette.faint)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            if isOpen {
                content.transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(18)
        .cardSurface(radius: 22, sheen: false)
        .sensoryFeedback(.selection, trigger: isOpen)
    }
}
