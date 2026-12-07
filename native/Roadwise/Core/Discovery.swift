import Foundation
import CryptoKit

struct DrivingNote:Codable,Identifiable,Equatable {
    var id=UUID()
    var date=Date()
    var minutes=45
    var text=""
    var question=""
    var answered=false
    var appointmentID:UUID?=nil
    var valid:Bool { (5...240).contains(minutes) && text.count<=4000 && question.count<=1000 && date.timeIntervalSince1970.isFinite }
}
struct DrivingAppointment:Codable,Identifiable,Equatable {
    var id=UUID()
    var date=Date().addingTimeInterval(86400)
    var minutes=60
    var location=""
    var focus=""
    var completed=false
    var valid:Bool { date.timeIntervalSince1970.isFinite && (5...240).contains(minutes) && location.count<=300 && focus.count<=1000 }
}
struct DrivingNotebook:Codable,Equatable {
    var notes:[DrivingNote]=[]
    var skills:[String:Int]=[:]
    var favorites:Set<String>=[]
    var appointments:[DrivingAppointment]=[]
    init() {}
    enum CodingKeys:String,CodingKey { case notes,skills,favorites,appointments }
    init(from decoder:Decoder)throws {
        let c=try decoder.container(keyedBy:CodingKeys.self)
        notes=try c.decodeIfPresent([DrivingNote].self,forKey:.notes) ?? []
        skills=try c.decodeIfPresent([String:Int].self,forKey:.skills) ?? [:]
        favorites=try c.decodeIfPresent(Set<String>.self,forKey:.favorites) ?? []
        appointments=try c.decodeIfPresent([DrivingAppointment].self,forKey:.appointments) ?? []
    }
    static let skillNames=["Подготовка к поездке","Наблюдение и зеркала","Повороты и перекрёстки","Перестроение","Парковка","Движение задним ходом"]
    var valid:Bool { appointments.count<=500 && appointments.allSatisfy(\.valid) && Set(appointments.map(\.id)).count==appointments.count && favorites.count<=500 && favorites.allSatisfy { $0.count<=120 } && notes.count<=1000 && Set(notes.map(\.id)).count==notes.count && notes.allSatisfy(\.valid) && skills.allSatisfy { Self.skillNames.contains($0.key) && (0...2).contains($0.value) } }
}
struct DrivingNotebookStore {
    let directory:URL
    init(directory:URL?=nil) { self.directory=directory ?? FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("RoadwiseNative") }
    func file(owner:String,country:String)->URL {
        let key=SHA256.hash(data:Data((owner+"|"+country).utf8)).map { String(format:"%02x",$0) }.joined()
        return directory.appendingPathComponent("notebook-"+key+".json")
    }
    func load(owner:String,country:String)throws->DrivingNotebook {
        let url=file(owner:owner,country:country)
        guard FileManager.default.fileExists(atPath:url.path) else { return DrivingNotebook() }
        let value=try JSONDecoder().decode(DrivingNotebook.self,from:Data(contentsOf:url))
        guard value.valid else { throw CocoaError(.fileReadCorruptFile) };return value
    }
    func save(_ value:DrivingNotebook,owner:String,country:String)throws {
        guard value.valid,LearningPreferences.countries.contains(country) else { throw CocoaError(.fileWriteInvalidFileName) }
        try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:true)
        #if os(iOS)
        try JSONEncoder().encode(value).write(to:file(owner:owner,country:country),options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(value).write(to:file(owner:owner,country:country),options:.atomic)
        #endif
    }
    func remove(owner:String)throws { for country in LearningPreferences.countries { let url=file(owner:owner,country:country);if FileManager.default.fileExists(atPath:url.path) { try FileManager.default.removeItem(at:url) } } }
}

struct AtlasSign:Identifiable {
    let kind:LearningDiagram.Sign
    let country,code,title,source:String
    var id:String { country+"-"+kind.rawValue }
    static func entries(country:String,source:String)->[Self] {
        guard LearningPreferences.countries.contains(country) else { return [] }
        let kinds:[LearningDiagram.Sign]=country == "GB" ? [.stop,.yield,.noEntry] : [.stop,.yield,.noEntry,.noStopping,.noParking,.priority]
        let codes:[String]=switch country {
        case "DE":["206","205","267","283","286","306"]
        case "PL":["B-20","A-7","B-2","B-36","B-35","D-1"]
        case "GB":["STOP","GIVE WAY","NO ENTRY"]
        default:["2.5","2.4","3.1","3.27","3.28","2.1"]
        }
        let names=["Движение без остановки запрещено","Уступите дорогу","Въезд запрещён","Остановка запрещена","Стоянка запрещена","Главная дорога"]
        return kinds.enumerated().map { i,k in .init(kind:k,country:country,code:codes[i],title:names[i],source:country == "GB" ? "https://www.gov.uk/guidance/the-highway-code/traffic-signs" : country == "PL" ? "https://www.gov.pl/web/infrastruktura/znaki-i-sygnaly-drogowe" : country == "DE" ? (k == .priority ? "https://www.gesetze-im-internet.de/stvo_2013/anlage_3.html" : "https://www.gesetze-im-internet.de/stvo_2013/anlage_2.html") : source) }
    }
}
struct JourneyStop:Identifiable {
    let city,landmark:String
    let index:Int
    var id:Int { index }
    static func stops(country:String)->[Self] {
        let places:[[String]]=switch country {
        case "DE":[["Berlin","Brandenburger Tor"],["Dresden","Frauenkirche"],["München","Marienplatz"],["Köln","Kölner Dom"],["Hamburg","Elbphilharmonie"]]
        case "BY":[["Мінск","Нацыянальная бібліятэка"],["Мір","Мірскі замак"],["Нясвіж","Нясвіжскі замак"],["Гродна","Стары замак"],["Брэст","Брэсцкая крэпасць"]]
        case "KZ":[["Астана","Бәйтерек"],["Алматы","Көктөбе"],["Түркістан","Қожа Ахмет Ясауи"],["Шымкент","Цитадель"],["Ақтау","Бозжыра"]]
        case "PL":[["Warszawa","Zamek Królewski"],["Kraków","Sukiennice"],["Wrocław","Hala Stulecia"],["Gdańsk","Żuraw"],["Poznań","Ratusz"]]
        case "GB":[["London","Elizabeth Tower"],["Bath","Roman Baths"],["Cardiff","Cardiff Castle"],["York","York Minster"],["Edinburgh","Edinburgh Castle"]]
        case "RU":[["Москва","Храм Василия Блаженного"],["Санкт-Петербург","Петропавловская крепость"],["Казань","Казанский кремль"],["Нижний Новгород","Чкаловская лестница"],["Владивосток","Золотой мост"]]
        default:[["Toshkent","Amir Temur xiyoboni"],["Samarqand","Registon"],["Buxoro","Minorai Kalon"],["Xiva","Ichan qal’a"],["Shahrisabz","Oqsaroy"]]
        }
        return places.enumerated().map { .init(city:$0.element[0],landmark:$0.element[1],index:$0.offset) }
    }
    static func thresholds(total:Int)->[Int] { [0,Int(ceil(Double(total)*0.25)),Int(ceil(Double(total)*0.5)),Int(ceil(Double(total)*0.75)),total] }
    static func mastered(bank:AuthoredBank,results:[BankResult])->Set<String> {
        // A later mistake must not take away an earned city. Rebuild from synced history,
        // accepting only the current question revision and canonical correct answer.
        let catalog=Dictionary(uniqueKeysWithValues:bank.questions.map { ($0.id,$0) })
        var correct=Set<String>(),earned=Set<String>()
        for result in results.sorted(by:{ $0.completedAt == $1.completedAt ? $0.id<$1.id : $0.completedAt<$1.completedAt }) {
            for answer in result.answers {
                guard let q=catalog[answer.questionID],q.fingerprint==answer.fingerprint else { continue }
                if answer.correct && q.correct == [answer.selected] { correct.insert(q.id) } else { correct.remove(q.id) }
            }
            for lesson in bank.lessons where !earned.contains(lesson.id) && !lesson.questionIDs.isEmpty && lesson.questionIDs.allSatisfy(correct.contains) { earned.insert(lesson.id) }
        }
        return earned
    }
}
