import XCTest
@testable import RoadwiseCore

final class UnderstandingVisualTests: XCTestCase {
    private func library() throws -> Library {
        try .init(directory: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources"))
    }
    private func changing(_ item: UnderstandingCase, key: String, value: Any) throws -> UnderstandingCase {
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(item)) as? [String: Any])
        object[key] = value
        return try JSONDecoder().decode(UnderstandingCase.self, from: JSONSerialization.data(withJSONObject: object))
    }
    func testCaseOwnedMemoCoverageAndNoPreAnswerLeak() throws {
        let library = try library()
        let expected = ["DE":30,"BY":15,"KZ":11,"PL":13,"GB":13,"RU":15,"UZ":11]
        for (country,course) in library.understanding {
            var count = 0
            for item in course.cases {
                guard let memo = UnderstandingVisual.make(for: item,country: country) else { continue }
                count += 1
                XCTAssertNil(item.scene, "Do not duplicate existing scene")
                XCTAssertTrue(memo.matches(item,country: country))
                XCTAssertTrue(memo.visible(for: item,country: country,checked: true))
                XCTAssertEqual(memo.visible(for: item,country: country,checked: false),item.role == "worked")
                XCTAssertEqual(memo.diagram.condition,item.prompt)
                XCTAssertFalse(memo.diagram.beforeAnswer)
                XCTAssertTrue(memo.diagram.metrics.isEmpty, "No copied/calculated answer threshold")
                XCTAssertNil(memo.diagram.signal)
                XCTAssertNil(memo.diagram.laneCount)
                XCTAssertNil(memo.diagram.britishFeature)
                XCTAssertTrue(memo.diagram.evidence.allSatisfy { item.prompt.contains($0) })
            }
            XCTAssertEqual(count,expected[country],country)
        }
    }
    func testChangedConditionWithSameIDFallsBackInsteadOfDrawingStaleObject() throws {
        let course = try XCTUnwrap(library().understanding["BY"])
        let stop = try XCTUnwrap(course.cases.first { $0.id == "by-understanding-021" })
        XCTAssertEqual(UnderstandingVisual.make(for:stop,country:"BY")?.diagram.variant,.stop)
        let changed = try changing(stop,key:"prompt",value:"На перекрёстке нет STOP и нет стоп-линии.")
        XCTAssertNil(UnderstandingVisual.make(for:changed,country:"BY"))
        let memo = try XCTUnwrap(UnderstandingVisual.make(for:stop,country:"BY"))
        XCTAssertFalse(memo.matches(changed,country:"BY"))
    }
    func testExactSignReplacementIsOwnedByTransferNotBaseQuestion() throws {
        let course = try XCTUnwrap(library().understanding["BY"])
        let stop = try XCTUnwrap(course.cases.first { $0.id == "by-understanding-021" })
        let yield = try XCTUnwrap(course.cases.first { $0.id == "by-understanding-023" })
        XCTAssertEqual(UnderstandingVisual.make(for:stop,country:"BY")?.diagram.variant,.stop)
        XCTAssertEqual(UnderstandingVisual.make(for:yield,country:"BY")?.diagram.variant,.yield)
        XCTAssertNil(UnderstandingVisual.make(for:yield,country:"GB"))
    }
    func testTranslationOrAnswerRevisionInvalidatesExistingMemoBinding() throws {
        let item = try XCTUnwrap(library().understanding["DE"]?.cases.first { $0.id == "de-understanding-025" })
        let memo = try XCTUnwrap(UnderstandingVisual.make(for:item,country:"DE"))
        let changed = try changing(item,key:"explanation",value:item.explanation+" Corrected.")
        XCTAssertFalse(memo.matches(changed,country:"DE"))
        XCTAssertFalse(memo.visible(for:changed,country:"DE",checked:true))
    }
    func testUnspecifiedGeometryAndNegativeParticipantsUseText() throws {
        let library = try library()
        for (country,id) in [("GB","gb-understanding-012"),("GB","gb-understanding-016"),("KZ","kz-understanding-012"),("DE","de-understanding-040")] {
            let item = try XCTUnwrap(library.understanding[country]?.cases.first { $0.id == id })
            XCTAssertNil(UnderstandingVisual.make(for:item,country:country),id)
        }
    }
}
