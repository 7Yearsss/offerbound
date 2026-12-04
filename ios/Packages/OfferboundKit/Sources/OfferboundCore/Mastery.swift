import Foundation

/// How one practice result moves a knowledge point's state. Deliberately simple and explainable until the
/// full mastery model (docs/09 §6) lands: one strong answer makes a point familiar, a second makes it solid,
/// and missing a core rubric point marks it weak.
public enum MasteryRule {
    public static func next(after current: KnowledgePoint.State, coverage: Double, missedCore: Int) -> KnowledgePoint.State {
        if missedCore > 0 || coverage < 0.5 { return .weak }
        guard coverage >= 0.8 else { return current == .solid ? .familiar : (current == .new ? .familiar : current) }
        switch current {
        case .new, .weak: return .familiar
        case .familiar, .solid: return .solid
        }
    }
}
