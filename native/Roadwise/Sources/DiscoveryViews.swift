import SwiftUI

@MainActor final class NotebookModel:ObservableObject {
    @Published private(set) var value=DrivingNotebook()
    @Published private(set) var loaded=false
    @Published var error:String?
    private(set) var owner="",country=""
    private let store=DrivingNotebookStore()
    func bind(owner:String,country:String) {
        self.owner=owner;self.country=country;loaded=false;value=DrivingNotebook();error=nil
        do { value=try store.load(owner:owner,country:country);loaded=true } catch { self.error=rwText("Не удалось загрузить записи. Попробуй ещё раз.") }
    }
    func update(_ change:(inout DrivingNotebook)->Void)->Bool {
        guard loaded else { return false }
        do { var next=try store.load(owner:owner,country:country);change(&next);try store.save(next,owner:owner,country:country);value=next;error=nil;return true }
        catch { self.error=rwText("Не удалось сохранить. Попробуй ещё раз.");return false }
    }
}

struct DiscoveryLinks:View {
    var body:some View {
        NavigationLink { SituationStudioView() } label: { Label(rwText("Дорожные ситуации"),systemImage:"car.side.front.open") }
        NavigationLink { HazardHubView() } label: { Label(rwText("Заметь опасность"),systemImage:"eye.trianglebadge.exclamationmark") }
        NavigationLink { JourneyCollectionView() } label: { Label(rwText("Моя коллекция"),systemImage:"seal") }
        NavigationLink { SignAtlasView() } label: { Label(rwText("Атлас знаков"),systemImage:"signpost.right.and.left") }
        NavigationLink { DrivingSchoolView() } label: { Label(rwText("Моя автошкола"),systemImage:"steeringwheel") }
        NavigationLink { CountryJourneyView() } label: { Label(rwText("Путешествие по стране"),systemImage:"map") }
        NavigationLink { CountryCompareView() } label: { Label(rwText("Правила двух стран"),systemImage:"arrow.left.arrow.right") }
    }
}
struct JourneyEntry:View {
    var country:String?=nil
    var body:some View { NavigationLink { CountryJourneyView(country:country) } label: {
        HStack(spacing:14) { Image(systemName:"map.fill").font(.title2);VStack(alignment:.leading,spacing:4) { Text(rwText("Путешествие по стране")).font(.headline);Text(rwText("Новые города за освоенные темы")).font(.caption).foregroundStyle(.secondary) };Spacer();Image(systemName:"chevron.right").font(.caption) }.padding(18).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22))
    }.buttonStyle(RoadPressStyle()) }
}
struct SignGlyph:View {
    let sign:AtlasSign
    var body:some View {
        Canvas { context,size in
            let s=min(size.width,size.height),cx=size.width/2,cy=size.height/2,r=s*0.39
            let rect=CGRect(x:cx-r,y:cy-r,width:r*2,height:r*2)
            switch sign.kind {
            case .stop:
                var path=Path()
                for i in 0..<8 { let a=Double(i)*Double.pi/4+Double.pi/8;let p=CGPoint(x:cx+r*cos(a),y:cy+r*sin(a));if i==0 { path.move(to:p) } else { path.addLine(to:p) } };path.closeSubpath()
                context.fill(path,with:.color(.red));context.stroke(path,with:.color(.white),lineWidth:3)
                context.draw(Text("STOP").font(.system(size:s*0.22,weight:.black)).foregroundStyle(.white),at:CGPoint(x:cx,y:cy))
            case .yield:
                var path=Path();path.move(to:CGPoint(x:cx-r,y:cy-r*0.7));path.addLine(to:CGPoint(x:cx+r,y:cy-r*0.7));path.addLine(to:CGPoint(x:cx,y:cy+r));path.closeSubpath()
                context.fill(path,with:.color(sign.country == "PL" ? .yellow : .white));context.stroke(path,with:.color(.red),style:StrokeStyle(lineWidth:s*0.07,lineJoin:.round))
                if sign.country == "GB" { context.draw(Text("GIVE\nWAY").font(.system(size:s*0.13,weight:.bold)).foregroundStyle(.black),at:CGPoint(x:cx,y:cy)) }
            case .noEntry:
                context.fill(Path(ellipseIn:rect),with:.color(.red));context.fill(Path(CGRect(x:cx-r*0.7,y:cy-r*0.15,width:r*1.4,height:r*0.3)),with:.color(.white))
            case .noStopping,.noParking:
                context.fill(Path(ellipseIn:rect),with:.color(.blue));context.stroke(Path(ellipseIn:rect),with:.color(.red),lineWidth:s*0.065)
                var line=Path();line.move(to:CGPoint(x:cx-r*0.7,y:cy-r*0.7));line.addLine(to:CGPoint(x:cx+r*0.7,y:cy+r*0.7))
                if sign.kind == .noStopping { line.move(to:CGPoint(x:cx+r*0.7,y:cy-r*0.7));line.addLine(to:CGPoint(x:cx-r*0.7,y:cy+r*0.7)) }
                context.stroke(line,with:.color(.red),lineWidth:s*0.06)
            case .priority:
                var path=Path();path.move(to:CGPoint(x:cx,y:cy-r));path.addLine(to:CGPoint(x:cx+r,y:cy));path.addLine(to:CGPoint(x:cx,y:cy+r));path.addLine(to:CGPoint(x:cx-r,y:cy));path.closeSubpath()
                context.fill(path,with:.color(.yellow));context.stroke(path,with:.color(.white),lineWidth:s*0.045);context.stroke(path,with:.color(.gray),lineWidth:1)
            }
        }.accessibilityHidden(true)
    }
}
struct SignAtlasView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @StateObject private var notebook=NotebookModel()
    @State private var search=""
    @State private var favorites=false
    @State private var quiz=false
    private var code:String { notebook.country.isEmpty ? settings.country : notebook.country }
    private var signs:[AtlasSign] { AtlasSign.entries(country:code,source:learning.library.authoredBank(country:code)?.sourceURL ?? "") }
    private var filtered:[AtlasSign] { signs.filter { (!favorites || notebook.value.favorites.contains($0.id)) && (search.isEmpty || rwText($0.title).localizedCaseInsensitiveContains(search) || $0.code.localizedCaseInsensitiveContains(search)) } }
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:20) {
            Text(learning.library.countryName(code)).font(.title2.bold())
            Text(rwText("Базовые знаки. Полный каталог и исключения смотри в первоисточнике.")).font(.footnote).foregroundStyle(.secondary)
            NavigationLink { SignReferenceView() } label: { Label(rwText("Знаки в контексте"),systemImage:"books.vertical") }
            Toggle(rwText("Только избранное"),isOn:$favorites)
            Button { quiz=true } label: { Label(rwText("Узнать знак"),systemImage:"rectangle.on.rectangle.angled").font(.headline).frame(maxWidth:.infinity,minHeight:52) }.buttonStyle(.borderedProminent).disabled(filtered.isEmpty)
            if filtered.isEmpty {
                if favorites && search.isEmpty { ContentUnavailableView { Label(rwText("Пока нет избранных знаков"),systemImage:"star") } description: { Text(rwText("Открой знак и нажми звезду, чтобы сохранить его.")) } actions: { Button(rwText("Показать все")) { favorites=false }.frame(minHeight:44) } }
                else { ContentUnavailableView.search(text:search) }
            }
            LazyVGrid(columns:[GridItem(.adaptive(minimum:145))],spacing:16) { ForEach(filtered) { sign in
                NavigationLink { SignDetailView(sign:sign,notebook:notebook) } label: { VStack(spacing:8) {
                    SignGlyph(sign:sign).frame(height:105);Text(sign.code).font(.caption.monospaced()).foregroundStyle(.secondary);Text(rwText(sign.title)).font(.subheadline.weight(.semibold)).multilineTextAlignment(.center).frame(maxWidth:.infinity,minHeight:48)
                    if notebook.value.favorites.contains(sign.id) { Image(systemName:"star.fill").foregroundStyle(RoadTheme.warning) }
                }.padding(14).frame(maxWidth:.infinity).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22)) }.buttonStyle(RoadPressStyle()).foregroundStyle(RoadTheme.ink)
            } }
            if let error=notebook.error { Notice(text:error);Button(rwText("Повторить загрузку")) { bind() } }
        }.padding(20) }.background(RoadTheme.canvas).searchable(text:$search,prompt:rwText("Поиск"))
        .navigationTitle(rwText("Атлас знаков")).navigationBarTitleDisplayMode(.inline)
        .task { if notebook.country.isEmpty { bind() } }
        .sheet(isPresented:$quiz) { NavigationStack { SignFlashcards(signs:filtered) } }
    }
    private func bind() { notebook.bind(owner:settings.owner ?? "guest",country:settings.country) }
}
struct SignDetailView:View {
    let sign:AtlasSign
    @ObservedObject var notebook:NotebookModel
    @EnvironmentObject private var learning:LearningModel
    private var questions:[BankQuestion] {
        guard let url=Bundle.main.url(forResource:"question-visual-coverage",withExtension:"json"),let data=try? Data(contentsOf:url),let coverage=try? JSONDecoder().decode(QuestionVisualCoverage.self,from:data) else { return [] }
        return learning.library.authoredQuestions(country:sign.country).filter { coverage.decision(for:$0)?.diagram?.variant==sign.kind }
    }
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:22) {
        SignGlyph(sign:sign).frame(height:220).frame(maxWidth:.infinity).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:28))
        Text(rwText(sign.title)).font(.title.bold());Text(sign.code).font(.headline.monospaced()).foregroundStyle(.secondary)
        Button { _=notebook.update { if $0.favorites.contains(sign.id) { $0.favorites.remove(sign.id) } else { $0.favorites.insert(sign.id) } } } label: { Label(rwText("Избранное"),systemImage:notebook.value.favorites.contains(sign.id) ? "star.fill" : "star") }.disabled(!notebook.loaded).frame(minHeight:44)
        Text(rwText("Что делать водителю")).font(.title3.bold())
        if let q=questions.first {
            Text(rwText(q.original.prompt)).font(.headline)
            Text(rwText(q.explanation ?? "")).font(.body)
            Text(rwText("Разобранный пример. Условия и исключения действия знака смотри в первоисточнике.")).font(.footnote).foregroundStyle(RoadTheme.muted)
        } else { Notice(text:rwText("Пояснение действия этого знака ещё не подготовлено. Открой первоисточник ниже.")) }
        Text(rwText("Базовые знаки. Полный каталог и исключения смотри в первоисточнике.")).font(.footnote).foregroundStyle(.secondary)
        if let url=URL(string:sign.source) { Link(rwText("Правило и источник"),destination:url) }
        if !questions.isEmpty { NavigationLink { BankSession(questions:questions) } label: { Label(rwText("Тренировка"),systemImage:"play.fill") }.disabled(!learning.ready) }
        if let error=notebook.error { Notice(text:error) }
    }.padding(24) }.background(RoadTheme.canvas).navigationTitle(rwText("Атлас знаков")) }
}
struct SignFlashcards:View {
    let signs:[AtlasSign]
    @State private var index=0
    @State private var revealed=false
    @State private var known=0
    @State private var missed:[AtlasSign]=[]
    @State private var queue:[AtlasSign]=[]
    @State private var started=false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View { ScrollView { VStack(spacing:24) {
        if index<queue.count {
            Text("\(index+1) / \(queue.count)").font(.headline.monospacedDigit())
            Text(rwText("Как называется этот знак?")).font(.title2.bold())
            SignGlyph(sign:queue[index]).frame(height:230).accessibilityElement().accessibilityLabel(queue[index].code)
            if revealed { Text(rwText(queue[index].title)).font(.title2.bold()).multilineTextAlignment(.center).transition(.opacity) }
            Spacer()
            if !revealed { PrimaryButton(title:rwText("Показать ответ")) { withAnimation(reduced ? nil : .easeOut(duration:0.18)) { revealed=true } } }
            else { HStack { Button(rwText("Не помню")) { missed.append(queue[index]);index+=1;revealed=false }.frame(minWidth:44,minHeight:44);Spacer();Button(rwText("Помню")) { known+=1;index+=1;revealed=false;GameHaptics.selection() }.frame(minWidth:44,minHeight:44).buttonStyle(.borderedProminent) }.frame(minHeight:48) }
        } else {
            Image(systemName:"checkmark.seal.fill").font(.system(size:64)).foregroundStyle(RoadTheme.success)
            Text("\(known) / \(queue.count)").font(.largeTitle.bold());Text(rwText("Самооценка. Результат не меняет учебный прогресс.")).foregroundStyle(.secondary)
            PrimaryButton(title:rwText("Готово")) { dismiss() }
            if !missed.isEmpty { Button(rwText("Повторить незнакомые знаки")) { queue=missed;missed=[];index=0;known=0;revealed=false }.buttonStyle(.bordered) }
        }
    }.padding(24) }.background(RoadTheme.canvas).navigationTitle(rwText("Узнать знак")).onAppear { if !started { queue=signs;started=true } }.toolbar { ToolbarItem(placement:.cancellationAction) { Button(rwText("Закрыть")) { dismiss() } } } }

}

struct DrivingSchoolView:View {
    @EnvironmentObject private var settings:SettingsModel
    @StateObject private var notebook=NotebookModel()
    @State private var editing:DrivingNote?
    @State private var deletion:DrivingNote?
    @EnvironmentObject private var learning:LearningModel
    private var learningCountry:String { learning.library.countryName(notebook.country.isEmpty ? settings.country : notebook.country) }
    private let levels=["Ещё учусь","С подсказкой","Самостоятельно"]
    var body:some View {
        List {
            Section {
                Text(learningCountry).font(.subheadline).foregroundStyle(RoadTheme.muted)
                Button { editing=DrivingNote() } label: { Label(rwText("Записать после вождения"),systemImage:"square.and.pencil") }.disabled(!notebook.loaded || notebook.value.notes.count>=1000)
                if let appointment=notebook.value.appointments.filter({!$0.completed && $0.date>Date()}).sorted(by:{$0.date<$1.date}).first {
                    NavigationLink { DrivingCalendarView(notebook:notebook) } label: { VStack(alignment:.leading,spacing:5) { Text(rwText("Ближайшее вождение")).font(.caption);Text(appointment.date,format:.dateTime.day().month().hour().minute()).font(.headline);if !appointment.focus.isEmpty { Text(appointment.focus).font(.subheadline) } } }
                }
                NavigationLink { StudySettingsView() } label: { Label(rwText("Дата экзамена и цель"),systemImage:"calendar") }
                NavigationLink { DrivingCalendarView(notebook:notebook) } label: { Label(rwText("Календарь занятий"),systemImage:"calendar.badge.clock") }
                NavigationLink { NotebookCloudView(notebook:notebook) } label: { Label(rwText("Облачные записи"),systemImage:"icloud") }
            }
            Section(rwText("Навыки вождения")) {
                DisclosureGroup(rwText("Оценить навыки")) {
                ForEach(DrivingNotebook.skillNames,id:\.self) { skill in
                    Picker(rwText(skill),selection:Binding(get:{notebook.value.skills[skill] ?? -1},set:{ v in _=notebook.update { if v<0 { $0.skills.removeValue(forKey:skill) } else { $0.skills[skill]=v } } })) { Text(rwText("Не оценивал")).tag(-1);ForEach(0..<3) { i in Text(rwText(levels[i])).tag(i) } }.disabled(!notebook.loaded)
                }
                }
                Text(rwText("Самооценка. Результат не меняет учебный прогресс.")).font(.footnote).foregroundStyle(.secondary)
            }
            Section(rwText("Вопросы инструктору")) {
                let questions=notebook.value.notes.filter { !$0.question.isEmpty && !$0.answered }
                if questions.isEmpty { Text(rwText("Добавь вопрос в заметку после вождения.")).foregroundStyle(.secondary) }
                ForEach(questions) { note in Button { editing=note } label: { Label(note.question,systemImage:"bubble.left.and.bubble.right").multilineTextAlignment(.leading) } }
            }
            Section(rwText("Заметки после вождения")) {
                if notebook.value.notes.isEmpty { Text(rwText("Сохрани, что получилось и что хочешь повторить.")).foregroundStyle(.secondary) }
                ForEach(notebook.value.notes.sorted { $0.date>$1.date }) { note in
                    Button { editing=note } label: { VStack(alignment:.leading,spacing:7) {
                        HStack { Text(note.date,style:.date);Spacer();Text(rwText("\(note.minutes) мин")).monospacedDigit() }.font(.caption).foregroundStyle(.secondary)
                        Text(note.text.isEmpty ? note.question : note.text).lineLimit(3).foregroundStyle(RoadTheme.ink)
                        if note.answered { Label(rwText("Обсудили с инструктором"),systemImage:"checkmark.bubble").font(.caption).foregroundStyle(RoadTheme.success) }
                    }.padding(.vertical,6) }.swipeActions { Button(role:.destructive) { deletion=note } label: { Label(rwText("Удалить"),systemImage:"trash") } }
                }
            }
            if let error=notebook.error { Section { Notice(text:error);Button(rwText("Повторить загрузку")) { bind() } } }
        }.navigationTitle(rwText("Моя автошкола"))
        .task { if notebook.country.isEmpty { bind() } }
        .sheet(item:$editing) { note in NavigationStack { DrivingNoteEditor(initial:note,notebook:notebook) } }
        .confirmationDialog(rwText("Удалить запись?"),isPresented:Binding(get:{deletion != nil},set:{if !$0 {deletion=nil}}),titleVisibility:.visible) {
            Button(rwText("Удалить"),role:.destructive) { if let id=deletion?.id { _=notebook.update { $0.notes.removeAll {$0.id==id} } };deletion=nil }
        }
    }
    private func bind() { notebook.bind(owner:settings.owner ?? "guest",country:settings.country) }
}
struct DrivingNoteEditor:View {
    @State private var note:DrivingNote
    let initial:DrivingNote
    @State private var confirmExit=false
    @ObservedObject var notebook:NotebookModel
    @Environment(\.dismiss) private var dismiss
    init(initial:DrivingNote,notebook:NotebookModel) { _note=State(initialValue:initial);self.initial=initial;self.notebook=notebook }
    var body:some View { Form {
        Section { DatePicker(rwText("Дата"),selection:$note.date,in:...Date(),displayedComponents:.date);Stepper(rwText("\(note.minutes) мин"),value:$note.minutes,in:5...240,step:5) }
        Section(rwText("Что получилось и что повторить")) { TextEditor(text:$note.text).frame(minHeight:120).accessibilityLabel(rwText("Что получилось и что повторить"));Text("\(note.text.count) / 4000").font(.caption).foregroundStyle(note.text.count>4000 ? .red : .secondary) }
        Section(rwText("Вопрос инструктору")) { TextField(rwText("Вопрос инструктору"),text:$note.question,axis:.vertical);Text("\(note.question.count) / 1000").font(.caption).foregroundStyle(note.question.count>1000 ? .red : .secondary);Toggle(rwText("Обсудили с инструктором"),isOn:$note.answered).disabled(note.question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) }
        if !canSave { Text(rwText(note.text.count>4000 || note.question.count>1000 ? "Сократи текст до указанного лимита" : "Добавь заметку или вопрос инструктору, чтобы сохранить запись")).font(.footnote).foregroundStyle(RoadTheme.muted) }
        if let error=notebook.error { Notice(text:error) }
    }.navigationTitle(rwText("Запись после вождения")).toolbar {
        ToolbarItem(placement:.cancellationAction) { Button(rwText("Отмена")) { if dirty { confirmExit=true } else { dismiss() } } }
        ToolbarItem(placement:.confirmationAction) { Button(rwText("Сохранить")) { save() }.disabled(!canSave) }
    }.interactiveDismissDisabled(dirty)
        .confirmationDialog(rwText("Сохранить изменения?"),isPresented:$confirmExit,titleVisibility:.visible) {
            Button(rwText("Сохранить")) { save() }.disabled(!canSave)
            Button(rwText("Не сохранять"),role:.destructive) { dismiss() }
            Button(rwText("Продолжить редактирование"),role:.cancel) {}
        } }
    private var dirty:Bool { note != initial }
    private var canSave:Bool { note.valid && (!note.text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || !note.question.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty) }
    private func save() {
        guard canSave else { return }
        var trimmed=note;trimmed.text=note.text.trimmingCharacters(in:.whitespacesAndNewlines);trimmed.question=note.question.trimmingCharacters(in:.whitespacesAndNewlines)
        if notebook.update({ value in
            if let i=value.notes.firstIndex(where:{$0.id==trimmed.id}) { value.notes[i]=trimmed } else { value.notes.append(trimmed) }
            if let id=trimmed.appointmentID,let i=value.appointments.firstIndex(where:{$0.id==id}) { value.appointments[i].completed=true }
        }) { dismiss() }
    }

}

struct SituationStudioView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @State private var filter="all"
    private static let scenes:QuestionVisualCatalogue? = load("question-scenes")
    private static let coverage:QuestionVisualCoverage? = load("question-visual-coverage")
    private static func load<T:Decodable>(_ name:String)->T? { guard let url=Bundle.main.url(forResource:name,withExtension:"json"),let data=try? Data(contentsOf:url) else { return nil };return try? JSONDecoder().decode(T.self,from:data) }
    private var questions:[BankQuestion] { learning.library.authoredQuestions(country:settings.country).filter { q in
        if let scene=Self.scenes?.scene(for:q) { return filter == "all" || (filter == "turn" ? [.leftTurn,.rightFirst,.laneChange].contains(scene.kind) : [.redSignal,.gateClosing,.pedestrianCrossing,.crosswalkDistance].contains(scene.kind)) }
        let feature=Self.coverage?.decision(for:q)?.diagram?.britishFeature
        return filter != "safety" && (feature == .roundabout || feature == .miniRoundabout)
    } }
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:22) {
        Text(learning.library.countryName(settings.country)).font(.subheadline).foregroundStyle(RoadTheme.muted)
        NavigationLink { HazardHubView() } label: { Label(rwText("Заметь опасность"),systemImage:"eye") }
        Text(rwText("Ответь на вопрос, посмотри проезд и закрепи движение пальцем. Рисование — отдельное упражнение после разбора.")).foregroundStyle(.secondary)
        Picker(rwText("Тема"),selection:$filter) { Text(rwText("Все")).tag("all");Text(rwText("Манёвры")).tag("turn");Text(rwText("Безопасность")).tag("safety") }.pickerStyle(.segmented)
        if questions.isEmpty { ContentUnavailableView(rwText("Сцены для этой страны ещё готовятся."),systemImage:"road.lanes") }
        else {
            NavigationLink { BankSession(questions:Array(questions.shuffled().prefix(5)),mode:"interactive") } label: { Label(rwText("5 дорожных ситуаций"),systemImage:"play.fill").font(.headline).padding(18).frame(maxWidth:.infinity).background(RoadTheme.action,in:RoundedRectangle(cornerRadius:18)).foregroundStyle(.white) }.disabled(!learning.ready)
            ForEach(questions) { q in NavigationLink { BankSession(questions:[q],mode:"interactive") } label: {
                HStack(spacing:16) { Image(systemName:"car.side.fill").font(.title2).foregroundStyle(Color.roadBlue);Text(rwText(q.original.prompt)).font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading);Spacer();Image(systemName:"chevron.right").font(.caption) }.padding(18).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:20))
            }.buttonStyle(RoadPressStyle()).foregroundStyle(RoadTheme.ink).disabled(!learning.ready) }
        }
        if settings.country == "DE" {
            NavigationLink { ExerciseSession(exercises:learning.library.curriculum.exercises.filter { $0.kind == "order" || $0.kind == "draw" },kind:"review",lesson:nil,title:rwText("Практика движения")) } label: { Label(rwText("Порядок проезда и траектории"),systemImage:"hand.draw") }.disabled(!learning.ready)
        }
    }.padding(20) }.background(RoadTheme.canvas).navigationTitle(rwText("Дорожные ситуации")).navigationBarTitleDisplayMode(.inline) }
}

struct CountryCompareView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @State private var from:String
    @State private var to:String
    @State private var topic="speed"
    private let themes=ComparisonTheme.all
    init(from:String="DE",to:String="") { _from=State(initialValue:from);_to=State(initialValue:to) }
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:22) {
        Text(rwText("Правила двух стран")).font(.title2.bold())
        countryPicker(rwText("Знакомая страна"),selection:$from)
        countryPicker(rwText("Новая страна"),selection:$to)
        Text(rwText("Сравни условия примеров. Это не полный список различий между странами.")).font(.footnote).foregroundStyle(.secondary)
        if from==to { Text(rwText("Выбери две разные страны.")).foregroundStyle(.secondary) }
        else {
            HStack(alignment:.top,spacing:12) { sideCard(from);sideCard(to) }
            Picker(rwText("Тема"),selection:$topic) { ForEach(themes) { item in Text(rwText(item.title)).tag(item.id) } }
            ForEach([from,to],id:\.self) { country in
                VStack(alignment:.leading,spacing:14) {
                    Text(learning.library.countryName(country)).font(.title2.bold())
                    let allSamples=themes.first(where:{$0.id==topic})?.questions(learning.library.authoredQuestions(country:country)) ?? []
                    let samples=Array(allSamples.prefix(3))
                    if samples.isEmpty { Text(rwText("Примеры по этой теме ещё готовятся.")).foregroundStyle(.secondary) }
                    ForEach(samples) { q in
                        VStack(alignment:.leading,spacing:8) { Text(rwText(q.original.prompt)).font(.headline);Text(rwText(q.explanation ?? q.original.options.filter { q.correct.contains($0.id) }.map(\.label).joined(separator:" "))).font(.subheadline);if let source=q.sourceURL,let url=URL(string:source) { Link(rwText("Правило и источник"),destination:url).font(.caption) } }.padding(.vertical,6)
                    }
                    if allSamples.count>3 { DisclosureGroup(rwText("Все")) { ForEach(allSamples.dropFirst(3)) { q in NavigationLink { ReferenceQuestionView(question:q) } label: { Text(rwText(q.original.prompt)).font(.subheadline).padding(.vertical,8) } } } }
                    if !samples.isEmpty { NavigationLink { BankSession(questions:Array(allSamples.shuffled().prefix(10))) } label: { Label(rwText("Тренировка"),systemImage:"play.fill") }.disabled(!learning.ready) }
                }.padding(20).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:24))
            }
            if to != settings.country { Button(rwText("Учиться в выбранной стране")) { settings.selectCountry(to);GameHaptics.selection() }.buttonStyle(.borderedProminent).frame(minHeight:48) }
        }
    }.padding(20) }.background(RoadTheme.canvas).navigationTitle(rwText("Правила двух стран")).navigationBarTitleDisplayMode(.inline)
    .onAppear { if to.isEmpty { to=settings.country == from ? "GB" : settings.country } } }
    private func countryPicker(_ title:String,selection:Binding<String>)->some View { Picker(title,selection:selection) { ForEach(learning.library.countries) { c in Text(rwText(c.name)).tag(c.country) } } }
    private func sideCard(_ country:String)->some View { VStack(alignment:.leading,spacing:10) {
        CountryLandscape(country:country,height:85,animated:false).clipShape(RoundedRectangle(cornerRadius:14))
        Text(learning.library.countryName(country)).font(.headline)
        Text(rwText(learning.library.countries.first(where:{$0.country==country})?.drivingSide == "left" ? "Левостороннее движение" : "Правостороннее движение")).font(.subheadline)
    }.frame(maxWidth:.infinity,alignment:.leading) }
}

