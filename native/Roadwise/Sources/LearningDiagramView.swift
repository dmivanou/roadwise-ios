import SwiftUI

/// An after-answer visual memo. It illustrates the named object, not invented traffic.
struct LearningDiagramView:View {
    let diagram:LearningDiagram?
    let country:String
    let prompt,answer,explanation:String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var progress:CGFloat=1
    @State private var replay=0
    @State private var staticStep = -1
    @State private var expanded=false
    init(decision:QuestionVisualDecision,prompt:String,answer:String,explanation:String) {
        self.diagram=decision.mode == .memo && decision.valid ? decision.diagram : nil
        self.country=decision.country;self.prompt=prompt;self.answer=answer;self.explanation=explanation
    }
    /// Caller supplies a fingerprint-bound case visual after checking or for a worked example.
    init(diagram:LearningDiagram,country:String,prompt:String,answer:String,explanation:String) {
        self.diagram=diagram.valid ? diagram : nil
        self.country=country;self.prompt=prompt;self.answer=answer;self.explanation=explanation
    }
    private var reduced:Bool {
        #if DEBUG
        return reduceMotion || ProcessInfo.processInfo.arguments.contains("-visual-reduced")
        #else
        return reduceMotion
        #endif
    }
    private var moves:Bool {
        guard let d=diagram else { return false }
        return d.britishFeature == .keepLeft || d.britishFeature == .roundabout || d.britishFeature == .miniRoundabout || [.headlights,.wiper,.phone,.brakes,.engine,.speed,.interval,.visibility,.rule].contains(d.subject) || d.gateState == .closing || (d.signal.map { [.flashingGreen,.flashingYellow,.greenToYellow].contains($0) } ?? false)
    }
    var body:some View {
        if let diagram=diagram,diagram.visible(review:true) {
            VStack(alignment:.leading,spacing:12) {
                HStack {
                    Text(rwText("Визуальная памятка")).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                    Button { expanded.toggle() } label: { Image(systemName:"arrow.up.left.and.arrow.down.right").frame(width:44,height:44) }
                        .accessibilityLabel(rwText("Раскрыть памятку")).accessibilityIdentifier("memo-expand")
                }
                art(diagram,height:typeSize.isAccessibilitySize ? 130 : [.roadLine,.lanes,.roundabout,.regulator,.gate,.interval].contains(diagram.subject) ? 210 : 130)
                if moves { playbackControl(diagram) }
                if !explanation.isEmpty { Text(explanation).font(.subheadline).fixedSize(horizontal:false,vertical:true) }
                Text(rwText("Схематичная памятка, не реконструкция дорожной ситуации.")).font(.caption2).foregroundStyle(.secondary)
            }.padding(16).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22))
                .task(id:"\(replay)-\(reduced)-\(scenePhase)") {
                    guard replay>0,!reduced,moves,scenePhase == .active else { return }
                    // Explicit cancellable frames avoid a pending implicit animation continuing
                    // after backgrounding or when Reduce Motion is enabled mid-replay.
                    let frames = isCircle(diagram) ? 42 : 18
                    for frame in 0...frames {
                        guard !Task.isCancelled,scenePhase == .active,!reduced else { return }
                        let t=CGFloat(frame)/CGFloat(frames)
                        setProgress(t*t*(3-2*t))
                        do { try await Task.sleep(for:.milliseconds(33)) } catch { return }
                    }
                }
                .onChange(of:reduced) { _,_ in cancelPlayback() }
                .onChange(of:scenePhase) { _,value in if value != .active { cancelPlayback() } }
                .onChange(of:expanded) { _,_ in cancelPlayback() }
                .onDisappear { cancelPlayback() }
                .sheet(isPresented:$expanded) {
                    ScrollView {
                        VStack(alignment:.leading,spacing:18) {
                            HStack { Text(rwText("Визуальная памятка")).font(.title2.bold());Spacer();Button(rwText("Готово")) { expanded=false } }
                            art(diagram,height:300)
                            Text(prompt).font(.subheadline).foregroundStyle(.secondary)
                            Text(answer).font(.headline)
                            if !explanation.isEmpty { Text(explanation).fixedSize(horizontal:false,vertical:true) }
                            Text(rwText("Схематичная памятка, не реконструкция дорожной ситуации.")).font(.caption).foregroundStyle(.secondary)
                            if moves { playbackControl(diagram) }
                        }.padding(24)
                    }.background(RoadTheme.canvas).presentationDragIndicator(.visible)
                }
        }
    }
    private func isCircle(_ diagram:LearningDiagram)->Bool {
        diagram.britishFeature == .roundabout || diagram.britishFeature == .miniRoundabout
    }
    private func setProgress(_ value:CGFloat) {
        var transaction=Transaction();transaction.disablesAnimations=true
        withTransaction(transaction) { progress=value }
    }
    private func cancelPlayback() {
        replay=0;staticStep = -1;setProgress(1)
    }
    private func playbackControl(_ diagram:LearningDiagram)->some View {
        VStack(alignment:.leading,spacing:6) {
            Button(rwText(reduced ? "Следующий кадр" : "Показать движение")) {
                guard scenePhase == .active else { return }
                if reduced {
                    let frames:[CGFloat] = isCircle(diagram) ? [0,0.25,0.5,0.75,1] : [0,0.5,1]
                    staticStep=(staticStep+1)%frames.count
                    setProgress(frames[staticStep])
                    UIAccessibility.post(notification:.announcement,argument:rwText("Шаг разбора")+" \(staticStep+1) / \(frames.count). "+answer)
                } else { replay+=1 }
            }.frame(minHeight:44)
            if reduced && staticStep>=0 {
                Text(rwText("Шаг разбора")+" \(staticStep+1) / \(isCircle(diagram) ? 5 : 3)").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
    private func art(_ diagram:LearningDiagram,height:CGFloat)->some View {
        DiagramArtwork(diagram:diagram,country:country,progress:progress)
            .overlay(alignment:.bottomTrailing) {
                // Only tokens from the displayed source answer/explanation; no hardcoded rule values.
                let tokens=LearningDiagram.metricTokens(answer+" "+explanation)
                if !tokens.isEmpty {
                    HStack(spacing:5) { ForEach(Array(tokens.prefix(3).enumerated()),id:\.offset) { _,token in
                        Text(token).font(.caption.bold().monospacedDigit()).padding(.horizontal,8).padding(.vertical,5).background(.regularMaterial,in:Capsule())
                    } }.padding(8)
                }
            }.frame(height:height).background(Color.roadBlue.opacity(0.04),in:RoundedRectangle(cornerRadius:16))
            .accessibilityElement(children:.ignore).accessibilityLabel(prompt).accessibilityValue(answer)
    }
}

private struct DiagramArtwork:View,Animatable {
    let diagram:LearningDiagram
    let country:String
    var progress:CGFloat
    var animatableData:CGFloat { get { progress } set { progress=newValue } }
    @Environment(\.colorScheme) private var colorScheme
    var body:some View {
        Canvas { context,size in
            var painter=MemoPainter(context:context,size:size,dark:colorScheme == .dark,progress:progress)
            painter.draw(diagram,country:country)
        }
    }
}

/// Drawn in a normalized 320 ×180 studio. Symbols are illustrative, not official exam media.
private struct MemoPainter {
    var context:GraphicsContext
    let size:CGSize
    let dark:Bool
    let progress:CGFloat
    let blue=Color(red:0.09,green:0.39,blue:0.90)
    let amber=Color(red:0.97,green:0.62,blue:0.23)
    var ink:Color { dark ? Color(red:0.77,green:0.83,blue:0.87) : Color(red:0.16,green:0.25,blue:0.31) }
    mutating func line(_ points:[CGPoint],color:Color,width:CGFloat=3,dash:[CGFloat]=[]) {
        guard let first=points.first else { return };var p=Path();p.move(to:first);for pt in points.dropFirst(){p.addLine(to:pt)}
        context.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round,dash:dash))
    }
    mutating func rect(_ r:CGRect,_ color:Color,radius:CGFloat=6) { context.fill(Path(roundedRect:r,cornerRadius:radius),with:.color(color)) }
    mutating func ellipse(_ r:CGRect,_ color:Color) { context.fill(Path(ellipseIn:r),with:.color(color)) }
    mutating func symbol(_ name:String,_ at:CGPoint,_ color:Color,size:CGFloat=55) {
        let image=Text(Image(systemName:name)).font(.system(size:size,weight:.regular)).foregroundColor(color)
        context.draw(context.resolve(image),at:at)
    }
    mutating func car(x:CGFloat=160,y:CGFloat=105,scale:CGFloat=1,color:Color?=nil) {
        let color=color ?? blue
        ellipse(CGRect(x:x-49*scale,y:y+26*scale,width:100*scale,height:8*scale),.black.opacity(0.10))
        rect(CGRect(x:x-54*scale,y:y-3*scale,width:108*scale,height:28*scale),color,radius:10*scale)
        var roof=Path();roof.move(to:CGPoint(x:x-34*scale,y:y));roof.addLine(to:CGPoint(x:x-22*scale,y:y-25*scale));roof.addLine(to:CGPoint(x:x+24*scale,y:y-25*scale));roof.addLine(to:CGPoint(x:x+39*scale,y:y));roof.closeSubpath();context.fill(roof,with:.color(color))
        rect(CGRect(x:x-17*scale,y:y-21*scale,width:17*scale,height:18*scale),ink,radius:3*scale)
        rect(CGRect(x:x+5*scale,y:y-21*scale,width:17*scale,height:18*scale),ink,radius:3*scale)
        for dx:CGFloat in [-31,31] {
            ellipse(CGRect(x:x+(dx-10)*scale,y:y+14*scale,width:20*scale,height:20*scale),ink)
            ellipse(CGRect(x:x+(dx-4)*scale,y:y+20*scale,width:8*scale,height:8*scale),.white.opacity(0.6))
        }
        rect(CGRect(x:x+46*scale,y:y+3*scale,width:8*scale,height:6*scale),.yellow.opacity(0.8),radius:2)
    }
    mutating func tyre() {
        ellipse(CGRect(x:113,y:30,width:94,height:124),ink)
        ellipse(CGRect(x:134,y:53,width:52,height:78),dark ? .black.opacity(0.4) : .white.opacity(0.9))
        ellipse(CGRect(x:146,y:73,width:28,height:39),ink.opacity(0.4))
        for y in stride(from:CGFloat(40),through:145,by:14) {
            line([CGPoint(x:120,y:y),CGPoint(x:130,y:y+5)],color:.white.opacity(0.25),width:3)
            line([CGPoint(x:190,y:y+5),CGPoint(x:200,y:y)],color:.white.opacity(0.25),width:3)
        }
    }
    mutating func seat(child:Bool) {
        rect(CGRect(x:119,y:40,width:61,height:85),ink.opacity(0.2),radius:20)
        rect(CGRect(x:113,y:114,width:90,height:24),ink.opacity(0.35),radius:10)
        rect(CGRect(x:126,y:24,width:48,height:25),ink.opacity(0.4),radius:8)
        if child {
            // A neutral restraint object; no installation direction, child posture or guessed harness method.
            rect(CGRect(x:123,y:48,width:72,height:84),blue.opacity(0.7),radius:21)
            rect(CGRect(x:132,y:57,width:53,height:43),ink.opacity(0.45),radius:14)
            rect(CGRect(x:133,y:107,width:58,height:23),blue,radius:12)
            for x:CGFloat in [122,185] { rect(CGRect(x:x,y:63,width:12,height:54),blue,radius:6) }
        }
        else {
            ellipse(CGRect(x:142,y:44,width:22,height:22),amber)
            rect(CGRect(x:137,y:69,width:35,height:59),blue,radius:12)
            line([CGPoint(x:181,y:49),CGPoint(x:140,y:119),CGPoint(x:188,y:121)],color:ink,width:5)
            rect(CGRect(x:137,y:111,width:10,height:10),amber,radius:2)
        }
    }
    mutating func signPlate(_ sign:LearningDiagram.Sign?,country:String) {
        guard let sign else {
            rect(CGRect(x:155,y:102,width:10,height:56),ink.opacity(0.3),radius:2)
            rect(CGRect(x:95,y:30,width:130,height:80),ink.opacity(0.08),radius:12)
            symbol("text.alignleft",CGPoint(x:160,y:70),blue,size:45);return
        }
        rect(CGRect(x:156,y:109,width:8,height:50),ink.opacity(0.3),radius:2)
        let r=CGRect(x:111,y:22,width:98,height:98)
        switch sign {
        case .stop:
            var p=Path();for i in 0..<8 { let a=CGFloat(i)*CGFloat.pi/4+CGFloat.pi/8;let pt=CGPoint(x:160+52*cos(a),y:72+52*sin(a));if i==0 {p.move(to:pt)}else{p.addLine(to:pt)} };p.closeSubpath()
            context.fill(p,with:.color(.red));context.stroke(p,with:.color(.white),lineWidth:3)
            context.draw(Text("STOP").font(.system(size:24,weight:.black)).foregroundStyle(.white),at:CGPoint(x:160,y:72))
        case .yield:
            var p=Path();p.move(to:CGPoint(x:107,y:29));p.addLine(to:CGPoint(x:213,y:29));p.addLine(to:CGPoint(x:160,y:120));p.closeSubpath()
            context.fill(p,with:.color(country == "PL" ? .yellow : .white));context.stroke(p,with:.color(.red),style:StrokeStyle(lineWidth:9,lineJoin:.round))
            if country == "GB" { context.draw(Text("GIVE WAY").font(.system(size:13,weight:.bold)).foregroundStyle(.black),at:CGPoint(x:160,y:57)) }
        case .noEntry:
            ellipse(r,.red);rect(CGRect(x:124,y:62,width:72,height:19),.white,radius:2)
        case .noStopping,.noParking:
            ellipse(r,.red);ellipse(r.insetBy(dx:7,dy:7),blue)
            line([CGPoint(x:128,y:39),CGPoint(x:192,y:103)],color:.red,width:7)
            if sign == .noStopping { line([CGPoint(x:128,y:103),CGPoint(x:192,y:39)],color:.red,width:7) }
        case .priority:
            var p=Path();p.move(to:CGPoint(x:160,y:19));p.addLine(to:CGPoint(x:214,y:73));p.addLine(to:CGPoint(x:160,y:127));p.addLine(to:CGPoint(x:106,y:73));p.closeSubpath()
            context.fill(p,with:.color(.white));context.stroke(p,with:.color(ink),lineWidth:2)
            var inner=Path();inner.move(to:CGPoint(x:160,y:30));inner.addLine(to:CGPoint(x:203,y:73));inner.addLine(to:CGPoint(x:160,y:116));inner.addLine(to:CGPoint(x:117,y:73));inner.closeSubpath();context.fill(inner,with:.color(.yellow))
        }
    }

    /// British teaching symbols. No traffic-priority actors or guessed exit trajectories.
    mutating func british(_ feature:LearningDiagram.BritishFeature) {
        func pt(_ x:CGFloat,_ y:CGFloat)->CGPoint { CGPoint(x:x,y:y) }
        switch feature {
        case .keepLeft:
            rect(CGRect(x:100,y:12,width:120,height:156),ink.opacity(0.15),radius:10)
            line([pt(160,20),pt(160,160)],color:.white,width:2,dash:[10,9])
            let y=130-75*progress
            rect(CGRect(x:116,y:y-20,width:28,height:44),blue,radius:8)
            rect(CGRect(x:120,y:y-13,width:20,height:10),ink,radius:3)
            line([pt(130,153),pt(130,138)],color:blue,width:3)
            line([pt(124,143),pt(130,137),pt(136,143)],color:blue,width:3)
            // Other lanes/directions are unspecified; do not invent opposing motorway traffic.
        case .roundabout,.miniRoundabout:
            context.stroke(Path(ellipseIn:CGRect(x:97,y:22,width:130,height:130)),with:.color(ink.opacity(0.18)),lineWidth:28)
            ellipse(CGRect(x:131,y:56,width:62,height:62),feature == .miniRoundabout ? .white : .green.opacity(0.2))
            // Positive screen angle moves clockwise. One neutral marker, no invented exit/priority.
            let p=LearningDiagram.britishCirclePoint(progress:Double(progress))
            ellipse(CGRect(x:p.x-7,y:p.y-7,width:14,height:14),blue)
            for a:CGFloat in [0,CGFloat.pi*2/3,CGFloat.pi*4/3] {
                let x=162+65*cos(a),y=87+65*sin(a)
                let tangent=CGPoint(x:-sin(a),y:cos(a)),radial=CGPoint(x:cos(a),y:sin(a))
                line([pt(x-7*tangent.x+5*radial.x,y-7*tangent.y+5*radial.y),pt(x,y),pt(x-7*tangent.x-5*radial.x,y-7*tangent.y-5*radial.y)],color:blue,width:3)
            }
        case .yellowBox:
            rect(CGRect(x:80,y:22,width:160,height:136),ink.opacity(0.18),radius:7)
            var layer=context;layer.clip(to:Path(CGRect(x:86,y:28,width:148,height:124)))
            let saved=context;context=layer
            for x in stride(from:CGFloat(-40),through:340,by:24) {
                line([pt(x,28),pt(x+124,152)],color:.yellow,width:2)
                line([pt(x,28),pt(x-124,152)],color:.yellow,width:2)
            }
            context=saved
            context.stroke(Path(CGRect(x:86,y:28,width:148,height:124)),with:.color(.yellow),lineWidth:2)
        case .zigzag,.zebra:
            rect(CGRect(x:91,y:14,width:138,height:152),ink.opacity(0.18),radius:6)
            if feature == .zebra {
                for x in stride(from:CGFloat(101),through:213,by:20) { rect(CGRect(x:x,y:66,width:10,height:44),.white,radius:0) }
                for x:CGFloat in [80,240] { line([pt(x,95),pt(x,37)],color:ink,width:4);ellipse(CGRect(x:x-8,y:25,width:16,height:16),amber) }
            } else {
                for x:CGFloat in [105,215] {
                    let points=(0..<9).map { i in pt(x+(i%2==0 ? 0 : 8),25+CGFloat(i)*16) }
                    line(points,color:.white,width:3)
                }
            }
        case .redX:
            rect(CGRect(x:113,y:26,width:94,height:94),.black.opacity(0.8),radius:12)
            line([pt(135,48),pt(185,98)],color:.red,width:8)
            line([pt(135,98),pt(185,48)],color:.red,width:8)
            line([pt(160,125),pt(160,155)],color:ink.opacity(0.3),width:3,dash:[6,6])
        case .nationalSpeedLimit:
            ellipse(CGRect(x:109,y:26,width:102,height:102),.white)
            var c=context;c.clip(to:Path(ellipseIn:CGRect(x:109,y:26,width:102,height:102)))
            var p=Path();p.move(to:pt(100,126));p.addLine(to:pt(202,24));p.addLine(to:pt(220,42));p.addLine(to:pt(118,144));p.closeSubpath();c.fill(p,with:.color(.black))
            rect(CGRect(x:156,y:128,width:8,height:28),ink.opacity(0.3),radius:2)
        case .mixedWhiteSolidNear,.mixedWhiteBrokenNear:
            rect(CGRect(x:96,y:14,width:128,height:152),ink.opacity(0.18),radius:6)
            // Driver's direction is up the page, on the left in Britain.
            line([pt(156,23),pt(156,157)],color:.white,width:3,dash:feature == .mixedWhiteBrokenNear ? [13,10] : [])
            line([pt(164,23),pt(164,157)],color:.white,width:3,dash:feature == .mixedWhiteSolidNear ? [13,10] : [])
            symbol("arrow.up",pt(125,122),blue,size:26)
        case .giveWayLine:
            rect(CGRect(x:95,y:20,width:130,height:140),ink.opacity(0.18),radius:6)
            for y:CGFloat in [56,63] { line([pt(102,y),pt(157,y)],color:.white,width:3,dash:[8,5]) }
            var p=Path();p.move(to:pt(125,115));p.addLine(to:pt(112,93));p.addLine(to:pt(138,93));p.closeSubpath();context.stroke(p,with:.color(.white),lineWidth:2)
        case .redStuds,.amberStuds:
            rect(CGRect(x:102,y:15,width:116,height:150),ink.opacity(0.18),radius:5)
            let x:CGFloat=feature == .redStuds ? 108 : 212
            line([pt(x,22),pt(x,158)],color:.white.opacity(0.6),width:2)
            for y in stride(from:CGFloat(33),through:153,by:27) { rect(CGRect(x:x-3,y:y,width:6,height:9),feature == .redStuds ? .red : amber,radius:2) }
            // No extra studs or lane count inferred from the condition.
        case .doubleYellow:
            rect(CGRect(x:105,y:16,width:115,height:148),ink.opacity(0.18),radius:7)
            rect(CGRect(x:90,y:16,width:13,height:148),ink.opacity(0.08),radius:3)
            for x:CGFloat in [110,117] { line([pt(x,23),pt(x,156)],color:.yellow,width:3) }
        }
    }

    mutating func draw(_ diagram:LearningDiagram,country:String) {
        let subject=diagram.subject,sign=diagram.variant,signal=diagram.signal,lineStyle=diagram.lineStyle
        let markingColor:Color = diagram.lineColor == .yellow ? .yellow : diagram.lineColor == .white ? .white : ink.opacity(0.5)
        let factor=min(size.width/320,size.height/180)
        context.translateBy(x:(size.width-320*factor)/2,y:(size.height-180*factor)/2);context.scaleBy(x:factor,y:factor)
        if let feature=diagram.britishFeature,country == "GB" { british(feature);return }
        let fade=0.45+0.55*progress
        switch subject {
        case .regulator:
            if diagram.regulatorArms == .up {
                ellipse(CGRect(x:146,y:42,width:27,height:27),ink)
                rect(CGRect(x:141,y:74,width:39,height:46),ink,radius:10)
                for x:CGFloat in [148,173] { line([CGPoint(x:x,y:111),CGPoint(x:x,y:150)],color:ink,width:10) }
                line([CGPoint(x:181,y:82),CGPoint(x:186,y:22)],color:ink,width:10)
                ellipse(CGRect(x:180,y:14,width:12,height:14),.white)
            }
            else if let angle=diagram.regulatorAngle,let arms=diagram.regulatorArms {
                var layer=context
                layer.translateBy(x:160,y:80)
                layer.rotate(by:.radians(angle))
                let saved=context;context=layer
                rect(CGRect(x:-28,y:-8,width:56,height:17),ink,radius:8)
                ellipse(CGRect(x:-18,y:-17,width:36,height:36),ink.opacity(0.7))
                rect(CGRect(x:-13,y:11,width:26,height:6),blue,radius:3) // visor indicates facing
                if arms == .sides {
                    line([CGPoint(x:-25,y:0),CGPoint(x:-68,y:0)],color:ink,width:10)
                    line([CGPoint(x:25,y:0),CGPoint(x:68,y:0)],color:ink,width:10)
                    ellipse(CGRect(x:-75,y:-6,width:12,height:12),.white);ellipse(CGRect(x:63,y:-6,width:12,height:12),.white)
                } else if arms == .rightForward {
                    // Officer's right shoulder is screen-left when facing the viewer.
                    line([CGPoint(x:-25,y:0),CGPoint(x:-25,y:56)],color:ink,width:10)
                    ellipse(CGRect(x:-31,y:51,width:12,height:12),.white)
                }
                context=saved
                symbol("eye",CGPoint(x:160,y:158),blue,size:20)
                line([CGPoint(x:160,y:136),CGPoint(x:160,y:119)],color:blue.opacity(0.25),width:2,dash:[3,4])
            } else { symbol("person.crop.circle",CGPoint(x:160,y:85),ink,size:92) }
        case .door:
            rect(CGRect(x:110,y:39,width:102,height:100),blue.opacity(0.16),radius:12)
            rect(CGRect(x:119,y:48,width:84,height:39),ink.opacity(0.5),radius:7)
            line([CGPoint(x:113,y:97),CGPoint(x:208,y:97)],color:blue,width:3)
            rect(CGRect(x:183,y:101,width:18,height:5),ink,radius:2)
            rect(CGRect(x:104,y:67,width:7,height:44),ink.opacity(0.5),radius:3)
        case .camera:
            rect(CGRect(x:99,y:34,width:124,height:88),ink,radius:12)
            rect(CGRect(x:106,y:42,width:110,height:71),blue.opacity(0.17),radius:6)
            line([CGPoint(x:121,y:101),CGPoint(x:137,y:56)],color:amber,width:3)
            line([CGPoint(x:201,y:101),CGPoint(x:185,y:56)],color:amber,width:3)
            ellipse(CGRect(x:240,y:60,width:20,height:20),ink)
            ellipse(CGRect(x:246,y:66,width:8,height:8),blue)
        case .gearbox:
            ellipse(CGRect(x:139,y:91,width:43,height:37),ink.opacity(0.18))
            line([CGPoint(x:160,y:106),CGPoint(x:160,y:54)],color:ink,width:10)
            ellipse(CGRect(x:136,y:30,width:48,height:37),ink)
            line([CGPoint(x:147,y:38),CGPoint(x:147,y:59),CGPoint(x:147,y:48),CGPoint(x:174,y:48),CGPoint(x:174,y:38),CGPoint(x:174,y:59)],color:.white.opacity(0.7),width:2)
        case .barrier:
            for x:CGFloat in [110,207] { rect(CGRect(x:x,y:64,width:7,height:90),ink.opacity(0.5),radius:2) }
            rect(CGRect(x:94,y:52,width:139,height:37),.white,radius:4)
            for x in stride(from:CGFloat(108),through:217,by:27) { line([CGPoint(x:x,y:57),CGPoint(x:x-13,y:83)],color:.red,width:10) }
        case .tyre:tyre()
        case .seatbelt:seat(child:false)
        case .childSeat:seat(child:true)
        case .headlights:
            car(x:126,y:113)
            if diagram.lampSide == .front {
                for y:CGFloat in [87,98,109,120] { line([CGPoint(x:182,y:106),CGPoint(x:182+82*progress,y:y)],color:amber.opacity(0.6),width:4) }
            } else if diagram.lampSide == .rear {
                for radius:CGFloat in [10,17,24] { context.stroke(Path(ellipseIn:CGRect(x:75-radius,y:113-radius,width:radius*2,height:radius*2)),with:.color(.red.opacity(0.1+0.25*progress)),lineWidth:2) }
                rect(CGRect(x:70,y:105,width:6,height:13),.red,radius:2)
            }
        case .mirror:
            rect(CGRect(x:107,y:49,width:105,height:75),ink.opacity(0.18),radius:20)
            rect(CGRect(x:115,y:55,width:88,height:62),blue.opacity(0.18),radius:16)
            line([CGPoint(x:203,y:115),CGPoint(x:228,y:135)],color:ink,width:12)
            line([CGPoint(x:119,y:91),CGPoint(x:142,y:81),CGPoint(x:178,y:81),CGPoint(x:199,y:89)],color:.white.opacity(fade),width:3)
        case .wiper:
            var p=Path();p.move(to:CGPoint(x:94,y:132));p.addLine(to:CGPoint(x:119,y:35));p.addLine(to:CGPoint(x:204,y:35));p.addLine(to:CGPoint(x:229,y:132));p.closeSubpath();context.fill(p,with:.color(blue.opacity(0.12)));context.stroke(p,with:.color(ink.opacity(0.35)),lineWidth:3)
            for x:CGFloat in [120,177] { line([CGPoint(x:x,y:126),CGPoint(x:x+25*progress,y:70)],color:ink,width:4) }
        case .brakes:
            ellipse(CGRect(x:108,y:31,width:108,height:108),ink.opacity(0.18));ellipse(CGRect(x:123,y:46,width:78,height:78),ink.opacity(0.3));ellipse(CGRect(x:149,y:72,width:26,height:26),ink)
            rect(CGRect(x:195,y:62,width:23,height:55),amber,radius:8)
            for i in 0..<8 { let a=CGFloat(i)*CGFloat.pi/4;ellipse(CGRect(x:156+31*cos(a),y:79+31*sin(a),width:6,height:6),.white.opacity(fade)) }
        case .cargo:
            car(x:130,y:123,scale:0.8);rect(CGRect(x:184,y:57,width:53,height:47),amber,radius:6)
            line([CGPoint(x:211,y:58),CGPoint(x:211,y:104)],color:ink.opacity(0.4),width:4)
            line([CGPoint(x:184,y:72),CGPoint(x:237,y:72)],color:ink.opacity(0.4),width:4)
        case .trailer:
            car(x:212,y:104,scale:0.72)
            line([CGPoint(x:139,y:118),CGPoint(x:171,y:118)],color:ink,width:4)
            if diagram.towType == .mechanical { car(x:98,y:104,scale:0.72,color:amber) }
            else { rect(CGRect(x:77,y:76,width:63,height:45),ink.opacity(0.17),radius:7);ellipse(CGRect(x:100,y:114,width:20,height:20),ink) }
        case .phone:
            rect(CGRect(x:128,y:27,width:64,height:124),ink,radius:12)
            rect(CGRect(x:133,y:36,width:54,height:101),blue.opacity(0.25),radius:9)
            rect(CGRect(x:147,y:39,width:26,height:5),ink,radius:3)
            for y:CGFloat in [66,89,112] { line([CGPoint(x:143,y:y),CGPoint(x:177,y:y)],color:.white.opacity(fade),width:4) }
        case .engine:symbol("engine.combustion",CGPoint(x:160,y:85),ink,size:95);ellipse(CGRect(x:224,y:52,width:12,height:12),amber.opacity(fade))
        case .steering:
            context.stroke(Path(ellipseIn:CGRect(x:110,y:28,width:100,height:100)),with:.color(ink),lineWidth:9)
            ellipse(CGRect(x:145,y:63,width:30,height:30),blue)
            for pt in [CGPoint(x:120,y:68),CGPoint(x:201,y:68),CGPoint(x:160,y:121)] { line([CGPoint(x:160,y:78),pt],color:ink,width:8) }
        case .signal:
            rect(CGRect(x:138,y:18,width:48,height:123),ink,radius:14)
            // Only a single explicitly named state, simultaneous red/yellow, or source-described transition.
            // Ambiguous combinations stay neutral; no extra section or invented arrow.
            for (i,color) in [Color.red,Color.yellow,Color.green].enumerated() {
                let lit:Bool
                switch signal {
                case .red:lit=i==0
                case .yellow,.flashingYellow:lit=i==1
                case .green,.flashingGreen:lit=i==2
                case .redYellow:lit=i<=1
                case .greenToYellow:lit=i == (progress<0.5 ? 2 : 1)
                case nil:lit=false
                }
                let flashing=signal == .flashingGreen || signal == .flashingYellow
                let pulse=flashing && progress>0.3 && progress<0.7 ? 0.25 : 1.0
                ellipse(CGRect(x:148,y:29+CGFloat(i)*35,width:28,height:28),color.opacity(lit ? pulse : 0.16))
            }
            rect(CGRect(x:158,y:141,width:8,height:23),ink.opacity(0.3),radius:2)
        case .beacon:
            car(y:125);rect(CGRect(x:134,y:85,width:53,height:11),ink,radius:3)
            let color:Color = diagram.beaconColor == .amber ? amber : diagram.beaconColor == .red ? .red : diagram.beaconColor == .blue || diagram.beaconColor == .blueRed ? blue : ink.opacity(0.25)
            rect(CGRect(x:140,y:76,width:42,height:12),color,radius:4)
            if diagram.beaconColor == .blueRed { rect(CGRect(x:161,y:76,width:21,height:12),.red,radius:4) }
            // No invented flashing/siren combination.
        case .gate:
            line([CGPoint(x:86,y:114),CGPoint(x:247,y:114)],color:ink.opacity(0.25),width:4)
            line([CGPoint(x:86,y:123),CGPoint(x:247,y:123)],color:ink.opacity(0.25),width:4)
            if let gate=diagram.gateState {
                let angle:CGFloat = gate == .raised ? -1.1 : gate == .closing ? -0.5*(1-progress) : 0
                rect(CGRect(x:100,y:82,width:12,height:62),ink.opacity(0.5),radius:3)
                func point(_ length:CGFloat)->CGPoint { CGPoint(x:106+length*cos(angle),y:83+length*sin(angle)) }
                line([point(0),point(76)],color:.white,width:10)
                for x in stride(from:CGFloat(8),through:66,by:24) { line([point(x),point(x+10)],color:.red,width:10) }
            }
        case .speed:
            var arc=Path();arc.addArc(center:CGPoint(x:160,y:117),radius:67,startAngle:.degrees(195),endAngle:.degrees(345),clockwise:false)
            context.stroke(arc,with:.color(ink.opacity(0.14)),style:StrokeStyle(lineWidth:13,lineCap:.round))
            // Needle is illustrative: no mapping to an invented legal speed or stopping formula.
            line([CGPoint(x:160,y:116),CGPoint(x:181,y:66)],color:blue.opacity(fade),width:5);ellipse(CGRect(x:153,y:109,width:14,height:14),ink)
            for i in 0..<9 { let a=(195+CGFloat(i)*150/8)*CGFloat.pi/180;line([CGPoint(x:160+53*cos(a),y:117+53*sin(a)),CGPoint(x:160+60*cos(a),y:117+60*sin(a))],color:ink.opacity(0.5),width:2) }
        case .interval:
            car(x:100,y:95,scale:0.65);car(x:235,y:95,scale:0.65,color:amber)
            line([CGPoint(x:146,y:139),CGPoint(x:188,y:139)],color:blue.opacity(fade),width:2,dash:[4,4])
            for x:CGFloat in [146,188] { line([CGPoint(x:x,y:134),CGPoint(x:x,y:144)],color:blue,width:2) }
        case .visibility:
            car(y:115,scale:0.85)
            for y:CGFloat in [47,66,87] { line([CGPoint(x:74,y:y),CGPoint(x:247,y:y)],color:ink.opacity(0.08+0.05*progress),width:10) }
        case .roadLine,.lanes:
            rect(CGRect(x:94,y:16,width:132,height:148),ink.opacity(0.13),radius:10)
            if subject == .lanes {
                if let count=diagram.laneCount {
                    for i in 1..<count { let x=94+132*CGFloat(i)/CGFloat(count);line([CGPoint(x:x,y:24),CGPoint(x:x,y:154)],color:ink.opacity(0.35),width:3,dash:[11,10]) }
                } else { symbol("arrow.left.and.right",CGPoint(x:160,y:85),ink.opacity(0.4),size:35) }
            }
            else {
                switch lineStyle {
                case .solid,.broken,.doubleSolid,.doubleBroken:
                    let double=lineStyle == .doubleSolid || lineStyle == .doubleBroken
                    let broken=lineStyle == .broken || lineStyle == .doubleBroken
                    for x:CGFloat in double ? [155,165] : [160] { line([CGPoint(x:x,y:24),CGPoint(x:x,y:154)],color:markingColor,width:3,dash:broken ? [11,10] : []) }
                case .stopLine:line([CGPoint(x:103,y:113),CGPoint(x:217,y:113)],color:markingColor,width:7)
                case .hatch:
                    for y in stride(from:CGFloat(35),through:135,by:20) { line([CGPoint(x:106,y:y),CGPoint(x:213,y:y+22)],color:markingColor,width:4) }
                case nil:symbol("line.3.horizontal",CGPoint(x:160,y:86),ink.opacity(0.35),size:39)
                }
            }
        case .parking:
            car(x:135,y:107,scale:0.9)
            symbol("clock",CGPoint(x:230,y:68),ink.opacity(0.4),size:41)
            // No invented parking bay, kerb distance or permission to stop.
        case .roundabout:
            context.stroke(Path(ellipseIn:CGRect(x:97,y:22,width:130,height:130)),with:.color(ink.opacity(0.15)),lineWidth:28)
            ellipse(CGRect(x:130,y:55,width:64,height:64),Color.green.opacity(0.16))
            // No guessed priority signs, participants or route.
        case .sign:signPlate(sign,country:country)
        case .bicycle:symbol(diagram.cycleType == .moped ? "moped" : diagram.cycleType == .scooter ? "scooter" : "bicycle",CGPoint(x:160,y:90),ink,size:99)
        case .pedestrian:symbol("figure.walk",CGPoint(x:160,y:85),ink,size:92)
        case .bus:symbol(diagram.transportType == .tram ? "tram" : "bus",CGPoint(x:160,y:85),ink,size:88)
        case .attention:symbol("eye",CGPoint(x:160,y:82),blue,size:85)
        case .vehicle:car(y:106)
        case .safety:symbol("exclamationmark.shield",CGPoint(x:160,y:84),amber,size:85)
        case .rule:
            for (i,x) in [CGFloat(83),CGFloat(160),CGFloat(237)].enumerated() {
                ellipse(CGRect(x:x-20,y:64,width:40,height:40),i == 2 ? blue.opacity(fade) : ink.opacity(0.08))
                symbol(i == 2 ? "checkmark" : i == 0 ? "text.alignleft" : "arrow.right",CGPoint(x:x,y:84),i == 2 ? .white : ink,size:17)
            }
        }
    }
}
