import SwiftUI

extension Color {
    init(_ light: UInt, _ dark: UInt, alpha: Double = 1) {
        self.init(uiColor: UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                           blue: CGFloat(v & 255) / 255, alpha: alpha)
        })
    }
}

enum Theme {
    static let bg = Color(0xe8e8e9, 0x0f1013)
    static let ink = Color(0x14151a, 0xf2f3f5)
    static let muted = Color(0x646a78, 0xa3a8b6)
    static let blue = Color(0x0a5fe0, 0x5a9dff)
    static let white = Color(0xffffff, 0x363944)
    static let line = Color(0x1e2337, 0xffffff, alpha: 0.09)
    static let blueFill = LinearGradient(colors: [Color(0x3f8bf8, 0x3f8bf8), Color(0x0a5fe0, 0x0a5fe0)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// 字体跟着系统的文字大小放大，最多 1.2 倍（再大就放不下固定高度的卡片）；系统是默认或更小时和原来完全一样
private struct ScaledFont: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1
    let size: CGFloat
    let weight: Font.Weight
    func body(content: Content) -> some View {
        content.font(.system(size: size * min(1.2, max(1, scale)), weight: weight))
    }
}
extension View {
    func scaledFont(_ size: CGFloat, _ weight: Font.Weight = .regular) -> some View { modifier(ScaledFont(size: size, weight: weight)) }
}

/// 预览版里的白色玻璃卡片
struct Card: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    var radius: CGFloat
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        let base = dark ? Color(red: 54 / 255, green: 57 / 255, blue: 68 / 255) : Color.white
        content.background {
            shape.fill(LinearGradient(colors: [base.opacity(dark ? 0.62 : 0.72), base.opacity(dark ? 0.34 : 0.36), base.opacity(dark ? 0.48 : 0.56)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(dark ? 0.35 : 0.10), radius: 14, y: 12)
            shape.strokeBorder(Color.white.opacity(dark ? 0.10 : 0.95), lineWidth: 1.2)
        }
    }
}
extension View {
    func card(_ radius: CGFloat = 30) -> some View { modifier(Card(radius: radius)) }
}

struct Ball: View {
    let text: String
    var size: CGFloat = 62
    var hot = false
    var font: CGFloat = 0
    var body: some View {
        ZStack {
            if hot {
                Circle().fill(LinearGradient(colors: [Color(0x2f80f5, 0x2f80f5), Color(0x0a5fe0, 0x0a5fe0)], startPoint: .top, endPoint: .bottom))
                Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: UnitPoint(x: 0.32, y: 0.22), startRadius: 0, endRadius: size * 0.36))
                Circle().strokeBorder(.white.opacity(0.5), lineWidth: 1)
            } else {
                Circle().fill(RadialGradient(colors: [Theme.white, Theme.white.opacity(0.88), Color(0xd0d4de, 0x23252d, alpha: 0.6), Theme.white],
                                             center: UnitPoint(x: 0.32, y: 0.24), startRadius: 0, endRadius: size * 0.9))
                Circle().strokeBorder(Theme.white, lineWidth: 1)
            }
            Text(text).font(.system(size: font > 0 ? font : size * 0.42, weight: .bold)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 2)
                .foregroundStyle(hot ? Color.white : Theme.blue)
        }
        .frame(width: size, height: size)
        .shadow(color: hot ? Color(0x0a5fe0, 0x0a5fe0, alpha: 0.28) : .black.opacity(0.13), radius: hot ? 7 : 6, y: hot ? 6 : 5)
    }
}

struct BigButton: View {
    let title: String
    var height: CGFloat = 54
    var busy: String? = nil             // 正在处理时显示的文字，按钮里会转一个白色小圈
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy != nil { ProgressView().tint(.white) }
                Text(busy ?? title)
            }
            .scaledFont(16, .bold).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: height)
                .background(Theme.blueFill, in: Capsule())
                .overlay(Capsule().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                .shadow(color: Color(0x0a5fe0, 0x0a5fe0, alpha: 0.24), radius: 9, y: 8)
        }.buttonStyle(PressStyle())
        .allowsHitTesting(busy == nil)
    }
}

struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
            // 手指一按下就唤醒震动马达，松手时的反馈不会慢半拍
            .onChange(of: configuration.isPressed) { _, pressed in if pressed { Haptics.prepare() } }
    }
}

/// 震动反馈：复用同一组发生器，每次用完立刻 prepare 下一次，避免第一下延迟
@MainActor
enum Haptics {
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let lightGenerator = UIImpactFeedbackGenerator(style: .light)
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    static func selection() { selectionGenerator.selectionChanged(); selectionGenerator.prepare() }
    static func light() { lightGenerator.impactOccurred(); lightGenerator.prepare() }
    static func success() { notificationGenerator.notificationOccurred(.success); notificationGenerator.prepare() }
    static func prepare() { selectionGenerator.prepare(); lightGenerator.prepare() }
}

struct PillLabel: View {
    let text: String
    var body: some View {
        HStack(spacing: 5) {
            Text(text).scaledFont(13, .bold).foregroundStyle(Theme.ink)
            Image(systemName: "chevron.down").scaledFont(10, .heavy).foregroundStyle(Theme.blue)
        }
        .padding(.leading, 15).padding(.trailing, 13).frame(height: 34)
        .background(Theme.white, in: Capsule())
        .shadow(color: .black.opacity(0.10), radius: 5, y: 3)
    }
}

/// 预览版用的线条图标
struct Icon: View {
    let name: String
    var size: CGFloat = 20
    init(_ name: String, _ size: CGFloat = 20) { self.name = name; self.size = size }
    var body: some View {
        Image(name).resizable().scaledToFit().frame(width: size, height: size)
    }
}

struct RoundButton: View {
    let icon: String
    var active = false
    var flip = false
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Icon(icon, 20).scaleEffect(x: 1, y: flip ? -1 : 1).foregroundStyle(active ? Color.white : Theme.ink)
                .frame(width: 42, height: 42)
                .background { if active { Circle().fill(Theme.blueFill) } }
                .card(21)
        }.buttonStyle(PressStyle())
    }
}

/// 一级页面的大标题
struct PageTitle: View {
    let title: String
    var icon: String?
    var active = false
    var label = ""              // 旁白读的按钮名字
    var action: () -> Void = {}
    var body: some View {
        HStack {
            Text(title).scaledFont(28, .heavy)
            Spacer()
            if let icon { RoundButton(icon: icon, active: active, action: action).accessibilityLabel(label) }
        }
        .padding(.horizontal, 4).frame(height: 56)
    }
}

/// 二级页面的返回栏
struct BackBar<Trailing: View>: View {
    let title: String
    let back: () -> Void
    @ViewBuilder var trailing: () -> Trailing
    var body: some View {
        ZStack {
            Text(title).scaledFont(20, .bold)
            HStack {
                RoundButton(icon: "ic-chevron-left", action: back).accessibilityLabel("返回")
                Spacer()
                trailing()
            }
        }
        .padding(.horizontal, 16).frame(height: 60)
    }
}

struct SegmentBar: View {
    let items: [String]
    let selected: Int
    let pick: (Int) -> Void
    @Namespace private var space
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { i in
                let on = selected == i
                Button {
                    withAnimation(.spring(duration: 0.3)) { pick(i) }
                    Haptics.selection()
                } label: {
                    Text(items[i])
                        .scaledFont(13, on ? .bold : .regular)
                        .foregroundStyle(on ? Theme.blue : Theme.ink)
                        .frame(maxWidth: .infinity).frame(height: 32)
                        .background {
                            if on {
                                Capsule().fill(Theme.white).shadow(color: .black.opacity(0.10), radius: 4, y: 2)
                                    .matchedGeometryEffect(id: "on", in: space)
                            }
                        }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4).card(22)
    }
}

/// 暂无内容
struct EmptyState: View {
    let icon: String
    let title: String
    let sub: String
    var body: some View {
        VStack(spacing: 12) {
            Icon(icon, 40).foregroundStyle(Theme.muted)
            Text(title).scaledFont(19, .bold).padding(.top, 4)
            Text(sub).scaledFont(13).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// 从屏幕左边缘往右滑返回
struct SwipeBack: ViewModifier {
    static let edge: CGFloat = 28
    let action: () -> Void
    @GestureState(resetTransaction: Transaction(animation: .easeOut(duration: 0.2))) private var offset: CGFloat = 0
    @State private var width: CGFloat = 390
    func body(content: Content) -> some View {
        content
            .offset(x: offset)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }, action: { width = $0 })
            .simultaneousGesture(
                DragGesture(minimumDistance: 10, coordinateSpace: .global)
                    .updating($offset) { value, distance, _ in
                        guard value.startLocation.x < Self.edge else { return }
                        guard distance > 0 || value.translation.width > abs(value.translation.height) else { return }
                        distance = min(width, max(0, value.translation.width))
                    }
                    .onEnded { v in
                        guard v.startLocation.x < Self.edge, v.translation.width > abs(v.translation.height) else { return }
                        if v.translation.width > width / 3 || (v.translation.width > 40 && v.velocity.width > 500) {
                            action()
                        }
                    }
            )
    }
}
extension View {
    func swipeBack(_ action: @escaping () -> Void) -> some View { modifier(SwipeBack(action: action)) }
}


/// 四档颜色：100% 以内白、100–200% 蓝、200–300% 橙、300% 以上红（百分比 = 遗漏或间隔 ÷ 赔率）
enum Tier {
    static func of(_ percent: Int) -> Int { percent >= 300 ? 3 : percent >= 200 ? 2 : percent >= 100 ? 1 : 0 }
    static func color(_ percent: Int) -> Color { text[of(percent)] }
    static let text = [Theme.ink, Theme.blue, Color(0xf08a00, 0xffb34d), Color(0xe5362c, 0xff7a72)]
    static let fills: [[Color]] = [[], [Color(0x2f80f5, 0x2f80f5), Color(0x0a5fe0, 0x0a5fe0)],
                                   [Color(0xffa733, 0xffa733), Color(0xf08a00, 0xf08a00)],
                                   [Color(0xf2635b, 0xf2635b), Color(0xe5362c, 0xe5362c)]]
    static let glow = [Color.black.opacity(0.13), Color(0x0a5fe0, 0x0a5fe0, alpha: 0.28),
                       Color(0xf08a00, 0xf08a00, alpha: 0.30), Color(0xe5362c, 0xe5362c, alpha: 0.30)]
}

/// 按档位上色的号码球；第 0 档就是白球
struct TierBall: View {
    let text: String
    var size: CGFloat = 38
    let tier: Int
    var font: CGFloat = 0
    var body: some View {
        if tier == 0 {
            Ball(text: text, size: size, font: font)
        } else {
            ZStack {
                Circle().fill(LinearGradient(colors: Tier.fills[tier], startPoint: .top, endPoint: .bottom))
                Circle().fill(RadialGradient(colors: [.white.opacity(0.55), .white.opacity(0)], center: UnitPoint(x: 0.32, y: 0.22), startRadius: 0, endRadius: size * 0.36))
                Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1)
                Text(text).font(.system(size: font > 0 ? font : size * 0.42, weight: .bold)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 2)
                    .foregroundStyle(.white)
            }
            .frame(width: size, height: size)
            .shadow(color: Tier.glow[tier], radius: size / 6, y: size / 9)
        }
    }
}
