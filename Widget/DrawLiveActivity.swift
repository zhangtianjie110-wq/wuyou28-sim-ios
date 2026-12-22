import ActivityKit
import SwiftUI
import WidgetKit

@main
struct Wuyou28LockBundle: WidgetBundle {
    var body: some Widget { DrawLiveActivity() }
}

private typealias DrawState = DrawActivityAttributes.ContentState

private func hex(_ v: UInt) -> Color {
    Color(red: Double((v >> 16) & 255) / 255, green: Double((v >> 8) & 255) / 255, blue: Double(v & 255) / 255)
}
private func adaptive(_ light: UInt, _ dark: UInt) -> Color {
    Color(uiColor: UIColor { t in
        let v = t.userInterfaceStyle == .dark ? dark : light
        return UIColor(red: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                       blue: CGFloat(v & 255) / 255, alpha: 1)
    })
}
private let ink = adaptive(0x14151a, 0xf2f3f5)
private let muted = adaptive(0x4f5563, 0xb4b9c6)
private let glass = adaptive(0xf5f7fb, 0x1a1d25)      // 半透明，和旁边的音乐卡片一样透出壁纸
private let ballFace = adaptive(0xffffff, 0xeef1f7)
private let staleBall = adaptive(0x7f8796, 0x6d7483)
private let islandMuted = hex(0xa6a9b2)
private let orange = hex(0xe8850c)

/// 普通号码白球蓝字，和值蓝球白字；数据过期后和值球变灰
private struct LockBall: View {
    enum Kind { case number, sum, staleSum }
    let value: Int?
    let size: CGFloat
    var kind = Kind.number
    var face = ballFace
    var body: some View {
        ZStack {
            switch kind {
            case .number: Circle().fill(face)
            case .sum: Circle().fill(LinearGradient(colors: [hex(0x2f80f5), hex(0x0a5fe0)], startPoint: .top, endPoint: .bottom))
            case .staleSum: Circle().fill(staleBall)
            }
            Text(value.map(String.init) ?? "-").font(.system(size: size * 0.43, weight: .bold))
                .foregroundStyle(kind == .number ? hex(0x0a5fe0) : .white)
        }
        .frame(width: size, height: size)
    }
}

/// 倒计时由系统自己走，不需要 App 一直刷新；到点后停在 0:00
private struct Countdown: View {
    let state: DrawState
    var size: CGFloat
    var color: Color
    /// 系统的倒计时文字会占满宽度，先用同样位数的字占位，两边才能对齐
    private var widest: String {
        let total = state.nextAt.timeIntervalSince(state.openedAt)
        return total >= 3600 ? "0:00:00" : total >= 600 ? "00:00" : "0:00"
    }
    var body: some View {
        Text(widest).hidden()
            .overlay(alignment: .trailing) {
                Text(timerInterval: state.openedAt...max(state.nextAt, state.openedAt), countsDown: true)
                    .multilineTextAlignment(.trailing)
                    .foregroundStyle(color)
            }
            .font(.system(size: size, weight: .bold)).monospacedDigit()
            .lineLimit(1).fixedSize()
    }
}

private struct NextDraw: View {
    let state: DrawState
    var caption: Color
    var color: Color
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("下期").font(.system(size: 14, weight: .medium)).foregroundStyle(caption)
            Countdown(state: state, size: 17, color: color)
        }
        .fixedSize()
    }
}

private struct DrawProgress: View {
    let state: DrawState
    var body: some View {
        ProgressView(timerInterval: state.openedAt...max(state.nextAt, state.openedAt), countsDown: false) {
            EmptyView()
        } currentValueLabel: {
            EmptyView()
        }
        .progressViewStyle(.linear).tint(hex(0x2f80f5))
    }
}

/// 四个球平均排开：第一个球贴左边，和值球贴右边，和上面一行文字对齐
private struct Balls: View {
    let state: DrawState
    var size: CGFloat
    var face = ballFace
    private var sum: Int { state.digits.reduce(0, +) }
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                LockBall(value: i < state.digits.count ? state.digits[i] : nil, size: size, face: face)
                Spacer(minLength: 0)
            }
            LockBall(value: sum, size: size, kind: state.phase == .stale ? .staleSum : .sum)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("号码 \(state.digits.map(String.init).joined(separator: "、"))，和值 \(sum)")
    }
}

private struct LockScreenView: View {
    let state: DrawState
    var body: some View {
        VStack(spacing: 14) {
            switch state.phase {
            case .normal, .stale:
                HStack(alignment: .firstTextBaseline) {
                    Text("第 \(String(state.issue)) 期").font(.system(size: 14, weight: .bold)).foregroundStyle(ink)
                    Spacer()
                    if state.phase == .normal {
                        NextDraw(state: state, caption: muted, color: ink)
                    } else {
                        Text("打开 App 查看最新").font(.system(size: 14, weight: .medium)).foregroundStyle(muted)
                    }
                }
                .frame(height: 18)
                Balls(state: state, size: 52)
                if state.phase == .normal { DrawProgress(state: state) }
            case .late:
                Image(systemName: "clock").font(.system(size: 30)).foregroundStyle(orange)
                Text("开奖结果延迟").font(.system(size: 18, weight: .bold)).foregroundStyle(ink)
                Text("第 \(String(state.issue + 1)) 期 · 出结果后自动更新").font(.system(size: 13)).foregroundStyle(muted)
            case .maintenance:
                HStack(spacing: 7) {
                    Image(systemName: "wrench").font(.system(size: 22)).foregroundStyle(orange)
                    Text("系统维护中").font(.system(size: 18, weight: .bold)).foregroundStyle(ink)
                }
                Text("\(state.resume) 恢复开奖").font(.system(size: 13)).foregroundStyle(muted)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(18)
        // 底色画在卡片里，和文字用同一个深浅色；交给系统画的话，两边可能一个深一个浅，字看不清
        .background(glass.opacity(0.75))
    }
}

struct DrawLiveActivity: Widget {
    private func displayState(_ context: ActivityViewContext<DrawActivityAttributes>) -> DrawState {
        var state = context.state
        // 锁屏期间 App 不能联网，服务器也不推送，过了时间只说明锁屏没刷新，不代表开奖延迟
        if context.isStale && state.phase == .normal { state.phase = .stale }
        return state
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DrawActivityAttributes.self) { context in
            LockScreenView(state: displayState(context))
                .activityBackgroundTint(.clear)
                .activitySystemActionForegroundColor(ink)
        } dynamicIsland: { context in
            let state = displayState(context)
            let sum = LockBall(value: state.digits.reduce(0, +), size: 24, kind: state.phase == .stale ? .staleSum : .sum)
            // 灵动岛底色永远是黑的
            return DynamicIsland {
                // 三个区域左右留白一样，球才能和上面的文字对齐
                DynamicIslandExpandedRegion(.leading) {
                    Text("第 \(String(state.issue)) 期").font(.system(size: 14, weight: .bold)).foregroundStyle(.white)
                        .lineLimit(1).fixedSize().frame(height: 22).padding(.leading, 8)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Group {
                        if state.phase == .normal {
                            NextDraw(state: state, caption: islandMuted, color: .white)
                        } else if state.phase == .stale {
                            Text("待更新").font(.system(size: 14, weight: .medium)).foregroundStyle(islandMuted)
                        }
                    }
                    .frame(height: 22).padding(.trailing, 8)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    switch state.phase {
                    case .normal, .stale:
                        VStack(spacing: state.phase == .normal ? 14 : 10) {
                            Balls(state: state, size: 48, face: .white)
                            if state.phase == .normal {
                                DrawProgress(state: state)
                            } else {
                                Text("打开 App 查看最新").font(.system(size: 14, weight: .medium)).foregroundStyle(islandMuted)
                            }
                        }
                        .padding(.horizontal, 8).padding(.top, 6)
                    case .late:
                        Label("开奖结果延迟", systemImage: "clock").font(.system(size: 16, weight: .bold)).foregroundStyle(orange)
                    case .maintenance:
                        Label("系统维护中 · \(state.resume) 恢复开奖", systemImage: "wrench")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(orange)
                    }
                }
            } compactLeading: {
                sum
            } compactTrailing: {
                switch state.phase {
                case .normal: Countdown(state: state, size: 15, color: hex(0x6aa7ff))
                case .stale: Text("待更新").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(islandMuted)
                case .late: Image(systemName: "clock").foregroundStyle(orange)
                case .maintenance: Image(systemName: "wrench").foregroundStyle(orange)
                }
            } minimal: {
                sum
            }
        }
    }
}
