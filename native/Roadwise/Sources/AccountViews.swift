import SwiftUI

struct AccountStatus:Decodable { let verified,emailDelivery:Bool }
struct AccountView:View {
    @EnvironmentObject private var auth:AuthModel
    @State private var status:AccountStatus?
    @State private var loading=true
    @State private var busy=false
    @State private var message:String?
    var body:some View { Form {
        Section(rwText("Электронная почта")) {
            Text(auth.user?.email ?? "")
            if loading { ProgressView(rwText("Проверяем статус почты")) }
            else if let status {
                Label(rwText(status.verified ? "Почта подтверждена" : "Почта не подтверждена"),systemImage:status.verified ? "checkmark.seal" : "envelope")
                if !status.emailDelivery { Text(rwText("Отправка писем пока недоступна. Это не мешает обучению.")).font(.footnote) }
                if !status.verified && status.emailDelivery {
                    Button(rwText("Отправить письмо подтверждения")) {
                        busy=true;Task { defer { busy=false };do {
                            let _: [String:Bool]=try await API.shared.request("v1/account/verify-request",method:"POST",body:Data("{}".utf8),token:auth.token())
                            message=rwText("Проверь почту и открой ссылку в Roadwise.")
                        } catch { message=auth.message(error) } }
                    }.disabled(busy)
                }
            } else { Text(rwText("Статус почты недоступен"));Button(rwText("Повторить")) { Task { await reload() } } }
        }
        Section { NavigationLink(rwText("Восстановление доступа")) { PasswordRecoveryView() } }
        Section { NavigationLink(rwText("Удаление аккаунта")) { DeleteAccountView() } }
        if let message { Section { Notice(text:message) } }
    }.navigationTitle(rwText("Управление аккаунтом")).task { await reload() } }
    private func reload() async { loading=true;defer { loading=false };do { status=try await API.shared.request("v1/account/status",token:auth.token());message=nil } catch { status=nil;message=auth.message(error) } }
}
private struct DeleteAccountView:View {
    @EnvironmentObject private var auth:AuthModel
    @EnvironmentObject private var learning:LearningModel
    @State private var password=""
    @State private var busy=false
    @State private var message:String?
    @State private var confirm=false
    var body:some View { Form {
        Section {
            Text(rwText("Удалятся аккаунт, сессии и облачная история. С этого iPhone удалим прогресс, черновики, настройки и записи автошколы этого аккаунта.")).font(.body)
            Text(rwText("Гостевые данные останутся. Удаление нельзя отменить.")).font(.footnote).foregroundStyle(.secondary)
        }
        Section(rwText("Подтверди паролем")) {
            SecureField(rwText("Текущий пароль"),text:$password).textContentType(.password).disabled(busy)
            Button(rwText("Удалить аккаунт"),role:.destructive) { confirm=true }.disabled(busy || password.isEmpty)
        }
        if busy { ProgressView() }
        if let message { Notice(text:message) }
    }.navigationTitle(rwText("Удаление аккаунта"))
    .confirmationDialog(rwText("Удалить аккаунт безвозвратно?"),isPresented:$confirm,titleVisibility:.visible) {
        Button(rwText("Удалить аккаунт"),role:.destructive) { Task { await remove() } }
        Button(rwText("Отмена"),role:.cancel) {}
    } }
    private func remove() async {
        guard !busy,let owner=auth.user?.id else { return };busy=true;defer { busy=false }
        do {
            let _: [String:Bool]=try await API.shared.request("v1/account/delete",method:"POST",body:JSONEncoder().encode(["password":password]),token:auth.token())
            guard auth.user?.id==owner else { return }
            var localFailure=false
            do { try learning.purgeAccountFiles() } catch { localFailure=true }
            PreferenceStore().remove(owner:owner);StudyGoalStore().remove(owner:owner)
            await auth.signOut();password=""
            // The account screen disappears on sign-out; keep failures visible on the entry screen.
            if localFailure { auth.error=rwText("Аккаунт удалён из облака, но часть локальных файлов удалить не удалось. Не передавай устройство другому человеку до очистки данных приложения.") }
        } catch { message=auth.message(error) }
    }
}
struct PasswordRecoveryView:View {
    var initialToken:String=""
    @EnvironmentObject private var auth:AuthModel
    @Environment(\.dismiss) private var dismiss
    @State private var email=""
    @State private var token=""
    @State private var password=""
    @State private var busy=false
    @State private var message:String?
    @State private var reset=false
    private var delivery:Bool { (Bundle.main.object(forInfoDictionaryKey:"RWEmailDeliveryEnabled") as? Bool)==true }
    var body:some View { Form {
        Section {
            Text(rwText("Восстановление пароля")).font(.title2.bold())
            Text(rwText(delivery ? "Ссылка действует 30 минут и используется один раз." : "В этой версии отправка писем ещё недоступна. Сброс по уже полученной ссылке работает.")).font(.subheadline)
        }
        if delivery && !reset { Section(rwText("Запросить письмо")) {
            TextField(rwText("Электронная почта"),text:$email).textContentType(.emailAddress).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
            Button(rwText("Отправить ссылку")) { run {
                let _: [String:Bool]=try await API.shared.request("v1/account/reset-request",method:"POST",body:JSONEncoder().encode(["email":email]))
                message=rwText("Если аккаунт существует, отправим письмо с инструкцией.")
            } }.disabled(busy || !email.contains("@"))
        } }
        if !reset && (!initialToken.isEmpty || delivery) { Section(rwText("Новый пароль")) {
            if initialToken.isEmpty { TextField(rwText("Код из письма"),text:$token).textContentType(.oneTimeCode).textInputAutocapitalization(.never).autocorrectionDisabled() }
            SecureField(rwText("Новый пароль"),text:$password).textContentType(.newPassword)
            Text(rwText("Не меньше 10 символов. Можно использовать парольную фразу.")).font(.footnote)
            Button(rwText("Сохранить пароль")) { run {
                let _: [String:Bool]=try await API.shared.request("v1/account/reset",method:"POST",body:JSONEncoder().encode(["token":token,"password":password]))
                await auth.signOut();password="";token="";reset=true;message=rwText("Пароль изменён. Войди с новым паролем и снова включи Face ID.")
            } }.disabled(busy || token.isEmpty || password.count<10)
        } }
        if let message { Section { Text(message) } }
        if reset { Button(rwText("Перейти ко входу")) { dismiss() } }
    }.disabled(busy).navigationTitle(rwText("Восстановление доступа"))
    .onAppear { if token.isEmpty { token=initialToken };if email.isEmpty { email=auth.user?.email ?? auth.remembered?.user.email ?? "" } } }
    private func run(_ action:@escaping @MainActor () async throws ->Void) { guard !busy else { return };busy=true;message=nil;Task { defer { busy=false };do { try await action() }catch { message=auth.message(error) } } }
}
struct IncomingAccountView:View {
    let action:AccountAction
    @EnvironmentObject private var auth:AuthModel
    @Environment(\.dismiss) private var dismiss
    @State private var message:String?
    @State private var busy=false
    @State private var verified=false
    var body:some View { NavigationStack {
        if action.kind=="reset" { PasswordRecoveryView(initialToken:action.token).toolbar { ToolbarItem(placement:.topBarTrailing) { Button(rwText("Закрыть")) { dismiss() } } } }
        else { Form {
            Text(rwText("Подтверждение электронной почты")).font(.title2)
            if let user=auth.user { Text(user.email) }
            if !verified { Button(rwText("Подтвердить почту")) { busy=true;Task { defer { busy=false };do { let _: [String:Bool]=try await API.shared.request("v1/account/verify",method:"POST",body:JSONEncoder().encode(["token":action.token]),token:auth.token());verified=true;message=rwText("Почта подтверждена") } catch { message=auth.message(error) } } }.disabled(busy || !auth.unlocked) }
            if let message { Text(message) }
            Button(rwText("Закрыть")) { dismiss() }
        } }
    } }
}
struct PrivacyView:View {
    var body:some View { List {
        Section(rwText("Тестовая версия")) { Text(rwText("Продажи выключены. Учебные функции доступны бесплатно.")) }
        Section(rwText("Данные аккаунта")) { Text(rwText("Храним имя, почту, защищённый хеш пароля и историю обучения в Cloudflare. Пароль не сохраняется в открытом виде. Биометрия обрабатывается iPhone; приложение получает только результат проверки.")) }
        Section(rwText("На этом iPhone")) { Text(rwText("Уроки, результаты, черновики и настройки хранятся на устройстве. Результаты аккаунта отправляются в облако при подключении. Гостевой прогресс хранится отдельно.")) }
        Section(rwText("Записи автошколы")) { Text(rwText("Заметки, календарь, самооценка навыков и избранное передаются в Cloudflare только по команде в разделе «Облачные записи». Не записывай пароли и документы.")) }
        Section(rwText("Уведомления")) { Text(rwText("Напоминания создаются на iPhone. Разрешение и расписание можно изменить в профиле и настройках iOS.")) }
        Section(rwText("Удаление")) { Text(rwText("Удаление аккаунта доступно в разделе «Управление аккаунтом». Удаление приложения уничтожает локальные черновики и несинхронизированные результаты.")) }
    }.navigationTitle(rwText("Конфиденциальность и условия")) }
}
