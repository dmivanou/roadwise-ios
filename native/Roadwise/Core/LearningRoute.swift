import Foundation

/// A presentation of the existing curriculum. Completion and repetition remain separate facts.
struct LearningRouteStage: Identifiable {
    let id, country: String
    let index: Int
    let chapterTitles: [String]
    let lessons: [AuthoredLesson]
    let conceptIDs: [String]
    let completedLessonIDs, completedConceptIDs: Set<String>
    let dueQuestionIDs, dueConceptIDs: Set<String>
    let mistakeQuestionIDs, mistakeConceptIDs: Set<String>

    /// Each constituent title is still an existing localization key.
    var title: String { chapterTitles.joined(separator: " · ") }
    var questionIDs: Set<String> { Set(lessons.flatMap(\.questionIDs)) }
    var isComplete: Bool {
        (!lessons.isEmpty || !conceptIDs.isEmpty) &&
        lessons.allSatisfy { completedLessonIDs.contains($0.id) } &&
        conceptIDs.allSatisfy { completedConceptIDs.contains($0) }
    }
    /// Keep each understanding exercise beside the lesson that supplied its source case.
    /// This changes presentation only: stable IDs, evidence and checkpoint geometry remain intact.
    func learningSteps(course: UnderstandingCourse?) -> [LearningRouteStep] {
        let sourceCases = course?.country == country ? course?.cases : nil
        var remaining = conceptIDs
        var steps: [LearningRouteStep] = []
        for lesson in lessons {
            steps.append(.lesson(lesson.id))
            let linked = remaining.filter { concept in
                guard let source = sourceCases?.first(where: { $0.conceptID == concept }) else { return false }
                return lesson.questionIDs.contains(source.baseQuestionID)
            }
            steps.append(contentsOf: linked.map(LearningRouteStep.understanding))
            remaining.removeAll { linked.contains($0) }
        }
        // Preserve visibility of unbound historical entries; do not silently mark them complete.
        steps.append(contentsOf: remaining.map(LearningRouteStep.understanding))
        return steps
    }
    func isComplete(_ step: LearningRouteStep) -> Bool {
        switch step {
        case .lesson(let id): return completedLessonIDs.contains(id)
        case .understanding(let id): return completedConceptIDs.contains(id)
        }
    }
    func nextLearningStep(course: UnderstandingCourse?) -> LearningRouteStep? {
        learningSteps(course: course).first { !isComplete($0) }
    }
    var hasDueReview: Bool { !dueQuestionIDs.isEmpty || !dueConceptIDs.isEmpty }
    var hasMistakes: Bool { !mistakeQuestionIDs.isEmpty || !mistakeConceptIDs.isEmpty }
}

enum LearningRouteStep: Hashable, Identifiable {
    case lesson(String)
    case understanding(String)
    var id: String {
        switch self {
        case .lesson(let key): return "lesson:" + key
        case .understanding(let key): return "understanding:" + key
        }
    }
}

/// Caller supplies records from the current account. BankResult has no owner field;
/// account isolation belongs to LearningModel/store, never to an inferred route identity.
struct LearningRoute {
    let country: String
    let stages: [LearningRouteStage]

    var firstUnfinishedStage: LearningRouteStage? { stages.first { !$0.isComplete } }
    var firstUnfinishedStageID: String? { firstUnfinishedStage?.id }
    var currentStageIndex: Int { firstUnfinishedStage?.index ?? stages.last?.index ?? 0 }
    var completedStageIndices: Set<Int> { Set(stages.filter(\.isComplete).map(\.index)) }
    var dueStageIndices: Set<Int> { Set(stages.filter(\.hasDueReview).map(\.index)) }

    func stage(lessonID: String) -> LearningRouteStage? {
        stages.first { $0.lessons.contains { $0.id == lessonID } }
    }
    func stage(conceptID: String) -> LearningRouteStage? {
        stages.first { $0.conceptIDs.contains(conceptID) }
    }
    /// Only pass IDs from a compatible draft validated by its existing session model.
    func recommendedStage(lessonID: String? = nil, conceptID: String? = nil) -> LearningRouteStage? {
        if let lessonID, let saved = stage(lessonID: lessonID) { return saved }
        if let conceptID, let saved = stage(conceptID: conceptID) { return saved }
        return stages.first(where: \.hasDueReview) ?? firstUnfinishedStage ?? stages.last
    }

    static func make(country: String, bank: AuthoredBank, course: UnderstandingCourse? = nil,
                     results: [BankResult] = [], understandingResponses: [UnderstandingResponse] = [],
                     now: Double = Date().timeIntervalSince1970 * 1000) -> Self {
        let chapters = CourseChapter.make(bank: bank)
        let groups = chapterGroups(chapters, country: country)
        let currentResults = results.filter { $0.valid(questions: bank.questions) }
        let completedLessons = BankProgress.completedLessons(currentResults, bank: bank)
        let cards = PersonalLearning.cards(results: currentResults, questions: bank.questions)
        let dueQuestions = Set(cards.filter { $0.dueAt <= now }.map { $0.question.id })
        let mistakes = Set(cards.filter { !$0.lastCorrect }.map { $0.question.id })

        // A concept belongs to exactly one stop, determined by its first source case.
        // Later transfer cases never create duplicate stops or move the concept.
        var questionStage: [String: Int] = [:]
        for (index, group) in groups.enumerated() {
            for id in group.flatMap(\.lessons).flatMap(\.questionIDs) where questionStage[id] == nil {
                questionStage[id] = index
            }
        }
        var conceptsByStage: [Int: [String]] = [:]
        var completedConcepts = Set<String>(), dueConcepts = Set<String>(), mistakenConcepts = Set<String>()
        if let course, course.country == country {
            let records = UnderstandingProgress.current(understandingResponses, course: course)
            let answeredIDs = Set(records.map(\.caseID))
            dueConcepts = Set(UnderstandingProgress.dueConcepts(course: course, records: records, now: now))
            for concept in course.conceptIDs {
                let cases = course.cases(concept: concept)
                guard let first = cases.first, let index = questionStage[first.baseQuestionID] else { continue }
                conceptsByStage[index, default: []].append(concept)
                // A single response only means "started". Both independent initial
                // answers must be saved; accuracy and delayed recall are separate.
                if let practice = cases.first(where: { $0.role == "practice" }),
                   let transfer = cases.first(where: { $0.role == "transfer" }),
                   answeredIDs.contains(practice.id), answeredIDs.contains(transfer.id) {
                    completedConcepts.insert(concept)
                }
                if UnderstandingProgress.hasUnresolvedMistake(concept: concept, course: course, records: records) {
                    mistakenConcepts.insert(concept)
                }
            }
        }
        let stages = groups.enumerated().map { index, chapters in
            let lessons = chapters.flatMap(\.lessons)
            let lessonIDs = Set(lessons.map(\.id)), questionIDs = Set(lessons.flatMap(\.questionIDs))
            let concepts = conceptsByStage[index] ?? [], conceptIDs = Set(concepts)
            return LearningRouteStage(
                id: country.lowercased() + "-route-" + chapters[0].id,
                country: country, index: index, chapterTitles: chapters.compactMap { $0.lessons.first?.title },
                lessons: lessons, conceptIDs: concepts,
                completedLessonIDs: completedLessons.intersection(lessonIDs),
                completedConceptIDs: completedConcepts.intersection(conceptIDs),
                dueQuestionIDs: dueQuestions.intersection(questionIDs), dueConceptIDs: dueConcepts.intersection(conceptIDs),
                mistakeQuestionIDs: mistakes.intersection(questionIDs), mistakeConceptIDs: mistakenConcepts.intersection(conceptIDs))
        }
        return .init(country: country, stages: stages)
    }

    private static func chapterGroups(_ chapters: [CourseChapter], country: String) -> [[CourseChapter]] {
        guard !chapters.isEmpty else { return [] }
        // The approved DE stops unite consecutive existing chapters. If the
        // curriculum changes, use the same bounded grouping as other countries.
        let counts: [Int]
        if country == "DE", chapters.count == 26 {
            counts = [1, 3, 2, 2, 3, 1, 4, 2, 1, 3, 1, 3]
        } else {
            let count = min(12, chapters.count)
            counts = (0..<count).map { (index: Int) in
                (index + 1) * chapters.count / count - index * chapters.count / count
            }
        }
        var cursor = 0
        return counts.map { count in
            let group = Array(chapters[cursor..<(cursor + count)])
            cursor += count
            return group
        }
    }
}

struct LearningRoutePoint: Equatable, Sendable {
    let x, z: Double
}

/// Shared road geometry in world coordinates; screen scroll cannot alter progress.
/// Positive distance travels toward -z. Heading is measured from -z toward +x.
enum LearningRouteGeometry {
    static let firstStageDistance = 12.0
    static let stageSpacing = 18.0
    static let laneOffset = 1.1

    static func distance(forStage index: Int) -> Double {
        firstStageDistance + Double(max(0, index)) * stageSpacing
    }
    static func clampedDistance(_ distance: Double, stageCount: Int) -> Double {
        let end = stageCount > 0 ? self.distance(forStage: stageCount - 1) + firstStageDistance : 0
        guard distance.isFinite else { return distance == .infinity ? end : 0 }
        return max(0, min(distance, end))
    }
    static func point(at distance: Double) -> LearningRoutePoint {
        let s = distance.isFinite ? distance : 0
        return .init(x: 7 * sin(s / 10), z: -s)
    }
    static func tangent(at distance: Double) -> LearningRoutePoint {
        let s = distance.isFinite ? distance : 0, dx = 0.7 * cos(s / 10)
        let length = sqrt(1 + dx * dx)
        return .init(x: dx / length, z: -1 / length)
    }
    static func rightNormal(at distance: Double) -> LearningRoutePoint {
        let forward = tangent(at: distance)
        return .init(x: -forward.z, z: forward.x)
    }
    static func position(at distance: Double, laneOffset: Double) -> LearningRoutePoint {
        let center = point(at: distance), normal = rightNormal(at: distance)
        let offset = laneOffset.isFinite ? laneOffset : 0
        return .init(x: center.x + normal.x * offset, z: center.z + normal.z * offset)
    }
    static func carPosition(at distance: Double, country: String) -> LearningRoutePoint {
        position(at: distance, laneOffset: country == "GB" ? -laneOffset : laneOffset)
    }
    static func heading(at distance: Double) -> Double {
        let forward = tangent(at: distance)
        return atan2(forward.x, -forward.z)
    }
    static func interpolate(from: Double, to: Double, progress: Double) -> Double {
        let start = from.isFinite ? from : 0, end = to.isFinite ? to : start
        let fraction = progress.isFinite ? max(0, min(1, progress)) : 0
        return start + (end - start) * fraction
    }
}
