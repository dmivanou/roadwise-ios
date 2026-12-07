import Foundation

struct AnswerOption: Codable, Identifiable, Equatable { let id: String; let label: String }
struct Exercise: Codable, Identifiable {
    let id, kind, title, prompt: String
    let options: [AnswerOption]
    let correct: [String]
    let explanation, scene: String
    let hideOther: Bool?
    let sourceIds: [String]
    func grade(_ answer: [String]) -> Bool { answer == correct }
}
struct Lesson: Codable, Identifiable {
    let id, title, subtitle: String
    let minutes: Int
    let term, termRu: String
    let theory, sourceIds: [String]
    let scene: String
    let exercises: [Exercise]
}
struct Curriculum: Codable {
    let id, version, title, country, language: String
    let examBank: Bool
    let lessons: [Lesson]
    let quizIds: [String]
    var exercises: [Exercise] { lessons.flatMap(\.exercises) }
    var quiz: [Exercise] { quizIds.compactMap { id in exercises.first { $0.id == id } } }
}
struct ReviewedSource: Codable, Identifiable { let id, title, url, fingerprint: String }
struct RuleSection: Codable, Identifiable {
    let id, title, text: String
    let fingerprint, url: String?
}
struct RuleSource: Codable, Identifiable {
    let country, title, sourceName, sourceUrl, machineUrl, originalLanguage, coverage: String
    let retrievedAt, revision, fingerprint, attribution: String
    let sourceUpdatedAt: String?
    let sections: [RuleSection]
    var stale: Bool?
    let contentReady: Bool?
    let reviewNote: String?
    var id: String { country }
    func matches(_ ids: [String], reviewed: [ReviewedSource]) -> Bool {
        !ids.isEmpty && ids.allSatisfy { id in
            guard let ref = reviewed.first(where: { $0.id == id }) else { return false }
            return sections.contains { $0.id == id && $0.fingerprint == ref.fingerprint }
        }
    }
    static func parseDate(_ value: String) -> Date? {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
    var valid: Bool {
        ["DE", "KZ", "PL", "GB"].contains(country) && sections.count <= 1000 && Set(sections.map(\.id)).count == sections.count &&
        [sourceUrl, machineUrl].allSatisfy { URL(string: $0)?.scheme == "https" } &&
        Self.parseDate(retrievedAt) != nil
    }
}
struct BankText: Codable { let prompt: String; let options: [AnswerOption] }
struct BankTranslation: Codable { let sourceFingerprint, prompt: String; let options: [AnswerOption] }
struct BankQuestion: Codable, Identifiable {
    let id, sourceId, fingerprint: String
    let sourceRow, points: Int
    let original: BankText
    let correct: [String]
    let media: String?
    let country, topic, explanation, sourceURL: String?
    let rulePoints: [String]?
    let section:String?
    func translation(_ candidate: BankTranslation?) -> BankText? {
        guard let t = candidate, t.sourceFingerprint == fingerprint, !t.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              t.options.map(\.id) == original.options.map(\.id), t.options.allSatisfy({ !$0.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) else { return nil }
        return BankText(prompt: t.prompt, options: t.options)
    }
}
struct QuestionBank: Codable { let retrievedAt: String; let totalCategoryB, withheldMedia: Int; let questions: [BankQuestion] }
struct Translations: Codable { let questions: [String: BankTranslation] }
struct BankProvider: Codable, Identifiable {
    let country, name, status, publisher, url, note: String
    var id: String { country }
}
struct Account: Codable, Equatable { let id, name, email: String }
struct Session: Codable { let user: Account; let accessToken, refreshToken: String; let accessExpiresAt, refreshExpiresAt: Double }
struct RememberedAccount: Codable { let user: Account; let biometric: Bool }
struct Outcome: Codable, Equatable { let id: String; let correct: Bool }
struct LearningEvent: Codable, Identifiable, Equatable {
    let id, kind: String
    let lessonId: String?
    let version: String
    let completedAt: Double
    let day: String
    let answers: [Outcome]
    // The existing API requires explicit JSON null for non-lesson attempts.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id); try c.encode(kind, forKey: .kind)
        if let lessonId { try c.encode(lessonId, forKey: .lessonId) } else { try c.encodeNil(forKey: .lessonId) }
        try c.encode(version, forKey: .version); try c.encode(completedAt, forKey: .completedAt)
        try c.encode(day, forKey: .day); try c.encode(answers, forKey: .answers)
    }
}
struct StoredProgress: Codable { var events: [LearningEvent] = []; var pending: [String] = [] }
struct ProgressEnvelope: Codable { let events: [LearningEvent] }

struct AuthoredLesson: Codable, Identifiable {
    let id, title, subtitle: String
    let scene: String?
    let theory, rulePoints, questionIDs: [String]
}
struct AuthoredSource:Codable {
    let url:String
    let title, edition, editionDate, status, attribution, checkedAt, retrievedAt:String?
}
struct AuthoredBank: Codable {
    let version, retrievedAt, sourceURL, reviewStatus: String
    let questions: [BankQuestion]
    let lessons: [AuthoredLesson]
    let coverageNotes:[String]?
    let currentness:String?
    let sources:[AuthoredSource]?
}
struct CountryDescriptor: Codable, Identifiable {
    let country, name, filename, drivingSide: String
    var id:String { country }
}
struct Library {
    let understanding:[String:UnderstandingCourse]
    let authored:[String:AuthoredBank]
    let countries:[CountryDescriptor]
    let belarus: AuthoredBank
    let curriculum: Curriculum
    let reviewed: [ReviewedSource]
    let sources: [RuleSource]
    let bank: QuestionBank
    let translations: Translations
    let providers: [BankProvider]
    let holds: [String: String]
    var allBankQuestions: [BankQuestion] { bank.questions + authored.values.flatMap(\.questions) }
    func authoredBank(country:String)->AuthoredBank? { authored[country] }
    func countryName(_ country:String)->String { rwText(countries.first { $0.country==country }?.name ?? country) }
    func authoredQuestions(country:String)->[BankQuestion] { authored[country]?.questions ?? [] }
    func questions(country:String) -> [BankQuestion] { country == "PL" ? availableQuestions : authoredQuestions(country:country) }
    var availableQuestions: [BankQuestion] {
        bank.questions.filter { q in q.media == nil && holds[q.id] == nil && !q.original.prompt.isEmpty && q.correct.count == 1 && q.original.options.contains { $0.id == q.correct[0] } }
    }
    init(directory: URL) throws {
        func load<T: Decodable>(_ name: String) throws -> T { try JSONDecoder().decode(T.self, from: Data(contentsOf: directory.appendingPathComponent(name + ".json"))) }
        countries = try load("authored-countries")
        var authoredMap:[String:AuthoredBank] = [:]
        var questionIDs=Set<String>(), lessonIDs=Set<String>()
        for descriptor in countries {
            guard authoredMap[descriptor.country] == nil, descriptor.filename.range(of:"^[a-z0-9-]+$",options:.regularExpression) != nil else { throw CocoaError(.fileReadCorruptFile) }
            let content:AuthoredBank = try load(descriptor.filename)
            guard ["left","right"].contains(descriptor.drivingSide),
                URL(string:content.sourceURL)?.scheme == "https",
                (RuleSource.parseDate(content.retrievedAt) != nil || content.retrievedAt.range(of:"^20[0-9]{2}-[0-9]{2}-[0-9]{2}$",options:.regularExpression) != nil),
                content.reviewStatus == "draft-not-expert-reviewed",
                !content.questions.isEmpty, !content.lessons.isEmpty,
                Set(content.questions.map(\.id)).count == content.questions.count,
                Set(content.lessons.map(\.id)).count == content.lessons.count,
                content.questions.allSatisfy({ q in
                    q.country == descriptor.country && q.sourceId == q.id && q.media == nil &&
                    q.fingerprint.range(of:"^[a-f0-9]{64}$",options:.regularExpression) != nil &&
                    !q.original.prompt.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty &&
                    q.original.options.count >= 2 && Set(q.original.options.map(\.id)).count == q.original.options.count &&
                    q.original.options.allSatisfy { !$0.label.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty } &&
                    q.correct.count == 1 && q.original.options.contains { q.correct.contains($0.id) } &&
                    !(q.explanation?.isEmpty ?? true) && !(q.rulePoints?.isEmpty ?? true) &&
                    (q.sourceURL == nil || URL(string:q.sourceURL!)?.scheme == "https")
                }),
                content.lessons.allSatisfy({ lesson in
                    !lesson.theory.isEmpty && !lesson.rulePoints.isEmpty && !lesson.questionIDs.isEmpty &&
                    Set(lesson.questionIDs).count == lesson.questionIDs.count &&
                    lesson.questionIDs.allSatisfy { id in content.questions.contains { $0.id==id } }
                }),
                questionIDs.isDisjoint(with:content.questions.map(\.id)), lessonIDs.isDisjoint(with:content.lessons.map(\.id)),
                descriptor.drivingSide != "left" || content.lessons.allSatisfy({ $0.scene == nil }) else { throw CocoaError(.fileReadCorruptFile) }
            questionIDs.formUnion(content.questions.map(\.id)); lessonIDs.formUnion(content.lessons.map(\.id))
            authoredMap[descriptor.country] = content
        }
        authored = authoredMap
        var understandingMap:[String:UnderstandingCourse]=[:]
        for country in countries {
            let file=directory.appendingPathComponent("understanding-"+country.country.lowercased()+".json")
            if FileManager.default.fileExists(atPath:file.path) {
                let course=try JSONDecoder().decode(UnderstandingCourse.self,from:Data(contentsOf:file))
                guard course.country==country.country,course.valid(questions:authoredMap[country.country]!.questions) else { throw CocoaError(.fileReadCorruptFile) }
                understandingMap[country.country]=course
            }
        }
        understanding=understandingMap
        guard let by=authored["BY"] else { throw CocoaError(.fileReadCorruptFile) }
        belarus = by; curriculum = try load("germany-module"); reviewed = try load("germany-reviewed-sources")
        sources = try load("source-snapshots"); bank = try load("poland-b")
        translations = try load("poland-b.ru"); providers = countries.map { BankProvider(country:$0.country,name:$0.name,status:"authored-preview",publisher:AppBrand.name,url:authoredMap[$0.country]!.sourceURL,note:"Авторские занятия и задания Roadwise по правилам страны. Учебная версия, не официальный экзаменационный банк.") }; holds = try load("holds")
        guard curriculum.lessons.count > 0, curriculum.quiz.count == curriculum.quizIds.count, sources.allSatisfy(\.valid) else { throw CocoaError(.fileReadCorruptFile) }
    }
}
