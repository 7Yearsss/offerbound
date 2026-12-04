import SwiftUI

// MARK: - Buttons

/// Full-width capsule for the one main action on a screen.
struct PrimaryButton: View {
    enum Style { case ink, coral, quiet }

    let title: String
    var systemImage: String?
    var style: Style = .ink
    var isLoading = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            ZStack {
                HStack(spacing: 10) {
                    if let systemImage { Image(systemName: systemImage).font(.body.weight(.semibold)) }
                    Text(title)
                }
                .opacity(isLoading ? 0 : 1)
                if isLoading { ProgressView().tint(foreground) }
            }
            .font(.body.weight(.semibold))
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: 56)
            .background(background, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(PressStyle())
        .disabled(isLoading)
        .motion(Motion.snappy, value: isLoading)
    }

    private var foreground: Color {
        switch style {
        case .ink: Palette.paper
        case .coral: .white
        case .quiet: Palette.ink
        }
    }

    private var background: Color {
        switch style {
        case .ink: Palette.ink
        case .coral: Palette.coral
        case .quiet: Palette.mute
        }
    }
}

/// Round icon button: glass for floating controls, muted fill inside content.
struct CircleIconButton: View {
    enum Style { case glass, mute, ink }

    let systemImage: String
    let label: String
    var style: Style = .mute
    var size: CGFloat = 56
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: size * 0.36, weight: .semibold))
                .foregroundStyle(style == .ink ? Palette.paper : Palette.ink)
                .contentTransition(.symbolEffect(.replace))
                .frame(width: size, height: size)
                .modifier(CircleBackground(style: style))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct CircleBackground: ViewModifier {
    let style: CircleIconButton.Style

    func body(content: Content) -> some View {
        switch style {
        case .glass: content.glassCircle()
        case .mute: content.background(Palette.mute, in: Circle())
        case .ink: content.background(Palette.ink, in: Circle())
        }
    }
}

// MARK: - Progress

/// Thin capsule bar that springs to its value.
struct ProgressBar: View {
    let value: Double
    var tint: Color = Palette.ink
    var height: CGFloat = 6
    @State private var shown: Double = 0

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Palette.mute)
                Capsule().fill(tint).frame(width: shown > 0 ? max(height, geo.size.width * shown) : 0)
            }
        }
        .frame(height: height)
        .onAppear { withAnimation(Motion.fill.delay(0.15)) { shown = clamped } }
        .onChange(of: value) { withAnimation(Motion.smooth) { shown = clamped } }
        .accessibilityElement()
        .accessibilityValue(Text("\(Int(clamped * 100)) percent"))
    }

    private var clamped: Double { min(max(value, 0), 1) }
}

/// A number that rolls between values instead of jumping.
struct RollingNumber: View {
    let value: Int
    var font: Font = .score(44)

    var body: some View {
        Text("\(value)")
            .font(font)
            .monospacedDigit()
            .contentTransition(.numericText(value: Double(value)))
            .motion(Motion.bouncy, value: value)
    }
}

// MARK: - Loading

/// Grey placeholder blocks with a soft shimmer, shown while content loads.
struct SkeletonModifier: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        if active {
            content
                .redacted(reason: .placeholder)
                .overlay {
                    if !reduceMotion {
                        GeometryReader { geo in
                            LinearGradient(colors: [.clear, Palette.paper.opacity(0.6), .clear], startPoint: .leading, endPoint: .trailing)
                                .frame(width: geo.size.width * 0.6)
                                .offset(x: phase * geo.size.width * 1.6)
                        }
                        .mask(content.redacted(reason: .placeholder))
                        .onAppear {
                            withAnimation(.linear(duration: 1.3).repeatForever(autoreverses: false)) { phase = 1 }
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityLabel("Loading")
        } else {
            content
        }
    }
}

extension View {
    func skeleton(_ active: Bool) -> some View { modifier(SkeletonModifier(active: active)) }
}

// MARK: - Voice

/// Live level bars. `level` is 0...1 from the microphone; the bars breathe slowly while the speaker pauses,
/// so silence reads as "still listening" rather than "stopped".
struct Waveform: View {
    var level: Double
    var color: Color = .white
    var bars = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3) {
                ForEach(0..<bars, id: \.self) { i in
                    Capsule()
                        .fill(color)
                        .frame(width: 3, height: 20 * height(bar: i, time: t))
                }
            }
            .frame(height: 20)
        }
        .accessibilityHidden(true)
    }

    private func height(bar i: Int, time t: Double) -> CGFloat {
        let breathing = 0.22 + 0.08 * sin(t * 2 + Double(i) * 0.9)
        let speech = level * (0.55 + 0.45 * abs(sin(t * 9 + Double(i) * 1.7)))
        return CGFloat(min(1, max(breathing, speech)))
    }
}

/// Hands-free answering bar: mute, live level with elapsed time, and Done to end the turn early.
struct ListeningBar: View {
    let level: Double
    let elapsed: TimeInterval
    @Binding var isMuted: Bool
    let onDone: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            CircleIconButton(systemImage: isMuted ? "mic.slash.fill" : "mic.fill", label: isMuted ? "Unmute" : "Mute", isOn: isMuted) {
                isMuted.toggle()
            }
            HStack(spacing: 12) {
                Waveform(level: isMuted ? 0 : level)
                Text(isMuted ? "Muted" : "Listening")
                    .font(.body.weight(.semibold))
                    .contentTransition(.opacity)
                Spacer(minLength: 0)
                Text(Duration.seconds(elapsed).formatted(.time(pattern: .minuteSecond)))
                    .font(.body.weight(.semibold))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .frame(height: 56)
            .background(isMuted ? Palette.sub : Palette.coral, in: Capsule())
            .motion(Motion.snappy, value: isMuted)
            .accessibilityElement(children: .combine)
            CircleIconButton(systemImage: "checkmark", label: "Done", style: .ink, action: onDone)
        }
    }
}
