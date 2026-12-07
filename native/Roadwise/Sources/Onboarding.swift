import SwiftUI

@MainActor final class SettingsModel:ObservableObject {
    @Published private(set) var preferences=LearningPreferences()
    @Published private(set) var owner:String?
    private let store=PreferenceStore()
    var language:AppLanguage { preferences.language }
    var country:String { preferences.country }
    func bind(owner:String?) {
        self.owner=owner
        let fallback=AppLanguage(rawValue:UserDefaults.standard.string(forKey:"roadwise.active.language") ?? AppLanguage.systemDefault.rawValue) ?? .ru
        preferences=store.load(owner:owner) ?? LearningPreferences(language:fallback)
        if !preferences.completed, let legacy=UserDefaults.standard.string(forKey:"roadwise.learning.country"),LearningPreferences.countries.contains(legacy) { preferences.country=legacy }
        UserDefaults.standard.set(preferences.language.rawValue,forKey:"roadwise.active.language")
    }
    func complete(language:AppLanguage,country:String) {
        let value=LearningPreferences(language:language,country:country,completed:true)
        guard store.save(value,owner:owner) else { return }
        UserDefaults.standard.set(language.rawValue,forKey:"roadwise.active.language")
        preferences=value
    }
    func selectLanguage(_ language:AppLanguage) {
        var value=preferences;value.language=language
        guard store.save(value,owner:owner) else { return };preferences=value
        UserDefaults.standard.set(language.rawValue,forKey:"roadwise.active.language")
    }
    func selectCountry(_ country:String) { complete(language:language,country:country) }
}
enum SetupPart:String,Identifiable { case language,country;var id:String { rawValue } }
struct SetupView:View {
    @EnvironmentObject private var settings:SettingsModel
    @EnvironmentObject private var learning:LearningModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dismiss) private var dismiss
    @State private var step=0
    @State private var language:AppLanguage
    @State private var country:String
    var editing=false
    var part:SetupPart?
    init(preferences:LearningPreferences,editing:Bool=false,part:SetupPart?=nil) {
        _language=State(initialValue:preferences.language);_country=State(initialValue:preferences.country);self.editing=editing;self.part=part;_step=State(initialValue:part == .country ? 1 : 0)
    }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:24) {
                    HStack { BrandWordmark(font: .headline, markSize: 22);Spacer();Text(editing ? "" : "\(step+1) / 2").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary) }
                    if step==0 { Image(systemName:"character.bubble.fill").font(.system(size:44)).foregroundStyle(Color.roadBlue).accessibilityHidden(true) }
                    VStack(alignment:.leading,spacing:12) {
                        Text(L(step==0 ? "На каком языке тебе удобно?" : "Где ты планируешь водить?")).font(.largeTitle.bold())
                        Text(L(step==0 ? "Интерфейс, теория и задания будут на выбранном языке. Язык и страну ПДД можно менять независимо." : "Будем изучать правила этой страны. Язык обучения останется твоим — его можно изменить в профиле.")).font(.body).foregroundStyle(.secondary)
                    }
                    if step==0 {
                        VStack(spacing:6) {
                            ForEach(AppLanguage.allCases) { item in
                                choice(item.nativeName,selected:language==item) { language=item }
                            }
                        }
                    } else {
                        CountryLandscape(country:country,height:88).id(country).clipShape(RoundedRectangle(cornerRadius:20))
                        VStack(spacing:6) {
                            ForEach(learning.library.countries) { item in
                                choice(L(item.name),selected:country==item.country) { country=item.country }
                            }
                        }
                        Label(L("Категория B · легковые автомобили"),systemImage:"car.fill").font(.footnote).foregroundStyle(.secondary)
                    }
                }.padding(24).id(step).transition(reduced ? .opacity : .opacity.combined(with:.offset(y:10)))
            }.background(RoadTheme.canvas)
                .safeAreaInset(edge:.bottom) {
                    VStack(spacing:12) {
                        if step==1 && !editing { Button(L("Изменить язык")) { withAnimation(reduced ? nil : .easeOut(duration:0.2)) { step=0 } }.frame(minHeight:44) }
                        PrimaryButton(title:L(editing ? "Сохранить" : step==0 ? "Продолжить" : "Начать обучение")) {
                            if editing { if part == .language { settings.selectLanguage(language) } else { settings.selectCountry(country) };dismiss() }
                            else if step==0 { withAnimation(reduced ? nil : .easeOut(duration:0.2)) { step=1 } }
                            else { settings.complete(language:language,country:country);if editing { dismiss() } }
                        }
                    }.padding(24).background(.bar)
                }
                .toolbar { if editing { ToolbarItem(placement:.cancellationAction) { Button(L("Отмена")) { dismiss() } } } }
        }
    }
    private func L(_ source:String)->String { AppBrand.display(TranslationCatalog.shared.render(source,language:language)) }
    private func choice(_ title:String,selected:Bool,action:@escaping()->Void)->some View {
        Button(action:action) { HStack { Text(title).font(.headline).multilineTextAlignment(.leading);Spacer();Image(systemName:selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? Color.roadBlue : Color.secondary) }.padding(.horizontal,16).padding(.vertical,12).frame(minHeight:48).frame(maxWidth:.infinity,alignment:.leading).background(selected ? Color.roadBlue.opacity(0.08) : RoadTheme.surface,in:RoundedRectangle(cornerRadius:18)).overlay { RoundedRectangle(cornerRadius:18).strokeBorder(selected ? Color.roadBlue : .clear,lineWidth:1.5) }.foregroundStyle(.primary) }.buttonStyle(RoadPressStyle()).accessibilityAddTraits(selected ? .isSelected : [])
    }
}
