import Foundation

/// Exhaustive source-bound decisions. Concept art is never a fabricated road reconstruction.
struct QuestionVisualDecision:Codable,Identifiable {
    enum Mode:String,Codable { case scene,interactive,memo,text }
    let id,country,sourcePath,sourceQuestionSHA256,family,reason:String
    let question:BankQuestion?
    let exercise:Exercise?
    let translation:BankTranslation?
    let mode:Mode
    let diagram:LearningDiagram?
    var valid:Bool {
        guard ["DE","BY","KZ","PL","RU","UZ","GB"].contains(country), !id.isEmpty else { return false }
        if mode == .interactive { return country == "DE" && question == nil && exercise?.id == id && diagram == nil }
        guard let question,question.id == id,exercise == nil,question.media == nil,
              (question.country == nil ? country == "PL" : question.country == country) else { return false }
        if mode == .memo {
            guard let diagram,diagram.valid,(diagram.britishFeature == nil || country == "GB"),!diagram.beforeAnswer,!diagram.condition.isEmpty else { return false }
            if let translation { guard question.translation(translation) != nil,diagram.condition == translation.prompt else { return false } }
            // Polish original is checked against its fingerprint-bound translation.
            if question.country != nil && diagram.condition != question.original.prompt { return false }
            return diagram.evidence.allSatisfy { diagram.condition.contains($0) } && diagram.metrics.allSatisfy { diagram.condition.contains($0) }
        }
        return diagram == nil
    }
    func matches(_ candidate:BankQuestion,translation current:BankTranslation?=nil)->Bool {
        guard valid,let question else { return false }
        if let translation { guard let current,Self.equal(translation,current),candidate.translation(current) != nil else { return false } }
        return Self.equal(question,candidate)
    }
    func matches(_ candidate:Exercise)->Bool { valid && mode == .interactive && exercise.map { Self.equal($0,candidate) } == true }
    private static func equal<T:Encodable>(_ a:T,_ b:T)->Bool {
        let e=JSONEncoder();e.outputFormatting=[.sortedKeys]
        guard let a=try? e.encode(a),let b=try? e.encode(b) else { return false };return a==b
    }
}
struct QuestionVisualCoverage:Codable {
    let version:Int
    let excludedCountries:[String]
    let decisions:[QuestionVisualDecision]
    func decision(for q:BankQuestion,translation:BankTranslation?=nil)->QuestionVisualDecision? {
        guard version == 1,!excludedCountries.contains(q.country ?? "PL") else { return nil }
        let candidates=decisions.filter { $0.id == q.id }
        guard candidates.count == 1,let d=candidates.first,d.matches(q,translation:translation) else { return nil };return d
    }
}
struct LearningDiagram:Codable {
    enum Subject:String,Codable,CaseIterable {
        case regulator,door,camera,gearbox,barrier,tyre,seatbelt,childSeat,trailer,cargo,mirror,wiper,brakes,engine,phone,attention,headlights,beacon,signal,gate,bicycle,pedestrian,bus,speed,interval,visibility,roadLine,parking,roundabout,lanes,sign,steering,vehicle,safety,rule
    }
    enum Sign:String,Codable { case stop,yield,noEntry,noStopping,noParking,priority }
    enum Signal:String,Codable { case red,yellow,green,redYellow,flashingYellow,flashingGreen,greenToYellow }
    enum RoadLine:String,Codable { case solid,broken,doubleSolid,doubleBroken,stopLine,hatch }
    enum LineColor:String,Codable { case yellow,white }
    enum GateState:String,Codable { case raised,closed,closing }
    enum BeaconColor:String,Codable { case blue,amber,red,blueRed }
    enum TowType:String,Codable { case mechanical,trailer }
    enum CycleType:String,Codable { case bicycle,scooter,moped }
    enum TransportType:String,Codable { case bus,tram }
    enum LampSide:String,Codable { case front,rear }
    enum RegulatorFacing:String,Codable { case front,back,left,right }
    enum RegulatorArms:String,Codable { case down,sides,rightForward,up }
    enum BritishFeature:String,Codable,CaseIterable {
        case keepLeft,roundabout,miniRoundabout,yellowBox,zigzag,zebra,redX,nationalSpeedLimit,mixedWhiteSolidNear,mixedWhiteBrokenNear,giveWayLine,redStuds,amberStuds,doubleYellow
    }
    let britishFeature:BritishFeature?
    /// Clockwise in screen coordinates (positive y down), Britain's roundabout circulation.
    static func britishCirclePoint(progress:Double)->(x:Double,y:Double) {
        let a=Double.pi/2+max(0,min(1,progress))*2*Double.pi
        return (162+65*cos(a),87+65*sin(a))
    }
    let subject:Subject
    let variant:Sign?
    let signal:Signal?
    let lineStyle:RoadLine?
    let lineColor:LineColor?
    let gateState:GateState?
    let beaconColor:BeaconColor?
    let laneCount:Int?
    let towType:TowType?
    let cycleType:CycleType?
    let transportType:TransportType?
    let lampSide:LampSide?
    let regulatorFacing:RegulatorFacing?
    let regulatorArms:RegulatorArms?
    let evidence:[String]
    let condition:String
    let beforeAnswer:Bool
    let metrics:[String]
    let scale:String
    var britishFeatureMatchesSubject:Bool {
        guard let britishFeature else { return true }
        switch britishFeature {
        case .keepLeft:return subject == .lanes
        case .roundabout,.miniRoundabout:return subject == .roundabout
        case .redX:return subject == .signal
        case .nationalSpeedLimit:return subject == .sign
        default:return subject == .roadLine
        }
    }
    var valid:Bool {
        britishFeatureMatchesSubject && scale == "symbolic-not-to-scale" && !beforeAnswer && metrics.count <= 20 && evidence.count <= 10 &&
        (subject == .rule || !evidence.isEmpty) && (variant == nil || subject == .sign) && (signal == nil || subject == .signal) && (lineStyle == nil || subject == .roadLine) && (lineColor == nil || subject == .roadLine) &&
        (gateState == nil || subject == .gate) && (beaconColor == nil || subject == .beacon) &&
        (laneCount == nil || (subject == .lanes && (2...4).contains(laneCount!))) && (towType == nil || subject == .trailer) && (cycleType == nil || subject == .bicycle) &&
        (transportType == nil || subject == .bus) && (lampSide == nil || subject == .headlights) &&
        (regulatorFacing == nil || subject == .regulator) && (regulatorArms == nil || subject == .regulator)
    }
    func visible(review:Bool)->Bool { valid && review }
    /// Top view, driver at screen-bottom. Left/right name the officer's visible side.
    var regulatorAngle:Double? {
        guard let facing=regulatorFacing else { return nil }
        switch facing { case .front:return 0;case .back:return .pi;case .left:return .pi/2;case .right:return -.pi/2 }
    }
    /// Localized literal tokens, not calculated speeds, depths, distances or thresholds.
    static func metricTokens(_ text:String)->[String] {
        let pattern=#"(?<![\p{L}\d.])\d+(?:[.,]\d+)?\s*(?:mph|миль/ч|миль в час|km/h|км/ч|км/сағ|км/г|km/soat|мм|mm|см|cm|км|km|м|m|тонн[\p{L}]*|т|t|кг|kg|с|s|seconds?|секунд[\p{L}]*|sekund[\p{L}]*|soniya|минут[\p{L}]*|minut[\p{L}]*|daqiqa|час[\p{L}]*|godzin[\p{L}]*|soat|%)(?![\p{L}\d])"#
        guard let re=try? NSRegularExpression(pattern:pattern,options:.caseInsensitive) else { return [] }
        var seen=Set<String>()
        return re.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap { match in
            guard let range=Range(match.range,in:text) else { return nil };let token=String(text[range]);return seen.insert(token).inserted ? token : nil
        }
    }
}
