import SwiftUI

/// A solution-only explanation of the exact condition. These are schematic
/// relationships and timelines, not inferred intersection geometry.
struct UnderstandingConditionView:View {
    let visual:UnderstandingConditionVisual
    let prompt,answer,explanation:String
    @State private var expanded=false
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(rwText("Визуальная памятка")).font(.headline)
                Spacer()
                Button { expanded=true } label: { Image(systemName:"arrow.up.left.and.arrow.down.right").frame(width:44,height:44) }.accessibilityLabel(rwText("Раскрыть памятку"))
            }
            artwork.frame(height:260)
            if visual.profile.kind == .laneOrder && visual.profile.variant == "zipper" {
                Text(rwText("А — вы · Б — другой автомобиль")).font(.caption).foregroundStyle(RoadTheme.muted).fixedSize(horizontal:false,vertical:true)
            }
            Text(answer).font(.subheadline.weight(.semibold)).fixedSize(horizontal:false,vertical:true)
            Text(rwText("Схематичная памятка, не реконструкция дорожной ситуации.")).font(.caption).foregroundStyle(RoadTheme.muted)
        }.padding(16).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22))
            .sheet(isPresented:$expanded) {
                ScrollView { VStack(alignment:.leading,spacing:20) {
                    HStack { Text(rwText("Визуальная памятка")).font(.title2.bold());Spacer();Button(rwText("Готово")) { expanded=false }.frame(minHeight:44) }
                    Text(prompt).fixedSize(horizontal:false,vertical:true)
                    artwork.frame(height:290)
                    if visual.profile.kind == .laneOrder && visual.profile.variant == "zipper" {
                        Text(rwText("А — вы · Б — другой автомобиль")).font(.caption).foregroundStyle(RoadTheme.muted).fixedSize(horizontal:false,vertical:true)
                    }
                    Text(answer).font(.headline).fixedSize(horizontal:false,vertical:true)
                    Text(explanation).fixedSize(horizontal:false,vertical:true)
                    Text(rwText("Схематичная памятка, не реконструкция дорожной ситуации.")).font(.caption).foregroundStyle(RoadTheme.muted)
                }.padding(20) }.background(RoadTheme.canvas).presentationDragIndicator(.visible)
            }
    }
    private var artwork:some View {
        ConditionArtwork(profile:visual.profile)
            .background(RoadTheme.canvas,in:RoundedRectangle(cornerRadius:16))
            .accessibilityElement(children:.ignore).accessibilityLabel(prompt).accessibilityValue(answer+". "+explanation)
    }
}

private struct ConditionArtwork:View {
    let profile:UnderstandingConditionVisual.Profile
    @Environment(\.colorScheme) private var scheme
    var body:some View {
        Canvas { context,size in
            let scale=min(size.width/320,size.height/260)
            context.translateBy(x:(size.width-320*scale)/2,y:(size.height-260*scale)/2)
            context.scaleBy(x:scale,y:scale)
            var painter=ConditionPainter(context:context,dark:scheme == .dark)
            painter.draw(profile)
        }
    }
}

private struct ConditionPainter {
    var context:GraphicsContext
    let dark:Bool
    let blue=Color(red:0.12,green:0.43,blue:0.96)
    let amber=Color(red:0.87,green:0.47,blue:0.10)
    var ink:Color { dark ? .white.opacity(0.85) : .black.opacity(0.75) }
    var surface:Color { dark ? .white.opacity(0.09) : .black.opacity(0.06) }
    func pt(_ x:CGFloat,_ y:CGFloat)->CGPoint { .init(x:x,y:y) }
    mutating func rect(_ r:CGRect,_ color:Color,radius:CGFloat=4) { context.fill(Path(roundedRect:r,cornerRadius:radius),with:.color(color)) }
    mutating func text(_ value:String,_ x:CGFloat,_ y:CGFloat,width:CGFloat=120,size:CGFloat=13,color:Color?=nil) {
        context.draw(Text(value).font(.system(size:size,weight:.semibold)).foregroundColor(color ?? ink),in:CGRect(x:x-width/2,y:y,width:width,height:44))
    }
    mutating func symbol(_ name:String,_ x:CGFloat,_ y:CGFloat,size:CGFloat=30,color:Color?=nil) {
        context.draw(Text(Image(systemName:name)).font(.system(size:size,weight:.regular)).foregroundColor(color ?? ink),at:pt(x,y))
    }
    mutating func line(_ a:CGPoint,_ b:CGPoint,color:Color,width:CGFloat=3,dash:[CGFloat]=[]) {
        var p=Path();p.move(to:a);p.addLine(to:b);context.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:width,lineCap:.round,dash:dash))
    }
    mutating func car(_ x:CGFloat,_ y:CGFloat,color:Color,angle:Double=0) {
        var c=context;c.translateBy(x:x,y:y);c.rotate(by:.radians(angle))
        c.fill(Path(roundedRect:CGRect(x:-14,y:-24,width:28,height:48),cornerRadius:7),with:.color(color))
        c.fill(Path(roundedRect:CGRect(x:-10,y:-15,width:20,height:11),cornerRadius:3),with:.color(Color(red:0.11,green:0.22,blue:0.28)))
        c.fill(Path(roundedRect:CGRect(x:-10,y:10,width:20,height:6),cornerRadius:2),with:.color(.black.opacity(0.25)))
        for x:CGFloat in [-17,14] { for y:CGFloat in [-15,10] { c.fill(Path(CGRect(x:x,y:y,width:3,height:11)),with:.color(.black.opacity(0.85))) } }
    }
    mutating func light(_ state:String,_ x:CGFloat,_ y:CGFloat) {
        rect(CGRect(x:x-13,y:y-36,width:26,height:72),Color(white:0.14),radius:9)
        for (i,color) in [Color.red,.yellow,.green].enumerated() {
            let selected=(i==0 && state=="red") || (i==1 && state=="yellow") || (i==2 && state=="green")
            context.fill(Path(ellipseIn:CGRect(x:x-7,y:y-29+CGFloat(i)*22,width:14,height:14)),with:.color(color.opacity(selected ? 1 : 0.13)))
        }
    }
    mutating func dimension(_ a:CGPoint,_ b:CGPoint,label:String) {
        line(a,b,color:ink,width:1.5)
        if abs(a.y-b.y)<1 {
            line(pt(a.x,a.y-5),pt(a.x,a.y+5),color:ink,width:1.5);line(pt(b.x,b.y-5),pt(b.x,b.y+5),color:ink,width:1.5)
            text(label,(a.x+b.x)/2,a.y+10,width:120,size:18)
        } else {
            line(pt(a.x-5,a.y),pt(a.x+5,a.y),color:ink,width:1.5);line(pt(b.x-5,b.y),pt(b.x+5,b.y),color:ink,width:1.5)
            text(label,a.x+24,(a.y+b.y)/2-10,width:50,size:15)
        }
    }
    mutating func draw(_ p:UnderstandingConditionVisual.Profile) {
        switch p.kind {
        case .signal: signals(p.variant)
        case .blockedCrossing:
            rect(CGRect(x:120,y:25,width:80,height:215),surface,radius:12)
            rect(CGRect(x:122,y:35,width:76,height:56),Color.red.opacity(0.16),radius:6)
            symbol("xmark",160,62,size:20,color:.red)
            text(rwText("Нет места"),265,48,width:95)
            // Crossing area: no invented pedestrians or mandatory zebra marking.
            rect(CGRect(x:120,y:105,width:80,height:36),blue.opacity(0.1),radius:0)
            line(pt(120,105),pt(200,105),color:blue.opacity(0.65),width:2)
            line(pt(120,141),pt(200,141),color:blue.opacity(0.65),width:2)
            text(rwText("Переход"),265,108,width:95)
            car(160,198,color:blue)
            if p.variant=="green" { light("green",68,152) }
        case .distance: distance(p)
        case .roundaboutApproach: roundabout(p.variant)
        case .timeGap: timeGap(p)
        case .laneOrder:
            text(rwText(p.variant=="zipper" ? "Полоса заканчивается" : "Полоса продолжается"),160,25,width:280,size:17)
            if p.variant=="zipper" {
                // Relative order only: which side ends is not in the condition.
                rect(CGRect(x:35,y:76,width:100,height:113),surface,radius:12)
                rect(CGRect(x:185,y:76,width:100,height:113),surface,radius:12)
                text("1",85,60,width:40,size:20,color:amber)
                text("2",235,60,width:40,size:20,color:blue)
                car(85,125,color:amber);text(rwText("Б"),85,161,width:40)
                car(235,125,color:blue);text(rwText("А"),235,161,width:40)
                text(rwText("По очереди"),160,208,width:270,size:16)
            } else {
                // Abstract role tiles, not guessed left/right physical lanes.
                rect(CGRect(x:30,y:75,width:260,height:65),surface,radius:10)
                rect(CGRect(x:30,y:151,width:260,height:65),surface,radius:10)
                car(67,107,color:blue);car(67,183,color:amber)
                text(rwText("Текущая полоса"),196,91,width:169,size:15)
                text(rwText("Целевая полоса"),196,166,width:169,size:15)
                text(rwText("Нет места"),160,228,width:240,size:14)
            }
        case .rider:
            car(245,120,color:blue)
            symbol("figure.equestrian.sports",75,120,size:66)
            dimension(pt(108,173),pt(221,173),label:"≥ 2 m")
            text("< 10 mph",160,38,width:240,size:25,color:blue)
        case .trailer:
            symbol("moon.stars",65,53,size:32)
            rect(CGRect(x:102,y:75,width:116,height:91),ink.opacity(0.12),radius:8)
            rect(CGRect(x:112,y:85,width:96,height:60),ink.opacity(0.14),radius:3)
            for x:CGFloat in [103,201] { rect(CGRect(x:x,y:164,width:16,height:21),Color(white:0.16),radius:4) }
            // Stationary trailer, no tractor or high-beam cones invented.
            for x:CGFloat in [110,198] {
                rect(CGRect(x:x,y:148,width:12,height:8),.red,radius:2)
                context.fill(Path(ellipseIn:CGRect(x:x-7,y:141,width:26,height:22)),with:.color(.red.opacity(0.12)))
            }
            symbol("lightbulb",160,217,size:27,color:amber)
        case .pedestrianYield:
            // The waiting person's side is unspecified: use action order, not a
            // fabricated pavement position or zebra crossing.
            symbol("figure.stand",80,115,size:65)
            symbol("arrow.right",160,115,size:25)
            car(235,120,color:blue,angle:.pi/2)
            symbol("arrow.turn.up.right",235,62,size:27,color:blue)
            text("1",80,185,width:40,size:24)
            text("2",235,185,width:40,size:24,color:blue)
        }
    }
    mutating func signals(_ variant:String) {
        if variant=="entryRed" {
            car(76,155,color:blue,angle:.pi/2)
            line(pt(151,124),pt(151,187),color:ink,width:5)
            light("red",220,94)
            text(rwText("Стоп-линия"),155,205,width:180,size:16)
            return
        }
        let internalLight=variant.hasPrefix("internal")
        line(pt(55,158),pt(270,158),color:ink.opacity(0.17),width:6)
        if variant != "internalGreen" {
            // Historical permission is separated from the current position/signal.
            rect(CGRect(x:14,y:19,width:83,height:119),surface,radius:12)
            symbol("clock.arrow.circlepath",87,23,size:14,color:ink.opacity(0.5))
        }
        light(variant=="internalGreen" ? "red" : "green",55,65)
        text(rwText(variant=="internalGreen" ? "Въезд" : "При въезде"),55,108,width:85)
        line(pt(89,142),pt(89,176),color:ink,width:3)
        if internalLight {
            car(158,158,color:blue,angle:.pi/2)
            line(pt(209,139),pt(209,180),color:ink,width:5)
            light(variant=="internalRed" ? "red" : "green",250,65)
            text(rwText("Внутри перекрёстка"),246,108,width:132)
            text(rwText("Стоп-линия"),211,204,width:180,size:16)
        } else {
            car(154,158,color:blue,angle:.pi/2)
            light(variant=="exitRed" ? "red" : "yellow",265,65)
            text(rwText("Выезд"),265,108,width:90)
            text(rwText("Нет стоп-линии"),170,204,width:230,size:16)
            symbol("arrow.right",218,158,size:22,color:blue)
        }
    }
    mutating func distance(_ p:UnderstandingConditionVisual.Profile) {
        rect(CGRect(x:120,y:20,width:120,height:220),surface,radius:8)
        if p.variant=="crossing" {
            rect(CGRect(x:120,y:166,width:120,height:30),blue.opacity(0.12),radius:0)
            line(pt(120,166),pt(240,166),color:blue.opacity(0.7),width:2)
            line(pt(120,196),pt(240,196),color:blue.opacity(0.7),width:2)
            text(rwText("После перехода"),160,222,width:270)
            dimension(pt(253,166),pt(253,99),label:String(format:"%.0f m",p.value ?? 0))
        } else {
            rect(CGRect(x:35,y:155,width:250,height:42),surface,radius:0)
            // Right-side cycle facility is explicit. No extra cycle direction is added.
            rect(CGRect(x:267,y:20,width:14,height:220),Color.green.opacity(0.2),radius:0)
            symbol("bicycle",275,56,size:17)
            text(rwText("После перекрёстка"),155,222,width:280)
            dimension(pt(247,155),pt(247,99),label:String(format:"%.0f m",p.value ?? 0))
        }
        car(217,75,color:blue)
        symbol("arrow.up",161,75,size:28,color:ink.opacity(0.5))
    }
    mutating func roundabout(_ variant:String) {
        // Only approach choice, never an invented multi-lane circle trajectory.
        context.stroke(Path(ellipseIn:CGRect(x:118,y:22,width:84,height:84)),with:.color(ink.opacity(0.17)),lineWidth:18)
        symbol("arrow.clockwise",160,64,size:40,color:blue)
        let right=variant != "left"
        for (index,x) in [CGFloat(126),CGFloat(194)].enumerated() {
            rect(CGRect(x:x-22,y:133,width:44,height:95),surface,radius:8)
            symbol("arrow.up",x,154,size:24,color:(index==1)==right ? blue : ink.opacity(0.25))
        }
        car(right ? 194 : 126,202,color:blue)
        symbol(variant=="right" ? "arrow.right" : "arrow.left",variant=="right" ? 245 : 75,64,size:32,color:ink)
        if variant=="signedRight" { text(rwText("По указаниям знаков"),160,111,width:280,size:12) }
    }
    mutating func timeGap(_ p:UnderstandingConditionVisual.Profile) {
        let icon=p.variant=="wet" ? "cloud.rain" : p.variant=="ice" ? "snowflake" : p.variant=="tunnel" ? "mountain.2" : "sun.max"
        symbol(icon,160,47,size:30,color:ink.opacity(0.7))
        if p.variant=="tunnel" { text(rwText("Туннель"),160,69,width:230,size:13) }
        car(75,115,color:blue,angle:.pi/2);car(245,115,color:amber,angle:.pi/2)
        line(pt(98,115),pt(217,115),color:ink.opacity(0.25),width:2,dash:[5,6])
        symbol("clock",160,172,size:23,color:blue)
        if let value=p.value { text(String(format:"≥ %.0f s",value),160,207,width:230,size:27,color:blue) }
        else {
            // No fabricated 20-second guarantee: the answer supplies the conditional
            // up-to-tenfold guidance. The diagram asks whether doubling suffices.
            text("× 2 ?",160,207,width:220,size:27,color:blue)
            symbol("arrow.up",223,176,size:22,color:blue)
        }
    }
}
