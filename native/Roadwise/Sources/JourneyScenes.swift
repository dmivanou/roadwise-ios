import SwiftUI
import UIKit

/// One decoded country sheet, five individually cached views. No remote images during a trip.
@MainActor private enum CitySceneCache {
    static let cache=NSCache<NSString,UIImage>()
    static func image(country:String,index:Int)->UIImage? {
        let key="\(country)-\(index)" as NSString
        if let image=cache.object(forKey:key) { return image }
        guard (0..<5).contains(index),let image=UIImage(named:"journey-\(country.lowercased())-v1.png"),let cg=image.cgImage else { return nil }
        let width=Double(cg.width)/2
        let rows:[Double]=country == "KZ" ? [0,0.335,0.644,1] : [0,1.0/3,2.0/3,1]
        let top=rows[index/2]*Double(cg.height),height=(rows[index/2+1]-rows[index/2])*Double(cg.height)
        // Small internal inset prevents a neighbouring scene's pixels bleeding at tile boundaries.
        let rect=CGRect(x:Double(index%2)*width+2,y:top+2,width:width-4,height:height-4).integral
        guard let tile=cg.cropping(to:rect) else { return nil }
        let result=UIImage(cgImage:tile,scale:image.scale,orientation:.up)
        cache.totalCostLimit=32*1024*1024
        cache.setObject(result,forKey:key,cost:tile.width*tile.height*4)
        return result
    }
}
struct CityLandmarkArt:View {
    let country:String
    let stop:JourneyStop
    var body:some View {
        Group {
            if let image=CitySceneCache.image(country:country,index:stop.index) { Image(uiImage:image).resizable().scaledToFit() }
            else { CountryLandscape(country:country,height:240,animated:false) }
        }.accessibilityLabel(stop.landmark)
    }
}
struct CountryJourneyView:View {
    var country:String?=nil
    @EnvironmentObject private var learning:LearningModel
    @EnvironmentObject private var settings:SettingsModel
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var focused:Int?=0
    private var code:String { country ?? settings.country }
    private var bank:AuthoredBank? { learning.library.authoredBank(country:code) }
    private var earned:Set<String> { bank.map { JourneyStop.mastered(bank:$0,results:learning.bankResults) } ?? [] }
    private let paper=Color(red:0.97,green:0.945,blue:0.895)
    var body:some View {
        GeometryReader { viewport in
            let stops=JourneyStop.stops(country:code)
            let earned=earned
            let next=bank?.lessons.first(where:{!earned.contains($0.id)})
            let thresholds=JourneyStop.thresholds(total:bank?.lessons.count ?? 0)
            ScrollViewReader { reader in
                ScrollView {
                    VStack(alignment:.leading,spacing:12) {
                        Text(learning.library.countryName(code)).font(.system(.largeTitle,design:.rounded,weight:.bold))
                        Text(rwText("Первый город — старт. Остальные открываются за пройденные занятия.")).font(.subheadline).foregroundStyle(.secondary)
                        LearningNextStep(country:code,hero:false)
                        NavigationLink { JourneyCollectionView() } label: { Label(rwText("Моя коллекция"),systemImage:"seal") }
                    }.padding(.horizontal,24).padding(.top,16).padding(.bottom,8)
                    LazyVStack(spacing:24) {
                        ForEach(stops) { stop in
                            let required=thresholds[stop.index]
                            let open=earned.count>=required
                            if typeSize.isAccessibilitySize {
                                cityCard(stop,open:open,required:required,count:earned.count,next:next,motion:0,width:viewport.size.width-32)
                            } else {
                                GeometryReader { position in
                                    let delta=(position.frame(in:.named("journey-scroll")).midY-viewport.size.height*0.5)/max(1,viewport.size.height)
                                    let motion=reduced ? 0 : max(-1,min(1,delta))
                                    cityCard(stop,open:open,required:required,count:earned.count,next:next,motion:motion,width:viewport.size.width-32)
                                        .scaleEffect(reduced ? 1 : 1-abs(motion)*0.035)
                                        .rotation3DEffect(.degrees(motion * -4),axis:(x:1,y:0,z:0),perspective:0.2)
                                }.frame(height:max(570,min(740,viewport.size.height*0.96))).id(stop.index)
                            }
                        }
                    }.scrollTargetLayout().padding(.horizontal,16).padding(.bottom,28)
                    Text(rwText("Город открывается, когда все ответы в нужном числе занятий верны. Это игровой маршрут, а не оценка готовности к вождению.")).font(.footnote).foregroundStyle(.secondary).padding(.horizontal,24).padding(.bottom,24)
                }.coordinateSpace(name:"journey-scroll")
                    .scrollPosition(id:$focused,anchor:.center)
                    .safeAreaInset(edge:.bottom) {
                        HStack(spacing:8) {
                            Image(systemName:"map").foregroundStyle(Color.roadBlue).accessibilityHidden(true)
                            ForEach(stops) { stop in
                                Button {
                                    withAnimation(reduced ? nil : .easeInOut(duration:0.28)) { reader.scrollTo(stop.index,anchor:.center) }
                                    GameHaptics.selection()
                                } label: {
                                    Text(String(format:"%02d",stop.index+1)).font(.caption.bold().monospacedDigit()).frame(maxWidth:.infinity,minHeight:44)
                                        .foregroundStyle(focused==stop.index ? Color.white : RoadTheme.ink)
                                        .background(focused==stop.index ? RoadTheme.action : Color.clear,in:Capsule())
                                }.accessibilityLabel(stop.city).accessibilityAddTraits(focused==stop.index ? .isSelected : [])
                            }
                        }.padding(8).background(.regularMaterial,in:Capsule()).padding(.horizontal,24).padding(.bottom,8)
                    }
            }
        }.background(RoadTheme.canvas).navigationTitle(rwText("Путешествие по стране")).navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden,for:.tabBar)
    }
    private func cityCard(_ stop:JourneyStop,open:Bool,required:Int,count:Int,next:AuthoredLesson?,motion:CGFloat,width:CGFloat)->some View {
        VStack(alignment:.leading,spacing:0) {
            HStack {
                Text(String(format:"%02d",stop.index+1)).font(.system(size:44,weight:.ultraLight,design:.rounded)).monospacedDigit()
                Spacer()
                Label(rwText(required==0 ? "Старт маршрута" : open ? "Открыто" : "Осталось занятий"),systemImage:required==0 ? "map" : open ? "checkmark.seal.fill" : "lock.fill").font(.caption.weight(.semibold))
                if !open { Text("\(max(0,required-count))").font(.caption.monospacedDigit()) }
            }.foregroundStyle(Color(red:0.18,green:0.24,blue:0.26)).padding(.horizontal,24).padding(.top,20)
            Spacer(minLength:6)
            CityLandmarkArt(country:code,stop:stop)
                .frame(width:width,height:width/1.5)
                .scaleEffect(1-abs(motion)*0.025)
                .offset(y:motion * -16)
                .accessibilityHidden(true)
            Spacer(minLength:6)
            VStack(alignment:.leading,spacing:10) {
                Text(rwText(stop.city)).font(.system(typeSize.isAccessibilitySize ? .title : .largeTitle,design:.rounded,weight:.bold)).tracking(-0.8).fixedSize(horizontal:false,vertical:true)
                    .offset(y:motion*8)
                Text(rwText(stop.landmark)).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack(spacing:3) { ForEach(0..<5) { i in Capsule().fill(i<=stop.index ? Color.roadBlue : Color.roadBlue.opacity(0.13)).frame(height:3) } }.padding(.vertical,6).accessibilityHidden(true)
                if let bank,stop.index>0 {
                    let challenge=Array(JourneyChallenge.questions(bank:bank,stop:stop.index).prefix(10))
                    if !challenge.isEmpty { NavigationLink { BankSession(questions:challenge,mode:"review") } label: { Label(rwText("Испытание между городами"),systemImage:"flag.checkered").font(.subheadline.weight(.semibold)).frame(minHeight:44) }.disabled(!learning.ready) }
                }
                Text(rwText("Испытание — дополнительная практика. Город открывают занятия курса.")).font(.caption).foregroundStyle(.secondary)

            }.padding(24).background(RoadTheme.surface,in:UnevenRoundedRectangle(topLeadingRadius:28,topTrailingRadius:28))
        }.frame(maxWidth:.infinity,maxHeight:.infinity).background(paper,in:RoundedRectangle(cornerRadius:32))
            .clipShape(RoundedRectangle(cornerRadius:32))
            .overlay { RoundedRectangle(cornerRadius:32).strokeBorder(.white.opacity(0.25),lineWidth:1) }
            .shadow(color:.black.opacity(0.07),radius:16,y:8)
            .id(stop.index)
    }
}

#if DEBUG
struct JourneyPreviewRoot:View {
    @StateObject private var learning:LearningModel
    @StateObject private var settings=SettingsModel()
    init(library:Library) { _learning=StateObject(wrappedValue:LearningModel(library:library)) }
    private var country:String {
        let args=ProcessInfo.processInfo.arguments
        if let i=args.firstIndex(of:"-journey-country"),i+1<args.count,LearningPreferences.countries.contains(args[i+1]) { return args[i+1] };return "DE"
    }
    var body:some View { NavigationStack { CountryJourneyView(country:country) }.environmentObject(learning).environmentObject(settings).preferredColorScheme(.light) }
}
#endif
