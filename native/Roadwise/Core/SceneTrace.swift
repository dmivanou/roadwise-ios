import Foundation

struct SceneTrace {
    let points:[RoadPoint]
    let roundabout:Bool
    init?(scene:QuestionVisual) {
        guard scene.valid,[.rightFirst,.leftTurn,.laneChange].contains(scene.kind) else { return nil }
        roundabout=false
        var route:[RoadPoint]=[]
        for i in 0...70 {
            let t=1.9+Double(i)/70*2.3
            let pose=QuestionVisualFrame.frame(scene,review:true,time:t).blue
            let point=RoadPoint(x:(pose.x+14)/28*320,y:(pose.z+14)/28*180)
            if route.last.map({ hypot($0.x-point.x,$0.y-point.y)>0.01 }) ?? true { route.append(point) }
            if max(abs(pose.x),abs(pose.z))>=12 && i>0 { break }
        }
        guard route.count>5 else { return nil };points=route
    }
    init?(diagram:LearningDiagram,country:String) {
        guard country=="GB",diagram.valid,[.roundabout,.miniRoundabout].contains(diagram.britishFeature) else { return nil }
        roundabout=true
        points=(0...64).map { i in let p=LearningDiagram.britishCirclePoint(progress:Double(i)/64);return .init(x:p.x,y:p.y) }
    }
    func matches(_ drawn:[RoadPoint])->Bool {
        guard drawn.count>=2,drawn.count<=10000,drawn.allSatisfy({$0.x.isFinite&&$0.y.isFinite}),let start=points.first,let end=points.last,let first=drawn.first,let last=drawn.last,LearningTrace.distance(first,start)<=22,LearningTrace.distance(last,end)<=22 else { return false }
        var samples:[RoadPoint]=[]
        for (a,b) in zip(drawn,drawn.dropFirst()) {
            let length=LearningTrace.distance(a,b);guard length<500 else { return false }
            let count=max(1,Int(ceil(length/4)))
            guard samples.count+count+1<=20000 else { return false }
            samples += (0...count).map { let t=Double($0)/Double(count);return RoadPoint(x:a.x+(b.x-a.x)*t,y:a.y+(b.y-a.y)*t) }
        }
        var previous=0.0
        for p in samples {
            var best=Double.infinity,position=0.0
            for (i,pair) in zip(points,points.dropFirst()).enumerated() {
                let (a,b)=pair,len=LearningTrace.distance(a,b);guard len>0 else { continue }
                let t=max(0,min(1,((p.x-a.x)*(b.x-a.x)+(p.y-a.y)*(b.y-a.y))/(len*len)))
                let distance=LearningTrace.distance(p,.init(x:a.x+t*(b.x-a.x),y:a.y+t*(b.y-a.y)))
                let candidate=Double(i)+t
                // The ring start and end coincide. Select a nearby forward segment, never teleport a lap.
                if distance<best && candidate>=previous-3 && candidate<=previous+12 { best=distance;position=candidate }
            }
            guard best<=14,position>=previous-3 else { return false };previous=max(previous,position)
        }
        return previous>=Double(points.count-4)
    }
}
private enum LearningTrace { static func distance(_ a:RoadPoint,_ b:RoadPoint)->Double { hypot(a.x-b.x,a.y-b.y) } }
