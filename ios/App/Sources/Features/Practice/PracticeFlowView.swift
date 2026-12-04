import SwiftUI
import OfferboundCore

/// Single-question practice. The question screen for now; hands-free answering, transcript and feedback follow (C3).
struct PracticeFlowView: View {
    let point: ContentBundle.Point
    let question: ContentBundle.Question
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack(alignment: .bottom) {
            AmbientBackground()
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    CircleIconButton(systemImage: "xmark", label: "Close", size: 40) { dismiss() }
                    Spacer()
                }
                HStack(spacing: 6) {
                    Chip(text: point.title)
                    Chip(text: Duration.seconds(question.timeSec).formatted(.units(allowed: [.minutes, .seconds], width: .abbreviated)))
                }
                .entrance(0)
                Text(question.prompt)
                    .font(.question)
                    .foregroundStyle(Palette.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .entrance(1)
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            PrimaryButton(title: "Start answering", systemImage: "mic.fill") {}
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
    }
}
