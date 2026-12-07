import XCTest
@testable import RoadwiseCore

final class UnderstandingConditionVisualTests:XCTestCase {
    private func library() throws -> Library { try .init(directory:URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")) }
    private func change(_ c:UnderstandingCase,key:String,value:Any) throws -> UnderstandingCase {
        var object=try XCTUnwrap(JSONSerialization.jsonObject(with:JSONEncoder().encode(c)) as? [String:Any]);object[key]=value
        return try JSONDecoder().decode(UnderstandingCase.self,from:JSONSerialization.data(withJSONObject:object))
    }
    func testAll192CasesHaveOneReviewedVisualPolicy() throws {
        let l=try library();var counts=[String:Int]();var total=0
        for (country,course) in l.understanding {
            for c in course.cases {
                let memo=UnderstandingVisual.make(for:c,country:country)
                let spatial=UnderstandingSpatialVisual.make(for:c,country:country)
                let condition=UnderstandingConditionVisual.make(for:c,country:country)
                let policyCount=(c.scene == nil ? 0 : 1)+(memo == nil ? 0 : 1)+(spatial == nil ? 0 : 1)+(condition == nil ? 0 : 1)
                XCTAssertEqual(policyCount,1,c.id)
                total+=1
                if let v=condition {
                    counts[country,default:0]+=1
                    XCTAssertEqual(v.visible(for:c,country:country,checked:false),c.role=="worked",c.id)
                    XCTAssertTrue(v.visible(for:c,country:country,checked:true))
                    XCTAssertEqual(v.profile.condition,c.prompt)
                    XCTAssertEqual(v.profile.answerSource,c.options.first{c.correct.contains($0.id)}?.label)
                }
            }
        }
        XCTAssertEqual(total,192)
        XCTAssertEqual(counts,["BY":1,"DE":4,"GB":11,"KZ":6,"RU":1,"UZ":6])
    }
    func testChangedQuestionAnswerAndCountryFailClosed() throws {
        let c=try XCTUnwrap(library().understanding["GB"]?.cases.first{$0.id=="gb-understanding-019"})
        let v=try XCTUnwrap(UnderstandingConditionVisual.make(for:c,country:"GB"))
        XCTAssertNil(UnderstandingConditionVisual.make(for:c,country:"DE"))
        let differentWeather=try change(c,key:"prompt",value:c.prompt+" Теперь дорога сухая.")
        XCTAssertNil(UnderstandingConditionVisual.make(for:differentWeather,country:"GB"))
        let wrong=try XCTUnwrap(c.options.first{!c.correct.contains($0.id)})
        let changedAnswer=try change(c,key:"correct",value:[wrong.id])
        XCTAssertNil(UnderstandingConditionVisual.make(for:changedAnswer,country:"GB"))
        XCTAssertFalse(v.visible(for:changedAnswer,country:"GB",checked:true))
        let revised=try change(c,key:"explanation",value:c.explanation+" Updated.")
        XCTAssertFalse(v.matches(revised,country:"GB"))
    }
    func testCountryDistancesWeatherAndSignalPhasesRemainDistinct() throws {
        let l=try library()
        func visual(_ country:String,_ n:Int)throws->UnderstandingConditionVisual {
            let id=country.lowercased()+String(format:"-understanding-%03d",n)
            let c=try XCTUnwrap(l.understanding[country]?.cases.first{$0.id==id})
            return try XCTUnwrap(UnderstandingConditionVisual.make(for:c,country:country))
        }
        XCTAssertEqual(try visual("KZ",15).profile.value,4)
        XCTAssertEqual(try visual("UZ",15).profile.value,8)
        XCTAssertEqual(try visual("DE",40).profile.value,6)
        XCTAssertEqual(try visual("GB",17).profile.value,2)
        XCTAssertEqual(try visual("GB",19).profile.value,4)
        XCTAssertNil(try visual("GB",20).profile.value,"Icy conditions do not promise a fixed 20-second safe gap")
        for country in ["KZ","UZ"] {
            XCTAssertEqual(try visual(country,17).profile.variant,"exitRed")
            XCTAssertEqual(try visual(country,18).profile.variant,"exitYellow")
            XCTAssertEqual(try visual(country,19).profile.variant,"internalRed")
            XCTAssertEqual(try visual(country,20).profile.variant,"internalGreen")
        }
        XCTAssertEqual(try visual("GB",9).profile.variant,"left")
        XCTAssertEqual(try visual("GB",11).profile.variant,"right")
        XCTAssertEqual(try visual("GB",12).profile.variant,"signedRight")
        XCTAssertEqual(try visual("GB",16).profile.kind,.rider)
        XCTAssertEqual(try visual("GB",24).profile.kind,.trailer)
        XCTAssertEqual(try visual("GB",3).profile.kind,.pedestrianYield)
    }
}
