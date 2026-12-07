import SwiftUI
import Network
import StoreKit

@MainActor final class ConnectionModel:ObservableObject {
    @Published private(set) var online=true
    private let monitor=NWPathMonitor()
    init(){ monitor.pathUpdateHandler={ [weak self] path in Task { @MainActor in self?.online=path.status == .satisfied } };monitor.start(queue:DispatchQueue(label:"roadwise.connectivity")) }
    deinit { monitor.cancel() }
}
@MainActor final class PlusModel:ObservableObject {
    @Published private(set) var products:[Product]=[]
    @Published private(set) var entitled=false
    @Published private(set) var busy=false
    @Published var message:String?
    let productIDs:Set<String>=["roadwise.plus.monthly","roadwise.plus.yearly"]
    let salesEnabled=(Bundle.main.object(forInfoDictionaryKey:"RWSubscriptionSalesEnabled") as? Bool) == true
    private var owner:UUID?
    private var updates:Task<Void,Never>?
    var accessible:Bool { !salesEnabled || entitled }
    init(){ updates=Task { [weak self] in
        for await verification in Transaction.updates {
            guard let self else { return }
            if case .verified(let transaction)=verification,self.productIDs.contains(transaction.productID) {
                await self.refresh();await transaction.finish()
            }
        }
    } }
    deinit { updates?.cancel() }
    func bind(_ account:Account?) async { owner=account.flatMap { UUID(uuidString:$0.id) };await refresh() }
    func refresh() async {
        var valid=false
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t)=result,productIDs.contains(t.productID),t.productType == .autoRenewable,t.revocationDate == nil,!t.isUpgraded,let expiry=t.expirationDate,expiry>Date(),let owner,t.appAccountToken==owner else { continue }
            valid=true
        }
        entitled=valid
        guard salesEnabled else { return }
        do { products=try await Product.products(for:productIDs).filter { $0.type == .autoRenewable }.sorted { $0.price<$1.price } }
        catch { message=rwText("Не удалось загрузить подписки. Попробуй позже.") }
    }
    func purchase(_ product:Product) async {
        guard salesEnabled,productIDs.contains(product.id),!busy,let owner else { return }
        busy=true;message=nil;defer { busy=false }
        do {
            switch try await product.purchase(options:[.appAccountToken(owner)]) {
            case .success(let verification):
                guard case .verified(let t)=verification,t.appAccountToken==owner else { message=rwText("Покупку не удалось подтвердить.");return }
                await refresh();await t.finish()
            case .pending:message=rwText("Покупка ожидает подтверждения. Доступ появится после одобрения.")
            case .userCancelled:break
            @unknown default:message=rwText("Покупку не удалось подтвердить.")
            }
        }catch { message=rwText("Не удалось выполнить покупку. Попробуй позже.") }
    }
    func restore() async {
        guard !busy,owner != nil else { return };busy=true;message=nil;defer { busy=false }
        do { try await AppStore.sync();await refresh();if !entitled { message=rwText("Активная подписка этого аккаунта не найдена.") } }
        catch { message=rwText("Не удалось восстановить покупки.") }
    }
}
struct AccountAction:Identifiable { let kind,token:String;var id:String {kind} }
@MainActor final class AccountServices:ObservableObject {
    @Published var incoming:AccountAction?
    func receive(_ url:URL) {
        guard url.scheme=="roadwise",url.host=="account",["/reset","/verify"].contains(url.path),let items=URLComponents(url:url,resolvingAgainstBaseURL:false)?.queryItems,items.filter({$0.name=="token"}).count==1,let token=items.first(where:{$0.name=="token"})?.value,token.range(of:"^[A-Za-z0-9_-]{43}$",options:.regularExpression) != nil else { return }
        incoming=AccountAction(kind:String(url.path.dropFirst()),token:token)
    }
}
