import SwiftUI
import Observation
import OfferboundCore

/// App-wide state: the bundled question bank, the active track, and what the user knows.
/// Lives for the whole session and is handed down through the environment.
@MainActor
@Observable
final class AppModel {
    let library: ContentLibrary
    var trackID: String
    /// Knowledge-point mastery. Filled by practice results (C6/C7); empty means everything is new.
    var states: [String: KnowledgePoint.State] = [:]

    init(library: ContentLibrary, trackID: String = "backend") {
        self.library = library
        self.trackID = trackID
    }

    /// Loads the bundled bank. A failure here is a broken build, not a user-facing state.
    static func live() -> AppModel {
        do {
            return AppModel(library: try ContentLibrary.bundled())
        } catch {
            preconditionFailure("Bundled content.json failed to load: \(error)")
        }
    }

    var track: ContentBundle.Track? { library.track(trackID) }
    var path: [DomainProgress] { library.path(for: trackID, states: states) }

    func point(_ id: String) -> ContentBundle.Point? { library.point(id) }

    func state(of pointID: String) -> KnowledgePoint.State { states[pointID] ?? .new }

    /// Applies one practice result to the point's mastery.
    func record(pointID: String, feedback: OfflineFeedback) {
        states[pointID] = MasteryRule.next(after: state(of: pointID), coverage: feedback.coverage, missedCore: feedback.missedCore.count)
    }
}
