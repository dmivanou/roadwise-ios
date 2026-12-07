import XCTest
@testable import RoadwiseCore

final class LearningUXTests:XCTestCase {
    private func library() throws -> Library { try Library(directory:URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")) }
    private func temporary()throws->URL { let url=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString);try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true);addTeardownBlock { try? FileManager.default.removeItem(at:url) };return url }
    func testDraftsCoexistAndReplaceOnlyTheirOwnContext()throws {
        let directory=try temporary(),legacy=directory.appendingPathComponent("study.json")
        let archive=DraftArchive<DrivingNote>(directory:directory,prefix:"study",legacy:legacy)
        var a=DrivingNote();a.text="lesson A";var b=DrivingNote();b.text="lesson B"
        try archive.save(a,context:"lesson-A");try archive.save(b,context:"lesson-B")
        a.text="resumed A";try archive.save(a,context:"lesson-A")
        XCTAssertEqual(archive.values().count,2);XCTAssertEqual(Set(archive.values().map(\.text)),["resumed A","lesson B"])
        try archive.remove { $0.id==a.id };XCTAssertEqual(archive.values().map(\.id),[b.id])
    }
    func testLegacyAndCorruptDraftsAreRetainedUntilExplicitRemoval()throws {
        let directory=try temporary(),legacy=directory.appendingPathComponent("study.json"),corrupt=directory.appendingPathComponent("study-corrupt.json")
        let archive=DraftArchive<DrivingNote>(directory:directory,prefix:"study",legacy:legacy),note=DrivingNote()
        try JSONEncoder().encode(note).write(to:legacy);try Data("not JSON".utf8).write(to:corrupt)
        XCTAssertEqual(archive.files().count,2);XCTAssertEqual(archive.values().count,1)
        try archive.remove { $0.id==note.id }
        XCTAssertTrue(FileManager.default.fileExists(atPath:corrupt.path));XCTAssertEqual(archive.files().count,1)
    }
    func testCorruptAndRetiredContextAreBackedUpBeforeReplacement()throws {
        let directory=try temporary(),archive=DraftArchive<Int>(directory:directory,prefix:"draft",legacy:directory.appendingPathComponent("draft.json"))
        try archive.save(1,context:"same")
        try archive.save(2,context:"same",retainingPreviousWhen:{$0==1})
        XCTAssertEqual(Set(archive.values()),[1,2]);XCTAssertEqual(archive.files().count,2)
        let current=try XCTUnwrap(archive.files().first { !$0.lastPathComponent.contains("retired") });try Data("bad".utf8).write(to:current)
        try archive.save(3,context:"same")
        XCTAssertEqual(archive.files().count,3);XCTAssertEqual(Set(archive.values()),[1,3])
    }
    func testDraftLimitNeverDeletesWorkAndStillAllowsResume()throws {
        let directory=try temporary(),archive=DraftArchive<Int>(directory:directory,prefix:"draft",legacy:directory.appendingPathComponent("draft.json"))
        for i in 0..<64 { try archive.save(i,context:String(i)) }
        XCTAssertThrowsError(try archive.save(64,context:"64"));try archive.save(100,context:"0")
        XCTAssertEqual(archive.values().count,64);XCTAssertTrue(archive.values().contains(100))
    }
    func testTheoryPaginationPreservesEverySourceParagraphAndItsOffset() {
        let input=["a","b","c",String(repeating:"x",count:650),"d","e"]
        let steps=TheoryStep.make(input)
        XCTAssertEqual(steps.map(\.range),[0..<3,3..<4,4..<6]);XCTAssertEqual(steps.flatMap { Array($0.range) },Array(input.indices));XCTAssertTrue(TheoryStep.make([]).isEmpty)
    }
    func testTwentyQuestionLessonHasFourIntermediateStopsAndNoDroppedQuestions() {
        var ranges: [Range<Int>] = []
        for index in stride(from: 0, to: 20, by: 4) {
            let part = StudyChunk(total: 20, index: index)
            ranges.append(part.range)
            XCTAssertEqual(part.number, index / 4 + 1)
            XCTAssertEqual(part.count, 5)
            XCTAssertEqual(part.remaining, 20 - part.range.upperBound)
        }
        XCTAssertEqual(ranges.flatMap(Array.init), Array(0..<20))
        XCTAssertEqual((0...20).filter { StudyChunk.isStoppingPoint(after: $0, total: 20) }, [4, 8, 12, 16])
    }
    func testChunkRestoreAtSavedNextIndexDoesNotReplayPreviousPart() {
        let beforeStop = StudyChunk(total: 20, index: 3)
        let savedNextIndex = 4
        let resumed = StudyChunk(total: 20, index: savedNextIndex)
        XCTAssertEqual(beforeStop.range, 0..<4)
        XCTAssertEqual(resumed.range, 4..<8)
        XCTAssertEqual(resumed.number, 2)
        XCTAssertEqual(StudyChunk(total: 20, index: 6), resumed)
        XCTAssertEqual(StudyChunk(total: 20, index: 7).remaining, 12)
    }
    func testChunkBoundaryDraftRoundTripKeepsFullQuestionSetAndResumesUnchecked() throws {
        let bank = try XCTUnwrap(library().authoredBank(country: "DE"))
        let lesson = try XCTUnwrap(bank.lessons.first { $0.questionIDs.count > 4 })
        let questions = try lesson.questionIDs.map { id in try XCTUnwrap(bank.questions.first { $0.id == id }) }
        var draft = StudySessionDraft(owner: "alice", country: "DE", questionIDs: questions.map(\.id),
            fingerprints: questions.map(\.fingerprint), lessonID: lesson.id, mode: nil)
        draft.responses = questions.prefix(4).map { q in
            BankResponse(questionID: q.id, fingerprint: q.fingerprint, selected: q.correct[0], correct: true)
        }
        // Immediately after checking question 4, before advancing, the existing checked state is valid.
        draft.index = 3; draft.selection = draft.responses.last?.selected
        XCTAssertTrue(draft.checked)
        XCTAssertTrue(draft.valid(owner: "alice", questions: questions))
        // The checkpoint stores the next unanswered index, not a truncated four-question lesson.
        draft.index = 4; draft.selection = nil
        let resumed = try JSONDecoder().decode(StudySessionDraft.self, from: JSONEncoder().encode(draft))
        XCTAssertTrue(resumed.valid(owner: "alice", questions: questions))
        XCTAssertFalse(resumed.checked)
        XCTAssertNil(resumed.selection)
        XCTAssertEqual(resumed.questionIDs, lesson.questionIDs)
        XCTAssertEqual(resumed.responses.map(\.questionID), Array(lesson.questionIDs.prefix(4)))
        XCTAssertEqual(resumed.responses.filter(\.correct).count, 4)
        XCTAssertEqual(StudyChunk(total: resumed.questionIDs.count, index: resumed.index).number, 2)
        XCTAssertFalse(resumed.valid(owner: "bob", questions: questions))
    }
    func testShortAndPartialFinalPartsUseExistingFinalResult() {
        let single = StudyChunk(total: 1, index: 0)
        XCTAssertEqual(single.range, 0..<1)
        XCTAssertEqual(single.number, 1)
        XCTAssertEqual(single.count, 1)
        XCTAssertEqual(single.remaining, 0)
        XCTAssertFalse(StudyChunk.isStoppingPoint(after: 1, total: 1))
        XCTAssertFalse(StudyChunk.isStoppingPoint(after: 4, total: 4))
        let last = StudyChunk(total: 6, index: 4)
        XCTAssertEqual(last.range, 4..<6)
        XCTAssertEqual(last.count, 2)
        XCTAssertEqual(last.remaining, 0)
        XCTAssertTrue(StudyChunk.isStoppingPoint(after: 4, total: 6))
        XCTAssertFalse(StudyChunk.isStoppingPoint(after: 6, total: 6))
        XCTAssertEqual(StudyChunk(total: 6, index: 6).number, 0)
        XCTAssertTrue(StudyChunk(total: 6, index: 6).range.isEmpty)
    }
    func testChunkInvalidBoundsStayFiniteAndCannotInventCompletion() {
        XCTAssertEqual(StudyChunk(total: 0, index: 0).range, 0..<0)
        XCTAssertEqual(StudyChunk(total: -1, index: 3).count, 0)
        XCTAssertEqual(StudyChunk(total: 3, index: -1).range, 0..<3)
        XCTAssertEqual(StudyChunk(total: 3, index: 1, size: 0).range, 1..<2)
        XCTAssertFalse(StudyChunk.isStoppingPoint(after: 0, total: 20))
        XCTAssertFalse(StudyChunk.isStoppingPoint(after: -4, total: 20))
        XCTAssertFalse(StudyChunk.isStoppingPoint(after: 24, total: 20))
        XCTAssertEqual(StudyChunk(total: Int.max, index: Int.max - 1).range.upperBound, Int.max)
    }
    func testSceneFitRoundTripAcrossAspectRatiosAndRejectsLetterbox() {
        for (width,height) in [(390.0,180.0),(320,500),(700,200)] {
            let fit=SceneFit(width:width,height:height),p=RoadPoint(x:175,y:120)
            let back=fit.source(fit.screen(p));XCTAssertEqual(back?.x,p.x);XCTAssertEqual(back?.y,p.y)
        }
        XCTAssertNil(SceneFit(width:320,height:500).source(.init(x:160,y:10)))
    }
    func testStreakIncludesBothBanksAndLegacyLessonsInLocalDays()throws {
        var calendar=Calendar(identifier:.gregorian);calendar.timeZone=TimeZone(secondsFromGMT:6*3600)!
        func date(_ day:Int)->Date { calendar.date(from:DateComponents(year:2026,month:10,day:day,hour:0,minute:10))! }
        let q=try library().authoredQuestions(country:"GB")[0]
        func result(_ day:Int)->BankResult { .init(id:UUID().uuidString,completedAt:date(day).timeIntervalSince1970*1000,original:false,answers:[.init(questionID:q.id,fingerprint:q.fingerprint,selected:q.correct[0],correct:true)]) }
        let event=LearningEvent(id:UUID().uuidString,kind:"lesson",lessonId:"de-right",version:"1",completedAt:date(7).timeIntervalSince1970*1000,day:"2026-10-06",answers:[])
        XCTAssertEqual(StudyActivity.streak(events:[event],results:[result(6),result(8)],now:date(8),calendar:calendar),3)
        XCTAssertEqual(StudyActivity.streak(events:[event],results:[result(6)],now:date(8),calendar:calendar),2)
        XCTAssertEqual(StudyActivity.streak(events:[event],results:[],now:date(10),calendar:calendar),0)
    }
    func testUnderstandingOnlyDayMaintainsStudyStreakAndDeduplicatesDays() throws {
        let library = try library(), course = try XCTUnwrap(library.understanding["DE"])
        let item = try XCTUnwrap(course.cases.first { $0.role == "practice" })
        var calendar = Calendar(identifier: .gregorian); calendar.timeZone = TimeZone(secondsFromGMT: 6 * 3600)!
        func date(_ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 10, day: day, hour: 0, minute: 10))! }
        func record(_ day: Int) -> UnderstandingResponse {
            .init(id: UUID().uuidString, owner: "alice", country: "DE", caseID: item.id, fingerprint: item.fingerprint,
                  decision: item.correct[0], reason: item.correctReason, mode: "practice", completedAt: date(day).timeIntervalSince1970 * 1000)
        }
        let records = [record(6), record(7), record(7), record(8)]
        XCTAssertEqual(StudyActivity.streak(events: [], results: [], understandingResponses: records,
            owner: "alice", courses: [course], now: date(8), calendar: calendar), 3)
        XCTAssertEqual(StudyActivity.streak(events: [], results: [], understandingResponses: records,
            owner: "alice", courses: [course], now: date(9), calendar: calendar), 3)
        XCTAssertEqual(StudyActivity.streak(events: [], results: [], understandingResponses: records,
            owner: "alice", courses: [course], now: date(10), calendar: calendar), 0)
        let event = LearningEvent(id: UUID().uuidString, kind: "lesson", lessonId: "de-right", version: "1",
            completedAt: date(8).timeIntervalSince1970 * 1000, day: "2026-10-08", answers: [])
        XCTAssertEqual(StudyActivity.streak(events: [event], results: [], understandingResponses: records,
            owner: "alice", courses: [course], now: date(8), calendar: calendar), 3)
    }
    func testHistoricalStudyDaySurvivesRevisionWithoutGrantingCurrentMastery() throws {
        let course = try XCTUnwrap(library().understanding["DE"])
        let item = try XCTUnwrap(course.cases.first { $0.role == "practice" }), now = Date()
        func record(owner: String = "alice", fingerprint: String? = nil, caseID: String? = nil, id: String = UUID().uuidString) -> UnderstandingResponse {
            .init(id: id, owner: owner, country: "DE", caseID: caseID ?? item.id, fingerprint: fingerprint ?? item.fingerprint,
                decision: item.correct[0], reason: item.correctReason, mode: "practice", completedAt: now.timeIntervalSince1970 * 1000)
        }
        let old = record(fingerprint: String(repeating: "0", count: 64))
        XCTAssertEqual(StudyActivity.streak(events: [], results: [], understandingResponses: [old], owner: "alice", courses: [course], now: now), 1)
        XCTAssertTrue(UnderstandingProgress.current([old], course: course).isEmpty)
        XCTAssertEqual(UnderstandingHistory.revisedConceptIDs([old], owner: "alice", course: course), [item.conceptID])
        // A newly completed current revision clears the notice without erasing old activity.
        XCTAssertTrue(UnderstandingHistory.revisedConceptIDs([old, record()], owner: "alice", course: course).isEmpty)
        let invalid = [record(owner: "bob"), record(caseID: "unknown-case"), record(id: "invalid-uuid"), record(fingerprint: "invalid")]
        XCTAssertTrue(UnderstandingHistory.revisedConceptIDs(invalid, owner: "alice", course: course).isEmpty)
        XCTAssertEqual(StudyActivity.streak(events: [], results: [], understandingResponses: invalid, owner: "alice", courses: [course], now: now), 0)
        XCTAssertEqual(StudyActivity.streak(events: [], results: [], understandingResponses: [record()], courses: [course], now: now), 0)
        XCTAssertEqual(StudyActivity.streak(events: [], results: [], understandingResponses: [record()], owner: "alice", now: now), 0)
        let worked = try XCTUnwrap(course.cases.first { $0.role == "worked" })
        XCTAssertEqual(StudyActivity.streak(events: [], results: [], understandingResponses: [record(caseID: worked.id)], owner: "alice", courses: [course], now: now), 0)
    }
    func testDayFollowsExplicitTimeZoneAtMidnight() {
        let d=Date(timeIntervalSince1970:1791417600)
        XCTAssertNotEqual(Learning.day(d,timeZone:TimeZone(secondsFromGMT:-6*3600)!),Learning.day(d,timeZone:TimeZone(secondsFromGMT:6*3600)!))
    }
    func testDailyGoalCanBeMetWithoutMandatoryNewLesson()throws {
        let bank=try XCTUnwrap(library().authoredBank(country:"DE")),questions=Array(bank.questions.prefix(10)),now=Date()
        let result=BankResult(id:UUID().uuidString,completedAt:now.timeIntervalSince1970*1000,original:false,answers:questions.map { .init(questionID:$0.id,fingerprint:$0.fingerprint,selected:$0.correct[0],correct:true) })
        let agenda=DailyAgenda.make(bank:bank,results:[result],goal:StudyGoal(),now:now)
        XCTAssertTrue(agenda.done);XCTAssertTrue(agenda.questions.isEmpty)
    }
    func testQuestionFallbackIsWholeTextAndNeverClaimsTranslation()throws {
        let l=try library(),q=l.authoredQuestions(country:"DE")[0],directory=try temporary()
        let partial=LanguagePackage(language:"en",reviewStatus:"test",strings:[q.original.prompt:"Translated prompt"],templates:[])
        try JSONEncoder().encode(partial).write(to:directory.appendingPathComponent("locale-en.json"))
        let r=ResolvedQuestionText.resolve(q,translation:nil,language:.en,preferOriginal:false,catalog:TranslationCatalog(directory:directory))
        XCTAssertTrue(r.fallback);XCTAssertFalse(r.translated);XCTAssertEqual(r.text.prompt,q.original.prompt)
        let pl=l.availableQuestions[0],invalid=BankTranslation(sourceFingerprint:"changed",prompt:"Wrong revision",options:pl.original.options)
        let original=ResolvedQuestionText.resolve(pl,translation:invalid,language:.ru,preferOriginal:false,catalog:TranslationCatalog(directory:directory))
        XCTAssertTrue(original.fallback);XCTAssertEqual(original.text.prompt,pl.original.prompt)
    }
    func testCompleteAuthoredTranslationAndOriginalChoiceRemainDistinct()throws {
        let l=try library(),directory=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources"),q=l.authoredQuestions(country:"DE")[0],catalog=TranslationCatalog(directory:directory)
        let translated=ResolvedQuestionText.resolve(q,translation:nil,language:.de,preferOriginal:false,catalog:catalog)
        XCTAssertTrue(translated.translated);XCTAssertFalse(translated.original);XCTAssertNotEqual(translated.text.prompt,q.original.prompt)
        let original=ResolvedQuestionText.resolve(q,translation:nil,language:.de,preferOriginal:true,catalog:catalog)
        XCTAssertTrue(original.original);XCTAssertFalse(original.fallback);XCTAssertEqual(original.text.prompt,q.original.prompt)
    }
    func testExistingNotesWithoutAppointmentLinkStillDecode()throws {
        var note=DrivingNote();note.text="old"
        var object=try JSONSerialization.jsonObject(with:JSONEncoder().encode(note)) as! [String:Any];object.removeValue(forKey:"appointmentID")
        let restored=try JSONDecoder().decode(DrivingNote.self,from:JSONSerialization.data(withJSONObject:object))
        XCTAssertNil(restored.appointmentID);XCTAssertEqual(restored.text,"old")
        note.appointmentID=UUID();XCTAssertEqual(try JSONDecoder().decode(DrivingNote.self,from:JSONEncoder().encode(note)),note)
    }
}
