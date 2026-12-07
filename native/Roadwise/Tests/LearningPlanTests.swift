import XCTest
@testable import RoadwiseCore
final class LearningPlanTests:XCTestCase {
 private func library() throws ->Library {try Library(directory:URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources"))}
 private func result(_ q:BankQuestion,correct:Bool,time:Double,id:String=UUID().uuidString)->BankResult {
  let choice=correct ? q.correct[0] : q.original.options.first { !q.correct.contains($0.id) }!.id
  return .init(id:id,completedAt:time,original:false,answers:[.init(questionID:q.id,fingerprint:q.fingerprint,selected:choice,correct:correct)])
 }
 func testSpacedRepetitionUsesDaysNotRepeatedSameDayAnswers() throws {
  let q=try library().authoredQuestions(country:"GB")[0],start=1800000000000.0
  let first=result(q,correct:true,time:start)
  XCTAssertEqual(PersonalLearning.cards(results:[first],questions:[q])[0].dueAt,start+86400000)
  let again=result(q,correct:true,time:start+1000)
  XCTAssertEqual(PersonalLearning.cards(results:[first,again],questions:[q])[0].streak,1)
  let day2=result(q,correct:true,time:start+86400000)
  XCTAssertEqual(PersonalLearning.cards(results:[first,day2],questions:[q])[0].streak,2)
  let wrong=result(q,correct:false,time:start+86401000)
  XCTAssertEqual(PersonalLearning.due(results:[first,day2,wrong],questions:[q],now:start+86401000).map(\.id),[q.id])
 }
 func testDailyPlanHasBreadthAndDoesNotLeakCountriesOrStaleAnswers() throws {
  let l=try library(),gb=l.authoredQuestions(country:"GB"),de=l.authoredQuestions(country:"DE")
  let output=PersonalLearning.daily(results:[],questions:gb)
  XCTAssertEqual(output.count,10);XCTAssertEqual(Set(output.map(\.id)).count,10);XCTAssertGreaterThan(Set(output.compactMap(\.topic)).count,5)
  let foreign=result(de[0],correct:false,time:1800000000000)
  XCTAssertTrue(PersonalLearning.due(results:[foreign],questions:gb,now:1800000000000).isEmpty)
  let stale=BankResult(id:UUID().uuidString,completedAt:1800000000000,original:false,answers:[.init(questionID:gb[0].id,fingerprint:"retired",selected:gb[0].correct[0],correct:false)])
  XCTAssertTrue(PersonalLearning.cards(results:[stale],questions:gb).isEmpty)
 }
 func testHistoryMergeIsImmutableAndRetryIdempotent() throws {
  let q=try library().authoredQuestions(country:"GB")[0],a=result(q,correct:true,time:1800000000000)
  XCTAssertEqual(try BankMerge.merge([a],[a]).count,1)
  XCTAssertThrowsError(try BankMerge.merge([a],[result(q,correct:false,time:a.completedAt,id:a.id)]))
 }
 func testExamDeadlineAndUnansweredAreRealErrors() throws {
  let l=try library(),qs=Array(l.authoredQuestions(country:"GB").prefix(2))
  var attempt=TimedAttempt(country:"GB",questions:qs,minutes:57,ownerID:"account-a",now:100)
  XCTAssertTrue(attempt.valid(questions:l.allBankQuestions));XCTAssertEqual(attempt.remaining(now:100),3420);XCTAssertEqual(attempt.remaining(now:4000),0)
  attempt.selections[qs[0].id]=qs[0].correct[0];attempt.flagged.insert(qs[1].id)
  XCTAssertEqual(attempt.responses().filter(\.correct).count,1)
  let result=BankResult(id:attempt.id,completedAt:1800000000000,original:false,answers:attempt.responses(),mode:"exam",totalQuestions:2,duration:3420)
  XCTAssertTrue(result.valid(questions:qs));XCTAssertFalse(BankResult(id:result.id,completedAt:result.completedAt,original:false,answers:result.answers).valid(questions:qs))
  let restored=try JSONDecoder().decode(TimedAttempt.self,from:JSONEncoder().encode(attempt))
  XCTAssertEqual(restored.ownerID,"account-a");XCTAssertEqual(restored.flagged,attempt.flagged);XCTAssertEqual(restored.deadline,attempt.deadline)
  attempt.selections[qs[0].id]="fake";XCTAssertFalse(attempt.valid(questions:l.allBankQuestions))
 }
 func testSourceTracingRejectsReverseAndCornerCuts() throws {
  let l=try library(),url=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources/question-scenes.json")
  let c=try JSONDecoder().decode(QuestionVisualCatalogue.self,from:Data(contentsOf:url))
  for scene in c.scenes {
   guard let trace=SceneTrace(scene:scene) else { continue }
   XCTAssertTrue(trace.matches(trace.points),scene.id)
   XCTAssertFalse(trace.matches(Array(trace.points.reversed())),scene.id)
   if scene.kind == .leftTurn { XCTAssertFalse(trace.matches([trace.points.first!,trace.points.last!]),scene.id) }
  }
  let coverageURL=url.deletingLastPathComponent().appendingPathComponent("question-visual-coverage.json")
  let coverage=try JSONDecoder().decode(QuestionVisualCoverage.self,from:Data(contentsOf:coverageURL))
  let q=l.authoredQuestions(country:"GB").first { $0.id=="gb-b-authored-049" }!
  let trace=try XCTUnwrap(SceneTrace(diagram:coverage.decision(for:q)!.diagram!,country:"GB"))
  XCTAssertTrue(trace.matches(trace.points));XCTAssertFalse(trace.matches(Array(trace.points.reversed())))
  XCTAssertFalse(trace.matches([trace.points.first!,trace.points.last!]))
 }
 func testPolishExtractExamUsesExactWeightsAndWallClockPhases() throws {
  let l=try library(),qs=try XCTUnwrap(ExamFactory.poland(l.availableQuestions))
  XCTAssertEqual(qs.count,32);XCTAssertEqual(qs.reduce(0,{$0+$1.points}),74)
  XCTAssertEqual(qs.prefix(20).filter{$0.section=="PODSTAWOWY"}.count,20)
  XCTAssertEqual(qs.prefix(20).filter{$0.points==3}.count,10)
  XCTAssertEqual(qs.prefix(20).filter{$0.points==2}.count,6)
  XCTAssertEqual(qs.prefix(20).filter{$0.points==1}.count,4)
  XCTAssertEqual(qs.suffix(12).filter{$0.points==3}.count,6)
  var attempt=TimedAttempt(country:"PL",questions:qs,minutes:25,ownerID:"account",now:100)
  XCTAssertTrue(attempt.valid(questions:l.allBankQuestions));XCTAssertTrue(attempt.reading)
  attempt.catchUpPolish(now:121);XCTAssertFalse(attempt.reading);XCTAssertEqual(attempt.phaseRemaining(now:121),14)
  attempt.catchUpPolish(now:136);XCTAssertEqual(attempt.position,1);XCTAssertTrue(attempt.reading)
  attempt.catchUpPolish(now:1400);XCTAssertEqual(attempt.position,32)
  XCTAssertFalse(attempt.responses().contains(where:{$0.correct}))
  XCTAssertEqual(attempt.weightedScore,0)
  XCTAssertNil(ExamFactory.poland(Array(l.availableQuestions.prefix(5))))
 }


 func testMasteryNeedsSeparateDaysAndMistakeResetsIt() throws {
  let q=try library().authoredQuestions(country:"DE")[0],t=1800000000000.0
  let first=result(q,correct:true,time:t)
  XCTAssertEqual(PersonalLearning.topics(results:[first,result(q,correct:true,time:t+1000)],questions:[q])[0].retained,0)
  let next=result(q,correct:true,time:t+86400000)
  XCTAssertEqual(PersonalLearning.topics(results:[first,next],questions:[q])[0].retained,1)
  XCTAssertEqual(PersonalLearning.topics(results:[first,next,result(q,correct:false,time:t+86401000)],questions:[q])[0].retained,0)
 }
 func testStudyCheckpointRoundtripAndAccountCountryRevisionGuards() throws {
  let qs=Array(try library().authoredQuestions(country:"DE").prefix(3))
  var d=StudySessionDraft(owner:"a",country:"DE",questionIDs:qs.map(\.id),fingerprints:qs.map(\.fingerprint),lessonID:nil,mode:"review")
  d.selection=qs[0].correct[0];d.responses=[.init(questionID:qs[0].id,fingerprint:qs[0].fingerprint,selected:d.selection!,correct:true)]
  XCTAssertTrue(d.valid(owner:"a",questions:qs));XCTAssertTrue(d.checked)
  XCTAssertFalse(d.valid(owner:"b",questions:qs))
  XCTAssertEqual(try JSONDecoder().decode(StudySessionDraft.self,from:JSONEncoder().encode(d)),d)
  d.index=1;d.selection=nil;XCTAssertFalse(d.checked);XCTAssertTrue(d.valid(owner:"a",questions:qs))
  let stale=StudySessionDraft(owner:"a",country:"DE",questionIDs:qs.map(\.id),fingerprints:["old","old","old"],lessonID:nil,mode:nil)
  XCTAssertFalse(stale.valid(owner:"a",questions:qs))
  let cross=StudySessionDraft(owner:"a",country:"GB",questionIDs:qs.map(\.id),fingerprints:qs.map(\.fingerprint),lessonID:nil,mode:nil)
  XCTAssertFalse(cross.valid(owner:"a",questions:qs))
 }
 func testStudyCheckpointRejectsForgedAnswerAndInvalidCursor() throws {
  let qs=Array(try library().authoredQuestions(country:"PL").prefix(2))
  var d=StudySessionDraft(owner:"a",country:"PL",questionIDs:qs.map(\.id),fingerprints:qs.map(\.fingerprint),lessonID:nil,mode:nil)
  d.responses=[.init(questionID:qs[0].id,fingerprint:qs[0].fingerprint,selected:qs[0].correct[0],correct:false)];d.selection=qs[0].correct[0]
  XCTAssertFalse(d.valid(owner:"a",questions:qs))
  d.responses=[];d.index=2;XCTAssertFalse(d.valid(owner:"a",questions:qs))
 }
 func testRoadCheckpointRetainsCompletedQuestionsAndRejectsOtherOwner() throws {
  let c=try library().curriculum,l=c.lessons[0]
  var d=RoadLessonDraft(owner:"a",version:c.version,kind:"lesson",title:l.title,lesson:l.id,exerciseIDs:l.exercises.map(\.id))
  d.theoryPage=0;XCTAssertTrue(d.valid(owner:"a",curriculum:c))
  d.theoryPage=l.theory.count;XCTAssertFalse(d.valid(owner:"a",curriculum:c))
  d.theoryPage=nil;d.outcomes=[.init(id:l.exercises[0].id,correct:false)]
  XCTAssertTrue(d.valid(owner:"a",curriculum:c));XCTAssertFalse(d.valid(owner:"b",curriculum:c))
  d.outcomes=[.init(id:"not-a-question",correct:true)];XCTAssertFalse(d.valid(owner:"a",curriculum:c))
 }

 func testBundledShortReviewTemplateAndLegacyRetention() throws {
  let dir=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
  XCTAssertEqual(TranslationCatalog(directory:dir).render("Короткое повторение · 5",language:.en),"Quick review · 5")
  let c=try library().curriculum,q=c.exercises[0],t=1800000000000.0
  func e(_ offset:Double,_ correct:Bool)->LearningEvent { .init(id:UUID().uuidString,kind:"review",lessonId:nil,version:c.version,completedAt:t+offset,day:Learning.day(Date(timeIntervalSince1970:(t+offset)/1000)),answers:[.init(id:q.id,correct:correct)]) }
  let first=e(0,true)
  XCTAssertTrue(Learning.retained([first,e(1000,true)]).isEmpty)
  XCTAssertEqual(Learning.retained([first,e(86400000,true)]),[q.id])
  XCTAssertTrue(Learning.retained([first,e(86400000,true),e(86401000,false)]).isEmpty)
 }
}
