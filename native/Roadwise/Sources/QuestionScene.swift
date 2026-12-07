import SwiftUI
import RealityKit
import Combine

private func questionReducedMotion(_ system:Bool) -> Bool {
    #if DEBUG
    return system || ProcessInfo.processInfo.arguments.contains("-visual-reduced")
    #else
    return system
    #endif
}

@MainActor private final class VisualPlayback: ObservableObject {
    @Published var step = 0
    lazy var diorama = QuestionDiorama()
    var time = 0.0, review = false, running = false
    func check(_ checked: Bool, reduced: Bool) {
        guard review != checked else { return }
        review = checked; time = 0; step = 0
        running = false
    }
    func cancel() { running=false }
    func replay(reduced: Bool, steps:[QuestionVisualFrame.ReviewStep]) {
        guard review else { return }
        if reduced { step = (step+1)%steps.count; running = false;UIAccessibility.post(notification:.announcement,argument:rwText(steps[step].caption)+". "+rwText("Шаг разбора")+" \(step+1) / \(steps.count)") }
        else { time = 0; running = true }
    }
}

/// No animation, answer trajectory or threshold is exposed before checking.
struct QuestionScenePanel: View {
    let scene: QuestionVisual
    let checked: Bool
    let prompt: String
    var explanation:String=""
    var preferredHeight:CGFloat = 330
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    private var reduced:Bool { questionReducedMotion(systemReduced) }
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var phase
    @StateObject private var playback = VisualPlayback()
    @State private var expanded = false
    private func content(height: CGFloat) -> some View {
        ZStack(alignment:.topTrailing) {
            QuestionSceneSurface(scene:scene,checked:checked,prompt:prompt,explanation:explanation,playback:playback)
            Button { expanded.toggle() } label: {
                Image(systemName:expanded ? "xmark" : "arrow.up.left.and.arrow.down.right")
                    .frame(width:44,height:44).background(.regularMaterial,in:Circle())
            }.buttonStyle(.plain).padding(10)
                .accessibilityLabel(rwText(expanded ? "Закрыть тренировку" : "Раскрыть дорожную схему"))
        }.frame(height:height).clipShape(RoundedRectangle(cornerRadius:24))
    }
    private var reviewSteps:[QuestionVisualFrame.ReviewStep] { QuestionVisualFrame.reviewSteps(for:scene) }
    private var stepCaption:String { reviewSteps[min(playback.step,reviewSteps.count-1)].caption }
    private var offersReplay:Bool { scene.kind != .redSignal && (!reduced || scene.kind != .crosswalkDistance) }
    private var replay: some View {
        Button { playback.replay(reduced:reduced,steps:reviewSteps) } label: {
            Label(rwText(reduced ? "Следующий шаг разбора" : "Показать проезд"),systemImage:reduced ? "forward.frame" : "arrow.counterclockwise")
        }.font(.subheadline.weight(.semibold)).frame(minHeight:44)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:4) {
            if !expanded { content(height:typeSize.isAccessibilitySize ? 270 : preferredHeight) }
            else { Color.clear.frame(height:typeSize.isAccessibilitySize ? 270 : preferredHeight) }
            Text(rwText("Иллюстративный пример Roadwise; условия заданий описаны в тексте.")).font(.caption).foregroundStyle(.secondary)
            if checked && reduced { Text(rwText(stepCaption)).font(.subheadline).fixedSize(horizontal:false,vertical:true) }
            if checked && offersReplay { replay }
        }
        .onChange(of:checked,initial:true) { _, value in playback.check(value,reduced:reduced) }
        .onChange(of:reduced) { _, _ in playback.cancel();playback.step=0 }
        .onChange(of:phase) { _, value in if value != .active { playback.cancel() } }
        .onDisappear { playback.cancel() }
        .fullScreenCover(isPresented:$expanded) {
            GeometryReader { geo in
                VStack(spacing:12) {
                    Text(rwText("Дорожная ситуация")).font(.headline)
                    content(height:min(max(250,geo.size.height-160),geo.size.width*1.1))
                    if checked && reduced { Text(rwText(stepCaption)).font(.subheadline).fixedSize(horizontal:false,vertical:true) }
                    if checked && offersReplay { replay }
                    ScrollView { Text(prompt).font(.subheadline).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading) }.frame(minHeight:80,maxHeight:typeSize.isAccessibilitySize ? 260 : 180)
                }.padding(16).frame(maxWidth:.infinity,maxHeight:.infinity).background(RoadTheme.canvas)
            }
        }
    }
}

private struct QuestionSceneSurface: UIViewRepresentable {
    let scene: QuestionVisual
    let checked: Bool
    let prompt: String
    let explanation:String
    @ObservedObject var playback: VisualPlayback
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    private var reduced:Bool { questionReducedMotion(systemReduced) }
    @Environment(\.scenePhase) private var phase
    func makeUIView(context:Context) -> QuestionSceneHost {
        QuestionSceneHost(diorama:playback.diorama)
    }
    func updateUIView(_ host:QuestionSceneHost,context:Context) {
        host.attach()
        let view=host.diorama
        view.configure(scene:scene,dark:scheme == .dark,playback:playback,reduced:reduced)
        view.active = phase == .active
        view.accessibilityLabel = prompt
        if checked {
            let steps=QuestionVisualFrame.reviewSteps(for:scene)
            let control=scene.kind == .redSignal || (reduced && scene.kind == .crosswalkDistance) ? "" : rwText(reduced ? "Следующий шаг разбора" : "Показать проезд")
            let caption=reduced ? rwText(steps[min(playback.step,steps.count-1)].caption) : ""
            view.accessibilityValue=[explanation,caption,control].filter{!$0.isEmpty}.joined(separator:". ")
        } else { view.accessibilityValue=rwText("Дорожная ситуация до ответа") }
        view.applyFrame()
    }
    static func dismantleUIView(_ host:QuestionSceneHost,coordinator:()) {
        if host.diorama.superview === host { host.diorama.active=false;host.diorama.removeFromSuperview() }
    }
}

@MainActor private final class QuestionSceneHost:UIView {
    let diorama:QuestionDiorama
    init(diorama:QuestionDiorama) { self.diorama=diorama;super.init(frame:.zero);attach() }
    required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    func attach() { if diorama.superview !== self { diorama.removeFromSuperview();addSubview(diorama) };diorama.frame=bounds }
    override func layoutSubviews() { super.layoutSubviews();if diorama.superview === self { diorama.frame=bounds } }
}
@MainActor private final class QuestionDiorama: UIView {
    private let renderer = ARView(frame:.zero,cameraMode:.nonAR,automaticallyConfigureSession:false)
    private var root = AnchorEntity(world:.zero), camera = PerspectiveCamera()
    private var cars:[String:Entity] = [:], badges:[String:UILabel] = [:]
    private var gate = Entity(), zones:[Entity] = []
    private var pedestrian:Entity?
    private var limbs:[Entity] = []
    private let distanceLabel = UILabel(), limitLabel = UILabel()
    private var scene:QuestionVisual?
    private weak var playback:VisualPlayback?
    private var reduced = false, key = ""
    private var tick:(any Cancellable)?
    var active = true { didSet { if !active { playback?.cancel() } } }
    override init(frame:CGRect) {
        super.init(frame:frame); clipsToBounds=true;addSubview(renderer)
        for label in [distanceLabel,limitLabel] {
            label.font = .systemFont(ofSize:13,weight:.bold);label.textAlignment = .center
            label.backgroundColor = .white;label.textColor = .black;label.layer.cornerRadius=10;label.clipsToBounds=true
            label.isAccessibilityElement=false;addSubview(label)
        }
        isAccessibilityElement=true
        tick=renderer.scene.subscribe(to:SceneEvents.Update.self) { [weak self] event in
            guard let self,self.active,let window=self.window,self.convert(self.bounds,to:window).intersects(window.bounds) else { return }
            if let p=self.playback,p.running {
                let duration:Double = self.scene?.kind == .redSignal ? 0 : self.scene?.kind == .crosswalkDistance ? 0.5 : self.scene?.kind == .gateClosing ? 2.5 : QuestionVisualFrame.duration
                p.time=min(duration,p.time+min(0.05,event.deltaTime))
                if p.time>=duration { p.running=false }
                self.applyFrame()
            }
        }
    }
    required init?(coder:NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layoutSubviews() {
        super.layoutSubviews();renderer.frame=bounds
        camera.camera.fieldOfViewInDegrees=44
        // Fit the projected board, rather than assuming the SDK's FOV axis.
        for _ in 0..<2 {
            let extent:Float = scene?.kind == .pedestrianCrossing ? 10.5 : 15.5
            let corners:[SIMD3<Float>]=[[-extent,0,-extent],[extent,0,-extent],[-extent,0,extent],[extent,0,extent]]
            let projected=corners.compactMap { renderer.project($0) }
            if projected.count==4,let minX=projected.map(\.x).min(),let maxX=projected.map(\.x).max(),let minY=projected.map(\.y).min(),let maxY=projected.map(\.y).max() {
                let fit=max((maxX-minX)/(max(bounds.width,1)*0.92),(maxY-minY)/(max(bounds.height,1)*0.88))
                let angle=camera.camera.fieldOfViewInDegrees * Float.pi/360
                camera.camera.fieldOfViewInDegrees=min(95,max(24,2 * atan(tan(angle)*Float(fit)) * 180/Float.pi))
            }
        }
        applyFrame()
    }
    override func didMoveToWindow() {
        super.didMoveToWindow();guard window != nil else { playback?.cancel(); return }
        renderer.scene.removeAnchor(root);renderer.scene.addAnchor(root);setNeedsLayout()
    }
    @discardableResult private func box(_ size:SIMD3<Float>,_ at:SIMD3<Float>,_ color:UIColor,parent:Entity?=nil,radius:Float=0.04) -> ModelEntity {
        let n=ModelEntity(mesh:.generateBox(size:size,cornerRadius:radius),materials:[SimpleMaterial(color:color,roughness:0.7,isMetallic:false)])
        n.position=at;(parent ?? root).addChild(n);return n
    }
    func configure(scene:QuestionVisual,dark:Bool,playback:VisualPlayback,reduced:Bool) {
        self.playback=playback;self.reduced=reduced;self.scene=scene
        let next="\(scene.id)-\(dark)-\(UserDefaults.standard.string(forKey:"roadwise.active.language") ?? "ru")"
        guard next != key else { return };key=next
        renderer.scene.removeAnchor(root);root=AnchorEntity(world:.zero);camera=PerspectiveCamera()
        for label in badges.values { label.removeFromSuperview() };badges=[:];cars=[:];zones=[];pedestrian=nil;limbs=[]
        renderer.renderOptions=[.disableMotionBlur,.disableDepthOfField,.disableCameraGrain]
        renderer.environment.background = .color(dark ? UIColor(red:0.12,green:0.17,blue:0.20,alpha:1) : UIColor(red:0.95,green:0.94,blue:0.90,alpha:1))
        renderer.environment.lighting.intensityExponent=0.6
        camera.position=[0,37,24];camera.look(at:[0,0,0],from:camera.position,relativeTo:nil);root.addChild(camera)
        let sun=DirectionalLight();sun.light.intensity=1700;sun.light.color=UIColor(red:1,green:0.97,blue:0.91,alpha:1)
        sun.shadow=DirectionalLightComponent.Shadow(maximumDistance:70,depthBias:1)
        sun.look(at:[0,0,0],from:[-18,35,12],relativeTo:nil);root.addChild(sun)
        let fill=PointLight();fill.light.intensity=600;fill.light.attenuationRadius=70;fill.position=[18,22,-12];root.addChild(fill)
        let ground=dark ? UIColor(red:0.25,green:0.30,blue:0.29,alpha:1) : UIColor(red:0.90,green:0.91,blue:0.85,alpha:1)
        let road=dark ? UIColor(red:0.22,green:0.28,blue:0.31,alpha:1) : UIColor(red:0.43,green:0.51,blue:0.54,alpha:1)
        let board:Float = scene.kind == .pedestrianCrossing ? 21 : 31
        box([board,0.6,board],[0,-0.35,0],ground,radius:0.6)
        box([10.5,0.08,board],[0,0,0],road,radius:0)
        if scene.kind == .rightFirst || scene.kind == .leftTurn { box([31,0.08,10.5],[0,0.02,0],road,radius:0) }
        if scene.kind == .rightFirst || scene.kind == .leftTurn || scene.kind == .laneChange {
            for z in stride(from:Float(-14),through:14,by:3) where scene.kind == .laneChange || abs(z)>6 { box([0.15,0.02,1.4],[0,0.07,z],.white) }
            if scene.kind == .rightFirst || scene.kind == .leftTurn {
                for x in stride(from:Float(-14),through:14,by:3) where abs(x)>6 { box([1.4,0.02,0.15],[x,0.08,0],.white) }
            } else {
                // Both lanes are explicitly same-direction in this scenario.
                for x:Float in [-2.55,2.55] { arrow(x: x,z: 12) }
            }
        }
        addCar("blue",color:.init(red:0.10,green:0.38,blue:0.88,alpha:1),badge:rwText("А"))
        if scene.kind == .rightFirst || scene.kind == .leftTurn || scene.kind == .laneChange { addCar("orange",color:.init(red:0.96,green:0.57,blue:0.16,alpha:1),badge:rwText("Б")) }
        if scene.kind == .leftTurn && scene.greenSignals == true { greenTrafficLights() }
        if scene.kind == .pedestrianCrossing {
            // No traffic lights: all five bound questions describe uncontrolled crossings.
            for x in stride(from:Float(-4.6),through:4.6,by:1.3) { box([0.7,0.025,3],[x,0.09,0],.white) }
            for x:Float in [-6.2,6.2] { box([1.7,0.18,board],[x,0.05,0],ground,radius:0.12) }
            addPedestrian()
        }
        if scene.kind == .gateClosing || scene.kind == .redSignal { railway(red:scene.kind == .redSignal) }
        if scene.kind == .crosswalkDistance,let given=scene.givenDistance,let limit=scene.minimumDistance {
            for x in stride(from:Float(-4.6),through:4.6,by:1.3) { box([0.7,0.02,3],[x,0.08,-7],.white) }
            let front=Float(-5.5+given)
            box([0.07,0.03,Float(given)],[-6.4,0.10,(front-5.5)/2],.label)
            for z in [Float(-5.5),front] { box([0.65,0.03,0.07],[-6.4,0.1,z],.label) }
            zones.append(box([10.5,0.025,Float(limit)],[0,0.11,Float(-5.5+limit/2)],.systemOrange,radius:0))
            if scene.bothSides == true {
                // Continuation is cropped by the board; no false endpoint is drawn.
                let length=Float(min(limit,6.7))
                zones.append(box([10.5,0.025,length],[0,0.11,-8.5-length/2],.systemOrange,radius:0))
            }
            distanceLabel.text=measure(given);limitLabel.text=measure(limit);limitLabel.textColor = .systemOrange
        }
        renderer.scene.addAnchor(root);setNeedsLayout();applyFrame()
    }
    private func measure(_ metres:Double)->String {
        let f=MeasurementFormatter();f.locale=Locale(identifier:(UserDefaults.standard.string(forKey:"roadwise.active.language") ?? AppLanguage.systemDefault.rawValue));f.unitOptions = .providedUnit;f.unitStyle = .short
        f.numberFormatter.maximumFractionDigits=0
        return f.string(from:Measurement(value:metres,unit:UnitLength.meters))
    }
    private func arrow(x:Float,z:Float) {
        box([0.12,0.02,1.4],[x,0.09,z],.white)
        for side:Float in [-1,1] {
            let line=box([0.1,0.02,0.8],[x+side*0.22,0.09,z-0.48],.white)
            line.orientation=simd_quatf(angle:side * .pi/4,axis:[0,1,0])
        }
    }
    private func addCar(_ name:String,color:UIColor,badge:String) {
        let car=Entity();root.addChild(car);cars[name]=car
        box([1.85,0.62,3.55],[0,0.63,0],color,parent:car,radius:0.25)
        box([1.52,0.67,1.9],[0,1.13,0.12],.init(red:0.16,green:0.27,blue:0.33,alpha:1),parent:car,radius:0.24)
        box([1.42,0.17,1.18],[0,1.53,0.24],color,parent:car,radius:0.1)
        for x:Float in [-0.71,0.71] {
            box([0.38,0.14,0.09],[x,0.73,-1.77],.init(red:1,green:0.95,blue:0.77,alpha:1),parent:car)
            box([0.38,0.14,0.09],[x,0.73,1.77],.systemRed,parent:car)
            for z:Float in [-1.02,1.05] {
                let wheel=ModelEntity(mesh:.generateSphere(radius:0.4),materials:[SimpleMaterial(color:.init(white:0.12,alpha:1),roughness:1,isMetallic:false)])
                wheel.scale=[0.24,1,1];wheel.position=[x < 0 ? -0.90 : 0.90,0.4,z];car.addChild(wheel)
            }
        }
        let label=UILabel();label.text=badge;label.font = .systemFont(ofSize:11,weight:.bold);label.textAlignment = .center;label.textColor = .black;label.backgroundColor = .white;label.layer.cornerRadius=10;label.clipsToBounds=true;label.isAccessibilityElement=false;addSubview(label);badges[name]=label
    }
    private func addPedestrian() {
        let figure=Entity();root.addChild(figure);pedestrian=figure
        // A small neutral figure, with readable silhouette from the overhead camera.
        box([0.65,1.05,0.45],[0,1.35,0],.init(red:0.64,green:0.28,blue:0.48,alpha:1),parent:figure,radius:0.2)
        let head=ModelEntity(mesh:.generateSphere(radius:0.28),materials:[SimpleMaterial(color:.init(red:0.88,green:0.72,blue:0.57,alpha:1),roughness:0.8,isMetallic:false)])
        head.position=[0,2.16,0];figure.addChild(head)
        for x:Float in [-0.20,0.20] {
            let leg=Entity();leg.position=[x,0.92,0];figure.addChild(leg);limbs.append(leg)
            box([0.22,0.75,0.24],[0,-0.37,0],.init(red:0.16,green:0.23,blue:0.32,alpha:1),parent:leg,radius:0.08)
            box([0.25,0.16,0.39],[0,-0.79,-0.06],.init(white:0.2,alpha:1),parent:leg)
        }
        for x:Float in [-0.45,0.45] {
            let arm=Entity();arm.position=[x,1.78,0];figure.addChild(arm);limbs.append(arm)
            box([0.2,0.75,0.2],[0,-0.38,0],.init(red:0.64,green:0.28,blue:0.48,alpha:1),parent:arm,radius:0.08)
        }
    }
    private func greenTrafficLights() {
        // Only the two signals explicitly stated in these four conditions.
        for side:Float in [-1,1] {
            let signal=Entity();signal.position=[side*6.3,0,side*6.6]
            signal.orientation=simd_quatf(angle:side < 0 ? .pi : 0,axis:[0,1,0]);root.addChild(signal)
            box([0.13,3.6,0.13],[0,1.8,0],.gray,parent:signal)
            box([0.8,1.8,0.36],[0,3.5,0],.init(white:0.12,alpha:1),parent:signal)
            for (i,color) in [UIColor(red:0.24,green:0.12,blue:0.12,alpha:1),UIColor(red:0.23,green:0.20,blue:0.11,alpha:1),UIColor.systemGreen].enumerated() {
                let lens=ModelEntity(mesh:.generateSphere(radius:0.21),materials:[UnlitMaterial(color:color)])
                lens.scale=[1,1,0.35];lens.position=[0,4.05-Float(i)*0.55,0.20];signal.addChild(lens)
            }
        }
    }
    private func railway(red:Bool) {
        // Railway context comes from the authored topic/condition; no train is invented.
        for z:Float in [-7.6,-6.6] { box([31,0.08,0.12],[0,0.08,z],.init(white:0.45,alpha:1),radius:0) }
        box([0.8,1.8,0.7],[-5.7,0.9,-3],.init(white:0.9,alpha:1))
        gate=Entity();gate.position=[-5.7,1.8,-3];root.addChild(gate)
        box([11,0.3,0.3],[5.5,0,0],.white,parent:gate)
        for x in stride(from:Float(0.6),through:10.4,by:1.9) { box([0.9,0.32,0.32],[x,0,0],.systemRed,parent:gate) }
        box([0.12,3.3,0.12],[6,1.65,-3],.gray)
        box([0.9,1.2,0.25],[6,3.5,-3],.init(white:0.13,alpha:1))
        for x:Float in [5.77,6.23] {
            let lens=ModelEntity(mesh:.generateSphere(radius:0.17),materials:[UnlitMaterial(color:red ? .systemRed : UIColor(red:0.19,green:0.11,blue:0.12,alpha:1))]);lens.position=[x,3.5,-2.84];root.addChild(lens)
        }
    }
    private func alpha(_ entity:Entity,_ value:Float) {
        if let model=entity as? ModelEntity,let component=model.model {
            model.model?.materials=component.materials.map { material in
                guard var simple=material as? SimpleMaterial else { return material }
                simple.color.tint=simple.color.tint.withAlphaComponent(CGFloat(value));return simple
            }
        }
        for child in entity.children { alpha(child,value) }
    }
    func applyFrame() {
        guard let scene,let playback else { return }
        let steps=QuestionVisualFrame.reviewSteps(for:scene)
        let time=reduced ? steps[min(playback.step,steps.count-1)].time : playback.time
        let frame=QuestionVisualFrame.frame(scene,review:playback.review,time:time)
        for (name,pose) in [("blue",Optional(frame.blue)),("orange",frame.orange)] {
            guard let pose,let car=cars[name] else { continue }
            car.position=[Float(pose.x),0.15,Float(pose.z)];car.orientation=simd_quatf(angle:Float(pose.heading),axis:[0,1,0])
            car.isEnabled=pose.visibility>0.01;alpha(car,Float(pose.visibility))
            if let p=renderer.project(car.position+[0,2.2,0]) {
                badges[name]?.frame=CGRect(x:p.x+8,y:p.y-3,width:20,height:20);badges[name]?.alpha=pose.visibility;badges[name]?.isHidden = !car.isEnabled || !bounds.contains(p)
            } else { badges[name]?.isHidden=true }
        }
        if let pose=frame.pedestrian,let pedestrian {
            pedestrian.position=[Float(pose.x),0.15,Float(pose.z)]
            pedestrian.orientation=simd_quatf(angle:Float(pose.heading),axis:[0,1,0])
            // Walking gait stops on the pavement. Reduce Motion never animates limbs.
            let walking=playback.review && time>0 && time<1.7 && !reduced
            for (index,limb) in limbs.enumerated() {
                let angle=walking ? sin(time*12)*0.35*(index % 2 == 0 ? 1.0 : -1.0) : 0
                limb.orientation=simd_quatf(angle:Float(angle),axis:[1,0,0])
            }
        }
        gate.orientation=simd_quatf(angle:Float(frame.gateAngle),axis:[0,0,1])
        for zone in zones { zone.isEnabled=frame.zoneOpacity>0;alpha(zone,Float(frame.zoneOpacity)) }
        distanceLabel.isHidden=scene.kind != .crosswalkDistance
        limitLabel.isHidden=scene.kind != .crosswalkDistance || !playback.review
        if let given=scene.givenDistance,let limit=scene.minimumDistance {
            for (label,z) in [(distanceLabel,Float(-5.5+given/2)),(limitLabel,Float(-5.5+limit))] {
                if let p=renderer.project([label === distanceLabel ? -8.5 : 9.4,0.3,z]) { label.frame=CGRect(x:p.x-26,y:p.y-12,width:52,height:24) }
            }
        }
    }
    func stop() { tick?.cancel();tick=nil;renderer.scene.removeAnchor(root) }
}
