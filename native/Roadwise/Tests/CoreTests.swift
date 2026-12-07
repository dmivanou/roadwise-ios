import XCTest
@testable import RoadwiseCore

final class CoreTests: XCTestCase {
    func library() throws -> Library { try Library(directory: URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")) }
    func event(_ id: String = UUID().uuidString, kind: String = "lesson", lesson: String? = "de-right", correct: Bool = true, timestamp: Double = 1791374400000) throws -> LearningEvent {
        let c = try library().curriculum
        let ids = kind == "quiz" ? c.quizIds : c.lessons.first { $0.id == (lesson ?? "de-right") }!.exercises.map(\.id)
        return LearningEvent(id:id,kind:kind,lessonId:lesson,version:c.version,completedAt:timestamp,day:Learning.day(Date(timeIntervalSince1970:timestamp/1000)),answers:ids.map { Outcome(id:$0,correct:correct) })
    }
    func testBundledSourcesAndBank() throws {
        let l = try library()
        XCTAssertEqual(l.curriculum.lessons.count,7); XCTAssertEqual(l.curriculum.quiz.count,10)
        XCTAssertEqual(l.availableQuestions.count,187); XCTAssertEqual(l.holds.count,7)
        XCTAssertTrue(l.sources.allSatisfy(\.valid))
        XCTAssertTrue(l.sources.first { $0.country == "DE" }!.matches(l.curriculum.lessons.flatMap(\.sourceIds),reviewed:l.reviewed))
        XCTAssertFalse(l.sources[0].matches(["unknown-rule"],reviewed:l.reviewed))
        for q in l.availableQuestions { XCTAssertNotNil(q.translation(l.translations.questions[q.sourceId])) }
    }
    func testTranslationCannotAttachToDifferentRevision() throws {
        let q = try library().availableQuestions[0]
        XCTAssertNil(q.translation(BankTranslation(sourceFingerprint:"changed",prompt:"Question",options:q.original.options)))
        XCTAssertNil(q.translation(BankTranslation(sourceFingerprint:q.fingerprint,prompt:"Question",options:Array(q.original.options.reversed()))))
    }
    func testExplicitNullAndAPIValidation() throws {
        let e = try event(kind:"quiz",lesson:nil)
        let obj = try JSONSerialization.jsonObject(with:JSONEncoder().encode(e)) as! [String:Any]
        XCTAssertTrue(obj["lessonId"] is NSNull)
        XCTAssertTrue(Learning.valid(e,curriculum:try library().curriculum,now:e.completedAt))
        XCTAssertFalse(Learning.valid(try event(kind:"quiz",lesson:"de-right"),curriculum:try library().curriculum,now:e.completedAt))
    }
    func testXPIdempotentAndLatestAnswersWin() throws {
        let wrong = try event(correct:false), right = try event(timestamp:1791374401000)
        let s = ProgressSummary(events:[wrong,right,right],today:wrong.day)
        XCTAssertEqual(s.xp,20); XCTAssertEqual(s.dailyXP,20); XCTAssertEqual(s.streak,1)
        XCTAssertEqual(s.completed,["de-right"]); XCTAssertTrue(s.mistakes.isEmpty)
        XCTAssertEqual(Learning.merge([wrong],[wrong,right]).count,2)
    }
    func testReviewResolvesMistakesAndAwardsOnce() throws {
        let wrong = try event(correct:false), review = try event(kind:"review",lesson:nil,timestamp:1791374401000)
        let s = ProgressSummary(events:[wrong,review],today:wrong.day)
        XCTAssertTrue(s.mistakes.isEmpty); XCTAssertEqual(s.xp,30)
    }
    func testDrawingDirectionCorridorAndJumps() {
        let line = stride(from:260.0,through:18,by:-22).map { RoadPoint(x:175,y:$0) }
        XCTAssertTrue(RoadGeometry.matches(line,turning:false))
        XCTAssertFalse(RoadGeometry.matches(Array(line.reversed()),turning:false))
        XCTAssertFalse(RoadGeometry.matches(line.map { RoadPoint(x:125,y:$0.y) },turning:false))
        XCTAssertTrue(RoadGeometry.matches([line[0],line[1],line[line.count-2],line.last!],turning:false))
        XCTAssertFalse(RoadGeometry.matches(line,turning:true))
    }
    func testFingerRoutesClearIntersectionWithoutReachingBoardEdge() {
        XCTAssertTrue(RoadGeometry.matches([.init(x:175,y:260),.init(x:184,y:190),.init(x:180,y:70)],turning:false))
        XCTAssertTrue(RoadGeometry.matches([.init(x:175,y:260),.init(x:175,y:65)],turning:false))
        XCTAssertFalse(RoadGeometry.matches([.init(x:175,y:260),.init(x:175,y:130)],turning:false))
        XCTAssertFalse(RoadGeometry.matches([.init(x:175,y:260),.init(x:125,y:65)],turning:false))
        XCTAssertTrue(RoadGeometry.matches(Array(RoadGeometry.left.dropLast()) + [.init(x:65,y:125)],turning:true))
        XCTAssertFalse(RoadGeometry.matches([.init(x:175,y:260),.init(x:65,y:125)],turning:true))
    }
    func testBerlinDayAcrossDST() {
        XCTAssertEqual(Learning.day(Date(timeIntervalSince1970:1792882800),timeZone:TimeZone(identifier:"Europe/Berlin")!),"2026-10-25")
    }

    func testBankHistoryRoundtripAndReviewResolution() throws {
        let questions = try library().availableQuestions
        let q = questions[0]
        let wrongOption = q.original.options.first { !q.correct.contains($0.id) }!.id
        let wrong = BankResult(id:UUID().uuidString,completedAt:1791374400000,original:true,answers:[BankResponse(questionID:q.id,fingerprint:q.fingerprint,selected:wrongOption,correct:false)])
        XCTAssertTrue(wrong.valid(questions:questions))
        let restored = try JSONDecoder().decode([BankResult].self,from:JSONEncoder().encode([wrong]))
        XCTAssertEqual(BankProgress.mistakes(restored,questions:questions).map(\.id),[q.id])
        let right = BankResult(id:UUID().uuidString,completedAt:1791374401000,original:false,answers:[BankResponse(questionID:q.id,fingerprint:q.fingerprint,selected:q.correct[0],correct:true)])
        XCTAssertTrue(right.valid(questions:questions))
        XCTAssertTrue(BankProgress.mistakes([right,wrong],questions:questions).isEmpty)
        XCTAssertEqual(BankProgress.xp([wrong,right,right]),20)
    }
    func testBankHistoryRejectsIncorrectKeyAndDuplicates() throws {
        let questions = try library().availableQuestions, q = questions[0]
        let wrong = q.original.options.first { !q.correct.contains($0.id) }!.id
        let answer = BankResponse(questionID:q.id,fingerprint:q.fingerprint,selected:wrong,correct:true)
        XCTAssertFalse(BankResult(id:UUID().uuidString,completedAt:1791374400000,original:true,answers:[answer]).valid(questions:questions))
        let correct = BankResponse(questionID:q.id,fingerprint:q.fingerprint,selected:q.correct[0],correct:true)
        XCTAssertFalse(BankResult(id:UUID().uuidString,completedAt:1791374400000,original:true,answers:[correct,correct]).valid(questions:questions))
    }
    func testOutdatedBankAnswerDoesNotEnterCurrentReview() throws {
        let questions = try library().availableQuestions, q = questions[0]
        let old = BankResult(id:UUID().uuidString,completedAt:1791374400000,original:true,answers:[BankResponse(questionID:q.id,fingerprint:"previous-version",selected:q.correct[0],correct:false)])
        XCTAssertTrue(old.valid(questions:questions))
        XCTAssertTrue(BankProgress.mistakes([old],questions:questions).isEmpty)
        XCTAssertEqual(BankProgress.xp([old],day:"2026-10-08"),0)
    }
    func testFingerExitCanCrossBoardBoundaryWithoutChangingLane() {
        XCTAssertTrue(RoadGeometry.matches([.init(x:175,y:260),.init(x:177,y:-15)],turning:false))
        XCTAssertTrue(RoadGeometry.matches(Array(RoadGeometry.left.dropLast())+[.init(x:-15,y:127)],turning:true))
        XCTAssertFalse(RoadGeometry.matches([.init(x:175,y:260),.init(x:205,y:-15)],turning:false))
        XCTAssertFalse(RoadGeometry.matches([.init(x:175,y:260),.init(x:175,y:-80)],turning:false))
    }

    func testBelarusAuthoredBankAndLessons() throws {
        let bank = try library().belarus
        XCTAssertEqual(bank.questions.count,200)
        XCTAssertEqual(Set(bank.questions.map(\.id)).count,200)
        XCTAssertEqual(bank.lessons.count,33)
        XCTAssertEqual(Set(bank.lessons.flatMap(\.questionIDs)),Set(bank.questions.map(\.id)))
        XCTAssertEqual(bank.reviewStatus,"draft-not-expert-reviewed")
        for q in bank.questions {
            XCTAssertEqual(q.country,"BY");XCTAssertNil(q.media)
            XCTAssertEqual(q.correct.count,1)
            XCTAssertTrue(q.original.options.contains { q.correct.contains($0.id) })
            XCTAssertFalse(q.explanation?.isEmpty ?? true)
            XCTAssertFalse(q.rulePoints?.isEmpty ?? true)
        }
        for lesson in bank.lessons {
            XCTAssertFalse(lesson.theory.isEmpty)
            XCTAssertFalse(lesson.questionIDs.isEmpty)
            XCTAssertTrue(lesson.questionIDs.allSatisfy { id in bank.questions.contains { $0.id==id } })
        }
        XCTAssertGreaterThan(Set(bank.questions.map { q in q.original.options.firstIndex { q.correct.contains($0.id) }! }).count,1)
    }
    func testCountryMistakesAreIsolatedAndLessonIdentityPersists() throws {
        let l=try library(), q=l.belarus.questions[0]
        let wrong=q.original.options.first { !q.correct.contains($0.id) }!.id
        let result=BankResult(id:UUID().uuidString,completedAt:1791374400000,original:false,answers:[BankResponse(questionID:q.id,fingerprint:q.fingerprint,selected:wrong,correct:false)],lessonID:"by-priority")
        let decoded=try JSONDecoder().decode(BankResult.self,from:JSONEncoder().encode(result))
        XCTAssertEqual(decoded.lessonID,"by-priority")
        XCTAssertTrue(decoded.valid(questions:l.allBankQuestions))
        XCTAssertEqual(BankProgress.mistakes([decoded],questions:l.belarus.questions).map(\.id),[q.id])
        XCTAssertTrue(BankProgress.mistakes([decoded],questions:l.availableQuestions).isEmpty)
    }
    func testOnlyCurrentFullLessonAttemptCompletesCourse() throws {
        let bank=try library().belarus, lesson=bank.lessons[0]
        let answers=lesson.questionIDs.map { id -> BankResponse in
            let q=bank.questions.first { $0.id==id }!
            return BankResponse(questionID:id,fingerprint:q.fingerprint,selected:q.correct[0],correct:true)
        }
        let full=BankResult(id:UUID().uuidString,completedAt:1791374400000,original:false,answers:answers,lessonID:lesson.id)
        XCTAssertEqual(BankProgress.completedLessons([full],bank:bank),[lesson.id])
        var partial=full;partial=BankResult(id:full.id,completedAt:full.completedAt,original:false,answers:Array(answers.dropLast()),lessonID:lesson.id)
        XCTAssertTrue(BankProgress.completedLessons([partial],bank:bank).isEmpty)
        let outdated=BankResult(id:full.id,completedAt:full.completedAt,original:false,answers:answers.map { BankResponse(questionID:$0.questionID,fingerprint:"outdated",selected:$0.selected,correct:true) },lessonID:lesson.id)
        XCTAssertTrue(BankProgress.completedLessons([outdated],bank:bank).isEmpty)
    }

    func testAuthoredCountryContentCannotMixIdentityOrQuestions() throws {
        let l=try library()
        XCTAssertEqual(Set(l.countries.map(\.country)),["DE","BY","KZ","PL","GB","RU","UZ"])
        XCTAssertEqual(Set(l.allBankQuestions.map(\.id)).count,l.allBankQuestions.count)
        XCTAssertEqual(l.providers.map(\.country),l.countries.map(\.country))
        for country in l.countries {
            let bank=try XCTUnwrap(l.authoredBank(country:country.country))
            XCTAssertTrue(bank.questions.allSatisfy { $0.country==country.country })
            XCTAssertTrue(Set(bank.lessons.map(\.id)).count==bank.lessons.count)
            XCTAssertGreaterThan(Set(bank.questions.map { q in q.original.options.firstIndex { q.correct.contains($0.id) }! }).count,1)
            if country.drivingSide == "left" { XCTAssertTrue(bank.lessons.allSatisfy { $0.scene==nil }) }
            if country.country == "PL" {
                XCTAssertTrue(Set(bank.questions.map(\.id)).isDisjoint(with:l.availableQuestions.map(\.id)))
                XCTAssertEqual(l.questions(country:"PL").map(\.id),l.availableQuestions.map(\.id))
            } else { XCTAssertEqual(l.questions(country:country.country).map(\.id),bank.questions.map(\.id)) }
        }
    }

    func testLanguageAndCountryPreferencesAreIndependentAndAccountScoped() throws {
        let suite="roadwise.preferences.test."+UUID().uuidString
        let defaults=try XCTUnwrap(UserDefaults(suiteName:suite));defer { defaults.removePersistentDomain(forName:suite) }
        let store=PreferenceStore(defaults:defaults)
        let a=LearningPreferences(language:.kk,country:"GB",completed:true)
        let b=LearningPreferences(language:.de,country:"UZ",completed:true)
        XCTAssertTrue(store.save(a,owner:"account-a"));XCTAssertTrue(store.save(b,owner:"account-b"))
        XCTAssertEqual(store.load(owner:"account-a"),a);XCTAssertEqual(store.load(owner:"account-b"),b)
        XCTAssertNil(store.load(owner:nil))
        XCTAssertFalse(store.save(LearningPreferences(language:.en,country:"XX",completed:true),owner:"account-a"))
        XCTAssertEqual(store.load(owner:"account-a"),a)
        XCTAssertEqual(AppLanguage.allCases.count,7)
    }
    func testEveryCourseAndQuestionHasAllSixTranslationPackages() throws {
        let directory=URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
        let l=try library(),catalog=TranslationCatalog(directory:directory)
        for language in AppLanguage.allCases where language != .ru {
            let data=try Data(contentsOf:directory.appendingPathComponent("locale-"+language.rawValue+".json"))
            let package=try JSONDecoder().decode(LanguagePackage.self,from:data)
            XCTAssertEqual(package.language,language.rawValue)
            func check(_ source:String,file:StaticString = #filePath,line:UInt = #line) {
                guard source.range(of:"[А-Яа-яЁё]",options:.regularExpression) != nil else { return }
                let value=package.strings[source]
                XCTAssertNotNil(value,"Missing \(language.rawValue): \(source)",file:file,line:line)
                XCTAssertFalse(value?.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty ?? true,file:file,line:line)
                XCTAssertEqual(catalog.render(source,language:language),value,file:file,line:line)
            }
            for descriptor in l.countries {
                let bank=try XCTUnwrap(l.authoredBank(country:descriptor.country))
                check(descriptor.name)
                for question in bank.questions {
                    check(question.original.prompt)
                    question.original.options.forEach { check($0.label) }
                    check(question.explanation ?? "")
                }
                for lesson in bank.lessons {
                    check(lesson.title);check(lesson.subtitle)
                    lesson.theory.forEach { check($0) }
                }
            }
            for lesson in l.curriculum.lessons {
                check(lesson.title);check(lesson.subtitle);check(lesson.termRu)
                lesson.theory.forEach { check($0) }
                for question in lesson.exercises {
                    check(question.title);check(question.prompt);check(question.explanation)
                    question.options.forEach { check($0.label) }
                }
            }
            for question in l.availableQuestions {
                let text=try XCTUnwrap(question.translation(l.translations.questions[question.sourceId]))
                check(text.prompt);text.options.forEach { check($0.label) }
            }
        }
    }
    func testAllFortyNineLanguageCountryCombinationsRoundTrip() throws {
        let suite="roadwise.preferences.matrix."+UUID().uuidString
        let defaults=try XCTUnwrap(UserDefaults(suiteName:suite));defer { defaults.removePersistentDomain(forName:suite) }
        let store=PreferenceStore(defaults:defaults)
        var count=0
        for language in AppLanguage.allCases {
            for country in LearningPreferences.countries {
                let owner=language.rawValue+country
                let value=LearningPreferences(language:language,country:country,completed:true)
                XCTAssertTrue(store.save(value,owner:owner))
                XCTAssertEqual(store.load(owner:owner),value)
                count+=1
            }
        }
        XCTAssertEqual(count,49)
    }
    func testTranslationTemplatesPreserveParametersWithoutRecursiveSubstitution() throws {
        let directory=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        defer { try? FileManager.default.removeItem(at:directory) }
        let package=LanguagePackage(language:"en",reviewStatus:"test",strings:["Нет":"No"],templates:[TranslationTemplate(source:"Привет ⟦0⟧ · ⟦1⟧",target:"⟦1⟧ — Hello ⟦0⟧")])
        try JSONEncoder().encode(package).write(to:directory.appendingPathComponent("locale-en.json"))
        let catalog=TranslationCatalog(directory:directory)
        XCTAssertEqual(catalog.render("Нет",language:.en),"No")
        XCTAssertEqual(catalog.render("Привет Dima · ⟦0⟧",language:.en),"⟦0⟧ — Hello Dima")
        XCTAssertEqual(catalog.render("Нет",language:.ru),"Нет")
        XCTAssertEqual(catalog.render("Новая редакция",language:.en),"Новая редакция")
    }

}
