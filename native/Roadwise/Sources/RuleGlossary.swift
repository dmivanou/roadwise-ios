import SwiftUI

/// A source-bound reader, never a generated legal definition. Each result keeps its lesson and source.
struct RuleGlossaryView:View {
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @State private var search=""
    private var bank:AuthoredBank? { learning.library.authoredBank(country:settings.country) }
    private var examples:[AuthoredLesson] { (bank?.lessons ?? []).filter { lesson in
        search.isEmpty || rwText(lesson.title).localizedCaseInsensitiveContains(search) || lesson.theory.contains { rwText($0).localizedCaseInsensitiveContains(search) }
    } }
    var body:some View { List {
        Section {
            Text(learning.library.countryName(settings.country)).font(.headline)
            Text(rwText("Найди термин и прочитай его в контексте урока. Правила, условия и исключения остаются связанными с первоисточником.")).font(.subheadline)
            if settings.country=="GB" {
                Text(rwText("mph — мили в час; km/h — километры в час. Числа в вопросах сохраняются в единицах оригинала.")).font(.footnote)
                Text(rwText("Британские термины и требования изучай в контексте: например, круговое движение, развязки, разметка и рекомендации Highway Code.")).font(.footnote)
                BritishTermHelp(context:"pelican puffin single carriageway dual carriageway")
                Link("The Highway Code",destination:URL(string:"https://www.gov.uk/guidance/the-highway-code")!)
            }
        }
        if examples.isEmpty { ContentUnavailableView { Label(rwText("Ничего не найдено"),systemImage:"magnifyingglass") } actions: { Button(rwText("Сбросить поиск")) { search="" } } }
        ForEach(examples) { lesson in
            DisclosureGroup(rwText(lesson.title)) {
                let paragraphs=search.isEmpty ? lesson.theory : lesson.theory.filter { rwText($0).localizedCaseInsensitiveContains(search) }
                ForEach(Array(paragraphs.enumerated()),id:\.offset) { _,text in Text(rwText(text)).font(.body).textSelection(.enabled) }
                DisclosureGroup(rwText("Правило и источник")) { Text(lesson.rulePoints.joined(separator:", ")).font(.footnote);if let bank { Link(rwText("Открыть первоисточник"),destination:URL(string:bank.sourceURL)!) } }
                NavigationLink(rwText("Открыть урок")) { AuthoredLessonView(country:settings.country,lesson:lesson) }.disabled(!learning.ready)
            }
        }
    }.navigationTitle(rwText("Термины в контексте")).searchable(text:$search,prompt:rwText("Найти термин")) }
}

struct BritishTermHelp:View {
    let context:String
    private let terms:[(String,String,String)]=[
        ("pelican","Pelican — регулируемый пешеходный переход с фазой мигающего жёлтого для транспорта. Условия проезда изучай в правиле 196.","https://www.gov.uk/guidance/the-highway-code/using-the-road-159-to-203#rule196"),
        ("puffin","Puffin — регулируемый пешеходный переход без фазы мигающего жёлтого. Не переноси на него порядок pelican.","https://www.gov.uk/guidance/the-highway-code/using-the-road-159-to-203#rule199"),
        ("single carriageway","Single carriageway — дорога без центральной разделительной полосы между встречными направлениями. Это не число полос движения.","https://www.gov.uk/guidance/the-highway-code/general-rules-techniques-and-advice-for-all-drivers-and-riders-103-to-158#rule135"),
        ("dual carriageway","Dual carriageway — дорога, где встречные проезжие части отделены центральной разделительной полосой. Это не синоним автомагистрали.","https://www.gov.uk/guidance/the-highway-code/general-rules-techniques-and-advice-for-all-drivers-and-riders-103-to-158#rule137")
    ]
    var body:some View {
        let relevant=terms.filter { context.localizedCaseInsensitiveContains($0.0) }
        if !relevant.isEmpty { DisclosureGroup(rwText("Термины в контексте")) {
            ForEach(relevant,id:\.0) { term in VStack(alignment:.leading,spacing:8) { Text(rwText(term.1)).font(.subheadline);Link("The Highway Code · "+term.0,destination:URL(string:term.2)!).frame(minHeight:44) } }
        } }
    }
}
