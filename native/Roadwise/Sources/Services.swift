import Foundation
import Security
import LocalAuthentication
import SwiftUI
import CryptoKit

struct ServiceError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}
struct HTTPFailure: Error { let status: Int; let message: String }
actor API {
    static let shared = API()
    let base = URL(string: "https://roadwise-api.roadwise-app.workers.dev")!
    func request<T: Decodable>(_ path: String, method: String = "GET", body: Data? = nil, token: String? = nil,query:[URLQueryItem]?=nil) async throws -> T {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-test-offline") { throw URLError(.notConnectedToInternet) }
        #endif
        var components=URLComponents(url:base.appendingPathComponent(path),resolvingAgainstBaseURL:false)!;components.queryItems=query
        var request = URLRequest(url: components.url!); request.timeoutInterval = 20
        request.httpMethod = method; request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw ServiceError(message: rwText("Сервер не ответил. Попробуй ещё раз.")) }
        guard (200..<300).contains(response.statusCode) else {
            let error = (try? JSONSerialization.jsonObject(with: data)) as? [String: String]
            throw HTTPFailure(status: response.statusCode, message: error?["error"] ?? rwText("Не удалось выполнить запрос."))
        }
        return try JSONDecoder().decode(T.self, from: data)
    }
    func auth(_ action: String, fields: [String: String]) async throws -> Session {
        try await request("v1/auth/\(action)", method: "POST", body: JSONEncoder().encode(fields))
    }
}

enum Vault {
    static let service = "roadwise.native.session.v1"
    static func query(_ key: String) -> [String: Any] { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key] }
    static func write(_ value: String, key: String, protected: Bool) throws {
        var q = query(key)
        q[kSecValueData as String] = Data(value.utf8)
        if protected {
            var error: Unmanaged<CFError>?
            guard let control = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly, .biometryCurrentSet, &error) else { throw ServiceError(message: rwText("Не удалось настроить защищённый вход.")) }
            q[kSecAttrAccessControl as String] = control
        } else { q[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly }
        // Alternate slots mean a failed write cannot destroy the last refresh token.
        delete(key)
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw ServiceError(message: rwText("Не удалось сохранить ключ входа.")) }
    }
    static func read(_ key: String, context: LAContext? = nil) throws -> String {
        var q = query(key); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        if let context { q[kSecUseAuthenticationContext as String] = context }
        var result: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data, let value = String(data: data, encoding: .utf8) else {
            throw ServiceError(message: status == errSecUserCanceled || status == errSecAuthFailed ? rwText("Проверка отменена. Можно попробовать ещё раз.") : rwText("Ключ входа недоступен. Войди с паролем."))
        }
        return value
    }
    static func delete(_ key: String) { SecItemDelete(query(key) as CFDictionary) }
    static func clear() { for p in ["plain", "bio"] { for i in 0...1 { delete("\(p).\(i)") } } }
}

@MainActor final class AuthModel: ObservableObject {
    @Published private(set) var user: Account?
    @Published private(set) var remembered: RememberedAccount?
    @Published private(set) var busy = false
    @Published var error: String?
    @Published var guest = false
    @Published private(set) var locked = false
    private var session: Session?
    private var offlineRefresh:String?
    @Published private(set) var offlineSession=false
    private var refreshJob: Task<Session, Error>?
    private var epoch = 0
    private let metadata = "roadwise.native.account"
    private let slotKey = "roadwise.native.slot"
    var biometric: Bool { remembered?.biometric == true }
    var unlocked: Bool { (user != nil && !locked) || guest }
    var biometricName: String { let c = LAContext(); _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil); return c.biometryType == .faceID ? "Face ID" : "Touch ID" }
    init() { if let data = UserDefaults.standard.data(forKey: metadata) { remembered = try? JSONDecoder().decode(RememberedAccount.self, from: data) } }
    private var activeKey: String { "\(biometric ? "bio" : "plain").\(UserDefaults.standard.integer(forKey: slotKey))" }
    private func persist(_ value: Session, bio: Bool) throws {
        let old = activeKey, next = 1 - UserDefaults.standard.integer(forKey: slotKey), key = "\(bio ? "bio" : "plain").\(next)"
        try Vault.write(value.refreshToken, key: key, protected: bio)
        let account = RememberedAccount(user: value.user, biometric: bio)
        UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: metadata)
        UserDefaults.standard.set(next, forKey: slotKey); remembered = account
        if old != key { Vault.delete(old) }
    }
    func beginGuest() { epoch+=1;session=nil;offlineRefresh=nil;user=nil;locked=false;offlineSession=false;guest=true }
    func restore() async { guard remembered != nil, !biometric else { return }; await unlock() }
    func signIn(register: Bool, name: String, email: String, password: String) async {
        guard !busy else { return }; busy = true; error = nil; let generation = epoch
        defer { busy = false }
        do {
            if let refreshJob { _ = try? await refreshJob.value }
            guard generation == epoch else { return }
            var fields = ["email": email.trimmingCharacters(in: .whitespacesAndNewlines), "password": password]
            if register { fields["name"] = name.trimmingCharacters(in: .whitespacesAndNewlines) }
            let value = try await API.shared.auth(register ? "register" : "login", fields: fields)
            try persist(value, bio: remembered?.user.id == value.user.id && biometric)
            guard generation == epoch else { return }
            session = value; offlineRefresh=nil;offlineSession=false; user = value.user; guest = false; locked = false
        } catch { self.error = message(error) }
    }
    func unlock() async {
        guard !busy, remembered != nil else { return }; busy = true; error = nil; let generation = epoch
        var unlockedRefresh:String?
        let offlineAccount=remembered?.user
        defer { busy = false }
        do {
            if let refreshJob { _ = try? await refreshJob.value }
            guard generation == epoch else { return }
            let key = activeKey, bio = biometric
            let token = try await Task.detached { () throws -> String in
                let context = LAContext(); context.localizedReason = rwText("Открыть Roadwise"); context.localizedCancelTitle = rwText("Отмена")
                #if targetEnvironment(simulator)
                if bio { guard try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: rwText("Открыть Roadwise")) else { throw ServiceError(message: rwText("Проверка не пройдена.")) } }
                #endif
                return try Vault.read(key, context: context)
            }.value
            guard generation == epoch else { return }
            unlockedRefresh=token
            let value = try await API.shared.auth("refresh", fields: ["refreshToken": token])
            // A refresh rotates server credentials: save it even if the app locked meanwhile.
            try persist(value, bio: bio)
            guard generation == epoch else { return }
            session = value; offlineRefresh=nil;offlineSession=false; user = value.user; guest = false; locked = false
        } catch {
            if error is URLError,let token=unlockedRefresh,let account=offlineAccount,generation==epoch {
                offlineRefresh=token;offlineSession=true;user=account;guest=false;locked=false;return
            }
            if let failure = error as? HTTPFailure, failure.status == 401 { clearLocal() }
            self.error = message(error)
        }
    }
    func token() async throws -> String {
        guard !locked, !busy else { throw ServiceError(message: rwText("Выполняется вход. Повтори синхронизацию через несколько секунд.")) }
        guard user != nil,let refreshToken=session?.refreshToken ?? offlineRefresh else { throw ServiceError(message: rwText("Войди в аккаунт, чтобы синхронизировать прогресс.")) }
        if let current=session,current.accessExpiresAt > Date().timeIntervalSince1970 * 1000 + 30000 { return current.accessToken }
        let generation = epoch
        let job: Task<Session, Error>
        if let existing = refreshJob { job = existing }
        else {
            job = Task { @MainActor in
                defer { self.refreshJob = nil }
                do {
                    let value = try await API.shared.auth("refresh", fields: ["refreshToken": refreshToken])
                    try self.persist(value, bio: self.biometric)
                    guard generation == self.epoch else {
                        if !self.biometric, self.user?.id == value.user.id { self.session = value }
                        throw CancellationError()
                    }
                    self.session = value;self.offlineRefresh=nil;self.offlineSession=false
                    return value
                } catch {
                    if let failure = error as? HTTPFailure, failure.status == 401 { self.clearLocal(); self.error = rwText("Сессия истекла. Войди снова.") }
                    throw error
                }
            }
            refreshJob = job
        }
        let value = try await job.value
        guard generation == epoch else { throw CancellationError() }
        return value.accessToken
    }
    func setBiometric(_ enabled: Bool) async {
        guard !busy, session != nil, enabled != biometric else { return }
        busy = true; error = nil; let generation = epoch
        defer { busy = false }
        do {
            if let refreshJob { _ = try await refreshJob.value }
            guard let current = session, generation == epoch else { return }
            let context = LAContext()
            guard context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) else { throw ServiceError(message: rwText("Сначала настрой Face ID или Touch ID в настройках iPhone.")) }
            guard try await context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: enabled ? rwText("Включить быстрый вход в Roadwise") : rwText("Отключить быстрый вход")) else { return }
            guard generation == epoch else { return }
            try persist(current, bio: enabled)
        } catch { self.error = message(error) }
    }
    func lock() { epoch += 1; session = nil;offlineRefresh=nil;offlineSession=false; locked = true }
    func background() { if biometric && !guest { lock() } else { epoch += 1 } }
    private func clearLocal() { lock(); user = nil; guest = false; locked = false; remembered = nil; Vault.clear(); UserDefaults.standard.removeObject(forKey: metadata); UserDefaults.standard.removeObject(forKey: slotKey) }
    func signOut() async {
        guard !busy else { return }
        // Finish any rotation before clearing the vault so it cannot restore a signed-out account.
        busy = true
        if let refreshJob { _ = try? await refreshJob.value }
        let token = session?.accessToken
        clearLocal(); busy = false
        if let token { let _: [String: Bool]? = try? await API.shared.request("v1/auth/logout", method: "POST", body: Data("{}".utf8), token: token) }
    }
    func message(_ error: Error) -> String {
        if let e = error as? HTTPFailure { return rwText(e.message) }
        if error is URLError { return rwText("Нет связи с сервером. Проверь интернет и попробуй снова.") }
        if error is CancellationError { return rwText("Действие отменено.") }
        return error.localizedDescription
    }
}

@MainActor final class LearningModel: ObservableObject {
    let library: Library
    @Published private(set) var sources: [RuleSource]
    @Published private(set) var progress = StoredProgress()
    @Published private(set) var ready = false
    @Published private(set) var syncing = false
    @Published var error: String?
    @Published var sourceNotice: String?
    private var owner = "guest"
    @Published private(set) var bankPending=0
    @Published private(set) var draftRevision=0
    /// Ephemeral local saves only. Loading or merging history never emits achievement motion.
    @Published private(set) var localRouteRevisions: [String: Int] = [:]
    var accountKey:String { owner }
    private var generation = 0
    private var lastRefresh = Date.distantPast
    private let directory: URL
    @Published private(set) var bankResults: [BankResult] = []
    @Published private(set) var bankError: String?
    @Published private(set) var understandingResponses:[UnderstandingResponse]=[]
    @Published private(set) var understandingError:String?
    private var understandingStore:UnderstandingStore { .init(directory:directory) }
    func understandingDraft(country:String,concept:String)->UnderstandingDraft? {
        guard let course=library.understanding[country] else { return nil }
        return understandingStore.archive(owner:owner,country:country).values().first{$0.conceptID==concept && $0.valid(owner:owner,course:course)}
    }
    func saveUnderstandingDraft(_ draft:UnderstandingDraft)throws {
        guard ready,let course=library.understanding[draft.country],draft.valid(owner:owner,course:course) else { throw ServiceError(message:rwText("Занятие изменилось. Начни его заново.")) }
        try understandingStore.archive(owner:owner,country:draft.country).save(draft,context:draft.conceptID,retainingPreviousWhen:{!$0.valid(owner:self.owner,course:course)})
        draftRevision+=1
    }
    func saveUnderstanding(_ response:UnderstandingResponse)throws {
        guard ready,understandingError==nil,response.owner==owner,let course=library.understanding[response.country] else { throw ServiceError(message:rwText("История пока недоступна. Повтори загрузку прогресса.")) }
        let isNew = !understandingResponses.contains { $0.id == response.id }
        understandingResponses=try understandingStore.append(response,course:course)
        if isNew { localRouteRevisions[response.country, default: 0] += 1 }
    }
    func clearUnderstandingDraft(country:String,id:String)throws {
        try understandingStore.archive(owner:owner,country:country).remove{$0.id==id};draftRevision+=1
    }
    func bankMistakes(country:String) -> [BankQuestion] { BankProgress.mistakes(bankResults,questions:library.questions(country:country)) }
    private var bankFile: URL { directory.appendingPathComponent("bank-\(SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()).json") }
    func saveBank(id: String, answers: [BankResponse], original: Bool, lessonID: String? = nil,mode:String?=nil,totalQuestions:Int?=nil,duration:Double?=nil) throws {
        guard ready, bankError == nil else { throw ServiceError(message: rwText("История пока недоступна. Повтори загрузку прогресса.")) }
        guard !bankResults.contains(where: { $0.id == id }) else { return }
        let result = BankResult(id:id,completedAt:Date().timeIntervalSince1970 * 1000,original:original,answers:answers,lessonID:lessonID,mode:mode,totalQuestions:totalQuestions,duration:duration)
        guard result.valid(questions:library.allBankQuestions) else { throw ServiceError(message:rwText("Каталог изменился. Начни новую тренировку.")) }
        if let lessonID {
            guard let lesson = library.authored.values.flatMap(\.lessons).first(where:{ $0.id == lessonID }), Set(lesson.questionIDs) == Set(answers.map(\.questionID)) else { throw ServiceError(message:rwText("Занятие изменилось. Начни его заново.")) }
        }
        guard bankResults.count < 1000 else { throw ServiceError(message:rwText("Достигнут лимит истории тренировок.")) }
        let next = bankResults + [result]
        try JSONEncoder().encode(next).write(to:bankFile,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        bankResults = next
        for country in Set(library.allBankQuestions.filter { question in answers.contains { $0.questionID == question.id } }.compactMap(\.country)) { localRouteRevisions[country, default: 0] += 1 }
        if owner != "guest" { bankPending += 1 }
    }
    var pendingCount:Int { progress.pending.count + bankPending }
    var summary: ProgressSummary { ProgressSummary(events: progress.events) }
    init(library: Library) {
        self.library = library; sources = library.sources.map { var s = $0; s.stale = true; return s }
        directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("RoadwiseNative", isDirectory: true)
        do { try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true) } catch { self.error = rwText("Не удалось открыть хранилище прогресса.") }
        let cache = directory.appendingPathComponent("sources.json")
        if let data = try? Data(contentsOf: cache), let values = try? JSONDecoder().decode([RuleSource].self, from: data), values.count == 4, Set(values.map(\.country)).count == 4, values.allSatisfy(\.valid) { sources = values.map { var s = $0; s.stale = true; return s } }
    }
    func allowed(_ ids: [String]) -> Bool { sources.first { $0.country == "DE" }?.matches(ids, reviewed: library.reviewed) == true }
    private var file: URL { directory.appendingPathComponent("progress-\(SHA256.hash(data: Data(owner.utf8)).map { String(format: "%02x", $0) }.joined()).json") }
    private func validate(_ value: StoredProgress) -> Bool { value.events.count <= 2000 && Set(value.events.map(\.id)).count == value.events.count && value.events.allSatisfy { Learning.valid($0, curriculum: library.curriculum, now: 9_007_199_254_000_000) } && value.pending.allSatisfy { id in value.events.contains { $0.id == id } } }
    func load(user: Account?) {
        localRouteRevisions = [:]
        generation += 1; owner = user?.id ?? "guest"; ready = false; error = nil; progress = StoredProgress(); bankResults = []; bankError = nil;bankPending=0
        understandingResponses=[];understandingError=nil
        do { understandingResponses=try understandingStore.load(owner:owner) } catch { understandingError=rwText("Не удалось прочитать историю понимания. Файл сохранён; повтори загрузку.") }
        do {
            if FileManager.default.fileExists(atPath:bankFile.path) {
                let values = try JSONDecoder().decode([BankResult].self,from:Data(contentsOf:bankFile))
                guard values.count <= 1000, Set(values.map(\.id)).count == values.count, values.allSatisfy({ $0.valid(questions:library.allBankQuestions) }) else { throw CocoaError(.fileReadCorruptFile) }
                bankResults = values;bankPending=user == nil ? 0 : values.count
            }
        } catch { bankError = rwText("Не удалось прочитать историю банка. Исходный файл сохранён; повтори загрузку.") }
        do {
            if FileManager.default.fileExists(atPath: file.path) { progress = try JSONDecoder().decode(StoredProgress.self, from: Data(contentsOf: file)) }
            else if let data = try legacyProgress(key: "roadwise.learning.v1.\(owner)") { progress = try JSONDecoder().decode(StoredProgress.self, from: data) }
            guard validate(progress) else { throw CocoaError(.fileReadCorruptFile) }
            try save(progress); ready = true
        } catch { self.error = rwText("Не удалось прочитать прогресс. Данные сохранены без изменений; повтори загрузку.") }
    }
    private func legacyProgress(key: String) throws -> Data? {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = support.appendingPathComponent(Bundle.main.bundleIdentifier ?? "com.anonymous.roadwise-app").appendingPathComponent("RCTAsyncLocalStorage_V1")
        let manifestFile = dir.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestFile.path) else { return nil }
        let data = try Data(contentsOf: manifestFile)
        guard let manifest = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw CocoaError(.fileReadCorruptFile) }
        guard let value = manifest[key] else { return nil }
        if let string = value as? String { return Data(string.utf8) }
        let name = Insecure.MD5.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return try Data(contentsOf: dir.appendingPathComponent(name))
    }
    private func save(_ value: StoredProgress) throws { try JSONEncoder().encode(value).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    func complete(kind: String, lesson: String?, answers: [Outcome],id:String=UUID().uuidString) throws {
        guard !progress.events.contains(where:{$0.id==id}) else { return }
        guard ready, progress.events.count < 1000 else { throw ServiceError(message: rwText("Прогресс пока недоступен или достигнут лимит истории. Повтори синхронизацию.")) }
        let e = LearningEvent(id: id, kind: kind, lessonId: lesson, version: library.curriculum.version, completedAt: floor(Date().timeIntervalSince1970 * 1000), day: Learning.day(), answers: answers)
        guard Learning.valid(e, curriculum: library.curriculum), allowed(answers.flatMap { a in library.curriculum.exercises.first { $0.id == a.id }?.sourceIds ?? [] }) else { throw ServiceError(message: rwText("Правила изменились. Этот материал ожидает проверки.")) }
        var next = progress; next.events.append(e); if owner != "guest" { next.pending.append(e.id) }
        try save(next); progress = next
    }
    func sync(auth: AuthModel) async {
        guard ready, owner != "guest", auth.user?.id == owner, !auth.locked, !syncing else { return }
        syncing = true; let version = generation; defer { syncing = false }
        do {
            let remote: ProgressEnvelope = try await API.shared.request("v1/learning/progress", token: auth.token())
            guard version == generation else { return }
            guard remote.events.count <= 1000, remote.events.allSatisfy({ Learning.valid($0, curriculum: library.curriculum, now: 9_007_199_254_000_000) }) else { throw ServiceError(message: rwText("Сервер вернул несовместимый прогресс.")) }
            var next = progress; next.events = Learning.merge(remote.events, next.events); next.pending.removeAll { id in remote.events.contains { $0.id == id } }
            guard validate(next) else { throw ServiceError(message: rwText("История слишком большая для синхронизации.")) }
            try save(next); progress = next
            while !progress.pending.isEmpty {
                let ids = Array(progress.pending.prefix(5)), batch = progress.events.filter { ids.contains($0.id) }
                let result: ProgressEnvelope = try await API.shared.request("v1/learning/progress", method: "POST", body: JSONEncoder().encode(ProgressEnvelope(events: batch)), token: auth.token())
                guard version == generation else { return }
                guard result.events.allSatisfy({ Learning.valid($0, curriculum: library.curriculum, now: 9_007_199_254_000_000) }), ids.allSatisfy({ id in result.events.contains { $0.id == id } }) else { throw ServiceError(message: rwText("Сервер не подтвердил сохранение. Повторим позже.")) }
                next = progress; next.events = Learning.merge(result.events, next.events); next.pending.removeAll { ids.contains($0) }
                guard validate(next) else { throw ServiceError(message: rwText("Не удалось объединить историю.")) }
                try save(next); progress = next
            }
            try await syncBanks(auth:auth,version:version)
            if version==generation { error = nil }
        } catch { if version == generation { self.error = auth.message(error) } }
    }
    private func syncBanks(auth:AuthModel,version:Int) async throws {
        guard bankError==nil else { throw ServiceError(message:bankError!) }
        var cursor:String?=nil,remoteResults:[BankResult]=[],seenCursors=Set<String>()
        repeat {
            let page:BankEnvelope=try await API.shared.request("v1/learning/banks",token:auth.token(),query:cursor.map { [.init(name:"after",value:$0)] })
            guard version==generation else { return }
            guard page.results.count<=100 else { throw ServiceError(message:rwText("Сервер вернул несовместимый прогресс.")) }
            remoteResults += page.results
            guard remoteResults.count<=1000 else { throw ServiceError(message:rwText("История слишком большая для синхронизации.")) }
            cursor=page.next
            if let cursor { guard seenCursors.insert(cursor).inserted else { throw ServiceError(message:rwText("Сервер вернул несовместимый прогресс.")) } }
        } while cursor != nil
        let remote=BankEnvelope(results:remoteResults)
        try acceptBanks(remote)
        var acknowledged=Set(remote.results.map(\.id))
        bankPending=bankResults.filter { !acknowledged.contains($0.id) }.count
        while let result=bankResults.first(where:{ !acknowledged.contains($0.id) }) {
            let response:BankEnvelope=try await API.shared.request("v1/learning/banks",method:"POST",body:JSONEncoder().encode(BankEnvelope(results:[result])),token:auth.token())
            guard version==generation else { return }
            guard response.results.contains(where:{ $0.id==result.id }) else { throw ServiceError(message:rwText("Сервер не подтвердил сохранение. Повторим позже.")) }
            try acceptBanks(response)
            acknowledged.formUnion(response.results.map(\.id));bankPending=bankResults.filter { !acknowledged.contains($0.id) }.count
        }
    }
    private func acceptBanks(_ remote:BankEnvelope) throws {
        guard remote.results.count<=1000,Set(remote.results.map(\.id)).count==remote.results.count,remote.results.allSatisfy({ $0.valid(questions:library.allBankQuestions) }) else { throw ServiceError(message:rwText("Сервер вернул несовместимый прогресс.")) }
        let merged=try BankMerge.merge(bankResults,remote.results)
        guard merged.count<=1000 else { throw ServiceError(message:rwText("История слишком большая для синхронизации.")) }
        try JSONEncoder().encode(merged).write(to:bankFile,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        bankResults=merged
    }
    private var roadDraftFile:URL { directory.appendingPathComponent("road-draft-"+SHA256.hash(data:Data(owner.utf8)).map { String(format:"%02x",$0) }.joined()+".json") }
    private var roadArchive:DraftArchive<RoadLessonDraft> { .init(directory:directory,prefix:roadDraftFile.deletingPathExtension().lastPathComponent,legacy:roadDraftFile) }
    func roadDrafts()->[RoadLessonDraft] {
        var seen=Set<String>()
        return roadArchive.values().filter { draft in seen.insert(draft.id).inserted && draft.valid(owner:owner,curriculum:library.curriculum) && !progress.events.contains(where:{$0.id==draft.id}) }
    }
    func roadDraft(exerciseIDs:[String]?=nil,kind:String?=nil,lesson:String?=nil)->RoadLessonDraft? {
        roadArchive.values().first { draft in draft.valid(owner:owner,curriculum:library.curriculum) && !progress.events.contains(where:{$0.id==draft.id}) && (exerciseIDs==nil || draft.exerciseIDs==exerciseIDs) && (kind==nil || (draft.kind==kind && draft.lesson==lesson)) }
    }
    func saveRoadDraft(_ draft:RoadLessonDraft) throws {
        guard ready,draft.valid(owner:owner,curriculum:library.curriculum) else { throw ServiceError(message:rwText("Занятие изменилось. Начни его заново.")) }
        let context=[draft.kind,draft.lesson ?? "",draft.exerciseIDs.joined(separator:",")].joined(separator:"|")
        try roadArchive.save(draft,context:context,retainingPreviousWhen: { !$0.valid(owner:self.owner,curriculum:self.library.curriculum) })
        if let data=try? Data(contentsOf:roadDraftFile),let legacy=try? JSONDecoder().decode(RoadLessonDraft.self,from:data),legacy.valid(owner:owner,curriculum:library.curriculum),legacy.kind==draft.kind,legacy.lesson==draft.lesson,legacy.exerciseIDs==draft.exerciseIDs { try FileManager.default.removeItem(at:roadDraftFile) }
        draftRevision += 1
    }
    func clearRoadDraft(id:String) throws { try roadArchive.remove { $0.id==id };draftRevision += 1 }
    private func studyFile(country:String)->URL { directory.appendingPathComponent("study-"+SHA256.hash(data:Data(owner.utf8)).map { String(format:"%02x",$0) }.joined()+"-"+country+".json") }
    private func studyArchive(country:String)->DraftArchive<StudySessionDraft> { let file=studyFile(country:country);return .init(directory:directory,prefix:file.deletingPathExtension().lastPathComponent,legacy:file) }
    func theoryRevision(_ lesson:AuthoredLesson)->String { SHA256.hash(data:Data(lesson.theory.joined(separator:"\n").utf8)).map { String(format:"%02x",$0) }.joined() }
    func studyDrafts(country:String)->[StudySessionDraft] {
        var seen=Set<String>()
        return studyArchive(country:country).values().filter { draft in
            guard seen.insert(draft.id).inserted,draft.country==country,draft.valid(owner:owner,questions:library.allBankQuestions),!bankResults.contains(where:{$0.id==draft.id}) else { return false }
            if let id=draft.lessonID {
                guard let lesson=library.authoredBank(country:country)?.lessons.first(where:{$0.id==id}),lesson.questionIDs==draft.questionIDs else { return false }
                if let page=draft.theoryPage { guard lesson.theory.indices.contains(page),draft.theoryRevision==theoryRevision(lesson) else { return false } }
            }
            return true
        }
    }
    func studyDraft(country:String,questionIDs:[String]?=nil,lessonID:String?=nil,mode:String?=nil)->StudySessionDraft? {
        guard ready else { return nil }
        return studyDrafts(country:country).first { questionIDs==nil || ($0.questionIDs==questionIDs && $0.lessonID==lessonID && $0.mode==mode) }
    }
    var incompatibleDraftNotice:String? {
        // Files stay in place for support/recovery; do not silently erase a version mismatch.
        let corrupt=roadArchive.files().count>roadArchive.values().count || LearningPreferences.countries.contains { studyArchive(country:$0).files().count>studyArchive(country:$0).values().count || examArchive(country:$0).files().count>examArchive(country:$0).values().count || understandingStore.archive(owner:owner,country:$0).files().count>understandingStore.archive(owner:owner,country:$0).values().count }
        if corrupt { return rwText("Не удалось прочитать один из черновиков. Файл сохранён; другие занятия доступны. Не переустанавливай приложение до восстановления нужных данных.") }
        let hasInvalid=roadArchive.values().contains { !$0.valid(owner:owner,curriculum:library.curriculum) } || LearningPreferences.countries.contains { country in
            studyArchive(country:country).values().contains { d in !d.valid(owner:owner,questions:library.allBankQuestions) || (d.theoryPage != nil && library.authoredBank(country:country)?.lessons.first(where:{$0.id==d.lessonID}).map { theoryRevision($0) != d.theoryRevision } == true) } || examArchive(country:country).values().contains { !$0.valid(questions:library.allBankQuestions) } || understandingStore.archive(owner:owner,country:country).values().contains { d in library.understanding[country].map { !d.valid(owner:owner,course:$0) } ?? true }
        }
        return hasInvalid ? rwText("Есть черновик прежней версии материалов. Он сохранён на iPhone; для актуальных вопросов начни новую попытку.") : nil
    }
    func saveStudyDraft(_ draft:StudySessionDraft) throws {
        guard ready,draft.valid(owner:owner,questions:library.allBankQuestions) else { throw ServiceError(message:rwText("Каталог изменился. Начни новую тренировку.")) }
        let context=[draft.lessonID ?? "",draft.mode ?? "",draft.questionIDs.joined(separator:","),draft.fingerprints.joined(separator:",")].joined(separator:"|")
        try studyArchive(country:draft.country).save(draft,context:context,retainingPreviousWhen: { old in
            !old.valid(owner:self.owner,questions:self.library.allBankQuestions) || (old.theoryPage != nil && self.library.authoredBank(country:old.country)?.lessons.first(where:{$0.id==old.lessonID}).map { self.theoryRevision($0) != old.theoryRevision } == true)
        })
        let legacyFile=studyFile(country:draft.country)
        if let data=try? Data(contentsOf:legacyFile),let legacy=try? JSONDecoder().decode(StudySessionDraft.self,from:data),legacy.valid(owner:owner,questions:library.allBankQuestions),legacy.fingerprints==draft.fingerprints,legacy.theoryRevision==draft.theoryRevision,legacy.questionIDs==draft.questionIDs,legacy.lessonID==draft.lessonID,legacy.mode==draft.mode { try FileManager.default.removeItem(at:legacyFile) }
        draftRevision += 1
    }
    func clearStudyDraft(country:String,id:String) throws { try studyArchive(country:country).remove { $0.id==id };draftRevision += 1 }
    private func examFile(country:String)->URL { directory.appendingPathComponent("exam-"+SHA256.hash(data:Data(owner.utf8)).map { String(format:"%02x",$0) }.joined()+"-"+country+".json") }
    private func examArchive(country:String)->DraftArchive<TimedAttempt> { let file=examFile(country:country);return .init(directory:directory,prefix:file.deletingPathExtension().lastPathComponent,legacy:file) }
    func examDraft(country:String)->TimedAttempt? {
        guard let data=try? Data(contentsOf:examFile(country:country)),let draft=try? JSONDecoder().decode(TimedAttempt.self,from:data),draft.country==country,draft.ownerID==owner,draft.valid(questions:library.allBankQuestions),!bankResults.contains(where:{$0.id==draft.id}) else { return nil };return draft
    }
    func saveExamDraft(_ draft:TimedAttempt) throws {
        guard ready,draft.ownerID==owner,draft.valid(questions:library.allBankQuestions) else { throw ServiceError(message:rwText("Каталог изменился. Начни новую тренировку.")) }
        let file=examFile(country:draft.country)
        if let previous=try? Data(contentsOf:file) {
            let old=try? JSONDecoder().decode(TimedAttempt.self,from:previous)
            if old==nil || old?.valid(questions:library.allBankQuestions)==false {
                guard examArchive(country:draft.country).files().count<64 else { throw ServiceError(message:rwText("Достигнут лимит черновиков. Заверши одну из сохранённых тренировок, чтобы начать новую.")) }
                let backup=directory.appendingPathComponent(file.deletingPathExtension().lastPathComponent+"-retired-"+UUID().uuidString+".json")
                try previous.write(to:backup,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
            }
        }
        try JSONEncoder().encode(draft).write(to:examFile(country:draft.country),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
    }
    func clearExamDraft(country:String) throws { let path=examFile(country:country);if FileManager.default.fileExists(atPath:path.path) { try FileManager.default.removeItem(at:path) } }
    func purgeAccountFiles() throws {
        guard owner != "guest" else { return }
        try DrivingNotebookStore().remove(owner:owner)
        for path in [file,bankFile,understandingStore.file(owner:owner)]+roadArchive.files()+LearningPreferences.countries.flatMap({examArchive(country:$0).files()+studyArchive(country:$0).files()+understandingStore.archive(owner:owner,country:$0).files()}) where FileManager.default.fileExists(atPath:path.path) { try FileManager.default.removeItem(at:path) }
        bankResults=[];understandingResponses=[];understandingError=nil;progress=StoredProgress();bankPending=0
    }
    func refreshSources(force: Bool = false) async {
        guard force || Date().timeIntervalSince(lastRefresh) > 300 else { return }; lastRefresh = Date()
        var failures = 0
        for country in ["DE", "KZ", "PL", "GB"] {
            do {
                let source: RuleSource = try await API.shared.request("v1/sources/\(country)")
                guard source.country == country, source.valid else { throw CocoaError(.fileReadCorruptFile) }
                if let i = sources.firstIndex(where: { $0.country == country }) { sources[i] = source }
            } catch { failures += 1; if let i = sources.firstIndex(where: { $0.country == country }) { sources[i].stale = true } }
        }
        sourceNotice = failures > 0 ? rwText("Некоторые источники недоступны. Показана сохранённая версия.") : nil
        do { try JSONEncoder().encode(sources).write(to: directory.appendingPathComponent("sources.json"), options: .atomic) } catch { sourceNotice = rwText("Источники обновлены, но не удалось сохранить копию для офлайн-доступа.") }
    }
}
