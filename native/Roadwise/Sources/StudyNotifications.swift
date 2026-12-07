import SwiftUI
import UserNotifications

@MainActor final class StudyModel:ObservableObject {
    @Published private(set) var goal=StudyGoal()
    @Published private(set) var owner:String?
    @Published private(set) var country="DE"
    @Published var message:String?
    private let store=StudyGoalStore()
    private var bound=false
    func bind(owner:String?,country:String) {
        guard !bound || self.owner != owner || self.country != country else { return }
        bound=true;self.owner=owner;self.country=country
        goal=store.load(owner:owner ?? "guest",country:country)
    }
    func save(_ value:StudyGoal) { guard value.valid else { return };store.save(value,owner:owner ?? "guest",country:country);goal=value }
    func enableReminders(_ enabled:Bool) async {
        if !enabled { var value=goal;value.reminders=false;save(value);return }
        let requestedOwner=owner,requestedCountry=country
        do {
            let allowed=try await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound])
            guard owner==requestedOwner,country==requestedCountry else { return }
            var value=goal;value.reminders=allowed;save(value)
            message=allowed ? nil : rwText("Уведомления выключены в настройках iPhone.")
        } catch { message=rwText("Не удалось настроить уведомления. Попробуй ещё раз.") }
    }
}
/// Serial reconciliation avoids old country/account tasks adding notifications after a newer cancellation.
actor StudyNotificationScheduler {
    static let shared=StudyNotificationScheduler()
    private var revision=0
    func update(goal:StudyGoal,owner:String?,country:String,language:AppLanguage,done:Bool,dueDates:[Date]) async {
        revision += 1;let current=revision
        let center=UNUserNotificationCenter.current()
        let status=await center.notificationSettings()
        guard current==revision else { return }
        let pending=await center.pendingNotificationRequests()
        guard current==revision else { return }
        center.removePendingNotificationRequests(withIdentifiers:pending.filter { $0.identifier.hasPrefix("roadwise.study.") }.map(\.identifier))
        if owner==nil { center.removeAllDeliveredNotifications() }
        guard owner != nil,goal.reminders,[.authorized,.provisional,.ephemeral].contains(status.authorizationStatus) else { return }
        let calendar=Calendar.current,now=Date()
        // Retain elapsed scheduling dates even after a banner was dismissed: changing the time
        // later that day must not produce a second reminder. No account data is stored here.
        let historyKey="roadwise.study.scheduledDates"
        let previous=(UserDefaults.standard.array(forKey:historyKey) as? [Double] ?? []).map { Date(timeIntervalSince1970:$0) }
        let elapsed=previous.filter { $0<=now && $0>now.addingTimeInterval(-14*86400) }
        let sentToday=elapsed.contains { calendar.isDate($0,inSameDayAs:now) }
        let schedule=ReminderPlanner.make(goal:goal,doneToday:done || sentToday,dueDates:dueDates,now:now,calendar:calendar)
        UserDefaults.standard.set((elapsed+schedule.map(\.date)).map(\.timeIntervalSince1970),forKey:historyKey)
        for item in schedule {
            guard current==revision else { return }
            let body:String
            switch item.kind {
            case .daily:body="Небольшой шаг по маршруту? Твой план на сегодня готов."
            case .review:body="Пора освежить знакомые ситуации. Повторение ждёт в твоём плане."
            case .exam:body="Экзамен приближается. Проверь слабые темы в своём темпе."
            }
            let content=UNMutableNotificationContent();content.title=AppBrand.name;content.body=AppBrand.display(TranslationCatalog.shared.render(body,language:language))
            if goal.sound { content.sound = .default }
            // No account name, email, mistakes or score on the lock screen.
            content.userInfo=["roadwiseDestination":"today","country":country]
            let id="roadwise.study.\(current).\(Int(item.date.timeIntervalSince1970))"
            let trigger=UNCalendarNotificationTrigger(dateMatching:calendar.dateComponents([.year,.month,.day,.hour,.minute],from:item.date),repeats:false)
            do { try await center.add(UNNotificationRequest(identifier:id,content:content,trigger:trigger)) }
            catch { center.removePendingNotificationRequests(withIdentifiers:[id]) }
            if current != revision { center.removePendingNotificationRequests(withIdentifiers:[id]);return }
        }
    }
}
struct StudySettingsView:View {
    @EnvironmentObject private var study:StudyModel
    @Environment(\.openURL) private var openURL
    @State private var busy=false
    private func binding<T>(_ key:WritableKeyPath<StudyGoal,T>)->Binding<T> { Binding(get:{study.goal[keyPath:key]},set:{ var value=study.goal;value[keyPath:key]=$0;study.save(value) }) }
    var body:some View {
        Form {
            Section(rwText("Моя цель")) {
                Text(rwText("Минут в день"))
                Picker(rwText("Минут в день"),selection:binding(\.minutes)) { ForEach([5,10,15,20],id:\.self) { Text("\($0)").tag($0) } }.pickerStyle(.segmented)
                Toggle(rwText("Дата экзамена известна"),isOn:Binding(get:{study.goal.examDate != nil},set:{ var value=study.goal;value.examDate=$0 ? Calendar.current.date(byAdding:.day,value:30,to:Date()) : nil;study.save(value) }))
                if study.goal.examDate != nil { DatePicker(rwText("Дата экзамена"),selection:Binding(get:{study.goal.examDate ?? Date()},set:{var value=study.goal;value.examDate=$0;study.save(value)}),in:Calendar.current.startOfDay(for:Date())...,displayedComponents:.date) }
                Text(rwText("План — ориентир по нагрузке, а не обещание сдачи экзамена.")).font(.footnote).foregroundStyle(.secondary)
            }
            Section(rwText("Напоминания")) {
                Toggle(rwText("Напоминать о занятиях"),isOn:Binding(get:{study.goal.reminders},set:{ enabled in busy=true;Task { await study.enableReminders(enabled);busy=false } })).disabled(busy || study.owner==nil)
                if study.owner==nil { Text(rwText("Войди, чтобы включить напоминания.")).font(.footnote) }
                if study.goal.reminders {
                    DatePicker(rwText("Время напоминания"),selection:Binding(get:{ Calendar.current.date(bySettingHour:study.goal.reminderHour,minute:study.goal.reminderMinute,second:0,of:Date()) ?? Date() },set:{ date in
                        let hour=Calendar.current.component(.hour,from:date)
                        guard (8..<22).contains(hour) else { study.message=rwText("Выбери время между 08:00 и 22:00");return }
                        var value=study.goal;value.reminderHour=hour;value.reminderMinute=Calendar.current.component(.minute,from:date);study.save(value);study.message=nil
                    }),displayedComponents:.hourAndMinute)
                    Toggle(rwText("Пора повторить"),isOn:binding(\.reviewReminders))
                    Toggle(rwText("Перед экзаменом"),isOn:binding(\.examReminders))
                    Toggle(rwText("Звук уведомлений"),isOn:binding(\.sound))
                }
                Text(rwText("Не больше одного сообщения в день. Тихие часы: 22:00–08:00.")).font(.footnote).foregroundStyle(.secondary)
                DisclosureGroup(rwText("Как работает расписание")) { Text(rwText("Расписание обновляется при открытии приложения на следующие 14 дней.")).font(.footnote) }
                if let message=study.message { Text(message).foregroundStyle(.secondary) }
                Button(rwText("Настройки уведомлений iPhone")) { if let url=URL(string:UIApplication.openNotificationSettingsURLString) { openURL(url) } }
            }
            Section(rwText("Как звучат напоминания")) {
                Text(rwText("Небольшой шаг по маршруту? Твой план на сегодня готов."))
                Text(rwText("Пора освежить знакомые ситуации. Повторение ждёт в твоём плане."))
                Text(rwText("Экзамен приближается. Проверь слабые темы в своём темпе."))
            }
        }.navigationTitle(rwText("Цель и напоминания"))
        .task {
            let status=await UNUserNotificationCenter.current().notificationSettings()
            if status.authorizationStatus == .denied { study.message=rwText("Уведомления выключены в настройках iPhone.") }
        }
    }
}

@MainActor final class StudyInbox:ObservableObject {
    static let shared=StudyInbox()
    @Published var pending=false
    @Published var country:String?
}
final class StudyAppDelegate:NSObject,UIApplicationDelegate,UNUserNotificationCenterDelegate {
    func application(_ application:UIApplication,didFinishLaunchingWithOptions options:[UIApplication.LaunchOptionsKey:Any]?=nil)->Bool { UNUserNotificationCenter.current().delegate=self;return true }
    func userNotificationCenter(_ center:UNUserNotificationCenter,didReceive response:UNNotificationResponse,withCompletionHandler completionHandler:@escaping()->Void) {
        if response.notification.request.content.userInfo["roadwiseDestination"] as? String == "today" { Task { @MainActor in let country=response.notification.request.content.userInfo["country"] as? String
            StudyInbox.shared.country=country.flatMap { LearningPreferences.countries.contains($0) ? $0 : nil };StudyInbox.shared.pending=true } }
        completionHandler()
    }
    func userNotificationCenter(_ center:UNUserNotificationCenter,willPresent notification:UNNotification,withCompletionHandler completionHandler:@escaping(UNNotificationPresentationOptions)->Void) { completionHandler([]) }
}
