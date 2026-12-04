import SwiftUI

/// The round microphone button next to the tab bar. Hands-free: tap once, then just talk (docs/09-ai-architecture.md §3).
/// Recording arrives in the voice prototype (docs/06-ios.md, I1).
struct QuickPracticeView: View {
    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(spacing: 20) {
                Spacer()
                Text("Quick practice")
                    .font(.title.bold())
                    .entrance(0)
                Text("One question, out loud, about two minutes.")
                    .font(.subheadline)
                    .foregroundStyle(Palette.sub)
                    .entrance(1)
                Image(systemName: "mic.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(Palette.paper)
                    .frame(width: 96, height: 96)
                    .background(Palette.ink, in: Circle())
                    .padding(.top, 12)
                    .entrance(2)
                    .accessibilityLabel("Start answering")
                Text("Tap once, then just talk. Pauses are fine.")
                    .font(.footnote)
                    .foregroundStyle(Palette.faint)
                    .entrance(3)
                Spacer()
                Spacer()
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 32)
            .multilineTextAlignment(.center)
        }
    }
}
