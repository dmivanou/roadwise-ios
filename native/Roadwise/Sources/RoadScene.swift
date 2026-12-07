import SwiftUI
import RealityKit
import Combine

/// A small physical model, not a photograph: geometry never changes the lesson's road topology.
@MainActor final class RoadDioramaView: UIView, UIGestureRecognizerDelegate {
    let renderer = ARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
    private var root = AnchorEntity(world: .zero)
    private var camera = PerspectiveCamera()
    private var cars: [String: Entity] = [:]
    private var labels: [String: UILabel] = [:]
    private var initial: [String: SIMD3<Float>] = [:]
    private var initialOrientation: [String: simd_quatf] = [:]
    private var tick: (any Cancellable)?
    private var elapsed: Double?
    private var key = ""
    private var mistakePlayback = false
    private var impacted = false
    private var corrected = false
    private var kind = "right", hideOther = false, reduced = false
    private var stroke = Entity()
    private var points: [RoadPoint] = []
    var onDraw: ([RoadPoint]) -> Void = { _ in }
    var drawing = false
    var active = true { didSet { if !active { cancelPlayback() } } }
    private let caption = UILabel()
    private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(drawPath(_:)))
    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true; layer.cornerRadius = 24
        renderer.renderOptions = [.disableMotionBlur, .disableDepthOfField, .disableCameraGrain]
        addSubview(renderer)
        caption.font = .systemFont(ofSize:12,weight:.semibold); caption.textAlignment = .center; caption.numberOfLines = 2
        caption.textColor = UIColor(red:0.16,green:0.22,blue:0.27,alpha:1); caption.backgroundColor = UIColor(white:1,alpha:0.9); caption.layer.cornerRadius = 10; caption.clipsToBounds = true; caption.isHidden = true; addSubview(caption)
        pan.maximumNumberOfTouches = 1; pan.delegate = self; addGestureRecognizer(pan)
        tick = renderer.scene.subscribe(to: SceneEvents.Update.self) { [weak self] event in
            guard let self, self.active, let window=self.window,self.convert(self.bounds,to:window).intersects(window.bounds) else { return }
            if let elapsed = self.elapsed { self.elapsed = elapsed + event.deltaTime; self.animate(at:elapsed) }
            self.projectLabels()
        }
        isAccessibilityElement = true
        accessibilityLabel = rwText("Объёмная схема перекрёстка. Синяя машина А — твоя. Условия и варианты ответа под сценой.")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { cancelPlayback(); return }
        // Attach the complete hierarchy after the renderer obtains a drawable surface.
        renderer.scene.removeAnchor(root)
        renderer.scene.addAnchor(root)
    }
    override func layoutSubviews() {
        super.layoutSubviews(); renderer.frame = bounds
        caption.frame = CGRect(x:16,y:bounds.height-54,width:bounds.width-32,height:44)
        // Portrait drawing expands the board; short landscape scenes fit the same road layout.
        let ratio = Float(max(bounds.width,1)/max(bounds.height,1))
        camera.camera.fieldOfViewInDegrees = ratio > 1.4 ? 34 : 44
        projectLabels()
    }
    func configure(kind: String, hideOther: Bool, dark: Bool, reduced: Bool) {
        if reduced && !self.reduced && elapsed != nil {
            elapsed = nil
            for (name,p) in initial { cars[name]?.isEnabled=true; cars[name]?.scale = .one; if let car=cars[name] { setOpacity(car,1) }; labels[name]?.alpha=1; cars[name]?.position=p; cars[name]?.findEntity(named:"body")?.orientation=initialOrientation[name] ?? simd_quatf() }
            caption.text = rwText("Анимация отключена. Порядок проезда — в объяснении.")
            caption.isHidden = false
        }
        self.reduced = reduced
        let next = "\(kind)-\(hideOther)-\(dark)"
        guard next != key else { return }; key = next; self.kind = kind; self.hideOther = hideOther
        elapsed = nil; caption.isHidden = true; renderer.scene.removeAnchor(root); cars = [:]; initial = [:]; initialOrientation = [:]
        for label in labels.values { label.removeFromSuperview() }; labels = [:]
        root = AnchorEntity(world:.zero); camera = PerspectiveCamera()
        renderer.environment.background = .color(dark ? UIColor(red:0.15,green:0.20,blue:0.23,alpha:1) : UIColor(red:0.91,green:0.92,blue:0.88,alpha:1))
        renderer.environment.lighting.intensityExponent = 0.7
        camera.position = [0,37,29]; camera.look(at:[0,0,0],from:camera.position,relativeTo:nil); root.addChild(camera)
        let sun = DirectionalLight(); sun.light.intensity = 1800; sun.light.color = .init(red:1,green:0.96,blue:0.87,alpha:1)
        sun.shadow = DirectionalLightComponent.Shadow(maximumDistance:70,depthBias:1)
        sun.look(at:[0,0,0],from:[-18,35,12],relativeTo:nil); root.addChild(sun)
        let fill = PointLight(); fill.light.intensity = 700; fill.light.attenuationRadius = 70; fill.position = [18,22,-12]; root.addChild(fill)
        let ivory = UIColor(red:0.85,green:0.86,blue:0.78,alpha:1), curb = UIColor(red:0.96,green:0.94,blue:0.85,alpha:1)
        box([31,0.8,31],at:[0,-0.45,0],color:ivory,radius:0.8)
        let road = UIColor(red:0.39,green:0.46,blue:0.49,alpha:1)
        box([10.4,0.12,31],at:[0,0.01,0],color:road,radius:0)
        box([31,0.12,10.4],at:[0,0.02,0],color:road,radius:0)
        // Buildings stand back from the sight triangle. No invented regulatory markings.
        for (x,z) in [(Float(-10.3),Float(-10.3)),(10.3,-10.3),(-10.3,10.3),(10.3,10.3)] {
            box([9.7,0.3,9.7],at:[x,0.1,z],color:curb,radius:0.6)
        }
        building(x:-11,z:-10,width:4.6,depth:4.3,height:3.9,tone:.init(red:0.91,green:0.77,blue:0.61,alpha:1))
        building(x:11,z:-11,width:4.3,depth:4.8,height:5.0,tone:.init(red:0.82,green:0.87,blue:0.81,alpha:1))
        building(x:-11,z:11,width:4.8,depth:4.2,height:2.8,tone:.init(red:0.91,green:0.85,blue:0.74,alpha:1))
        if kind == "view" { building(x:8.3,z:8.3,width:5.8,depth:5.8,height:5.4,tone:.init(red:0.86,green:0.73,blue:0.58,alpha:1)) }
        else { tree(x:11,z:10,scale:1.25); tree(x:8,z:12,scale:0.8) }
        tree(x:-7.6,z:-12,scale:0.85); tree(x:12,z:-7,scale:0.9); tree(x:-8,z:12,scale:0.7)
        for offset in stride(from:Float(7),through:14,by:2.3) {
            for sign in [Float(-1),1] {
                box([0.14,0.025,1.1],at:[0,0.10,offset*sign],color:.init(white:0.97,alpha:1),radius:0.05)
                box([1.1,0.025,0.14],at:[offset*sign,0.11,0],color:.init(white:0.97,alpha:1),radius:0.05)
            }
        }
        if ["stop","yield"].contains(kind) { trafficSign(stop:kind == "stop") }
        car("blue",position:world(.init(x:175,y:260)),angle:0,color:.init(red:0.10,green:0.39,blue:0.96,alpha:1),letter:rwText("А"))
        if !hideOther {
            let fromLeft = ["left","yield","stop"].contains(kind)
            car("orange",position:world(kind == "turn" ? .init(x:125,y:35) : fromLeft ? .init(x:36,y:175) : .init(x:262,y:125)),angle:kind == "turn" ? .pi : fromLeft ? -.pi/2 : .pi/2,color:.init(red:1,green:0.52,blue:0.18,alpha:1),letter:rwText("Б"))
            if kind == "three" { car("green",position:world(.init(x:125,y:34)),angle:.pi,color:.init(red:0.24,green:0.67,blue:0.46,alpha:1),letter:rwText("В")) }
        }
        stroke = Entity(); root.addChild(stroke); renderer.scene.addAnchor(root); setNeedsLayout()
    }
    private func box(_ size: SIMD3<Float>, at position: SIMD3<Float>, color: UIColor, radius: Float = 0.1, parent: Entity? = nil) {
        let entity = ModelEntity(mesh:.generateBox(size:size,cornerRadius:radius),materials:[SimpleMaterial(color:color,roughness:0.72,isMetallic:false)])
        entity.position = position; (parent ?? root).addChild(entity)
    }
    private func building(x:Float,z:Float,width:Float,depth:Float,height:Float,tone:UIColor) {
        box([width,height,depth],at:[x,height/2+0.3,z],color:tone,radius:0.22)
        box([width+0.35,0.35,depth+0.35],at:[x,height+0.4,z],color:.init(red:0.83,green:0.59,blue:0.44,alpha:1),radius:0.12)
        box([width-0.5,0.16,depth-0.5],at:[x,height+0.64,z],color:.init(red:0.92,green:0.71,blue:0.52,alpha:1),radius:0.08)
        for row in stride(from:Float(1.3),to:height,by:1.4) {
            for dx in [Float(-1),1] { box([0.64,0.88,0.08],at:[x+dx,row,z+depth/2+0.02],color:.init(red:0.28,green:0.43,blue:0.48,alpha:1),radius:0.08) }
        }
    }
    private func tree(x:Float,z:Float,scale:Float) {
        box([0.32,1.6*scale,0.32],at:[x,0.8*scale,z],color:.init(red:0.60,green:0.46,blue:0.32,alpha:1),radius:0.13)
        let crown = ModelEntity(mesh:.generateSphere(radius:1.3*scale),materials:[SimpleMaterial(color:.init(red:0.39,green:0.59,blue:0.42,alpha:1),roughness:1,isMetallic:false)])
        crown.scale = [1,1.3,1]; crown.position = [x,2.5*scale,z]; root.addChild(crown)
    }
    private func car(_ name:String,position:SIMD3<Float>,angle:Float,color:UIColor,letter:String) {
        let entity = Entity(), body = Entity(); body.name = "body"; entity.position = position; body.orientation = simd_quatf(angle:angle,axis:[0,1,0]); entity.addChild(body); initialOrientation[name] = body.orientation
        box([1.85,0.62,3.55],at:[0,0.63,0],color:color,radius:0.29,parent:body)
        box([1.52,0.73,1.90],at:[0,1.15,0.12],color:UIColor(red:0.16,green:0.29,blue:0.36,alpha:1),radius:0.30,parent:body)
        box([1.48,0.20,1.23],at:[0,1.55,0.24],color:color,radius:0.12,parent:body)
        for x in [Float(-0.70),0.70] {
            box([0.40,0.18,0.09],at:[x,0.73,-1.77],color:.init(red:1,green:0.95,blue:0.77,alpha:1),radius:0.04,parent:body)
            box([0.40,0.15,0.09],at:[x,0.73,1.77],color:.systemRed,radius:0.04,parent:body)
            for z in [Float(-1.02),1.05] {
                let wheel = ModelEntity(mesh:.generateSphere(radius:0.43),materials:[SimpleMaterial(color:UIColor(white:0.15,alpha:1),roughness:1,isMetallic:false)])
                wheel.scale = [1,0.33,1]; wheel.orientation = simd_quatf(angle:.pi/2,axis:[0,0,1]); wheel.position = [x.sign == .minus ? -0.89 : 0.89,0.44,z]; body.addChild(wheel)
            }
        }
        root.addChild(entity); cars[name] = entity; initial[name] = position
        let label = UILabel(); label.text = letter; label.font = .systemFont(ofSize:10,weight:.heavy); label.textAlignment = .center; label.textColor = UIColor(red:0.15,green:0.23,blue:0.28,alpha:1); label.backgroundColor = .white; label.layer.cornerRadius = 9; label.clipsToBounds = true; label.isAccessibilityElement = false; addSubview(label); labels[name] = label
    }
    private func trafficSign(stop:Bool) {
        if stop { box([4.6,0.035,0.23],at:[2.55,0.13,5.9],color:.white,radius:0) }
        box([0.12,2.6,0.12],at:[6.4,1.4,6.5],color:UIColor(white:0.7,alpha:1),radius:0.03)
        // A vector-drawn German sign: decorative buildings do not create priority.
        let image = UIGraphicsImageRenderer(size:CGSize(width:128,height:128)).image { ctx in
            let path = UIBezierPath()
            if stop { for i in 0..<8 { let a = CGFloat(i)*(.pi/4)+(.pi/8); let p=CGPoint(x:64+cos(a)*57,y:64+sin(a)*57); if i==0 { path.move(to:p) } else { path.addLine(to:p) } } }
            else { path.move(to:CGPoint(x:9,y:15)); path.addLine(to:CGPoint(x:119,y:15)); path.addLine(to:CGPoint(x:64,y:114)) }; path.close()
            (stop ? UIColor.systemRed : UIColor.white).setFill(); path.fill(); (stop ? UIColor.white : UIColor.systemRed).setStroke(); path.lineWidth=10; path.stroke()
            if stop { let attr:[NSAttributedString.Key:Any] = [.font:UIFont.systemFont(ofSize:29,weight:.heavy),.foregroundColor:UIColor.white]; ("STOP" as NSString).draw(at:CGPoint(x:23,y:47),withAttributes:attr) }
        }
        if let cg = image.cgImage, let texture = try? TextureResource.generate(from:cg,options:.init(semantic:.color)) {
            var material = UnlitMaterial(); material.color = .init(tint:.white,texture:.init(texture))
            material.blending = .transparent(opacity:.init(floatLiteral:1))
            let face = ModelEntity(mesh:.generatePlane(width:1.45,depth:1.45),materials:[material]); face.position=[6.4,2.9,6.5]; face.orientation=simd_quatf(angle:.pi/3,axis:[1,0,0]); root.addChild(face)
        }
    }
    private func world(_ p:RoadPoint) -> SIMD3<Float> { [Float(p.x-150)/10,0.16,Float(p.y-150)/10] }
    private func projectLabels() { for (name, car) in cars { guard let p=renderer.project(car.position+[0,2.2,0]) else { labels[name]?.isHidden=true; continue }; labels[name]?.frame=CGRect(x:p.x+7,y:p.y-3,width:18,height:18); labels[name]?.isHidden = !car.isEnabled || !bounds.contains(p) } }
    func displayPath(_ path: [RoadPoint]) {
        guard points != path else { return }
        points = path; stroke.children.removeAll()
        for (previous, point) in zip(path,path.dropFirst()) {
            let a=world(previous), b=world(point), delta=b-a
            guard simd_length(delta) > 0.001 else { continue }
            let segment=ModelEntity(mesh:.generateBox(size:[0.30,0.045,simd_length(delta)],cornerRadius:0.02),materials:[UnlitMaterial(color:.init(red:0.22,green:0.53,blue:1,alpha:1))])
            segment.position=(a+b)/2+[0,0.03,0]; segment.orientation=simd_quatf(angle:atan2(delta.x,delta.z),axis:[0,1,0]); stroke.addChild(segment)
        }
    }
    func resetDrawing() { points=[]; stroke.children.removeAll(); onDraw([]) }
    override func gestureRecognizerShouldBegin(_ gestureRecognizer:UIGestureRecognizer) -> Bool { drawing }
    @objc private func drawPath(_ gesture:UIPanGestureRecognizer) {
        guard drawing else { return }
        if gesture.state == .began {
            resetDrawing()
            let current = gesture.location(in:renderer), translation = gesture.translation(in:renderer)
            let origin = CGPoint(x:current.x-translation.x,y:current.y-translation.y)
            if let car = cars["blue"], let center = renderer.project(car.position+[0,1,0]), hypot(origin.x-center.x,origin.y-center.y) <= 44 {
                points = [.init(x:175,y:260)]
            }
        }
        guard let ray=renderer.ray(through:gesture.location(in:renderer)), abs(ray.direction.y)>0.001 else { return }
        let hit=ray.origin+ray.direction*((0.17-ray.origin.y)/ray.direction.y)
        let point=RoadPoint(x:Double(hit.x*10+150),y:Double(hit.z*10+150))
        if let previous=points.last {
            if RoadGeometry.distance(previous,point)>1 && points.count<1000 {
                let a=world(previous), b=world(point), delta=b-a
                let segment=ModelEntity(mesh:.generateBox(size:[0.30,0.045,simd_length(delta)],cornerRadius:0.02),materials:[UnlitMaterial(color:.init(red:0.22,green:0.53,blue:1,alpha:1))])
                segment.position=(a+b)/2+[0,0.03,0]; segment.orientation=simd_quatf(angle:atan2(delta.x,delta.z),axis:[0,1,0]); stroke.addChild(segment); points.append(point)
            }
        } else { points.append(point) }
        if gesture.state == .ended { onDraw(points) }
        if gesture.state == .cancelled { resetDrawing() }
    }
    func play(mistake:Bool = false) {
        guard active else { return }
        mistakePlayback=mistake; impacted=false; corrected=false
        stroke.children.removeAll(); for (name,p) in initial { cars[name]?.isEnabled=true; cars[name]?.scale = .one; if let car=cars[name] { setOpacity(car,1) }; labels[name]?.alpha=1; cars[name]?.position=p; cars[name]?.findEntity(named:"body")?.orientation=initialOrientation[name] ?? simd_quatf() }
        elapsed = reduced ? nil : 0; caption.isHidden=false
        if reduced && mistake { GameHaptics.warning() }
        if reduced { caption.text = kind == "stop" ? rwText("Стоп → уступить → продолжить") : hideOther ? rwText("Путь синей машины") : kind == "three" ? rwText("В → Б → А") : kind == "left" ? rwText("А → Б") : kind == "view" ? rwText("Медленно к линии обзора") : rwText("Б → А") }
    }
    private func animate(at rawTime:Double) {
        if mistakePlayback { animateMistake(at:rawTime);if rawTime>=1.6 { elapsed=nil };return }
        let time=rawTime
        let blue=kind == "turn" ? RoadGeometry.left + [.init(x:-30,y:125)] : RoadGeometry.straight + [.init(x:175,y:-30)]
        let orange: [RoadPoint] = kind == "turn" ? [.init(x:125,y:35),.init(x:125,y:330)] : ["left","yield","stop"].contains(kind) ? [.init(x:36,y:175),.init(x:330,y:175)] : [.init(x:262,y:125),.init(x:-30,y:125)]
        if kind == "view" { move("blue",path:[.init(x:175,y:260),.init(x:175,y:220)],time:time,start:0,duration:1.7); caption.text=rwText("Медленно к линии обзора"); if time>2 { elapsed=nil }; return }
        if kind == "stop" { move("blue",path:[.init(x:175,y:260),.init(x:175,y:230)],time:time,start:0,duration:0.7) }
        if hideOther {
            let start=kind == "stop" ? 1.9 : 0.2
            if time>=start { move("blue",path:kind == "stop" ? [.init(x:175,y:230),.init(x:175,y:-30)] : blue,time:time,start:start,duration:2.5) }
            caption.text=kind == "stop" && time<start ? rwText("Полная остановка") : rwText("Путь синей машины")
            if time>start+3 { elapsed=nil }; return
        }
        let offset=kind == "three" ? 2.4 : 0.0
        if kind == "three" { move("green",path:[.init(x:125,y:34),.init(x:125,y:330)],time:time,start:0,duration:2.0) }
        let first=kind == "left" ? "blue" : "orange", second=kind == "left" ? "orange" : "blue"
        move(first,path:first == "blue" ? blue : orange,time:time,start:offset,duration:2.0)
        if time>=offset+2.4 { move(second,path:second == "blue" ? (kind == "stop" ? [.init(x:175,y:230),.init(x:175,y:-30)] : blue) : orange,time:time,start:offset+2.4,duration:2.3) }
        caption.text=time<offset ? rwText("Первой проезжает В") : time<offset+2.4 ? (first == "blue" ? rwText("Первой проезжает А") : rwText("Первой проезжает Б")) : (second == "blue" ? rwText("Теперь проезжает А") : rwText("Теперь проезжает Б"))
        if time>offset+5 { elapsed=nil; caption.isHidden=true }
    }
    private func animateMistake(at time:Double) {
        let braking=hideOther || kind == "view"
        let fromLeft=["left","yield","stop"].contains(kind)
        let collision=kind == "turn" ? RoadPoint(x:125,y:125) : RoadPoint(x:175,y:fromLeft ? 175 : 125)
        let endpoint=braking ? RoadPoint(x:175,y:222) : collision
        move("blue",path:[.init(x:175,y:260),endpoint],time:time,start:0,duration:0.95)
        if !braking {
            let orangeStart=kind == "turn" ? RoadPoint(x:125,y:35) : fromLeft ? RoadPoint(x:36,y:175) : RoadPoint(x:262,y:125)
            // Stop the second model at the contact edge rather than overlapping meshes.
            let delta=RoadPoint(x:collision.x-orangeStart.x,y:collision.y-orangeStart.y)
            let length=max(1,hypot(delta.x,delta.y))
            let contact=RoadPoint(x:collision.x-delta.x/length*26,y:collision.y-delta.y/length*26)
            move("orange",path:[orangeStart,contact],time:time,start:0,duration:0.95)
        }
        if time>=0.95 {
            if !impacted { impacted=true; if braking { GameHaptics.warning() } else { GameHaptics.collision() } }
            let pulse=Float(exp(-(time-0.95)*6)*sin((time-0.95)*32))*0.12
            cars["blue"]?.findEntity(named:"body")?.orientation=simd_quatf(angle:pulse,axis:[0,1,0])
            caption.text=braking ? rwText("Стоп. Сейчас разберём безопасный путь") : rwText("Условное столкновение · посмотри, почему возник конфликт")
        } else { caption.text=braking ? rwText("Небезопасное решение — тормозим") : rwText("Если оба поедут одновременно…") }
    }
    private func move(_ name:String,path:[RoadPoint],time:Double,start:Double,duration:Double) {
        guard time>=start,let car=cars[name] else { return }
        let t=min(1,max(0,(time-start)/duration)), eased=t*t*(3-2*t)
        // One easing curve for the whole route; the car does not stop at every turn segment.
        var smooth:[RoadPoint]=[]
        if path.count>2 {
            for i in 0..<(path.count-1) { let a=path[max(0,i-1)], b=path[i], c=path[i+1], d=path[min(path.count-1,i+2)]
                for step in 0..<12 { let u=Double(step)/12, u2=u*u,u3=u2*u
                    func f(_ a:Double,_ b:Double,_ c:Double,_ d:Double)->Double { 0.5*((2*b)+(-a+c)*u+(2*a-5*b+4*c-d)*u2+(-a+3*b-3*c+d)*u3) }
                    smooth.append(.init(x:f(a.x,b.x,c.x,d.x),y:f(a.y,b.y,c.y,d.y)))
                }
            }; smooth.append(path.last!)
        } else { smooth=path }
        let lengths=zip(smooth,smooth.dropFirst()).map { RoadGeometry.distance($0,$1) }; var distance=eased*lengths.reduce(0,+)
        for i in lengths.indices {
            if distance<=lengths[i] || i==lengths.count-1 {
                let a=smooth[i],b=smooth[i+1],fraction=min(1,distance/max(lengths[i],0.001)); car.position=world(.init(x:a.x+(b.x-a.x)*fraction,y:a.y+(b.y-a.y)*fraction))
                let edge = max(abs(car.position.x),abs(car.position.z))
                let visibility = max(0,min(1,(14.5-edge)/2))
                setOpacity(car,visibility)
                labels[name]?.alpha=CGFloat(visibility)
                car.isEnabled = visibility > 0.01
                car.findEntity(named:"body")?.orientation=simd_quatf(angle:Float(atan2(-(b.x-a.x),-(b.y-a.y))),axis:[0,1,0]); break
            }; distance-=lengths[i]
        }
    }
    private func setOpacity(_ entity:Entity,_ value:Float) {
        // Fade the complete car hierarchy without changing its physical dimensions.
        if let model=entity as? ModelEntity,let component=model.model {
            model.model?.materials=component.materials.map { material in
                guard var simple=material as? SimpleMaterial else { return material }
                simple.color.tint=simple.color.tint.withAlphaComponent(CGFloat(value));return simple
            }
        }
        for child in entity.children { setOpacity(child,value) }
    }
    private func cancelPlayback() {
        elapsed=nil; mistakePlayback=false; impacted=false; corrected=false
        caption.isHidden=true
    }
    func stop() { cancelPlayback(); tick?.cancel(); tick=nil; renderer.scene.removeAnchor(root) }
}

struct RoadView: UIViewRepresentable {
    let kind:String
    var hideOther=false
    var drawing=false
    var replay=0
    var mistake=false
    var reset=0
    var drawn: [RoadPoint] = []
    var onDraw:([RoadPoint])->Void={ _ in }
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    final class Coordinator { var replay=0; var reset=0; var drawn: [RoadPoint] = [] }
    func makeCoordinator()->Coordinator { Coordinator() }
    func makeUIView(context:Context)->RoadDioramaView {
        let view=RoadDioramaView(); view.configure(kind:kind,hideOther:hideOther,dark:scheme == .dark,reduced:reduced); context.coordinator.reset=reset; context.coordinator.replay=replay; return view
    }
    func updateUIView(_ view:RoadDioramaView,context:Context) {
        view.configure(kind:kind,hideOther:hideOther,dark:scheme == .dark,reduced:reduced); view.drawing=drawing; view.onDraw=onDraw; view.active=phase == .active
        if context.coordinator.drawn != drawn { context.coordinator.drawn=drawn; view.displayPath(drawn) }
        if context.coordinator.replay != replay { context.coordinator.replay=replay; view.play(mistake:mistake) }
        if context.coordinator.reset != reset { context.coordinator.reset=reset; view.resetDrawing() }
    }
    static func dismantleUIView(_ view:RoadDioramaView,coordinator:Coordinator) { view.stop() }
}
