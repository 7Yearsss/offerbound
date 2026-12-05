import SwiftUI
import OfferboundCore

/// The latest mock interview: its score and a hiring-style verdict, the first thing to work on, and a way to
/// practise exactly that question or read the whole report.
struct LastInterviewCard: View {
    let session: MockSession
    let previous: MockSession?
    @Environment(AppModel.self) private var model
    @State private var opened: Opened?
    @State private var practising: MockInterview.Slot?

    var body: some View {
        let report = session.report(in: model.library)
        let first = session.gaps.first
        let missed = first.flatMap { gap in
            report?.turns.first { $0.feedback.missedCore.contains { $0.text == gap } }?.slot
        }.flatMap { $0.point.id == PersonalQuestion.pointID ? nil : $0 }

        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("Last interview").font(.headline).foregroundStyle(Palette.ink)
                Spacer()
                Text(session.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                    .font(.footnote)
                    .foregroundStyle(Palette.sub)
            }
            HStack(spacing: 12) {
                Text("\(session.score)")
                    .font(.score(40))
                    .foregroundStyle(Palette.ink)
                VStack(alignment: .leading, spacing: 4) {
                    Chip(text: Verdict(score: session.score).title, tone: Verdict(score: session.score).tone)
                    if let previous, previous.score != session.score {
                        let change = session.score - previous.score
                        Text("\(change > 0 ? "↑" : "↓") \(abs(change)) from the one before")
                            .font(.caption)
                            .foregroundStyle(Palette.sub)
                    }
                }
            }
            .padding(.top, 8)

            if let first {
                VStack(alignment: .leading, spacing: 4) {
                    Text("WORK ON FIRST")
                        .font(.caption.weight(.semibold))
                        .tracking(0.4)
                        .foregroundStyle(Palette.sub)
                    Text(first)
                        .font(.subheadline)
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if session.gaps.count > 1 {
                        Text("+ \(session.gaps.count - 1) more in the report")
                            .font(.footnote)
                            .foregroundStyle(Palette.sub)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Palette.mute, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.top, 12)
            }

            HStack(spacing: 10) {
                if let missed {
                    Button {
                        Haptics.tap()
                        practising = missed
                    } label: {
                        Text("Practise this")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.paper)
                            .frame(maxWidth: .infinity)
                            .frame(height: 44)
                            .background(Palette.ink, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                }
                if let report {
                    Button {
                        opened = Opened(id: session.id, report: report)
                    } label: {
                        Text("Report")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Palette.ink)
                            .padding(.horizontal, 18)
                            .frame(maxWidth: missed == nil ? .infinity : nil)
                            .frame(height: 44)
                            .background(Palette.mute, in: Capsule())
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("past-mock")
                }
            }
            .padding(.top, 12)
        }
        .padding(18)
        .cardSurface(radius: 22, sheen: false)
        .fullScreenCover(item: $opened) { opened in
            MockReportView(report: opened.report) { self.opened = nil }
        }
        .fullScreenCover(item: $practising) { slot in
            PracticeFlowView(point: slot.point, question: slot.question)
        }
    }
}

private struct Opened: Identifiable {
    let id: UUID
    let report: MockInterview.Report
}

/// A hiring manager's read of a score, in the words interviewers use.
struct Verdict {
    let score: Int

    var title: String {
        switch score {
        case 80...: "Hire"
        case 65..<80: "Lean hire"
        case 50..<65: "Lean no"
        default: "Not yet"
        }
    }

    var tone: Chip.Tone {
        switch score {
        case 80...: .green
        case 65..<80: .neutral
        default: .coral
        }
    }
}
