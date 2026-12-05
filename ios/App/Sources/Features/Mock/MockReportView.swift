import SwiftUI
import OfferboundCore

/// After the call: the score fills in, then strengths, gaps, delivery, and each question to look back at.
struct MockReportView: View {
    let report: MockInterview.Report
    let done: () -> Void
    @State private var shown = 0
    @State private var open: Int?
    @State private var retry: MockInterview.Slot?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .bottom) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    Text("Report")
                        .font(.display)
                        .foregroundStyle(Palette.ink)
                        .entrance(0)
                    scoreCard.entrance(1)
                    if !report.strengths.isEmpty {
                        section("Strong", systemImage: "checkmark.circle.fill", tint: Palette.green, items: report.strengths)
                            .entrance(2)
                    }
                    if !report.gaps.isEmpty {
                        section("Work on", systemImage: "arrow.up.right.circle.fill", tint: Palette.coral, items: report.gaps)
                            .entrance(3)
                    }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Questions").font(.title3.weight(.semibold)).foregroundStyle(Palette.ink)
                        // Keyed by position: the same question can come up twice in one session.
                        ForEach(Array(report.turns.enumerated()), id: \.offset) { index, turn in
                            TurnCard(number: index + 1, turn: turn, isOpen: Binding(
                                get: { open == index },
                                set: { open = $0 ? index : nil }
                            )) { retry = turn.slot }
                        }
                    }
                    .entrance(4)
                }
                .padding(.horizontal, 20)
                .padding(.top, 24)
                .padding(.bottom, 120)
            }
            .scrollIndicators(.hidden)
            PrimaryButton(title: "Done", action: done)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(alignment: .bottom) {
                    LinearGradient(colors: [Palette.paper.opacity(0), Palette.paper], startPoint: .top, endPoint: .center)
                        .frame(height: 120)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
        }
        .background(Palette.paper.ignoresSafeArea())
        .fullScreenCover(item: $retry) { slot in
            PracticeFlowView(point: slot.point, question: slot.question)
        }
        .task {
            if reduceMotion { shown = report.score; return }
            try? await Task.sleep(for: .milliseconds(350))
            withAnimation(Motion.fill) { shown = report.score }
            if report.score >= 70 { Haptics.success() }
        }
    }

    private var scoreCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 20) {
                ZStack {
                    Circle().stroke(Palette.mute, lineWidth: 12)
                    Circle()
                        .trim(from: 0, to: Double(shown) / 100)
                        .stroke(tint, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    RollingNumber(value: shown, font: .score(40))
                        .foregroundStyle(Palette.ink)
                }
                .frame(width: 120, height: 120)
                VStack(alignment: .leading, spacing: 6) {
                    Text(headline).font(.title2.weight(.bold)).foregroundStyle(Palette.ink)
                    Text("\(report.turns.count) questions · \(Duration.seconds(report.duration).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(Palette.sub)
                }
            }
            HStack(spacing: 8) {
                if let pace = report.pace { Pill(value: "\(pace)", label: "wpm", warn: pace > 190 || pace < 100) }
                Pill(value: "\(report.fillers)", label: report.fillers == 1 ? "filler" : "fillers", warn: report.fillers > report.turns.count * 3)
                let followUps = report.turns.filter { $0.followUp != nil }.count
                Pill(value: "\(followUps)", label: followUps == 1 ? "follow-up" : "follow-ups")
            }
        }
        .padding(20)
        .cardSurface(radius: 28)
        .accessibilityElement(children: .combine)
    }

    private var headline: String {
        switch report.score {
        case 80...: "Interview ready"
        case 60..<80: "Close"
        case 35..<60: "Getting there"
        default: "Early days"
        }
    }

    private var tint: Color {
        switch report.score {
        case 70...: Palette.green
        case 40..<70: Palette.ink
        default: Palette.coral
        }
    }

    private func section(_ title: String, systemImage: String, tint: Color, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: systemImage)
                .font(.headline)
                .foregroundStyle(tint)
            ForEach(items, id: \.self) { item in
                Text(item)
                    .font(.subheadline)
                    .foregroundStyle(Palette.ink2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface(radius: 22, sheen: false)
    }
}

private struct Pill: View {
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

private struct TurnCard: View {
    let number: Int
    let turn: MockInterview.Turn
    @Binding var isOpen: Bool
    let answerAgain: () -> Void
    @Environment(AppModel.self) private var model

    private var notes: [String: RubricNote] {
        let answer = [turn.answer, turn.followUpAnswer].joined(separator: ". ")
        let rubric = model.library.rubric(for: turn.slot.question, in: turn.slot.point)
        return rubric.reduce(into: [:]) { notes, item in
            let covered = turn.feedback.items.first { $0.id == item.id }?.covered ?? false
            if covered, let quote = Evidence.quote(for: item, in: answer) { notes[item.id] = .quote(quote) }
            if !covered, let example = Evidence.example(for: item, in: turn.slot.question.referenceAnswer) { notes[item.id] = .example(example) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Button {
                withAnimation(Motion.smooth) { isOpen.toggle() }
            } label: {
                HStack(alignment: .top, spacing: 12) {
                    MiniRing(value: turn.feedback.coverage)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(turn.slot.question.prompt)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(turn.slot.point.title).font(.caption).foregroundStyle(Palette.sub)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(Palette.faint)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressStyle())
            if isOpen {
                VStack(alignment: .leading, spacing: 12) {
                    block("You", turn.answer.isEmpty ? "—" : turn.answer)
                    if let followUp = turn.followUp {
                        block("Alex", followUp, tone: Palette.sub)
                        block("You", turn.followUpAnswer.isEmpty ? "—" : turn.followUpAnswer)
                    }
                    let notes = notes
                    ForEach(turn.feedback.items) { item in
                        RubricRow(item: item, note: notes[item.id])
                    }
                    block("Reference", turn.slot.question.referenceAnswer, tone: Palette.ink2)
                    Button(action: answerAgain) {
                        Label("Answer again", systemImage: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Palette.mute, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(16)
        .cardSurface(radius: 20, sheen: false)
        .sensoryFeedback(.selection, trigger: isOpen)
    }

    private func block(_ who: String, _ text: String, tone: Color = Palette.ink) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(who).font(.caption.weight(.bold)).foregroundStyle(Palette.faint)
            Text(text).font(.subheadline).foregroundStyle(tone).fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MiniRing: View {
    let value: Double

    var body: some View {
        ZStack {
            Circle().stroke(Palette.mute, lineWidth: 3.5)
            Circle()
                .trim(from: 0, to: value)
                .stroke(value >= 0.8 ? Palette.green : (value >= 0.5 ? Palette.ink : Palette.coral), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(Int((value * 100).rounded()))")
                .font(.system(size: 10, weight: .bold, design: .rounded))
                .foregroundStyle(Palette.ink)
        }
        .frame(width: 34, height: 34)
    }
}
