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
