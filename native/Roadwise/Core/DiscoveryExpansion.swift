import Foundation

/// Topic aliases map the existing source-bound country banks, never infer an answer.
struct ComparisonTheme:Identifiable {
    let id,title:String
    let topics:Set<String>
    static let all:[Self]=[
        .init(id:"speed",title:"Скорость",topics:["speed"]),
        .init(id:"signals",title:"Светофоры",topics:["signals"]),
        .init(id:"parking",title:"Остановка и стоянка",topics:["parking"]),
        .init(id:"overtaking",title:"Обгон",topics:["overtaking"]),
        .init(id:"junctions",title:"Перекрёстки",topics:["priority","intersections","junctions"]),
        .init(id:"pedestrians",title:"Пешеходы",topics:["pedestrians","crossings","vulnerable"]),
        .init(id:"motorway",title:"Автомагистрали",topics:["motorway","motorways","highway"]),
        .init(id:"rail",title:"Железнодорожные переезды",topics:["railway","rail"]),
        .init(id:"lanes",title:"Полосы и разметка",topics:["lanes","position","markings","marking"]),
        .init(id:"passengers",title:"Пассажиры",topics:["passengers"]),
        .init(id:"cargo",title:"Перевозка груза",topics:["cargo","loads"]),
        .init(id:"incidents",title:"Действия при ДТП",topics:["accidents","incidents","emergency","crash"]),
        .init(id:"lights",title:"Свет и видимость",topics:["lights","lighting","weather"]),
        .init(id:"technical",title:"Состояние автомобиля",topics:["technical","maintenance","mechanics"]),
        .init(id:"firstaid",title:"Первая помощь",topics:["first-aid","firstaid"]),
        .init(id:"maneuvers",title:"Манёвры",topics:["maneuvers","manoeuvres"])
    ]
    func questions(_ bank:[BankQuestion])->[BankQuestion] { bank.filter { topics.contains($0.topic ?? "") || (id=="technical" && ($0.topic ?? "").hasPrefix("technical-")) } }
}
struct SignStudyGroup:Identifiable {
    let id,title:String
    func includes(_ q:BankQuestion)->Bool {
        let topic=q.topic ?? ""
        switch id {
        case "markings":return ["marking","markings"].contains(topic)
        case "signals":return topic == "signals"
        case "plates":return topic == "signs-plates" || q.original.prompt.lowercased().contains("таблич")
        default:return topic == "signs" || topic == "road-signs" || topic.hasPrefix("signs-") || (q.country=="GB" && q.original.prompt.lowercased().contains("знак"))
        }
    }
    static let all:[Self]=[
        .init(id:"signs",title:"Знаки и исключения"),.init(id:"plates",title:"Дополнительные таблички"),
        .init(id:"markings",title:"Разметка"),.init(id:"signals",title:"Светофоры")
    ]
}
struct JourneyChallenge {
    static func questions(bank:AuthoredBank,stop:Int)->[BankQuestion] {
        let marks=JourneyStop.thresholds(total:bank.lessons.count)
        guard (1..<marks.count).contains(stop) else { return [] }
        let lessons=bank.lessons[marks[stop-1]..<marks[stop]]
        let ids=Set(lessons.flatMap(\.questionIDs))
        return Array(bank.questions.filter { ids.contains($0.id) }.prefix(10))
    }
}
