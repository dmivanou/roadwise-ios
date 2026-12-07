import SwiftUI
import CoreHaptics
import AVFoundation

@main struct RoadwiseApp: App {
    @UIApplicationDelegateAdaptor(StudyAppDelegate.self) private var appDelegate
    private let library = Result { try Library(directory: Bundle.main.resourceURL!) }
    var body: some Scene {
        WindowGroup {
            switch library {
            case .success(let library):
                #if DEBUG
                #if targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-ux-review") && ProcessInfo.processInfo.arguments.contains("-test-offline") { UXReviewRoot(library:library) }
                else { debugRoot(library:library) }
                #else
                debugRoot(library:library)
                #endif
                #else
                AppRoot(library:library)
                #endif
            case .failure: ContentUnavailableView(rwText("Не удалось открыть уроки"), systemImage: "exclamationmark.triangle", description: Text(rwText("Не удалось прочитать материалы. Перезапусти Roadwise. Перед переустановкой сохрани прогресс и записи: локальные черновики и несинхронизированные данные могут потеряться.")))
            }
        }
    }
    #if DEBUG
    @ViewBuilder private func debugRoot(library:Library)->some View {
                if ProcessInfo.processInfo.arguments.contains("-auth-art-review") { AuthView().environmentObject(AuthModel()).environmentObject(SettingsModel()) }
                else if ProcessInfo.processInfo.arguments.contains("-journey-review") { JourneyPreviewRoot(library:library) }
                else if ProcessInfo.processInfo.arguments.contains("-country-review") { CountryArtworkReview(library:library) }
                else if ProcessInfo.processInfo.arguments.contains("-visual-review") { VisualReviewRoot(library:library) }
                else { AppRoot(library:library) }
    }
    #endif
}
struct AppRoot: View {
    @StateObject private var auth = AuthModel()
    @StateObject private var connection=ConnectionModel()
    @StateObject private var plus=PlusModel()
    @StateObject private var accountServices=AccountServices()
    @StateObject private var settings=SettingsModel()
    @StateObject private var study=StudyModel()
    @StateObject private var learning: LearningModel
    @ObservedObject private var inbox=StudyInbox.shared
    @State private var selectedTab = 0
    @State private var launch = true
    @State private var bootStarted = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduced
    init(library: Library) { _learning = StateObject(wrappedValue: LearningModel(library: library)) }
    var body: some View {
        ZStack {
            Group {
                if let user=auth.user {
                    if settings.owner != user.id { ProgressView() }
                    else if !settings.preferences.completed { SetupView(preferences:settings.preferences) }
                    else { MainTabs(selection:$selectedTab).id("\(settings.owner ?? "guest")|\(settings.country)") }
                } else if auth.guest { if !settings.preferences.completed { SetupView(preferences:settings.preferences) } else { MainTabs(selection:$selectedTab).id("\(settings.owner ?? "guest")|\(settings.country)") } }
                else { AuthView(sceneEnabled:!launch) }
            }.allowsHitTesting(!auth.locked).accessibilityHidden(auth.locked)
            if phase != .active && auth.biometric {
                Color(.systemBackground).ignoresSafeArea().overlay {
                    Label(AppBrand.name, systemImage: "lock.fill").font(.title2.bold())
                }.zIndex(9)
            }
            if launch {
                RoadLaunchView { withAnimation(reduced ? nil : .easeOut(duration:0.2)) { launch = false } }.transition(.opacity).zIndex(10)
            }
        }
        .background { PrivacyCurtain(auth:auth,settings:settings,phase:phase).frame(width:0,height:0) }
        .environmentObject(study).environmentObject(auth).environmentObject(learning).environmentObject(settings).environmentObject(connection).environmentObject(plus).environment(\.locale,Locale(identifier:settings.language.rawValue)).tint(.roadBlue)
        .task(id:"\(settings.owner ?? "guest")|\(settings.country)") { study.bind(owner:settings.owner,country:settings.country) }
        .task(id:reminderKey) {
            guard study.owner==settings.owner,study.country==settings.country else { return }
            // Face ID locking is not logout: retain reminders based on loaded account results.
            if auth.locked || (auth.user==nil && auth.remembered != nil && !auth.guest) { return }
            let bank=learning.library.authoredBank(country:settings.country)
            let agenda=bank.map { DailyAgenda.make(bank:$0,results:learning.bankResults,goal:study.goal) }
            var due=PersonalLearning.cards(results:learning.bankResults,questions:bank?.questions ?? []).map { Date(timeIntervalSince1970:$0.dueAt/1000) }
            if let course=learning.library.understanding[settings.country] {
                for concept in course.conceptIDs {
                    if let date=UnderstandingProgress.dueAt(concept:concept,course:course,records:learning.understandingResponses) { due.append(Date(timeIntervalSince1970:date/1000)) }
                }
            }
            let answered=learning.library.understanding[settings.country].map { UnderstandingProgress.answeredToday(course:$0,records:learning.understandingResponses) } ?? 0
            let done=agenda.map{$0.answeredToday+answered >= $0.target} ?? false
            await StudyNotificationScheduler.shared.update(goal:study.goal,owner:auth.guest ? nil : (auth.user?.id ?? auth.remembered?.user.id),country:settings.country,language:settings.language,done:done,dueDates:due)
        }
        .sheet(isPresented:Binding(get:{inbox.pending && auth.user != nil && !launch && settings.preferences.completed},set:{ if !$0 { inbox.pending=false } })) { NavigationStack { PersonalPlanView(country:inbox.country).environmentObject(study).environmentObject(learning).environmentObject(settings).environmentObject(plus).environmentObject(auth) } }
        .onOpenURL { accountServices.receive($0) }
        .sheet(item:Binding(get:{ accountServices.incoming.flatMap { $0.kind=="reset" || auth.unlocked ? $0 : nil } },set:{ accountServices.incoming=$0 })) { action in IncomingAccountView(action:action).environmentObject(auth).environmentObject(learning) }
        .onChange(of:settings.country) { _,_ in selectedTab=0 }
        .onChange(of:auth.locked) { _,locked in if !locked { Task { await learning.sync(auth:auth) } } }
        .onChange(of:connection.online) { _,online in if online { Task { await learning.sync(auth:auth);await plus.refresh() } } }
        .task {
            guard !bootStarted else { return }
            bootStarted = true
            async let restore: () = auth.restore()
            try? await Task.sleep(for: .milliseconds(reduced ? 200 : 4500))
            withAnimation(reduced ? nil : .easeOut(duration:0.2)) { launch = false }
            await restore
            await learning.refreshSources()
        }
        // A biometric lock hides the session, but keeps the remembered account language.
        .onChange(of: auth.user?.id, initial: true) { _, _ in
            selectedTab=0
            settings.bind(owner:auth.user?.id ?? (auth.guest ? nil : auth.remembered?.user.id))
            learning.load(user:auth.user)
            Task { await plus.bind(auth.user);await learning.sync(auth:auth) }
        }
        .onChange(of:auth.guest) { _,_ in
            guard auth.user == nil else { return }
            selectedTab=0
            settings.bind(owner:auth.guest ? nil : auth.remembered?.user.id)
            learning.load(user:nil)
        }
        .onChange(of: phase) { _, value in
            if value == .background { launch = false; auth.background() }
            if value == .active { Task { await learning.refreshSources(); await learning.sync(auth: auth) } }
        }
    }
    private var reminderKey:String {
        "\(phase)-\(settings.owner ?? "guest")-\(auth.remembered?.user.id ?? "none")-\(auth.guest)-\(settings.country)-\(settings.language)-\(study.owner ?? "guest")-\(study.country)-\(study.goal)-\(learning.bankResults.map(\.id).joined(separator:","))-\(learning.understandingResponses.map(\.id).joined(separator:","))"
    }

}
/// Locally bundled 3D film. Completion dismisses the splash; the root has a failure timeout.
private struct RoadLaunchView: View {
    var finished: () -> Void
    @StateObject private var playback = LaunchPlayback()
    @StateObject private var haptics = LaunchHaptics()
    @State private var played = false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Image(uiImage: UIImage(named: reduced ? "launch-still.png" : "launch-first.png") ?? UIImage())
                    .resizable().scaledToFill()
                if !reduced { LaunchMovieSurface(player: playback.player) }
            }.frame(width:geometry.size.width,height:geometry.size.height).clipped()
        }.ignoresSafeArea().accessibilityElement(children:.ignore).accessibilityLabel(AppBrand.name)
            .onReceive(playback.$ended) { if $0 { finished() } }
            .task(id:phase) {
                guard phase == .active, !reduced else { playback.pause(); haptics.stop(); return }
                playback.player?.play()
                if !played { played = true; haptics.play() }
            }
            .onChange(of:reduced) { _, value in
                if value { playback.pause(); haptics.stop(); finished() }
            }
            .onDisappear { playback.pause(); haptics.stop() }
    }
}
@MainActor private final class LaunchPlayback: ObservableObject {
    let player: AVPlayer?
    @Published var ended = false
    private var endObserver: NSObjectProtocol?
    init() {
        guard let url = Bundle.main.url(forResource:"launch-cinematic",withExtension:"mp4") else { player = nil; return }
        let item = AVPlayerItem(url:url)
        player = AVPlayer(playerItem:item)
        player?.isMuted = true
        player?.actionAtItemEnd = .pause
        endObserver = NotificationCenter.default.addObserver(forName:.AVPlayerItemDidPlayToEndTime,object:item,queue:.main) { [weak self] _ in
            Task { @MainActor [weak self] in self?.ended = true }
        }
    }
    func pause() { player?.pause() }
    deinit { if let endObserver { NotificationCenter.default.removeObserver(endObserver) } }
}
private struct LaunchMovieSurface: UIViewRepresentable {
    let player: AVPlayer?
    func makeUIView(context:Context) -> LaunchMovieUIView {
        let view = LaunchMovieUIView()
        view.movieLayer.videoGravity = .resizeAspectFill
        view.movieLayer.player = player
        view.isUserInteractionEnabled = false
        return view
    }
    func updateUIView(_ view:LaunchMovieUIView,context:Context) { view.movieLayer.player = player }
    static func dismantleUIView(_ view:LaunchMovieUIView,coordinator:()) { view.movieLayer.player = nil }
}
private final class LaunchMovieUIView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var movieLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

/// One mild tick when the new wordmark settles at 2.10 seconds; no old acceleration envelope.
@MainActor private final class LaunchHaptics: ObservableObject {
    private var engine: CHHapticEngine?
    private var player: (any CHHapticPatternPlayer)?
    func play() {
        guard GameHaptics.enabled, CHHapticEngine.capabilitiesForHardware().supportsHaptics else { return }
        do {
            let engine = try CHHapticEngine(); self.engine = engine
            engine.isAutoShutdownEnabled = true
            try engine.start()
            let landing = CHHapticEvent(eventType:.hapticTransient,parameters:[
                .init(parameterID:.hapticIntensity,value:0.2),
                .init(parameterID:.hapticSharpness,value:0.2)
            ],relativeTime:2.1)
            let pattern = try CHHapticPattern(events:[landing],parameters:[])
            player = try engine.makePlayer(with:pattern)
            try player?.start(atTime:CHHapticTimeImmediate)
        } catch { stop() }
    }
    func stop() {
        try? player?.stop(atTime:CHHapticTimeImmediate); player = nil
        engine?.stop(completionHandler:nil); engine = nil
    }
}

enum RoadTheme {
    static func color(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red:CGFloat((hex >> 16) & 255)/255,green:CGFloat((hex >> 8) & 255)/255,blue:CGFloat(hex & 255)/255,alpha:1)
        })
    }
    static let canvas = color(0xF5F3ED,0x101820)
    static let surface = color(0xFFFFFF,0x1C2833)
    static let raised = color(0xE9EAE5,0x2B3946)
    static let accent = color(0x145BCA,0x8BB9FF)
    static let action = Color(red:0.08,green:0.33,blue:0.79)
    static let actionOnColor = Color.white
    static let success = color(0x1D713E,0x83DCA0)
    static let warning = color(0x925018,0xFFBD83)
    static let ink = color(0x172F39,0xF1F3EE)
    static let muted = color(0x586C73,0xACBDC5)
}
extension Color { static let roadBlue = RoadTheme.accent }
@MainActor enum GameHaptics {
    private static var engine: CHHapticEngine?
    static var enabled:Bool { UserDefaults.standard.object(forKey:"roadwise.haptics") as? Bool ?? true }
    static func selection() { if enabled { UISelectionFeedbackGenerator().selectionChanged() } }
    static func success() { if enabled { UINotificationFeedbackGenerator().notificationOccurred(.success) } }
    static func warning() { if enabled { UIImpactFeedbackGenerator(style:.medium).impactOccurred(intensity:0.55) } }
    static func collision() {
        guard enabled else { return }
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else { warning(); return }
        do {
            if engine == nil { engine=try CHHapticEngine() }
            try engine?.start()
            let events:[CHHapticEvent] = [
                CHHapticEvent(eventType:.hapticTransient,parameters:[.init(parameterID:.hapticIntensity,value:0.65),.init(parameterID:.hapticSharpness,value:0.65)],relativeTime:0),
                CHHapticEvent(eventType:.hapticContinuous,parameters:[.init(parameterID:.hapticIntensity,value:0.22),.init(parameterID:.hapticSharpness,value:0.15)],relativeTime:0.035,duration:0.13)
            ]
            let player=try engine?.makePlayer(with:CHHapticPattern(events:events,parameters:[])); try player?.start(atTime:CHHapticTimeImmediate)
        } catch { warning() }
    }
}
struct RoadPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration:Configuration)->some View {
        configuration.label.scaleEffect(configuration.isPressed && !reduced ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.84 : 1)
            .animation(reduced ? nil : .easeOut(duration:0.14),value:configuration.isPressed)
    }
}
struct PrimaryButton: View {
    let title: String
    var symbol = "arrow.right"
    var disabled = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack { Text(title).fontWeight(.semibold); Spacer(); Image(systemName:symbol) }
                .padding(.horizontal,18).padding(.vertical,15).frame(maxWidth:.infinity,minHeight:52)
                .foregroundStyle(disabled ? RoadTheme.muted : .white)
                .background(disabled ? RoadTheme.raised : RoadTheme.action,in:RoundedRectangle(cornerRadius:18))
        }.buttonStyle(RoadPressStyle()).disabled(disabled)
    }
}
struct Notice: View {
    let text: String
    var body: some View { Label(text, systemImage:"info.circle").font(.subheadline).foregroundStyle(.secondary).padding(14).frame(maxWidth:.infinity,alignment:.leading).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:16)) }
}
struct MainTabs: View {
    @Binding var selection:Int
    var body: some View {
        TabView(selection:$selection) {
            NavigationStack { RouteView() }.tabItem { Label(rwText("Учиться"),systemImage:"point.topleft.down.to.point.bottomright.curvepath") }.tag(0)
            NavigationStack { PracticeView() }.tabItem { Label(rwText("Тренировка"),systemImage:"steeringwheel") }.tag(1)
            NavigationStack { ProfileView() }.tabItem { Label(rwText("Профиль"),systemImage:"person.crop.circle") }.tag(2)
        }
    }
}

struct AuthView: View {
    var sceneEnabled=true
    @EnvironmentObject private var auth:AuthModel
    @EnvironmentObject private var settings:SettingsModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var register=false
    @State private var passwordMode=false
    @State private var recovery=false
    @State private var name=""
    @State private var email=""
    @State private var password=""
    @State private var showPassword=false
    @State private var submitted=false
    private enum Field:Hashable { case name,email,password }
    @FocusState private var focus:Field?
    private var quick:Bool { auth.remembered != nil && !passwordMode }
    private var headerHeight:CGFloat { typeSize.isAccessibilitySize || focus != nil ? 44 : quick ? 150 : 72 }
    private var emailValid:Bool { email.trimmingCharacters(in:.whitespacesAndNewlines).range(of:"^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$",options:.regularExpression) != nil }
    private var ready:Bool { emailValid && !password.isEmpty && (!register || (!name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && password.count>=10)) }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    HStack {
                        BrandWordmark(font: .title2.bold(), markSize: 30).foregroundStyle(RoadTheme.ink)
                        Spacer()
                        Menu { ForEach(AppLanguage.allCases) { language in Button(language.nativeName) { settings.selectLanguage(language) } } } label: {
                            Label(settings.language.nativeName,systemImage:"character.bubble").font(.subheadline).padding(8).frame(minHeight:44).background(.regularMaterial,in:Capsule())
                        }.disabled(auth.busy).accessibilityLabel(rwText("Язык приложения"))
                    }.frame(height:headerHeight,alignment:.top).padding(.top,16)
                    Text(rwText(quick ? "С возвращением" : register ? "Начни свой маршрут" : "Дорога начинается здесь")).font(.largeTitle.bold())
                    Text(rwText("Понимай правила. Принимай уверенные решения.")).font(.subheadline).foregroundStyle(RoadTheme.muted)
                    if let account=auth.remembered,quick {
                        Label(account.user.name,systemImage:"person.crop.circle.fill").font(.headline)
                        PrimaryButton(title:auth.busy ? rwText("Открываем…") : account.biometric ? rwText("Войти через \(auth.biometricName)") : rwText("Открыть Roadwise"),symbol:account.biometric ? "faceid" : "arrow.right",disabled:auth.busy) { Task { await auth.unlock() } }
                        Button(rwText("Войти с паролем")) { email=account.user.email;passwordMode=true;auth.error=nil }.frame(minHeight:44).disabled(auth.busy)
                        Text(rwText("При отсутствии сети быстрый вход открывает сохранённое обучение. Синхронизация продолжится после подключения.")).font(.footnote).foregroundStyle(RoadTheme.muted)
                    } else {
                        Picker(rwText("Действие"),selection:$register) { Text(rwText("Вход")).tag(false);Text(rwText("Регистрация")).tag(true) }.pickerStyle(.segmented).disabled(auth.busy)
                        VStack(spacing:16) {
                            if register { field(rwText("Как тебя зовут?"),text:$name,type:.name,field:.name).submitLabel(.next).onSubmit { focus = .email } }
                            field(rwText("Электронная почта"),text:$email,type:.emailAddress,field:.email).textInputAutocapitalization(.never).keyboardType(.emailAddress).autocorrectionDisabled().submitLabel(.next).onSubmit { focus = .password }
                            if (submitted || (!email.isEmpty && focus != .email)) && !emailValid { Text(rwText("Укажи почту в формате name@example.com")).font(.footnote).foregroundStyle(.red).frame(maxWidth:.infinity,alignment:.leading) }
                            VStack(alignment:.leading,spacing:8) {
                                Text(rwText("Пароль")).font(.subheadline.weight(.semibold))
                                HStack {
                                    Group { if showPassword { TextField(rwText("Пароль"),text:$password) } else { SecureField(rwText("Пароль"),text:$password) } }
                                        .textContentType(register ? .newPassword : .password).textInputAutocapitalization(.never).autocorrectionDisabled().focused($focus,equals:.password).submitLabel(.go).onSubmit { submit() }
                                    Button { showPassword.toggle() } label: { Image(systemName:showPassword ? "eye.slash" : "eye").frame(width:44,height:44) }.accessibilityLabel(rwText(showPassword ? "Скрыть пароль" : "Показать пароль"))
                                }.padding(.leading,16).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:16))
                                if register { Text(rwText("Не меньше 10 символов. Можно использовать парольную фразу.")).font(.footnote).foregroundStyle(RoadTheme.muted) }
                            }
                        }.disabled(auth.busy)
                        PrimaryButton(title:auth.busy ? rwText("Подключаемся…") : rwText(register ? "Создать аккаунт" : "Войти"),disabled:auth.busy || !ready) { submit() }
                        if auth.remembered != nil { Button(rwText("Вернуться к быстрому входу")) { passwordMode=false;password="";focus=nil;auth.error=nil }.frame(minHeight:44).disabled(auth.busy) }
                    }
                    if let error=auth.error { Text(error).font(.subheadline).foregroundStyle(.red).accessibilityIdentifier("auth-error") }
                    Button(rwText("Забыли пароль?")) { recovery=true }.frame(minHeight:44).disabled(auth.busy)
                    Button(rwText("Попробовать без аккаунта")) { focus=nil;auth.beginGuest() }.frame(maxWidth:.infinity,minHeight:48).disabled(auth.busy)
                    Text(rwText("Выбери язык и страну, затем попробуй урок. Гостевые результаты остаются на этом iPhone отдельно от аккаунта.")).font(.footnote).foregroundStyle(RoadTheme.muted)
                }.padding(.horizontal,24).padding(.bottom,24)
            }.background(alignment:.top) {
                AuthScenery(active:sceneEnabled && focus==nil).frame(height:headerHeight+180)
                    .overlay { LinearGradient(stops:[.init(color:.clear,location:0.3),.init(color:RoadTheme.canvas,location:1)],startPoint:.top,endPoint:.bottom) }.ignoresSafeArea(edges:.top)
            }.background(RoadTheme.canvas).scrollDismissesKeyboard(.interactively)
                .sheet(isPresented:$recovery) { NavigationStack { PasswordRecoveryView().toolbar { ToolbarItem(placement:.cancellationAction) { Button(rwText("Закрыть")) { recovery=false } } } } }
                .onChange(of:register) { _,_ in submitted=false;auth.error=nil;focus=register ? .name : .email }
        }
    }
    private func submit() {
        submitted=true;guard ready,!auth.busy else { return };focus=nil
        Task { await auth.signIn(register:register,name:name,email:email,password:password);if auth.user != nil && !auth.locked { password="" } }
    }
    private func field(_ title:String,text:Binding<String>,type:UITextContentType,field:Field)->some View {
        VStack(alignment:.leading,spacing:8) { Text(title).font(.subheadline.weight(.semibold));TextField(title,text:text).textContentType(type).focused($focus,equals:field).padding(16).background(RoadTheme.surface,in:RoundedRectangle(cornerRadius:16)) }
    }
}

struct RouteView: View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @Environment(\.dynamicTypeSize) private var typeSize
    private var headerLayout: AnyLayout { typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8)) : AnyLayout(HStackLayout(spacing: 10)) }
    private let flags=["DE":"🇩🇪","BY":"🇧🇾","KZ":"🇰🇿","PL":"🇵🇱","GB":"🇬🇧","RU":"🇷🇺","UZ":"🇺🇿"]
    var body:some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:2) {
                headerLayout {
                    VStack(alignment: .leading, spacing: 2) {
                    BrandWordmark().foregroundStyle(RouteMapTheme.ink)
                    Text(rwText("Категория B")+" · "+settings.language.nativeName).font(.caption2).foregroundStyle(RoadTheme.muted)
                    }
                    if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
                HStack(spacing: 10) {
                Menu {
                    ForEach(learning.library.countries) { descriptor in
                        Button { settings.selectCountry(descriptor.country) } label: {
                            if settings.country==descriptor.country { Label(rwText(descriptor.name),systemImage:"checkmark") } else { Text(rwText(descriptor.name)) }
                        }
                    }
                    NavigationLink { CountryCompareView().toolbar(.visible,for:.navigationBar) } label: { Label(rwText("Правила двух стран"),systemImage:"arrow.left.arrow.right") }
                } label: {
                    HStack(spacing:5) { Text(flags[settings.country] ?? "");Text(learning.library.countryName(settings.country)).font(.subheadline.weight(.semibold)).lineLimit(typeSize.isAccessibilitySize ? 2 : 1).fixedSize(horizontal: false, vertical: true);Image(systemName:"chevron.down").font(.caption2.weight(.bold)) }.foregroundStyle(RouteMapTheme.ink).frame(minHeight:44)
                }.accessibilityLabel(rwText("Страна ПДД")).accessibilityValue(learning.library.countryName(settings.country))
                    NavigationLink { CourseContentsView(country:settings.country).toolbar(.visible,for:.navigationBar) } label: { Image(systemName:"magnifyingglass").font(.system(size:20,weight:.medium)).foregroundStyle(RouteMapTheme.ink).frame(width:44,height:44) }.accessibilityLabel(rwText("Содержание и материалы"))
                }
                }
            }.padding(.horizontal,18).padding(.bottom,4).background(RoadTheme.surface)
            AuthoredCourseView(country:settings.country)
            }
        .toolbar(.hidden,for:.navigationBar).background(RoadTheme.surface)
    }
}
struct PracticeView: View {
    @EnvironmentObject private var settings:SettingsModel
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var auth:AuthModel
    var body:some View {
        List {
            Section(learning.library.countryName(settings.country)) {
                LearningNextStep(country:settings.country,hero:false)
            }
            // Four task groups keep the first choice short; all existing practice modes remain available.
            DisclosureGroup(rwText("Проверить знания")) {
                NavigationLink { UnderstandingCourseView(country:settings.country) } label: { Label(rwText("Проверка понимания"),systemImage:"lightbulb") }
                NavigationLink { ExamPreparationView(country:settings.country) } label: { Label(rwText("Экзаменационная практика"),systemImage:"checklist") }
                NavigationLink { PersonalPlanView() } label: { Label(rwText("План на сегодня"),systemImage:"sun.max") }
                if let provider=learning.library.providers.first(where:{$0.country==settings.country}) {
                    NavigationLink { BankDetail(provider:provider) } label: { Label(rwText("Короткая тренировка"),systemImage:"checklist") }
                }
                NavigationLink { ExamStartView() } label: { Label(rwText("Учебный экзамен"),systemImage:"timer") }
                if settings.country=="DE" {
                    NavigationLink { ExerciseSession(exercises:learning.library.curriculum.quiz,kind:"quiz",lesson:nil,title:rwText("Мини-тест")) } label: { Label(rwText("Мини-тест · 10 ситуаций"),systemImage:"car.side") }.disabled(!learning.ready)
                }
            }
            DisclosureGroup(rwText("Разобрать ситуации")) {
                NavigationLink { SituationStudioView() } label: { Label(rwText("Дорожные ситуации"),systemImage:"car.side.fill") }
                NavigationLink { HazardHubView() } label: { Label(rwText("Заметь опасность"),systemImage:"eye") }
                NavigationLink { InteractivePracticeView() } label: { Label(rwText("Интерактивная практика"),systemImage:"hand.draw") }
            }
            DisclosureGroup(rwText("Выучить знаки")) {
                NavigationLink { SignAtlasView() } label: { Label(rwText("Атлас знаков"),systemImage:"signpost.right.and.left") }
                NavigationLink { SignReferenceView() } label: { Label(rwText("Знаки в контексте"),systemImage:"books.vertical") }
                NavigationLink { SimilarSignsView() } label: { Label(rwText("Не перепутай знаки"),systemImage:"rectangle.on.rectangle") }
            }
            DisclosureGroup(rwText("Материалы")) {
                NavigationLink { RuleGlossaryView() } label: { Label(rwText("Термины в контексте"),systemImage:"text.book.closed") }
                NavigationLink { SourcesView() } label: { Label(rwText("Правила и источники"),systemImage:"doc.text.magnifyingglass") }
                NavigationLink { BankCountriesView() } label: { Label(rwText("Банки других стран"),systemImage:"globe") }
            }
        }.navigationTitle(rwText("Тренировка"))
    }
}
struct BankCountriesView:View {
    @EnvironmentObject private var learning:LearningModel
    var body:some View { List(learning.library.providers) { provider in NavigationLink { BankDetail(provider:provider) } label: { Text(rwText(provider.name)) } }.navigationTitle(rwText("Банки других стран")) }
}
struct ProfileView: View {
    @EnvironmentObject private var auth: AuthModel
    @EnvironmentObject private var learning: LearningModel
    @State private var confirmLogout = false
    @State private var setupPart:SetupPart?
    @EnvironmentObject private var settings:SettingsModel
    @AppStorage("roadwise.haptics") private var haptics = true
    var body: some View {
        List {
            Section {
                Label { VStack(alignment:.leading,spacing:4) { Text(auth.user?.name ?? rwText("Гость")).font(.title2.bold()); Text(auth.user?.email ?? rwText("Первый шаг уже сделан")).font(.subheadline).foregroundStyle(.secondary) } } icon: { Image(systemName:"person.crop.circle.fill").font(.largeTitle) }
            }
            Section(rwText("Обучение")) {
                NavigationLink { DrivingSchoolView() } label: { Label(rwText("Моя автошкола"),systemImage:"steeringwheel") }
                NavigationLink { StudySettingsView() } label: { Label(rwText("Цель и напоминания"),systemImage:"calendar.badge.clock") }
                Button { setupPart = .language } label: { LabeledContent(rwText("Язык приложения"),value:settings.language.nativeName) }
                Button { setupPart = .country } label: { LabeledContent(rwText("Страна ПДД"),value:learning.library.countryName(settings.country)) }
                NavigationLink { JourneyCollectionView() } label: { Label(rwText("Моя коллекция"),systemImage:"seal") }
                Text(rwText("Настройки сохраняются на этом iPhone отдельно для каждого аккаунта.")).font(.footnote).foregroundStyle(.secondary)
            }
            Section(rwText("Твой прогресс")) {
                LabeledContent(rwText("Опыт"),value:"\(learning.summary.xp + BankProgress.xp(learning.bankResults)) XP")
                LabeledContent(rwText("Сегодня"),value:"\(learning.summary.dailyXP + BankProgress.xp(learning.bankResults,day:Learning.day())) XP")
                LabeledContent(rwText("Серия"),value:rwText("\(StudyActivity.streak(events:learning.progress.events,results:learning.bankResults,understandingResponses:learning.understandingResponses,owner:learning.accountKey,courses:Array(learning.library.understanding.values))) дн."))
                Text(rwText("Серия учитывает обучение во всех странах. Учебный день — по времени iPhone.")).font(.footnote).foregroundStyle(.secondary)
                if settings.country == "DE" { LabeledContent(rwText("Лучший мини-тест"),value:learning.summary.bestQuiz.map { "\($0) / 10" } ?? rwText("Ещё впереди")) }
                if auth.user != nil {
                    LabeledContent(rwText("Ожидают облака"),value:"\(learning.pendingCount)")
                    if auth.offlineSession { Text(rwText("Офлайн: обучение доступно, результаты отправим после подключения.")) }
                    LabeledContent(rwText("Тренировка") + " · " + rwText("Синхронизация"),value:learning.syncing ? rwText("Сохраняем…") : learning.pendingCount==0 && learning.error==nil && learning.bankError==nil ? rwText("Сохранено в облаке") : rwText("Сохранено на iPhone · ждёт сети"))
                    Button(rwText("Синхронизировать")) { Task { await learning.sync(auth:auth) } }.disabled(learning.syncing || !learning.ready)
                }
                Text(rwText("История понимания и черновики сохраняются только на этом iPhone.")).font(.footnote).foregroundStyle(.secondary)
                if let error = learning.error { Text(error).foregroundStyle(.red).font(.footnote) }
            }
            Section(rwText("Ощущения")) { Toggle(rwText("Вибрация"),isOn:$haptics); Text(rwText("Отклик при выборе, ответе и заставке. Его можно выключить; все результаты видны и на экране.")).font(.footnote).foregroundStyle(.secondary) }
            if auth.user != nil {
                Section { NavigationLink(rwText("Управление аккаунтом")) { AccountView() } }
                Section(rwText("Безопасность")) {
                    Toggle(isOn:Binding(get:{ auth.biometric },set:{ enabled in Task { await auth.setBiometric(enabled) } })) { Label(rwText("Вход через \(auth.biometricName)"),systemImage:"faceid") }.disabled(auth.busy)
                    Text(rwText("После сворачивания приложение блокируется. Ключ входа хранится в защищённом хранилище iPhone.")).font(.footnote).foregroundStyle(.secondary)
                    if let error = auth.error { Text(error).font(.footnote).foregroundStyle(.red) }
                }
                Section { Button(rwText("Выйти из аккаунта"),role:.destructive) { confirmLogout = true }.disabled(auth.busy) }
            } else { Section { Button(rwText("Войти или создать аккаунт")) { auth.guest = false } } }
            Section { NavigationLink(AppBrand.plusName) { PlusView() };NavigationLink(rwText("Конфиденциальность и условия")) { PrivacyView() } }
            Section { NavigationLink(rwText("Источники и лицензии")) { SourcesView() }; Text(rwText("Roadwise · Swift\nТеория и задания по правилам выбранной страны.")).font(.footnote).foregroundStyle(.secondary) }
        }.navigationTitle(rwText("Профиль")).sheet(item:$setupPart) { part in SetupView(preferences:settings.preferences,editing:true,part:part) }.confirmationDialog(rwText("Выйти из аккаунта?"),isPresented:$confirmLogout,titleVisibility:.visible) { Button(rwText("Выйти"),role:.destructive) { Task { await auth.signOut() } } } message: { Text((learning.pendingCount==0 ? "" : rwText("Есть несинхронизированные результаты. Они останутся на этом iPhone для следующего входа.") + "\n\n") + rwText("История понимания и черновики сохраняются только на этом iPhone.")) }
    }
}

#if DEBUG
/// Offline QA of the real bank screen. No auth bypass exists in Release builds.
private struct VisualReviewRoot:View {
    let library:Library
    @StateObject private var learning:LearningModel
    @StateObject private var settings=SettingsModel()
    @StateObject private var auth=AuthModel()
    init(library:Library) { self.library=library;_learning=StateObject(wrappedValue:LearningModel(library:library)) }
    private var questions:[BankQuestion] {
        let args=ProcessInfo.processInfo.arguments
        if args.contains("-visual-memos"),let url=Bundle.main.url(forResource:"question-visual-coverage",withExtension:"json"),let data=try? Data(contentsOf:url),let catalogue=try? JSONDecoder().decode(QuestionVisualCoverage.self,from:data) {
            let subject=args.firstIndex(of:"-memo-subject").flatMap { $0+1 < args.count ? args[$0+1] : nil }
            let country=args.firstIndex(of:"-memo-country").flatMap { $0+1 < args.count ? args[$0+1] : nil }
            var seen=Set<String>()
            return catalogue.decisions.filter { d in
                d.mode == .memo && (subject == nil || d.diagram?.subject.rawValue == subject) && (country == nil || d.country == country) && seen.insert([d.diagram!.subject.rawValue,d.diagram!.variant?.rawValue,d.diagram!.britishFeature?.rawValue,d.diagram!.signal?.rawValue,d.diagram!.lineStyle?.rawValue,d.diagram!.gateState?.rawValue].compactMap { $0 }.joined(separator:"-")).inserted
            }.compactMap { d in library.allBankQuestions.first { d.matches($0,translation:library.translations.questions[$0.sourceId]) } }
        }
        guard let url=Bundle.main.url(forResource:"question-scenes",withExtension:"json"),let data=try? Data(contentsOf:url),let catalogue=try? JSONDecoder().decode(QuestionVisualCatalogue.self,from:data) else { return [] }
        let requested=args.firstIndex(of:"-visual-kind").flatMap { $0+1 < args.count ? args[$0+1] : nil }
        return catalogue.scenes.filter { requested == nil || $0.kind.rawValue == requested }.compactMap { scene in library.allBankQuestions.first { $0.id==scene.id } }
    }
    var body:some View {
        NavigationStack {
            if ProcessInfo.processInfo.arguments.contains("-memo-gallery") {
                MemoReviewGallery(questions:questions,library:library)
            } else { BankSession(questions:questions) }
        }.environmentObject(learning).environmentObject(settings).environmentObject(auth)
            .environment(\.locale,Locale(identifier:settings.language.rawValue))
            .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-visual-dark") ? .dark : nil)
            .dynamicTypeSize(ProcessInfo.processInfo.arguments.contains("-visual-large-text") ? .accessibility2 : .large)
            .task { settings.bind(owner:nil) }
    }
}

private struct MemoReviewGallery:View {
    let questions:[BankQuestion]
    let library:Library
    private let catalogue:QuestionVisualCoverage? = {
        guard let url=Bundle.main.url(forResource:"question-visual-coverage",withExtension:"json"),let data=try? Data(contentsOf:url) else { return nil }
        return try? JSONDecoder().decode(QuestionVisualCoverage.self,from:data)
    }()
    var body:some View {
        ScrollView {
            LazyVStack(spacing:24) {
                ForEach(questions) { q in
                    if let decision=catalogue?.decision(for:q,translation:library.translations.questions[q.sourceId]) {
                        VStack(alignment:.leading,spacing:6) {
                            Text(q.id+" · "+(decision.diagram?.subject.rawValue ?? "")).font(.caption.monospaced())
                            Text(rwText(q.original.prompt)).font(.caption).lineLimit(2)
                            LearningDiagramView(decision:decision,prompt:rwText(q.original.prompt),answer:rwText(q.original.options.filter { q.correct.contains($0.id) }.map(\.label).joined(separator:" · ")),explanation:rwText(q.explanation ?? ""))
                        }.id(q.id)
                    }
                }
            }.padding(16)
        }.background(RoadTheme.canvas).navigationTitle("Visual QA")
    }
}
#endif
