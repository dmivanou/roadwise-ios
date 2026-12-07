import XCTest
@testable import RoadwiseCore

final class LearningRouteTests: XCTestCase {
    private func library() throws -> Library {
        try .init(directory: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Resources"))
    }
    private func result(_ lesson: AuthoredLesson, bank: AuthoredBank, correct: Bool = true,
                        stale: Bool = false, time: Double = 1000) -> BankResult {
        let answers = lesson.questionIDs.compactMap { id -> BankResponse? in
            guard let q = bank.questions.first(where: { $0.id == id }) else { return nil }
            let selected = correct ? q.correct[0] : q.original.options.first { !q.correct.contains($0.id) }!.id
            return .init(questionID: id, fingerprint: stale ? "previous-revision" : q.fingerprint,
                         selected: selected, correct: correct)
        }
        return .init(id: UUID().uuidString, completedAt: time, original: false, answers: answers, lessonID: lesson.id)
    }
    private func response(_ item: UnderstandingCase, owner: String = "alice", country: String = "DE",
                          correct: Bool = true, stale: Bool = false, time: Double = 1000) -> UnderstandingResponse {
        .init(id: UUID().uuidString, owner: owner, country: country, caseID: item.id,
              fingerprint: stale ? String(repeating: "0", count: 64) : item.fingerprint,
              decision: item.correct[0],
              reason: correct ? item.correctReason : item.reasonOptions.first { $0.id != item.correctReason }!.id,
              mode: item.role, completedAt: time)
    }

    func testAllSevenCountriesPreserveEveryLessonAndMapEveryConceptOnce() throws {
        let library = try library()
        var lessonCount = 0, conceptCount = 0
        for country in LearningPreferences.countries.sorted() {
            let bank = try XCTUnwrap(library.authoredBank(country: country))
            let course = try XCTUnwrap(library.understanding[country])
            let route = LearningRoute.make(country: country, bank: bank, course: course)
            XCTAssertGreaterThan(route.stages.count, 0)
            XCTAssertLessThanOrEqual(route.stages.count, 12)
            XCTAssertEqual(route.stages.flatMap(\.lessons).map(\.id), bank.lessons.map(\.id), country)
            XCTAssertEqual(Set(route.stages.map(\.id)).count, route.stages.count)
            XCTAssertEqual(route.stages.map(\.index), Array(route.stages.indices))
            XCTAssertTrue(route.stages.allSatisfy { !$0.lessons.isEmpty && $0.country == country })
            let concepts = route.stages.flatMap(\.conceptIDs)
            XCTAssertEqual(Set(concepts), Set(course.conceptIDs), country)
            XCTAssertEqual(concepts.count, course.conceptIDs.count, country)
            for stage in route.stages {
                XCTAssertTrue(stage.chapterTitles.allSatisfy { title in bank.lessons.contains { $0.title == title } })
                for concept in stage.conceptIDs {
                    let first = try XCTUnwrap(course.cases(concept: concept).first)
                    XCTAssertTrue(stage.questionIDs.contains(first.baseQuestionID))
                }
            }
            lessonCount += route.stages.flatMap(\.lessons).count
            conceptCount += concepts.count
        }
        XCTAssertEqual(lessonCount, 312)
        XCTAssertEqual(conceptCount, 48)
    }

    func testEveryCountryPlacesConceptsImmediatelyAfterTheirSourceLesson() throws {
        let library = try library()
        for country in LearningPreferences.countries.sorted() {
            let bank = try XCTUnwrap(library.authoredBank(country: country))
            let course = try XCTUnwrap(library.understanding[country])
            let route = LearningRoute.make(country: country, bank: bank, course: course)
            for stage in route.stages {
                let steps = stage.learningSteps(course: course)
                XCTAssertEqual(Set(steps.map(\.id)).count, steps.count)
                XCTAssertEqual(steps.count, stage.lessons.count + stage.conceptIDs.count)
                var lastLesson: AuthoredLesson?
                for step in steps {
                    switch step {
                    case .lesson(let id): lastLesson = stage.lessons.first { $0.id == id }
                    case .understanding(let id):
                        let source = try XCTUnwrap(course.cases(concept: id).first)
                        XCTAssertTrue(try XCTUnwrap(lastLesson).questionIDs.contains(source.baseQuestionID), "\(country) / \(id)")
                    }
                }
            }
        }
    }

    func testCompletedLessonRecommendsLinkedUnderstandingBeforeLaterLesson() throws {
        let library = try library()
        let bank = try XCTUnwrap(library.authoredBank(country: "DE"))
        let course = try XCTUnwrap(library.understanding["DE"])
        let initial = LearningRoute.make(country: "DE", bank: bank, course: course)
        let stage = try XCTUnwrap(initial.stages.first { stage in
            let steps = stage.learningSteps(course: course)
            return steps.dropLast().contains { if case .understanding = $0 { return true }; return false }
        })
        let steps = stage.learningSteps(course: course)
        let conceptIndex = try XCTUnwrap(steps.firstIndex { if case .understanding = $0 { return true }; return false })
        let earlierLessons = steps[..<conceptIndex].compactMap { step -> AuthoredLesson? in
            guard case .lesson(let id) = step else { return nil }
            return bank.lessons.first { $0.id == id }
        }
        let updated = LearningRoute.make(country: "DE", bank: bank, course: course,
            results: earlierLessons.map { result($0, bank: bank) }, now: 2000)
        XCTAssertEqual(updated.stages[stage.index].nextLearningStep(course: course), steps[conceptIndex])
        XCTAssertFalse(updated.stages[stage.index].isComplete)
        XCTAssertEqual(updated.stages.map(\.id), initial.stages.map(\.id))
        XCTAssertEqual(updated.stages.flatMap(\.lessons).map(\.id), initial.stages.flatMap(\.lessons).map(\.id))
    }

    func testEmptyPlannedStageDoesNotCompleteOrProduceAnActivity() {
        let stage = LearningRouteStage(id: "future", country: "US", index: 0, chapterTitles: [],
            lessons: [], conceptIDs: [], completedLessonIDs: [], completedConceptIDs: [],
            dueQuestionIDs: [], dueConceptIDs: [], mistakeQuestionIDs: [], mistakeConceptIDs: [])
        XCTAssertFalse(stage.isComplete)
        XCTAssertNil(stage.nextLearningStep(course: nil))
        XCTAssertTrue(stage.learningSteps(course: nil).isEmpty)
    }

    func testCurrentWrongAnswersCompleteLessonButRemainVisibleMistakes() throws {
        let bank = try XCTUnwrap(library().authoredBank(country: "DE"))
        let empty = LearningRoute.make(country: "DE", bank: bank)
        let first = try XCTUnwrap(empty.stages.first)
        let wrong = first.lessons.map { result($0, bank: bank, correct: false) }
        let route = LearningRoute.make(country: "DE", bank: bank, results: wrong, now: 2000)
        XCTAssertTrue(route.stages[0].isComplete)
        XCTAssertTrue(route.stages[0].hasMistakes)
        XCTAssertEqual(route.stages[0].mistakeQuestionIDs, first.questionIDs)
        XCTAssertTrue(route.stages[0].hasDueReview)
        XCTAssertEqual(route.currentStageIndex, 1)
        XCTAssertEqual(route.recommendedStage()?.index, 0) // Repeat the errors, while preserving completion.
    }

    func testRetiredFingerprintsAndPartialAnswersNeverCompleteLesson() throws {
        let bank = try XCTUnwrap(library().authoredBank(country: "DE"))
        let lesson = try XCTUnwrap(bank.lessons.first)
        let stale = result(lesson, bank: bank, stale: true)
        XCTAssertTrue(stale.valid(questions: bank.questions)) // Historical evidence remains readable.
        var partial = result(lesson, bank: bank)
        partial = .init(id: partial.id, completedAt: partial.completedAt, original: partial.original,
                        answers: Array(partial.answers.dropLast()), lessonID: lesson.id)
        let route = LearningRoute.make(country: "DE", bank: bank, results: [stale, partial], now: 2000)
        XCTAssertFalse(route.stages[0].completedLessonIDs.contains(lesson.id))
        XCTAssertFalse(route.stages[0].isComplete)
        XCTAssertEqual(route.currentStageIndex, 0)
        let retiredOnly = LearningRoute.make(country: "DE", bank: bank, results: [stale], now: 2000)
        XCTAssertFalse(retiredOnly.stages[0].hasDueReview)
    }

    func testConceptNeedsBothInitialAnswersAndCorrectnessIsSeparate() throws {
        let library = try library(), bank = try XCTUnwrap(library.authoredBank(country: "DE"))
        let course = try XCTUnwrap(library.understanding["DE"])
        let empty = LearningRoute.make(country: "DE", bank: bank, course: course)
        let stage = try XCTUnwrap(empty.stages.first { !$0.conceptIDs.isEmpty })
        let concept = try XCTUnwrap(stage.conceptIDs.first), cases = course.cases(concept: concept)
        let practice = try XCTUnwrap(cases.first { $0.role == "practice" })
        let transfers = cases.filter { $0.role == "transfer" }
        let partialRecords = [response(practice), response(transfers[1])]
        XCTAssertTrue(UnderstandingProgress.started(course: course, records: partialRecords).contains(concept))
        let partial = LearningRoute.make(country: "DE", bank: bank, course: course, understandingResponses: partialRecords)
        XCTAssertFalse(partial.stages[stage.index].completedConceptIDs.contains(concept))
        let lessonResults = stage.lessons.map { result($0, bank: bank) }
        let noConcepts = LearningRoute.make(country: "DE", bank: bank, course: course, results: lessonResults)
        XCTAssertFalse(noConcepts.stages[stage.index].isComplete)
        let initialRecords = stage.conceptIDs.flatMap { id -> [UnderstandingResponse] in
            let group = course.cases(concept: id)
            return [response(group.first { $0.role == "practice" }!, correct: false),
                    response(group.first { $0.role == "transfer" }!, correct: false)]
        }
        let complete = LearningRoute.make(country: "DE", bank: bank, course: course,
                                         results: lessonResults, understandingResponses: initialRecords, now: 2000)
        XCTAssertTrue(complete.stages[stage.index].isComplete)
        XCTAssertEqual(complete.stages[stage.index].completedConceptIDs, Set(stage.conceptIDs))
        XCTAssertTrue(complete.stages[stage.index].hasMistakes)
        XCTAssertEqual(complete.stages[stage.index].mistakeConceptIDs, Set(stage.conceptIDs))
        XCTAssertEqual(UnderstandingProgress.firstTransferSuccesses(course: course, records: initialRecords), 0)
    }

    func testEvidenceRequiresCurrentCaseAndCountryAndCallerAccountScope() throws {
        let library = try library(), bank = try XCTUnwrap(library.authoredBank(country: "DE"))
        let course = try XCTUnwrap(library.understanding["DE"]), concept = course.conceptIDs[0]
        let cases = course.cases(concept: concept)
        let practice = try XCTUnwrap(cases.first { $0.role == "practice" })
        let transfer = try XCTUnwrap(cases.first { $0.role == "transfer" })
        let records = [response(practice, owner: "bob"), response(transfer, owner: "bob"),
                       response(practice, country: "GB"), response(transfer, stale: true)]
        // The account store supplies this scope. BankResult cannot establish account ownership.
        let owned = records.filter { $0.owner == "alice" }
        let route = LearningRoute.make(country: "DE", bank: bank, course: course, understandingResponses: owned)
        let stage = try XCTUnwrap(route.stage(conceptID: concept))
        XCTAssertFalse(stage.completedConceptIDs.contains(concept))
        XCTAssertFalse(stage.hasMistakes)
        let foreignCourse = try XCTUnwrap(library.understanding["GB"])
        XCTAssertTrue(LearningRoute.make(country: "DE", bank: bank, course: foreignCourse).stages.flatMap(\.conceptIDs).isEmpty)
    }

    func testRecommendationUsesCompatibleDraftThenDueThenUnfinishedAndIDsStayStable() throws {
        let library = try library(), bank = try XCTUnwrap(library.authoredBank(country: "DE"))
        let course = try XCTUnwrap(library.understanding["DE"])
        let empty = LearningRoute.make(country: "DE", bank: bank, course: course)
        let first = empty.stages[0], saved = empty.stages[3]
        let wrong = first.lessons.map { result($0, bank: bank, correct: false) }
        let route = LearningRoute.make(country: "DE", bank: bank, course: course, results: wrong, now: 2000)
        XCTAssertEqual(route.stages.map(\.id), empty.stages.map(\.id))
        XCTAssertEqual(route.stages.flatMap(\.conceptIDs), empty.stages.flatMap(\.conceptIDs))
        XCTAssertEqual(route.recommendedStage(lessonID: saved.lessons[0].id)?.id, saved.id)
        XCTAssertEqual(route.recommendedStage(conceptID: saved.conceptIDs[0])?.id, saved.id)
        XCTAssertEqual(route.recommendedStage(lessonID: "other-country-draft")?.id, first.id)
        XCTAssertEqual(route.recommendedStage()?.id, first.id)
        XCTAssertEqual(empty.recommendedStage()?.id, first.id)
        let allLessons = bank.lessons.map { result($0, bank: bank) }
        let complete = LearningRoute.make(country: "DE", bank: bank, results: allLessons, now: 2000)
        XCTAssertNil(complete.firstUnfinishedStage)
        XCTAssertEqual(complete.currentStageIndex, complete.stages.last?.index)
        XCTAssertEqual(complete.recommendedStage()?.id, complete.stages.last?.id)
    }

    func testGBUsesOppositeLaneAndHeadingFollowsTheRoad() {
        for s in stride(from: 0.0, through: 240.0, by: 6.0) {
            let center = LearningRouteGeometry.point(at: s)
            let normal = LearningRouteGeometry.rightNormal(at: s), tangent = LearningRouteGeometry.tangent(at: s)
            let right = LearningRouteGeometry.carPosition(at: s, country: "DE")
            let left = LearningRouteGeometry.carPosition(at: s, country: "GB")
            XCTAssertEqual(normal.x * tangent.x + normal.z * tangent.z, 0, accuracy: 0.000001)
            XCTAssertEqual(hypot(normal.x, normal.z), 1, accuracy: 0.000001)
            XCTAssertLessThan(tangent.z, 0)
            XCTAssertEqual((right.x - center.x) * normal.x + (right.z - center.z) * normal.z, 1.1, accuracy: 0.000001)
            XCTAssertEqual((left.x - center.x) * normal.x + (left.z - center.z) * normal.z, -1.1, accuracy: 0.000001)
            XCTAssertEqual(right.x + left.x, 2 * center.x, accuracy: 0.000001)
            XCTAssertEqual(right.z + left.z, 2 * center.z, accuracy: 0.000001)
            let heading = LearningRouteGeometry.heading(at: s)
            XCTAssertTrue(heading.isFinite)
            XCTAssertEqual(sin(heading), tangent.x, accuracy: 0.000001)
            XCTAssertEqual(-cos(heading), tangent.z, accuracy: 0.000001)
        }
    }

    func testScrollGeometryAndAnimationCannotChangeTheCompletionCursor() throws {
        let bank = try XCTUnwrap(library().authoredBank(country: "DE"))
        let route = LearningRoute.make(country: "DE", bank: bank)
        let cursor = route.currentStageIndex, ids = route.stages.map(\.id)
        for scroll in [-100.0, 0, 60, 500, .infinity, .nan] {
            let distance = LearningRouteGeometry.clampedDistance(scroll, stageCount: route.stages.count)
            XCTAssertTrue(LearningRouteGeometry.point(at: distance).x.isFinite)
            XCTAssertGreaterThanOrEqual(distance, 0)
            XCTAssertLessThanOrEqual(distance, LearningRouteGeometry.distance(forStage: 11) + 12)
        }
        XCTAssertEqual(LearningRouteGeometry.distance(forStage: 0), 12)
        XCTAssertEqual(LearningRouteGeometry.distance(forStage: 11), 210)
        XCTAssertEqual(LearningRouteGeometry.interpolate(from: 12, to: 30, progress: -1), 12)
        XCTAssertEqual(LearningRouteGeometry.interpolate(from: 12, to: 30, progress: 0.5), 21)
        XCTAssertEqual(LearningRouteGeometry.interpolate(from: 12, to: 30, progress: 2), 30)
        XCTAssertEqual(route.currentStageIndex, cursor)
        XCTAssertEqual(route.stages.map(\.id), ids)
        XCTAssertTrue(route.completedStageIndices.isEmpty)
    }
}
