import SwiftUI
import Combine

struct PlusAccess<Content:View>:View {
    @EnvironmentObject private var plus:PlusModel
    @ViewBuilder let content:()->Content
    var body:some View { if plus.accessible { content() } else { PlusView() } }
}
struct PlusView:View {
    @EnvironmentObject private var plus:PlusModel
    @EnvironmentObject private var auth:AuthModel
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:24) {
            Image(systemName:"road.lanes.curved.left").font(.system(size:64)).foregroundStyle(Color.roadBlue).accessibilityHidden(true)
            Text(AppBrand.plusName).font(.largeTitle.bold())
            Text(rwText("Твой личный маршрут к уверенности")).font(.title2)
            ForEach(["Персональное повторение","Учебные экзамены","Интерактивная практика"],id:\.self) { Text(rwText($0)).font(.headline) }
            if !plus.salesEnabled { Notice(text:rwText("Во время тестирования Plus открыт бесплатно. Продажи ещё не запущены.")) }
            else if auth.user==nil { Text(rwText("Войди, чтобы подключить подписку.")) }
            else if plus.entitled { Label(rwText("Plus активен"),systemImage:"checkmark.seal.fill").foregroundStyle(RoadTheme.success) }
            else if plus.products.isEmpty { Notice(text:rwText("Подписки пока недоступны в магазине.")) }
            else { ForEach(plus.products,id:\.id) { product in
                Button { Task { await plus.purchase(product) } } label: {
                    HStack { VStack(alignment:.leading) { Text(product.displayName).font(.headline);Text(product.description).font(.caption) };Spacer();Text(product.displayPrice).bold() }.padding(18).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:20))
                }.disabled(plus.busy)
            } }
            if plus.salesEnabled { Button(rwText("Восстановить покупки")) { Task { await plus.restore() } }.disabled(plus.busy || auth.user==nil).frame(minHeight:44) }
            if let message=plus.message { Notice(text:message) }
            if plus.salesEnabled {
                Text(rwText("Подписка продлевается автоматически. Управление и отмена — в настройках Apple ID.")).font(.footnote).foregroundStyle(.secondary)
                Link(rwText("Управлять подпиской"),destination:URL(string:"https://apps.apple.com/account/subscriptions")!).frame(minHeight:44)
            }
            NavigationLink(rwText("Конфиденциальность и условия")) { PrivacyView() }
        }.padding(24) }.background(RoadTheme.canvas).navigationTitle(AppBrand.plusName).task { await plus.refresh() }
    }
}
struct PersonalPlanView:View {
    var country:String?=nil
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @EnvironmentObject private var study:StudyModel
    @Environment(\.dismiss) private var dismiss
    private var code:String { country ?? settings.country }
    private var bank:AuthoredBank? { learning.library.authoredBank(country:code) }
    private var questions:[BankQuestion] { bank?.questions ?? [] }
    private var topics:[TopicMastery] { PersonalLearning.topics(results:learning.bankResults,questions:questions) }
    private var goal:StudyGoal { study.country==code ? study.goal : StudyGoalStore().load(owner:learning.accountKey,country:code) }
    private func title(_ topic:TopicMastery)->String {
        let ids=Set(questions.filter { $0.topic==topic.id }.map(\.id))
        return rwText(bank?.lessons.first { !$0.questionIDs.filter { ids.contains($0) }.isEmpty }?.title ?? "Повторение")
    }
    var body:some View {
        PlusAccess { List {
            if let bank {
                let agenda=DailyAgenda.make(bank:bank,results:learning.bankResults,goal:goal)
                let casesToday=learning.library.understanding[code].map { UnderstandingProgress.answeredToday(course:$0,records:learning.understandingResponses) } ?? 0
                let today=agenda.answeredToday+casesToday
                Section(learning.library.countryName(code)) {
                    LearningNextStep(country:code,hero:false)
                    LabeledContent(rwText("Вопросов сегодня"),value:"\(min(today,agenda.target)) / \(agenda.target)")
                    ProgressView(value:Double(min(today,agenda.target)),total:Double(agenda.target))
                    Text(rwText(today>=agenda.target ? "Дневная цель выполнена" : "Сначала продолжение, затем повторение и новая тема.")).font(.footnote).foregroundStyle(RoadTheme.muted)
                    if country != nil && code != settings.country {
                        Text(rwText("Это план страны из уведомления. Текущая страна приложения не изменена.")).font(.footnote)
                        Button(rwText("Открыть курс этой страны")) { settings.selectCountry(code);dismiss() }
                    }
                }
                Section(rwText("Есть вопросы для повторения")) {
                    let weak=topics.filter { $0.practiced>0 && $0.accuracy<0.8 }
                    if weak.isEmpty { Text(rwText("Тем с низкой точностью пока нет. Неизученные темы не считаются ошибками.")).foregroundStyle(RoadTheme.muted) }
                    ForEach(weak) { topic in
                        let topicQuestions=questions.filter { $0.topic==topic.id }
                        let wrong=BankProgress.mistakes(learning.bankResults,questions:topicQuestions)
                        NavigationLink { BankSession(questions:Array(wrong.prefix(5)),mode:"review") } label: {
                            VStack(alignment:.leading,spacing:6) { Text(title(topic)).font(.headline);Text(rwText("Верно при последнем ответе")+": \(topic.correct) / \(topic.practiced)").font(.caption).foregroundStyle(RoadTheme.muted) }
                        }.disabled(!learning.ready || wrong.isEmpty)
                    }
                }
                Section {
                    DisclosureGroup(rwText("Прогресс по темам")) {
                        ForEach(topics) { topic in VStack(alignment:.leading,spacing:6) {
                            Text(title(topic)).font(.subheadline.bold())
                            Text(rwText("Пройдено")+" \(topic.practiced) / \(topic.total)").font(.footnote)
                            Text(rwText("Закреплено повторением")+" \(topic.retained) / \(topic.total)").font(.footnote).foregroundStyle(RoadTheme.muted)
                        }.padding(.vertical,6) }
                        Text(rwText("Закреплено — верно в два разных дня. Ошибка возвращает вопрос в повторение.")).font(.footnote).foregroundStyle(RoadTheme.muted)
                    }
                    DisclosureGroup(rwText("Нагрузка и дата экзамена")) {
                        LabeledContent(rwText("Минут в день"),value:"\(goal.minutes)")
                        if let days=DailyAgenda.daysToExam(goal.examDate) {
                            LabeledContent(rwText("Дней до экзамена"),value:"\(max(0,days))")
                            Text(rwText("План — ориентир по нагрузке, а не обещание сдачи экзамена.")).font(.footnote)
                        }
                    }
                    if code==settings.country { NavigationLink { StudySettingsView() } label: { Label(rwText("Цель и напоминания"),systemImage:"slider.horizontal.3") } }
                    NavigationLink { UnfinishedStudiesView(country:code) } label: { Label(rwText("Продолжить позже"),systemImage:"bookmark") }
                }
            }
        }.navigationTitle(rwText("План на сегодня")) }
    }
}
struct ExamStartView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @State private var attempt:TimedAttempt?
    @State private var officialPL=true
    @State private var replaceAttempt=false
    @State private var error:String?
    private var profile:TrainingExamProfile { .profile(settings.country) }
    var body:some View {
        PlusAccess { ScrollView { VStack(alignment:.leading,spacing:22) {
            Image(systemName:"timer").font(.system(size:64)).foregroundStyle(Color.roadBlue).accessibilityHidden(true)
            Text(rwText("Учебный экзамен")).font(.largeTitle.bold())
            Text(learning.library.countryName(settings.country)).font(.title2)
            HStack { Label("\(profile.questionCount)",systemImage:"list.bullet");Spacer();Label(rwText("\(profile.minutes) мин"),systemImage:"clock") }.font(.title2.monospacedDigit())
            if settings.country=="PL" { Picker(rwText("Тип материалов"),selection:$officialPL) { Text(rwText("Официальные вопросы")).tag(true);Text(rwText("Задания Roadwise")).tag(false) }.pickerStyle(.segmented) }
            if settings.country=="PL" && officialPL { Text(rwText("Только открытая текстовая часть. Медиа отсутствуют; это не полный официальный экзамен.")).font(.subheadline) }
            DisclosureGroup(rwText("Что воспроизводит тренировка")) {
                Notice(text:rwText(settings.country=="PL" && officialPL ? "Текстовая версия Польши: 32 вопроса, 25 минут, 20 + 12, порог 68 из 74. Без медиа. На вопрос нельзя вернуться; 20 + 15 секунд для базового вопроса, 50 секунд для специального." : profile.limitation))
            }
            Text(rwText("Ответы и пояснения откроются после завершения. Таймер продолжает идти при сворачивании приложения.")).font(.subheadline)
            if let draft=learning.examDraft(country:settings.country) {
                PrimaryButton(title:rwText(draft.remaining()>0 ? "Продолжить экзамен" : "Открыть результат"),disabled:!learning.ready) { attempt=draft }
                Text(rwText("Незавершённая попытка сохранена. Таймер продолжает идти.")).font(.footnote).foregroundStyle(RoadTheme.muted)
                Button(rwText("Начать новую попытку")) { replaceAttempt=true }.frame(minHeight:44).disabled(!learning.ready)
            } else { PrimaryButton(title:rwText("Начать экзамен"),disabled:!learning.ready) { start() } }
            if let error { Notice(text:error) }
            if let url=profile.sourceURL { Link(rwText("Формат · источник"),destination:URL(string:url)!) }
        }.padding(24) }.background(RoadTheme.canvas).navigationTitle(rwText("Учебный экзамен")) }
        .fullScreenCover(item:$attempt) { value in NavigationStack { TimedExamView(initial:value) } }
        .confirmationDialog(rwText("Заменить незавершённый экзамен?"),isPresented:$replaceAttempt,titleVisibility:.visible) {
            Button(rwText("Начать новую попытку"),role:.destructive) { start() }
            Button(rwText("Отмена"),role:.cancel) {}
        } message: { Text(rwText("Ответы текущей незавершённой попытки будут заменены. Завершённая история сохранится.")) }
    }
    private func start() {
                var buckets=Dictionary(grouping:learning.library.authoredQuestions(country:settings.country).shuffled(),by:{ $0.topic ?? "" })
                var selected:[BankQuestion]=[]
                while selected.count<profile.questionCount {
                    var added=false
                    for key in buckets.keys.sorted() where selected.count<profile.questionCount {
                        if let q=buckets[key]?.popLast() { selected.append(q);added=true }
                    }
                    if !added { break }
                }
                if settings.country=="PL" && officialPL { selected=ExamFactory.poland(learning.library.availableQuestions) ?? [] }
                guard selected.count==profile.questionCount else { error=rwText("Недостаточно вопросов для выбранного формата.");return }
                let value=TimedAttempt(country:settings.country,questions:selected,minutes:profile.minutes,ownerID:learning.accountKey)
                do { try learning.saveExamDraft(value);attempt=value } catch { self.error=error.localizedDescription }
    }
}
extension TimedAttempt:Identifiable {}
struct TimedExamView:View {
    let initial:TimedAttempt
    @State private var attempt:TimedAttempt
    @State private var index=0
    @State private var finished=false
    @State private var original=false
    @State private var confirm=false
    @State private var error:String?
    @State private var review=false
    @State private var questionMap=false
    @State private var confirmExit=false
    @State private var saved=false
    @State private var finishedAt:Double?
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @EnvironmentObject private var auth:AuthModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    private let ticks=Timer.publish(every:1,on:.main,in:.common).autoconnect()
    init(initial:TimedAttempt){self.initial=initial;_attempt=State(initialValue:initial);_index=State(initialValue:min(initial.position,initial.questions.count-1))}
    private var question:BankQuestion { attempt.questions[index] }
    private var profile:TrainingExamProfile { .profile(attempt.country) }
    private func text(_ q:BankQuestion)->BankText {
        ResolvedQuestionText.resolve(q,translation:learning.library.translations.questions[q.sourceId],language:settings.language,preferOriginal:original,catalog:.shared).text
    }
    private func tick(){
        guard !finished,attempt.ownerID==learning.accountKey else { return }
        if attempt.polishSource { attempt.catchUpPolish();if attempt.position>=attempt.questions.count { finish();return };index=attempt.position }
        if attempt.remaining()==0 { finish() }
    }
    private func finish() {
        guard !finished,attempt.ownerID==learning.accountKey else { return };finished=true;finishedAt=Date().timeIntervalSince1970
        saveResult()
    }
    private func saveResult() {
        guard !saved,attempt.ownerID==learning.accountKey else { return }
        do {
            try learning.saveBank(id:attempt.id,answers:attempt.responses(),original:original,mode:"exam",totalQuestions:attempt.questions.count,duration:max(0,min(finishedAt ?? Date().timeIntervalSince1970,attempt.deadline)-attempt.startedAt))
            try learning.clearExamDraft(country:attempt.country);saved=true
            Task { await learning.sync(auth:auth) }
        }catch { self.error=error.localizedDescription }
    }
    var body:some View {
        Group {
            if finished { ScrollView { VStack(spacing:22) {
                let score=attempt.responses().filter(\.correct).count
                Image(systemName:"flag.checkered").font(.system(size:60)).foregroundStyle(Color.roadBlue)
                Text("\(score) / \(attempt.questions.count)").font(.largeTitle.bold())
                if attempt.polishSource { Text("\(attempt.weightedScore) / 74").font(.title.bold());Text(rwText(attempt.weightedScore>=68 ? "Учебный порог достигнут" : "Есть темы для повторения")) }
                else if let pass=profile.passCorrect { Text(rwText(score>=pass ? "Учебный порог достигнут" : "Есть темы для повторения")).font(.title2) }
                Text(rwText(attempt.polishSource ? "Только открытая текстовая часть. Медиа отсутствуют; это не полный официальный экзамен." : profile.limitation)).font(.subheadline)
                if saved { LearningSaveStatus() }
                if let error { Notice(text:error);Button(rwText("Повторить сохранение")) { saveResult() } }
                Button(rwText("Разобрать ответы")) { review=true }.font(.headline).frame(minHeight:44)
                PrimaryButton(title:rwText("Готово")) { dismiss() }
            }.padding(24) } }
            else { ScrollViewReader { proxy in ScrollView { VStack(alignment:.leading,spacing:18) {
                TimelineView(.periodic(from:.now,by:1)) { context in
                    let seconds=attempt.remaining(now:context.date.timeIntervalSince1970)
                    HStack { Text("\(index+1) / \(attempt.questions.count)");Spacer();Label(String(format:"%02d:%02d",seconds/60,seconds%60),systemImage:"timer").monospacedDigit().foregroundStyle(seconds<60 ? RoadTheme.warning : Color.roadBlue) }.font(.headline)
                }
                let resolved=ResolvedQuestionText.resolve(question,translation:learning.library.translations.questions[question.sourceId],language:settings.language,preferOriginal:original,catalog:.shared)
                if resolved.fallback { Text(rwText("Перевод недоступен · показан исходный текст")).font(.footnote).foregroundStyle(.secondary) }
                if settings.language != resolved.sourceLanguage { QuestionLanguageMenu(resolved:resolved,language:settings.language,preferOriginal:$original) }
                if attempt.polishSource { Text(rwText(attempt.reading ? "Прочитай вопрос" : "Выбери ответ")+" · "+Duration.seconds(attempt.phaseRemaining()).formatted(.units(allowed:[.seconds],width:.abbreviated))).font(.headline).foregroundStyle(Color.roadBlue) }
                let displayed=text(question)
                Text(displayed.prompt).font(.title2.bold()).fixedSize(horizontal:false,vertical:true).id("exam-question").accessibilityAddTraits(.isHeader)
                if !attempt.reading { ForEach(displayed.options) { option in
                    Button { guard attempt.remaining()>0 else { finish();return };if attempt.polishSource && attempt.phaseRemaining()==0 { tick();return };attempt.selections[question.id]=option.id;persist();GameHaptics.selection() } label: {
                        HStack { Text(option.label).multilineTextAlignment(.leading).frame(maxWidth:.infinity,alignment:.leading);Image(systemName:attempt.selections[question.id]==option.id ? "largecircle.fill.circle" : "circle") }.padding(16).foregroundStyle(RoadTheme.ink).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:18))
                    }.buttonStyle(RoadPressStyle()).accessibilityAddTraits(attempt.selections[question.id]==option.id ? .isSelected : [])
                }
                } else { Button(rwText("Перейти к ответам")) { attempt.answerPhase();persist() }.frame(minHeight:44) }
                if !attempt.polishSource {
                Button { if attempt.flagged.contains(question.id) { attempt.flagged.remove(question.id) } else { attempt.flagged.insert(question.id) };persist() } label: { Label(rwText(attempt.flagged.contains(question.id) ? "Снять отметку" : "Отметить для возврата"),systemImage:attempt.flagged.contains(question.id) ? "flag.fill" : "flag") }.frame(minHeight:44).accessibilityAddTraits(attempt.flagged.contains(question.id) ? .isSelected : [])
                Button(rwText("Карта вопросов")) { questionMap=true }.frame(minHeight:44)
                }
                if let error { Notice(text:error) }
            }.padding(20) }.safeAreaInset(edge:.bottom) {
                HStack { if !attempt.polishSource { Button(rwText("Назад")) { index=max(0,index-1);attempt.lockedIndex=index;persist() }.disabled(index==0).frame(minHeight:44) };Spacer();Button(rwText(index+1==attempt.questions.count ? "Завершить" : attempt.selections[question.id]==nil ? "Пропустить" : "Следующий вопрос")) { if attempt.polishSource { attempt.nextPolish();if attempt.position==attempt.questions.count { finish() } else { index=attempt.position;persist() } } else if index+1==attempt.questions.count { confirm=true } else { index+=1;attempt.lockedIndex=index;persist() } }.font(.headline).frame(minHeight:44).disabled(attempt.polishSource && attempt.reading) }.padding(20).background(.bar)
            }.onChange(of:index) { _,_ in proxy.scrollTo("exam-question",anchor:.top);UIAccessibility.post(notification:.announcement,argument:rwText("Вопрос")+" \(index+1)") } } }
        }.background(RoadTheme.canvas).navigationTitle(rwText("Учебный экзамен")).navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement:.topBarLeading) { Button { if finished { dismiss() } else { confirmExit=true } } label: { Image(systemName:"xmark") }.accessibilityLabel(rwText("Закрыть")) };ToolbarItem(placement:.topBarTrailing) { if !finished { Button(rwText("Завершить")) { confirm=true } } } }
        .confirmationDialog(rwText("Завершить попытку?"),isPresented:$confirm,titleVisibility:.visible) { Button(rwText("Завершить")) { finish() } } message:{ Text(rwText("Без ответа")+": \(attempt.questions.count-attempt.selections.count). "+rwText("Эти вопросы не принесут баллов.")) }
        .confirmationDialog(rwText("Выйти из экзамена?"),isPresented:$confirmExit,titleVisibility:.visible) {
            Button(rwText("Сохранить и выйти")) { if persist() { dismiss() } }
            Button(rwText("Продолжить экзамен"),role:.cancel) {}
        } message: { Text(rwText("Таймер продолжится до ")+Date(timeIntervalSince1970:attempt.deadline).formatted(date:.omitted,time:.shortened)+". "+rwText("Вернись до этого времени, чтобы продолжить.")) }
        .sheet(isPresented:$questionMap) { NavigationStack { List {
            ForEach(Array(attempt.questions.enumerated()),id:\.element.id) { i,q in
                Button { index=i;attempt.lockedIndex=i;_=persist();questionMap=false } label: {
                    HStack { Text(rwText("Вопрос")+" \(i+1)");Spacer();if attempt.flagged.contains(q.id) { Image(systemName:"flag.fill") };Text(rwText(attempt.selections[q.id]==nil ? "Без ответа" : "Ответ выбран")) }
                }.accessibilityValue(rwText(attempt.flagged.contains(q.id) ? "Отмечен для возврата" : "Не отмечен")).accessibilityAddTraits(i==index ? .isSelected : [])
            }
        }.navigationTitle(rwText("Карта вопросов")).toolbar { ToolbarItem(placement:.confirmationAction) { Button(rwText("Готово")) { questionMap=false } } } } }
        .onReceive(ticks) { _ in tick() }
        .onChange(of:attempt.reading) { _,reading in if attempt.polishSource { UIAccessibility.post(notification:.announcement,argument:rwText(reading ? "Прочитай вопрос" : "Выбери ответ")) } }
        .onChange(of:phase) { _,value in if value == .active { tick() };if value != .active && !finished { persist() } }
        .onAppear { tick() }
        .sheet(isPresented:$review) { NavigationStack { ExamReviewView(attempt:attempt,original:original) } }
    }
    @discardableResult private func persist()->Bool {
        guard !finished,attempt.ownerID==learning.accountKey else { return false }
        do { try learning.saveExamDraft(attempt);return true } catch { self.error=error.localizedDescription;return false }
    }
}
struct ExamReviewView:View {
    let attempt:TimedAttempt
    let original:Bool
    @EnvironmentObject private var settings:SettingsModel
    @EnvironmentObject private var learning:LearningModel
    @Environment(\.dismiss) private var dismiss
    @State private var filter="mistakes"
    @State private var retry=false
    private var wrong:[BankQuestion] { attempt.questions.filter { attempt.selections[$0.id] != nil && $0.correct != [attempt.selections[$0.id]!] } }
    private var visible:[BankQuestion] { filter=="mistakes" ? wrong : filter=="unanswered" ? attempt.questions.filter { attempt.selections[$0.id]==nil } : attempt.questions }
    var body:some View { List {
        Section {
            Picker(rwText("Ответы"),selection:$filter) { Text(rwText("Ошибки")).tag("mistakes");Text(rwText("Без ответа")).tag("unanswered");Text(rwText("Все")).tag("all") }.pickerStyle(.segmented)
            if visible.isEmpty { Text(rwText("В этой группе вопросов нет")).foregroundStyle(RoadTheme.muted) }
        }
        ForEach(visible) { q in
            let selected=attempt.selections[q.id]
            let resolved=ResolvedQuestionText.resolve(q,translation:learning.library.translations.questions[q.sourceId],language:settings.language,preferOriginal:original,catalog:.shared)
            let text=resolved.text
            Section { DisclosureGroup {
                Text(rwText("Твой ответ")+": "+(text.options.first(where:{$0.id==selected})?.label ?? rwText("Без ответа"))).font(.subheadline)
                Text(rwText("Правильный ответ")+": "+text.options.filter { q.correct.contains($0.id) }.map(\.label).joined(separator:" · ")).font(.subheadline.bold())
                Text(resolved.original ? (q.explanation ?? "") : rwText(q.explanation ?? "Ответ взят из официального каталога. Пояснение к нему в каталоге не опубликовано.")).font(.subheadline)
                Link(rwText("Правило и источник"),destination:URL(string:q.sourceURL ?? "https://www.gov.pl/web/infrastruktura/jak-uzyskac-prawo-jazdy")!).frame(minHeight:44)
            } label: { Label(text.prompt,systemImage:q.correct == [selected ?? ""] ? "checkmark.circle" : "exclamationmark.circle").font(.headline) } }
        }
    }.navigationTitle(rwText("Разбор ответов")).safeAreaInset(edge:.bottom) {
        VStack(spacing:8) {
            if !wrong.isEmpty { PrimaryButton(title:rwText("Повторить ошибки")+" · \(min(10,wrong.count))",disabled:!learning.ready) { retry=true } }
            Button(rwText("Готово")) { dismiss() }.frame(minHeight:44)
        }.padding(16).background(.bar)
    }.fullScreenCover(isPresented:$retry) { NavigationStack { BankSession(questions:Array(wrong.prefix(10)),mode:"review") } } }
}

struct LessonTier<Content:View>:View {
    let free:Bool
    @ViewBuilder let content:()->Content
    var body:some View { if free { content() } else { PlusAccess { content() } } }
}
