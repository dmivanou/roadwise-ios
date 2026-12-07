import XCTest
@testable import RoadwiseCore

final class UnderstandingExplanationRevisionTests:XCTestCase {
    private var root:URL { URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent() }
    func testAllCountriesKeepConditionsKeysAndHistoryWhileFixingExplanatoryLead() throws {
        struct History:Decodable { let cases:[UnderstandingCase] }
        let library=try Library(directory:root.appendingPathComponent("Resources"))
        for country in LearningPreferences.countries {
            let course=try XCTUnwrap(library.understanding[country])
            XCTAssertEqual(course.version,"2026-10-15-v3")
            let file=root.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("content-authoring/pedagogy/revisions/2026-10-15-contextual-explanations/\(country)-history.json")
            let old=try JSONDecoder().decode(History.self,from:Data(contentsOf:file)).cases
            for previous in old {
                let item=try XCTUnwrap(course.cases.first { $0.id==previous.id })
                XCTAssertEqual(item.prompt,previous.prompt)
                XCTAssertEqual(item.correct,previous.correct)
                XCTAssertEqual(item.correctReason,previous.correctReason)
                XCTAssertEqual(item.role,previous.role)
                XCTAssertEqual(item.conceptID,previous.conceptID)
                // Earlier eight GB cases already received a source-checked manual rewrite.
                if country=="GB",let n=Int(item.id.suffix(3)),n<=8 { continue }
                XCTAssertNotEqual(item.fingerprint,previous.fingerprint,item.id)
                for language in AppLanguage.allCases {
                    let t=item.text(language:language),p=previous.text(language:language)
                    let reason=try XCTUnwrap(t.reasonOptions.first { $0.id==item.correctReason }).label
                    let answer=try XCTUnwrap(t.options.first { item.correct.contains($0.id) }).label
                    let lead=String(t.explanation.components(separatedBy:"\n\n")[0])
                    XCTAssertTrue(lead.contains(reason.trimmingCharacters(in:CharacterSet(charactersIn:".。"))),item.id+language.rawValue)
                    XCTAssertTrue(lead.contains(answer.trimmingCharacters(in:CharacterSet(charactersIn:".。"))),item.id+language.rawValue)
                    XCTAssertTrue(t.explanation.hasSuffix(p.explanation),"Normative text must remain unchanged: "+item.id)
                    XCTAssertEqual(t.prompt,p.prompt)
                }
                let record=UnderstandingResponse(id:"old-"+item.id,owner:"test",country:country,caseID:previous.id,fingerprint:previous.fingerprint,decision:previous.correct[0],reason:previous.correctReason,mode:previous.role,completedAt:1000)
                XCTAssertEqual(record.matches(previous), previous.role != "worked");XCTAssertFalse(record.matches(item))
                XCTAssertTrue(UnderstandingProgress.current([record],course:course).isEmpty)
            }
        }
    }
    func testChangedPriorityTransferDoesNotLeadWithEqualPriorityRule() throws {
        let library=try Library(directory:root.appendingPathComponent("Resources"))
        for country in ["BY","RU","KZ","UZ"] {
            let course=try XCTUnwrap(library.understanding[country])
            let item=try XCTUnwrap(course.cases.first { $0.id==country.lowercased()+"-understanding-003" })
            let lead=String(item.explanation.components(separatedBy:"\n\n")[0])
            XCTAssertTrue(lead.contains("главную") && lead.contains("второстепенную"))
            XCTAssertFalse(lead.contains("равнознач"))
        }
    }
}
