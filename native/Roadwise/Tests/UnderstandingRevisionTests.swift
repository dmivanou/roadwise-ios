import XCTest
@testable import RoadwiseCore

final class UnderstandingRevisionTests: XCTestCase {
    private var appRoot: URL { URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent() }
    private func course() throws -> UnderstandingCourse {
        try XCTUnwrap(Library(directory: appRoot.appendingPathComponent("Resources")).understanding["GB"])
    }
    private func previousCases() throws -> [UnderstandingCase] {
        struct History: Decodable { let cases: [UnderstandingCase] }
        let root = appRoot.deletingLastPathComponent().deletingLastPathComponent()
        let file = root.appendingPathComponent("content-authoring/pedagogy/gb-revision-2026-10-15-history.json")
        return try JSONDecoder().decode(History.self, from: Data(contentsOf: file)).cases
    }
    func testPreviousAnswerCannotCountAsRevisedTransferOrRewriteHistory() throws {
        let course = try course()
        for old in try previousCases().filter({ $0.role != "worked" }) {
            let current = try XCTUnwrap(course.cases.first { $0.id == old.id })
            XCTAssertNotEqual(old.fingerprint, current.fingerprint)
            let record = UnderstandingResponse(id: UUID().uuidString, owner: "test-owner", country: "GB", caseID: old.id, fingerprint: old.fingerprint, decision: old.correct[0], reason: old.correctReason, mode: old.role, completedAt: 1000)
            let before = try JSONEncoder().encode(record)
            XCTAssertTrue(record.matches(old))
            XCTAssertFalse(record.matches(current))
            XCTAssertTrue(UnderstandingProgress.current([record], course: course).isEmpty)
            XCTAssertEqual(record.fingerprint, old.fingerprint)
            XCTAssertEqual(try JSONDecoder().decode(UnderstandingResponse.self, from: before),record)
            let draft = UnderstandingDraft(id:UUID().uuidString,owner:"test-owner",country:"GB",conceptID:old.conceptID,caseIDs:[old.id],fingerprints:[old.fingerprint],mode:"learn")
            XCTAssertFalse(draft.valid(owner:"test-owner",course:course))
        }
    }
    func testStableIdentityAndCorrectKeyIDsAcrossSpecificEditorialRevision() throws {
        let course = try course()
        XCTAssertEqual(course.version,"2026-10-15-v3")
        XCTAssertEqual(course.reviewStatus,"draft-not-expert-reviewed")
        for old in try previousCases() {
            let current = try XCTUnwrap(course.cases.first { $0.id == old.id })
            XCTAssertEqual(old.conceptID,current.conceptID)
            XCTAssertEqual(old.role,current.role)
            XCTAssertEqual(old.correct,current.correct)
            XCTAssertEqual(old.correctReason,current.correctReason)
        }
    }
    func testSideRoadTransferStaysAboutPedestriansAtTurnAndRevisedMemoMatches() throws {
        let course = try course()
        let group = course.cases(concept:"gb-side-road")
        XCTAssertEqual(group.count,4)
        for item in group {
            XCTAssertTrue(item.prompt.lowercased().contains("пешеход"))
            XCTAssertEqual(item.baseQuestionID,"gb-b-authored-002")
            XCTAssertEqual(item.rulePoints,["170","H2"])
        }
        let cleared = try XCTUnwrap(group.first { $0.id == "gb-understanding-004" })
        let memo = try XCTUnwrap(UnderstandingVisual.make(for:cleared,country:"GB"))
        XCTAssertTrue(memo.matches(cleared,country:"GB"))
        let old = try XCTUnwrap(previousCases().first { $0.id == cleared.id })
        XCTAssertNil(UnderstandingVisual.make(for:old,country:"GB"))
    }
    func testEachRevisedCaseHasSpecificExplanationInEveryLanguage() throws {
        let group=Array(try course().cases.prefix(8))
        XCTAssertEqual(Set(group.map(\.explanation)).count,8)
        for language in AppLanguage.allCases {
            XCTAssertEqual(Set(group.map { $0.text(language:language).explanation }).count,8,language.rawValue)
        }
    }
}
