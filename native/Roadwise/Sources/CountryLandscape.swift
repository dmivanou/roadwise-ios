import SwiftUI
import UIKit
import AVFoundation

/// Country ambience uses the original German miniature's materials and composition.
/// These are decorative images; neither the road nor vehicle is a test diagram.
struct CountryLandscape: View {
    let country:String
    var height:CGFloat=180
    var title:String?=nil
    var animated=false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @State private var camera:CGFloat=0
    @State private var played=false
    private var motionKey:String { "\(country)-\(reduced)-\(animated)-\(phase == .active)" }
    var body:some View {
        GeometryReader { geometry in
            ZStack(alignment:.bottomLeading) {
                Color(red:1,green:0.963,blue:0.903)
                if let image=CountryArtwork.image(country) {
                    Image(uiImage:image).resizable().interpolation(.high).scaledToFit()
                        .frame(width:geometry.size.width,height:geometry.size.height)
                        .scaleEffect(0.96+0.035*camera,anchor:.center)
                        .offset(x:-2*camera,y:-1.5*camera)
                        .accessibilityHidden(true)
                }
                if let title {
                    LinearGradient(colors:[.clear,.black.opacity(0.48)],startPoint:.center,endPoint:.bottom)
                    Text(title).font(.headline).foregroundStyle(.white).padding(16)
                }
            }.clipped()
        }.frame(height:height).accessibilityHidden(title==nil)
        .task(id:motionKey) {
            // One restrained cinematic push; no endless timers or extra haptics.
            withAnimation(nil) { camera=0 }
            guard animated,!played,!reduced,phase == .active else { return };played=true
            try? await Task.sleep(for:.milliseconds(120))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration:7.5)) { camera=1 }
        }
        .onDisappear { withAnimation(nil) { camera=0 } }
    }
}
private enum CountryArtwork {
    private static let cache=NSCache<NSString,UIImage>()
    static func image(_ country:String)->UIImage? {
        let key=country as NSString
        if let value=cache.object(forKey:key) { return value }
        let name=country == "KZ" ? "country-kz-lane-v3" : "country-\(country.lowercased())-landmark-v4"
        guard let url=Bundle.main.url(forResource:name,withExtension:"png"),let value=UIImage(contentsOfFile:url.path) else { return nil }
        cache.countLimit=7;cache.setObject(value,forKey:key);return value
    }
}
#if DEBUG
/// Isolated art acceptance gallery; does not write learning/account progress.
struct CountryArtworkReview:View {
    let library:Library
    private var reduced:Bool { ProcessInfo.processInfo.arguments.contains("-country-still") }
    var body:some View {
        NavigationStack {
            ScrollView { LazyVStack(alignment:.leading,spacing:24) {
                ForEach(library.countries,id:\.country) { descriptor in
                    VStack(alignment:.leading,spacing:8) {
                        Text(descriptor.name).font(.headline)
                        CountryLandscape(country:descriptor.country,height:230,animated:!reduced).clipShape(RoundedRectangle(cornerRadius:24))
                    }
                }
            }.padding(20) }.background(RoadTheme.canvas).navigationTitle(AppBrand.name + " · Country art")
        }
    }
}
#endif

/// Blender-rendered entry artwork, separate from the approved cold-launch movie.
struct AuthScenery: View {
    var active=true
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.scenePhase) private var phase
    @StateObject private var playback=AuthScenePlayback()
    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Image(uiImage:UIImage(named:"auth-scene.png") ?? UIImage()).resizable().scaledToFill()
                if !reduced { AuthMovieSurface(player:playback.player) }
            }.frame(width:proxy.size.width,height:proxy.size.height).clipped()
        }.accessibilityHidden(true)
        .task(id:"\(phase)-\(active)") { if active && phase == .active && !reduced { playback.player?.play() } else { playback.player?.pause() } }
        .onChange(of:reduced) { _,value in if value { playback.player?.pause() } else if active && phase == .active { playback.player?.play() } }
        .onDisappear { playback.player?.pause() }
    }
}
@MainActor private final class AuthScenePlayback:ObservableObject {
    let player:AVPlayer?
    init() {
        player=Bundle.main.url(forResource:"auth-scene",withExtension:"mp4").map { AVPlayer(url:$0) }
        player?.isMuted=true
        player?.actionAtItemEnd = .pause
    }
}
private struct AuthMovieSurface:UIViewRepresentable {
    let player:AVPlayer?
    func makeUIView(context:Context)->AuthMovieView { let view=AuthMovieView();view.layerPlayer.videoGravity = .resizeAspectFill;view.layerPlayer.player=player;view.isUserInteractionEnabled=false;return view }
    func updateUIView(_ view:AuthMovieView,context:Context) { view.layerPlayer.player=player }
    static func dismantleUIView(_ view:AuthMovieView,coordinator:()) { view.layerPlayer.player=nil }
}
private final class AuthMovieView:UIView {
    override class var layerClass:AnyClass { AVPlayerLayer.self }
    var layerPlayer:AVPlayerLayer { layer as! AVPlayerLayer }
}
