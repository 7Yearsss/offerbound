import SwiftUI
import OfferboundCore

extension MockInterview.Focus {
    var title: String {
        switch self {
        case .full: "Full loop"
        case .behavioral: "Behavioral"
        case .technical: "Technical"
        case .weakSpots: "Weak spots"
        case .projects: "My projects"
        }
    }

    var detail: String {
        switch self {
        case .full: "Like a real first round: an opener, your focus areas and one behavioral question."
        case .behavioral: "Stories about teamwork, conflict, failure and impact."
        case .technical: "Only technical questions from your track."
        case .weakSpots: "Topics you've struggled with first, then ones you haven't tried."
        case .projects: "Deep dives on the projects in your résumé."
        }
    }
}

extension MockInterview.Pressure {
    var title: String {
        switch self {
        case .supportive: "Supportive"
        case .standard: "Standard"
        case .demanding: "Demanding"
        }
    }

    var detail: String {
        switch self {
        case .supportive: "Follows up only when you miss most of it. Good for a first run."
        case .standard: "Like a real first round: a follow-up when you miss a key point."
        case .demanding: "Pushes on every answer and every claim you make."
        }
    }
}

/// Focus, length and pressure for the next mock interview. Changes apply at once and are remembered.
struct InterviewSetupSheet: View {
    @Binding var setup: MockInterview.Setup
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Interview setup")
                        .font(.title3.bold())
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Palette.paper)
                        .padding(.horizontal, 16)
                        .frame(height: 36)
                        .background(Palette.ink, in: Capsule())
                        .buttonStyle(PressStyle())
                }

                label("Focus").padding(.top, 22)
                FlowLayout(spacing: 8, lineSpacing: 8) {
                    ForEach(MockInterview.Focus.allCases, id: \.self) { focus in
                        let on = setup.focus == focus
                        Button {
                            Haptics.selection()
                            setup.focus = focus
                        } label: {
                            Text(focus.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(on ? Palette.paper : Palette.ink)
                                .padding(.horizontal, 14)
                                .frame(height: 38)
                                .background(on ? Palette.ink : Palette.mute, in: Capsule())
                        }
                        .buttonStyle(PressStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.top, 10)
                Text(setup.focus.detail)
                    .font(.footnote)
                    .foregroundStyle(Palette.sub)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)

                label("Length").padding(.top, 22)
                Picker("Length", selection: $setup.length) {
                    ForEach(MockInterview.Length.allCases, id: \.self) { Text("\($0.rawValue) min").tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.top, 10)
                Text("\(setup.length.questionCount) questions")
                    .font(.footnote)
                    .foregroundStyle(Palette.sub)
                    .padding(.top, 8)

                label("Pressure").padding(.top, 22)
                VStack(spacing: 8) {
                    ForEach(MockInterview.Pressure.allCases, id: \.self) { pressure in
                        PressureRow(pressure: pressure, selected: setup.pressure == pressure) {
                            Haptics.selection()
                            setup.pressure = pressure
                        }
                    }
                }
                .padding(.top, 10)
            }
            .padding(.horizontal, 20)
            .padding(.top, 24)
            .padding(.bottom, 20)
        }
        .scrollBounceBehavior(.basedOnSize)
        .motion(Motion.snappy, value: setup)
        .onChange(of: setup) { _, new in Preferences.mockSetup = new }
    }

    private func label(_ text: String) -> some View {
        Text(text.uppercased())
            .font(.caption.weight(.semibold))
            .tracking(0.4)
            .foregroundStyle(Palette.sub)
    }
}

private struct PressureRow: View {
    let pressure: MockInterview.Pressure
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(pressure.title)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(pressure == .demanding && selected ? Palette.coralText : Palette.ink)
                    Text(pressure.detail)
                        .font(.footnote)
                        .foregroundStyle(Palette.sub)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Circle()
                    .strokeBorder(selected ? Palette.ink : Palette.ring, lineWidth: selected ? 6 : 2)
                    .frame(width: 22, height: 22)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 60)
            .background(Palette.mute, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(selected ? Palette.ink : .clear, lineWidth: 1.5)
            }
            .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

#Preview {
    @Previewable @State var setup = MockInterview.Setup()
    InterviewSetupSheet(setup: $setup)
}
