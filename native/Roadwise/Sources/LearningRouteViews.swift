import SwiftUI

enum RouteMapTheme {
    static func shortTitle(_ title: String) -> String {
        let titles: [String: String] = [
            "Ответственность водителя": "Водитель",
            "Готовность к поездке": "Водитель",
            "Готовность водителя": "Водитель",
            "Скорость и условия": "Скорость",
            "Скорость и дистанция": "Скорость",
            "Выбрать скорость": "Скорость",
            "Поворот, разворот и задний ход": "Манёвры",
            "Начать движение и маневрировать": "Манёвры",
            "Безопасный манёвр": "Манёвры",
            "Железнодорожные переезды": "Переезды",
            "Железнодорожный переезд": "Переезды",
            "Рельсы и переезды": "Переезды",
            "Свет, видимость и погода": "Свет и погода",
            "Остановка и стоянка": "Парковка",
            "Дорожные знаки": "Знаки",
            "Техническое состояние": "Техника",
            "Техническая готовность": "Техника",
            "Основы первой помощи": "Первая помощь",
            "Дорожная разметка": "Разметка",
            "Действия при ДТП": "ДТП",
            "Действия после ДТП": "ДТП",
            "Поломка и ДТП": "ДТП",
            "Как устроена дорога": "Дорога",
            "Сигналы и регулировщик": "Сигналы",
            "Понять сигналы": "Сигналы",
            "Пешеходы и безопасная высадка": "Пешеходы",
            "Приоритет на перекрёстке": "Приоритет",
            "Автомагистрали и скоростные дороги": "Магистрали",
            "Автомагистрали": "Магистрали"
        ]
        return rwText(titles[title] ?? title)
    }

    static let ink = RoadTheme.color(0x101D46, 0xEEF2FF)
    static let action = RoadTheme.color(0x0665EB, 0x246BE0)
}

private struct LearningRouteExitKey: EnvironmentKey { static let defaultValue: (() -> Void)? = nil }
extension EnvironmentValues {
    var learningRouteExit: (() -> Void)? {
        get { self[LearningRouteExitKey.self] }
        set { self[LearningRouteExitKey.self] = newValue }
    }
}

/// A lightweight navigation identity. Saved sessions remain owned by LearningModel.
struct RouteActivity: Hashable, Identifiable {
    enum Kind: String { case lesson, understanding, studyDraft, roadDraft, exam, review, random }
    let kind: Kind
    var key: String = ""
    var review = false
    var questionIDs: [String] = []
    var id: String { kind.rawValue + ":" + key + ":" + String(review) }

    @MainActor static func next(country: String, learning: LearningModel, route: LearningRoute,
                                stage: LearningRouteStage? = nil) -> Self {
        if stage == nil, learning.examDraft(country: country) != nil { return .init(kind: .exam) }
        if let draft = learning.studyDrafts(country: country).first(where: { draft in stage == nil || stage!.lessons.map(\.id).contains(draft.lessonID ?? "") }) {
            return .init(kind: .studyDraft, key: draft.id)
        }
        if stage == nil, country == "DE", let draft = learning.roadDraft() { return .init(kind: .roadDraft, key: draft.id) }
        if let course = learning.library.understanding[country] {
            for concept in stage?.conceptIDs ?? course.conceptIDs {
                if learning.understandingDraft(country: country, concept: concept) != nil { return .init(kind: .understanding, key: concept) }
            }
        }
        if let target = stage ?? route.stages.first(where: \.hasDueReview) ?? route.firstUnfinishedStage {
            // The same correction → due review → new work order applies inside a selected
            // stage. Manual lesson rows remain available; saved drafts always take precedence.
            // Correcting an error does not erase completed activity evidence.
            if let concept = target.conceptIDs.first(where: { target.mistakeConceptIDs.contains($0) }) { return .init(kind: .understanding, key: concept, review: target.completedConceptIDs.contains(concept)) }
            if !target.mistakeQuestionIDs.isEmpty { return reviewActivity(target) }
            if let concept = target.conceptIDs.first(where: { target.dueConceptIDs.contains($0) }) { return .init(kind: .understanding, key: concept, review: target.completedConceptIDs.contains(concept)) }
            if !target.dueQuestionIDs.isEmpty { return reviewActivity(target) }
            if let step = target.nextLearningStep(course: learning.library.understanding[country]) {
                switch step {
                case .lesson(let id): return .init(kind: .lesson, key: id)
                case .understanding(let id): return .init(kind: .understanding, key: id)
                }
            }
            if let lesson = target.lessons.first { return .init(kind: .lesson, key: lesson.id) }
        }
        return .init(kind: .random, questionIDs: Array((learning.library.authoredBank(country: country)?.questions ?? []).shuffled().prefix(10)).map(\.id))
    }

    private static func reviewActivity(_ stage: LearningRouteStage) -> Self {
        let ordered = stage.lessons.flatMap(\.questionIDs)
        let ids = ordered.filter { stage.mistakeQuestionIDs.contains($0) } + ordered.filter { stage.dueQuestionIDs.contains($0) && !stage.mistakeQuestionIDs.contains($0) }
        return .init(kind: .review, key: stage.id, review: stage.mistakeQuestionIDs.isEmpty, questionIDs: Array(ids.prefix(10)))
    }

    @MainActor func stage(in route: LearningRoute, learning: LearningModel, country: String) -> LearningRouteStage? {
        switch kind {
        case .lesson: return route.stage(lessonID: key)
        case .understanding: return route.stage(conceptID: key)
        case .studyDraft: return learning.studyDrafts(country: country).first { $0.id == key }.flatMap { $0.lessonID }.flatMap { route.stage(lessonID: $0) }
        case .review: return route.stages.first { $0.id == key }
        default: return nil
        }
    }

    @MainActor func title(country: String, learning: LearningModel) -> String {
        switch kind {
        case .exam: return rwText("Продолжить экзамен")
        case .studyDraft: return rwText("Продолжить занятие")
        case .roadDraft: return rwText("Продолжить интерактивный урок")
        case .understanding: return rwText(review ? "Повторить разбор" : "Проверить понимание")
        case .review: return rwText(review ? "Пора повторить" : "Разобрать ошибки")
        case .lesson: return rwText("Продолжить этап")
        case .random: return rwText("Короткая тренировка")
        }
    }
}

struct RouteActivityDestination: View {
    @State private var resumedStudyDraft: StudySessionDraft?
    let activity: RouteActivity
    let country: String
    @EnvironmentObject private var learning: LearningModel
    var body: some View {
        switch activity.kind {
        case .lesson:
            if let lesson = learning.library.authoredBank(country: country)?.lessons.first(where: { $0.id == activity.key }) { AuthoredLessonView(country: country, lesson: lesson) }
        case .understanding:
            if let course = learning.library.understanding[country], course.conceptIDs.contains(activity.key) { UnderstandingLessonView(course: course, conceptID: activity.key, review: activity.review) }
        case .studyDraft:
            if let draft = resumedStudyDraft ?? learning.studyDrafts(country: country).first(where: { $0.id == activity.key }) {
                StudyDraftDestination(draft: draft).onAppear { resumedStudyDraft = draft }
            }
        case .roadDraft:
            if let draft = learning.roadDrafts().first(where: { $0.id == activity.key }) { RoadDraftDestination(draft: draft) }
        case .exam:
            if let attempt = learning.examDraft(country: country) { TimedExamView(initial: attempt) }
        case .review, .random:
            let bank = learning.library.authoredBank(country: country)
            let questions = activity.questionIDs.compactMap { id in bank?.questions.first { $0.id == id } }
            if !questions.isEmpty { BankSession(questions: questions, mode: activity.kind == .review ? "review" : nil) }
            else { ContentUnavailableView(rwText("Материалы готовятся"), systemImage: "book.closed") }
        }
    }
}

struct AuthoredCourseView: View {
    let country: String
    var body: some View { LearningRouteView(country: country).id(country) }
}

/// The map is the primary course interface. Panning only changes the camera.
struct LearningRouteView: View {
    let country: String
    @EnvironmentObject private var learning: LearningModel
    @EnvironmentObject private var settings: SettingsModel
    @EnvironmentObject private var auth: AuthModel
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var selectedIndex: Int?
    @State private var sheetStage: RouteStageSelection?
    @State private var selectedLandmark: RouteLandmark?
    @State private var destination: RouteActivity?
    @State private var displayedFrontier: Int?
    @State private var displayedCompleted: Set<Int> = []
    @State private var context = ""
    @State private var recenter = 0
    @State private var focusToken = 0
    @State private var carVisible = true
    @State private var exploring = false
    @State private var onScreen = false
    @State private var openedActivity = false
    @State private var localRevision = 0
    @State private var animationToken = 0

    private var bank: AuthoredBank? { learning.library.authoredBank(country: country) }
    private var route: LearningRoute? { bank.map { LearningRoute.make(country: country, bank: $0, course: learning.library.understanding[country], results: learning.bankResults, understandingResponses: learning.understandingResponses) } }
    private var identity: String { learning.accountKey + ":" + country }
    private var historyError: String? { learning.bankError ?? learning.understandingError }
    private var isMapVisible: Bool { onScreen && phase == .active && sheetStage == nil && destination == nil }
    private var useList: Bool { voiceOver || typeSize.isAccessibilitySize }
    private func title(_ stage: LearningRouteStage) -> String { stage.chapterTitles.map { rwText($0).components(separatedBy: " · ")[0] }.joined(separator: " · ") }
    private func selected(_ route: LearningRoute) -> LearningRouteStage {
        route.stages.first { $0.index == selectedIndex } ?? RouteActivity.next(country: country, learning: learning, route: route).stage(in: route, learning: learning, country: country) ?? route.firstUnfinishedStage ?? route.stages.last!
    }

    var body: some View {
        Group {
            if let error = historyError {
                ContentUnavailableView {
                    Label(rwText("История пока недоступна. Повтори загрузку прогресса."), systemImage: "exclamationmark.icloud")
                } description: { Text(error) } actions: { Button(rwText("Повторить загрузку")) { learning.load(user: auth.user) }.buttonStyle(.borderedProminent) }
            } else if !learning.ready {
                VStack(spacing: 16) { ProgressView(); Text(learning.error ?? rwText("Загружаем прогресс…")); if learning.error != nil { Button(rwText("Повторить загрузку")) { learning.load(user: auth.user) } } }.padding(24)
            } else if let route, !route.stages.isEmpty {
                if useList { accessibleRoute(route) }
                else { map(route) }
            } else { ContentUnavailableView(rwText("Материалы готовятся"), systemImage: "road.lanes") }
        }
        .background(RoadTheme.canvas)
        .navigationTitle(learning.library.countryName(country))
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $destination) { RouteActivityDestination(activity: $0, country: country).toolbar(.visible,for:.navigationBar).environment(\.learningRouteExit, { destination = nil }) }
        .sheet(item: $sheetStage, onDismiss: refreshFrontier) { selection in
            if let route, let stage = route.stages.first(where: { $0.id == selection.id }) {
                RouteStageSheet(country: country, stageID: stage.id).presentationDetents(useList ? [.large] : [.fraction(0.59), .large]).presentationDragIndicator(.visible).presentationCornerRadius(28)
            }
        }
        .sheet(item: $selectedLandmark) { RouteLandmarkSheet(landmark: $0) }
        .onChange(of: country) { _, _ in selectedLandmark = nil }
        .onAppear { onScreen = true; initialize(); refreshFrontier() }
        .onDisappear { onScreen = false }
        .onChange(of: phase) { _, phase in
            if phase != .active { openedActivity = false; localRevision = learning.localRouteRevisions[country, default: 0] }
        }
        .onChange(of: identity) { _, _ in initialize() }
        .onChange(of: learning.ready) { _, _ in initialize(); refreshFrontier() }
        .onChange(of: route?.currentStageIndex) { _, _ in refreshFrontier() }
        .onChange(of: route?.completedStageIndices) { _, _ in refreshFrontier() }
        .onChange(of: isMapVisible) { _, visible in if visible { refreshFrontier() } }
    }

    private func map(_ route: LearningRoute) -> some View {
        let stage = selected(route)
        let activity = RouteActivity.next(country: country, learning: learning, route: route, stage: selectedIndex == nil ? nil : stage)
        return ZStack {
            LearningRouteScene(configuration: .init(countryCode: country, stageCount: route.stages.count, currentStageIndex: displayedFrontier ?? route.currentStageIndex,
                completedStageIndices: displayedCompleted, dueStageIndices: route.dueStageIndices,
                isDark: colorScheme == .dark, reduceMotion: reduceMotion, isActive: isMapVisible,
                stageAccessibilityLabels: route.stages.map { rwText("Этап") + " \($0.index + 1). " + title($0) },
                focusStageIndex: selectedIndex ?? route.currentStageIndex, focusToken: focusToken, bottomOverlayInset: hasRevisedMaterial(stage) ? 206 : 154,
                stageMapLabels: route.stages.map { $0.chapterTitles.first.map { RouteMapTheme.shortTitle($0).components(separatedBy:" · ")[0] } ?? title($0) }, animationToken: animationToken),
                recenterToken: recenter,
                onCheckpoint: { index in
                    guard learning.ready, let tapped = route.stages.first(where: { $0.index == index }) else { return }
                    selectedIndex = index; focusToken += 1; sheetStage = .init(id: tapped.id); openedActivity = true
                }, onCameraPosition: { position in
                    if carVisible != position.isCarVisible { carVisible = position.isCarVisible }
                    if position.isUserDriven && !exploring { exploring = true }
                })
                .accessibilityIdentifier("learning-route-map")
            VStack {
                Spacer()
                if !carVisible {
                    HStack { Spacer(); Button { exploring = false; selectedIndex = route.currentStageIndex; recenter += 1 } label: { Label(rwText("К машине"), systemImage: "car.fill").font(.subheadline.weight(.semibold)).padding(.horizontal, 16).frame(minHeight: 44).background(RoadTheme.surface, in: Capsule()) }.buttonStyle(RoadPressStyle()).accessibilityIdentifier("route-recenter") }
                        .padding(.horizontal, 20).padding(.bottom, 6)
                }
                if carVisible { stageCard(stage, activity: activity, route: route).padding(.horizontal, 10).padding(.bottom, 8) }
            }
        }.clipped()
    }

    private func hasRevisedMaterial(_ stage: LearningRouteStage) -> Bool {
        guard let course = learning.library.understanding[country] else { return false }
        return !UnderstandingHistory.revisedConceptIDs(learning.understandingResponses, owner: learning.accountKey, course: course).isDisjoint(with: stage.conceptIDs)
    }

    private func stageCard(_ stage: LearningRouteStage, activity: RouteActivity, route: LearningRoute) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { sheetStage = .init(id: stage.id); openedActivity = true } label: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack { Text(rwText("Этап") + String(format: " %02d", stage.index + 1) + " / \(route.stages.count)").font(.caption); Spacer(); Image(systemName: "chevron.up").font(.caption.weight(.bold)) }.foregroundStyle(RoadTheme.muted)
                    Text(stage.chapterTitles.first.map { RouteMapTheme.shortTitle($0).components(separatedBy:" · ")[0] } ?? title(stage)).font(.headline).lineLimit(2).foregroundStyle(RouteMapTheme.ink)
                    HStack(spacing: 8) {
                        Text(rwText("Занятия") + " \(stage.completedLessonIDs.count) / \(stage.lessons.count)")
                        if !stage.conceptIDs.isEmpty { Text("·"); Text(rwText("Разборы") + " \(stage.completedConceptIDs.count) / \(stage.conceptIDs.count)") }
                        if stage.hasMistakes { Image(systemName: "arrow.clockwise.circle.fill").foregroundStyle(RoadTheme.warning) }
                    }.font(.caption).foregroundStyle(RoadTheme.muted)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(rwText("Занятия этапа") + ". " + title(stage))
            if hasRevisedMaterial(stage) { RevisedMaterialNotice() }
            Button { destination = activity; openedActivity = true } label: {
                HStack { Text(activity.title(country: country, learning: learning)).font(.subheadline.weight(.semibold)); Spacer(); Image(systemName: "arrow.right") }.foregroundStyle(.white).padding(.horizontal, 16).frame(minHeight: 46).background(RouteMapTheme.action, in: RoundedRectangle(cornerRadius: 13))
            }.buttonStyle(RoadPressStyle()).disabled(!learning.ready).accessibilityIdentifier("route-continue")
            if !learning.ready { Text(learning.error ?? rwText("Загружаем прогресс…")).font(.caption).foregroundStyle(RoadTheme.muted) }
        }.padding(12).background(RoadTheme.surface, in: RoundedRectangle(cornerRadius: 16)).shadow(color: .black.opacity(0.08), radius: 14, y: 4)
    }

    private func accessibleRoute(_ route: LearningRoute) -> some View {
        List {
            Section { Text(rwText("Выбери этап. Занятия и разборы внутри него сохраняют твой прогресс.")).font(.subheadline) }
            if !RouteLandmark.places(in: country).isEmpty {
                Section(LandmarkCopy.current.explore) {
                    ForEach(RouteLandmark.places(in: country)) { place in
                        Button { selectedLandmark = place } label: {
                            Label(place.copy.title, systemImage: "building.columns.fill")
                                .frame(minHeight: 44)
                        }
                    }
                }
            }
            ForEach(route.stages) { stage in
                Section(rwText("Этап") + " \(stage.index + 1)") {
                    if hasRevisedMaterial(stage) { RevisedMaterialNotice() }
                    Button { sheetStage = .init(id: stage.id); openedActivity = true } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(title(stage)).font(.headline).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                            Text(rwText("Занятия") + " \(stage.completedLessonIDs.count) / \(stage.lessons.count)").font(.subheadline)
                            if !stage.conceptIDs.isEmpty {
                                Text(rwText("Разборы") + " \(stage.completedConceptIDs.count) / \(stage.conceptIDs.count)").font(.subheadline)
                            }
                            if stage.hasMistakes || stage.hasDueReview {
                                Label(rwText(stage.hasMistakes ? "Есть вопросы для повторения" : "Пора повторить"), systemImage: "arrow.clockwise").font(.subheadline)
                            }
                        }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).foregroundStyle(RouteMapTheme.ink)
                    }.accessibilityValue(rwText(stage.hasMistakes ? "Есть вопросы для повторения" : stage.hasDueReview ? "Пора повторить" : stage.isComplete ? "Пройдено" : "Впереди"))
                }
            }
        }
    }

    private func initialize() {
        guard learning.ready, historyError == nil, let route, !route.stages.isEmpty else { return }
        guard context != identity || displayedFrontier == nil else { return }
        localRevision = learning.localRouteRevisions[country, default: 0]
        context = identity; displayedFrontier = route.currentStageIndex; displayedCompleted = route.completedStageIndices; selectedIndex = nil; sheetStage = nil; destination = nil; carVisible = true; exploring = false; openedActivity = false
    }
    private func refreshFrontier() {
        guard learning.ready, historyError == nil, isMapVisible, context == identity, let route else { return }
        let revision = learning.localRouteRevisions[country, default: 0]
        let isLocal = openedActivity && revision != localRevision
        localRevision = revision
        let previous = displayedFrontier
        let completedNewStage = !route.completedStageIndices.subtracting(displayedCompleted).isEmpty
        if completedNewStage && isLocal { animationToken += 1 }
        displayedFrontier = route.currentStageIndex
        displayedCompleted = route.completedStageIndices
        if let previous, route.currentStageIndex > previous {
            selectedIndex = nil; exploring = false; recenter += 1
        }
        if completedNewStage && isLocal { GameHaptics.success() }
        openedActivity = false
    }
}

private struct RouteStageSelection: Identifiable { let id: String }

struct RouteStageSheet: View {
    let country: String
    let stageID: String
    @EnvironmentObject private var learning: LearningModel
    @EnvironmentObject private var settings: SettingsModel
    @Environment(\.dismiss) private var dismiss
    @State private var destination: RouteActivity?
    private var bank: AuthoredBank? { learning.library.authoredBank(country: country) }
    private var route: LearningRoute? { bank.map { LearningRoute.make(country: country, bank: $0, course: learning.library.understanding[country], results: learning.bankResults, understandingResponses: learning.understandingResponses) } }
    var body: some View {
        NavigationStack {
            if let route, let stage = route.stages.first(where: { $0.id == stageID }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .top, spacing: 12) {
                        Text(stage.chapterTitles.first.map { rwText($0).components(separatedBy: " · ")[0] } ?? rwText("Этап"))
                            .font(.title2.bold()).fixedSize(horizontal: false, vertical: true).padding(.bottom, 6)
                        Spacer(minLength: 0)
                        Button { dismiss() } label: { Image(systemName: "xmark").font(.body).foregroundStyle(RoadTheme.muted).frame(width: 44, height: 44) }.accessibilityLabel(rwText("Закрыть"))
                        }
                        Text(rwText("Занятия") + " \(stage.lessons.count) · " + rwText("Разборы") + " \(stage.conceptIDs.count)")
                            .font(.subheadline).foregroundStyle(RoadTheme.muted).padding(.bottom, 18)
                        let course = learning.library.understanding[country]
                        if let course, !UnderstandingHistory.revisedConceptIDs(learning.understandingResponses, owner: learning.accountKey, course: course).isDisjoint(with: stage.conceptIDs) {
                            RevisedMaterialNotice().padding(.bottom, 14)
                        }
                        let nextStep = stage.nextLearningStep(course: course)
                        ForEach(stage.learningSteps(course: course)) { step in
                            switch step {
                            case .lesson(let id):
                                if let lesson = stage.lessons.first(where: { $0.id == id }) {
                                    activityRow(title: rwText(lesson.title), subtitle: rwText("Теория") + " → " + rwText("Практика"),
                                        complete: stage.isComplete(step), mistake: !stage.mistakeQuestionIDs.isDisjoint(with: Set(lesson.questionIDs)), current: nextStep == step) {
                                        destination = .init(kind: .lesson, key: id)
                                    }
                                }
                            case .understanding(let concept):
                                if let course, let bank {
                                    activityRow(title: course.title(concept: concept, bank: bank, language: settings.language),
                                        subtitle: rwText("Пример, действие и причина"), complete: stage.isComplete(step),
                                        mistake: stage.mistakeConceptIDs.contains(concept), current: nextStep == step) {
                                        destination = .init(kind: .understanding, key: concept, review: stage.completedConceptIDs.contains(concept))
                                    }
                                }
                            }
                        }
                        Text(rwText("Пройденный этап не означает готовность к экзамену. Повторение ошибок доступно отдельно."))
                            .font(.footnote).foregroundStyle(RoadTheme.muted).padding(.top, 18)
                    }.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 16)
                }.background(RoadTheme.surface)
                    .safeAreaInset(edge: .bottom) {
                        Button { destination = RouteActivity.next(country: country, learning: learning, route: route, stage: stage) } label: {
                            Text(RouteActivity.next(country: country, learning: learning, route: route, stage: stage).title(country: country, learning: learning))
                                .font(.headline).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 48)
                                .background(RouteMapTheme.action, in: RoundedRectangle(cornerRadius: 13))
                        }.buttonStyle(RoadPressStyle()).disabled(!learning.ready).padding(.horizontal, 16).padding(.vertical, 10).background(RoadTheme.surface)
                    }
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar(.hidden, for: .navigationBar)
                    .navigationDestination(item: $destination) { RouteActivityDestination(activity: $0, country: country).toolbar(.visible, for: .navigationBar).environment(\.learningRouteExit, { destination = nil; dismiss() }) }
            }
        }
    }

    @ViewBuilder private func activityRow(title: String, subtitle: String, complete: Bool, mistake: Bool, current: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: mistake ? "arrow.clockwise.circle.fill" : complete ? "checkmark.circle.fill" : current ? "largecircle.fill.circle" : "circle")
                    .font(.title2).foregroundStyle(mistake ? RoadTheme.warning : complete ? RoadTheme.success : .roadBlue).frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(RouteMapTheme.ink).fixedSize(horizontal: false, vertical: true)
                    Text(subtitle).font(.caption).foregroundStyle(RoadTheme.muted)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(RoadTheme.muted)
            }.frame(minHeight: 44).padding(.vertical, 8).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!learning.ready)
            .accessibilityValue(rwText(mistake ? "Есть вопросы для повторения" : complete ? "Пройдено" : current ? "Текущее занятие" : "Впереди"))
        Divider().padding(.leading, 42)
    }
}

/// A quiet, local explanation of revised evidence; never implies that history was deleted.
struct RevisedMaterialNotice: View {
    var body: some View {
        DisclosureGroup {
            Text(rwText("Материал обновлён. История сохранена; новый разбор поможет проверить понимание актуальной версии."))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 4)
        } label: {
            Text(rwText("Материал обновлён")).frame(minHeight: 44)
        }.font(.footnote).foregroundStyle(RoadTheme.muted)
    }
}
