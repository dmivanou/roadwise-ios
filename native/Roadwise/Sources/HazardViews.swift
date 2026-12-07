import SwiftUI

struct HazardHubView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    private var scenarios:[HazardScenario] {
        guard let url=Bundle.main.url(forResource:"hazard-scenes",withExtension:"json"),let data=try? Data(contentsOf:url),let all=try? JSONDecoder().decode([HazardScenario].self,from:data) else { return [] }
        return all.filter { $0.country==settings.country && $0.question(in:learning.library.authoredQuestions(country:settings.country)) != nil }
    }
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:22) {
        Text(learning.library.countryName(settings.country)).font(.subheadline.weight(.semibold)).foregroundStyle(RoadTheme.muted)
        Text(rwText("Заметь опасность")).font(.largeTitle.bold())
        Text(rwText("Наблюдай за сценой. Когда заметишь изменение, нажми кнопку. Затем разбери правило своей страны.")).font(.headline)
        Text(rwText("Авторская тренировка внимания Roadwise. Это не официальный экзамен и не измерение готовности к вождению.")).font(.footnote).foregroundStyle(.secondary)
        ForEach(scenarios) { scenario in if let question=scenario.question(in:learning.library.authoredQuestions(country:settings.country)) {
            NavigationLink { HazardSession(scenario:scenario,question:question) } label: {
                HStack(spacing:16) { Image(systemName:scenario.kind == .fog ? "cloud.fog.fill" : scenario.kind == .pedestrian ? "figure.walk" : "car.rear.fill").font(.title);Text(rwText(scenario.title)).font(.headline);Spacer();Image(systemName:"arrow.right") }.padding(22).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:24))
            }.buttonStyle(RoadPressStyle()).foregroundStyle(RoadTheme.ink)
        } }
    }.padding(20) }.background(RoadTheme.canvas).navigationTitle(rwText("Заметь опасность")).navigationBarTitleDisplayMode(.inline) }
}
private struct HazardSession:View {
    let scenario:HazardScenario
    let question:BankQuestion
    @EnvironmentObject private var learning:LearningModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var run=0
    @State private var stage=0 // ready, watching, cue, review
    @State private var cue=false
    @State private var message=""
    @State private var found=false
    @State private var observation:HazardScenario.Kind?
    private let options:[HazardScenario.Kind]=[.braking,.pedestrian,.fog]
    private func label(_ kind:HazardScenario.Kind)->String { switch kind { case .braking:"Загорелись стоп-сигналы";case .pedestrian:"Пешеход приблизился к дороге";case .fog:"Туман закрыл дорогу" } }
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:20) {
        Text(rwText(scenario.title)).font(.title.bold())
        HazardRoadArt(kind:scenario.kind,left:scenario.country=="GB",cue:cue)
            .frame(height:360).clipShape(RoundedRectangle(cornerRadius:28))
            .accessibilityElement().accessibilityLabel(rwText(cue ? scenario.observation : "Дорога перед началом изменения"))
        Text(rwText("Схематичная тренировка наблюдения. Точные условия вопроса появятся после сцены.")).font(.footnote).foregroundStyle(.secondary)
        if stage==0 { PrimaryButton(title:rwText("Начать наблюдение")) { message="";found=false;observation=nil;cue=false;stage=1;run+=1 } }
        if stage==1 || stage==2 {
            Text(rwText("Следи за изменениями на дороге")).font(.headline)
            PrimaryButton(title:rwText(reduced ? "Следующий кадр" : "Заметил опасность")) {
                if reduced && stage==1 { cue=true;stage=2 }
                else if stage==2 { found=true;stage=3;message="Изменение замечено";GameHaptics.selection() }
                else { message="Пока ничего не изменилось. Продолжай наблюдать." }
            }
        }
        if !message.isEmpty { Text(rwText(message)).font(.headline).foregroundStyle(found ? RoadTheme.success : Color.secondary) }
        if stage==3 {
            Text(rwText("Что изменилось в сцене?")).font(.headline)
            ForEach(options,id:\.self) { kind in
                Button { observation=kind } label: { HStack { Text(rwText(label(kind))).multilineTextAlignment(.leading);Spacer();Image(systemName:observation==kind ? "checkmark.circle.fill" : "circle") }.padding(14).frame(maxWidth:.infinity,minHeight:48).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:18)) }.foregroundStyle(RoadTheme.ink).accessibilityAddTraits(observation==kind ? .isSelected : [])
            }
            if let observation {
                Text(rwText(observation==scenario.kind ? scenario.observation : "Это не то изменение. Посмотри на сцену ещё раз и выбери другой ответ.")).font(.body)
                if observation==scenario.kind {
                    Text(rwText("Следующий вопрос — отдельный пример по правилам этой страны. Его условия могут отличаться от сцены.")).font(.footnote).foregroundStyle(.secondary)
                    Text(rwText(question.original.prompt)).font(.subheadline)
                    NavigationLink { BankSession(questions:[question]) } label: { Label(rwText("Проверить правило в новом примере"),systemImage:"arrow.right").font(.headline).padding(18).frame(maxWidth:.infinity).foregroundStyle(.white).background(RoadTheme.action,in:RoundedRectangle(cornerRadius:20)) }.disabled(!learning.ready)
                }
            }
            Button(rwText("Повторить")) { stage=0;cue=false;message="";run+=1 }.frame(minHeight:44)
        }
    }.padding(20) }.background(RoadTheme.canvas).navigationTitle(rwText("Заметь опасность")).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
    .task(id:run) {
        guard stage==1,!reduced else { return }
        do {
            try await Task.sleep(for:.milliseconds(Int.random(in:2000...3500)))
            guard !Task.isCancelled,phase == .active,stage==1 else { return }
            withAnimation(.easeInOut(duration:0.65)) { cue=true };stage=2
            try await Task.sleep(for:.seconds(5))
            guard !Task.isCancelled,stage==2 else { return }
            stage=3;message="Посмотри, что изменилось"
        } catch {}
    }
    .onDisappear { stage=0;run+=1 }
    .onChange(of:phase) { _,new in if new != .active && (stage==1 || stage==2) { stage=0;cue=false;run+=1;message="Наблюдение приостановлено. Начни заново, когда удобно." } }
    .onChange(of:reduced) { _,_ in stage=0;cue=false;run+=1 }
    }
}
private struct HazardRoadArt:View {
    let kind:HazardScenario.Kind
    let left:Bool
    let cue:Bool
    private var lane:CGFloat { left ? 0.37 : 0.63 }
    var body:some View { GeometryReader { g in
        ZStack {
            Color(red:0.76,green:0.83,blue:0.74)
            Rectangle().fill(Color(red:0.28,green:0.36,blue:0.39)).frame(width:g.size.width*0.58)
            Path { p in p.move(to:CGPoint(x:g.size.width/2,y:0));p.addLine(to:CGPoint(x:g.size.width/2,y:g.size.height)) }.stroke(.white.opacity(0.75),style:StrokeStyle(lineWidth:3,dash:[12,14]))
            ForEach(0..<4) { i in Circle().fill(Color(red:0.33,green:0.54,blue:0.36)).frame(width:32,height:32).shadow(color:.black.opacity(0.15),radius:2,y:4).position(x:i%2==0 ? g.size.width*0.1 : g.size.width*0.9,y:CGFloat(i)*85+35) }
            car(.blue,brake:false).position(x:g.size.width*lane,y:g.size.height*0.82)
            if kind == .braking {
                car(.orange,brake:cue).position(x:g.size.width*lane,y:g.size.height*(cue ? 0.46 : 0.32))
                ForEach(0..<8) { i in Capsule().fill(.white.opacity(0.2)).frame(width:2,height:17).rotationEffect(.degrees(18)).position(x:CGFloat(i+1)*g.size.width/9,y:CGFloat(i%3+1)*70) }
            }
            if kind == .pedestrian {
                Image(systemName:"figure.walk").font(.system(size:36,weight:.bold)).foregroundStyle(Color(red:0.61,green:0.23,blue:0.40)).position(x:g.size.width*(cue ? (left ? 0.25 : 0.75) : (left ? 0.12 : 0.88)),y:g.size.height*0.35)
            }
            if kind == .fog {
                LinearGradient(colors:[.white.opacity(cue ? 0.97 : 0.05),.white.opacity(cue ? 0.7 : 0),.clear],startPoint:.top,endPoint:.bottom)
            }
        }.drawingGroup()
    } }
    private func car(_ color:Color,brake:Bool)->some View { ZStack(alignment:.bottom) {
        RoundedRectangle(cornerRadius:11).fill(color.gradient).frame(width:38,height:68).shadow(color:.black.opacity(0.24),radius:3,y:4)
        RoundedRectangle(cornerRadius:5).fill(.black.opacity(0.6)).frame(width:29,height:22).offset(y:-26)
        HStack { Capsule().fill(brake ? .red : .red.opacity(0.35));Spacer(minLength:17);Capsule().fill(brake ? .red : .red.opacity(0.35)) }.frame(width:32,height:6).shadow(color:brake ? .red : .clear,radius:7).padding(.bottom,4)
    } }
}
