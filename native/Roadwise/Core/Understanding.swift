import Foundation
import CryptoKit

/// Independently authored learning cases. Never part of the official question catalogue.
struct UnderstandingText:Codable {
    let prompt:String
    let options:[AnswerOption]
    let explanation,reasonPrompt:String
    let reasonOptions:[AnswerOption]
}
struct UnderstandingCase:Codable,Identifiable {
    let id,conceptID,baseQuestionID,baseFingerprint,role:String
    let prompt:String
    let options:[AnswerOption]
    let correct:[String]
    let explanation,reasonPrompt:String
    let reasonOptions:[AnswerOption]
    let correctReason,sourceURL:String
    let rulePoints:[String]
    let scene:String?
    let translations:[String:UnderstandingText]
    var original:UnderstandingText { .init(prompt:prompt,options:options,explanation:explanation,reasonPrompt:reasonPrompt,reasonOptions:reasonOptions) }
    var fingerprint:String {
        // A translation correction may change the condition a learner actually saw.
        // Keep the history, but don't grade it against a changed text revision.
        let translated=translations.keys.sorted().flatMap { language -> [String] in
            guard let t=translations[language] else { return [] }
            return [language,t.prompt,t.explanation,t.reasonPrompt]+t.options.flatMap{[$0.id,$0.label]}+t.reasonOptions.flatMap{[$0.id,$0.label]}
        }
        let fields=[id,conceptID,baseQuestionID,baseFingerprint,role,prompt,explanation,reasonPrompt,correctReason,sourceURL,scene ?? "none"]+correct+rulePoints+options.flatMap{[$0.id,$0.label]}+reasonOptions.flatMap{[$0.id,$0.label]}+translated
        let data=(try? JSONEncoder().encode(fields)) ?? Data()
        return SHA256.hash(data:data).map { String(format:"%02x",$0) }.joined()
    }
    func text(language:AppLanguage,original:Bool=false)->UnderstandingText { original || language == .ru ? self.original : translations[language.rawValue] ?? self.original }
    func grade(decision:String,reason:String)->Bool { correct == [decision] && correctReason == reason }
    func valid(country:String,questions:[BankQuestion])->Bool {
        func labels(_ opts:[AnswerOption])->Bool { opts.count==3 && Set(opts.map(\.id)).count==3 && Set(opts.map { $0.label.trimmingCharacters(in:.whitespacesAndNewlines).lowercased() }).count==3 && opts.allSatisfy { !$0.id.isEmpty && !$0.label.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty } }
        guard id.hasPrefix(country.lowercased()+"-understanding-"),conceptID.hasPrefix(country.lowercased()+"-"),["worked","practice","transfer"].contains(role),
            questions.contains(where:{$0.id==baseQuestionID && $0.fingerprint==baseFingerprint && $0.country==country}),
            labels(options),labels(reasonOptions),correct.count==1,options.contains(where:{$0.id==correct[0]}),reasonOptions.contains(where:{$0.id==correctReason}),
            !prompt.isEmpty,!explanation.isEmpty,!reasonPrompt.isEmpty,!rulePoints.isEmpty,URL(string:sourceURL)?.scheme=="https",(scene==nil || (country != "GB" && ["right","left"].contains(scene!))) else { return false }
        return AppLanguage.allCases.filter{$0 != .ru}.allSatisfy { language in
            guard let t=translations[language.rawValue] else { return false }
            return !t.prompt.isEmpty && !t.explanation.isEmpty && !t.reasonPrompt.isEmpty && labels(t.options) && labels(t.reasonOptions) && t.options.map(\.id)==options.map(\.id) && t.reasonOptions.map(\.id)==reasonOptions.map(\.id)
        }
    }
}
struct UnderstandingConcept:Codable,Identifiable {
    let id,title:String
    let translations:[String:String]
    func text(language:AppLanguage)->String { language == .ru ? title : translations[language.rawValue] ?? title }
}
struct UnderstandingCourse:Codable {
    let country,version,reviewStatus:String
    let cases:[UnderstandingCase]
    var concepts:[UnderstandingConcept]?=nil
    var conceptIDs:[String] { var seen=Set<String>();return cases.compactMap { seen.insert($0.conceptID).inserted ? $0.conceptID : nil } }
    func cases(concept:String)->[UnderstandingCase] { cases.filter{$0.conceptID==concept} }
    func title(concept:String,bank:AuthoredBank,language:AppLanguage = .ru)->String {
        if let item=concepts?.first(where:{$0.id==concept}) { return item.text(language:language) }
        guard let id=cases.first(where:{$0.conceptID==concept})?.baseQuestionID else { return "Разобрать ситуацию" }
        return bank.lessons.first(where:{$0.questionIDs.contains(id)})?.title.components(separatedBy:" · ").first ?? "Разобрать ситуацию"
    }
    func valid(questions:[BankQuestion])->Bool {
        LearningPreferences.countries.contains(country) && !version.isEmpty && reviewStatus=="draft-not-expert-reviewed" && !cases.isEmpty && Set(cases.map(\.id)).count==cases.count &&
        concepts.map { items in Set(items.map(\.id))==Set(conceptIDs) && items.count==conceptIDs.count && items.allSatisfy { item in !item.title.isEmpty && AppLanguage.allCases.filter{$0 != .ru}.allSatisfy { language in !item.translations[language.rawValue,default:""].isEmpty } } } == true && cases.allSatisfy{$0.valid(country:country,questions:questions)} && conceptIDs.allSatisfy { concept in
            let group=cases(concept:concept)
            return group.count==4 && group.filter{$0.role=="worked"}.count==1 && group.filter{$0.role=="practice"}.count==1 && group.filter{$0.role=="transfer"}.count==2 && Set(group.map(\.prompt)).count==4
        }
    }
}
struct UnderstandingResponse:Codable,Identifiable,Equatable {
    let id,owner,country,caseID,fingerprint,decision,reason,mode:String
    let completedAt:Double
    var structurallyValid:Bool { UUID(uuidString:id) != nil && !owner.isEmpty && LearningPreferences.countries.contains(country) && !caseID.isEmpty && fingerprint.count==64 && !decision.isEmpty && !reason.isEmpty && ["practice","transfer","review"].contains(mode) && completedAt.isFinite && completedAt>0 }
    func matches(_ c:UnderstandingCase)->Bool { caseID==c.id && fingerprint==c.fingerprint && c.role != "worked" && c.options.contains{$0.id==decision} && c.reasonOptions.contains{$0.id==reason} }
}
struct UnderstandingDraft:Codable {
    let id,owner,country,conceptID:String
    let caseIDs,fingerprints:[String]
    let mode:String
    var index=0
    var decision:String?=nil
    var reason:String?=nil
    var checked=false
    var responseID:String=UUID().uuidString
    func reconciled(records:[UnderstandingResponse],course:UnderstandingCourse)->Self {
        var next=self
        guard caseIDs.indices.contains(index),let c=course.cases.first(where:{$0.id==caseIDs[index]}),
            let saved=records.first(where:{$0.id==responseID && $0.owner==owner && $0.country==country && $0.matches(c)}) else { return next }
        next.decision=saved.decision;next.reason=saved.reason;next.checked=true
        return next
    }
    func valid(owner:String,course:UnderstandingCourse)->Bool {
        UUID(uuidString:id) != nil && self.owner==owner && country==course.country && course.conceptIDs.contains(conceptID) && ["learn","review"].contains(mode) && !caseIDs.isEmpty && caseIDs.count<=4 && Set(caseIDs).count==caseIDs.count && fingerprints.count==caseIDs.count && caseIDs.indices.contains(index) && UUID(uuidString:responseID) != nil &&
        zip(caseIDs,fingerprints).allSatisfy { id,fp in course.cases.contains{$0.id==id && $0.fingerprint==fp && $0.conceptID==conceptID} } &&
        course.cases.first(where:{$0.id==caseIDs[index]}).map { c in (decision==nil || c.options.contains{$0.id==decision}) && (reason==nil || c.reasonOptions.contains{$0.id==reason}) && (!checked || c.role=="worked" || (decision != nil && reason != nil)) } == true
    }
}
enum UnderstandingProgress {
    static func answeredToday(course:UnderstandingCourse,records:[UnderstandingResponse],now:Date=Date(),calendar:Calendar = .current)->Int {
        Set(current(records,course:course).filter { calendar.isDate(Date(timeIntervalSince1970:$0.completedAt/1000),inSameDayAs:now) }.map(\.caseID)).count
    }
    static func current(_ records:[UnderstandingResponse],course:UnderstandingCourse)->[UnderstandingResponse] {
        records.filter { r in r.structurallyValid && r.country==course.country && course.cases.contains{r.matches($0)} }.sorted { $0.completedAt==$1.completedAt ? $0.id<$1.id : $0.completedAt<$1.completedAt }
    }
    static func nextCases(concept:String,course:UnderstandingCourse,records:[UnderstandingResponse],review:Bool,now:Double=Date().timeIntervalSince1970*1000)->[UnderstandingCase] {
        let group=course.cases(concept:concept),transfers=group.filter{$0.role=="transfer"},history=current(records,course:course).filter { r in group.contains{$0.id==r.caseID} }
        if !review { return group.filter{$0.role != "transfer" || $0.id==transfers.first?.id} }
        if history.isEmpty { return group.filter{$0.role != "transfer" || $0.id==transfers.first?.id} }
        let wrong=group.filter { c in history.last(where:{$0.caseID==c.id}).map{!c.grade(decision:$0.decision,reason:$0.reason)} ?? false }
        if !wrong.isEmpty { return Array(wrong.prefix(2)) }
        // Reserve the second transfer case for delayed recall; immediate retry cannot expose it.
        if let last=history.last,last.completedAt+86400000<=now,let unseen=transfers.first(where:{c in !history.contains{$0.caseID==c.id}}) { return [unseen] }
        let familiar=transfers.filter { c in history.contains{$0.caseID==c.id} }
        return Array((familiar.isEmpty ? Array(transfers.prefix(1)) : familiar).prefix(2))
    }
    static func dueConcepts(course:UnderstandingCourse,records:[UnderstandingResponse],now:Double=Date().timeIntervalSince1970*1000)->[String] {
        course.conceptIDs.filter { dueAt(concept:$0,course:course,records:records).map{$0<=now} ?? false }
    }
    static func dueAt(concept:String,course:UnderstandingCourse,records:[UnderstandingResponse])->Double? {
        let group=course.cases(concept:concept),history=current(records,course:course).filter{item in group.contains{$0.id==item.caseID}}
        let unresolved=group.compactMap { c -> UnderstandingResponse? in
            guard let last=history.last(where:{$0.caseID==c.id}),!c.grade(decision:last.decision,reason:last.reason) else { return nil };return last
        }
        if let wrong=unresolved.min(by:{$0.completedAt<$1.completedAt}) { return wrong.completedAt }
        guard let last=history.last,let c=group.first(where:{$0.id==last.caseID}) else { return nil }
        return last.completedAt+(c.grade(decision:last.decision,reason:last.reason) ? 86400000 : 0)
    }
    static func hasUnresolvedMistake(concept:String,course:UnderstandingCourse,records:[UnderstandingResponse])->Bool {
        let history=current(records,course:course)
        return course.cases(concept:concept).contains { c in history.last(where:{$0.caseID==c.id}).map{!c.grade(decision:$0.decision,reason:$0.reason)} ?? false }
    }
    static func started(course:UnderstandingCourse,records:[UnderstandingResponse])->Set<String> {
        let ids=Set(current(records,course:course).map(\.caseID))
        return Set(course.conceptIDs.filter{concept in course.cases(concept:concept).contains{ids.contains($0.id)}})
    }
    static func firstTransferSuccesses(course:UnderstandingCourse,records:[UnderstandingResponse])->Int {
        let history=current(records,course:course)
        return course.cases.filter{$0.role=="transfer"}.filter { c in history.first(where:{$0.caseID==c.id}).map{c.grade(decision:$0.decision,reason:$0.reason)} ?? false }.count
    }
    static func transferAttempts(course:UnderstandingCourse,records:[UnderstandingResponse])->Int {
        let ids=Set(course.cases.filter{$0.role=="transfer"}.map(\.id))
        return Set(current(records,course:course).filter{ids.contains($0.caseID)}.map(\.caseID)).count
    }
}

/// Local, identity-free evidence for a later learner study; no network or automatic sharing.
struct UnderstandingEvidence:Codable {
    struct Entry:Codable {
        let caseID,conceptID,role,caseFingerprint:String
        let firstCompletedAttempt,actionCorrect,reasonCorrect:Bool
        let hoursSinceFirstStudy:Double
    }
    let country,contentVersion:String
    let scope:String
    let entries:[Entry]
    static func make(course:UnderstandingCourse,records:[UnderstandingResponse])->Self {
        let history=UnderstandingProgress.current(records,course:course),start=history.first?.completedAt ?? 0
        var seen=Set<String>()
        let entries=history.compactMap { r->Entry? in
            guard let c=course.cases.first(where:{$0.id==r.caseID}) else { return nil }
            return .init(caseID:c.id,conceptID:c.conceptID,role:c.role,caseFingerprint:c.fingerprint,firstCompletedAttempt:seen.insert(c.id).inserted,actionCorrect:c.correct==[r.decision],reasonCorrect:c.correctReason==r.reason,hoursSinceFirstStudy:((r.completedAt-start)/3600000*100).rounded()/100)
        }
        return .init(country:course.country,contentVersion:course.version,scope:"First completed attempts, not first viewing of a case. Authored learning evidence only; no independent held-out assessment, exam readiness or driving safety claim. No account identity, exact dates or private notes included.",entries:entries)
    }
    var json:String { let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys];return (try? encoder.encode(self)).flatMap{String(data:$0,encoding:.utf8)} ?? "{}" }
}
struct UnderstandingStore {
    let directory:URL
    private func prefix(_ owner:String)->String { "understanding-"+SHA256.hash(data:Data(owner.utf8)).map{String(format:"%02x",$0)}.joined() }
    func file(owner:String)->URL { directory.appendingPathComponent(prefix(owner)+".json") }
    func load(owner:String)throws->[UnderstandingResponse] {
        let url=file(owner:owner)
        guard FileManager.default.fileExists(atPath:url.path) else { return [] }
        let result=try JSONDecoder().decode([UnderstandingResponse].self,from:Data(contentsOf:url))
        guard result.count<=10000,Set(result.map(\.id)).count==result.count,result.allSatisfy({$0.owner==owner && $0.structurallyValid}) else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }
    func append(_ response:UnderstandingResponse,course:UnderstandingCourse)throws->[UnderstandingResponse] {
        guard response.structurallyValid,response.country==course.country,course.cases.contains(where:{response.matches($0)}) else { throw CocoaError(.fileWriteInvalidFileName) }
        var values=try load(owner:response.owner)
        if let old=values.first(where:{$0.id==response.id}) { guard old==response else { throw CocoaError(.fileWriteFileExists) };return values }
        guard values.count<10000 else { throw CocoaError(.fileWriteOutOfSpace) };values.append(response)
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        #if os(iOS)
        try JSONEncoder().encode(values).write(to:file(owner:response.owner),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(values).write(to:file(owner:response.owner),options:.atomic)
        #endif
        return values
    }
    func archive(owner:String,country:String)->DraftArchive<UnderstandingDraft> {
        let name=prefix(owner)+"-draft-"+country
        return .init(directory:directory,prefix:name,legacy:directory.appendingPathComponent(name+".json"))
    }
}

/// Restore the question context to feedback fragments reused in legacy theory.
enum ContextualTheory {
    static func example(paragraph:String,questions:[BankQuestion])->BankQuestion? { questions.first{$0.explanation==paragraph} }
}
