#if DEBUG && targetEnvironment(simulator)
import SwiftUI

/// Isolated local visual fixtures, available only in Debug Simulator with -test-offline.
/// Account namespaces use a dedicated fixture ID; no keychain, cloud or real account writes.
struct UXReviewRoot:View {
    let library:Library
    @StateObject private var learning:LearningModel
    @StateObject private var settings=SettingsModel()
    @StateObject private var auth=AuthModel()
    @StateObject private var study=StudyModel()
    @StateObject private var plus=PlusModel()
    @StateObject private var connection=ConnectionModel()
    @State private var selection=0
    @State private var ready=false
    private let fixture=Account(id:"00000000-0000-0000-0000-000000000042",name:"UX fixture",email:"fixture@example.invalid")
    init(library:Library) { self.library=library;_learning=StateObject(wrappedValue:LearningModel(library:library)) }
    private func arg(_ key:String,default value:String)->String { let args=ProcessInfo.processInfo.arguments;return args.firstIndex(of:key).flatMap { $0+1<args.count ? args[$0+1] : nil } ?? value }
    private var country:String { arg("-ux-country",default:"DE") }
    private var screen:String { arg("-ux-screen",default:"route") }
    private var bank:AuthoredBank { library.authoredBank(country:country)! }
    private var lesson:AuthoredLesson { bank.lessons.first { $0.id == arg("-ux-lesson",default:"") } ?? bank.lessons[0] }
    private var question:BankQuestion { bank.questions.first { $0.id==arg("-ux-question",default:"") } ?? bank.questions[0] }
    var body:some View {
        Group {
            if screen == "landmark", let place = RouteLandmark.find(arg("-ux-landmark", default: "by-opera")) {
                LandmarkReview(place: place)
            }
            else if screen == "route-assets", ["DE","BY","KZ","PL","GB","RU","UZ","AE","US"].contains(country) {
                NavigationStack { RouteMotionReview(country:country) }
            }
            else if !ready { ProgressView() }
            else if screen == "route-tabs" { MainTabs(selection:$selection) }
            else { NavigationStack {
                switch screen {
                case "route": RouteView()
                case "route-motion": RouteMotionReview(country:country)
                case "theory": AuthoredLessonView(country:country,lesson:lesson)
                case "lesson-practice": BankSession(questions:lesson.questionIDs.compactMap { id in bank.questions.first { $0.id == id } },lessonID:lesson.id)
                case "understanding-visual":
                    if let item=library.understanding[country]?.cases.first(where: { $0.id == arg("-ux-case",default:"") }), let visual=UnderstandingSpatialVisual.make(for:item,country:country), let presentation=visual.presentation(for:item,country:country,checked:!ProcessInfo.processInfo.arguments.contains("-ux-unchecked")) {
                        let text=item.text(language:settings.language)
                        ScrollView { VStack(alignment:.leading,spacing:20) {
                            Text(text.prompt).font(.headline)
                            UnderstandingSpatialView(presentation:presentation,prompt:text.prompt,answer:text.options.filter { item.correct.contains($0.id) }.map(\.label).joined(separator:" · "),explanation:text.reasonOptions.first { $0.id == item.correctReason }?.label ?? "")
                            Text(text.options.first { item.correct.contains($0.id) }?.label ?? "").font(.headline)
                            Text(text.explanation)
                        }.padding(20) }.background(RoadTheme.canvas).navigationTitle(item.id).navigationBarTitleDisplayMode(.inline)
                    }
                case "understanding-condition":
                    if let item=library.understanding[country]?.cases.first(where: { $0.id == arg("-ux-case",default:"") }), let visual=UnderstandingConditionVisual.make(for:item,country:country) {
                        let text=item.text(language:settings.language)
                        ScrollView { VStack(alignment:.leading,spacing:20) {
                            Text(text.prompt).font(.headline)
                            UnderstandingConditionView(visual:visual,prompt:text.prompt,answer:text.options.filter { item.correct.contains($0.id) }.map(\.label).joined(separator:" · "),explanation:text.reasonOptions.first { $0.id == item.correctReason }?.label ?? "")
                            Text(text.explanation)
                        }.padding(20) }.background(RoadTheme.canvas).navigationTitle(item.id).navigationBarTitleDisplayMode(.inline)
                    }
                case "understanding": UnderstandingCourseView(country:country)
                case "understanding-case": if let course=library.understanding[country],let concept=course.conceptIDs.first(where: { $0 == arg("-ux-concept",default:"") }) ?? course.conceptIDs.first { UnderstandingLessonView(course:course,conceptID:concept) }
                case "exam-preparation": ExamPreparationView(country:country)
                case "question": BankSession(questions:[question])
                case "exam": TimedExamView(initial:TimedAttempt(country:country,questions:Array(bank.questions.prefix(5)),minutes:20,ownerID:fixture.id))
                case "school": DrivingSchoolView()
                case "profile": ProfileView()
                case "practice": PracticeView()
                case "collection": JourneyCollectionView()
                case "hazard": HazardHubView()
                case "sources": SourcesView()
                case "glossary": RuleGlossaryView()
                default: AuthoredCourseView(country:country)
                }
            } }
        }.environmentObject(learning).environmentObject(settings).environmentObject(auth).environmentObject(study).environmentObject(plus).environmentObject(connection)
        .environment(\.locale,Locale(identifier:settings.language.rawValue)).tint(.roadBlue)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-ux-dark") ? .dark : .light)
        .dynamicTypeSize(ProcessInfo.processInfo.arguments.contains("-ux-large-text") ? .accessibility2 : .large)
        .task {
            guard screen != "route-assets", screen != "landmark", LearningPreferences.countries.contains(country) else { return }
            learning.load(user:fixture);settings.bind(owner:fixture.id);settings.complete(language:AppLanguage(rawValue:arg("-ux-language",default:"ru")) ?? .ru,country:country);study.bind(owner:fixture.id,country:country);ready=true
        }
    }
}

private struct LandmarkReview: View {
    let place: RouteLandmark
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var presented = true
    var body: some View {
        Button(place.copy.explore) { presented = true }
            .sheet(isPresented: $presented) { RouteLandmarkSheet(landmark: place).dynamicTypeSize(typeSize) }
    }
}

/// Finite movement checks with no saved answers, cloud traffic or real account writes.
private struct RouteMotionReview:View {
    let country:String
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var systemReduced
    @State private var current=0
    @State private var reduced=false
    @State private var recenter=0
    @State private var carVisible=true
    init(country:String) {
        self.country=country
        let args=ProcessInfo.processInfo.arguments
        let stage=args.firstIndex(of:"-ux-stage").flatMap { $0+1<args.count ? Int(args[$0+1]) : nil } ?? 0
        _current=State(initialValue:max(0,min(11,stage)))
    }
    var body:some View {
        ZStack(alignment:.bottom) {
            LearningRouteScene(configuration:.init(countryCode:country,stageCount:12,currentStageIndex:current,completedStageIndices:Set(0..<current),dueStageIndices:[],isDark:scheme == .dark,reduceMotion:reduced || systemReduced,isActive:phase == .active,bottomOverlayInset:180,animationToken:current),recenterToken:recenter,onCameraPosition:{ if carVisible != $0.isCarVisible { carVisible=$0.isCarVisible } })
            VStack(spacing:12) {
                Text("Motion fixture · stage \(current+1) · car \(carVisible ? "visible" : "outside viewport")").font(.caption)
                Toggle("Reduce Motion fixture",isOn:$reduced)
                HStack {
                    Button("Complete fixture stage") { current=min(11,current+1) }.buttonStyle(.borderedProminent)
                    Button("Go to car") { recenter+=1 }.buttonStyle(.bordered)
                }.frame(minHeight:44)
            }.padding(16).background(.regularMaterial,in:RoundedRectangle(cornerRadius:22)).padding(16)
        }.navigationTitle("Route motion · "+country).navigationBarTitleDisplayMode(.inline)
    }
}
#endif
