import SwiftUI

/// Where data goes, in the style of the App Store's privacy labels: one fact per row.
struct PrivacyView: View {
    var body: some View {
        Form {
            Section {
                row("Answers and interviews", "On this iPhone", systemImage: "iphone")
                row("Voice", "Never saved", systemImage: "waveform")
                row("Speech to text", "On device when supported", systemImage: "text.bubble")
                row("Account", "None needed", systemImage: "person.crop.circle.badge.xmark")
                row("Tracking and ads", "None", systemImage: "eye.slash")
                row("Analytics", "None", systemImage: "chart.bar.xaxis")
            }
            Section {
                row("Delete", "Settings › Delete all data", systemImage: "trash")
                row("Export", "Settings › Export answers", systemImage: "square.and.arrow.up")
            }
        }
        .scrollContentBackground(.hidden)
        .background(Palette.paper)
        .navigationTitle("Privacy")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, _ value: String, systemImage: String) -> some View {
        LabeledContent {
            Text(value).multilineTextAlignment(.trailing)
        } label: {
            Label(title, systemImage: systemImage)
        }
    }
}
