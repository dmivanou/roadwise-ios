import SwiftUI

struct SignReferenceView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @State private var group="signs"
    @State private var search=""
    private var questions:[BankQuestion] { learning.library.authoredQuestions(country:settings.country).filter { q in
        (SignStudyGroup.all.first {$0.id==group}?.includes(q) ?? false) && (search.isEmpty || rwText(q.original.prompt).localizedCaseInsensitiveContains(search) || rwText(q.explanation ?? "").localizedCaseInsensitiveContains(search))
    } }
    var body:some View { ScrollView { LazyVStack(alignment:.leading,spacing:16) {
        Text(rwText("Знаки в контексте")).font(.largeTitle.bold())
        Text(rwText("Условия, исключения и таблички из учебных материалов выбранной страны. Открой пример, затем проверь себя.")).foregroundStyle(.secondary)
        Picker(rwText("Тема"),selection:$group) { ForEach(SignStudyGroup.all) { Text(rwText($0.title)).tag($0.id) } }
        NavigationLink { SimilarSignsView() } label: { Label(rwText("Не перепутай знаки"),systemImage:"rectangle.on.rectangle") }
        if questions.isEmpty {
            if search.isEmpty { ContentUnavailableView(rwText("Примеры по этой теме ещё готовятся."),systemImage:"signpost.right.and.left") }
            else { ContentUnavailableView { Label(rwText("Ничего не найдено"),systemImage:"magnifyingglass") } actions: { Button(rwText("Сбросить поиск")) { search="" } } }
        }
        else {
            Text(rwText("Найдено примеров")+": \(questions.count)").font(.caption).foregroundStyle(.secondary)
            NavigationLink { BankSession(questions:Array(questions.shuffled().prefix(10))) } label: { Label(rwText("Проверить себя"),systemImage:"play.fill") }.buttonStyle(.borderedProminent).disabled(!learning.ready)
            ForEach(questions) { q in NavigationLink { ReferenceQuestionView(question:q) } label: {
                HStack(alignment:.top,spacing:14) { Image(systemName:"signpost.right.fill").foregroundStyle(Color.roadBlue);Text(rwText(q.original.prompt)).font(.headline).multilineTextAlignment(.leading);Spacer();Image(systemName:"chevron.right") }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:20))
            }.buttonStyle(RoadPressStyle()).foregroundStyle(RoadTheme.ink) }
        }
    }.padding(20) }.background(RoadTheme.canvas).searchable(text:$search,prompt:rwText("Поиск")).navigationTitle(rwText("Знаки в контексте")).navigationBarTitleDisplayMode(.inline) }
}
struct ReferenceQuestionView:View {
    let question:BankQuestion
    @EnvironmentObject private var learning:LearningModel
    private var decision:QuestionVisualDecision? { guard let url=Bundle.main.url(forResource:"question-visual-coverage",withExtension:"json"),let data=try? Data(contentsOf:url),let c=try? JSONDecoder().decode(QuestionVisualCoverage.self,from:data) else { return nil };return c.decision(for:question) }
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:22) {
        Text(rwText(question.original.prompt)).font(.title2.bold())
        if let decision { LearningDiagramView(decision:decision,prompt:rwText(question.original.prompt),answer:"",explanation:"") }
        ForEach(question.original.options.filter { question.correct.contains($0.id) }) { option in Label(rwText(option.label),systemImage:"checkmark.circle.fill").font(.headline).foregroundStyle(RoadTheme.success) }
        Text(rwText(question.explanation ?? "")).font(.body)
        if let source=question.sourceURL,let url=URL(string:source) { Link(rwText("Правило и источник"),destination:url) }
        Text(rwText("Авторское занятие Roadwise · категория B")).font(.footnote).foregroundStyle(.secondary)
        NavigationLink { BankSession(questions:[question]) } label: { Label(rwText("Проверить себя"),systemImage:"play.fill") }.buttonStyle(.borderedProminent).disabled(!learning.ready)
    }.padding(24) }.background(RoadTheme.canvas).navigationTitle(rwText("Разбор")) }
}
struct SimilarSignsView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @StateObject private var notebook=NotebookModel()
    private var signs:[AtlasSign] { AtlasSign.entries(country:settings.country,source:learning.library.authoredBank(country:settings.country)?.sourceURL ?? "") }
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:24) {
        Text(rwText("Не перепутай знаки")).font(.largeTitle.bold())
        Text(rwText("Сравни форму и символы. Открой карточку, чтобы разобрать действие знака и условия примера.")).foregroundStyle(.secondary)
        ForEach([0,1],id:\.self) { pair in
            let items=signs.filter { pair==0 ? [.stop,.yield].contains($0.kind) : [.noStopping,.noParking].contains($0.kind) }
            if items.count==2 {
                Text(rwText(pair==0 ? "Сравни: восьмиугольник STOP и перевёрнутый треугольник. Для действия и исключений открой пример своей страны." : "Сравни: две красные диагонали и одна. Остановка и стоянка — разные действия; условия изучай в примере своей страны.")).font(.subheadline)
                HStack(alignment:.top,spacing:12) { ForEach(items) { sign in NavigationLink { SignDetailView(sign:sign,notebook:notebook) } label: { VStack { SignGlyph(sign:sign).frame(height:130);Text(sign.code).font(.caption.monospaced());Text(rwText(sign.title)).font(.headline).multilineTextAlignment(.center) }.padding(14).frame(maxWidth:.infinity).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:24)) }.foregroundStyle(RoadTheme.ink) } } }
        }
    }.padding(20) }.background(RoadTheme.canvas).task { notebook.bind(owner:settings.owner ?? "guest",country:settings.country) } }
}
struct JourneyCollectionView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    var body:some View { ScrollView { LazyVStack(alignment:.leading,spacing:22) {
        Text(rwText("Паспорт путешественника")).font(.largeTitle.bold())
        Text(rwText("Коллекция городов за освоенные занятия. Прогресс восстанавливается из истории обучения в аккаунте.")).foregroundStyle(.secondary)
        ForEach(learning.library.countries.sorted { ($0.country==settings.country ? 0 : 1)<($1.country==settings.country ? 0 : 1) }) { descriptor in
            if let bank=learning.library.authoredBank(country:descriptor.country) {
                let earned=JourneyStop.mastered(bank:bank,results:learning.bankResults).count
                let marks=JourneyStop.thresholds(total:bank.lessons.count)
                VStack(alignment:.leading,spacing:16) {
                    Text(learning.library.countryName(descriptor.country)).font(.title2.bold())
                    ForEach(JourneyStop.stops(country:descriptor.country)) { stop in
                        HStack(spacing:14) {
                            Image(systemName:stop.index==0 ? "map" : earned>=marks[stop.index] ? "checkmark.seal.fill" : "lock.circle").font(.title).foregroundStyle(earned>=marks[stop.index] ? .orange : .secondary)
                            VStack(alignment:.leading) { Text(rwText(stop.city)).font(.headline);Text(rwText(stop.landmark)).font(.caption).foregroundStyle(.secondary) };Spacer()
                            Text(stop.index==0 ? rwText("Старт") : earned>=marks[stop.index] ? rwText("Открыто") : "\(min(earned,marks[stop.index])) / \(marks[stop.index])").font(.caption.monospacedDigit())
                        }.padding(.vertical,4)
                    }
                    NavigationLink { CountryJourneyView(country:descriptor.country) } label: { Label(rwText("Путешествие по стране"),systemImage:"map") }
                }.padding(20).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:26))
            }
        }
    }.padding(20) }.background(RoadTheme.canvas).navigationTitle(rwText("Моя коллекция")).navigationBarTitleDisplayMode(.inline) }
}
