import SwiftUI

/// The paper colour with two slowly drifting lights. Glass and cards sit on top; text never sits on the lights directly.
struct AmbientBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var drift = false

    var body: some View {
        // The lights live in an overlay so their fixed size never widens the screen they sit behind.
        Palette.paper.overlay {
            Circle()
                .fill(RadialGradient(colors: [Palette.glowCoral, .clear], center: .center, startRadius: 0, endRadius: 230))
                .frame(width: 460, height: 460)
                .offset(x: drift ? 210 : 170, y: drift ? -300 : -340)
            Circle()
                .fill(RadialGradient(colors: [Palette.glowBlue, .clear], center: .center, startRadius: 0, endRadius: 240))
                .frame(width: 480, height: 480)
                .offset(x: drift ? -180 : -230, y: drift ? -40 : -110)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 16).repeatForever(autoreverses: true)) { drift = true }
        }
    }
}

/// Content cards: frosted material, a bright top edge and a fine outline. Real Liquid Glass is kept for controls
/// (tab bar, role pill, buttons), as Apple recommends; cards use material so long text stays legible.
struct CardSurface: ViewModifier {
    var radius: CGFloat
    var sheen: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        content
            .background {
                shape.fill(.ultraThinMaterial)
                    .overlay(shape.fill(LinearGradient(
                        colors: [.white.opacity(dark ? 0.10 : 0.50), .white.opacity(dark ? 0.02 : 0.15)],
                        startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .overlay(shape.strokeBorder(LinearGradient(
                        colors: [.white.opacity(dark ? 0.28 : 0.95), .white.opacity(dark ? 0.04 : 0.30)],
                        startPoint: .top, endPoint: .bottom), lineWidth: 0.75))
                    .shadow(color: .black.opacity(dark ? 0.45 : 0.08), radius: 20, y: 10)
            }
            .modifier(Sheen(radius: radius, enabled: sheen))
    }
}

/// A light sweep across a card once, when it first appears.
struct Sheen: ViewModifier {
    var radius: CGFloat
    var enabled: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var position: CGFloat = -1

    func body(content: Content) -> some View {
        content.overlay {
            if enabled && !reduceMotion {
                GeometryReader { geo in
                    LinearGradient(colors: [.clear, .white.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: geo.size.width * 0.5)
                        .offset(x: position * geo.size.width * 1.4)
                        .opacity(position > 0.9 ? 0 : 1)
                }
                .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
                .blendMode(.softLight)
                .allowsHitTesting(false)
                .onAppear {
                    withAnimation(.easeInOut(duration: 1.5).delay(0.5)) { position = 1 }
                }
            }
        }
    }
}

extension View {
    func cardSurface(radius: CGFloat = 26, sheen: Bool = true) -> some View {
        modifier(CardSurface(radius: radius, sheen: sheen))
    }

    /// Liquid Glass capsule on iOS 26, frosted material before that.
    @ViewBuilder
    func glassCapsule(interactive: Bool = true) -> some View {
        if #available(iOS 26, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: Capsule())
        } else {
            background(.ultraThinMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
        }
    }

    /// Liquid Glass circle on iOS 26, frosted material before that.
    @ViewBuilder
    func glassCircle() -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(), in: Circle())
        } else {
            background(.ultraThinMaterial, in: Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.5))
        }
    }

    /// Fades and lifts a block in, one after another by index.
    func entrance(_ index: Int) -> some View {
        modifier(Entrance(index: index))
    }
}

struct Entrance: ViewModifier {
    let index: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 10)
            .onAppear {
                withAnimation(.spring(duration: 0.6, bounce: 0.15).delay(Double(index) * 0.06)) { shown = true }
            }
    }
}

/// Slight shrink while pressed.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}
