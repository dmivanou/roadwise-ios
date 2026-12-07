import Foundation
import CryptoKit

/// One local study day for goals, streaks and repeated answers. Historic wire dates stay readable.
enum StudyActivity {
    static func streak(events:[LearningEvent],results:[BankResult],
                       understandingResponses:[UnderstandingResponse]=[],owner:String?=nil,courses:[UnderstandingCourse]=[],
                       now:Date=Date(),calendar:Calendar = .current)->Int {
        // A materials revision invalidates mastery, not the fact that the learner studied that day.
        let understandingDates = courses.flatMap { course in
            UnderstandingHistory.studyRecords(understandingResponses, owner: owner, course: course)
                .map { Date(timeIntervalSince1970:$0.completedAt/1000) }
        }
        let dates=events.map { Date(timeIntervalSince1970:$0.completedAt/1000) } + results.map { Date(timeIntervalSince1970:$0.completedAt/1000) } + understandingDates
        let days=Set(dates.map { calendar.startOfDay(for:$0) })
        var day=calendar.startOfDay(for:now),count=0
        if !days.contains(day) { day=calendar.date(byAdding:.day,value:-1,to:day) ?? day }
        while days.contains(day) { count+=1;guard let previous=calendar.date(byAdding:.day,value:-1,to:day),previous<day else { break };day=previous }
        return count
    }
}

/// Historical activity is distinct from current-revision mastery. Never use these records for grading.
enum UnderstandingHistory {
    static func studyRecords(_ records: [UnderstandingResponse], owner: String?, course: UnderstandingCourse) -> [UnderstandingResponse] {
        guard let owner, !owner.isEmpty else { return [] }
        let known = Set(course.cases.filter { $0.role != "worked" }.map(\.id))
        return records.filter { $0.structurallyValid && $0.owner == owner && $0.country == course.country && known.contains($0.caseID) }
    }

    /// Show a notice only where an old answer has no replacement for the current case revision.
    static func revisedConceptIDs(_ records: [UnderstandingResponse], owner: String?, course: UnderstandingCourse) -> Set<String> {
        let history = studyRecords(records, owner: owner, course: course)
        let current = Set(UnderstandingProgress.current(history, course: course).map(\.caseID))
        return Set(course.cases.compactMap { item in
            !current.contains(item.id) && history.contains { $0.caseID == item.id && $0.fingerprint != item.fingerprint } ? item.conceptID : nil
        })
    }
}

/// Short stopping points within a full, unchanged question set. A chunk is presentation,
/// not lesson completion: callers retain the complete draft and save the next question index.
struct StudyChunk: Equatable {
    let range: Range<Int>
    /// One-based current part; zero means there is no current question (empty/finished).
    let number: Int
    /// Number of parts in the complete question set.
    let count: Int
    /// Questions after this part, not the number of unanswered questions in this part.
    let remaining: Int

    init(total: Int, index: Int, size: Int = 4) {
        let total = max(0, total), size = max(1, size), index = max(0, index)
        count = total / size + (total % size == 0 ? 0 : 1)
        guard total > 0, index < total else {
            range = total..<total; number = 0; remaining = 0
            return
        }
        let start = index / size * size
        let end = start + min(size, total - start)
        range = start..<end
        number = index / size + 1
        remaining = total - end
    }

    /// A final answer goes to the existing full-session result, never an intermediate stop.
    static func isStoppingPoint(after answeredCount: Int, total: Int, size: Int = 4) -> Bool {
        answeredCount > 0 && answeredCount < total && answeredCount % max(1, size) == 0
    }
}

/// Group consecutive source paragraphs without rewriting a rule or its translation keys.
struct TheoryStep:Identifiable,Equatable {
    let range:Range<Int>
    var id:Int { range.lowerBound }
    static func make(_ paragraphs:[String])->[Self] {
        var steps:[Self]=[],start=0,length=0
        for (index,text) in paragraphs.enumerated() {
            if index>start && (length+text.count>600 || index-start>=3) {
                steps.append(.init(range:start..<index));start=index;length=0
            }
            length+=text.count
        }
        if start<paragraphs.count { steps.append(.init(range:start..<paragraphs.count)) }
        return steps
    }
}

struct CourseChapter:Identifiable {
    let id:String
    let lessons:[AuthoredLesson]
    /// Data-driven adjacent topic groups preserve the author's curriculum order.
    static func make(bank:AuthoredBank)->[Self] {
        let topics=Dictionary(uniqueKeysWithValues:bank.questions.map { ($0.id,$0.topic ?? "general") })
        var groups:[Self]=[]
        for lesson in bank.lessons {
            let topic=lesson.questionIDs.compactMap { topics[$0] }.first ?? lesson.id
            if let previous=groups.last,previous.id==topic { groups[groups.count-1] = .init(id:topic,lessons:previous.lessons+[lesson]) }
            else { groups.append(.init(id:topic,lessons:[lesson])) }
        }
        // A topic may recur after a different topic; presentation IDs must still be unique.
        return groups.enumerated().map { .init(id:"\($0.offset)-\($0.element.id)",lessons:$0.element.lessons) }
    }
}

struct SceneFit:Equatable {
    let scale,offsetX,offsetY:Double
    init(width:Double,height:Double,sourceWidth:Double=320,sourceHeight:Double=180) {
        scale=max(0.0001,min(width/sourceWidth,height/sourceHeight))
        offsetX=(width-sourceWidth*scale)/2;offsetY=(height-sourceHeight*scale)/2
    }
    func screen(_ point:RoadPoint)->RoadPoint { .init(x:offsetX+point.x*scale,y:offsetY+point.y*scale) }
    func source(_ point:RoadPoint)->RoadPoint? {
        let p=RoadPoint(x:(point.x-offsetX)/scale,y:(point.y-offsetY)/scale)
        guard (0...320).contains(p.x),(0...180).contains(p.y) else { return nil };return p
    }
}

/// Distinct contexts coexist. Reads never delete incompatible/corrupt work; explicit completion removes by ID.
struct DraftArchive<Value:Codable> {
    let directory:URL
    let prefix:String
    let legacy:URL
    func files()->[URL] {
        let found=(try? FileManager.default.contentsOfDirectory(at:directory,includingPropertiesForKeys:[.contentModificationDateKey])) ?? []
        return found.filter { $0.lastPathComponent == legacy.lastPathComponent || ($0.lastPathComponent.hasPrefix(prefix+"-") && $0.pathExtension=="json") }
            .sorted { ((try? $0.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) > ((try? $1.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate) ?? .distantPast) }
    }
    func values()->[Value] { files().compactMap { try? JSONDecoder().decode(Value.self,from:Data(contentsOf:$0)) } }
    func save(_ value:Value,context:String,retainingPreviousWhen retired:((Value)->Bool)?=nil)throws {
        let digest=SHA256.hash(data:Data(context.utf8)).map { String(format:"%02x",$0) }.joined()
        let url=directory.appendingPathComponent(prefix+"-"+digest+".json")
        guard FileManager.default.fileExists(atPath:url.path) || files().count<64 else { throw NSError(domain:"RoadwiseDraftLimit",code:64,userInfo:[NSLocalizedDescriptionKey:"Достигнут лимит черновиков. Заверши одну из сохранённых тренировок, чтобы начать новую."]) }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        if let previous=try? Data(contentsOf:url) {
            let decoded=try? JSONDecoder().decode(Value.self,from:previous)
            if decoded==nil || decoded.map({ retired?($0) ?? false }) == true {
                guard files().count<64 else { throw NSError(domain:"RoadwiseDraftLimit",code:64,userInfo:[NSLocalizedDescriptionKey:"Достигнут лимит черновиков. Заверши одну из сохранённых тренировок, чтобы начать новую."]) }
                let backup=directory.appendingPathComponent(prefix+"-retired-"+UUID().uuidString+".json")
                #if os(iOS)
                try previous.write(to:backup,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                #else
                try previous.write(to:backup,options:.atomic)
                #endif
            }
        }
        #if os(iOS)
        try JSONEncoder().encode(value).write(to:url,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(value).write(to:url,options:.atomic)
        #endif
    }
    func remove(where matches:(Value)->Bool)throws {
        for file in files() {
            if let value=try? JSONDecoder().decode(Value.self,from:Data(contentsOf:file)),matches(value) { try FileManager.default.removeItem(at:file) }
        }
    }
}

struct ResolvedQuestionText {
    let text:BankText
    let original:Bool
    let authored:Bool
    let translated:Bool
    let fallback:Bool
    var sourceLanguage:AppLanguage { authored ? .ru : .pl }
    static func resolve(_ question:BankQuestion,translation:BankTranslation?,language:AppLanguage,preferOriginal:Bool,catalog:TranslationCatalog)->Self {
        let authored=question.explanation != nil,sourceLanguage:AppLanguage=authored ? .ru : .pl
        if preferOriginal || language==sourceLanguage { return .init(text:question.original,original:true,authored:authored,translated:false,fallback:false) }
        guard authored || question.translation(translation) != nil else { return .init(text:question.original,original:true,authored:authored,translated:false,fallback:true) }
        let base=authored ? question.original : question.translation(translation)!
        let complete=language == .ru || catalog.hasEntry(base.prompt,language:language) && base.options.allSatisfy { catalog.hasEntry($0.label,language:language) || !$0.label.contains(where:{$0.isLetter}) }
        guard complete else { return .init(text:question.original,original:true,authored:authored,translated:false,fallback:true) }
        let output=BankText(prompt:catalog.render(base.prompt,language:language),options:base.options.map { .init(id:$0.id,label:catalog.render($0.label,language:language)) })
        return .init(text:output,original:false,authored:authored,translated:true,fallback:false)
    }
}
