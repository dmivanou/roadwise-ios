import XCTest
@testable import RoadwiseCore

final class QuestionVisualTests:XCTestCase {
    private var resources:URL { URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources") }
    private func catalogue() throws -> QuestionVisualCatalogue {
        try JSONDecoder().decode(QuestionVisualCatalogue.self,from:Data(contentsOf:resources.appendingPathComponent("question-scenes.json")))
    }
    private func changed(_ q:BankQuestion,_ field:String,_ value:Any) throws -> BankQuestion {
        let data=try JSONEncoder().encode(q)
        var object=try JSONSerialization.jsonObject(with:data) as! [String:Any]
        object[field]=value
        return try JSONDecoder().decode(BankQuestion.self,from:JSONSerialization.data(withJSONObject:object))
    }
    func testEveryBindingMatchesCurrentBankAndExcludesBritain() throws {
        let c=try catalogue(),l=try Library(directory:resources)
        XCTAssertEqual(c.scenes.count,26)
        XCTAssertEqual(Set(c.scenes.compactMap { $0.question.country }),["DE","BY","KZ","PL","RU","UZ"])
        for scene in c.scenes {
            let q=try XCTUnwrap(l.allBankQuestions.first { $0.id==scene.id })
            XCTAssertTrue(scene.valid);XCTAssertNotNil(c.scene(for:q))
        }
        for q in l.authoredQuestions(country:"GB") { XCTAssertNil(c.scene(for:q)) }
        let unbound=try XCTUnwrap(l.authoredQuestions(country:"DE").first { $0.id=="de-b-authored-029" })
        XCTAssertNil(c.scene(for:unbound)) // Topic similarity must not attach a diagram.
    }
    func testSourceChangesAndAmbiguousBindingsRetireTheScene() throws {
        let c=try catalogue(),q=c.scenes[0].question
        for (field,value):(String,Any) in [("fingerprint","changed"),("country","GB"),("media","original.png"),("correct",["b"]),("explanation","changed") ,("original",["prompt":"changed","options":q.original.options.map { ["id":$0.id,"label":$0.label] }])] {
            XCTAssertNil(c.scene(for:try changed(q,field,value)),field)
        }
        XCTAssertNil(QuestionVisualCatalogue(version:1,scenes:[c.scenes[0],c.scenes[0]]).scene(for:q))
        XCTAssertNil(QuestionVisualCatalogue(version:2,scenes:c.scenes).scene(for:q))
    }
    func testQuestionPhaseNeverAdvancesOrRevealsThreshold() throws {
        for scene in try catalogue().scenes {
            let before=QuestionVisualFrame.frame(scene,review:false,time:0)
            let late=QuestionVisualFrame.frame(scene,review:false,time:999)
            XCTAssertEqual(before.blue,late.blue);XCTAssertEqual(before.orange,late.orange);XCTAssertEqual(before.pedestrian,late.pedestrian)
            XCTAssertEqual(late.zoneOpacity,0)
            XCTAssertEqual(before.gateAngle,late.gateAngle)
        }
    }
    func testConflictingActorsNeverProceedTogetherInSafeReview() throws {
        let c=try catalogue()
        for scene in c.scenes where scene.kind == .rightFirst || scene.kind == .laneChange {
            let before=QuestionVisualFrame.frame(scene,review:true,time:0)
            for t in stride(from:0.0,through:1.9,by:0.02) {
                XCTAssertEqual(QuestionVisualFrame.frame(scene,review:true,time:t).blue,before.blue)
            }
            let end=QuestionVisualFrame.frame(scene,review:true,time:QuestionVisualFrame.duration)
            XCTAssertEqual(end.orange?.visibility,0)
        }
    }
    func testParkingCountryBoundsAndRailwayStatesPersist() throws {
        let c=try catalogue()
        let by=try XCTUnwrap(c.scenes.first { $0.id=="by-b-authored-138" })
        XCTAssertEqual(by.minimumDistance,15);XCTAssertEqual(by.givenDistance,10);XCTAssertEqual(by.bothSides,true)
        for scene in c.scenes where scene.kind == .crosswalkDistance {
            let a=QuestionVisualFrame.frame(scene,review:false,time:0)
            let b=QuestionVisualFrame.frame(scene,review:true,time:4)
            XCTAssertEqual(a.blue,b.blue);XCTAssertGreaterThan(b.zoneOpacity,0)
        }
        let red=try XCTUnwrap(c.scenes.first { $0.kind == .redSignal })
        XCTAssertTrue(QuestionVisualFrame.frame(red,review:true,time:4).redSignal)
        XCTAssertEqual(QuestionVisualFrame.frame(red,review:true,time:4).gateAngle,1.3)
        let gate=try XCTUnwrap(c.scenes.first { $0.kind == .gateClosing })
        XCTAssertFalse(QuestionVisualFrame.frame(gate,review:true,time:4).redSignal)
        XCTAssertEqual(QuestionVisualFrame.frame(gate,review:true,time:4).gateAngle,0)
    }
    func testLeftTurnWaitsForOpposingCarAndStaysOnTheRoad() throws {
        for scene in try catalogue().scenes where scene.kind == .leftTurn {
            let start=QuestionVisualFrame.frame(scene,review:true,time:0)
            XCTAssertEqual(start.orange?.heading,Double.pi)
            XCTAssertEqual(start.blue.z,8)
            for t in stride(from:0.0,through:1.9,by:0.01) {
                XCTAssertEqual(QuestionVisualFrame.frame(scene,review:true,time:t).blue,start.blue)
            }
            for t in stride(from:1.9,through:4.4,by:0.01) {
                let f=QuestionVisualFrame.frame(scene,review:true,time:t)
                XCTAssertEqual(f.orange?.visibility,0)
                XCTAssertTrue(abs(f.blue.x)<=5.25 || abs(f.blue.z)<=5.25)
                XCTAssertGreaterThanOrEqual(f.blue.heading,0)
                XCTAssertLessThanOrEqual(f.blue.heading,Double.pi/2)
            }
            XCTAssertEqual(QuestionVisualFrame.frame(scene,review:true,time:4.4).blue.visibility,0)
        }
    }
    func testPedestrianClearsEntireRoadBeforeCarMoves() throws {
        for scene in try catalogue().scenes where scene.kind == .pedestrianCrossing {
            let start=QuestionVisualFrame.frame(scene,review:true,time:0)
            XCTAssertEqual(start.blue.z,5)
            XCTAssertEqual(start.blue.visibility,1)
            XCTAssertEqual(start.blue.exitBoundary,8.5)
            XCTAssertEqual(start.pedestrian?.x,scene.pedestrianEntering == true ? 5.15 : 2.55)
            for t in stride(from:0.0,through:1.9,by:0.01) {
                XCTAssertEqual(QuestionVisualFrame.frame(scene,review:true,time:t).blue,start.blue)
            }
            for t in stride(from:1.9,through:4.4,by:0.01) {
                let f=QuestionVisualFrame.frame(scene,review:true,time:t)
                XCTAssertEqual(try XCTUnwrap(f.pedestrian).x,-6.5,accuracy:0.000001)
                XCTAssertEqual(f.blue.x,2.55)
            }
        }
    }
    func testCrossingAndSignalContextIsBoundExplicitly() throws {
        let scenes=try catalogue().scenes
        XCTAssertEqual(Set(scenes.filter { $0.greenSignals == true }.compactMap { $0.question.country }),["BY","KZ","RU","UZ"])
        XCTAssertEqual(scenes.filter { $0.kind == .leftTurn }.count,6)
        XCTAssertEqual(scenes.filter { $0.kind == .pedestrianCrossing }.count,5)
        let first=try XCTUnwrap(scenes.first { $0.kind == .leftTurn })
        let data=try JSONEncoder().encode(first)
        var json=try JSONSerialization.jsonObject(with:data) as! [String:Any]
        json.removeValue(forKey:"greenSignals")
        let invalid=try JSONDecoder().decode(QuestionVisual.self,from:JSONSerialization.data(withJSONObject:json))
        XCTAssertFalse(invalid.valid)
        json["greenSignals"]=false;json["pedestrianEntering"]=true
        XCTAssertFalse(try JSONDecoder().decode(QuestionVisual.self,from:JSONSerialization.data(withJSONObject:json)).valid)
    }

    func testReducedMotionHasMeaningfulCompleteStepsForEveryScene() throws {
        for scene in try catalogue().scenes {
            let steps=QuestionVisualFrame.reviewSteps(for:scene)
            XCTAssertFalse(steps.isEmpty)
            XCTAssertTrue(steps.allSatisfy { $0.time.isFinite && $0.time>=0 && !$0.caption.isEmpty })
            XCTAssertEqual(steps.map(\.time),steps.map(\.time).sorted())
            let final=QuestionVisualFrame.frame(scene,review:true,time:try XCTUnwrap(steps.last).time)
            let animated=QuestionVisualFrame.frame(scene,review:true,time:QuestionVisualFrame.duration)
            XCTAssertEqual(final.blue,animated.blue)
            XCTAssertEqual(final.orange,animated.orange)
            XCTAssertEqual(final.pedestrian,animated.pedestrian)
            if [.gateClosing,.redSignal].contains(scene.kind) { XCTAssertEqual(final.gateAngle,animated.gateAngle) }
            if [.rightFirst,.leftTurn,.laneChange,.pedestrianCrossing].contains(scene.kind) {
                XCTAssertGreaterThanOrEqual(steps.count,3)
                XCTAssertNotEqual(steps.first?.caption,steps.last?.caption)
            }
        }
    }

}
