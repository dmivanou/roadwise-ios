import XCTest
@testable import RoadwiseCore

final class UnderstandingSpatialVisualTests:XCTestCase {
    private func library() throws -> Library { try .init(directory:URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")) }
    private func change(_ c:UnderstandingCase,key:String,value:Any) throws -> UnderstandingCase {
        var object=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(c)) as? [String:Any]);object[key]=value
        return try JSONDecoder().decode(UnderstandingCase.self,from:JSONSerialization.data(withJSONObject:object))
    }
    func testReviewedCaseCoverageAndCheckingGate() throws {
        let l=try library(),expected=["DE":12,"BY":5,"KZ":5,"PL":9,"GB":0,"RU":5,"UZ":5]
        for (country,course) in l.understanding {
            let matches=course.cases.compactMap{UnderstandingSpatialVisual.make(for:$0,country:country)}
            XCTAssertEqual(matches.count,expected[country],country)
            for c in course.cases {
                guard let v=UnderstandingSpatialVisual.make(for:c,country:country) else { continue }
                XCTAssertNil(c.scene);XCTAssertNil(UnderstandingVisual.make(for:c,country:country))
                XCTAssertTrue(v.visible(for:c,country:country,checked:true))
                XCTAssertEqual(v.visible(for:c,country:country,checked:false),c.role=="worked")
                XCTAssertEqual(v.profile.condition,c.prompt)
                XCTAssertEqual(v.profile.country,country)
                XCTAssertTrue((2...3).contains(v.profile.laneCount))
                XCTAssertTrue((0..<v.profile.laneCount).contains(v.profile.egoLane))
                XCTAssertTrue((0..<v.profile.laneCount).contains(v.profile.otherLane))
                XCTAssertTrue((0..<v.profile.laneCount).contains(v.profile.targetLane))
            }
        }
    }
    func testChangedScenarioOrCountryCannotReuseSpatialRelationships() throws {
        let c=try XCTUnwrap(library().understanding["DE"]?.cases.first{$0.id=="de-understanding-005"})
        let v=try XCTUnwrap(UnderstandingSpatialVisual.make(for:c,country:"DE"))
        XCTAssertNil(UnderstandingSpatialVisual.make(for:c,country:"GB"))
        let changed=try change(c,key:"prompt",value:"Теперь встречный автомобиль отсутствует. Вы поворачиваете направо.")
        XCTAssertNil(UnderstandingSpatialVisual.make(for:changed,country:"DE"))
        XCTAssertFalse(v.visible(for:changed,country:"DE",checked:true))
        let revised=try change(c,key:"correctReason",value:"changed")
        XCTAssertFalse(v.matches(revised,country:"DE"))
    }
    func testTransfersOwnTheirDirectionsAndLaneRoles() throws {
        let l=try library()
        func visual(_ country:String,_ n:Int)throws->UnderstandingSpatialVisual {
            let id=country.lowercased()+String(format:"-understanding-%03d",n)
            let c=try XCTUnwrap(l.understanding[country]?.cases.first{$0.id==id})
            return try XCTUnwrap(UnderstandingSpatialVisual.make(for:c,country:country))
        }
        XCTAssertEqual(try visual("DE",5).profile.ego,.left)
        XCTAssertEqual(try visual("DE",7).profile.ego,.straight)
        XCTAssertEqual(try visual("DE",7).profile.other,.left)
        XCTAssertEqual(try visual("DE",8).profile.ego,.left)
        XCTAssertTrue(try visual("DE",6).profile.sharedExit)
        XCTAssertTrue(try visual("PL",8).profile.sharedExit)
        XCTAssertFalse(try visual("DE",8).profile.sharedExit)
        XCTAssertTrue(try visual("BY",3).profile.egoPriority)
        XCTAssertFalse(try visual("DE",3).profile.egoPriority)
        for n in [13,14,15] { XCTAssertTrue(try visual("DE",n).profile.loweredCurb) }
        XCTAssertFalse(try visual("PL",4).profile.loweredCurb)
        XCTAssertFalse(try visual("DE",16).profile.loweredCurb)
        XCTAssertEqual(try visual("PL",8).profile.ego,.right)
        XCTAssertEqual(try visual("BY",7).profile.egoLane,2)
        XCTAssertEqual(try visual("KZ",7).profile.egoLane,0)
        XCTAssertEqual(try visual("PL",11).profile.egoLane,0)
        XCTAssertEqual(try visual("PL",12).profile.egoLane,2)
        for country in ["DE","PL"] { XCTAssertEqual(try visual(country,10).profile.other,.none) }
        XCTAssertTrue(try visual("DE",4).profile.yieldSign)
        XCTAssertEqual(try visual("DE",3).profile.otherAccess,.field)
    }
    func testUnknownGeometryAndChangingBritishCaseStayOut() throws {
        let l=try library()
        for (country,n) in [("DE",11),("DE",12),("GB",3),("GB",9),("GB",11),("KZ",17),("UZ",19)] {
            let id=country.lowercased()+String(format:"-understanding-%03d",n)
            let c=try XCTUnwrap(l.understanding[country]?.cases.first{$0.id==id})
            XCTAssertNil(UnderstandingSpatialVisual.make(for:c,country:country))
        }
    }
    func testConditionPresentationCannotLeakSolutionTextOrSolvedTwoLeftPaths() throws {
        let l=try library()
        for (country,course) in l.understanding {
            for c in course.cases where c.role != "worked" {
                guard let v=UnderstandingSpatialVisual.make(for:c,country:country) else { continue }
                let initial=try XCTUnwrap(v.presentation(for:c,country:country,checked:false))
                let texts=initial.texts(prompt:"condition",answer:"SECRET ANSWER",explanation:"SECRET REASON")
                XCTAssertFalse(initial.showsSolution);XCTAssertEqual(texts.prompt,"condition")
                XCTAssertTrue(texts.answer.isEmpty);XCTAssertTrue(texts.explanation.isEmpty)
                let solved=try XCTUnwrap(v.presentation(for:c,country:country,checked:true))
                XCTAssertTrue(solved.showsSolution);XCTAssertTrue(solved.showsCompletePaths)
                XCTAssertEqual(solved.texts(prompt:"condition",answer:"answer",explanation:"why").answer,"answer")
                if c.id == "de-understanding-008" { XCTAssertFalse(initial.showsCompletePaths) }
                let changed=try change(c,key:"explanation",value:c.explanation+" changed")
                XCTAssertNil(v.presentation(for:changed,country:country,checked:true))
            }
        }
    }

}
