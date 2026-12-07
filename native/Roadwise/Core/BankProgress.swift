import Foundation

struct BankResponse: Codable, Equatable {
    let questionID, fingerprint, selected: String
    let correct: Bool
}
struct BankResult: Codable, Identifiable {
    let id: String
    let completedAt: Double
    let original: Bool
    let answers: [BankResponse]
    var lessonID: String? = nil
    var mode:String? = nil
    var totalQuestions:Int? = nil
    var duration:Double? = nil
    var score: Int { answers.filter(\.correct).count }
    func valid(questions: [BankQuestion]) -> Bool {
        guard UUID(uuidString:id) != nil, completedAt.isFinite, completedAt > 0,
              !answers.isEmpty, answers.count <= 2000, (mode == nil || ["exam","interactive","review"].contains(mode!)),
              (totalQuestions == nil || totalQuestions==answers.count),
              (duration == nil || (duration!.isFinite && duration!>=0 && duration!<=86400)),
              Set(answers.map(\.questionID)).count == answers.count else { return false }
        // Historical versions remain readable; only matching current versions can enter review.
        return answers.allSatisfy { a in
            guard !a.fingerprint.isEmpty, let q = questions.first(where: { $0.id == a.questionID }) else { return false }
            return q.fingerprint != a.fingerprint || ((q.original.options.contains { $0.id == a.selected } || (mode == "exam" && a.selected == "__unanswered")) && a.correct == (q.correct == [a.selected]))
        }
    }
}
enum BankProgress {
    static func completedLessons(_ results:[BankResult], bank:AuthoredBank)->Set<String> {
        Set(results.compactMap { result in
            guard let id=result.lessonID, let lesson=bank.lessons.first(where:{$0.id==id}),
                Set(lesson.questionIDs)==Set(result.answers.map(\.questionID)),
                result.valid(questions:bank.questions),
                result.answers.allSatisfy({ answer in bank.questions.contains { $0.id==answer.questionID && $0.fingerprint==answer.fingerprint } }) else { return nil }
            return id
        })
    }

    static func mistakes(_ results: [BankResult], questions: [BankQuestion]) -> [BankQuestion] {
        var latest: [String: BankResponse] = [:]
        for result in results.sorted(by: { $0.completedAt == $1.completedAt ? $0.id < $1.id : $0.completedAt < $1.completedAt }) {
            for a in result.answers { latest[a.questionID] = a }
        }
        return questions.filter { q in latest[q.id].map { !$0.correct && $0.fingerprint == q.fingerprint } ?? false }
    }
    static func xp(_ results: [BankResult], day: String? = nil) -> Int {
        let days = Set(results.map { Learning.day(Date(timeIntervalSince1970:$0.completedAt / 1000)) })
        return day.map { days.contains($0) ? 20 : 0 } ?? days.count * 20
    }
}
