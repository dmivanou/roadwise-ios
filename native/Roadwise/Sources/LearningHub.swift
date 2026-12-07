import SwiftUI

struct QuestionLanguageMenu:View {
    let resolved:ResolvedQuestionText
    let language:AppLanguage
    @Binding var preferOriginal:Bool
    var body:some View {
        Menu {
            Section(rwText(resolved.authored ? "Исходная версия Roadwise · Русский" : "Оригинал · Polski")) {
                Button(resolved.sourceLanguage.nativeName) { preferOriginal=true }
                    .accessibilityAddTraits(resolved.original ? .isSelected : [])
                Button(language.nativeName) { preferOriginal=false }
                    .accessibilityAddTraits(!resolved.original ? .isSelected : [])
            }
        } label: {
            HStack { Label(rwText("Текст вопроса"),systemImage:"character.bubble");Spacer();Text((resolved.original ? resolved.sourceLanguage : language).nativeName);Image(systemName:"chevron.down").font(.caption) }
                .font(.subheadline).frame(minHeight:44).multilineTextAlignment(.leading)
        }.accessibilityLabel(rwText("Текст вопроса")).accessibilityValue((resolved.original ? resolved.sourceLanguage : language).nativeName)
    }
}

/// Only completed, locally persisted results use this view. Both delivery queues count.
struct LearningSaveStatus:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var auth:AuthModel
    private var title:String {
        if auth.user==nil { return rwText("Сохранено на iPhone") }
        if learning.syncing { return rwText("Сохраняем…") }
        if learning.pendingCount==0 && learning.error==nil && learning.bankError==nil { return rwText("Учебный прогресс синхронизирован") }
        return rwText("Сохранено на iPhone · ждёт сети")
    }
    var body:some View { Label(title,systemImage:auth.user != nil && learning.pendingCount==0 && !learning.syncing && learning.error==nil && learning.bankError==nil ? "checkmark.icloud" : "checkmark.circle").font(.footnote).foregroundStyle(.secondary) }
}

/// Every entry point uses the same ordering, rather than inventing another 'continue'.
struct LearningNextStep:View {
    let country:String
    var hero=true
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var study:StudyModel
    @EnvironmentObject private var settings:SettingsModel
    @State private var openedActivity:RouteActivity?
    private var bank:AuthoredBank? { learning.library.authoredBank(country:country) }
    private var goal:StudyGoal { study.country==country ? study.goal : StudyGoalStore().load(owner:learning.accountKey,country:country) }
    private var road:RoadLessonDraft? { country=="DE" ? learning.roadDraft() : nil }
    private var exam:TimedAttempt? { learning.examDraft(country:country) }
    private var understanding:UnderstandingCourse? { learning.library.understanding[country] }
    private var route:LearningRoute? { bank.map { LearningRoute.make(country:country,bank:$0,course:understanding,results:learning.bankResults,understandingResponses:learning.understandingResponses) } }
    private var activity:RouteActivity { route.map { RouteActivity.next(country:country,learning:learning,route:$0) } ?? .init(kind:.random) }
    private var title:String {
        if activity.kind == .lesson,let lesson=bank?.lessons.first(where:{$0.id==activity.key}) { return rwText(lesson.title) }
        return activity.title(country:country,learning:learning)
    }
    private var detail:String {
        if activity.kind == .exam,let exam { return rwText(exam.remaining()>0 ? "Таймер продолжает идти" : "Время истекло · открыть результат") }
        if activity.kind == .studyDraft,let draft=learning.studyDrafts(country:country).first(where:{$0.id==activity.key}) { return draft.theoryPage != nil ? rwText("Продолжить теорию") : rwText("Вопрос")+" \(draft.index+1) / \(draft.questionIDs.count)" }
        if activity.kind == .roadDraft,let road { return road.theoryPage != nil ? rwText("Продолжить теорию") : rwText("Вопрос")+" \(min(road.outcomes.count+1,road.exerciseIDs.count)) / \(road.exerciseIDs.count)" }
        if activity.kind == .understanding { return rwText("Пример, действие и причина") }
        if activity.kind == .review { return rwText("Пора повторить") }
        return rwText("Теория")+" → "+rwText("Практика")
    }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            if hero { CountryLandscape(country:country,height:160,title:learning.library.countryName(country),animated:false).clipShape(RoundedRectangle(cornerRadius:20)) }
            Button { openedActivity=activity } label: {
                HStack(spacing:16) {
                    VStack(alignment:.leading,spacing:6) { Text(title).font(.headline);Text(detail).font(.subheadline) }
                    Spacer(minLength:4);if hero { Image(systemName:"arrow.right") }
                }.multilineTextAlignment(.leading).foregroundStyle(hero ? Color.white : RoadTheme.ink)
                    .padding(hero ? 16 : 4).frame(minHeight:52)
                    .background(hero ? RoadTheme.action : Color.clear,in:RoundedRectangle(cornerRadius:18))
            }.buttonStyle(RoadPressStyle()).disabled(!learning.ready).accessibilityIdentifier("learning-next-step")
            if hero,let bank {
                let agenda=DailyAgenda.make(bank:bank,results:learning.bankResults,goal:goal)
                let learningCases=understanding.map { UnderstandingProgress.answeredToday(course:$0,records:learning.understandingResponses) } ?? 0
                let today=agenda.answeredToday+learningCases
                HStack { Text(rwText("Вопросов сегодня"));Spacer();Text("\(min(today,agenda.target)) / \(agenda.target)").monospacedDigit() }.font(.footnote).foregroundStyle(RoadTheme.muted)
                ProgressView(value:Double(min(today,agenda.target)),total:Double(agenda.target)).accessibilityLabel(rwText("План на сегодня"))
                if today>=agenda.target { Label(rwText("Дневная цель выполнена"),systemImage:"checkmark.circle").font(.footnote) }
            }
        }.navigationDestination(item:$openedActivity) { RouteActivityDestination(activity:$0,country:country) }
    }

}
struct StudyDraftDestination:View {
    let draft:StudySessionDraft
    @EnvironmentObject private var learning:LearningModel
    var body:some View {
        if draft.theoryPage != nil,let lesson=learning.library.authoredBank(country:draft.country)?.lessons.first(where:{$0.id==draft.lessonID}) { AuthoredLessonView(country:draft.country,lesson:lesson) }
        else { BankSession(questions:draft.questionIDs.compactMap { id in learning.library.allBankQuestions.first { $0.id==id } },lessonID:draft.lessonID,mode:draft.mode) }
    }
}
struct RoadDraftDestination:View {
    let draft:RoadLessonDraft
    @EnvironmentObject private var learning:LearningModel
    var body:some View {
        if draft.theoryPage != nil,let lesson=learning.library.curriculum.lessons.first(where:{$0.id==draft.lesson}) { LessonView(lesson:lesson) }
        else { ExerciseSession(exercises:draft.exerciseIDs.compactMap { id in learning.library.curriculum.exercises.first { $0.id==id } },kind:draft.kind,lesson:draft.lesson,title:draft.title) }
    }
}
struct UnfinishedStudiesView:View {
    let country:String
    @EnvironmentObject private var learning:LearningModel
    var body:some View { List {
        Section(learning.library.countryName(country)) {
            ForEach(learning.studyDrafts(country:country),id:\.id) { draft in NavigationLink { StudyDraftDestination(draft:draft) } label: {
                VStack(alignment:.leading,spacing:5) { Text(rwText(learning.library.authoredBank(country:country)?.lessons.first(where:{$0.id==draft.lessonID})?.title ?? "Незавершённая тренировка"));Text(draft.theoryPage != nil ? rwText("Теория") : rwText("Вопрос")+" \(draft.index+1) / \(draft.questionIDs.count)").font(.caption).foregroundStyle(.secondary) }
            } }
            if country=="DE" { ForEach(learning.roadDrafts(),id:\.id) { draft in NavigationLink(rwText(draft.title)) { RoadDraftDestination(draft:draft) } } }
            if let exam=learning.examDraft(country:country) { NavigationLink(rwText("Продолжить экзамен")) { TimedExamView(initial:exam) } }
            if learning.studyDrafts(country:country).isEmpty && (country != "DE" || learning.roadDrafts().isEmpty) && learning.examDraft(country:country)==nil { Text(rwText("Незавершённых занятий нет")) }
        }
        if let notice=learning.incompatibleDraftNotice { Section { Notice(text:notice) } }
        Section { Text(rwText("Черновики сохранены на этом iPhone. Разные занятия не заменяют друг друга.")).font(.footnote).foregroundStyle(.secondary) }
    }.navigationTitle(rwText("Продолжить позже")) }
}

struct QuestionCatalogueView:View {
    let questions:[BankQuestion]
    @State private var search=""
    @EnvironmentObject private var learning:LearningModel
    private var filtered:[BankQuestion] { questions.filter { search.isEmpty || rwText($0.original.prompt).localizedStandardContains(search) } }
    var body:some View { List(filtered) { question in
        NavigationLink { BankSession(questions:[question]) } label: { Text(rwText(question.original.prompt)).font(.subheadline).padding(.vertical,6) }.disabled(!learning.ready)
    }.searchable(text:$search,prompt:rwText("Найти вопрос")).navigationTitle(rwText("Каталог всех вопросов")) }
}
