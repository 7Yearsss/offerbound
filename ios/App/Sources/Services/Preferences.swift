import Foundation

/// User preferences. Views bind with `@AppStorage(Preferences.Key...)`; services read the static values.
enum Preferences {
    enum Key {
        static let handsFree = "pref.handsFree"
        static let voiceRate = "pref.voiceRate"
        static let haptics = "pref.haptics"
        static let autoRead = "pref.autoRead"
    }

    private static var defaults: UserDefaults { .standard }

    /// End an answer on a pause. Off means push-to-talk: the answer ends on Done.
    static var handsFree: Bool { defaults.object(forKey: Key.handsFree) as? Bool ?? true }
    /// Interviewer speaking rate, 0.8 ... 1.2 of normal.
    static var voiceRate: Double { defaults.object(forKey: Key.voiceRate) as? Double ?? 1 }
    static var haptics: Bool { defaults.object(forKey: Key.haptics) as? Bool ?? true }
    /// Read each practice question aloud when it appears.
    static var autoRead: Bool { defaults.object(forKey: Key.autoRead) as? Bool ?? false }
}
