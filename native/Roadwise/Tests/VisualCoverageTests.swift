import XCTest
@testable import RoadwiseCore

final class VisualCoverageTests:XCTestCase {
    private var resources:URL { URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources") }
    private func coverage() throws -> QuestionVisualCoverage {
        try JSONDecoder().decode(QuestionVisualCoverage.self,from:Data(contentsOf:resources.appendingPathComponent("question-visual-coverage.json")))
    }
    func testExhaustiveSourceBoundDecisionsIncludingBritain() throws {
        let c=try coverage(),l=try Library(directory:resources)
        XCTAssertEqual(c.decisions.count,1952);XCTAssertEqual(Set(c.decisions.map(\.id)).count,1952)
        XCTAssertEqual(Set(c.decisions.map(\.country)),["DE","BY","KZ","PL","RU","UZ","GB"])
        let expected=Set(l.allBankQuestions.filter { q in
            (q.country != nil || l.availableQuestions.contains { $0.id == q.id })
        }.map(\.id)).union(l.curriculum.exercises.map(\.id))
        XCTAssertEqual(Set(c.decisions.map(\.id)),expected)
        for d in c.decisions {
            XCTAssertTrue(d.valid,d.id)
            if let q=d.question {
                let current=try XCTUnwrap(l.allBankQuestions.first { $0.id == q.id })
                XCTAssertNotNil(c.decision(for:current,translation:l.translations.questions[q.sourceId]),d.id)
            } else if let e=d.exercise {
                XCTAssertTrue(d.matches(try XCTUnwrap(l.curriculum.exercises.first { $0.id==e.id })))
            }
        }
        for q in l.authoredQuestions(country:"GB") { XCTAssertNotNil(c.decision(for:q)) }
    }
    func testNoMedicalTechniqueOrFabricatedPreAnswerConditions() throws {
        let c=try coverage()
        XCTAssertEqual(c.decisions.filter { $0.mode == .scene }.count,26)
        XCTAssertEqual(c.decisions.filter { $0.mode == .memo }.count,1661)
        XCTAssertEqual(c.decisions.filter { $0.mode == .text }.count,251)
        XCTAssertEqual(c.decisions.filter { $0.mode == .interactive }.count,14)
        for d in c.decisions {
            if d.family == "first-aid" || d.family == "plain-text" { XCTAssertEqual(d.mode,.text,d.id) }
            if let diagram=d.diagram {
                XCTAssertFalse(diagram.visible(review:false),d.id)
                XCTAssertTrue(diagram.visible(review:true),d.id)
                XCTAssertEqual(diagram.scale,"symbolic-not-to-scale")
                for fragment in diagram.metrics+diagram.evidence { XCTAssertTrue(diagram.condition.contains(fragment)) }
            }
        }
        XCTAssertEqual(Set(c.decisions.compactMap { $0.diagram?.subject }),Set(LearningDiagram.Subject.allCases))
    }
    func testChangedQuestionsAndTranslationsRetireMemos() throws {
        let c=try coverage(),l=try Library(directory:resources)
        let d=try XCTUnwrap(c.decisions.first { $0.mode == .memo && $0.question?.country != nil }),q=try XCTUnwrap(d.question)
        var object=try JSONSerialization.jsonObject(with:JSONEncoder().encode(q)) as! [String:Any]
        object["explanation"]="changed"
        let changed=try JSONDecoder().decode(BankQuestion.self,from:JSONSerialization.data(withJSONObject:object))
        XCTAssertNil(c.decision(for:changed))
        XCTAssertNil(QuestionVisualCoverage(version:1,excludedCountries:["GB"],decisions:[d,d]).decision(for:q))
        XCTAssertNil(QuestionVisualCoverage(version:2,excludedCountries:["GB"],decisions:[d]).decision(for:q))
        let official=try XCTUnwrap(c.decisions.first { $0.mode == .memo && $0.translation != nil }),o=try XCTUnwrap(official.question),t=try XCTUnwrap(l.translations.questions[o.sourceId])
        XCTAssertNotNil(c.decision(for:o,translation:t))
        XCTAssertNil(c.decision(for:o,translation:BankTranslation(sourceFingerprint:t.sourceFingerprint,prompt:"changed",options:t.options)))
        XCTAssertNil(c.decision(for:o))
    }
    func testMetricLabelsUseLiteralDisplayedSourceInAllLanguages() throws {
        for text in ["1,6 мм","1.6 mm","60 км/ч","60 km/h","60 км/сағ","60 км/г","60 km/soat","30 m"] {
            XCTAssertEqual(LearningDiagram.metricTokens(text),[text],text)
        }
        XCTAssertEqual(LearningDiagram.metricTokens("Знак 205; пункт 13.4; категория B"),[])
        XCTAssertEqual(LearningDiagram.metricTokens("1,6 мм; 1,6 мм"),["1,6 мм"])
        let c=try coverage()
        for d in c.decisions where d.diagram?.variant != nil {
            XCTAssertEqual(d.diagram?.subject,.sign)
            XCTAssertFalse(d.diagram?.evidence.isEmpty ?? true)
        }
    }
    func testColorsAndPhysicalObjectsAreNotGuessedFromUnrelatedWords() throws {
        let entries=Dictionary(uniqueKeysWithValues:try coverage().decisions.map { ($0.id,$0) })
        XCTAssertEqual(entries["de-b-authored-088"]?.diagram?.subject,.roadLine)
        XCTAssertEqual(entries["de-b-authored-088"]?.diagram?.lineColor,.yellow)
        XCTAssertNil(entries["de-b-authored-088"]?.diagram?.signal)
        XCTAssertEqual(entries["de-b-authored-099"]?.diagram?.subject,.beacon)
        XCTAssertEqual(entries["de-b-authored-099"]?.diagram?.beaconColor,.amber)
        XCTAssertNotEqual(entries["uz-b-authored-384"]?.diagram?.subject,.signal)
        XCTAssertEqual(entries["ru-b-authored-082"]?.diagram?.gateState,.raised)
        XCTAssertNil(entries["uz-b-authored-275"]?.diagram?.gateState)
        XCTAssertEqual(entries["kz-b-authored-023"]?.diagram?.signal,.flashingGreen)
        XCTAssertNil(entries["kz-b-authored-026"]?.diagram?.signal) // No fabricated arrow direction.
        for d in entries.values {
            if let diagram=d.diagram {
                if diagram.subject == .lanes && diagram.laneCount == nil { XCTAssertFalse(diagram.beforeAnswer) }
                if let count=diagram.laneCount { XCTAssertTrue((2...4).contains(count)) }
            }
        }
    }

    func testDriverViewDoesNotMirrorRegulatorLeftAndRight() throws {
        let entries=Dictionary(uniqueKeysWithValues:try coverage().decisions.map { ($0.id,$0) })
        let left=try XCTUnwrap(entries["ru-b-authored-168"]?.diagram),right=try XCTUnwrap(entries["ru-b-authored-170"]?.diagram)
        XCTAssertEqual(left.regulatorFacing,.left);XCTAssertEqual(left.regulatorArms,.rightForward)
        XCTAssertEqual(right.regulatorFacing,.right);XCTAssertEqual(right.regulatorArms,.rightForward)
        let l=try XCTUnwrap(left.regulatorAngle),r=try XCTUnwrap(right.regulatorAngle)
        // Positive screen-y points toward the driver: left shoulder is closest in the left-side view.
        XCTAssertGreaterThan(25*sin(l),0);XCTAssertLessThan(-25*sin(l),0)
        XCTAssertGreaterThan(-25*sin(r),0);XCTAssertLessThan(25*sin(r),0)
        XCTAssertFalse(left.visible(review:false));XCTAssertFalse(right.visible(review:false))
    }

    func testBritainSpecificSymbolsUnitsAndClockwiseCirculation() throws {
        let c=try coverage(),gb=c.decisions.filter { $0.country == "GB" }
        XCTAssertEqual(gb.count,210)
        let byID=Dictionary(uniqueKeysWithValues:gb.map { ($0.id,$0) })
        for (n,feature) in [(16,LearningDiagram.BritishFeature.mixedWhiteSolidNear),(18,.mixedWhiteBrokenNear),(22,.keepLeft),(44,.yellowBox),(49,.roundabout),(52,.miniRoundabout),(57,.zigzag),(71,.redX),(198,.nationalSpeedLimit),(201,.doubleYellow)] {
            let d=try XCTUnwrap(byID[String(format:"gb-b-authored-%03d",n)])
            XCTAssertEqual(d.diagram?.britishFeature,feature);XCTAssertTrue(d.valid)
            XCTAssertFalse(d.diagram?.visible(review:false) ?? true)
        }
        XCTAssertEqual(byID["gb-b-authored-055"]?.diagram?.signal,.flashingYellow)
        XCTAssertEqual(byID["gb-b-authored-056"]?.diagram?.signal,.flashingYellow)
        XCTAssertNil(byID["gb-b-authored-173"]?.diagram?.signal)
        XCTAssertEqual(byID["gb-b-authored-110"]?.diagram?.signal,.redYellow)
        // Start at south: clockwise leads west, north, east, then south.
        let south=LearningDiagram.britishCirclePoint(progress:0)
        let west=LearningDiagram.britishCirclePoint(progress:0.25)
        let north=LearningDiagram.britishCirclePoint(progress:0.5)
        let east=LearningDiagram.britishCirclePoint(progress:0.75)
        XCTAssertGreaterThan(south.y,87);XCTAssertLessThan(west.x,162)
        XCTAssertLessThan(north.y,87);XCTAssertGreaterThan(east.x,162)
        for t in ["30 mph","10 миль/ч","60 миль в час"] { XCTAssertEqual(LearningDiagram.metricTokens(t),[t]) }
        // Nation-specific symbols cannot be reused in continental banks accidentally.
        let d=try XCTUnwrap(byID["gb-b-authored-044"])
        var raw=try JSONSerialization.jsonObject(with:JSONEncoder().encode(d)) as! [String:Any]
        raw["country"]="DE"
        let invalid=try JSONDecoder().decode(QuestionVisualDecision.self,from:JSONSerialization.data(withJSONObject:raw))
        XCTAssertFalse(invalid.valid)
        XCTAssertNil(QuestionVisualCoverage(version:1,excludedCountries:["GB"],decisions:[d]).decision(for:try XCTUnwrap(d.question)))
    }

}
