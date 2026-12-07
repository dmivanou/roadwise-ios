import Foundation
import CryptoKit

struct StudyGoal:Codable,Equatable {
    var minutes=10
    var examDate:Date?=nil
    var reminders=false
    var reminderHour=20
    var reminderMinute=0
    var reviewReminders=true
    var examReminders=true
    var sound=false
    var valid:Bool { [5,10,15,20].contains(minutes) && (8..<22).contains(reminderHour) && (0..<60).contains(reminderMinute) && (examDate == nil || examDate!.timeIntervalSince1970.isFinite) }
}
struct StudyGoalStore {
    let defaults:UserDefaults
    init(defaults:UserDefaults = .standard) { self.defaults=defaults }
    private func key(_ owner:String,_ country:String)->String { "roadwise.goal.v1."+SHA256.hash(data:Data((owner+"|"+country).utf8)).map { String(format:"%02x",$0) }.joined() }
    func remove(owner:String) { for country in LearningPreferences.countries { defaults.removeObject(forKey:key(owner,country)) } }
    func load(owner:String,country:String)->StudyGoal { guard let data=defaults.data(forKey:key(owner,country)),let value=try? JSONDecoder().decode(StudyGoal.self,from:data),value.valid else { return StudyGoal() };return value }
    func save(_ value:StudyGoal,owner:String,country:String) { guard value.valid,let data=try? JSONEncoder().encode(value) else { return };defaults.set(data,forKey:key(owner,country)) }
}
struct DailyAgenda {
    let questions:[BankQuestion]
    let answeredToday:Int
    let target:Int
    let nextLesson:AuthoredLesson?
    let lessonDone:Bool
    var done:Bool { answeredToday>=target || (questions.isEmpty && nextLesson == nil) }
    static func make(bank:AuthoredBank,results:[BankResult],goal:StudyGoal,now:Date=Date(),calendar:Calendar = .current)->Self {
        let catalog=Dictionary(uniqueKeysWithValues:bank.questions.map { ($0.id,$0.fingerprint) })
        let today=results.filter { calendar.isDate(Date(timeIntervalSince1970:$0.completedAt/1000),inSameDayAs:now) }
        let answered=Set(today.flatMap(\.answers).filter { catalog[$0.questionID]==$0.fingerprint }.map(\.questionID))
        let complete=BankProgress.completedLessons(results,bank:bank)
        let lessonDone = !BankProgress.completedLessons(today,bank:bank).isEmpty
        let next=bank.lessons.first { !complete.contains($0.id) }
        // Leave roughly half the budget for new theory; remaining questions are estimates, not timed guarantees.
        let target=max(3,min(20,goal.minutes))
        let pool=PersonalLearning.daily(results:results,questions:bank.questions,limit:bank.questions.count,now:now.timeIntervalSince1970*1000).filter { !answered.contains($0.id) }
        return .init(questions:Array(pool.prefix(max(0,target-answered.count))),answeredToday:answered.count,target:target,nextLesson:next,lessonDone:lessonDone)
    }
    static func daysToExam(_ date:Date?,now:Date=Date(),calendar:Calendar = .current)->Int? { date.map { calendar.dateComponents([.day],from:calendar.startOfDay(for:now),to:calendar.startOfDay(for:$0)).day ?? 0 } }
}
struct PlannedReminder:Equatable {
    enum Kind:String { case daily,review,exam }
    let date:Date
    let kind:Kind
}
enum ReminderPlanner {
    /// Finite rolling horizon: never stack reminder types on the same day or notify after an exam.
    static func make(goal:StudyGoal,doneToday:Bool,dueDates:[Date],now:Date=Date(),calendar:Calendar = .current)->[PlannedReminder] {
        guard goal.valid,goal.reminders else { return [] }
        return (0..<14).compactMap { offset in
            guard !(offset==0 && doneToday),let day=calendar.date(byAdding:.day,value:offset,to:calendar.startOfDay(for:now)),let date=calendar.date(bySettingHour:goal.reminderHour,minute:goal.reminderMinute,second:0,of:day),date>now else { return nil }
            let days=DailyAgenda.daysToExam(goal.examDate,now:date,calendar:calendar)
            if let days,days<0 { return nil }
            let kind:PlannedReminder.Kind
            if goal.examReminders,let days,[1,3,7].contains(days) { kind = .exam }
            else if goal.reviewReminders,dueDates.contains(where:{$0<=date}) { kind = .review }
            else { kind = .daily }
            return PlannedReminder(date:date,kind:kind)
        }
    }
}
