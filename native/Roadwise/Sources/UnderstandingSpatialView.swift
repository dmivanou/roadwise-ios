import SwiftUI

/// Static case-owned relationships. Arrows show the stated intention, not a timed
/// reconstruction or road markings; unknown turns and participants are not added.
struct UnderstandingSpatialView:View {
    let presentation:UnderstandingSpatialVisual.Presentation
    private let texts:UnderstandingSpatialVisual.Presentation.DisplayTexts
    private var visual:UnderstandingSpatialVisual { presentation.visual }
    init(presentation:UnderstandingSpatialVisual.Presentation,prompt:String,answer:String,explanation:String) {
        self.presentation=presentation
        self.texts=presentation.texts(prompt:prompt,answer:answer,explanation:explanation)
    }
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var expanded=false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(rwText("Дорожная ситуация")).font(.headline)
                Spacer()
                Button { expanded=true } label: { Image(systemName:"arrow.up.left.and.arrow.down.right").frame(width:44,height:44) }
                    .accessibilityLabel(rwText("Раскрыть дорожную схему"))
            }
            artwork.frame(height:typeSize.isAccessibilitySize ? 220 : 280)
            conditions
            if visual.profile.layout != .lanes || visual.profile.other != .none { Text(rwText("А — вы · Б — другой автомобиль")).font(.caption).foregroundStyle(RoadTheme.muted) }
            Text(rwText("Схематичная памятка, не реконструкция дорожной ситуации.")).font(.caption).foregroundStyle(RoadTheme.muted)
        }.padding(16).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22))
            .sheet(isPresented:$expanded) {
                ScrollView { VStack(alignment:.leading,spacing:20) {
                    HStack { Text(rwText("Дорожная ситуация")).font(.title2.bold());Spacer();Button(rwText("Готово")) { expanded=false }.frame(minHeight:44) }
                    Text(texts.prompt).fixedSize(horizontal:false,vertical:true)
                    artwork.frame(height:310)
                    conditions
                    if visual.profile.layout != .lanes || visual.profile.other != .none {
                        Text(rwText("А — вы · Б — другой автомобиль")).font(.caption).foregroundStyle(RoadTheme.muted)
                    }
                    if presentation.showsSolution {
                        Text(rwText("Решение")).font(.headline)
                        Text(texts.answer).fixedSize(horizontal:false,vertical:true)
                        Text(texts.explanation).fixedSize(horizontal:false,vertical:true)
                    }
                    Text(rwText("Схематичная памятка, не реконструкция дорожной ситуации.")).font(.caption).foregroundStyle(RoadTheme.muted)
                }.padding(20) }.background(RoadTheme.canvas).presentationDragIndicator(.visible)
            }
    }
    private var conditions:some View {
        VStack(alignment:.leading,spacing:8) {
            if visual.profile.egoPriority {
                Text(rwText("А")+" · "+rwText("Главная дорога")).foregroundStyle(Color.roadBlue)
                Text(rwText("Б")+" · "+rwText("Второстепенная дорога"))
            }
            if visual.profile.egoAccess == .yard {
                Text(rwText("А")+" · "+rwText(visual.country == "PL" ? "Выезд с парковки" : "Выезд со двора"))
            } else if visual.profile.egoAccess == .field {
                Text(rwText("А")+" · "+rwText("Полевая дорога"))
            }
            if visual.profile.otherAccess == .yard {
                Text(rwText("Б")+" · "+rwText("Выезд со двора"))
            } else if visual.profile.otherAccess == .field {
                Text(rwText("Б")+" · "+rwText("Полевая дорога"))
            }
            if visual.profile.loweredCurb {
                Text(rwText(visual.profile.egoAccess == .yard ? "А" : "Б")+" · "+rwText("Пониженный бордюр"))
            }
        }.font(.subheadline).foregroundStyle(RoadTheme.ink).fixedSize(horizontal:false,vertical:true)
    }
    private var artwork:some View {
        SpatialArtwork(profile:visual.profile,completePaths:presentation.showsCompletePaths)
            .background(RoadTheme.canvas,in:RoundedRectangle(cornerRadius:16))
            .accessibilityElement(children:.ignore)
            .accessibilityLabel(texts.prompt).accessibilityValue([texts.answer,texts.explanation].filter{!$0.isEmpty}.joined(separator:". "))
    }
}

private struct SpatialArtwork:View {
    let profile:UnderstandingSpatialVisual.Profile
    let completePaths:Bool
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        Canvas { context,size in
            let scale=min(size.width/320,size.height/260)
            context.translateBy(x:(size.width-320*scale)/2,y:(size.height-260*scale)/2)
            context.scaleBy(x:scale,y:scale)
            var painter=SpatialPainter(context:context,dark:scheme == .dark)
            painter.draw(profile,completePaths:completePaths)
        }
    }
}

private struct SpatialPainter {
    var context:GraphicsContext
    let dark:Bool
    let blue=Color(red:0.12,green:0.43,blue:0.96)
    let amber=Color(red:0.87,green:0.47,blue:0.10)
    var road:Color { dark ? Color.white.opacity(0.09) : Color(red:0.74,green:0.78,blue:0.79).opacity(0.32) }
    func point(_ x:CGFloat,_ y:CGFloat)->CGPoint { .init(x:x,y:y) }
    func line(_ a:CGPoint,_ b:CGPoint)->Path { var p=Path();p.move(to:a);p.addLine(to:b);return p }
    mutating func band(_ p:Path,access:UnderstandingSpatialVisual.Access = .road) {
        let color=access == .field ? Color.brown.opacity(dark ? 0.25 : 0.17) : access == .yard ? Color.gray.opacity(0.15) : road
        context.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:42,lineCap:.round,lineJoin:.round))
    }
    mutating func intention(_ p:Path,tip:CGPoint,heading:CGFloat,color:Color) {
        context.stroke(p,with:.color(color.opacity(0.9)),style:StrokeStyle(lineWidth:3,lineCap:.round,dash:[7,6]))
        var arrow=Path();arrow.move(to:point(-6,7));arrow.addLine(to:.zero);arrow.addLine(to:point(6,7))
        var c=context;c.translateBy(x:tip.x,y:tip.y);c.rotate(by:.radians(Double(heading)))
        c.stroke(arrow,with:.color(color),style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
    }
    mutating func car(at p:CGPoint,heading:CGFloat,color:Color,letter:String) {
        var c=context;c.translateBy(x:p.x,y:p.y);c.rotate(by:.radians(Double(heading)))
        c.fill(Path(roundedRect:CGRect(x:-13,y:-22,width:26,height:44),cornerRadius:7),with:.color(color))
        c.fill(Path(roundedRect:CGRect(x:-9,y:-13,width:18,height:9),cornerRadius:3),with:.color(Color(red:0.12,green:0.22,blue:0.29)))
        c.fill(Path(roundedRect:CGRect(x:-9,y:8,width:18,height:6),cornerRadius:2),with:.color(Color.black.opacity(0.23)))
        for x:CGFloat in [-15,12] { for y:CGFloat in [-13,9] { c.fill(Path(roundedRect:CGRect(x:x,y:y,width:3,height:9),cornerRadius:1),with:.color(Color(white:0.12))) } }
        context.fill(Path(ellipseIn:CGRect(x:p.x+12,y:p.y-29,width:24,height:24)),with:.color(dark ? Color(white:0.18) : .white))
        context.draw(Text(letter).font(.system(size:13,weight:.bold)).foregroundColor(dark ? .white : .black),at:point(p.x+24,p.y-17))
    }
    func turnPath(_ maneuver:UnderstandingSpatialVisual.Maneuver,opposing:Bool,sharedExit:Bool)->(Path,CGPoint,CGFloat) {
        let x:CGFloat=opposing ? 150 : 170,startY:CGFloat=opposing ? 35 : 225
        var p=Path();p.move(to:point(x,startY))
        if maneuver == .straight {
            let end=point(x,opposing ? 225 : 35);p.addLine(to:end)
            return (p,end,opposing ? .pi : 0)
        }
        let turnsWest=opposing ? maneuver == .right : maneuver == .left
        let y:CGFloat=sharedExit ? 130 : opposing ? 115 : 145
        p.addLine(to:point(x,opposing ? 85 : 175))
        p.addQuadCurve(to:point(turnsWest ? 115 : 205,y),control:point(x,y))
        let end=point(turnsWest ? 45 : 275,y);p.addLine(to:end)
        return (p,end,turnsWest ? -.pi/2 : .pi/2)
    }
    mutating func draw(_ p:UnderstandingSpatialVisual.Profile,completePaths:Bool) {
        switch p.layout {
        case .opposing:
            if !completePaths {
                // State both left intentions without showing before/behind passage.
                band(line(point(170,225),point(170,160)))
                band(line(point(150,35),point(150,100)))
                var a=Path();a.move(to:point(170,225));a.addLine(to:point(170,200));a.addQuadCurve(to:point(120,180),control:point(170,180))
                var b=Path();b.move(to:point(150,35));b.addLine(to:point(150,60));b.addQuadCurve(to:point(200,80),control:point(150,80))
                intention(a,tip:point(120,180),heading:-.pi/2,color:blue)
                intention(b,tip:point(200,80),heading:.pi/2,color:amber)
                car(at:point(170,225),heading:0,color:blue,letter:rwText("А"))
                car(at:point(150,35),heading:.pi,color:amber,letter:rwText("Б"))
                return
            }
            let a=turnPath(p.ego,opposing:false,sharedExit:p.sharedExit),b=turnPath(p.other,opposing:true,sharedExit:p.sharedExit)
            band(a.0);band(b.0)
            intention(a.0,tip:a.1,heading:a.2,color:blue);intention(b.0,tip:b.1,heading:b.2,color:amber)
            if p.sharedExit {
                // Both stated turns use the same street. One shared segment avoids
                // inventing two exit lanes that would erase the actual conflict.
                let merge=point(p.ego == .left ? 115 : 205,130)
                let ink=dark ? Color.white.opacity(0.75) : Color.black.opacity(0.65)
                intention(line(merge,a.1),tip:a.1,heading:a.2,color:ink)
                context.stroke(Path(ellipseIn:CGRect(x:merge.x-10,y:merge.y-10,width:20,height:20)),with:.color(ink),style:StrokeStyle(lineWidth:2,dash:[3,3]))
            }
            car(at:point(170,225),heading:0,color:blue,letter:rwText("А"))
            car(at:point(150,35),heading:.pi,color:amber,letter:rwText("Б"))
        case .lanes:
            let xs:[CGFloat]=p.laneCount == 3 ? [70,160,250] : [115,205]
            // These are only the lanes named in the case, without invented markings/edges.
            for x in xs { band(line(point(x,35),point(x,225))) }
            func route(_ lane:Int,_ maneuver:UnderstandingSpatialVisual.Maneuver)->(Path,CGPoint) {
                let x=xs[lane],endX=maneuver == .straight ? x : xs[p.targetLane]
                var path=Path();path.move(to:point(x,215));path.addLine(to:point(x,185))
                path.addCurve(to:point(endX,65),control1:point(x,135),control2:point(endX,135))
                return (path,point(endX,65))
            }
            let a=route(p.egoLane,p.ego);intention(a.0,tip:a.1,heading:0,color:blue)
            if p.other != .none { let b=route(p.otherLane,p.other);intention(b.0,tip:b.1,heading:0,color:amber);car(at:point(xs[p.otherLane],215),heading:0,color:amber,letter:rwText("Б")) }
            car(at:point(xs[p.egoLane],215),heading:0,color:blue,letter:rwText("А"))
        case .crossing:
            let fromRight=p.side == .right
            let aStart=point(170,225),bStart=point(fromRight ? 275 : 45,fromRight ? 115 : 145)
            let aEnd=point(170,p.ego == .straight ? 35 : 173)
            let bEnd=point(p.other == .straight ? (fromRight ? 45 : 275) : (fromRight ? 215 : 105),bStart.y)
            let a=line(aStart,aEnd),b=line(bStart,bEnd)
            band(line(aStart,point(170,p.ego == .straight ? 35 : 145)),access:p.egoAccess)
            band(line(bStart,point(p.other == .straight ? (fromRight ? 45 : 275) : 170,bStart.y)),access:p.otherAccess)
            intention(a,tip:aEnd,heading:0,color:blue);intention(b,tip:bEnd,heading:fromRight ? -.pi/2 : .pi/2,color:amber)
            if p.loweredCurb {
                // A flat crossing strip at the named yard entrance, not a stop line.
                // Short edging blocks remain outside the access path; no raised obstacle.
                var c=context
                if p.egoAccess == .yard { c.translateBy(x:170,y:168) }
                else { c.translateBy(x:193,y:115);c.rotate(by:.degrees(90)) }
                let stone=dark ? Color(white:0.6) : Color(white:0.78)
                c.fill(Path(CGRect(x:-21,y:-2,width:42,height:4)),with:.color(stone.opacity(0.65)))
                for x:CGFloat in [-27,22] { c.fill(Path(roundedRect:CGRect(x:x,y:-4,width:5,height:8),cornerRadius:1),with:.color(stone)) }
            }
            if p.yieldSign {
                var sign=Path();sign.move(to:point(209,177));sign.addLine(to:point(231,177));sign.addLine(to:point(220,195));sign.closeSubpath()
                context.fill(sign,with:.color(.white));context.stroke(sign,with:.color(.red),style:StrokeStyle(lineWidth:3,lineJoin:.round))
            }
            car(at:aStart,heading:0,color:blue,letter:rwText("А"));car(at:bStart,heading:fromRight ? -.pi/2 : .pi/2,color:amber,letter:rwText("Б"))
        }
    }
}
