import XCTest
@testable import RoadwiseCore
final class StudyGoalTests:XCTestCase {
    private var calendar:Calendar { var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(identifier:"Europe/Berlin")!;return c }
    private func date(_ day:Int,_ hour:Int=10)->Date { calendar.date(from:DateComponents(year:2026,month:10,day:day,hour:hour))! }
    func testRemindersAreOptInQuietAndOnePerDayAcrossDST() {
        let now=date(24)
        XCTAssertTrue(ReminderPlanner.make(goal:StudyGoal(),doneToday:false,dueDates:[],now:now,calendar:calendar).isEmpty)
        var goal=StudyGoal();goal.reminders=true
        let output=ReminderPlanner.make(goal:goal,doneToday:false,dueDates:[],now:now,calendar:calendar)
        XCTAssertEqual(output.count,14)
        XCTAssertEqual(Set(output.map { calendar.startOfDay(for:$0.date) }).count,14)
        XCTAssertTrue(output.allSatisfy { calendar.component(.hour,from:$0.date)==20 })
        goal.reminderHour=23
        XCTAssertTrue(ReminderPlanner.make(goal:goal,doneToday:false,dueDates:[],now:now,calendar:calendar).isEmpty)
    }
    func testExamReminderWinsWithoutStackingAndStopsAfterExam() {
        var goal=StudyGoal();goal.reminders=true;goal.examDate=date(31)
        let output=ReminderPlanner.make(goal:goal,doneToday:true,dueDates:[date(23)],now:date(24),calendar:calendar)
        XCTAssertEqual(output.count,7);XCTAssertFalse(output.contains { calendar.isDate($0.date,inSameDayAs:date(24)) })
        XCTAssertEqual(output.first { calendar.isDate($0.date,inSameDayAs:date(28)) }?.kind,.exam)
        XCTAssertTrue(output.allSatisfy { $0.date<date(1).addingTimeInterval(32*86400) })
        XCTAssertTrue(ReminderPlanner.make(goal:goal,doneToday:false,dueDates:[],now:date(31,21),calendar:calendar).isEmpty)
    }
    func testGoalIsolationByAccountAndCountry() {
        let suite="study-test-"+UUID().uuidString
        let isolated=UserDefaults(suiteName:suite)!;defer { isolated.removePersistentDomain(forName:suite) }
        let store=StudyGoalStore(defaults:isolated);var goal=StudyGoal();goal.minutes=20;goal.reminders=true
        store.save(goal,owner:"a",country:"DE")
        XCTAssertEqual(store.load(owner:"a",country:"DE"),goal)
        XCTAssertEqual(store.load(owner:"b",country:"DE"),StudyGoal())
        XCTAssertEqual(store.load(owner:"a",country:"GB"),StudyGoal())
        store.remove(owner:"a");XCTAssertEqual(store.load(owner:"a",country:"DE"),StudyGoal())
    }
    func testTodayCountsOnlyCurrentCountryAndFingerprintWithoutRepeatedQuestions() throws {
        let library=try Library(directory:URL(fileURLWithPath:#filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources"))
        let bank=try XCTUnwrap(library.authoredBank(country:"DE")),q=bank.questions[0],foreign=library.authoredQuestions(country:"GB")[0],now=date(24)
        let result=BankResult(id:UUID().uuidString,completedAt:now.timeIntervalSince1970*1000,original:false,answers:[.init(questionID:q.id,fingerprint:q.fingerprint,selected:q.correct[0],correct:true),.init(questionID:foreign.id,fingerprint:foreign.fingerprint,selected:foreign.correct[0],correct:true)])
        let plan=DailyAgenda.make(bank:bank,results:[result,result],goal:StudyGoal(),now:now,calendar:calendar)
        XCTAssertEqual(plan.answeredToday,1);XCTAssertFalse(plan.questions.contains { $0.id==q.id });XCTAssertEqual(plan.questions.count,9)
        XCTAssertFalse(plan.done)
        XCTAssertEqual(DailyAgenda.daysToExam(date(31),now:date(24),calendar:calendar),7)
        XCTAssertEqual(DailyAgenda.daysToExam(date(23),now:date(24),calendar:calendar),-1)
    }
}
