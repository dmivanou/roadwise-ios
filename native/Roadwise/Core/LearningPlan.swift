import Foundation

struct ReviewCard:Equatable {
    let question:BankQuestion
    let dueAt:Double
    let streak:Int
    let lastCorrect:Bool
    static func ==(lhs:Self,rhs:Self)->Bool { lhs.question.id==rhs.question.id && lhs.dueAt==rhs.dueAt && lhs.streak==rhs.streak && lhs.lastCorrect==rhs.lastCorrect }
}
struct TopicMastery:Identifiable { let id:String; let practiced,total,correct,retained:Int; var accuracy:Double { practiced==0 ? 0 : Double(correct)/Double(practiced) } }
enum PersonalLearning {
    static func cards(results:[BankResult],questions:[BankQuestion])->[ReviewCard] {
        let catalog=Dictionary(uniqueKeysWithValues:questions.map { ($0.id,$0) })
        var states:[String:(Double,Int,Bool)]=[:]
        for result in results.sorted(by:{ $0.completedAt==$1.completedAt ? $0.id<$1.id : $0.completedAt<$1.completedAt }) {
            for a in result.answers {
                guard let q=catalog[a.questionID],q.fingerprint==a.fingerprint else { continue }
                // Multiple answers in one day cannot artificially create a long retention interval.
                let previous=states[q.id]
                let differentDay=previous.map { Learning.day(Date(timeIntervalSince1970:$0.0/1000)) != Learning.day(Date(timeIntervalSince1970:result.completedAt/1000)) } ?? true
                let streak=a.correct ? (differentDay ? (previous?.1 ?? 0)+1 : max(1,previous?.1 ?? 0)) : 0
                states[q.id]=(result.completedAt,streak,a.correct)
            }
        }
        return questions.compactMap { q in
            guard let (last,streak,correct)=states[q.id] else { return nil }
            let days=correct ? [1,3,7,14,30][min(max(0,streak-1),4)] : 0
            return ReviewCard(question:q,dueAt:last+Double(days)*86400000,streak:streak,lastCorrect:correct)
        }
    }
    static func due(results:[BankResult],questions:[BankQuestion],now:Double=Date().timeIntervalSince1970*1000)->[BankQuestion] {
        cards(results:results,questions:questions).filter { $0.dueAt<=now }.sorted { $0.dueAt==$1.dueAt ? $0.question.id<$1.question.id : $0.dueAt<$1.dueAt }.map(\.question)
    }
    static func topics(results:[BankResult],questions:[BankQuestion])->[TopicMastery] {
        let states=Dictionary(uniqueKeysWithValues:cards(results:results,questions:questions).map { ($0.question.id,$0) })
        return Dictionary(grouping:questions,by:{ $0.topic ?? "official" }).map { topic,qs in
            let practiced=qs.compactMap { states[$0.id] }
            return TopicMastery(id:topic,practiced:practiced.count,total:qs.count,correct:practiced.filter(\.lastCorrect).count,retained:practiced.filter { $0.lastCorrect && $0.streak>=2 }.count)
        }.sorted { $0.accuracy==$1.accuracy ? $0.id<$1.id : $0.accuracy<$1.accuracy }
    }
    static func daily(results:[BankResult],questions:[BankQuestion],limit:Int=10,now:Double=Date().timeIntervalSince1970*1000)->[BankQuestion] {
        guard limit>0 else { return [] }
        var output=Array(due(results:results,questions:questions,now:now).prefix(limit))
        let seen=Set(cards(results:results,questions:questions).map { $0.question.id })
        // Stable topic round-robin gives new learners breadth instead of ten adjacent IDs.
        var buckets=Dictionary(grouping:questions.filter { !seen.contains($0.id) },by:{ $0.topic ?? "official" }).mapValues { $0.sorted { $0.id<$1.id } }
        while output.count<limit {
            var added=false
            for topic in buckets.keys.sorted() where output.count<limit {
                if let q=buckets[topic]?.first { output.append(q);buckets[topic]?.removeFirst();added=true }
            }
            if !added { break }
        }
        return output
    }
}
struct BankEnvelope:Codable { let results:[BankResult];var next:String?=nil }
enum BankMerge {
    static func merge(_ local:[BankResult],_ remote:[BankResult]) throws ->[BankResult] {
        var out:[String:BankResult]=[:]
        let e=JSONEncoder();e.outputFormatting=[.sortedKeys]
        for value in local+remote {
            if let existing=out[value.id],try e.encode(existing) != e.encode(value) { throw NSError(domain:"RoadwiseHistoryConflict",code:1) }
            out[value.id]=value
        }
        return out.values.sorted { $0.completedAt==$1.completedAt ? $0.id<$1.id : $0.completedAt<$1.completedAt }
    }
}
struct TrainingExamProfile:Identifiable {
    let country:String
    let questionCount,minutes:Int
    let passCorrect:Int?
    let sourceURL:String?
    let limitation:String
    var id:String { country }
    static func profile(_ country:String)->Self {
        switch country {
        case "GB":return .init(country:country,questionCount:50,minutes:57,passCorrect:43,sourceURL:"https://www.gov.uk/theory-test/pass-mark-and-result",limitation:"Только авторская текстовая тренировка. Нет экзаменационного видео и hazard perception; результат не означает сдачу полного экзамена.")
        case "KZ":return .init(country:country,questionCount:40,minutes:40,passCorrect:32,sourceURL:"https://www.gov.kz/situations/56/205?lang=ru",limitation:"Формат по числу вопросов и времени. Авторские задания Roadwise, не официальный экзаменационный банк.")
        case "PL":return .init(country:country,questionCount:32,minutes:25,passCorrect:nil,sourceURL:"https://www.word.waw.pl/egzaminy/egzamin-na-prawo-jazdy/teoria",limitation:"Учебная тренировка: 32 вопроса за 25 минут. Авторские вопросы не имеют официальных весов; порог 68 из 74, состав 20 + 12 и индивидуальные ограничения времени не воспроизводятся.")
        default:return .init(country:country,questionCount:20,minutes:20,passCorrect:nil,sourceURL:nil,limitation:"Учебный формат Roadwise: 20 вопросов за 20 минут. Официальные веса, структура и правила сдачи этой страны здесь не воспроизводятся.")
        }
    }
}
struct TimedAttempt:Codable {
    let id,country:String
    let ownerID:String?
    let questions:[BankQuestion]
    let startedAt,deadline:Double
    var selections:[String:String]=[:]
    var flagged:Set<String>=[]
    var lockedIndex:Int?=nil
    var phaseStarted:Double?=nil
    var answering:Bool?=nil
    init(country:String,questions:[BankQuestion],minutes:Int,ownerID:String?=nil,now:Double=Date().timeIntervalSince1970) {
        id=UUID().uuidString;self.ownerID=ownerID;self.country=country;self.questions=questions;startedAt=now;deadline=now+Double(minutes)*60
    }
    func remaining(now:Double=Date().timeIntervalSince1970)->Int { max(0,Int(ceil(deadline-now))) }
    func responses()->[BankResponse] { questions.map { q in let choice=selections[q.id] ?? "__unanswered";return .init(questionID:q.id,fingerprint:q.fingerprint,selected:choice,correct:q.correct == [choice]) } }
    func valid(questions current:[BankQuestion])->Bool {
        UUID(uuidString:id) != nil && LearningPreferences.countries.contains(country) && !questions.isEmpty && questions.count<=50 &&
        Set(questions.map(\.id)).count==questions.count && startedAt.isFinite && deadline.isFinite && deadline>startedAt && deadline-startedAt<=3600 &&
        questions.allSatisfy { q in (q.country==country || (country=="PL" && q.country==nil)) && current.contains { candidate in
            let e=JSONEncoder();e.outputFormatting=[.sortedKeys];return candidate.id==q.id && (try? e.encode(candidate)) == (try? e.encode(q))
        } } &&
        selections.allSatisfy { id,value in questions.contains { $0.id==id && $0.original.options.contains { $0.id==value } } } && flagged.isSubset(of:Set(questions.map(\.id))) &&
        (lockedIndex==nil || (0...questions.count).contains(lockedIndex!)) && (phaseStarted==nil || (phaseStarted!.isFinite && phaseStarted!>=startedAt && phaseStarted!<=deadline))
    }
}


enum ExamFactory {
    /// Official Polish text extract only: preserve section and source weights, no media guesses.
    static func poland(_ questions:[BankQuestion])->[BankQuestion]? {
        var output:[BankQuestion]=[]
        for (section,counts) in [("PODSTAWOWY",[(3,10),(2,6),(1,4)]),("SPECJALISTYCZNY",[(3,6),(2,4),(1,2)])] {
            var part:[BankQuestion]=[]
            for (points,count) in counts {
                let pool=questions.filter { $0.country==nil && $0.section==section && $0.points==points && $0.media==nil }.shuffled()
                guard pool.count>=count else { return nil };part += pool.prefix(count)
            }
            output += part.shuffled()
        }
        return output.count==32 && Set(output.map(\.id)).count==32 && output.reduce(0,{$0+$1.points})==74 ? output : nil
    }
}
extension TimedAttempt {
    var polishSource:Bool { country=="PL" && questions.count==32 && questions.allSatisfy { $0.country==nil && ["PODSTAWOWY","SPECJALISTYCZNY"].contains($0.section ?? "") } }
    var position:Int { lockedIndex ?? 0 }
    var reading:Bool { polishSource && questions.indices.contains(position) && questions[position].section=="PODSTAWOWY" && answering != true }
    func phaseRemaining(now:Double=Date().timeIntervalSince1970)->Int {
        guard questions.indices.contains(position) else { return 0 }
        let seconds=reading ? 20.0 : questions[position].section=="PODSTAWOWY" ? 15.0 : 50.0
        return max(0,Int(ceil((phaseStarted ?? startedAt)+seconds-now)))
    }
    mutating func answerPhase(now:Double=Date().timeIntervalSince1970) {
        guard reading,phaseRemaining(now:now)>0 else { return };answering=true;phaseStarted=now
    }
    mutating func nextPolish(now:Double=Date().timeIntervalSince1970) {
        guard polishSource,position<questions.count else { return };lockedIndex=position+1;phaseStarted=now;answering=false
    }
    mutating func catchUpPolish(now:Double=Date().timeIntervalSince1970) {
        guard polishSource else { return }
        for _ in 0..<65 {
            guard position<questions.count,phaseRemaining(now:now)==0 else { break }
            let seconds=reading ? 20.0 : questions[position].section=="PODSTAWOWY" ? 15.0 : 50.0
            let end=(phaseStarted ?? startedAt)+seconds
            if reading { answering=true;phaseStarted=end }
            else { nextPolish(now:end) }
        }
    }
    var weightedScore:Int { questions.reduce(0) { $0+($1.correct == [selections[$1.id] ?? ""] ? $1.points : 0) } }
}

/// Local checkpoint uses canonical question revisions, never translated labels.
struct StudySessionDraft:Codable,Equatable {
    var id=UUID().uuidString
    let owner,country:String
    let questionIDs,fingerprints:[String]
    let lessonID,mode:String?
    var theoryPage:Int?=nil
    var theoryRevision:String?=nil
    var index=0
    var responses:[BankResponse]=[]
    var selection:String?=nil
    var original=false
    var checked:Bool { responses.count==index+1 }
    func valid(owner:String,questions:[BankQuestion])->Bool {
        guard self.owner==owner,LearningPreferences.countries.contains(country),UUID(uuidString:id) != nil,
              !questionIDs.isEmpty,Set(questionIDs).count==questionIDs.count,
              questionIDs.count==fingerprints.count,(0..<questionIDs.count).contains(index),
              mode==nil || ["review","interactive"].contains(mode!),
              responses.count==index || responses.count==index+1 else { return false }
        let catalog=Dictionary(uniqueKeysWithValues:questions.map { ($0.id,$0) })
        for (i,id) in questionIDs.enumerated() {
            guard let q=catalog[id],q.fingerprint==fingerprints[i],(q.country ?? "PL")==country else { return false }
        }
        for (i,a) in responses.enumerated() {
            guard a.questionID==questionIDs[i],a.fingerprint==fingerprints[i],let q=catalog[a.questionID],
                  q.original.options.contains(where:{$0.id==a.selected}),a.correct==(q.correct == [a.selected]) else { return false }
        }
        if let selection,!(catalog[questionIDs[index]]?.original.options.contains { $0.id==selection } ?? false) { return false }
        if checked && selection != responses.last?.selected { return false }
        if let theoryPage { return theoryPage>=0 && lessonID != nil && theoryRevision != nil && index==0 && responses.isEmpty && selection==nil }
        return true
    }
}

struct RoadLessonDraft:Codable {
    var id=UUID().uuidString
    let owner,version,kind,title:String
    let lesson:String?
    let exerciseIDs:[String]
    var outcomes:[Outcome]=[]
    var theoryPage:Int?=nil
    func valid(owner:String,curriculum:Curriculum)->Bool {
        guard self.owner==owner,version==curriculum.version,UUID(uuidString:id) != nil,
              ["lesson","quiz","review"].contains(kind),!exerciseIDs.isEmpty,Set(exerciseIDs).count==exerciseIDs.count,
              exerciseIDs.allSatisfy({ id in curriculum.exercises.contains { $0.id==id } }),
              outcomes.count<=exerciseIDs.count,Array(exerciseIDs.prefix(outcomes.count))==outcomes.map(\.id) else { return false }
        if kind=="lesson" { guard let lesson=curriculum.lessons.first(where:{$0.id==self.lesson}),lesson.exercises.map(\.id)==exerciseIDs else { return false }
            if let page=theoryPage { return lesson.theory.indices.contains(page) && outcomes.isEmpty }
        } else if lesson != nil || theoryPage != nil { return false }
        if kind=="quiz" && exerciseIDs != curriculum.quizIds { return false }
        return true
    }
}
