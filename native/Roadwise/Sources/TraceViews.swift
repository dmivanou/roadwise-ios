import SwiftUI

struct InteractivePracticeView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    private var catalog:QuestionVisualCatalogue? { guard let url=Bundle.main.url(forResource:"question-scenes",withExtension:"json"),let data=try? Data(contentsOf:url) else { return nil };return try? JSONDecoder().decode(QuestionVisualCatalogue.self,from:data) }
    private var coverage:QuestionVisualCoverage? { guard let url=Bundle.main.url(forResource:"question-visual-coverage",withExtension:"json"),let data=try? Data(contentsOf:url) else { return nil };return try? JSONDecoder().decode(QuestionVisualCoverage.self,from:data) }
    private var questions:[BankQuestion] { learning.library.authoredQuestions(country:settings.country).filter { q in
        if catalog?.scene(for:q) != nil { return true }
        return coverage?.decision(for:q)?.diagram?.britishFeature == .roundabout || coverage?.decision(for:q)?.diagram?.britishFeature == .miniRoundabout
    } }
    var body:some View { PlusAccess { List {
        Section {
            Text(rwText("Почувствуй дорогу")).font(.largeTitle.bold())
            Text(rwText("Ответь на вопрос, посмотри проезд и закрепи движение пальцем. Рисование — отдельное упражнение после разбора.")).font(.subheadline)
        }
        Section(learning.library.countryName(settings.country)) {
            if questions.isEmpty { Text(rwText("Сцены для этой страны ещё готовятся.")) }
            else { NavigationLink { BankSession(questions:Array(questions.shuffled().prefix(5)),mode:"interactive") } label: { Label(rwText("5 дорожных ситуаций"),systemImage:"hand.draw.fill") }.disabled(!learning.ready) }
        }
    }.navigationTitle(rwText("Интерактивная практика")) } }
}
struct TracePracticeView:View {
    let trace:SceneTrace
    @State private var points:[RoadPoint]=[]
    @State private var success=false
    @State private var drawing=false
    @State private var feedback:String?
    @State private var guided=false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:20) {
            Text(rwText(trace.roundabout ? "По кругу — по часовой стрелке" : "Закрепи траекторию")).font(.title.bold())
            Text(rwText("Начни с синей точки и закончи у флажка. Новый жест стирает прошлую линию. Это практика движения, без оценки знаний ПДД.")).font(.subheadline)
            GeometryReader { geo in
                Canvas { context,size in
                    let fit=SceneFit(width:size.width,height:size.height)
                    let sx=fit.scale,sy=fit.scale
                    context.translateBy(x:fit.offsetX,y:fit.offsetY)
                    func board(_ p:RoadPoint)->CGPoint { .init(x:p.x*sx,y:p.y*sy) }
                    var road=Path()
                    if trace.roundabout { road.addEllipse(in:CGRect(x:97*sx,y:22*sy,width:130*sx,height:130*sy));context.stroke(road,with:.color(Color.gray.opacity(0.22)),lineWidth:27*sx) }
                    else {
                        road.addRect(CGRect(x:101*sx,y:0,width:118*sx,height:180*sy));road.addRect(CGRect(x:0,y:57*sy,width:320*sx,height:66*sy));context.fill(road,with:.color(Color.gray.opacity(0.18)))
                    }
                    if guided || success {
                        var route=Path();route.addLines(trace.points.map(board));context.stroke(route,with:.color(Color.roadBlue.opacity(0.35)),style:StrokeStyle(lineWidth:6,lineCap:.round,dash:guided ? [6,8] : []))
                    }
                    if let first=trace.points.first { let p=board(first);context.fill(Path(ellipseIn:CGRect(x:p.x-10,y:p.y-10,width:20,height:20)),with:.color(.roadBlue)) }
                    if let end=trace.points.last { let p=board(end);context.stroke(Path(ellipseIn:CGRect(x:p.x-12,y:p.y-12,width:24,height:24)),with:.color(RoadTheme.ink),lineWidth:2);context.draw(Text(Image(systemName:"flag.checkered")).font(.caption).foregroundStyle(RoadTheme.ink),at:p) }
                    var drawn=Path();drawn.addLines(points.map(board));context.stroke(drawn,with:.color(success ? .green : .roadBlue),style:StrokeStyle(lineWidth:5,lineCap:.round,lineJoin:.round))
                }.background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:24))
                .contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0).onChanged { value in
                    guard !success else { return }
                    if !drawing { points=[];feedback=nil;drawing=true }
                    let fit=SceneFit(width:geo.size.width,height:geo.size.height)
                    if let point=fit.source(.init(x:value.location.x,y:value.location.y)),points.count<10000 { points.append(point) }
                }.onEnded { _ in
                    drawing=false
                    success=trace.matches(points);feedback=rwText(success ? "Траектория пройдена" : "Попробуй ещё раз: начни с синей точки и держись дороги.")
                    if success { GameHaptics.success() } else { GameHaptics.warning() }
                })
            }.frame(height:320).accessibilityHidden(true)
            if let feedback { Text(feedback).font(.headline).accessibilityAddTraits(.updatesFrequently) }
            Button(rwText("Начать заново")) { points=[];success=false;feedback=nil;drawing=false }.frame(minHeight:44)
            Button(rwText("Показать путь")) { guided=true }.frame(minHeight:44)
            Text(rwText(trace.roundabout ? "Один полный круг по часовой стрелке, до той же точки." : "Следуй по дороге до флажка." )).font(.footnote).foregroundStyle(RoadTheme.muted)
            if voiceOver { Text(rwText("Рисование необязательно. Правильный проезд доступен в разборе вопроса.")).font(.subheadline) }
            PrimaryButton(title:rwText("Готово")) { dismiss() }
        }.padding(24) }.background(RoadTheme.canvas).navigationTitle(rwText("Практика движения"))
    }
}
