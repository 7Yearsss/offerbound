import XCTest
@testable import OfferboundCore

final class InterviewMixTests: XCTestCase {
    func testPercentagesAddUpTo100() {
        let mix = InterviewMix(shares: [.init(id: "a", name: "A", weight: 1), .init(id: "b", name: "B", weight: 1), .init(id: "c", name: "C", weight: 1)])
        let p = mix.percentages()
        XCTAssertEqual(p.values.reduce(0, +), 100)
        XCTAssertEqual(Set(p.values), [33, 34])
    }

    func testSampleMixKeepsItsNumbers() {
        XCTAssertEqual(SampleData.mix.percentages(), ["backend": 55, "ai": 30, "behavioral": 15])
    }

    func testZeroAndNegativeWeightsSplitEvenly() {
        let mix = InterviewMix(shares: [.init(id: "a", name: "A", weight: 0), .init(id: "b", name: "B", weight: -5)])
        XCTAssertEqual(mix.percentages(), ["a": 50, "b": 50])
    }

    func testSettingOneShareRescalesTheOthers() {
        let p = SampleData.mix.setting("ai", to: 50).percentages()
        XCTAssertEqual(p["ai"], 50)
        XCTAssertEqual(p.values.reduce(0, +), 100)
        // Backend and behavioral keep their 55:15 ratio within the remaining 50.
        XCTAssertEqual(p["backend"], 39)
        XCTAssertEqual(p["behavioral"], 11)
    }

    func testSettingClampsOutOfRange() {
        let p = SampleData.mix.setting("backend", to: 140).percentages()
        XCTAssertEqual(p["backend"], 100)
        XCTAssertEqual(p["ai"], 0)
    }
}

final class TodaySnapshotTests: XCTestCase {
    func testUpNextPrefersWeakUnfinishedItems() {
        let today = SampleData.today
        XCTAssertEqual(today.doneCount, 2)
        XCTAssertEqual(today.upNext?.id, "mq-idempotent-consumers")
        XCTAssertEqual(today.later.map(\.id), ["db-transaction-isolation", "resilience-retries-backoff"])
    }

    func testReadinessClampsTheRing() {
        XCTAssertEqual(Readiness(current: 140, target: 75, weeklyChange: 0, daysLeft: 1).fraction, 1)
        XCTAssertEqual(Readiness(current: 80, target: 75, weeklyChange: 0, daysLeft: 1).gap, 0)
    }
}

final class ContentLibraryTests: XCTestCase {
    func testBundledBankDecodesAndLinksUp() throws {
        let library = try ContentLibrary.bundled()
        XCTAssertFalse(library.tracks.isEmpty)
        for point in library.bundle.points {
            XCTAssertNotNil(library.track(point.track), "\(point.id) names an unknown track")
            XCTAssertGreaterThanOrEqual(point.questions.count, 2, point.id)
            for question in point.questions {
                XCTAssertEqual(library.rubric(for: question, in: point).count, question.rubric.count, "\(point.id)/\(question.id)")
            }
        }
    }

    func testPathOrderFollowsTheTrack() throws {
        let library = try ContentLibrary.bundled()
        let ids = library.points(in: "backend").map(\.id)
        XCTAssertEqual(ids.first, "db-transaction-isolation")
        XCTAssertTrue(ids.contains("mq-idempotent-consumers"))
    }
}

final class PathProgressTests: XCTestCase {
    func testPathCountsSolidFullyAndFamiliarHalf() throws {
        let library = try ContentLibrary.bundled()
        let path = library.path(for: "backend", states: [
            "db-transaction-isolation": .solid,
            "db-indexing-query-plans": .familiar,
            "db-sql-vs-nosql": .weak,
        ])
        let databases = try XCTUnwrap(path.first { $0.id == "databases" })
        XCTAssertEqual(databases.weakCount, 1)
        let expected = Int((1.5 / Double(databases.points.count) * 100).rounded())
        XCTAssertEqual(databases.percent, expected)
        XCTAssertTrue(path.allSatisfy { !$0.points.isEmpty })
    }

    func testUnknownTrackHasNoPath() throws {
        XCTAssertTrue(try ContentLibrary.bundled().path(for: "nope", states: [:]).isEmpty)
    }
}

final class OfflineFeedbackTests: XCTestCase {
    private func isolation() throws -> (ContentBundle.Point, ContentBundle.Question) {
        let library = try ContentLibrary.bundled()
        let point = try XCTUnwrap(library.point("db-transaction-isolation"))
        return (point, try XCTUnwrap(point.questions.first))
    }

    func testReferenceAnswerCoversMostOfItsRubric() throws {
        let (point, question) = try isolation()
        let rubric = ContentLibrary(bundle: try ContentLibrary.bundled().bundle).rubric(for: question, in: point)
        let feedback = OfflineFeedbackEngine.evaluate(transcript: question.referenceAnswer, rubric: rubric, duration: 100)
        XCTAssertGreaterThanOrEqual(feedback.coverage, 0.6, "\(feedback.items.filter { !$0.covered }.map(\.text))")
        XCTAssertNotNil(feedback.pace)
    }

    func testOffTopicAnswerCoversLittle() throws {
        let (point, question) = try isolation()
        let rubric = try ContentLibrary.bundled().rubric(for: question, in: point)
        let feedback = OfflineFeedbackEngine.evaluate(transcript: "I would um just add more servers and um a load balancer, um, basically.", rubric: rubric)
        XCTAssertLessThan(feedback.coverage, 0.3)
        XCTAssertFalse(feedback.missedCore.isEmpty)
        XCTAssertEqual(feedback.fillerCount, 2)
    }

    func testEmptyTranscript() {
        let feedback = OfflineFeedbackEngine.evaluate(transcript: "", rubric: [])
        XCTAssertEqual(feedback.coverage, 0)
        XCTAssertEqual(feedback.wordCount, 0)
        XCTAssertNil(feedback.pace)
    }
}

final class MasteryRuleTests: XCTestCase {
    func testStrongAnswersClimb() {
        XCTAssertEqual(MasteryRule.next(after: .new, coverage: 0.9, missedCore: 0), .familiar)
        XCTAssertEqual(MasteryRule.next(after: .familiar, coverage: 0.9, missedCore: 0), .solid)
        XCTAssertEqual(MasteryRule.next(after: .weak, coverage: 1, missedCore: 0), .familiar)
    }

    func testMissingCoreMarksWeak() {
        XCTAssertEqual(MasteryRule.next(after: .solid, coverage: 0.9, missedCore: 1), .weak)
        XCTAssertEqual(MasteryRule.next(after: .familiar, coverage: 0.3, missedCore: 0), .weak)
    }

    func testMiddlingAnswersHold() {
        XCTAssertEqual(MasteryRule.next(after: .new, coverage: 0.6, missedCore: 0), .familiar)
        XCTAssertEqual(MasteryRule.next(after: .weak, coverage: 0.6, missedCore: 0), .weak)
        XCTAssertEqual(MasteryRule.next(after: .solid, coverage: 0.6, missedCore: 0), .familiar)
    }
}

final class ProfileTests: XCTestCase {
    private func backend() throws -> (ContentLibrary, ContentBundle.Track) {
        let library = try ContentLibrary.bundled()
        return (library, try XCTUnwrap(library.track("backend")))
    }

    func testJobPostBoostsMentionedDomains() throws {
        let (_, track) = try backend()
        let shares = FocusMix.suggest(for: track, jobPost: "We run Kafka and Redis in front of Postgres. Good communication.")
        XCTAssertEqual(shares.reduce(0) { $0 + $1.percent }, 100)
        let top = Set(shares.prefix(3).map(\.id))
        XCTAssertEqual(top, ["messaging", "caching", "databases"])
        XCTAssertTrue(shares.first { $0.id == "messaging" }!.reasons.contains("kafka"))
        // "go" must not match inside "good".
        XCTAssertFalse(shares.first { $0.id == "concurrency" }?.reasons.contains("go") ?? false)
    }

    func testEmptyJobPostIsEven() throws {
        let (_, track) = try backend()
        let shares = FocusMix.suggest(for: track, jobPost: "")
        let spread = (shares.map(\.percent).max() ?? 0) - (shares.map(\.percent).min() ?? 0)
        XCTAssertLessThanOrEqual(spread, 1)
    }

    func testStarterPlan() throws {
        let (library, track) = try backend()
        var profile = UserProfile(roleID: "backend", trackID: "backend", interviewDate: Date().addingTimeInterval(86_400 * 20))
        profile.selfRatings = Dictionary(uniqueKeysWithValues: track.domains.map { ($0.id, 2) })
        profile.selfRatings["caching"] = 0
        let plan = StarterPlan.make(profile: profile, library: library)
        XCTAssertTrue((10...60).contains(plan.startReadiness))
        XCTAssertLessThanOrEqual(plan.firstPoints.count, 3)
        XCTAssertEqual(plan.firstPoints.first?.domain, "caching")
        XCTAssertEqual(plan.daysLeft, 20)

        let withDiagnostic = StarterPlan.make(profile: profile, library: library, diagnosticCoverage: 1)
        XCTAssertGreaterThan(withDiagnostic.startReadiness, plan.startReadiness)
    }

    func testProfileRoundTrips() throws {
        let profile = UserProfile(roleID: "backend", trackID: "backend", level: .senior, selfRatings: ["api": 3], focus: ["api": 2])
        let data = try JSONEncoder().encode(profile)
        XCTAssertEqual(try JSONDecoder().decode(UserProfile.self, from: data), profile)
    }
}

final class PracticeLogTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private let now = Date(timeIntervalSince1970: 1_780_000_000) // mid-day UTC

    private func attempt(daysAgo: Int, point: String = "p", coverage: Double = 0.9, missed: Int = 0, duration: TimeInterval = 120) -> AttemptRecord {
        AttemptRecord(pointID: point, questionID: "\(point)-q\(daysAgo)", date: now.addingTimeInterval(Double(-daysAgo) * 86_400), coverage: coverage, missedCore: missed, duration: duration, wordCount: 100)
    }

    func testStreakCountsConsecutiveDays() {
        let log = PracticeLog(attempts: [attempt(daysAgo: 0), attempt(daysAgo: 1), attempt(daysAgo: 2), attempt(daysAgo: 4)], calendar: calendar)
        XCTAssertEqual(log.streak(now: now), 3)
        XCTAssertTrue(log.practisedToday(now: now))
    }

    func testStreakSurvivesUntilDayEnds() {
        let log = PracticeLog(attempts: [attempt(daysAgo: 1), attempt(daysAgo: 2)], calendar: calendar)
        XCTAssertEqual(log.streak(now: now), 2)
        XCTAssertFalse(log.practisedToday(now: now))
        XCTAssertEqual(PracticeLog(attempts: [attempt(daysAgo: 2)], calendar: calendar).streak(now: now), 0)
    }

    func testActivityAndMinutes() {
        let log = PracticeLog(attempts: [attempt(daysAgo: 0), attempt(daysAgo: 0), attempt(daysAgo: 6), attempt(daysAgo: 9)], calendar: calendar)
        let activity = log.activity(days: 7, now: now)
        XCTAssertEqual(activity.count, 7)
        XCTAssertEqual(activity.last?.answers, 2)
        XCTAssertEqual(activity.first?.answers, 1)
        XCTAssertEqual(log.minutesThisWeek(now: now), 6)
    }

    func testReplayMatchesMasteryRule() {
        let log = PracticeLog(attempts: [attempt(daysAgo: 3), attempt(daysAgo: 2), attempt(daysAgo: 1, missed: 1)], calendar: calendar)
        XCTAssertEqual(log.replayedStates()["p"], .weak)
        XCTAssertEqual(PracticeLog(attempts: [attempt(daysAgo: 2), attempt(daysAgo: 1)], calendar: calendar).replayedStates()["p"], .solid)
    }
}

final class DailyPlannerTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }
    private let now = Date(timeIntervalSince1970: 1_780_000_000)

    private func planner(_ attempts: [AttemptRecord], daysLeft: Int? = 20) throws -> DailyPlanner {
        let library = try ContentLibrary.bundled()
        let track = try XCTUnwrap(library.track("backend"))
        var profile = UserProfile(roleID: "backend", trackID: "backend", interviewDate: daysLeft.map { now.addingTimeInterval(Double($0) * 86_400) })
        profile.selfRatings = Dictionary(uniqueKeysWithValues: track.domains.map { ($0.id, 1) })
        return DailyPlanner(profile: profile, library: library, log: PracticeLog(attempts: attempts, calendar: calendar), calendar: calendar)
    }

    private func attempt(_ point: String, daysAgo: Double, coverage: Double, missed: Int = 0) -> AttemptRecord {
        AttemptRecord(pointID: point, questionID: "q", date: now.addingTimeInterval(-daysAgo * 86_400), coverage: coverage, missedCore: missed, duration: 90, wordCount: 120)
    }

    func testLastMocksMissesLeadThePlanUntilPractisedAgain() throws {
        let library = try ContentLibrary.bundled()
        let ids = ["db-transaction-isolation", "cache-patterns-aside-through"]
        XCTAssertTrue(ids.allSatisfy { library.point($0) != nil })
        let mockEnd = now.addingTimeInterval(-3_600)
        // Answered during the mock: before it ended, so it doesn't count as practising the miss.
        let during = ids.map { AttemptRecord(pointID: $0, questionID: "q", date: mockEnd.addingTimeInterval(-600), coverage: 0.3, missedCore: 2, duration: 60, wordCount: 40) }
        let base = try planner(during)
        let mock = LastMock(date: mockEnd, pointIDs: ids)
        func plan(_ attempts: [AttemptRecord], at time: Date) -> [PlanItem] {
            DailyPlanner(profile: base.profile, library: library, log: PracticeLog(attempts: attempts, calendar: calendar),
                         calendar: calendar, lastMock: mock).plan(now: time)
        }

        let today = plan(during, at: now)
        XCTAssertEqual(Set(today.prefix(2).map(\.id)), Set(ids))
        XCTAssertTrue(today.prefix(2).allSatisfy { $0.fromMock && !$0.isDone })

        let practised = during + [AttemptRecord(pointID: ids[0], questionID: "q", date: now.addingTimeInterval(60), coverage: 0.9, missedCore: 0, duration: 60, wordCount: 90)]
        XCTAssertEqual(plan(practised, at: now.addingTimeInterval(120)).first { $0.id == ids[0] }?.isDone, true)

        let nextDay = plan(practised, at: now.addingTimeInterval(86_400))
        XCTAssertFalse(nextDay.contains { $0.id == ids[0] && $0.fromMock })
        XCTAssertTrue(nextDay.contains { $0.id == ids[1] && $0.fromMock })

        XCTAssertFalse(plan(during, at: now.addingTimeInterval(9 * 86_400)).contains(where: \.fromMock))
    }

    func testFreshPlanIsNewPointsAcrossDomains() throws {
        let plan = try planner([]).plan(now: now)
        XCTAssertEqual(plan.count, 5)
        XCTAssertTrue(plan.allSatisfy { !$0.isDone && !$0.isWeak })
        let domains = Dictionary(grouping: plan, by: \.domain)
        XCTAssertTrue(domains.values.allSatisfy { $0.count <= 2 })
    }

    func testWeakPointComesFirstNextDay() throws {
        let plan = try planner([attempt("db-transaction-isolation", daysAgo: 1, coverage: 0.2, missed: 1)]).plan(now: now)
        XCTAssertEqual(plan.first?.id, "db-transaction-isolation")
        XCTAssertTrue(plan.first?.isWeak ?? false)
    }

    func testSolidPointWaitsForInterval() throws {
        let attempts = [attempt("db-transaction-isolation", daysAgo: 3, coverage: 1), attempt("db-transaction-isolation", daysAgo: 2, coverage: 1)]
        XCTAssertFalse(try planner(attempts).plan(now: now).contains { $0.id == "db-transaction-isolation" })
    }

    func testTodaysAnswerTicksItemWithoutReshuffling() throws {
        let fresh = try planner([]).plan(now: now)
        let first = try XCTUnwrap(fresh.first)
        let later = try planner([attempt(first.id, daysAgo: 0.01, coverage: 0.9)]).plan(now: now)
        XCTAssertEqual(later.map(\.id), fresh.map(\.id))
        XCTAssertTrue(later.first?.isDone ?? false)
    }

    func testCloseInterviewMeansMorePoints() throws {
        XCTAssertEqual(try planner([], daysLeft: 2).plan(now: now).count, 7)
    }

    func testReadinessRisesWithGoodAnswers() throws {
        let start = try planner([]).readiness(now: now)
        XCTAssertNil(try planner([], daysLeft: nil).readiness(now: now).daysLeft)
        let ids = ["db-transaction-isolation", "cache-patterns-aside-through", "mq-idempotent-consumers", "resilience-retries-backoff"]
        let good = ids.flatMap { [attempt($0, daysAgo: 2, coverage: 1), attempt($0, daysAgo: 1, coverage: 1)] }
        let after = try planner(good).readiness(now: now)
        XCTAssertGreaterThan(after.current, 0)
        XCTAssertGreaterThan(after.weeklyChange, 0)
        XCTAssertEqual(start.weeklyChange, 0)
    }
}

final class MockInterviewTests: XCTestCase {
    private func setup(level: Role.Level = .mid) throws -> (UserProfile, ContentLibrary) {
        (UserProfile(roleID: "backend", trackID: "backend", level: level), try ContentLibrary.bundled())
    }

    func testPickIsRepeatableAndSpread() throws {
        let (profile, library) = try setup()
        let a = MockInterview.pick(profile: profile, library: library, states: [:], length: .standard, seed: 7)
        let b = MockInterview.pick(profile: profile, library: library, states: [:], length: .standard, seed: 7)
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertEqual(a.count, 5)
        XCTAssertEqual(Set(a.map(\.point.id)).count, 5)
        XCTAssertTrue(Dictionary(grouping: a, by: \.point.domain).values.allSatisfy { $0.count <= 2 })
        XCTAssertEqual(a.map(\.question.difficulty), a.map(\.question.difficulty).sorted())
    }

    func testJuniorGetsEasierQuestions() throws {
        let (profile, library) = try setup(level: .junior)
        let slots = MockInterview.pick(profile: profile, library: library, states: [:], length: .long, seed: 3)
        XCTAssertFalse(slots.isEmpty)
        XCTAssertTrue(slots.allSatisfy { $0.point.levels.contains(.junior) })
    }

    func testFollowUpOnlyWhenKeyPointMissed() throws {
        let (profile, library) = try setup()
        let slot = try XCTUnwrap(MockInterview.pick(profile: profile, library: library, states: [:], length: .short, seed: 1).first)
        let rubric = library.rubric(for: slot.question, in: slot.point)
        let weak = OfflineFeedbackEngine.evaluate(transcript: "I am not sure", rubric: rubric)
        let strong = OfflineFeedbackEngine.evaluate(transcript: slot.question.referenceAnswer, rubric: rubric)
        XCTAssertNotNil(MockInterview.followUp(for: slot, feedback: weak))
        XCTAssertEqual(MockInterview.followUp(for: slot, feedback: weak), MockInterview.followUp(for: slot, feedback: weak))
        if strong.missedCore.isEmpty { XCTAssertNil(MockInterview.followUp(for: slot, feedback: strong)) }
    }

    func testFocusNarrowsThePick() throws {
        let (profile, library) = try setup()
        let technical = MockInterview.pick(profile: profile, library: library, states: [:], length: .standard, focus: .technical, seed: 4)
        XCTAssertFalse(technical.isEmpty)
        XCTAssertTrue(technical.allSatisfy { !library.isBehavioral(domain: $0.point.domain) })

        let behavioral = MockInterview.pick(profile: profile, library: library, states: [:], length: .standard, focus: .behavioral, seed: 4)
        XCTAssertFalse(behavioral.isEmpty)
        XCTAssertTrue(behavioral.allSatisfy { library.isBehavioral(domain: $0.point.domain) })
    }

    func testWeakSpotsPutsWeakPointsIn() throws {
        let (profile, library) = try setup()
        let technical = library.practiceDomains(for: profile.trackID).filter { !library.isBehavioral(domain: $0.id) }
        let weak = technical.flatMap(\.points).filter(\.available).compactMap { library.point($0.id) }
            .filter { $0.levels.contains(profile.level) && !$0.questions.isEmpty }.prefix(3).map(\.id)
        XCTAssertEqual(weak.count, 3)
        let states = Dictionary(uniqueKeysWithValues: weak.map { ($0, KnowledgePoint.State.weak) })
        let slots = MockInterview.pick(profile: profile, library: library, states: states, length: .standard, focus: .weakSpots, seed: 6)
        XCTAssertNotEqual(slots.first?.point.id, "beh-tell-me-about-yourself")
        XCTAssertGreaterThanOrEqual(slots.filter { weak.contains($0.point.id) }.count, 2)
    }

    func testProjectsFocusUsesEveryDeepDive() throws {
        let personal = (1...4).map { PersonalQuestion(id: "pq-\($0)", kind: .deepDive, project: "P", prompt: "Q\($0)", referenceAnswer: "", rubric: []) }
        let point = ContentBundle.Point.personal(personal)
        let bank = (0..<5).map { MockInterview.Slot(point: point, question: ContentBundle.Question(
            id: "b\($0)", prompt: "", difficulty: 1, timeSec: 60, rubric: [], referenceAnswer: "")) }
        let slots = MockInterview.withPersonal(bank, personal: personal, length: .standard, wanted: 5, seed: 1)
        XCTAssertEqual(slots.count, 5)
        XCTAssertEqual(slots.filter { $0.question.id.hasPrefix("pq-") }.count, 4)
    }

    func testPressureSetsHowOftenAlexFollowsUp() throws {
        let (profile, library) = try setup()
        let slot = try XCTUnwrap(MockInterview.pick(profile: profile, library: library, states: [:], length: .long, seed: 1)
            .first { !$0.point.followUps.isEmpty })
        let rubric = library.rubric(for: slot.question, in: slot.point)
        let strong = OfflineFeedbackEngine.evaluate(transcript: slot.question.referenceAnswer, rubric: rubric)
        let empty = OfflineFeedbackEngine.evaluate(transcript: "I am not sure", rubric: rubric)
        XCTAssertNotNil(MockInterview.followUp(for: slot, feedback: strong, pressure: .demanding))
        if !empty.missedCore.isEmpty {
            XCTAssertNotNil(MockInterview.followUp(for: slot, feedback: empty, pressure: .supportive))
        }
        if strong.missedCore.isEmpty {
            XCTAssertNil(MockInterview.followUp(for: slot, feedback: strong, pressure: .supportive))
        }
    }

    func testReport() throws {
        let (profile, library) = try setup()
        let slots = MockInterview.pick(profile: profile, library: library, states: [:], length: .short, seed: 5)
        let turns = slots.map { slot in
            MockInterview.Turn(slot: slot, answer: slot.question.referenceAnswer, followUp: nil, followUpAnswer: "", duration: 90, rubric: library.rubric(for: slot.question, in: slot.point))
        }
        let report = MockInterview.Report(turns: turns)
        XCTAssertGreaterThan(report.score, 50)
        XCTAssertFalse(report.strengths.isEmpty)
        XCTAssertEqual(report.duration, 270)
        XCTAssertEqual(MockInterview.Report(turns: []).score, 0)
    }
}

final class ProgressTrendTests: XCTestCase {
    func testTrendRisesAfterPractice() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let library = try ContentLibrary.bundled()
        let profile = UserProfile(roleID: "backend", trackID: "backend")
        let ids = ["db-transaction-isolation", "cache-patterns-aside-through", "api-pagination"]
        let attempts = ids.flatMap { id in [3.0, 2.0].map { AttemptRecord(pointID: id, questionID: "q", date: now.addingTimeInterval(-$0 * 86_400), coverage: 1, missedCore: 0, duration: 60, wordCount: 90) } }
        let planner = DailyPlanner(profile: profile, library: library, log: PracticeLog(attempts: attempts, calendar: calendar), calendar: calendar)
        let trend = planner.readinessTrend(days: 7, now: now)
        XCTAssertEqual(trend.count, 7)
        XCTAssertLessThan(trend.first!.value, trend.last!.value)
        XCTAssertEqual(trend.last!.value, planner.readiness(now: now).current)
        let counts = planner.masteryCounts()
        XCTAssertEqual(counts[.solid], 3)
        XCTAssertEqual(counts.values.reduce(0, +), counts[.new]! + 3)
    }
}

final class AITrackTests: XCTestCase {
    func testAITrackLoadsAndPlans() throws {
        let library = try ContentLibrary.bundled()
        let track = try XCTUnwrap(library.track("ai-engineer"))
        XCTAssertGreaterThanOrEqual(track.domains.count, 5)
        let shares = FocusMix.suggest(for: track, jobPost: "Build RAG pipelines with pgvector and LangGraph agents; own evals.")
        XCTAssertEqual(Set(shares.prefix(3).map(\.id)), ["rag", "agents", "evals"])
        let profile = UserProfile(roleID: "ai-engineer", trackID: "ai-engineer", level: .mid)
        let plan = DailyPlanner(profile: profile, library: library, log: PracticeLog(attempts: [])).plan()
        XCTAssertFalse(plan.isEmpty)
        XCTAssertTrue(plan.allSatisfy { ["ai-engineer", "behavioral"].contains(library.point($0.id)?.track ?? "") })
        XCTAssertFalse(MockInterview.pick(profile: profile, library: library, states: [:], length: .standard, seed: 2).isEmpty)
    }
}

final class BehavioralMixTests: XCTestCase {
    func testBehavioralJoinsEveryRole() throws {
        let library = try ContentLibrary.bundled()
        XCTAssertTrue(library.path(for: "backend", states: [:]).contains { $0.id == "beh-collaboration" })
        XCTAssertFalse(library.practiceDomains(for: "behavioral").contains { $0.id == "databases" })
        var profile = UserProfile(roleID: "backend", trackID: "backend")
        profile.focus = ["databases": 30, "caching": 30, "messaging": 40]
        let planner = DailyPlanner(profile: profile, library: library, log: PracticeLog(attempts: []))
        XCTAssertEqual(planner.focus("beh-story"), 50.0 / 3, accuracy: 0.01)
        let slots = MockInterview.pick(profile: profile, library: library, states: [:], length: .standard, seed: 9)
        XCTAssertEqual(slots.first?.point.id, "beh-tell-me-about-yourself")
        XCTAssertLessThanOrEqual(slots.filter { library.isBehavioral(domain: $0.point.domain) }.count, 2)
    }

    func testStarterReadinessMatchesToday() throws {
        let library = try ContentLibrary.bundled()
        let profile = UserProfile(roleID: "backend", trackID: "backend", selfRatings: ["databases": 3])
        let plan = StarterPlan.make(profile: profile, library: library)
        XCTAssertEqual(plan.startReadiness, DailyPlanner(profile: profile, library: library, log: PracticeLog(attempts: [])).readiness().current)
    }
}

final class TrackOutlineTests: XCTestCase {
    func testEveryRoleHasContentToPractise() throws {
        let library = try ContentLibrary.bundled()
        for track in ["backend", "ai-engineer", "frontend", "ios", "data", "pm"] {
            XCTAssertTrue(library.hasContent(track), track)
            let domains = library.practiceDomains(for: track)
            XCTAssertTrue(domains.contains { library.isBehavioral(domain: $0.id) }, "\(track) mixes in behavioral")
        }
        XCTAssertFalse(library.hasContent("nope"))
    }
}

final class EvidenceTests: XCTestCase {
    func testQuoteAndExample() throws {
        let library = try ContentLibrary.bundled()
        let point = try XCTUnwrap(library.point("resilience-timeouts-deadlines"))
        let r3 = try XCTUnwrap(point.rubric.first { $0.id == "r3" })
        let answer = "I'd add timeouts everywhere. Also each service should pass the remaining deadline downstream. That's it."
        XCTAssertEqual(Evidence.quote(for: r3, in: answer), "Also each service should pass the remaining deadline downstream")
        XCTAssertNil(Evidence.quote(for: r3, in: "Just add more servers."))
        let example = try XCTUnwrap(Evidence.example(for: r3, in: point.questions[1].referenceAnswer))
        XCTAssertTrue(example.lowercased().contains("deadline"))
    }

    func testUnpunctuatedTranscriptIsChunked() {
        let words = (1...100).map { "w\($0)" }.joined(separator: " ")
        XCTAssertEqual(Evidence.sentences(in: words).count, 4)
    }
}

final class MockSlotIdentityTests: XCTestCase {
    /// Question ids repeat across points ("q1"), so a session's slots must still be told apart.
    func testSlotsInOneSessionHaveDistinctIDs() throws {
        let library = try ContentLibrary.bundled()
        for role in ["backend", "frontend", "ios", "data", "pm", "ai-engineer"] {
            let profile = UserProfile(roleID: role, trackID: role)
            for seed in UInt64(1)...20 {
                let slots = MockInterview.pick(profile: profile, library: library, states: [:], length: .long, seed: seed)
                XCTAssertEqual(Set(slots.map(\.id)).count, slots.count, "\(role) seed \(seed)")
                XCTAssertEqual(Set(slots.map(\.point.id)).count, slots.count, "\(role) seed \(seed) repeats a point")
            }
        }
    }
}

final class AIFeedbackTests: XCTestCase {
    private func events(_ raw: String) -> [ServerSentEvent] {
        var parser = EventStreamParser()
        // "\r\n" is one Character in Swift, so split on any newline, as `bytes.lines` does.
        return raw.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).compactMap { parser.feed(String($0)) }
    }

    func testParsesEventsAndSkipsPings() {
        let parsed = events("event: item\r\ndata: {\"a\":1}\r\n\r\n: ping\r\n\r\nevent: done\r\ndata: {}\r\n")
        XCTAssertEqual(parsed, [ServerSentEvent(event: "item", data: "{\"a\":1}"), ServerSentEvent(event: "done", data: "{}")])
    }

    func testBuildsUpTheWholeFeedback() throws {
        let stream = """
        event: item
        data: {"id":"r1","text":"Names it","weight":3,"core":true,"score":2,"evidence":"read committed","reason":"Clear.","evidenceRejected":false}
        event: item
        data: {"id":"r2","text":"MVCC","weight":1,"core":false,"score":0,"evidence":null,"reason":"Missing.","evidenceRejected":false}
        event: overall
        data: {"overall":3.8,"samples":1}
        event: rewrite
        data: {"delta":"I'd use "}
        event: rewrite
        data: {"delta":"[your system]."}
        event: tips
        data: {"tips":[{"rubricId":"r2","title":"Name MVCC","detail":"Say it."}]}
        event: done
        data: {}
        """
        var feedback = AIFeedback()
        for event in events(stream) { try feedback.apply(event) }
        XCTAssertEqual(feedback.items.map(\.score), [2, 0])
        XCTAssertEqual(feedback.fraction ?? 0, 0.76, accuracy: 0.001)
        XCTAssertEqual(feedback.rewrite, "I'd use [your system].")
        XCTAssertEqual(feedback.tips.first?.rubricId, "r2")
        XCTAssertTrue(feedback.done && feedback.missedCore.isEmpty)
        XCTAssertNil(feedback.failure)
    }

    func testErrorsEndTheStream() throws {
        var feedback = AIFeedback()
        try feedback.apply(ServerSentEvent(event: "error", data: "{\"code\":\"invalid_output\"}"))
        XCTAssertEqual(feedback.failure, .invalidOutput)
        XCTAssertTrue(feedback.done)
        var coach = AIFeedback()
        try coach.apply(ServerSentEvent(event: "coach_error", data: "{\"code\":\"unavailable\"}"))
        XCTAssertTrue(coach.coachFailed && !coach.done)
    }

    func testPlaceholdersAreMarked() {
        let parts = AIFeedback.segments(of: "We cut latency by [the number] in [project].")
        XCTAssertEqual(parts.map(\.text), ["We cut latency by ", "[the number]", " in ", "[project]", "."])
        XCTAssertEqual(parts.map(\.placeholder), [false, true, false, true, false])
    }
}

final class PersonalQuestionTests: XCTestCase {
    func testTheSetBecomesOnePracticePoint() throws {
        let json = """
        [{"id":"pq-1","kind":"deep_dive","project":"Ledger","prompt":"Why event sourcing?","referenceAnswer":"Audit.",
          "rubric":[{"id":"pq-1.r1","text":"Names the problem","weight":2,"core":true,"keywords":["audit"]}]},
         {"id":"pq-2","kind":"behavioral","project":null,"prompt":"A call you got wrong?","referenceAnswer":"Owns it.",
          "rubric":[{"id":"pq-2.r1","text":"Owns it","weight":3,"core":true}]}]
        """
        let questions = try JSONDecoder().decode([PersonalQuestion].self, from: Data(json.utf8))
        let point = ContentBundle.Point.personal(questions)
        XCTAssertEqual(point.id, PersonalQuestion.pointID)
        XCTAssertEqual(point.rubric.map(\.id), ["pq-1.r1", "pq-2.r1"])
        XCTAssertEqual(point.question("pq-2")?.rubric, ["pq-2.r1"])
        XCTAssertEqual(questions[1].kind, .behavioral)
        XCTAssertNil(questions[1].project)
        let feedback = OfflineFeedbackEngine.evaluate(transcript: "It was mostly about the audit trail", rubric: questions[0].rubric, duration: nil)
        XCTAssertEqual(feedback.items.filter(\.covered).map(\.id), ["pq-1.r1"])
    }

    func testMockAsksAboutTheirProjectsAfterTheOpener() throws {
        let rubric = [ContentBundle.RubricItem(id: "pq-a.r1", text: "Why", weight: 2, core: true)]
        let personal = [
            PersonalQuestion(id: "pq-a", kind: .deepDive, project: "Ledger", prompt: "Why?", referenceAnswer: "", rubric: rubric),
            PersonalQuestion(id: "pq-b", kind: .behavioral, project: nil, prompt: "Conflict?", referenceAnswer: "", rubric: []),
        ]
        let point = ContentBundle.Point.personal(personal)
        let bank = (0..<5).map { MockInterview.Slot(point: point, question: ContentBundle.Question(
            id: "b\($0)", prompt: "", difficulty: 1, timeSec: 60, rubric: [], referenceAnswer: "")) }
        let slots = MockInterview.withPersonal(bank, personal: personal, length: .standard, seed: 1)
        XCTAssertEqual(slots.map(\.question.id), ["pq-a", "b0", "b1", "b2", "b3"])
        XCTAssertEqual(MockInterview.withPersonal(bank, personal: [], length: .standard, seed: 1), bank)
    }

    func testJobFocusPutsTheJobsPointsInTodaysPlan() throws {
        let library = try ContentLibrary.bundled()
        let profile = UserProfile(roleID: "backend", trackID: "backend")
        let plain = DailyPlanner(profile: profile, library: library, log: PracticeLog(attempts: [])).plan().map(\.id)
        let points = library.practiceDomains(for: "backend").flatMap(\.points).filter(\.available)
            .compactMap { library.point($0.id) }
            .filter { $0.prerequisites.isEmpty && $0.levels.contains(profile.level) && !$0.questions.isEmpty }
        let wanted = try XCTUnwrap(points.last { !plain.contains($0.id) }).id
        let focused = DailyPlanner(profile: profile, library: library, log: PracticeLog(attempts: []), jobFocus: [wanted])
        XCTAssertTrue(focused.plan().map(\.id).contains(wanted))
    }
}
