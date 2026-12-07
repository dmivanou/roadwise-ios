import Foundation

enum Learning {
    static func retained(_ events:[LearningEvent])->Set<String> {
        var states:[String:(String,Int)]=[:]
        for event in merge(events) {
            for answer in event.answers {
                let previous=states[answer.id]
                let streak=answer.correct ? (previous?.0 != event.day ? (previous?.1 ?? 0)+1 : max(1,previous?.1 ?? 0)) : 0
                states[answer.id]=(event.day,streak)
            }
        }
        return Set(states.filter { $0.value.1>=2 }.map(\.key))
    }
    static func day(_ date: Date = Date(), timeZone:TimeZone = .current) -> String {
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone; formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
    static func valid(_ event: LearningEvent, curriculum: Curriculum, now: Double = Date().timeIntervalSince1970 * 1000) -> Bool {
        guard event.id.range(of: "^[A-Za-z0-9_-]{16,80}$", options: .regularExpression) != nil,
              event.version == curriculum.version, ["lesson", "quiz", "review"].contains(event.kind),
              event.completedAt.isFinite, event.completedAt.rounded() == event.completedAt,
              event.completedAt >= 1780000000000, event.completedAt <= now + 300000,
              !event.answers.isEmpty, event.answers.count <= curriculum.exercises.count,
              Set(event.answers.map(\.id)).count == event.answers.count,
              event.answers.allSatisfy({ answer in curriculum.exercises.contains { $0.id == answer.id } }) else { return false }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier: "en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT: 0); formatter.dateFormat = "yyyy-MM-dd"; formatter.isLenient = false
        guard let date = formatter.date(from: event.day), formatter.string(from: date) == event.day,
              abs(date.timeIntervalSince1970 / 86400 - floor(event.completedAt / 86400000)) <= 1 else { return false }
        let expected: [String]?
        if event.kind == "lesson" {
            guard let lesson = curriculum.lessons.first(where: { $0.id == event.lessonId }) else { return false }
            expected = lesson.exercises.map(\.id)
        } else {
            guard event.lessonId == nil else { return false }
            expected = event.kind == "quiz" ? curriculum.quizIds : nil
        }
        return expected.map { Set($0) == Set(event.answers.map(\.id)) } ?? true
    }
    static func merge(_ groups: [LearningEvent]...) -> [LearningEvent] {
        var map: [String: LearningEvent] = [:]
        for event in groups.flatMap({ $0 }) where map[event.id] == nil { map[event.id] = event }
        return map.values.sorted { $0.completedAt == $1.completedAt ? $0.id < $1.id : $0.completedAt < $1.completedAt }
    }
}
struct ProgressSummary {
    var completed: Set<String> = []
    var mistakes: [String] = []
    var xp = 0, dailyXP = 0, streak = 0
    var bestQuiz: Int?
    init(events: [LearningEvent], today: String = Learning.day()) {
        var latest: [String: Bool] = [:], daily: [String: Int] = [:], awarded: Set<String> = []
        for e in Learning.merge(events) {
            for answer in e.answers { latest[answer.id] = answer.correct }
            if e.kind == "lesson", let id = e.lessonId { completed.insert(id) }
            if e.kind == "quiz" { bestQuiz = max(bestQuiz ?? 0, e.answers.filter(\.correct).count) }
            let day = Learning.day(Date(timeIntervalSince1970: e.completedAt / 1000))
            let key = "\(day):\(e.kind):\(e.lessonId ?? "")"
            if awarded.insert(key).inserted { daily[day, default: 0] += e.kind == "review" ? 10 : 20 }
        }
        mistakes = latest.filter { !$0.value }.map(\.key).sorted()
        xp = daily.values.reduce(0, +); dailyXP = daily[today] ?? 0
        let format = DateFormatter(); format.locale = Locale(identifier: "en_US_POSIX"); format.timeZone = TimeZone(secondsFromGMT: 0); format.dateFormat = "yyyy-MM-dd"
        if var date = format.date(from: today) {
            if daily[today] == nil { date = date.addingTimeInterval(-86400) }
            while daily[format.string(from: date)] != nil { streak += 1; date = date.addingTimeInterval(-86400) }
        }
    }
}
struct RoadPoint: Equatable { let x, y: Double }
enum RoadGeometry {
    static let straight = [RoadPoint(x: 175, y: 260), RoadPoint(x: 175, y: 18)]
    static let left = [RoadPoint(x: 175, y: 260), RoadPoint(x: 175, y: 158), RoadPoint(x: 166, y: 134), RoadPoint(x: 140, y: 125), RoadPoint(x: 18, y: 125)]
    static func distance(_ a: RoadPoint, _ b: RoadPoint) -> Double { hypot(a.x - b.x, a.y - b.y) }
    static func matches(_ points: [RoadPoint], turning: Bool) -> Bool {
        let path = turning ? Array(left.dropLast()) + [RoadPoint(x:-20,y:125)] : [straight[0],RoadPoint(x:175,y:-20)]
        guard points.count >= 2, points.allSatisfy({ $0.x.isFinite && $0.y.isFinite }), distance(points[0], path[0]) <= 38 else { return false }
        let end = points.last!
        guard turning ? (end.x <= 80 && end.x >= -20 && abs(end.y-125) <= 23) : (end.y <= 80 && end.y >= -20 && abs(end.x-175) <= 23) else { return false }
        // Sampling density depends on finger speed and device frame rate. Validate the
        // continuous segments, including sparse gestures, instead of requiring events.
        var samples: [RoadPoint] = []
        for (a,b) in zip(points,points.dropFirst()) {
            let length = distance(a,b)
            guard length < 600 else { return false }
            let count = max(1,Int(ceil(length/8)))
            for step in 0...count { let t = Double(step)/Double(count); samples.append(.init(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t)) }
        }
        var previous = -Double.infinity
        for point in samples {
            var best = Double.infinity, progress = 0.0, offset = 0.0
            for i in 0..<(path.count - 1) {
                let a = path[i], b = path[i + 1], length = distance(a, b)
                let t = max(0, min(1, ((point.x-a.x)*(b.x-a.x)+(point.y-a.y)*(b.y-a.y))/(length*length)))
                let d = distance(point, RoadPoint(x: a.x+(b.x-a.x)*t, y: a.y+(b.y-a.y)*t))
                if d < best { best = d; progress = offset + t * length }; offset += length
            }
            if best > 23 || progress < previous - 22 { return false }; previous = max(previous, progress)
        }
        return true
    }
}
