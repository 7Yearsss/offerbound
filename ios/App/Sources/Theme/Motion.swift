import SwiftUI
import UIKit

/// One set of springs for the whole app, so every transition feels related.
/// Durations follow Apple's own system springs: quick for feedback, longer for things that travel.
enum Motion {
    /// Buttons, toggles, selection: fast and settled.
    static let snappy = Animation.spring(duration: 0.3, bounce: 0.15)
    /// Layout changes, sheets of content moving into place.
    static let smooth = Animation.spring(duration: 0.5, bounce: 0)
    /// Moments of reward: a score landing, a checkmark.
    static let bouncy = Animation.spring(duration: 0.55, bounce: 0.35)
    /// Rings and progress filling up.
    static let fill = Animation.spring(duration: 1.1, bounce: 0.08)
}

extension View {
    /// Runs `animation` unless Reduce Motion is on, in which case the change happens with a short fade.
    func motion<V: Equatable>(_ animation: Animation, value: V) -> some View {
        modifier(ReducibleAnimation(animation: animation, value: value))
    }
}

private struct ReducibleAnimation<V: Equatable>: ViewModifier {
    let animation: Animation
    let value: V
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.animation(reduceMotion ? .easeInOut(duration: 0.2) : animation, value: value)
    }
}

/// Haptics for moments that aren't tied to a single view's state (a turn ending, a score arriving).
/// For state-driven feedback prefer `.sensoryFeedback`.
@MainActor
enum Haptics {
    static func tap() { guard Preferences.haptics else { return }; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { guard Preferences.haptics else { return }; UIImpactFeedbackGenerator(style: .soft).impactOccurred(intensity: 0.7) }
    static func selection() { guard Preferences.haptics else { return }; UISelectionFeedbackGenerator().selectionChanged() }
    static func success() { guard Preferences.haptics else { return }; UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func warning() { guard Preferences.haptics else { return }; UINotificationFeedbackGenerator().notificationOccurred(.warning) }
}

/// Type scale. System fonts so Dynamic Type works everywhere; rounded digits for numbers people watch change.
extension Font {
    static let display = Font.system(.largeTitle, design: .default, weight: .bold)
    static let question = Font.system(.title2, design: .default, weight: .semibold)
    static func score(_ size: CGFloat) -> Font { .system(size: size, weight: .bold, design: .rounded) }
}
