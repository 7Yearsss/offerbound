import SwiftUI
import OfferboundCore

/// Interview: the mock interview up front, one question to answer right now, and past interviews.
struct InterviewView: View {
    @Environment(AppModel.self) private var model
    @State private var showMock = false

    var body: some View {
        ZStack {
            AmbientBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Interview")
                        .font(.largeTitle.bold())
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 4)
                        .padding(.top, 8)
                        .entrance(0)
                    MockHero(lastScore: model.mocks.first?.score, count: model.mocks.count) { showMock = true }
                        .entrance(1)
                    Text("Quick question")
                        .font(.headline)
                        .foregroundStyle(Palette.ink)
                        .padding(.horizontal, 6)
                        .padding(.top, 10)
                        .entrance(2)
                    QuickQuestionCard().entrance(3)
                    if !model.mocks.isEmpty {
                        MockHistory(sessions: model.mocks)
                            .padding(.top, 10)
                            .entrance(4)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
        }
        .fullScreenCover(isPresented: $showMock) { MockRoomView() }
    }
}

/// The way into a mock interview: the interviewer's light, idling, over the room's dark gradient.
private struct MockHero: View {
    let lastScore: Int?
    let count: Int
    let start: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            InterviewerOrb(speaking: false, listening: false, level: 0)
                .frame(width: 150, height: 150)
                .padding(.top, 28)
                .accessibilityHidden(true)
            Text("Alex")
                .font(.title2.weight(.semibold))
                .padding(.top, 14)
            HStack(spacing: 6) {
                Text("10–25 min")
                if let lastScore {
                    Text("·")
                    Text("Last \(lastScore)").monospacedDigit()
                }
            }
            .font(.subheadline)
            .foregroundStyle(Color(white: 0.65))
            .padding(.top, 2)
            Button(action: start) {
                Label("Start mock interview", systemImage: "phone.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .frame(height: 54)
                    .glassCapsule()
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("start-mock")
            .padding(.horizontal, 18)
            .padding(.top, 22)
            .padding(.bottom, 18)
        }
        .frame(maxWidth: .infinity)
        .foregroundStyle(Color(white: 0.96))
        .background {
            ZStack {
                Palette.mockBackground
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.27, green: 0.38, blue: 0.55).opacity(0.75), .clear],
                                         center: .center, startRadius: 0, endRadius: 180))
                    .frame(width: 360, height: 360)
                    .offset(x: -150, y: -140)
                Circle()
                    .fill(RadialGradient(colors: [Color(red: 0.91, green: 0.33, blue: 0.23).opacity(0.4), .clear],
                                         center: .center, startRadius: 0, endRadius: 150))
                    .frame(width: 300, height: 300)
                    .offset(x: 160, y: 130)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 30, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 0.75))
        .environment(\.colorScheme, .dark)
    }
}
