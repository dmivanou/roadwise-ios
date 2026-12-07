import Foundation
import CryptoKit

enum AppLanguage:String,Codable,CaseIterable,Identifiable,Sendable {
    case ru,de,pl,en,kk,uz,be
    static var systemDefault:AppLanguage {
        for identifier in Locale.preferredLanguages {
            if let code=Locale(identifier:identifier).language.languageCode?.identifier,let language=AppLanguage(rawValue:code) { return language }
        }
        return .ru
    }
    var id:String { rawValue }
    var nativeName:String { switch self {
    case .ru:return "Русский"
    case .de:return "Deutsch"
    case .pl:return "Polski"
    case .en:return "English"
    case .kk:return "Қазақша"
    case .uz:return "O‘zbekcha"
    case .be:return "Беларуская"
    } }
}
struct LearningPreferences:Codable,Equatable,Sendable {
    var language:AppLanguage = .ru
    var country:String = "DE"
    var completed:Bool = false
    static let countries:Set<String> = ["DE","BY","KZ","PL","GB","RU","UZ"]
    var valid:Bool { Self.countries.contains(country) }
}
struct PreferenceStore {
    let defaults:UserDefaults
    init(defaults:UserDefaults = .standard) { self.defaults=defaults }
    private func key(_ owner:String?)->String {
        let digest=SHA256.hash(data:Data((owner ?? "guest").utf8)).map { String(format:"%02x",$0) }.joined()
        return "roadwise.preferences.v1." + digest
    }
    func load(owner:String?)->LearningPreferences? {
        guard let data=defaults.data(forKey:key(owner)),let value=try? JSONDecoder().decode(LearningPreferences.self,from:data),value.valid else { return nil }
        return value
    }
    func remove(owner:String?) { defaults.removeObject(forKey:key(owner)) }
    @discardableResult func save(_ value:LearningPreferences,owner:String?)->Bool {
        guard value.valid,let data=try? JSONEncoder().encode(value) else { return false }
        defaults.set(data,forKey:key(owner));return true
    }
}
