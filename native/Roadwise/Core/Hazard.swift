import Foundation
struct HazardScenario:Codable,Identifiable {
    enum Kind:String,Codable { case braking,pedestrian,fog }
    let country:String
    let kind:Kind
    let questionID,fingerprint:String
    var id:String { questionID }
    var title:String { switch kind { case .braking:"Поток замедляется";case .pedestrian:"Кто-то у дороги";case .fog:"Обзор меняется" } }
    var observation:String { switch kind { case .braking:"У машины впереди загорелись стоп-сигналы. Обрати внимание на изменение дистанции.";case .pedestrian:"Пешеход приблизился к краю дороги. Его дальнейшее движение требует внимания.";case .fog:"Туман закрывает дорогу впереди. Прежний обзор больше недоступен." } }
    func question(in bank:[BankQuestion])->BankQuestion? { bank.first { $0.id==questionID && $0.fingerprint==fingerprint && $0.country==country } }
}
