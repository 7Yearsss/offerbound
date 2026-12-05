import SwiftUI
import OfferboundCore

/// Small status mark beside the score: sparkles that shimmer while the AI grades, settle when it's done.
struct AIBadge: View {
    let status: AIGrading.Status

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "sparkles")
                .symbolEffect(.variableColor.iterative.reversing, isActive: status == .grading || status == .coaching)
            Text("AI")
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(status == .failed ? Palette.faint : Palette.coralText)
        .padding(.horizontal, 8)
        .frame(height: 22)
        .background(status == .failed ? Palette.chip : Palette.tint, in: Capsule())
        .opacity(status == .failed ? 0.6 : 1)
        .accessibilityLabel(status == .grading ? "AI grading" : "AI graded")
    }
}

/// What the AI adds under the grades: a stronger version written as it streams, then three tips; or, when today's
/// free reviews are used, when they come back.
struct AILayer: View {
    let ai: AIGrading

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if case .quotaUsed(let resetsAt) = ai.status {
                QuotaCard(resetsAt: resetsAt)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !ai.feedback.rewrite.isEmpty {
                RewriteCard(text: ai.feedback.rewrite, writing: ai.status == .coaching && ai.feedback.tips.isEmpty)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            if !ai.feedback.tips.isEmpty {
                TipsCard(tips: ai.feedback.tips)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.smooth, value: ai.feedback.rewrite.isEmpty)
        .animation(Motion.smooth, value: ai.feedback.tips)
        .animation(Motion.smooth, value: ai.status)
    }
}

private struct RewriteCard: View {
    let text: String
    let writing: Bool
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Stronger version", systemImage: "wand.and.sparkles")
                    .font(.headline)
                    .foregroundStyle(Palette.ink)
                Spacer()
                if !writing {
                    Button {
                        UIPasteboard.general.string = text.trimmingCharacters(in: .whitespacesAndNewlines)
                        copied.toggle()
                    } label: {
                        Image(systemName: "doc.on.doc")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.sub)
                            .frame(width: 32, height: 32)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityLabel("Copy")
                    .sensoryFeedback(.success, trigger: copied)
                    .transition(.opacity)
                }
            }
            styled
                .font(.body)
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeOut(duration: 0.18), value: text)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 22, sheen: true)
        .animation(Motion.smooth, value: writing)
    }

    /// Placeholders the candidate fills in from their own experience stand out in coral; a caret trails while writing.
    private var styled: Text {
        var result = Text("")
        for part in AIFeedback.segments(of: text) {
            result = result + (part.placeholder
                ? Text(part.text).foregroundStyle(Palette.coralText).fontWeight(.semibold)
                : Text(part.text).foregroundStyle(Palette.ink2))
        }
        return writing ? result + Text(" ▍").foregroundStyle(Palette.coral) : result
    }
}

private struct TipsCard: View {
    let tips: [AIFeedback.Tip]
    @State private var shown = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Label("Next time", systemImage: "arrow.uturn.forward")
                .font(.headline)
                .foregroundStyle(Palette.ink)
            ForEach(Array(tips.enumerated()), id: \.element.id) { index, tip in
                HStack(alignment: .top, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.footnote.weight(.bold))
                        .monospacedDigit()
                        .foregroundStyle(Palette.paper)
                        .frame(width: 22, height: 22)
                        .background(Palette.ink, in: Circle())
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tip.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                        Text(tip.detail)
                            .font(.footnote)
                            .foregroundStyle(Palette.sub)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .opacity(index < shown ? 1 : 0)
                .offset(y: index < shown ? 0 : 8)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 22, sheen: false)
        .task {
            for i in tips.indices {
                withAnimation(Motion.bouncy) { shown = i + 1 }
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }
}

private struct QuotaCard: View {
    let resetsAt: Date?

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "sparkles")
                .font(.title2)
                .foregroundStyle(Palette.coral)
                .frame(width: 44, height: 44)
                .background(Palette.tint, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text("Today's AI reviews are used")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Palette.ink)
                if let resetsAt {
                    Text("Back \(resetsAt, format: .relative(presentation: .named))")
                        .font(.footnote)
                        .foregroundStyle(Palette.sub)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .cardSurface(radius: 22, sheen: false)
    }
}
