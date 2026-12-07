import SwiftUI

/// A separate app window covers presented sheets as well as the tab hierarchy.
/// Locking never destroys the underlying navigation, draft, or scroll position.
struct PrivacyCurtain: UIViewRepresentable {
    @ObservedObject var auth:AuthModel
    @ObservedObject var settings:SettingsModel
    let phase:ScenePhase
    func makeUIView(context:Context)->PrivacyMount {
        let mount=PrivacyMount();mount.isUserInteractionEnabled=false;return mount
    }
    func updateUIView(_ mount:PrivacyMount,context:Context) {
        let visible=auth.locked || (phase != .active && auth.biometric)
        let content:AnyView
        if phase == .active && auth.locked {
            content=AnyView(AuthView().environmentObject(auth).environmentObject(settings).environment(\.locale,Locale(identifier:settings.language.rawValue)).tint(.roadBlue))
        } else {
            content=AnyView(RoadTheme.canvas.ignoresSafeArea().overlay { Label(AppBrand.name,systemImage:"lock.fill").font(.title2.bold()) })
        }
        mount.update(visible:visible,content:content)
    }
    static func dismantleUIView(_ mount:PrivacyMount,coordinator:()) { mount.hide() }
}
final class PrivacyMount:UIView {
    private var curtain:UIWindow?
    private weak var previousKey:UIWindow?
    private var visible=false
    private var content=AnyView(EmptyView())
    func update(visible:Bool,content:AnyView) { self.visible=visible;self.content=content;apply() }
    override func didMoveToWindow() { super.didMoveToWindow();apply() }
    private func apply() {
        guard visible else { hide();return }
        guard let scene=window?.windowScene else { return }
        if curtain==nil {
            let overlay=UIWindow(windowScene:scene);overlay.windowLevel = .alert+1
            overlay.rootViewController=UIHostingController(rootView:content);curtain=overlay
        } else { (curtain?.rootViewController as? UIHostingController<AnyView>)?.rootView=content }
        if curtain?.isHidden==true {
            previousKey=scene.windows.first(where:{$0.isKeyWindow && $0 !== curtain})
            previousKey?.endEditing(true)
            curtain?.makeKeyAndVisible()
        }
    }
    func hide() {
        guard curtain != nil else { return }
        curtain?.isHidden=true;curtain?.rootViewController=nil;curtain=nil
        previousKey?.makeKey();previousKey=nil
    }
}
