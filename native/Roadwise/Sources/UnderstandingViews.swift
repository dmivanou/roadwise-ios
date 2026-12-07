import SwiftUI

// Learner's task: choose a road action and identify its decisive condition.
// Existing road surfaces, semantic type, 20pt inset and stable bottom action keep attention on the case.
struct UnderstandingCourseView:View {
    let country:String
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    private var course:UnderstandingCourse? { learning.library.understanding[country] }
    var body:some View {
        ScrollView { VStack(alignment:.leading,spacing:24) {
            Text(rwText("Понимание правил")).font(.largeTitle.bold())
            Text(rwText("Разобранный пример → твоё решение и причина → новая ситуация.")).font(.headline)
            if let course,let bank=learning.library.authoredBank(country:country) {
                let due=UnderstandingProgress.dueConcepts(course:course,records:learning.understandingResponses)
                let started=UnderstandingProgress.started(course:course,records:learning.understandingResponses)
                let attempts=UnderstandingProgress.transferAttempts(course:course,records:learning.understandingResponses)
                HStack(alignment:.top,spacing:24) {
                    metric(rwText("Тем начато"),value:"\(started.count) / \(course.conceptIDs.count)")
                    metric(rwText("Новые ситуации · первая попытка"),value:"\(UnderstandingProgress.firstTransferSuccesses(course:course,records:learning.understandingResponses)) / \(attempts)")
                }.padding(20).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22))
                Text(rwText("Ещё не пройдено")+": \(course.cases.filter{$0.role=="transfer"}.count-attempts)").font(.footnote).foregroundStyle(RoadTheme.muted)
                Text(rwText("Верный результат требует правильного действия и причины. Это не процент готовности к экзамену.")).font(.footnote).foregroundStyle(RoadTheme.muted)
                if !due.isEmpty {
                    NavigationLink { UnderstandingLessonView(course:course,conceptID:due[0],review:true) } label: { Label(rwText(UnderstandingProgress.hasUnresolvedMistake(concept:due[0],course:course,records:learning.understandingResponses) ? "Разобрать ошибку" : "Проверить через время"),systemImage:"calendar.badge.clock").font(.headline).padding(18).frame(maxWidth:.infinity).foregroundStyle(.white).background(RoadTheme.action,in:RoundedRectangle(cornerRadius:18)) }.disabled(!learning.ready)
                }
                ForEach(course.conceptIDs,id:\.self) { concept in
                    let draft=learning.understandingDraft(country:country,concept:concept)
                    NavigationLink { UnderstandingLessonView(course:course,conceptID:concept,review:started.contains(concept)) } label: {
                        HStack(spacing:14) {
                            Image(systemName:draft != nil ? "bookmark" : started.contains(concept) ? "arrow.clockwise" : "road.lanes").font(.title3).foregroundStyle(Color.roadBlue)
                            VStack(alignment:.leading,spacing:6) {
                                Text(course.title(concept:concept,bank:bank,language:settings.language)).font(.headline)
                                Text(rwText(draft != nil ? "Продолжить" : due.contains(concept) ? "Пора повторить" : started.contains(concept) ? "Повторить разбор" : "Пример, действие и причина")).font(.subheadline).foregroundStyle(RoadTheme.muted)
                            };Spacer(minLength:4);Image(systemName:"chevron.right").font(.caption).foregroundStyle(RoadTheme.muted)
                        }.padding(18).frame(maxWidth:.infinity,minHeight:60,alignment:.leading).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22))
                    }.buttonStyle(RoadPressStyle()).foregroundStyle(RoadTheme.ink).disabled(!learning.ready)
                }
                NavigationLink { ExamPreparationView(country:country) } label: { Label(rwText("Экзаменационная практика"),systemImage:"checklist").frame(minHeight:44) }
                DisclosureGroup(rwText("Что измеряется")) {
                    Text(rwText("Действие и причина")).font(.subheadline)
                    Text(rwText("Новые ситуации · первая попытка")).font(.subheadline)
                    Text(rwText("Проверить через время")).font(.subheadline)
                    ShareLink(item:UnderstandingEvidence.make(course:course,records:learning.understandingResponses).json) { Label(rwText("Поделиться результатами без данных аккаунта"),systemImage:"square.and.arrow.up").frame(minHeight:44) }
                    Text(rwText("Отчёт содержит учебные ответы и относительное время. Имя, почта и точные даты не включены.")).font(.footnote).foregroundStyle(RoadTheme.muted)
                }
            } else { ContentUnavailableView(rwText("Материалы готовятся"),systemImage:"book.closed") }
            if let error=learning.understandingError { Notice(text:error) }
            if let notice=learning.incompatibleDraftNotice { Notice(text:notice) }
            Text(rwText("Авторские материалы и переводы Roadwise. Независимая проверка преподавателем ещё не завершена.")).font(.footnote).foregroundStyle(RoadTheme.muted)
            Text(rwText("История понимания и черновики сохраняются только на этом iPhone.")).font(.footnote).foregroundStyle(RoadTheme.muted)
        }.padding(20) }.background(RoadTheme.canvas).navigationTitle(learning.library.countryName(country)).navigationBarTitleDisplayMode(.inline)
    }
    private func metric(_ title:String,value:String)->some View { VStack(alignment:.leading,spacing:8) { Text(title).font(.caption).foregroundStyle(RoadTheme.muted);Text(value).font(.title2.bold().monospacedDigit()) }.frame(maxWidth:.infinity,alignment:.leading) }
}

struct UnderstandingLessonView:View {
    let course:UnderstandingCourse
    let conceptID:String
    var review=false
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.learningRouteExit) private var routeExit
    @Environment(\.scenePhase) private var phase
    @State private var draft:UnderstandingDraft?
    @State private var error:String?
    @State private var original=false
    @State private var exit=false
    @State private var finished=false
    @State private var pending:UnderstandingResponse?
    @State private var replay=0
    @State private var leaveWithoutSaving=false
    private var current:UnderstandingCase? { draft.flatMap { d in d.caseIDs.indices.contains(d.index) ? course.cases.first{$0.id==d.caseIDs[d.index]} : nil } }
    var body:some View {
        Group {
            if finished { completion }
            else if let draft,let current { content(current,draft:draft) }
            else { VStack(spacing:16) { if let error { Notice(text:error);Button(rwText("Повторить")) { prepare() }.frame(minHeight:44) } else { ProgressView() } }.padding(20) }
        }.background(RoadTheme.canvas).navigationTitle(rwText("Проверка понимания")).navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden,for:.tabBar).navigationBarBackButtonHidden(true)
            .toolbar { ToolbarItem(placement:.topBarLeading) { Button { if finished { dismiss() } else { exit=true } } label: { Image(systemName:"xmark") }.accessibilityLabel(rwText("Закрыть тренировку")) } }
            .confirmationDialog(rwText("Продолжить позже?"),isPresented:$exit,titleVisibility:.visible) {
                Button(rwText("Сохранить и выйти")) { if persist() { dismiss() } }
                if error != nil { Button(rwText("Выйти без последнего изменения"),role:.destructive) { leaveWithoutSaving=true;dismiss() } }
                Button(rwText("Отмена"),role:.cancel) {}
            } message: { Text(rwText(error == nil ? "Вернёшься к этому месту на этом iPhone." : "Последний выбор может не сохраниться. Ранее сохранённые ответы останутся на iPhone.")) }
            .task(id:learning.accountKey) { prepare() }
            .onChange(of:phase) { _,value in if value != .active && !finished { _=persist() } }
            .onDisappear { if !finished && !leaveWithoutSaving { _=persist() } }
    }
    private func content(_ c:UnderstandingCase,draft d:UnderstandingDraft)->some View {
        let text=c.text(language:settings.language,original:original)
        return ScrollViewReader { proxy in ScrollView { VStack(alignment:.leading,spacing:20) {
            LessonRouteContext(country: course.country, conceptID: conceptID)
            if UnderstandingHistory.revisedConceptIDs(learning.understandingResponses, owner: learning.accountKey, course: course).contains(conceptID) { RevisedMaterialNotice() }
            let familiar=learning.understandingResponses.contains{$0.id != d.responseID && $0.country==course.country && $0.caseID==c.id && $0.fingerprint==c.fingerprint}
            HStack { Text(rwText(c.role=="worked" ? "Разобранный пример" : familiar ? "Повтор знакомой ситуации" : c.role=="transfer" ? "Новая ситуация" : "Самостоятельное решение")).font(.subheadline.weight(.semibold));Spacer();Text("\(d.index+1) / \(d.caseIDs.count)").font(.subheadline.monospacedDigit()) }.foregroundStyle(RoadTheme.muted).id("understanding-top")
            ProgressView(value:Double(d.index),total:Double(d.caseIDs.count))
            if let error { Notice(text:error) }
            if settings.language != .ru { Toggle(rwText("Показать исходный текст"),isOn:$original).font(.subheadline) }
            Text(text.prompt).font(.body.weight(.semibold)).fixedSize(horizontal:false,vertical:true).accessibilityAddTraits(.isHeader)
            if let kind=c.scene {
                ScenePanel(kind:kind,replay:replay,height:250,allowReplay:c.role=="worked" || d.checked,prompt:text.prompt).id(c.id)
                if c.role=="worked" || d.checked { Button(rwText("Показать правильный проезд")) { replay+=1 }.frame(minHeight:44) }
            }
            if !d.checked || c.role == "worked", c.scene == nil, let spatial = UnderstandingSpatialVisual.make(for: c, country: course.country), let presentation = spatial.presentation(for: c, country: course.country, checked: d.checked) {
                UnderstandingSpatialView(presentation: presentation, prompt: text.prompt, answer: text.options.filter { c.correct.contains($0.id) }.map(\.label).joined(separator: " · "), explanation: text.reasonOptions.first { $0.id == c.correctReason }?.label ?? "").id(c.id)
            }
            if c.role=="worked" {
                Label(rwText("Решение"),systemImage:"arrow.triangle.turn.up.right.diamond").font(.headline).foregroundStyle(Color.roadBlue)
                Text(text.options.first{$0.id==c.correct[0]}?.label ?? "").font(.body.weight(.semibold))
                Text(rwText("Почему именно так")).font(.headline)
                Text(text.reasonOptions.first{$0.id==c.correctReason}?.label ?? "").font(.body)
                DisclosureGroup(rwText("Полное объяснение")) {
                    Text(text.explanation).font(.body).foregroundStyle(RoadTheme.muted).fixedSize(horizontal:false,vertical:true)
                }
            } else {
                Text(rwText("Выбери действие")).font(.headline)
                choices(text.options,selected:d.decision,checked:d.checked,correct:c.correct[0],kind:"decision")
                if d.decision != nil {
                    Text(text.reasonPrompt).font(.headline).id("understanding-reason")
                    choices(text.reasonOptions,selected:d.reason,checked:d.checked,correct:c.correctReason,kind:"reason")
                }
                if d.checked {
                    VStack(alignment:.leading,spacing:12) {
                        let action=c.correct == [d.decision ?? ""],reason=c.correctReason==d.reason
                        Label(rwText(action && reason ? "Действие и причина верны" : action ? "Действие верно · пересмотри причину" : reason ? "Причина верна · пересмотри действие" : "Разберём решение"),systemImage:action && reason ? "checkmark.circle" : "lightbulb").font(.headline)
                        if !action || !reason {
                            Text(rwText("Твой ответ")).font(.subheadline.bold())
                            Text(text.options.first { $0.id == d.decision }?.label ?? "").fixedSize(horizontal:false,vertical:true)
                            Text(text.reasonOptions.first { $0.id == d.reason }?.label ?? "").font(.subheadline).foregroundStyle(RoadTheme.muted).fixedSize(horizontal:false,vertical:true)
                        }
                        Text(rwText("Правильное решение")).font(.subheadline.bold())
                        Text(text.options.first { c.correct.contains($0.id) }?.label ?? "").fixedSize(horizontal:false,vertical:true)
                        Text(rwText("Почему именно так")).font(.subheadline.bold())
                        Text(text.reasonOptions.first { $0.id == c.correctReason }?.label ?? "").fixedSize(horizontal:false,vertical:true)
                        DisclosureGroup(rwText("Полное объяснение")) {
                            Text(text.explanation).fixedSize(horizontal:false,vertical:true).padding(.top,8)
                        }
                    }.padding(18).frame(maxWidth:.infinity,alignment:.leading).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:22)).id("understanding-feedback")
                    Text(rwText("Сохранено на iPhone")).font(.footnote).foregroundStyle(RoadTheme.muted)
                }
            }
            if c.role=="worked" || d.checked {
                if c.role != "worked", c.scene == nil, let spatial = UnderstandingSpatialVisual.make(for: c, country: course.country), let presentation = spatial.presentation(for: c, country: course.country, checked: d.checked) {
                    UnderstandingSpatialView(presentation: presentation, prompt: text.prompt, answer: text.options.filter { c.correct.contains($0.id) }.map(\.label).joined(separator: " · "), explanation: text.reasonOptions.first { $0.id == c.correctReason }?.label ?? "").id(c.id)
                } else if c.scene == nil, let condition = UnderstandingConditionVisual.make(for: c, country: course.country), condition.visible(for: c, country: course.country, checked: d.checked) {
                    UnderstandingConditionView(visual: condition, prompt: text.prompt, answer: text.options.filter { c.correct.contains($0.id) }.map(\.label).joined(separator: " · "), explanation: text.reasonOptions.first { $0.id == c.correctReason }?.label ?? "").id(c.id)
                } else if c.scene == nil, UnderstandingSpatialVisual.make(for: c, country: course.country) == nil, let memo = UnderstandingVisual.make(for: c, country: course.country), memo.visible(for: c, country: course.country, checked: d.checked) {
                    LearningDiagramView(diagram: memo.diagram, country: course.country, prompt: text.prompt, answer: text.options.filter { c.correct.contains($0.id) }.map(\.label).joined(separator: " · "), explanation: text.reasonOptions.first { $0.id == c.correctReason }?.label ?? "").id(c.id)
                }
                DisclosureGroup(rwText("Правило и источник")) {
                    Text(c.rulePoints.joined(separator:", ")).font(.footnote).textSelection(.enabled)
                    Link(rwText("Открыть первоисточник"),destination:URL(string:c.sourceURL)!).frame(minHeight:44)
                }
            }
            if settings.language != .ru && !original { Text(rwText("Машинный перевод · не проверен редактором")).font(.caption).foregroundStyle(RoadTheme.muted) }
        }.padding(20) }.onChange(of:d.decision) { old,new in if old==nil && new != nil && !d.checked { proxy.scrollTo("understanding-reason",anchor:.top) } }.safeAreaInset(edge:.bottom) {
            PrimaryButton(title:rwText(c.role=="worked" ? "Попробовать самостоятельно" : d.checked ? (d.index+1==d.caseIDs.count ? "Результат" : "Следующая ситуация") : "Проверить действие и причину"),disabled:!learning.ready || (c.role != "worked" && !d.checked && (d.decision==nil || d.reason==nil))) {
                if c.role=="worked" || d.checked { advance();proxy.scrollTo("understanding-top",anchor:.top) }
                else if commit(c) { proxy.scrollTo("understanding-feedback",anchor:.center) }
            }.accessibilityIdentifier("understanding-check").padding(.horizontal,20).padding(.vertical,10).background(.bar)
        } }
    }
    private func choices(_ options:[AnswerOption],selected:String?,checked:Bool,correct:String,kind:String)->some View {
        ForEach(options) { option in Button {
            guard !checked else { return }
            pending=nil
            if kind=="decision" { draft?.decision=option.id } else { draft?.reason=option.id }
            GameHaptics.selection();_=persist()
        } label: {
            HStack(spacing:12) { VStack(alignment:.leading,spacing:5) { Text(option.label).multilineTextAlignment(.leading)
                if checked && selected==option.id { Text(rwText("Твой ответ")).font(.caption.bold()) }
                if checked && correct==option.id { Text(rwText("Правильный ответ")).font(.caption.bold()) }
            };Spacer(minLength:4);Image(systemName:checked && correct==option.id ? "checkmark.circle.fill" : selected==option.id ? "largecircle.fill.circle" : "circle") }
                .padding(14).frame(maxWidth:.infinity,minHeight:48).foregroundStyle(RoadTheme.ink)
                .background(selected==option.id ? Color.roadBlue.opacity(0.1) : RoadTheme.surface,in:RoundedRectangle(cornerRadius:18))
                .overlay { RoundedRectangle(cornerRadius:18).strokeBorder(selected==option.id || checked && correct==option.id ? Color.roadBlue : Color.clear,lineWidth:1.5) }
        }.buttonStyle(RoadPressStyle()).disabled(checked).accessibilityAddTraits(selected==option.id ? .isSelected : []).accessibilityIdentifier("understanding-"+kind+"-"+option.id) }
    }
    private func prepare() {
        finished=false;pending=nil
        if let existing=learning.understandingDraft(country:course.country,concept:conceptID) { draft=existing.reconciled(records:learning.understandingResponses,course:course) }
        else {
            let cases=UnderstandingProgress.nextCases(concept:conceptID,course:course,records:learning.understandingResponses,review:review)
            draft = .init(id:UUID().uuidString,owner:learning.accountKey,country:course.country,conceptID:conceptID,caseIDs:cases.map(\.id),fingerprints:cases.map(\.fingerprint),mode:review ? "review" : "learn")
        }
        _=persist()
    }
    @discardableResult private func persist()->Bool {
        guard let draft,draft.owner==learning.accountKey else { return false }
        do { try learning.saveUnderstandingDraft(draft);error=nil;return true } catch { self.error=rwText(error.localizedDescription);return false }
    }
    private func commit(_ c:UnderstandingCase)->Bool {
        guard let d=draft,!d.checked,let decision=d.decision,let reason=d.reason,d.owner==learning.accountKey else { return false }
        if pending==nil {
            if let saved=learning.understandingResponses.first(where:{$0.id==d.responseID && $0.owner==d.owner && $0.matches(c)}) { pending=saved }
            else {
            let seen=learning.understandingResponses.contains{$0.caseID==c.id && $0.fingerprint==c.fingerprint}
            pending = .init(id:d.responseID,owner:d.owner,country:course.country,caseID:c.id,fingerprint:c.fingerprint,decision:decision,reason:reason,mode:seen ? "review" : c.role,completedAt:Date().timeIntervalSince1970*1000)
            }
        }
        do {
            try learning.saveUnderstanding(pending!);draft?.decision=pending!.decision;draft?.reason=pending!.reason;draft?.checked=true
            if c.grade(decision:decision,reason:reason) { GameHaptics.success() } else { GameHaptics.warning() }
            UIAccessibility.post(notification:.announcement,argument:rwText(c.grade(decision:decision,reason:reason) ? "Действие и причина верны" : "Разбор доступен ниже"))
            return persist()
        } catch { self.error=rwText(error.localizedDescription);return false }
    }
    private func advance() {
        guard let d=draft else { return }
        if d.index+1==d.caseIDs.count {
            do { try learning.clearUnderstandingDraft(country:course.country,id:d.id);finished=true;error=nil } catch { self.error=rwText(error.localizedDescription) }
        } else {
            var next=d;next.index+=1;next.decision=nil;next.reason=nil;next.checked=false;next.responseID=UUID().uuidString
            do { try learning.saveUnderstandingDraft(next);draft=next;pending=nil;replay=0;error=nil }
            catch { self.error=rwText(error.localizedDescription) }
        }
    }
    private var completion:some View { ScrollView { VStack(alignment:.leading,spacing:24) {
        LessonRouteContext(country: course.country, conceptID: conceptID)
        Text(rwText("Проверка завершена")).font(.largeTitle.bold())
        if let d=draft {
            let cases=course.cases.filter{d.caseIDs.contains($0.id) && $0.role != "worked"}
            let records=UnderstandingProgress.current(learning.understandingResponses,course:course)
            let correct=cases.filter { c in records.last(where:{$0.caseID==c.id}).map{c.grade(decision:$0.decision,reason:$0.reason)} ?? false }.count
            Text("\(correct) / \(cases.count)").font(.system(size:44,weight:.bold,design:.rounded).monospacedDigit())
            Text(rwText("Действие и причина")).font(.headline)
        }
        Text(rwText("Следующая проверка через время использует другую ситуацию, пока она ещё не встречалась. Повтор знакомого случая отмечается отдельно.")).font(.body)
        Text(rwText("Этот результат не означает сдачу государственного экзамена или готовность к вождению.")).font(.footnote).foregroundStyle(RoadTheme.muted)
        Text(rwText("История понимания и черновики сохраняются только на этом iPhone.")).font(.footnote).foregroundStyle(RoadTheme.muted)
        if routeExit == nil { NavigationLink { ExamPreparationView(country:course.country) } label: { Label(rwText("Экзаменационная практика"),systemImage:"checklist").frame(minHeight:44) } }
        if let error { Notice(text:error) }
    }.padding(20) }.safeAreaInset(edge:.bottom) { PrimaryButton(title:rwText(routeExit == nil ? "Готово" : "К карте")) { if let routeExit { routeExit() } else { dismiss() } }.padding(20).background(.bar) } }
}

struct ExamPreparationView:View {
    let country:String
    @EnvironmentObject private var learning:LearningModel
    private var source:String {
        switch country {
        case "DE":"https://fahrerlaubnis.tuev-dekra.de/"
        case "PL":"https://www.gov.pl/web/infrastruktura/jak-uzyskac-prawo-jazdy"
        case "GB":"https://www.gov.uk/theory-test/revision-and-practice"
        case "KZ":"https://testing.gov4c.kz/"
        case "RU":"https://госавтоинспекция.рф/mens/avtovladeltsam/abm"
        case "UZ":"https://yhxx.uz/ru/test"
        default:"https://etalonline.by/document/?regnum=W21123440"
        }
    }
    var body:some View { ScrollView { VStack(alignment:.leading,spacing:24) {
        Text(rwText("К экзамену")).font(.largeTitle.bold())
        Text(learning.library.countryName(country)).font(.headline).foregroundStyle(RoadTheme.muted)
        Text(rwText("Используй актуальную официальную подготовку вместе с уроками понимания. Наш авторский курс не заменяет полный экзаменационный банк.")).font(.body)
        if country=="PL",let provider=learning.library.providers.first(where:{$0.country==country}) {
            NavigationLink { BankDetail(provider:provider) } label: { Label(rwText("Официальные вопросы · текстовая часть"),systemImage:"doc.text").font(.headline).padding(18).frame(maxWidth:.infinity).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:20)) }
            Text(rwText("Только открытая текстовая часть. Медиа отсутствуют; это не полный официальный экзамен.")).font(.footnote).foregroundStyle(RoadTheme.muted)
        }
        if country=="DE" { Text(rwText("Официальные немецкие вопросы доступны по лицензии, в том числе на русском. Полный каталог в Roadwise пока не подключён.")).font(.body) }
        if country=="GB" { Text(rwText("Официальные подготовительные вопросы похожи на экзаменационные, но не идентичны. Для полного экзамена нужна также практика hazard perception с видео.")).font(.body) }
        if country=="BY" { Text(rwText("Ссылка ведёт к правилам проведения экзамена. Полный официальный банк здесь не подтверждён.")).font(.footnote).foregroundStyle(RoadTheme.muted) }
        if country=="RU" || country=="UZ" || country=="KZ" { Text(rwText("Внешний источник может требовать входа. Его текущая полнота и условия переноса вопросов в Roadwise не подтверждены.")).font(.footnote).foregroundStyle(RoadTheme.muted) }
        Link(rwText("Открыть официальный источник"),destination:URL(string:source)!).frame(minHeight:44)
        if learning.library.understanding[country] != nil { NavigationLink { UnderstandingCourseView(country:country) } label: { Label(rwText("Разобрать ситуации Roadwise"),systemImage:"lightbulb").frame(minHeight:44) } }
    }.padding(20) }.background(RoadTheme.canvas).navigationTitle(rwText("Экзаменационная практика")).navigationBarTitleDisplayMode(.inline) }
}
