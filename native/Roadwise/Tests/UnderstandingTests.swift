import XCTest
@testable import RoadwiseCore

final class UnderstandingTests:XCTestCase {
    private func library()throws->Library { try .init(directory:URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")) }
    private func sample()throws->UnderstandingCourse {
        let q=try library().authoredQuestions(country:"DE")[0]
        let choices=[AnswerOption(id:"a",label:"A"),.init(id:"b",label:"B"),.init(id:"c",label:"C")]
        let reasons=[AnswerOption(id:"r1",label:"Rule"),.init(id:"r2",label:"Colour"),.init(id:"r3",label:"Arrival")]
        let roles=["worked","practice","transfer","transfer"]
        let cases=roles.enumerated().map { n,role in
            let t=UnderstandingText(prompt:"Case \(n)",options:choices,explanation:"Why",reasonPrompt:"Reason?",reasonOptions:reasons)
            return UnderstandingCase(id:"de-understanding-\(n)",conceptID:"de-test",baseQuestionID:q.id,baseFingerprint:q.fingerprint,role:role,prompt:t.prompt,options:choices,correct:["b"],explanation:t.explanation,reasonPrompt:t.reasonPrompt,reasonOptions:reasons,correctReason:"r1",sourceURL:q.sourceURL!,rulePoints:q.rulePoints!,scene:nil,translations:Dictionary(uniqueKeysWithValues:AppLanguage.allCases.filter{$0 != .ru}.map{($0.rawValue,t)}))
        }
        return .init(country:"DE",version:"test",reviewStatus:"draft-not-expert-reviewed",cases:cases,concepts:[.init(id:"de-test",title:"Test",translations:Dictionary(uniqueKeysWithValues:AppLanguage.allCases.filter{$0 != .ru}.map{($0.rawValue,"Test")}))])
    }
    private func response(_ c:UnderstandingCase,owner:String="alice",time:Double=1000,reason:String="r1")->UnderstandingResponse { .init(id:UUID().uuidString,owner:owner,country:"DE",caseID:c.id,fingerprint:c.fingerprint,decision:"b",reason:reason,mode:c.role,completedAt:time) }
    func testCorrectActionWithWrongReasonDoesNotPass()throws {
        let c=try sample().cases[1]
        XCTAssertFalse(c.grade(decision:"b",reason:"r2"));XCTAssertFalse(c.grade(decision:"a",reason:"r1"));XCTAssertTrue(c.grade(decision:"b",reason:"r1"))
    }
    func testInitialSequenceAndImmediateRetryKeepDelayedCaseUnseen()throws {
        let course=try sample(),initial=UnderstandingProgress.nextCases(concept:"de-test",course:course,records:[],review:false)
        XCTAssertEqual(initial.map(\.id),Array(course.cases.prefix(3)).map(\.id))
        let records=[response(course.cases[1]),response(course.cases[2],time:2000)]
        let early=UnderstandingProgress.nextCases(concept:"de-test",course:course,records:records,review:true,now:3000)
        XCTAssertFalse(early.map(\.id).contains(course.cases[3].id))
        let delayed=UnderstandingProgress.nextCases(concept:"de-test",course:course,records:records,review:true,now:86403000)
        XCTAssertEqual(delayed.map(\.id),[course.cases[3].id])
    }
    func testRetriedKnownQuestionCannotInflateFirstTransferSuccess()throws {
        let course=try sample(),c=course.cases[2]
        let wrong=response(c,time:1000,reason:"r2"),right=response(c,time:2000)
        XCTAssertEqual(UnderstandingProgress.firstTransferSuccesses(course:course,records:[wrong,right]),0)
        XCTAssertEqual(UnderstandingProgress.firstTransferSuccesses(course:course,records:[right]),1)
    }
    func testWorkedExampleCannotBecomeIndependentEvidence()throws {
        let course=try sample()
        let r=response(course.cases[0])
        XCTAssertFalse(r.matches(course.cases[0]));XCTAssertTrue(UnderstandingProgress.current([r],course:course).isEmpty)
    }
    func testHistoryIsAccountScopedAndCorruptionNeverOverwritten()throws {
        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString),store=UnderstandingStore(directory:dir),course=try sample()
        addTeardownBlock{try? FileManager.default.removeItem(at:dir)}
        let r=response(course.cases[1]);_ = try store.append(r,course:course)
        XCTAssertEqual(try store.load(owner:"alice"),[r]);XCTAssertTrue(try store.load(owner:"bob").isEmpty)
        XCTAssertEqual(try store.append(r,course:course),[r])
        let corrupt=Data("keep damaged history".utf8);try corrupt.write(to:store.file(owner:"alice"))
        XCTAssertThrowsError(try store.append(response(course.cases[2]),course:course));XCTAssertEqual(try Data(contentsOf:store.file(owner:"alice")),corrupt)
    }
    func testDraftRejectsOtherOwnerAndWrongRevision()throws {
        let course=try sample(),cs=Array(course.cases.prefix(3))
        let good=UnderstandingDraft(id:UUID().uuidString,owner:"alice",country:"DE",conceptID:"de-test",caseIDs:cs.map(\.id),fingerprints:cs.map(\.fingerprint),mode:"learn")
        XCTAssertTrue(good.valid(owner:"alice",course:course));XCTAssertFalse(good.valid(owner:"bob",course:course))
        let bad=UnderstandingDraft(id:good.id,owner:good.owner,country:good.country,conceptID:good.conceptID,caseIDs:good.caseIDs,fingerprints:["changed"]+Array(good.fingerprints.dropFirst()),mode:"learn")
        XCTAssertFalse(bad.valid(owner:"alice",course:course))
    }
    func testContextualTheoryFindsTheActualQuestionAndKeepsItsConditions()throws {
        let q=try library().authoredQuestions(country:"BY")[0]
        XCTAssertEqual(ContextualTheory.example(paragraph:q.explanation!,questions:[q])?.original.prompt,q.original.prompt)
        XCTAssertNil(ContextualTheory.example(paragraph:"Independent overview",questions:[q]))
    }
    func testEveryShippedCountryHasCompleteUnderstandingGroupsAndLanguages()throws {
        let l=try library()
        XCTAssertEqual(Set(l.understanding.keys),LearningPreferences.countries)
        for (country,course) in l.understanding {
            XCTAssertTrue(course.valid(questions:l.authoredQuestions(country:country)))
            XCTAssertGreaterThanOrEqual(course.conceptIDs.count,6)
        }
        XCTAssertEqual(l.availableQuestions.count,187) // Official catalogue remains separate.
    }
    func testEvidenceSeparatesFirstExposureAndNeverExportsAccountOrExactDate()throws {
        let course=try sample(),c=course.cases[2],a=response(c,owner:"private-account",time:1790000000000,reason:"r2"),b=response(c,owner:"private-account",time:1790086400000)
        let evidence=UnderstandingEvidence.make(course:course,records:[a,b])
        XCTAssertEqual(evidence.entries.map(\.firstCompletedAttempt),[true,false]);XCTAssertEqual(evidence.entries.map(\.hoursSinceFirstStudy),[0,24])
        XCTAssertEqual(evidence.entries.map(\.actionCorrect),[true,true]);XCTAssertEqual(evidence.entries.map(\.reasonCorrect),[false,true])
        XCTAssertFalse(evidence.json.contains("private-account"));XCTAssertFalse(evidence.json.contains("1790000000000"));XCTAssertFalse(evidence.json.contains(a.id))
    }
    func testResponseCommitSurvivesFailureToUpdateDraft()throws {
        let course=try sample(),c=course.cases[1],record=response(c)
        var draft=UnderstandingDraft(id:UUID().uuidString,owner:record.owner,country:"DE",conceptID:"de-test",caseIDs:[c.id],fingerprints:[c.fingerprint],mode:"learn")
        draft.responseID=record.id
        let restored=draft.reconciled(records:[record],course:course)
        XCTAssertTrue(restored.checked);XCTAssertEqual(restored.decision,record.decision);XCTAssertEqual(restored.reason,record.reason)
        let foreign=response(c,owner:"bob")
        draft.responseID=foreign.id;XCTAssertFalse(draft.reconciled(records:[foreign],course:course).checked)
    }
    func testPartialCorrectPracticeCanResumeWithoutExposingDelayedCase()throws {
        let course=try sample(),record=response(course.cases[1])
        let next=UnderstandingProgress.nextCases(concept:"de-test",course:course,records:[record],review:true,now:2000)
        XCTAssertEqual(next.map(\.id),[course.cases[2].id]);XCTAssertFalse(next.isEmpty)
    }
    func testDailyGoalCountsOnlyDistinctCurrentCasesInTheSelectedCountry()throws {
        let course=try sample(),now=Date(timeIntervalSince1970:200000),c=course.cases[1]
        let first=response(c,time:now.timeIntervalSince1970*1000),retry=response(c,time:now.timeIntervalSince1970*1000+1000)
        let retired=UnderstandingResponse(id:UUID().uuidString,owner:first.owner,country:"DE",caseID:c.id,fingerprint:String(repeating:"0",count:64),decision:"b",reason:"r1",mode:"review",completedAt:first.completedAt)
        XCTAssertEqual(UnderstandingProgress.answeredToday(course:course,records:[first,retry,retired],now:now),1)
        XCTAssertEqual(UnderstandingProgress.answeredToday(course:course,records:[retired],now:now),0)
    }
    func testLongPauseInsideInitialLessonCannotExposeDelayedCaseImmediatelyAfterFeedback()throws {
        let course=try sample(),practice=response(course.cases[1],time:1000),transfer=response(course.cases[2],time:90001000)
        let records=[practice,transfer],now=90002000.0
        XCTAssertFalse(UnderstandingProgress.nextCases(concept:"de-test",course:course,records:records,review:true,now:now).contains{$0.id==course.cases[3].id})
        XCTAssertEqual(UnderstandingProgress.dueAt(concept:"de-test",course:course,records:records),transfer.completedAt+86400000)
        XCTAssertTrue(UnderstandingProgress.dueConcepts(course:course,records:records,now:now).isEmpty)
    }
    func testChangedTranslationRetiresEvidenceButPreservesRecords()throws {
        let course=try sample(),c=course.cases[1],record=response(c)
        var translations=c.translations
        translations["en"] = .init(prompt:"Changed condition",options:c.options,explanation:c.explanation,reasonPrompt:c.reasonPrompt,reasonOptions:c.reasonOptions)
        let changed=UnderstandingCase(id:c.id,conceptID:c.conceptID,baseQuestionID:c.baseQuestionID,baseFingerprint:c.baseFingerprint,role:c.role,prompt:c.prompt,options:c.options,correct:c.correct,explanation:c.explanation,reasonPrompt:c.reasonPrompt,reasonOptions:c.reasonOptions,correctReason:c.correctReason,sourceURL:c.sourceURL,rulePoints:c.rulePoints,scene:c.scene,translations:translations)
        XCTAssertNotEqual(changed.fingerprint,c.fingerprint);XCTAssertFalse(record.matches(changed));XCTAssertTrue(record.matches(c))
    }
    func testLaterCorrectCaseDoesNotHideAnEarlierUnresolvedMistake()throws {
        let course=try sample(),wrong=response(course.cases[1],time:1000,reason:"r2"),right=response(course.cases[2],time:2000)
        let records=[wrong,right]
        XCTAssertEqual(UnderstandingProgress.dueAt(concept:"de-test",course:course,records:records),1000)
        XCTAssertEqual(UnderstandingProgress.nextCases(concept:"de-test",course:course,records:records,review:true,now:90000000).map(\.id),[course.cases[1].id])
        XCTAssertEqual(UnderstandingProgress.dueConcepts(course:course,records:records,now:3000),["de-test"])
        XCTAssertTrue(UnderstandingProgress.hasUnresolvedMistake(concept:"de-test",course:course,records:records))
        XCTAssertFalse(UnderstandingProgress.hasUnresolvedMistake(concept:"de-test",course:course,records:[right]))
    }
}
