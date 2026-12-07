import SwiftUI

struct LessonView: View {
    let lesson: Lesson
    @EnvironmentObject private var learning: LearningModel
    @State private var page = 0
    @State private var owner:String?
    @State private var checkpointError:String?
    @State private var showSources = false
    var body: some View {
        LessonTier(free:learning.library.curriculum.lessons.first?.id==lesson.id) {
        Group {
            if !learning.allowed(lesson.sourceIds) { ReviewGate() }
            else {
                GeometryReader { geometry in
                    ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment:.leading,spacing:16) {
                            HStack {
                                Text(rwText("ТЕОРИЯ")).font(.caption.weight(.bold)).tracking(2).foregroundStyle(Color.roadBlue)
                                Spacer()
                                Text("\(page+1) / \(lesson.theory.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }.id("legacy-theory-top")
                            ScenePanel(kind:lesson.scene, height:max(300,min(460,geometry.size.height * 0.57)),prompt:rwText(lesson.theory[page]))
                            VStack(alignment:.leading,spacing:10) {
                                if page == 0 {
                                    Text(lesson.term).font(.title3.bold())
                                    Text(rwText(lesson.termRu)).font(.subheadline).foregroundStyle(RoadTheme.muted)
                                }
                                if let checkpointError { Notice(text:checkpointError) }
                                Text(rwText(lesson.theory[page])).font(.body).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                                Button(rwText("Правило и источник")) { showSources = true }.font(.subheadline).frame(minHeight:44)
                            }.padding(18).frame(maxWidth:.infinity,alignment:.leading)
                                .background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:24))
                        }.padding(.horizontal,16).padding(.vertical,12)
                    }.onChange(of:page) { _,_ in proxy.scrollTo("legacy-theory-top",anchor:.top) }
                    }
                }.safeAreaInset(edge:.bottom) {
                    VStack {
                        if page>0 { Button(rwText("Предыдущий шаг")) { page-=1 }.frame(minHeight:44) }
                        if page+1 < lesson.theory.count { PrimaryButton(title:rwText("Дальше")) { page += 1 } }
                        else { NavigationLink { ExerciseSession(exercises:lesson.exercises,kind:"lesson",lesson:lesson.id,title:lesson.title) } label: { HStack { Text(rwText("Попробовать на дороге")).fontWeight(.semibold); Spacer(); Image(systemName:"arrow.right") }.padding(17).frame(maxWidth:.infinity) }.buttonStyle(.borderedProminent).buttonBorderShape(.roundedRectangle(radius:20)) }
                    }.padding(.horizontal,24).padding(.vertical,12).background(.bar)
                }
            }
        }.background(RoadTheme.canvas).navigationTitle(rwText(lesson.title)).navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .sheet(isPresented:$showSources) { NavigationStack { SourcesView(ids:lesson.sourceIds) } }
        }
        .task { owner=learning.accountKey;if let d=learning.roadDraft(exerciseIDs:lesson.exercises.map(\.id),kind:"lesson",lesson:lesson.id),d.lesson==lesson.id,let page=d.theoryPage { self.page=page };persist() }
        .onChange(of:page) { _,_ in persist() }
    }
    private func persist() {
        guard owner==learning.accountKey,!learning.summary.completed.contains(lesson.id) else { return }
        if let d=learning.roadDraft(exerciseIDs:lesson.exercises.map(\.id),kind:"lesson",lesson:lesson.id),d.lesson==lesson.id,d.theoryPage==nil { return }
        var d=RoadLessonDraft(id:learning.roadDraft(exerciseIDs:lesson.exercises.map(\.id),kind:"lesson",lesson:lesson.id)?.id ?? UUID().uuidString,owner:learning.accountKey,version:learning.library.curriculum.version,kind:"lesson",title:lesson.title,lesson:lesson.id,exerciseIDs:lesson.exercises.map(\.id));d.theoryPage=page
        do { try learning.saveRoadDraft(d);checkpointError=nil } catch { checkpointError=rwText(error.localizedDescription) }
    }
}
/// Both sizes use the same road coordinates and answer state.
struct ScenePanel: View {
    let kind: String
    var hideOther = false
    var drawing = false
    var replay = 0
    var mistake = false
    var reset = 0
    var height: CGFloat
    var allowReplay: Bool
    var prompt: String
    @Binding var points: [RoadPoint]
    @State private var expanded = false
    @State private var visible = false
    init(kind: String, hideOther: Bool = false, drawing: Bool = false, replay: Int = 0, mistake: Bool = false, reset: Int = 0, height: CGFloat, allowReplay: Bool = true, prompt: String = "", points: Binding<[RoadPoint]> = .constant([])) {
        self.kind = kind; self.hideOther = hideOther; self.drawing = drawing
        self.replay = replay; self.mistake = mistake; self.reset = reset; self.height = height; self.allowReplay = allowReplay; self.prompt = prompt; self._points = points
    }
    var body: some View {
        ZStack(alignment:.topTrailing) {
            if visible && !expanded {
                RoadView(kind:kind,hideOther:hideOther,drawing:drawing,replay:replay,mistake:mistake,reset:reset,drawn:points) { points = $0 }
            }
            Button { expanded = true } label: {
                Image(systemName:"arrow.up.left.and.arrow.down.right").font(.body.weight(.semibold))
                    .frame(width:44,height:44).background(.regularMaterial,in:Circle())
            }.buttonStyle(.plain).accessibilityLabel(rwText("Раскрыть дорожную схему")).padding(10)
        }.frame(height:height)
            .onAppear { visible = true }
            .onDisappear { visible = false }
            .fullScreenCover(isPresented:$expanded) {
                ExpandedRoadScene(kind:kind,hideOther:hideOther,drawing:drawing,allowReplay:allowReplay,prompt:prompt,points:$points)
            }
    }
}
private struct ExpandedRoadScene: View {
    let kind: String
    let hideOther, drawing, allowReplay: Bool
    let prompt: String
    @Binding var points: [RoadPoint]
    @Environment(\.dismiss) private var dismiss
    @State private var replay = 0
    @State private var reset = 0
    var body: some View {
        VStack(spacing:16) {
            HStack {
                Text(drawing ? rwText("Нарисуй маршрут") : rwText("Дорожная ситуация")).font(.headline)
                Spacer()
                Button { dismiss() } label: { Image(systemName:"xmark").frame(width:44,height:44).background(RoadTheme.surface,in:Circle()) }
                    .accessibilityLabel(rwText("Вернуться к уроку"))
            }
            if !prompt.isEmpty { ScrollView { Text(prompt).font(.body).fixedSize(horizontal:false,vertical:true).frame(maxWidth:.infinity,alignment:.leading) }.frame(maxHeight:160) }
            GeometryReader { geometry in
                // A square board grows to the full available width without cropping side approaches.
                RoadView(kind:kind,hideOther:hideOther,drawing:drawing,replay:replay,reset:reset,drawn:points) { points = $0 }
                    .frame(height:min(geometry.size.height,geometry.size.width * 1.15))
                    .frame(maxHeight:.infinity)
            }
            Text(drawing ? rwText("Проведи путь от синей машины. Он сохранится при возврате к заданию.") : rwText("А — синяя машина · Б — оранжевая") + (kind == "three" ? rwText(" · В — зелёная") : ""))
                .font(.subheadline).foregroundStyle(RoadTheme.muted).frame(maxWidth:.infinity,alignment:.leading)
            if drawing {
                Button(rwText("Стереть маршрут")) { points = []; reset += 1 }.frame(minHeight:44).disabled(points.isEmpty)
                PrimaryButton(title:rwText("Вернуться к ответу"),symbol:"checkmark") { dismiss() }
            } else if allowReplay {
                PrimaryButton(title:rwText("Показать правильный проезд"),symbol:"play.fill") { replay += 1 }
            }
        }.padding(16).background(RoadTheme.canvas)
    }
}

struct ReviewGate: View {
    var body: some View { ContentUnavailableView { Label(rwText("Материал на проверке"),systemImage:"doc.badge.clock") } description: { Text(rwText("Текст первоисточника изменился. Урок откроется после проверки объяснений и ответов.")) } actions: { NavigationLink(rwText("Посмотреть источник")) { SourcesView() } } }
}
struct ExerciseSession: View {
    let exercises: [Exercise]
    let kind: String
    let lesson: String?
    let title: String
    @State private var draftID=UUID().uuidString
    @State private var index = 0
    @State private var outcomes: [Outcome] = []
    @State private var finished = false
    @State private var saved = false
    @State private var gainedXP = 0
    @State private var reviewAttempt: Bool = false
    @State private var saveError: String?
    @State private var confirmExit = false
    @State private var checkpointOwner:String?
    @State private var restored=false
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var learning: LearningModel
    @EnvironmentObject private var auth: AuthModel
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Group {
            if finished {
                ScrollView { VStack(spacing:24) {
                    LessonFinishHeader(score:outcomes.filter(\.correct).count,total:exercises.count,country:"DE")
                    Text(outcomes.allSatisfy(\.correct) ? rwText("Все ответы верны") : rwText("Есть вопросы для повторения")).font(.largeTitle.bold()).multilineTextAlignment(.center)

                    Text(outcomes.allSatisfy(\.correct) ? rwText("Все ситуации разобраны верно.") : rwText("Ошибки — часть обучения. К ним можно вернуться в тренировке.")).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    if saved {
                        LabeledContent(rwText("Пройдено"),value:"\(outcomes.count) / \(exercises.count)")
                        LabeledContent(rwText("Закреплено повторением"),value:"\(Learning.retained(learning.progress.events).intersection(Set(exercises.map(\.id))).count) / \(exercises.count)")
                        Text(rwText("Закреплено — верно в два разных дня. Ошибка возвращает вопрос в повторение.")).font(.footnote).foregroundStyle(.secondary)
                        Label(gainedXP > 0 ? "+\(gainedXP) XP" : rwText("Опыт за сегодня уже получен"),systemImage:"sparkles").font(.title3.bold()).foregroundStyle(Color.roadBlue)
                        if let lesson, let i = learning.library.curriculum.lessons.firstIndex(where: { $0.id == lesson }) {
                            ProgressView(value:Double(learning.summary.completed.count),total:Double(learning.library.curriculum.lessons.count))
                            if auth.user != nil, i+1 < learning.library.curriculum.lessons.count {
                                NavigationLink(rwText("Следующий урок: ") + learning.library.curriculum.lessons[i+1].title) { LessonView(lesson:learning.library.curriculum.lessons[i+1]) }.font(.headline).frame(minHeight:44)
                            }
                        }
                        if outcomes.contains(where: { !$0.correct }) { Button(rwText("Разобрать ошибки этой попытки")) { reviewAttempt = true }.font(.headline).frame(minHeight:44) }
                    }
                    if saved { LearningSaveStatus() }
                    if let saveError { Notice(text:saveError); Button(rwText("Повторить сохранение")) { save() } }
                    PrimaryButton(title:rwText("Завершить"),symbol:"checkmark") { dismiss() }
                }.padding(24) }
            } else if exercises.isEmpty { ContentUnavailableView(rwText("Всё разобрано"),systemImage:"checkmark.circle",description:Text(rwText("Ошибок для повторения пока нет."))) }
            else if !learning.allowed(exercises.flatMap(\.sourceIds)) { ReviewGate() }
            else {
                if let saveError { Notice(text:saveError) }
                ExerciseCard(exercise:exercises[index],number:index+1,total:exercises.count) { correct in
                    outcomes.append(Outcome(id:exercises[index].id,correct:correct))
                    if index+1 < exercises.count { index += 1 } else { finished = true; save() };persist()
                }.id(exercises[index].id)
            }
        }.background(RoadTheme.canvas)
            .fullScreenCover(isPresented:$reviewAttempt) { NavigationStack { ExerciseSession(exercises:Array(exercises.filter { e in outcomes.contains { $0.id == e.id && !$0.correct } }.prefix(5)),kind:"review",lesson:nil,title:rwText("Разбор ошибок")) } }
            .navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
            .navigationBarBackButtonHidden(!finished)
            .toolbar { if !finished { ToolbarItem(placement:.topBarLeading) { Button { confirmExit = true } label: { Image(systemName:"xmark") }.accessibilityLabel(rwText("Завершить тренировку")) } } }
            .confirmationDialog(rwText("Продолжить позже?"),isPresented:$confirmExit,titleVisibility:.visible) { Button(rwText("Сохранить и выйти")) { if persist() { dismiss() } } } message: { Text(rwText("Вернёшься к текущему вопросу. Незавершённый рисунок нужно будет повторить.")) }
            .task {
                guard !restored else { return };checkpointOwner=learning.accountKey
                if let d=learning.roadDraft(exerciseIDs:exercises.map(\.id),kind:kind,lesson:lesson),d.theoryPage==nil { draftID=d.id;outcomes=d.outcomes;index=min(d.outcomes.count,max(0,exercises.count-1));if d.outcomes.count==exercises.count { finished=true;save() } }
                restored=true;persist()
            }
            .onChange(of:phase) { _,v in if v != .active { persist() } }
            .onDisappear { persist() }
    }
    @discardableResult private func persist()->Bool {
        guard restored,!finished,checkpointOwner==learning.accountKey,!exercises.isEmpty else { return false }
        var d=RoadLessonDraft(id:draftID,owner:learning.accountKey,version:learning.library.curriculum.version,kind:kind,title:title,lesson:lesson,exerciseIDs:exercises.map(\.id));d.outcomes=outcomes
        do { try learning.saveRoadDraft(d);saveError=nil;return true } catch { saveError=rwText(error.localizedDescription);return false }
    }
    private func save() {
        guard !saved,checkpointOwner==learning.accountKey else { return }
        do { let before = learning.summary.xp; try learning.complete(kind:kind,lesson:lesson,answers:outcomes,id:draftID); gainedXP = learning.summary.xp - before; saved = true; saveError = nil; try learning.clearRoadDraft(id:draftID); Task { await learning.sync(auth:auth) } }
        catch { saveError = error.localizedDescription }
    }
}
struct ExerciseCard: View {
    let exercise: Exercise
    let number, total: Int
    let advance: (Bool) -> Void
    @State private var selected: [String] = []
    @State private var points: [RoadPoint] = []
    @State private var accessibleDraw = false
    @State private var drawingNotice:String?
    @State private var checked = false
    @State private var correct = false
    @State private var replay = 0
    @State private var reset = 0
    @State private var mistakeReplay=false
    @State private var showSources = false
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    var isDrawing: Bool { exercise.kind == "draw" && !accessibleDraw && !voiceOver }
    var canCheck: Bool { isDrawing ? points.count >= 2 : exercise.kind == "order" ? selected.count == exercise.options.count : !selected.isEmpty }
    // Only a decision that enters a conflict produces the hypothetical crash.
    // Misunderstanding a label or yielding unnecessarily gets explanatory feedback.
    private var dangerousChoice: Bool {
        if isDrawing { return false }
        switch exercise.id {
        case "right-first", "yield-first", "turn-first": return selected == ["blue"]
        case "left-mistake": return selected == ["ok"] || selected == ["horn"]
        case "yield-meaning": return selected == ["priority"]
        case "stop-empty", "view-next", "right-route", "turn-route": return !correct
        case "stop-order": return selected.firstIndex(of:"go").map { $0 < 2 } ?? false
        default: return false
        }
    }
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment:.leading,spacing:12) {
                    HStack { ProgressView(value:Double(number-1),total:Double(total)); Text("\(number)/\(total)").font(.subheadline.bold().monospacedDigit()).foregroundStyle(Color.roadBlue) }.id("top")
                    Text(rwText(exercise.title)).font(.title2.bold()).tracking(-0.5).foregroundStyle(RoadTheme.ink)
                    ScenePanel(kind:exercise.scene, hideOther:exercise.kind == "draw" || (exercise.hideOther ?? false), drawing:isDrawing && !checked, replay:replay, mistake:mistakeReplay, reset:reset, height:typeSize.isAccessibilitySize ? 240 : isDrawing ? 340 : 280, allowReplay:checked, prompt:rwText(exercise.prompt), points:$points)
                    Text(rwText(exercise.prompt)).font(.body).foregroundStyle(RoadTheme.muted).fixedSize(horizontal:false,vertical:true)
                    if let drawingNotice { Notice(text:drawingNotice) }
                    if !isDrawing {
                            ForEach(exercise.options) { option in
                                Button {
                                    if exercise.kind == "order" { if selected.contains(option.id) { selected.removeAll { $0 == option.id } } else { selected.append(option.id) } }
                                    else { selected = [option.id] }
                                    GameHaptics.selection()
                                } label: {
                                    HStack(spacing:12) {
                                        if exercise.kind == "order" { Text(selected.firstIndex(of:option.id).map { "\($0+1)" } ?? "–").font(.headline.monospacedDigit()).frame(width:24) }
                                        VStack(alignment:.leading,spacing:3) { Text(rwText(option.label)).multilineTextAlignment(.leading);if checked && selected.contains(option.id) { Text(rwText("Твой ответ")).font(.caption.bold()) };if checked && exercise.correct.contains(option.id) { Text(rwText("Правильный ответ")).font(.caption.bold()) } }.frame(maxWidth:.infinity,alignment:.leading)
                                        Image(systemName:selected.contains(option.id) ? "checkmark.circle.fill" : "circle").foregroundStyle(selected.contains(option.id) ? Color.roadBlue : Color.secondary)
                                    }.padding(.horizontal,14).padding(.vertical,12).frame(minHeight:48).foregroundStyle(RoadTheme.ink).background(selected.contains(option.id) ? Color.roadBlue.opacity(0.10) : RoadTheme.surface,in:RoundedRectangle(cornerRadius:18)).overlay { RoundedRectangle(cornerRadius:18).strokeBorder(selected.contains(option.id) ? Color.roadBlue : Color.clear,lineWidth:1.5) }
                                }.disabled(checked).buttonStyle(RoadPressStyle()).accessibilityAddTraits(selected.contains(option.id) ? .isSelected : [])
                            }
                    }
                    if checked {
                        VStack(alignment:.leading,spacing:12) {
                            Label(correct ? rwText("Верно!") : rwText("Разберём вместе"),systemImage:correct ? "checkmark.circle.fill" : "lightbulb.fill").font(.title3.bold()).foregroundStyle(correct ? RoadTheme.success : RoadTheme.warning)
                            if isDrawing && !correct { Text(rwText("Линия не совпала с полосой или не вышла за перекрёсток. Сравни её с правильным проездом.")).font(.subheadline).foregroundStyle(.secondary) }
                            Text(rwText(exercise.explanation)).fixedSize(horizontal:false,vertical:true)
                            if !correct && dangerousChoice { Button(rwText("Показать последствия решения")) { mistakeReplay=true;replay+=1;proxy.scrollTo("top",anchor:.top) }.frame(minHeight:44) }
                            Button { mistakeReplay=false;replay += 1;proxy.scrollTo("top",anchor:.top) } label: { Label(rwText("Показать правильный проезд"),systemImage:"play.circle") }.frame(minHeight:44)
                        }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22))
                        Button(rwText("Правило и источник")) { showSources = true }.font(.subheadline).frame(minHeight:44)
                    } else {
                        if isDrawing {
                            Text(rwText(exercise.scene=="turn" ? "Начало — синяя машина. Поверни налево по своей полосе до левого выезда." : "Начало — синяя машина. Едь прямо по своей полосе до верхнего выезда.")).font(.subheadline).foregroundStyle(.secondary)
                            HStack { Button(rwText("Стереть")) { points = []; reset += 1 }.disabled(points.isEmpty); Spacer(); Button(rwText("Выбрать словами")) { accessibleDraw = true; points = [] } }.font(.subheadline).frame(minHeight:44)
                        } else {
                            if exercise.kind == "draw" && !voiceOver { Button(rwText("Нарисовать путь")) { accessibleDraw = false; selected = []; reset += 1 }.frame(minHeight:44) }
                            if exercise.kind == "order" { Text(rwText("Выбери действия по порядку. Повторное нажатие убирает действие.")).font(.subheadline).foregroundStyle(.secondary) }

                        }
                    }
                }.padding(.horizontal,20).padding(.vertical,12)
            }
                .safeAreaInset(edge:.bottom) {
                    PrimaryButton(title:checked ? number == total ? rwText("Завершить") : rwText("Дальше") : canCheck ? rwText("Проверить") : isDrawing ? rwText("Нарисуй маршрут") : rwText("Выбери ответ"),disabled:!checked && !canCheck) {
                        if checked { advance(correct) }
                        else {
                            if isDrawing && !RoadGeometry.matches(points,turning:exercise.scene=="turn") {
                                drawingNotice=rwText("Линия не распознана. Начни новый путь или выбери ответ словами. Это не считается ошибкой ПДД.")
                                UIAccessibility.post(notification:.announcement,argument:drawingNotice);return
                            }
                            drawingNotice=nil
                            correct = isDrawing ? true : exercise.grade(selected)
                            checked = true
                            if correct { GameHaptics.success() } else if !dangerousChoice { GameHaptics.warning() }
                            UIAccessibility.post(notification:.announcement,argument:rwText(correct ? "Верно" : "Есть ошибка"))
                        }
                    }.padding(.horizontal,24).padding(.vertical,12).background(.bar)
                }
        }.sheet(isPresented:$showSources) { NavigationStack { SourcesView(ids:exercise.sourceIds) } }
    }
}

struct BankDetail: View {
    let provider: BankProvider
    @EnvironmentObject private var learning: LearningModel
    @State private var official = true
    @EnvironmentObject private var settings:SettingsModel
    @State private var session: BankAttempt?
    @State private var amount=10
    private var questions:[BankQuestion] { provider.country == "PL" && official ? learning.library.availableQuestions : learning.library.authoredQuestions(country:provider.country) }
    private var mistakes:[BankQuestion] { BankProgress.mistakes(learning.bankResults,questions:questions) }
    private var history:[BankResult] { let ids=Set(questions.map(\.id));return learning.bankResults.filter { $0.answers.contains { ids.contains($0.questionID) } } }
    var body: some View {
        ScrollView { VStack(alignment:.leading,spacing:24) {
            Image(systemName:"text.book.closed").font(.system(size:44)).foregroundStyle(Color.roadBlue)
            Text(rwText(provider.name)).font(.largeTitle.bold())
            Text(rwText(provider.note)).font(.title3)
            if provider.country == "PL" { Picker(rwText("Тип материалов"),selection:$official) { Text(rwText("Официальные вопросы")).tag(true);Text(rwText("Задания Roadwise")).tag(false) }.pickerStyle(.segmented) }
            if !questions.isEmpty {
                NavigationLink { AuthoredCourseView(country:provider.country) } label: { Label(rwText("Авторские занятия"),systemImage:"map.fill").font(.headline) }.frame(minHeight:44)
                Text(rwText("\(questions.count) вопросов")).font(.title.bold())
                if provider.country != "PL" || !official {
                    Notice(text:rwText("Учебная версия: авторские формулировки, ответы и пояснения со ссылками на пункты ПДД. Проверка преподавателем ещё не выполнена. Это не официальный экзамен."))
                } else {
                    LabeledContent(rwText("Перевод вопросов"),value:settings.language.nativeName)
                    Notice(text:rwText("Только текстовая часть категории B. Медиа и вопросы на проверке исключены. Перевод с ИИ ещё не проверен редактором; оригинал доступен в каждом вопросе."))
                }
                if provider.country == "GB" {
                    Text(rwText("England, Scotland, Wales · левостороннее движение")).font(.footnote).foregroundStyle(.secondary)
                    Text("Contains public sector information licensed under the Open Government Licence v3.0.").font(.caption).foregroundStyle(.secondary)
                    Link("Open Government Licence",destination:URL(string:"https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/")!).font(.caption)
                }
                if provider.country == "UZ" { Text(rwText("Русская версия норм на LexUZ помечена как неофициальный перевод. Правовой оригинал — на узбекском.")).font(.footnote).foregroundStyle(.secondary) }
                Picker(rwText("Размер тренировки"),selection:$amount) { ForEach([5,10,20],id:\.self) { Text("\($0)").tag($0) } }.pickerStyle(.segmented)
                PrimaryButton(title:rwText("Начать тренировку")+" · \(min(amount,questions.count))",disabled:!learning.ready) { session = BankAttempt(questions:Array(questions.shuffled().prefix(amount))) }
                if !mistakes.isEmpty { Button(rwText("Работа над ошибками · \(min(5,mistakes.count))")) { session = BankAttempt(questions:Array(mistakes.prefix(5))) }.font(.headline).frame(minHeight:44) }
                NavigationLink(rwText("Каталог всех вопросов")) { QuestionCatalogueView(questions:questions) }.frame(minHeight:44)
                if let error = learning.bankError { Notice(text:error) }
                if !history.isEmpty {
                    VStack(alignment:.leading,spacing:12) {
                        Text(rwText("Последние тренировки")).font(.headline)
                        ForEach(history.suffix(5).reversed()) { result in HStack { Text(Date(timeIntervalSince1970:result.completedAt / 1000),style:.date);Spacer();Text("\(result.score) / \(result.answers.count)").bold() }.font(.subheadline) }
                    }
                }
                Text(rwText("Завершённые попытки и ошибки сохраняются на этом iPhone отдельно для каждого аккаунта. Тренировка не имитирует полный экзамен.")).font(.footnote).foregroundStyle(.secondary)
                Text(provider.country != "PL" || !official ? rwText("Автор: Roadwise · дата подготовки: ") + (learning.library.authoredBank(country:provider.country)?.retrievedAt ?? "") : rwText("CC BY-SA 4.0 · Ministerstwo Infrastruktury\nРусский перевод: Roadwise. Снимок: ") + learning.library.bank.retrievedAt).font(.footnote).foregroundStyle(.secondary)
            }
            Link(rwText("Открыть первоисточник"),destination:URL(string:provider.country == "PL" && official ? "https://www.gov.pl/web/infrastruktura/jak-uzyskac-prawo-jazdy" : provider.url)!).frame(minHeight:44)
        }.padding(24) }.background(RoadTheme.canvas).navigationBarTitleDisplayMode(.inline)
            .fullScreenCover(item:$session) { attempt in NavigationStack { BankSession(questions:attempt.questions) } }
    }
}
/// Searchable course contents remain available beside the main spatial learning route.
struct CourseContentsView: View {
    @EnvironmentObject private var auth:AuthModel
    @State private var search=""
    let country:String
    private var bank:AuthoredBank { learning.library.authoredBank(country:country)! }
    @EnvironmentObject private var learning:LearningModel
    private var completed:Set<String> { BankProgress.completedLessons(learning.bankResults,bank:bank) }
    private var visibleLessons:[AuthoredLesson] { let term=search.trimmingCharacters(in:.whitespacesAndNewlines); return term.isEmpty ? bank.lessons : bank.lessons.filter { ($0.title + " " + $0.subtitle + " " + rwText($0.title) + " " + rwText($0.subtitle)).localizedStandardContains(term) } }
    @State private var expanded:Set<String>=[]
    private var chapters:[CourseChapter] { CourseChapter.make(bank:bank) }
    var body:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:24) {
                LearningNextStep(country:country).padding(16).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:26))
                if learning.library.understanding[country] != nil {
                    NavigationLink { UnderstandingCourseView(country:country) } label: {
                        HStack(spacing:14) { Image(systemName:"lightbulb").font(.title2);VStack(alignment:.leading,spacing:5) { Text(rwText("Понимание правил")).font(.headline);Text(rwText("Пример, действие и причина")).font(.subheadline).foregroundStyle(RoadTheme.muted) };Spacer();Image(systemName:"chevron.right").font(.caption) }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22))
                    }.buttonStyle(RoadPressStyle()).foregroundStyle(RoadTheme.ink)
                }
                NavigationLink { ExamPreparationView(country:country) } label: { Label(rwText("Экзаменационная практика"),systemImage:"checklist").frame(minHeight:44) }
                HStack { Text(rwText("Курс")).font(.title2.bold());Spacer();Text(rwText("Пройдено")+" \(completed.count) / \(bank.lessons.count)").font(.subheadline).foregroundStyle(RoadTheme.muted) }
                LazyVStack(alignment:.leading,spacing:18) {
                    ForEach(chapters) { chapter in
                        let visible=chapter.lessons.filter { visibleLessons.map(\.id).contains($0.id) }
                        if !visible.isEmpty {
                            DisclosureGroup(isExpanded:Binding(get:{!search.isEmpty || expanded.contains(chapter.id)},set:{ if $0 { expanded.insert(chapter.id) } else { expanded.remove(chapter.id) } })) {
                                ForEach(visible) { lesson in lessonRow(lesson) }
                            } label: {
                                VStack(alignment:.leading,spacing:5) {
                                    Text(rwText(chapter.lessons[0].title.components(separatedBy:" · ")[0])).font(.headline)
                                    Text(rwText("Пройдено")+" \(chapter.lessons.filter { completed.contains($0.id) }.count) / \(chapter.lessons.count)").font(.caption).foregroundStyle(RoadTheme.muted)
                                }.padding(.vertical,8)
                            }
                            Divider()
                        }
                    }
                }
                if visibleLessons.isEmpty { ContentUnavailableView.search(text:search) }
                if country=="DE" {
                    DisclosureGroup(rwText("Перекрёстки · интерактивные уроки")) {
                        ForEach(learning.library.curriculum.lessons) { lesson in NavigationLink { LessonView(lesson:lesson) } label: { Label(rwText(lesson.title),systemImage:"car.side").padding(.vertical,8) }.disabled(!learning.ready) }
                    }
                }
                NavigationLink { UnfinishedStudiesView(country:country) } label: { Label(rwText("Продолжить позже"),systemImage:"bookmark") }.frame(minHeight:44)
                NavigationLink { PersonalPlanView(country:country) } label: { Label(rwText("План на сегодня"),systemImage:"sun.max") }.frame(minHeight:44)
                JourneyEntry(country:country)
                NavigationLink { materials } label: { Label(rwText("О материалах курса"),systemImage:"book.closed").frame(maxWidth:.infinity,minHeight:44,alignment:.leading) }
                Text(rwText("Авторские занятия Roadwise · без независимой проверки преподавателем")).font(.footnote).foregroundStyle(RoadTheme.muted)
                if let notice=learning.incompatibleDraftNotice { Notice(text:notice) }
                if !learning.ready { Notice(text:learning.error ?? rwText("Загружаем прогресс…"));Button(rwText("Повторить загрузку")) { learning.load(user:auth.user) } }
            }.padding(20)
        }.background(RoadTheme.canvas).navigationTitle(rwText("Содержание и материалы")).navigationBarTitleDisplayMode(.inline).searchable(text:$search,prompt:rwText("Найти тему"))
            .task(id:country) {
                expanded=[]
                if let current=chapters.first(where:{ $0.lessons.contains { !completed.contains($0.id) } }) { expanded.insert(current.id) }
            }
    }
    private func lessonRow(_ lesson:AuthoredLesson)->some View {
        NavigationLink { AuthoredLessonView(country:country,lesson:lesson) } label: {
            HStack(spacing:12) {
                Image(systemName:completed.contains(lesson.id) ? "checkmark.circle" : "circle").foregroundStyle(Color.roadBlue)
                VStack(alignment:.leading,spacing:5) {
                    Text(rwText(lesson.title)).font(.subheadline.weight(.semibold)).foregroundStyle(RoadTheme.ink)
                    Text(rwText("Практика · \(lesson.questionIDs.count) заданий")).font(.caption).foregroundStyle(RoadTheme.muted)
                    let errors=BankProgress.mistakes(learning.bankResults,questions:bank.questions.filter { lesson.questionIDs.contains($0.id) }).count
                    if errors>0 { Text(rwText("Есть вопросы для повторения")+" · \(errors)").font(.caption).foregroundStyle(RoadTheme.muted) }
                }
                Spacer(minLength:4);Image(systemName:"chevron.right").font(.caption).foregroundStyle(RoadTheme.muted)
            }.padding(.vertical,10).frame(minHeight:44)
        }.buttonStyle(.plain).disabled(!learning.ready)
    }
    private var materials:some View {
        ScrollView {
            VStack(alignment:.leading,spacing:22) {
                Image(systemName:"text.book.closed").font(.system(size:40,weight:.light)).foregroundStyle(Color.roadBlue)
                Text(rwText("Короткое объяснение → практика → разбор ошибок. Авторские занятия Roadwise по правилам выбранной страны; тестовая версия без проверки преподавателем.")).font(.subheadline)
                if country == "GB" {
                    Text(rwText("Англия, Шотландия и Уэльс · движение слева. Правовые требования и рекомендации Highway Code различаются в пояснениях.")).font(.footnote).foregroundStyle(.secondary)
                    Text("Contains public sector information licensed under the Open Government Licence v3.0.").font(.caption).foregroundStyle(.secondary)
                    Link("Open Government Licence",destination:URL(string:"https://www.nationalarchives.gov.uk/doc/open-government-licence/version/3/")!).font(.caption)
                }
                if country == "UZ" { Text(rwText("Русская версия норм на LexUZ — неофициальный перевод; правовой оригинал на узбекском.")).font(.footnote).foregroundStyle(.secondary) }
                if let notes=bank.coverageNotes, !notes.isEmpty {
                    VStack(alignment:.leading,spacing:14) { ForEach(Array(notes.enumerated()),id:\.offset) { index,note in HStack(alignment:.top,spacing:14) { Text(String(format:"%02d",index+1)).font(.caption.bold().monospacedDigit()).foregroundStyle(Color.roadBlue).padding(.top,3);Text(rwText(note)).font(.subheadline).foregroundStyle(RoadTheme.ink).fixedSize(horizontal:false,vertical:true) }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:18)) } }
                }

            }.padding(24)
        }.background(RoadTheme.canvas).navigationTitle(rwText("О материалах курса")).navigationBarTitleDisplayMode(.inline)
    }
}
// The lesson keeps the country/map context visible while one learning action leads.
// Source-bound diagrams explain a worked example; they never invent transfer conditions.
private enum LessonVisuals {
    static let visualCatalogue:QuestionVisualCatalogue? = {
        guard let url=Bundle.main.url(forResource:"question-scenes",withExtension:"json"),let data=try? Data(contentsOf:url) else { return nil }
        return try? JSONDecoder().decode(QuestionVisualCatalogue.self,from:data)
    }()
    static let coverageCatalogue:QuestionVisualCoverage? = {
        guard let url=Bundle.main.url(forResource:"question-visual-coverage",withExtension:"json"),let data=try? Data(contentsOf:url) else { return nil }
        return try? JSONDecoder().decode(QuestionVisualCoverage.self,from:data)
    }()
}

struct LessonRouteContext: View {
    let country: String
    var lessonID: String? = nil
    var conceptID: String? = nil
    @EnvironmentObject private var learning: LearningModel
    var body: some View {
        if let bank = learning.library.authoredBank(country: country) {
            let route = LearningRoute.make(country: country, bank: bank, course: learning.library.understanding[country])
            if let stage = lessonID.flatMap({ route.stage(lessonID: $0) }) ?? conceptID.flatMap({ route.stage(conceptID: $0) }) {
                Label {
                    Text(learning.library.countryName(country) + " · " + rwText("Этап") + " \(stage.index + 1)")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: { Image(systemName: "point.topleft.down.to.point.bottomright.curvepath") }
                .font(.footnote).foregroundStyle(RoadTheme.muted).accessibilityIdentifier("lesson-route-context")
            }
        }
    }
}

struct LessonFlowProgress: View {
    let current: Int
    private let titles = ["Разобранный пример", "Самостоятельное решение", "Результат"]
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if typeSize.isAccessibilitySize {
                Text(rwText(titles[current]) + " · \(current+1) / 3").font(.caption.weight(.semibold))
            }
            HStack(alignment: .top, spacing: 12) {
                ForEach(titles.indices, id: \.self) { index in
                    VStack(alignment: .leading, spacing: 8) {
                        Capsule().fill(index <= current ? Color.roadBlue : RoadTheme.muted.opacity(0.2)).frame(height: 3).accessibilityHidden(true)
                        if !typeSize.isAccessibilitySize {
                            Text(rwText(titles[index])).font(.caption.weight(index == current ? .semibold : .regular))
                                .foregroundStyle(index == current ? RoadTheme.ink : RoadTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel(rwText(titles[current])).accessibilityValue("\(current + 1) / 3")
    }
}

struct AuthoredLessonView: View {
    @Environment(\.learningRouteExit) private var routeExit
    let country:String
    let lesson:AuthoredLesson
    @EnvironmentObject private var learning:LearningModel
    @State private var page=0
    @State private var checkpointOwner:String?
    @State private var checkpointError:String?
    @Environment(\.dynamicTypeSize) private var typeSize
    private var bank:AuthoredBank { learning.library.authoredBank(country:country)! }
    private var questions:[BankQuestion] { lesson.questionIDs.compactMap { id in bank.questions.first { $0.id==id } } }
    private var steps:[TheoryStep] { TheoryStep.make(lesson.theory) }
    private var stepIndex:Int { steps.firstIndex(where:{$0.range.contains(page)}) ?? 0 }
    private var stepHasVisual: Bool {
        guard steps.indices.contains(stepIndex) else { return false }
        return steps[stepIndex].range.contains { index in
            guard let example = ContextualTheory.example(paragraph: lesson.theory[index], questions: questions) else { return false }
            return LessonVisuals.visualCatalogue?.scene(for: example) != nil || LessonVisuals.coverageCatalogue?.decision(for: example)?.mode == .memo
        }
    }
    var body:some View {
        LessonTier(free:bank.lessons.first?.id==lesson.id) {
            ScrollViewReader { proxy in
                ScrollView { VStack(alignment:.leading,spacing:20) {
                    LessonRouteContext(country: country, lessonID: lesson.id).id("theory-top")
                    LessonFlowProgress(current: 0)
                    HStack { Text(rwText("Шаг объяснения")); Spacer(); Text("\(stepIndex+1) / \(max(1,steps.count))").monospacedDigit() }.font(.subheadline).foregroundStyle(RoadTheme.muted)
                    if let checkpointError { Notice(text:checkpointError) }
                    ForEach(Array(steps.indices.contains(stepIndex) ? steps[stepIndex].range : 0..<0),id:\.self) { index in
                        if let example=ContextualTheory.example(paragraph:lesson.theory[index],questions:questions) {
                            let resolved=ResolvedQuestionText.resolve(example,translation:nil,language:AppLanguage(rawValue:UserDefaults.standard.string(forKey:"roadwise.active.language") ?? "ru") ?? .ru,preferOriginal:false,catalog:.shared)
                            Label(rwText("Разобранный пример"),systemImage:"lightbulb").font(.headline).foregroundStyle(Color.roadBlue)
                            Text(resolved.text.prompt).font(.body).fixedSize(horizontal:false,vertical:true)
                            Text(rwText("Решение")).font(.subheadline.bold())
                            Text(resolved.text.options.filter { example.correct.contains($0.id) }.map(\.label).joined(separator:" · ")).font(.body.weight(.semibold)).fixedSize(horizontal:false,vertical:true)
                            if let visual = LessonVisuals.visualCatalogue?.scene(for: example) {
                                QuestionScenePanel(scene: visual, checked: true, prompt: resolved.text.prompt, explanation: resolved.original ? lesson.theory[index] : rwText(lesson.theory[index]), preferredHeight: typeSize.isAccessibilitySize ? 220 : 280).id(example.id)
                            } else if let memo = LessonVisuals.coverageCatalogue?.decision(for: example), memo.mode == .memo {
                                LearningDiagramView(decision: memo, prompt: resolved.text.prompt, answer: resolved.text.options.filter { example.correct.contains($0.id) }.map(\.label).joined(separator: " · "), explanation: "").id(example.id)
                            }
                            Text(rwText("Почему именно так")).font(.subheadline.bold())
                            Text(resolved.original ? lesson.theory[index] : rwText(lesson.theory[index])).font(.body).lineSpacing(3).fixedSize(horizontal:false,vertical:true)
                        } else { Text(rwText(lesson.theory[index])).font(.body).lineSpacing(3).fixedSize(horizontal:false,vertical:true) }
                    }
                    if country=="GB" { BritishTermHelp(context:lesson.theory.joined(separator:" ")) }
                    if let scene=lesson.scene, !stepHasVisual { ScenePanel(kind:scene,height:typeSize.isAccessibilitySize ? 240 : 340,prompt:lesson.theory.map { rwText($0) }.joined(separator:"\n\n"));Text(rwText("Иллюстративный пример Roadwise; условия заданий описаны в тексте.")).font(.caption).foregroundStyle(RoadTheme.muted) }
                    DisclosureGroup(rwText("Правило и источник")) {
                        Text(lesson.rulePoints.joined(separator:", ")).font(.footnote).textSelection(.enabled)
                        Link(rwText("Открыть первоисточник"),destination:URL(string:bank.sourceURL)!).frame(minHeight:44)
                    }.font(.subheadline)
                }.padding(20) }.background(RoadTheme.canvas)
                    .safeAreaInset(edge:.bottom) {
                        VStack(spacing:8) {
                            if stepIndex+1<steps.count { NavigationLink { BankSession(questions:questions,lessonID:lesson.id).environment(\.learningRouteExit, routeExit) } label: { Text(rwText("Перейти к самостоятельной практике")).frame(minHeight:44) }.disabled(!learning.ready) }
                            if stepIndex>0 { Button(rwText("Предыдущий шаг")) { page=steps[stepIndex-1].range.lowerBound }.frame(minHeight:44) }
                            if stepIndex+1<steps.count { PrimaryButton(title:rwText("Следующий шаг")) { page=steps[stepIndex+1].range.lowerBound } }
                            else { NavigationLink { BankSession(questions:questions,lessonID:lesson.id).environment(\.learningRouteExit, routeExit) } label: {
                                HStack { Text(rwText("Практика") + " · " + rwText("Задания") + ": \(min(4,questions.count))").fontWeight(.semibold);Spacer();Image(systemName:"arrow.right") }.padding(16).foregroundStyle(.white).background(RoadTheme.action,in:RoundedRectangle(cornerRadius:18))
                            }.buttonStyle(RoadPressStyle()).disabled(!learning.ready) }
                        }.padding(.horizontal,20).padding(.vertical,10).background(.bar)
                    }
                    .onChange(of:page) { _,_ in persistTheory();proxy.scrollTo("theory-top",anchor:.top) }
            }.navigationTitle(rwText(lesson.title)).navigationBarTitleDisplayMode(.inline).toolbar(.hidden,for:.tabBar)
        }.task {
            checkpointOwner=learning.accountKey
            if let draft=learning.studyDraft(country:country,questionIDs:questions.map(\.id),lessonID:lesson.id),let savedPage=draft.theoryPage { page=min(max(0,savedPage),max(0,lesson.theory.count-1)) }
            persistTheory()
        }
    }
    private func persistTheory() {
        guard checkpointOwner==learning.accountKey,!BankProgress.completedLessons(learning.bankResults,bank:bank).contains(lesson.id) else { return }
        let existing=learning.studyDraft(country:country,questionIDs:questions.map(\.id),lessonID:lesson.id)
        if let existing,existing.theoryPage==nil { return }
        var draft=StudySessionDraft(id:existing?.id ?? UUID().uuidString,owner:learning.accountKey,country:country,questionIDs:questions.map(\.id),fingerprints:questions.map(\.fingerprint),lessonID:lesson.id,mode:nil)
        draft.theoryPage=page;draft.theoryRevision=learning.theoryRevision(lesson)
        do { try learning.saveStudyDraft(draft);checkpointError=nil } catch { checkpointError=rwText(error.localizedDescription) }
    }
}
struct BankAttempt: Identifiable { let id = UUID(); let questions:[BankQuestion] }
struct BankSession: View {
    let questions:[BankQuestion]
    var lessonID:String? = nil
    var mode:String? = nil
    @EnvironmentObject private var auth:AuthModel
    @State private var trace:SceneTrace?
    @State private var traceSheet=false
    private var country:String { (questions.indices.contains(index) ? questions[index] : questions.first)?.country ?? "PL" }
    private var isAuthored:Bool { questions.first?.explanation != nil }
    private var authoredBank:AuthoredBank? { learning.library.authoredBank(country:country) }
    @EnvironmentObject private var learning: LearningModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.learningRouteExit) private var routeExit
    @State private var index = 0
    @State private var score = 0
    @State private var responses: [BankResponse] = []
    @State private var resultID = UUID().uuidString
    @State private var retryQuestions: [BankQuestion]? = nil
    @State private var saved = false
    @State private var gainedXP = 0
    @State private var saveError: String?
    @State private var selection: String?
    @State private var checked = false
    @State private var pausedAtCheckpoint = false
    @State private var checkpointSaved = false
    @State private var finished = false
    @State private var original = false
    @EnvironmentObject private var settings:SettingsModel
    @State private var confirmExit = false
    @State private var checkpointOwner:String?
    @State private var restored=false
    @Environment(\.scenePhase) private var phase
    @Environment(\.dynamicTypeSize) private var typeSize
    var body: some View {
        Group {
            if finished { completion }
            else if pausedAtCheckpoint { checkpoint }
            else if questions.isEmpty { ContentUnavailableView(rwText("Нет доступных вопросов"),systemImage:"doc.text") }
            else { question(questions[index]) }
        }.background(RoadTheme.canvas).sheet(isPresented:$traceSheet) { if let trace { NavigationStack { TracePracticeView(trace:trace) } } }.sheet(isPresented:Binding(get:{ retryQuestions != nil },set:{ if !$0 { retryQuestions = nil } })) { NavigationStack { BankSession(questions:retryQuestions ?? [],mode:"review") } }
            .toolbar(.hidden,for:.tabBar)
            .navigationBarBackButtonHidden(true)
            .navigationTitle(learning.library.countryName(country) + rwText(" · категория B")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement:.topBarLeading) { Button { if finished || questions.isEmpty { dismiss() } else { confirmExit = true } } label: { Image(systemName:"xmark") }.accessibilityLabel(rwText("Закрыть тренировку")) } }
            .confirmationDialog(rwText("Продолжить позже?"),isPresented:$confirmExit,titleVisibility:.visible) {
                Button(rwText("Сохранить и выйти")) { if persistDraft() { dismiss() } }
            } message: { Text(rwText("Вернёшься к этому месту на этом iPhone.")) }
            .task { restoreDraft() }
            .onChange(of:selection) { _,_ in if restored { _=persistDraft() } }
            .onChange(of:original) { _,_ in if restored { _=persistDraft() } }
            .onChange(of:phase) { _,value in if value != .active { _=persistDraft() } }
            .onDisappear { _=persistDraft() }
    }
    private func restoreDraft() {
        guard !restored,!questions.isEmpty else { return }
        checkpointOwner=learning.accountKey
        if let draft=learning.studyDraft(country:country,questionIDs:questions.map(\.id),lessonID:lessonID,mode:mode),draft.theoryPage==nil {
            resultID=draft.id;index=draft.index;responses=draft.responses;selection=draft.selection;checked=draft.checked;original=draft.original;score=responses.filter(\.correct).count
        }
        restored=true;_=persistDraft()
    }
    @discardableResult private func persistDraft()->Bool {
        guard restored,!finished,!questions.isEmpty,checkpointOwner==learning.accountKey else { return false }
        var draft=StudySessionDraft(id:resultID,owner:learning.accountKey,country:country,questionIDs:questions.map(\.id),fingerprints:questions.map(\.fingerprint),lessonID:lessonID,mode:mode)
        draft.index=index;draft.responses=responses;draft.selection=selection;draft.original=original
        do { try learning.saveStudyDraft(draft);saveError=nil;return true } catch { saveError=rwText(error.localizedDescription);return false }
    }
    private var checkpoint: some View {
        let chunk = StudyChunk(total: questions.count, index: max(0,index-1))
        let recent = Array(responses.suffix(chunk.range.count))
        return ScrollView { VStack(alignment: .leading, spacing: 24) {
            LessonRouteContext(country: country, lessonID: lessonID)
            Text(rwText("Часть занятия завершена")).font(.largeTitle.bold())
            Text("\(chunk.number) / \(chunk.count)").font(.title3.monospacedDigit()).foregroundStyle(RoadTheme.muted)
            Label("\(recent.filter(\.correct).count) / \(recent.count)", systemImage: "checkmark.circle").font(.title.bold())
            Text(rwText("Верные ответы в этой части")).font(.subheadline)
            if checkpointSaved { Text(rwText("Можно остановиться здесь. Следующий вопрос и ответы сохранены в черновике на этом iPhone. Этап карты завершится после всех заданий.")).fixedSize(horizontal:false,vertical:true) }
            LabeledContent(rwText("Осталось вопросов"), value: "\(questions.count-index)")
            if let saveError { Notice(text: saveError) }
            if !checkpointSaved { Button(rwText("Повторить сохранение")) { checkpointSaved=persistDraft() }.frame(minHeight:44) }
        }.padding(24) }.safeAreaInset(edge: .bottom) {
            VStack(spacing:8) {
                PrimaryButton(title:rwText(routeExit == nil ? "Сохранить и выйти" : "К карте"), disabled:!checkpointSaved) {
                    if persistDraft() { if let routeExit { routeExit() } else { dismiss() } }
                }
                Button(rwText("Продолжить занятие")) { pausedAtCheckpoint=false }.frame(minHeight:44).disabled(!checkpointSaved)
            }.padding(20).background(.bar)
        }
    }
    private var nextConcept: String? {
        guard let lessonID, let bank = authoredBank, let lesson = bank.lessons.first(where: { $0.id == lessonID }), let course = learning.library.understanding[country] else { return nil }
        let route = LearningRoute.make(country: country, bank: bank, course: course, results: learning.bankResults, understandingResponses: learning.understandingResponses)
        let completed = route.stage(lessonID: lessonID)?.completedConceptIDs ?? []
        return course.conceptIDs.first { id in !completed.contains(id) && course.cases(concept: id).first.map { lesson.questionIDs.contains($0.baseQuestionID) } == true }
    }
    private var remainingMistakes:[BankQuestion] { BankProgress.mistakes(learning.bankResults,questions:questions) }
    private var completion:some View {
        ScrollView { VStack(alignment:.leading,spacing:24) {
            if let lessonID { LessonRouteContext(country: country, lessonID: lessonID); LessonFlowProgress(current: 2) }
            LessonFinishHeader(score:score,total:questions.count,country:country)
            Text(rwText(lessonID == nil ? "Тренировка завершена" : "Занятие завершено")).font(.largeTitle.bold())
            if let lesson=authoredBank?.lessons.first(where:{$0.id==lessonID}) { Text(rwText(lesson.title)).font(.title3).foregroundStyle(.secondary) }
            let cards=PersonalLearning.cards(results:learning.bankResults,questions:questions)
            let metricsLayout=typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment:.leading,spacing:14)) : AnyLayout(HStackLayout(spacing:24))
            metricsLayout {
                VStack(alignment:.leading,spacing:6) { Text(rwText("Пройдено")).font(.caption);Text("\(cards.count) / \(questions.count)").font(.title2.bold().monospacedDigit()) }
                VStack(alignment:.leading,spacing:6) { Text(rwText("Закреплено повторением")).font(.caption);Text("\(cards.filter { $0.lastCorrect && $0.streak>=2 }.count) / \(questions.count)").font(.title2.bold().monospacedDigit()) }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(20).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:20))
            Text(rwText("Закреплено — верно в два разных дня. Ошибка возвращает вопрос в повторение.")).font(.footnote).foregroundStyle(.secondary)
            if saved {
                LearningSaveStatus()
                Text(gainedXP>0 ? "+\(gainedXP) XP" : rwText("Опыт за сегодня уже получен")).font(.subheadline.bold()).foregroundStyle(Color.roadBlue)
                if !remainingMistakes.isEmpty {
                    DisclosureGroup(rwText("Вернёмся к сложному")) { ForEach(remainingMistakes.prefix(5)) { q in Text(rwText(q.original.prompt)).font(.subheadline).fixedSize(horizontal:false,vertical:true).padding(.vertical,6) } }.font(.headline)
                } else {
                    Label(rwText("Сегодня получилось. Следующая проверка — позже."),systemImage:"calendar.badge.clock").font(.headline)
                }
                Text(rwText("Повторение сразу помогает понять ответ. Для закрепления вернись в другой день.")).font(.footnote).foregroundStyle(.secondary)

            }
            if let saveError { Notice(text:saveError);Button(rwText("Повторить сохранение")) { saveResult() } }
        }.padding(24) }.safeAreaInset(edge:.bottom) {
            VStack(spacing:8) {
                if saved,!remainingMistakes.isEmpty {
                    PrimaryButton(title:rwText("Короткое повторение · \(min(5,remainingMistakes.count))"),symbol:"arrow.clockwise") { retryQuestions=Array(remainingMistakes.prefix(5)) }
                } else if saved, let course = learning.library.understanding[country], let concept = nextConcept {
                    NavigationLink { UnderstandingLessonView(course: course, conceptID: concept).environment(\.learningRouteExit, routeExit) } label: {
                        Label(rwText("Проверить понимание"), systemImage: "arrow.right").font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                    }.buttonStyle(.borderedProminent)
                } else if saved, routeExit == nil {
                    LearningNextStep(country:country,hero:false)
                }
                Button(rwText(routeExit == nil ? "Готово" : "К карте")) { if let routeExit { routeExit() } else { dismiss() } }.font(.headline).frame(maxWidth:.infinity,minHeight:44)
            }.padding(.horizontal,20).padding(.vertical,10).background(.bar)
        }
    }
    private func saveResult() {
        guard checkpointOwner==learning.accountKey else { return }
        do {
            if !saved {
                let before = BankProgress.xp(learning.bankResults)
                try learning.saveBank(id:resultID,answers:responses,original:!isAuthored && (original || settings.language == .pl),lessonID:lessonID,mode:mode)
                gainedXP = BankProgress.xp(learning.bankResults) - before
                saved = true
            }
            // A saved result must not be submitted twice when only draft cleanup failed.
            try learning.clearStudyDraft(country:country,id:resultID)
            saveError = nil
            Task { await learning.sync(auth:auth) }
        } catch { saveError = error.localizedDescription }
    }
    private func question(_ q:BankQuestion)->some View {
        let resolved=ResolvedQuestionText.resolve(q,translation:learning.library.translations.questions[q.sourceId],language:settings.language,preferOriginal:original,catalog:.shared)
        let text=resolved.text
        let visual=LessonVisuals.visualCatalogue?.scene(for:q)
        let memo=LessonVisuals.coverageCatalogue?.decision(for:q,translation:learning.library.translations.questions[q.sourceId])
        return ScrollViewReader { proxy in
            ScrollView { VStack(alignment:.leading,spacing:16) {
                if let lessonID { LessonRouteContext(country: country, lessonID: lessonID); LessonFlowProgress(current: 1) }
                let chunk = StudyChunk(total: questions.count, index: index)
                if lessonID != nil && chunk.count > 1 { Text(rwText("Часть занятия") + " \(chunk.number) / \(chunk.count)").font(.caption).foregroundStyle(RoadTheme.muted) }
                HStack { Text(rwText("Вопрос")+" \(lessonID == nil ? index+1 : index-chunk.range.lowerBound+1) / \(lessonID == nil ? questions.count : chunk.range.count)").font(.subheadline.monospacedDigit());Spacer();if !resolved.authored { Text(rwText("\(q.points) балл.")).foregroundStyle(RoadTheme.muted) } }.id("bank-top")
                ProgressView(value:Double(lessonID == nil ? index : index-chunk.range.lowerBound),total:Double(lessonID == nil ? questions.count : chunk.range.count))
                if let saveError { Notice(text:saveError) }
                if settings.language != resolved.sourceLanguage {
                    QuestionLanguageMenu(resolved:resolved,language:settings.language,preferOriginal:$original)
                }
                if resolved.fallback { Text(rwText("Перевод недоступен · показан исходный текст")).font(.footnote).foregroundStyle(RoadTheme.muted) }
                Text(text.prompt).font(visual == nil ? .title2.bold() : .headline).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader)
                Text(rwText("Выбери один ответ")).font(.subheadline).foregroundStyle(RoadTheme.muted)
                if let visual { QuestionScenePanel(scene:visual,checked:checked,prompt:text.prompt,explanation:checked ? rwText(q.explanation ?? "") : "",preferredHeight:typeSize.isAccessibilitySize ? 230 : 280).id(q.id) }
                answerChoices(text,q:q)
                if checked {
                    if country=="GB" { BritishTermHelp(context:q.original.prompt+" "+(q.explanation ?? "")) }
                    VStack(alignment:.leading,spacing:12) {
                        Label(rwText(q.correct == [selection ?? ""] ? "Верно" : "Есть ошибка"),systemImage:q.correct == [selection ?? ""] ? "checkmark.circle" : "exclamationmark.circle").font(.headline).accessibilityAddTraits(.isHeader)
                        if q.correct != [selection ?? ""] {
                            Text(rwText("Твой ответ")).font(.subheadline.bold())
                            Text(text.options.first { $0.id == selection }?.label ?? "").fixedSize(horizontal:false,vertical:true)
                            Text(rwText("Правильный ответ")).font(.subheadline.bold())
                            Text(text.options.filter { q.correct.contains($0.id) }.map(\.label).joined(separator: " · ")).fixedSize(horizontal:false,vertical:true)
                        }
                        Text(rwText("Почему")).font(.subheadline.bold())
                        if resolved.authored { Text(resolved.original ? (q.explanation ?? "") : rwText(q.explanation ?? "")).fixedSize(horizontal:false,vertical:true) }
                        else { Text(rwText("Ответ взят из официального каталога. Пояснение к нему в каталоге не опубликовано.")).foregroundStyle(RoadTheme.muted) }
                    }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:20)).id("bank-feedback")
                    if let memo,memo.mode == .memo { LearningDiagramView(decision:memo,prompt:text.prompt,answer:text.options.filter { q.correct.contains($0.id) }.map(\.label).joined(separator:" · "),explanation:"").id(q.id) }
                    if mode=="interactive",let candidate=visual.flatMap({SceneTrace(scene:$0)}) ?? memo?.diagram.flatMap({SceneTrace(diagram:$0,country:country)}) {
                        Button(rwText("Закрепить движение пальцем")) { trace=candidate;traceSheet=true }.frame(minHeight:44)
                    }
                    DisclosureGroup(rwText("Правило и источник")) {
                        if resolved.authored { Text((q.rulePoints ?? []).joined(separator:", ")).font(.footnote);Link(rwText("Открыть первоисточник"),destination:URL(string:q.sourceURL ?? authoredBank!.sourceURL)!).frame(minHeight:44) }
                        else { Link(rwText("Источник · строка \(q.sourceRow)"),destination:URL(string:"https://www.gov.pl/web/infrastruktura/jak-uzyskac-prawo-jazdy")!).frame(minHeight:44) }
                    }
                    if let course=learning.library.understanding[country] {
                        if let concept=course.cases.first(where:{$0.baseQuestionID==q.id})?.conceptID {
                            NavigationLink { UnderstandingLessonView(course:course,conceptID:concept) } label: { Label(rwText("Разобрать причину в другом примере"),systemImage:"lightbulb").frame(minHeight:44) }
                        } else {
                            NavigationLink { UnderstandingCourseView(country:country) } label: { Label(rwText("Разобрать ситуации Roadwise"),systemImage:"lightbulb").frame(minHeight:44) }
                        }
                    }
                }
                if resolved.translated { Text(rwText("Машинный перевод · не проверен редактором")).font(.caption).foregroundStyle(RoadTheme.muted) }
            }.padding(20) }.safeAreaInset(edge:.bottom) {
                PrimaryButton(title:checked ? rwText(index+1==questions.count ? "Результат" : "Следующий вопрос") : rwText(selection == nil ? "Выбери один ответ" : "Проверить ответ"),disabled:selection==nil) {
                    if !checked {
                        checked=true
                        let correct=q.correct == [selection ?? ""]
                        responses.append(.init(questionID:q.id,fingerprint:q.fingerprint,selected:selection ?? "",correct:correct))
                        if correct { score+=1;GameHaptics.success() } else { GameHaptics.warning() }
                        UIAccessibility.post(notification:.announcement,argument:rwText(correct ? "Верно" : "Есть ошибка")+". "+rwText("Разбор доступен ниже"))
                        proxy.scrollTo("bank-feedback",anchor:.center)
                    } else if index+1==questions.count { finished=true;saveResult() }
                    else {
                        index+=1;selection=nil;checked=false
                        if lessonID != nil && StudyChunk.isStoppingPoint(after:index,total:questions.count) {
                            checkpointSaved=persistDraft();pausedAtCheckpoint=true
                        } else { proxy.scrollTo("bank-top",anchor:.top) }
                    }
                    if !pausedAtCheckpoint { _=persistDraft() }
                }.accessibilityIdentifier("bank-check").padding(.horizontal,20).padding(.vertical,10).background(.bar)
            }
        }
    }
    @ViewBuilder private func answerChoices(_ text:BankText,q:BankQuestion)->some View {
        ForEach(text.options) { option in
            Button {
                guard !checked else { return };selection=option.id;GameHaptics.selection()
            } label: {
                HStack(spacing:12) {
                    VStack(alignment:.leading,spacing:5) {
                        Text(option.label).multilineTextAlignment(.leading)
                        if checked && selection==option.id { Text(rwText("Твой ответ")).font(.caption.bold()) }
                        if checked && q.correct.contains(option.id) { Text(rwText("Правильный ответ")).font(.caption.bold()) }
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    Image(systemName:checked && q.correct.contains(option.id) ? "checkmark.circle.fill" : checked && selection==option.id ? "xmark.circle" : selection==option.id ? "largecircle.fill.circle" : "circle")
                }.padding(14).frame(minHeight:48).foregroundStyle(RoadTheme.ink)
                    .background(selection==option.id ? Color.roadBlue.opacity(0.1) : RoadTheme.surface,in:RoundedRectangle(cornerRadius:18))
                    .overlay { RoundedRectangle(cornerRadius:18).strokeBorder(checked && q.correct.contains(option.id) || selection==option.id ? Color.roadBlue : Color.clear,lineWidth:1.5) }
            }.buttonStyle(RoadPressStyle()).allowsHitTesting(!checked)
                .accessibilityIdentifier("bank-answer-"+option.id).accessibilityAddTraits(selection==option.id ? .isSelected : [])
        }
    }

}
struct SourcesView: View {
    private static func sourceDate(_ value:String,language:AppLanguage)->String {
        let parser=ISO8601DateFormatter()
        parser.formatOptions=[.withInternetDateTime,.withFractionalSeconds]
        let date=parser.date(from:value)
        parser.formatOptions=[.withInternetDateTime]
        if let date=date ?? parser.date(from:value) { return date.formatted(Date.FormatStyle(date:.abbreviated,time:.shortened).locale(Locale(identifier:language.rawValue))) }
        let day=DateFormatter();day.locale=Locale(identifier:"en_US_POSIX");day.dateFormat="yyyy-MM-dd"
        return day.date(from:value)?.formatted(Date.FormatStyle(date:.abbreviated,time:.omitted).locale(Locale(identifier:language.rawValue))) ?? value
    }
    var ids: [String]? = nil
    @EnvironmentObject private var learning: LearningModel
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings:SettingsModel
    var body: some View {
        List {
            Section { Text(rwText("Получение источника не означает проверку занятий преподавателем. Материалы и переводы пока проходят редакционную проверку.")).font(.footnote) }
            if let notice = learning.sourceNotice { Section { Text(notice).font(.subheadline).foregroundStyle(.secondary) } }
            ForEach(learning.sources.filter { ids == nil || $0.country == "DE" }.sorted { ($0.country==settings.country ? 0 : 1)<($1.country==settings.country ? 0 : 1) }) { source in
                Section(learning.library.countryName(source.country)) {
                    Text(rwText(source.title)).font(.headline)
                    Text(rwText(source.coverage)).font(.subheadline)
                    Label(source.stale == true ? rwText("Сохранённая копия") : rwText("Получено из API"),systemImage:source.stale == true ? "clock" : "checkmark.circle").font(.caption)
                    Text(rwText("Источник получен: ") + Self.sourceDate(source.retrievedAt,language:settings.language) + "\n" + source.revision).font(.caption).foregroundStyle(.secondary)
                    Link(source.sourceName,destination:URL(string:source.sourceUrl)!)
                    ForEach(source.sections.filter { ids == nil || ids!.contains($0.id) }) { section in
                        DisclosureGroup(section.title) { Text(section.text).font(.subheadline).textSelection(.enabled); if let url = section.url, let destination = URL(string:url) { Link(rwText("Оригинал"),destination:destination) } }
                    }
                    Text(source.attribution).font(.caption).foregroundStyle(.secondary)
                }
            }
            if ids == nil {
                ForEach(learning.library.countries.sorted { ($0.country==settings.country ? 0 : 1)<($1.country==settings.country ? 0 : 1) }) { country in
                    if let bank=learning.library.authoredBank(country:country.country) {
                        Section(rwText("Занятия Roadwise · ") + rwText(country.name)) {
                            Text(rwText("Подготовлено: ") + bank.retrievedAt + rwText(". Материалы включены в сборку; кнопка обновления API не переписывает задания.")).font(.caption).foregroundStyle(.secondary)
                            Link(rwText("Основной первоисточник"),destination:URL(string:bank.sourceURL)!)
                            ForEach(Array((bank.sources ?? []).enumerated()),id:\.offset) { _,source in
                                if let url=URL(string:source.url),url.scheme == "https" {
                                    Link(source.title ?? source.url,destination:url).font(.subheadline)
                                    if let edition=source.edition ?? source.editionDate { Text(edition).font(.caption).foregroundStyle(.secondary) }
                                }
                            }
                            if let notes=bank.coverageNotes,!notes.isEmpty { DisclosureGroup(rwText("Что ещё на проверке")) { ForEach(Array(notes.enumerated()),id:\.offset) { _,note in Text(rwText(note)).font(.footnote).foregroundStyle(.secondary) } } }
                        }
                    }
                }
            }
            Section { Button(rwText("Обновить источники")) { Task { await learning.refreshSources(force:true) } }; Link(rwText("Лицензия CC BY-SA 4.0 для банка Польши"),destination:URL(string:"https://creativecommons.org/licenses/by-sa/4.0/")!) }
        }.navigationTitle(rwText("Правила и источники")).navigationBarTitleDisplayMode(.inline)
            .toolbar { if ids != nil { ToolbarItem(placement:.confirmationAction) { Button(rwText("Готово")) { dismiss() } } } }
    }
}

struct StudyResumeLink:View {
    let country:String
    @EnvironmentObject private var learning:LearningModel
    var body:some View {
        if let draft=learning.studyDraft(country:country) {
            NavigationLink {
                if draft.theoryPage != nil,let lesson=learning.library.authoredBank(country:country)?.lessons.first(where:{$0.id==draft.lessonID}) { AuthoredLessonView(country:country,lesson:lesson) }
                else { BankSession(questions:draft.questionIDs.compactMap { id in learning.library.allBankQuestions.first { $0.id==id } },lessonID:draft.lessonID,mode:draft.mode) }
            } label: { Label { VStack(alignment:.leading,spacing:4) { Text(rwText("Продолжить с места остановки")).font(.headline);Text(rwText("Сохранено на iPhone")).font(.caption).foregroundStyle(.secondary) } } icon: { Image(systemName:"play.circle.fill") }.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Color.roadBlue.opacity(0.1),in:RoundedRectangle(cornerRadius:18)) }.buttonStyle(.plain)
        }
    }
}
struct LessonFinishHeader:View {
    let score,total:Int
    let country:String
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var appeared=false
    var body:some View {
        ZStack(alignment:.bottomLeading) {
            CountryLandscape(country:country,height:140,animated:false)
            LinearGradient(colors:[.clear,.black.opacity(0.7)],startPoint:.center,endPoint:.bottom)
            HStack { Label("\(score) / \(total)",systemImage:"flag.checkered").font(.title.bold().monospacedDigit());Spacer();Image(systemName:score==total ? "checkmark.circle.fill" : "arrow.clockwise.circle").font(.largeTitle) }.foregroundStyle(.white).padding(20)
        }.frame(height:140).clipShape(RoundedRectangle(cornerRadius:24)).opacity(appeared ? 1 : 0).offset(y:appeared || reduced ? 0 : 10)
        .onAppear { withAnimation(.easeOut(duration:0.24)) { appeared=true } }
    }
}

struct RoadResumeLink:View {
    @EnvironmentObject private var learning:LearningModel
    var body:some View {
        if let draft=learning.roadDraft() {
            NavigationLink {
                if draft.theoryPage != nil,let lesson=learning.library.curriculum.lessons.first(where:{$0.id==draft.lesson}) { LessonView(lesson:lesson) }
                else { ExerciseSession(exercises:draft.exerciseIDs.compactMap { id in learning.library.curriculum.exercises.first { $0.id==id } },kind:draft.kind,lesson:draft.lesson,title:draft.title) }
            } label: { Label(rwText("Продолжить с места остановки"),systemImage:"play.circle.fill").font(.headline).padding(16).frame(maxWidth:.infinity,alignment:.leading).background(Color.roadBlue.opacity(0.1),in:RoundedRectangle(cornerRadius:18)) }
        }
    }
}
