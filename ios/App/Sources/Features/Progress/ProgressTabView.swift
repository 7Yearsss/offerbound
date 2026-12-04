import SwiftUI

/// Placeholder until scoring exists: the Progress tab fills in after the first practice.
struct ProgressTabView: View {
    var body: some View {
        ZStack {
            AmbientBackground()
            VStack(alignment: .leading, spacing: 16) {
                Text("Progress")
                    .font(.largeTitle.bold())
                    .padding(.top, 8)
                    .entrance(0)
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "chart.line.uptrend.xyaxis")
                        .font(.title2)
                    Text("Your trend shows up here")
                        .font(.headline)
                    Text("After your first scored answer.")
                        .font(.subheadline)
                        .foregroundStyle(Palette.sub)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .cardSurface(radius: 26)
                .entrance(1)
                Spacer()
            }
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 20)
        }
    }
}
