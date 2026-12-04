import SwiftUI
import OfferboundCore

struct Chip: View {
    enum Tone { case neutral, coral, green }
    let text: String
    var tone: Tone = .neutral

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 10)
            .frame(height: 26)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
    }

    private var foreground: Color {
        switch tone {
        case .neutral: Palette.ink2
        case .coral: Palette.coralText
        case .green: Palette.green
        }
    }

    private var background: Color {
        switch tone {
        case .neutral: Palette.chip
        case .coral: Palette.tint
        case .green: Palette.green.opacity(0.14)
        }
    }
}

/// "Backend · Mid ⌄": shows the active role; tapping opens the role switcher.
struct RolePill: View {
    let role: Role
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                // Full name when there's room; "Backend · Mid" next to a large title.
                ViewThatFits(in: .horizontal) {
                    Text("\(role.name) · \(role.level.title)")
                    Text("\(shortName) · \(role.level.title)")
                    Text(shortName)
                }
                .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Palette.sub)
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Palette.ink)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .glassCapsule()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Role: \(role.name), \(role.level.title). Switch role")
    }

    private var shortName: String {
        role.name.replacingOccurrences(of: " Engineer", with: "").replacingOccurrences(of: " Manager", with: "")
    }
}

struct AvatarButton: View {
    var action: () -> Void = {}

    var body: some View {
        Button(action: action) {
            Image(systemName: "person.fill")
                .font(.subheadline)
                .foregroundStyle(Palette.paper)
                .frame(width: 36, height: 36)
                .background(Palette.ink, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Account")
    }
}

/// Ring that fills to `value` on appear, with the target marked as a coral dot on the ring.
struct ReadinessRing: View {
    let value: Double
    let target: Double
    let label: Int
    var size: CGFloat = 112
    var lineWidth: CGFloat = 10
    @State private var progress: Double = 0
    @State private var showTarget = false

    var body: some View {
        ZStack {
            Circle().stroke(Palette.mute, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(Palette.ink, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Circle()
                .fill(Palette.coral)
                .frame(width: lineWidth, height: lineWidth)
                .scaleEffect(showTarget ? 1 : 0)
                .offset(targetOffset)
            VStack(spacing: 0) {
                Text("\(label)")
                    .font(.system(size: size * 0.3, weight: .bold))
                    .monospacedDigit()
                Text("ready")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.sub)
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.spring(duration: 1.2, bounce: 0.1).delay(0.2)) { progress = value }
            withAnimation(.spring(duration: 0.5, bounce: 0.5).delay(1.1)) { showTarget = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label) ready, target \(Int(target * 100))")
    }

    private var targetOffset: CGSize {
        let angle = (target * 360 - 90) * .pi / 180
        let r = size / 2
        return CGSize(width: cos(angle) * r, height: sin(angle) * r)
    }
}

/// Small progress ring used on the Path.
struct DomainRing: View {
    let percent: Int
    var weak: Bool = false
    @State private var progress: Double = 0

    var body: some View {
        ZStack {
            Circle().fill(Palette.paper)
            Circle().stroke(Palette.mute, lineWidth: 4)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(weak ? Palette.coral : Palette.ink, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(percent)").font(.caption.weight(.semibold)).monospacedDigit()
        }
        .frame(width: 46, height: 46)
        .onAppear { withAnimation(.spring(duration: 1, bounce: 0.1).delay(0.2)) { progress = Double(percent) / 100 } }
        .accessibilityHidden(true)
    }
}

/// Black play button with a soft pulse.
struct PlayOrb: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    var body: some View {
        ZStack {
            Circle()
                .stroke(Palette.ink.opacity(pulse ? 0 : 0.3), lineWidth: 8)
                .scaleEffect(pulse ? 1.35 : 1)
            Circle().fill(Palette.ink)
            Image(systemName: "play.fill")
                .font(.body)
                .foregroundStyle(Palette.paper)
        }
        .frame(width: 56, height: 56)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeOut(duration: 2.4).delay(1.2).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

struct SegmentBar: View {
    let done: Int
    let total: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<total, id: \.self) { i in
                Capsule()
                    .fill(i < done ? Palette.ink : Palette.mute)
                    .frame(width: 14, height: 4)
            }
        }
        .accessibilityHidden(true)
    }
}

struct EmptyRadio: View {
    var body: some View {
        Circle()
            .strokeBorder(Palette.ring, lineWidth: 1.5)
            .frame(width: 22, height: 22)
    }
}
