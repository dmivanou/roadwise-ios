import Foundation

/// Hand-bound scenarios. A topic alone must never select a road layout.
struct QuestionVisual: Codable, Identifiable {
    enum Kind: String, Codable { case rightFirst, laneChange, gateClosing, redSignal, crosswalkDistance, leftTurn, pedestrianCrossing }
    let question: BankQuestion
    let kind: Kind
    let givenDistance, minimumDistance: Double?
    let bothSides: Bool?
    let greenSignals: Bool?
    let pedestrianEntering: Bool?
    var id: String { question.id }
    func matches(_ candidate: BankQuestion) -> Bool {
        guard candidate.country != "GB", candidate.media == nil else { return false }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        guard let expected = try? encoder.encode(question), let actual = try? encoder.encode(candidate) else { return false }
        return expected == actual
    }
    var valid: Bool {
        guard ["DE","BY","KZ","PL","RU","UZ"].contains(question.country ?? ""),
              question.media == nil, question.explanation != nil, question.correct.count == 1 else { return false }
        if kind == .leftTurn {
            return greenSignals != nil && pedestrianEntering == nil && givenDistance == nil && minimumDistance == nil && bothSides == nil
        }
        if kind == .pedestrianCrossing {
            return pedestrianEntering != nil && greenSignals == nil && givenDistance == nil && minimumDistance == nil && bothSides == nil
        }
        guard greenSignals == nil && pedestrianEntering == nil else { return false }
        if kind == .crosswalkDistance {
            guard let givenDistance, let minimumDistance else { return false }
            return givenDistance.isFinite && minimumDistance.isFinite && givenDistance > 0 && givenDistance < minimumDistance && minimumDistance <= 15
        }
        return givenDistance == nil && minimumDistance == nil && bothSides == nil
    }
}
struct QuestionVisualCatalogue: Codable {
    let version: Int
    let scenes: [QuestionVisual]
    func scene(for question: BankQuestion) -> QuestionVisual? {
        guard version == 1 else { return nil }
        let candidates = scenes.filter { $0.id == question.id }
        guard candidates.count == 1, let scene = candidates.first, scene.valid, scene.matches(question) else { return nil }
        return scene
    }
}
struct VisualPose: Equatable {
    var x, z, heading: Double
    var exitBoundary = 13.5
    var visibility: Double { max(0,min(1,(exitBoundary-max(abs(x),abs(z)))/2)) }
}
struct QuestionVisualFrame {
    let blue: VisualPose
    let orange: VisualPose?
    let pedestrian: VisualPose?
    let gateAngle, zoneOpacity: Double
    let redSignal: Bool
    static let duration = 4.4
    struct ReviewStep:Equatable {
        let time:Double
        let caption:String
    }
    static func reviewSteps(for scene:QuestionVisual)->[ReviewStep] {
        switch scene.kind {
        case .rightFirst,.leftTurn:
            return [.init(time:0,caption:"Синяя машина ждёт"),.init(time:1.7,caption:"Оранжевая машина освободила перекрёсток"),.init(time:3,caption:"Синяя машина проезжает"),.init(time:duration,caption:"Проезд завершён")]
        case .laneChange:
            return [.init(time:0,caption:"Синяя машина ждёт"),.init(time:1.8,caption:"Оранжевая машина проехала"),.init(time:3,caption:"Синяя машина перестраивается"),.init(time:duration,caption:"Перестроение завершено")]
        case .pedestrianCrossing:
            return [.init(time:0,caption:"Синяя машина ждёт"),.init(time:1.7,caption:"Пешеход освободил проезжую часть"),.init(time:3,caption:"Синяя машина проезжает"),.init(time:duration,caption:"Проезд завершён")]
        case .gateClosing:
            return [.init(time:0,caption:"Машина остаётся перед переездом"),.init(time:1.2,caption:"Шлагбаум опускается"),.init(time:2.5,caption:"Шлагбаум закрыт. Машина остаётся на месте")]
        case .redSignal:
            return [.init(time:0,caption:"Красный сигнал. Машина остаётся перед переездом")]
        case .crosswalkDistance:
            return [.init(time:0.5,caption:"Показано расстояние из условия и граница ограничения")]
        }
    }
    static func frame(_ scene: QuestionVisual, review: Bool, time: Double) -> Self {
        let t = review ? max(0,time) : 0
        func smooth(_ t: Double) -> Double { let p = min(1,max(0,t)); return p*p*(3-2*p) }
        var a = VisualPose(x:2.55,z:11,heading:0), b: VisualPose? = nil, pedestrian: VisualPose? = nil
        switch scene.kind {
        case .rightFirst:
            b = VisualPose(x:11-29*smooth(t/1.7),z:-2.55,heading:Double.pi/2)
            a.z = 11-29*smooth((t-1.9)/1.9)
        case .laneChange:
            b = VisualPose(x:-2.55,z:8-26*smooth(t/1.8),heading:0)
            let p = smooth((t-2)/1.8)
            a = VisualPose(x:2.55-5.1*p,z:8-16*p,heading:p > 0 && p < 1 ? atan2(5.1,16) : 0)
        case .leftTurn:
            // Opposing car clears the entire junction before the turn begins.
            b = VisualPose(x:-2.55,z:-11+29*smooth(t/1.7),heading:Double.pi)
            let p = smooth((t-1.9)/2.2)
            if p < 0.2 {
                a = VisualPose(x:2.55,z:8-5*p/0.2,heading:0)
            } else if p < 0.7 {
                let angle = (p-0.2)/0.5 * Double.pi/2
                a = VisualPose(x:-3+5.55*cos(angle),z:3-5.55*sin(angle),heading:angle)
            } else {
                a = VisualPose(x:-3-15*(p-0.7)/0.3,z:-2.55,heading:Double.pi/2)
            }
        case .pedestrianCrossing:
            let start = scene.pedestrianEntering == true ? 5.15 : 2.55
            pedestrian = VisualPose(x:start-(start+6.5)*smooth(t/1.7),z:0,heading:Double.pi/2)
            a.z = 5-23*smooth((t-1.9)/1.9)
            a.exitBoundary = 8.5
        case .gateClosing, .redSignal: a.z = 8
        case .crosswalkDistance: a = VisualPose(x:3.8,z:-5.5+(scene.givenDistance ?? 0)+1.775,heading:0)
        }
        return Self(blue:a,orange:b,pedestrian:pedestrian,gateAngle:scene.kind == .redSignal ? 1.3 : 0.65*(1-smooth(t/2.4)),zoneOpacity:review ? smooth(t/0.4)*0.25 : 0,redSignal:scene.kind == .redSignal)
    }
}
