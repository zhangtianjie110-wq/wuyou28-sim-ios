import SwiftUI

@main
struct Wuyou28SimApp: App {
    @UIApplicationDelegateAdaptor(PushDelegate.self) private var pushDelegate
    @State private var model = Model()
    var body: some Scene {
        let model = model
        WindowGroup {
            RootView().environment(model)
        }
        .backgroundTask(.appRefresh(Model.refreshTaskID)) {
            await model.backgroundRefresh()
        }
    }
}

struct RootView: View {
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    // 打开 App 放一次启动动画（截图模式和「减弱动态效果」时不放）
    @State private var splash: Bool = {
        let args = ProcessInfo.processInfo.arguments
        return !args.contains("-shot") || args.contains("splash")
    }()
    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if !model.loggedIn {
                LoginView()
            } else {
                // 首页一直留在底下：进出消息中心、个人中心像系统导航一样从上面滑过，右滑返回时边拖边露出首页，
                // 回来时首页滚动位置也还在
                tabs
                    .allowsHitTesting(model.screen == .tabs)
                    .accessibilityHidden(model.screen != .tabs)
                if model.screen == .messages {
                    MessagesView()
                        .background(Theme.bg.ignoresSafeArea())
                        .swipeBack { model.go(tab: .home) }
                        .transition(.move(edge: .trailing))
                        .zIndex(1)
                }
            }
            if model.loggedIn && model.screen == .me {
                MeView()
                    .background(Theme.bg.ignoresSafeArea())
                    .swipeBack { model.go(tab: .home) }
                    .transition(.move(edge: .trailing))
                    .zIndex(1)
            }
            SheetLayer().zIndex(2)
            if let message = model.toast {
                Text(message).font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 18).padding(.vertical, 11)
                    .background(.black.opacity(0.82), in: Capsule())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 100).transition(.opacity).allowsHitTesting(false)
                    .zIndex(3)
            }
            if splash && !reduceMotion {
                SplashView(ready: !model.loggedIn || !model.loading) { withAnimation(.easeOut(duration: 0.3)) { splash = false } }
                    .transition(.opacity).zIndex(10)
            }
        }
        .foregroundStyle(Theme.ink)
        // 锁屏和灵动岛：打开软件、开出新一期、状态变化时更新
        .task { model.syncLockScreen() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { model.syncLockScreen() } }
        .onChange(of: model.draws.first?.issue) { model.syncLockScreen() }
        .onChange(of: model.loggedIn) { model.syncLockScreen() }
        .onChange(of: model.late) { model.syncLockScreen() }
        .onChange(of: model.maintenance > 0) { model.syncLockScreen() }
    }

    /// 系统自带的液态玻璃底栏：按住可左右拖动切换
    private var tabs: some View {
        TabView(selection: Binding(get: { model.tab }, set: {
            if $0 != model.tab { Haptics.selection() } else { model.topTaps += 1 }
            if model.tab != $0 { model.tab = $0 }
            if model.sheet != nil { model.sheet = nil }
        })) {
            ForEach(Tab.allCases, id: \.self) { tab in
                ZStack {
                    Theme.bg.ignoresSafeArea()
                    tabPage(tab)
                }
                .tabItem {
                    Image(tab.icon)
                    Text(tab.title)
                }
                .tag(tab)
            }
        }
        .tint(Theme.blue)
    }

    @ViewBuilder private func tabPage(_ tab: Tab) -> some View {
        let space: CGFloat = 12
        switch tab {
        case .home: HomeView()
        case .cond: ConditionsView(bottomSpace: space)
        case .analysis: AnalysisView(bottomSpace: space)
        }
    }
}
