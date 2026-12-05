import SwiftUI
import Observation
import SwiftData
import OfferboundCore

/// App-wide state: the bundled question bank, the active track, and what the user knows.
/// Lives for the whole session and is handed down through the environment.
@MainActor
@Observable
final class AppModel {
    let library: ContentLibrary
    var trackID: String
    /// Knowledge-point mastery, replayed from saved attempts; empty means everything is new.
    private(set) var states: [String: KnowledgePoint.State] = [:]
    /// Every answer so far, oldest first.
    private(set) var log = PracticeLog(attempts: [])
    let container: ModelContainer
    private var context: ModelContext { container.mainContext }
    /// Set once onboarding finishes; nil shows onboarding.
    private(set) var profile: UserProfile?
    private let defaults: UserDefaults
    private static let profileKey = "profile.v1"

    init(library: ContentLibrary, trackID: String = "backend", defaults: UserDefaults = .standard, container: ModelContainer) {
        self.library = library
        self.trackID = trackID
        self.defaults = defaults
        self.container = container
        if let data = defaults.data(forKey: Self.profileKey),
           let saved = try? JSONDecoder().decode(UserProfile.self, from: data) {
            profile = saved
            self.trackID = saved.trackID
        }
        reload()
    }

    private func reload() {
        let saved = (try? context.fetch(FetchDescriptor<Attempt>(sortBy: [SortDescriptor(\.date)]))) ?? []
        log = PracticeLog(attempts: saved.map(\.record))
        states = log.replayedStates()
        mocks = (try? context.fetch(FetchDescriptor<MockSession>(sortBy: [SortDescriptor(\.date, order: .reverse)]))) ?? []
        refreshLastMock()
    }

    /// The latest mock's misses, for the plan. Rebuilt only when a mock is saved or loaded.
    private(set) var lastMock: LastMock?

    private func refreshLastMock() {
        lastMock = mocks.first.flatMap { session in
            session.report(in: library).map { LastMock(date: session.date, pointIDs: $0.missedPointIDs) }
        }
    }

    func completeOnboarding(_ profile: UserProfile) {
        updateProfile(profile)
    }

    func updateProfile(_ profile: UserProfile) {
        self.profile = profile
        trackID = profile.trackID
        if let data = try? JSONEncoder().encode(profile) { defaults.set(data, forKey: Self.profileKey) }
    }

    /// Back to onboarding; practice history stays.
    func restartOnboarding() {
        profile = nil
        defaults.removeObject(forKey: Self.profileKey)
    }

    /// Removes the profile and every saved answer and interview.
    func deleteAllData() {
        profile = nil
        defaults.removeObject(forKey: Self.profileKey)
        try? context.delete(model: Attempt.self)
        try? context.delete(model: MockSession.self)
        try? context.save()
        reload()
    }

    /// Loads the bundled bank. A failure here is a broken build, not a user-facing state.
    static func live() -> AppModel {
        do {
            let library = try ContentLibrary.bundled()
            if LaunchMode.isDemo { return DemoSeed.model(library: library) }
            return AppModel(library: library, container: Store.makeContainer())
        } catch {
            preconditionFailure("Bundled content.json failed to load: \(error)")
        }
    }

    var track: ContentBundle.Track? { library.track(trackID) }
    var path: [DomainProgress] { library.path(for: trackID, states: states) }

    func point(_ id: String) -> ContentBundle.Point? { library.point(id) }

    func state(of pointID: String) -> KnowledgePoint.State { states[pointID] ?? .new }

    /// Finished mock interviews, newest first.
    private(set) var mocks: [MockSession] = []

    func saveMock(_ report: MockInterview.Report, setup: MockInterview.Setup) {
        let session = MockSession(report: report, minutes: setup.length.rawValue, focus: setup.focus, pressure: setup.pressure)
        context.insert(session)
        try? context.save()
        mocks.insert(session, at: 0)
        refreshLastMock()
    }

    /// Today's readiness and plan; nil before onboarding.
    var today: TodaySnapshot? { planner?.today() }

    var planner: DailyPlanner? {
        guard let profile else { return nil }
        return DailyPlanner(profile: profile, library: library, log: log, jobFocus: PersonalCache.focus, lastMock: lastMock)
    }

    /// The first question not yet answered well, else the weakest one.
    func nextQuestion(in point: ContentBundle.Point) -> ContentBundle.Question? {
        let best = log.bestCoverage(byQuestionIn: point.id)
        return point.questions.first { (best[$0.id] ?? 0) < 0.8 }
            ?? point.questions.min { (best[$0.id] ?? 0) < (best[$1.id] ?? 0) }
    }

    /// Saves one answer and applies it to the point's mastery.
    func record(pointID: String, questionID: String, feedback: OfflineFeedback, duration: TimeInterval, transcript: String) {
        let attempt = Attempt(pointID: pointID, questionID: questionID, feedback: feedback, duration: duration, transcript: transcript)
        context.insert(attempt)
        try? context.save()
        log = PracticeLog(attempts: log.attempts + [attempt.record])
        states[pointID] = MasteryRule.next(after: state(of: pointID), coverage: feedback.coverage, missedCore: feedback.missedCore.count)
        Task { await Reminders.reschedule(model: self) }
    }
}
