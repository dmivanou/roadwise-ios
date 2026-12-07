import SwiftUI
import ImageIO

/// Editorial content is separate from learning state and available without a connection.
struct RouteLandmark: Identifiable {
    let id: String
    static let opera = RouteLandmark(id: "by-opera")
    static func find(_ id: String) -> RouteLandmark? {
        id == opera.id || LandmarkCatalog.entries.contains(where: { $0.id == id }) ? RouteLandmark(id: id) : nil
    }
    static func places(in country: String) -> [RouteLandmark] {
        LandmarkCatalog.entries.filter { $0.country == country.uppercased() }.map { RouteLandmark(id: $0.id) }
            + (country.uppercased() == "BY" ? [opera] : [])
    }
    fileprivate var entry: LandmarkEntry? { LandmarkCatalog.entries.first { $0.id == id } }
    var copy: LandmarkCopy {
        let labels = LandmarkCopy.current
        guard let text = entry?.text else { return labels }
        return LandmarkCopy(explore: labels.explore, title: text.title, location: text.location, story: text.story,
                            architect: labels.architect, opened: labels.opened, photos: labels.photos, credits: labels.credits,
                            close: labels.close, previous: labels.previous, next: labels.next)
    }
    fileprivate var photos: [LandmarkPhoto] { entry?.photos ?? LandmarkPhoto.opera }
}

private struct LandmarkText: Decodable { let title, location, story: String }
private struct LandmarkEntry: Decodable {
    let id, country, sourceTitle, sourceURL: String
    let texts: [String: LandmarkText]
    let photos: [LandmarkPhoto]
    var text: LandmarkText? { texts[LandmarkCopy.language] ?? texts["en"] }
}
private enum LandmarkCatalog {
    static let entries: [LandmarkEntry] = {
        guard let url = Bundle.main.url(forResource: "route-landmarks", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let result = try? JSONDecoder().decode([LandmarkEntry].self, from: data) else { return [] }
        return result
    }()
}

struct LandmarkCopy {
    let explore, title, location, story, architect, opened, photos, credits, close, previous, next: String
    static var language: String {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-ux-review"), let i = args.firstIndex(of: "-ux-language"), i + 1 < args.count { return args[i + 1] }
        #endif
        return UserDefaults.standard.string(forKey: "roadwise.active.language") ?? AppLanguage.systemDefault.rawValue
    }
    static var current: LandmarkCopy {
        let language = Self.language
        switch language {
        case "ru": return .init(explore: "О месте", title: "Большой театр Беларуси", location: "Минск · Троицкая гора", story: "Опера и балет — в одном из самых узнаваемых зданий Минска. Театр открылся здесь в 1939 году. Присмотрись к округлым ярусам и скульптурам над входом: эти детали есть и на нашей карте.", architect: "Архитектор", opened: "Открытие здания", photos: "Фотографии", credits: "Авторы и источники", close: "Закрыть", previous: "Предыдущее фото", next: "Следующее фото")
        case "be": return .init(explore: "Пра месца", title: "Вялікі тэатр Беларусі", location: "Мінск · Траецкая гара", story: "Опера і балет у адным з самых пазнавальных будынкаў Мінска. Тэатр адкрыўся тут у 1939 годзе. Звярні ўвагу на акруглыя ярусы і скульптуры над уваходам — гэтыя дэталі ёсць і на нашай карце.", architect: "Архітэктар", opened: "Адкрыццё будынка", photos: "Фатаграфіі", credits: "Аўтары і крыніцы", close: "Закрыць", previous: "Папярэдняе фота", next: "Наступнае фота")
        case "de": return .init(explore: "Entdecken", title: "Bolschoi-Theater Belarus", location: "Minsk · Dreifaltigkeitshügel", story: "Oper und Ballett in einem der bekanntesten Gebäude von Minsk. Das Theater wurde hier 1939 eröffnet. Die abgerundeten Ebenen und Skulpturen über dem Eingang findest du auch auf unserer Karte.", architect: "Architekt", opened: "Gebäude eröffnet", photos: "Fotos", credits: "Urheber und Quellen", close: "Schließen", previous: "Vorheriges Foto", next: "Nächstes Foto")
        case "pl": return .init(explore: "Odkryj", title: "Teatr Wielki Białorusi", location: "Mińsk · Wzgórze Troickie", story: "Opera i balet w jednym z najbardziej rozpoznawalnych budynków Mińska. Teatr otwarto tutaj w 1939 roku. Zaokrąglone kondygnacje i rzeźby nad wejściem znajdziesz także na naszej mapie.", architect: "Architekt", opened: "Otwarcie budynku", photos: "Zdjęcia", credits: "Autorzy i źródła", close: "Zamknij", previous: "Poprzednie zdjęcie", next: "Następne zdjęcie")
        case "kk": return .init(explore: "Орын туралы", title: "Беларусь Үлкен театры", location: "Минск · Троица төбесі", story: "Минскінің ең танымал ғимараттарының біріндегі опера мен балет. Театр мұнда 1939 жылы ашылды. Дөңгеленген қабаттар мен кіреберістегі мүсіндерге назар аудар: бұл бөлшектер біздің картада да бар.", architect: "Сәулетші", opened: "Ғимараттың ашылуы", photos: "Фотосуреттер", credits: "Авторлар мен дереккөздер", close: "Жабу", previous: "Алдыңғы фото", next: "Келесі фото")
        case "uz": return .init(explore: "Joy haqida", title: "Belarus Katta teatri", location: "Minsk · Troitsa tepaligi", story: "Minskning eng taniqli binolaridan birida opera va balet. Teatr bu yerda 1939-yilda ochilgan. Dumaloq qavatlar va kirish ustidagi haykallarga e’tibor ber: bu tafsilotlar bizning xaritamizda ham bor.", architect: "Me’mor", opened: "Bino ochilgan yil", photos: "Suratlar", credits: "Mualliflar va manbalar", close: "Yopish", previous: "Oldingi surat", next: "Keyingi surat")
        default: return .init(explore: "Explore", title: "Bolshoi Theatre of Belarus", location: "Minsk · Trinity Hill", story: "Opera and ballet in one of Minsk’s most recognisable buildings. The theatre opened here in 1939. Look for its rounded tiers and sculptures above the entrance — you’ll find those details on our map, too.", architect: "Architect", opened: "Building opened", photos: "Photos", credits: "Photo credits & sources", close: "Close", previous: "Previous photo", next: "Next photo")
        }
    }
}

private struct LandmarkPhoto: Identifiable, Decodable {
    let id: Int
    let file, author, source, license, licenseURL: String
    static let opera: [LandmarkPhoto] = [
        .init(id: 0, file: "landmark-by-opera-1", author: "Pjotr Mahhonin", source: "https://commons.wikimedia.org/wiki/File:The_National_Academic_Grand_Opera_and_Ballet_Theatre_of_the_Republic_of_Belarus_-_Minsk_29_April_2016.jpg", license: "CC BY-SA 4.0", licenseURL: "https://creativecommons.org/licenses/by-sa/4.0/"),
        .init(id: 1, file: "landmark-by-opera-2", author: "Антон Алегавіч Макоўскі", source: "https://commons.wikimedia.org/wiki/File:Нацыянальны_акадэмічны_Вялікі_тэатар_опэры_і_балету_г._Менск_2.jpg", license: "CC BY-SA 3.0", licenseURL: "https://creativecommons.org/licenses/by-sa/3.0/")
    ]
}

struct RouteLandmarkSheet: View {
    let landmark: RouteLandmark
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var photo = 0
    private var copy: LandmarkCopy { landmark.copy }
    private var photos: [LandmarkPhoto] { landmark.photos }
    private var fallbackNote: String? {
        guard let entry = landmark.entry, entry.texts[LandmarkCopy.language] == nil else { return nil }
        return ["be": "Апісанне пакуль на англійскай", "de": "Beschreibung derzeit auf Englisch", "pl": "Opis jest obecnie po angielsku", "kk": "Сипаттама әзірге ағылшын тілінде", "uz": "Tavsif hozircha ingliz tilida"][LandmarkCopy.language]
    }
    private var architectName: String {
        switch LandmarkCopy.language {
        case "ru": return "Иосиф Лангбард"
        case "be": return "Іосіф Лангбард"
        default: return "Iosif Langbard"
        }
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(copy.location).font(.subheadline).foregroundStyle(RoadTheme.muted)
                        Text(copy.title).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    Spacer(minLength: 0)
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 16, weight: .semibold))
                            .frame(width: 44, height: 44).background(.primary.opacity(0.06), in: Circle())
                    }.buttonStyle(.plain).accessibilityLabel(copy.close).accessibilityIdentifier("landmark-close")
                }
                VStack(spacing: 8) {
                    TabView(selection: $photo) {
                        ForEach(photos) { item in
                            Group {
                                if let image = LandmarkPhotoCache.image(item.file) {
                                    Image(uiImage: image).resizable().scaledToFit()
                                } else {
                                    Image(systemName: "photo").font(.largeTitle)
                                }
                            }
                            .frame(maxWidth: .infinity).frame(height: 235).clipped()
                            .accessibilityLabel("\(copy.title), \(copy.photos) \(item.id + 1) / \(photos.count)")
                            .tag(item.id)
                        }
                    }.frame(height: 235).tabViewStyle(.page(indexDisplayMode: .never))
                        .background(RoadTheme.canvas).clipShape(RoundedRectangle(cornerRadius: 20))
                        .accessibilityIdentifier("landmark-photos")
                    if typeSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(copy.photos).font(.subheadline).foregroundStyle(RoadTheme.muted)
                            photoControls
                        }
                    } else {
                        HStack {
                            Text(copy.photos).font(.subheadline).foregroundStyle(RoadTheme.muted)
                            Spacer()
                            photoControls
                        }
                    }
                }
                if let note = fallbackNote { Text(note).font(.caption).foregroundStyle(RoadTheme.muted) }
                Text(copy.story).font(.body).fixedSize(horizontal: false, vertical: true)
                if landmark.id == RouteLandmark.opera.id { VStack(spacing: 14) {
                    fact(copy.architect, architectName)
                    Divider()
                    fact(copy.opened, "1939")
                }.padding(18).background(RoadTheme.canvas, in: RoundedRectangle(cornerRadius: 18)) }
                DisclosureGroup(copy.credits) {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(photos) { item in
                            VStack(alignment: .leading, spacing: 5) {
                                Text("\(item.id + 1). \(item.author)").foregroundStyle(.primary)
                                VStack(alignment: .leading, spacing: 5) {
                                    if let source = URL(string: item.source) { Link(source.host?.contains("commons.") == true ? "Wikimedia Commons" : "Wikipedia", destination: source) }
                                    if let license = URL(string: item.licenseURL) { Link(item.license, destination: license) }
                                }.font(.caption).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        if let entry = landmark.entry, let url = URL(string: entry.sourceURL) {
                            Link(entry.sourceTitle, destination: url)
                        } else { Link("Operabase · \(copy.title)", destination: URL(string: "https://www.operabase.com/bolshoi-theatre-of-belarus-o9357/en")!) }
                    }.font(.footnote).padding(.top, 12).frame(maxWidth: .infinity, alignment: .leading)
                }.font(.subheadline).padding(.bottom, 20)
            }.padding(.horizontal, 22).padding(.top, 30)
        }
        .background(RoadTheme.surface)
        .foregroundStyle(RoadTheme.ink)
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.fraction(0.78), .large])
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(30)
        .accessibilityIdentifier("landmark-sheet")
    }
    private var photoControls: some View {
        HStack(spacing: 8) {
            Button { photo = max(0, photo - 1) } label: {
                Image(systemName: "chevron.left").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44)
            }.disabled(photo == 0).accessibilityLabel(copy.previous)
            Text("\(photo + 1) / \(photos.count)").font(.subheadline.monospacedDigit()).fixedSize()
                .accessibilityIdentifier("landmark-photo-count")
            Button { photo = min(photos.count - 1, photo + 1) } label: {
                Image(systemName: "chevron.right").font(.system(size: 16, weight: .semibold)).frame(width: 44, height: 44)
            }.disabled(photo >= photos.count - 1).accessibilityLabel(copy.next)
        }.buttonStyle(.plain)
    }

    private func fact(_ title: String, _ value: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { Text(title).foregroundStyle(RoadTheme.muted); Spacer(minLength: 14); Text(value).fontWeight(.medium) }
            VStack(alignment: .leading, spacing: 5) { Text(title).foregroundStyle(RoadTheme.muted); Text(value).fontWeight(.medium) }
        }.font(.subheadline)
    }
}

@MainActor private enum LandmarkPhotoCache {
    static let cache = NSCache<NSString, UIImage>()
    static func image(_ name: String) -> UIImage? {
        if let image = cache.object(forKey: name as NSString) { return image }
        guard let url = Bundle.main.url(forResource: name, withExtension: "jpg"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1280
              ] as CFDictionary) else { return nil }
        let image = UIImage(cgImage: cg)
        cache.totalCostLimit = 16 * 1024 * 1024
        cache.setObject(image, forKey: name as NSString, cost: cg.bytesPerRow * cg.height)
        return image
    }
}
