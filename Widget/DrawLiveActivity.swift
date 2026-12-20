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
private let muted = adaptive(0x646a78, 0xa3a8b6)
private let blue = adaptive(0x0a5fe0, 0x5a9dff)
private let page = adaptive(0xe8e8e9, 0x1b1d23)
private let ballFace = adaptive(0xffffff, 0x363944)
private let orange = hex(0xe8850c)

/// 和首页一样的号码球：普通号码白球蓝字，和值蓝球白字
private struct LockBall: View {
    let text: String
    let size: CGFloat
    var hot = false
    var face = ballFace
    var number = blue
    var body: some View {
        ZStack {
            if hot {
                Circle().fill(LinearGradient(colors: [hex(0x2f80f5), hex(0x0a5fe0)], startPoint: .top, endPoint: .bottom))
                Circle().strokeBorder(.white.opacity(0.45), lineWidth: 1)
            } else {
                Circle().fill(face)
            }
            Text(text).font(.system(size: size * 0.42, weight: .bold)).monospacedDigit()
                .foregroundStyle(hot ? Color.white : number)
        }
        .frame(width: size, height: size)
    }
}

/// 倒计时由系统自己走，不需要 App 一直刷新
private struct Countdown: View {
    let state: DrawState
    var size: CGFloat
    var color: Color
    var body: some View {
        Text(timerInterval: state.openedAt...max(state.nextAt, state.openedAt), countsDown: true)
            .font(.system(size: size, weight: .bold)).monospacedDigit()
            .multilineTextAlignment(.trailing)
            .foregroundStyle(color)
    }
}

private struct Balls: View {
    let digits: [Int]
    var size: CGFloat
    var labels = true
    var face = ballFace
    var number = blue
    var caption = muted
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<4, id: \.self) { i in
                VStack(spacing: 4) {
                    LockBall(text: i == 3 ? "\(digits.reduce(0, +))" : i < digits.count ? "\(digits[i])" : "-",
                             size: size, hot: i == 3, face: face, number: number)
                    if labels {
                        Text(i == 3 ? "和值" : "号码 \(i + 1)").font(.system(size: 10.5)).foregroundStyle(caption)
                    }
                }
                .frame(maxWidth: .infinity)
            }
        }
    }
}

private struct LockScreenView: View {
    let state: DrawState
    var body: some View {
        VStack(spacing: 10) {
            switch state.phase {
            case .normal:
                HStack(alignment: .firstTextBaseline) {
                    Text("第 \(String(state.issue)) 期").font(.system(size: 13.5, weight: .bold)).foregroundStyle(ink)
                    Spacer()
                    Text("下期").font(.system(size: 13)).foregroundStyle(muted)
                    Countdown(state: state, size: 18, color: ink).frame(width: 52)
                }
                Balls(digits: state.digits, size: 46)
                ProgressView(timerInterval: state.openedAt...max(state.nextAt, state.openedAt), countsDown: false) {
                    EmptyView()
                } currentValueLabel: {
                    EmptyView()
                }
                .progressViewStyle(.linear).tint(blue)
            case .stale:
                HStack(alignment: .firstTextBaseline) {
                    Text("第 \(String(state.issue)) 期").font(.system(size: 13.5, weight: .bold)).foregroundStyle(ink)
                    Spacer()
                    Text("打开 App 查看最新").font(.system(size: 13)).foregroundStyle(muted)
                }
                Balls(digits: state.digits, size: 46)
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
        .padding(.horizontal, 18).padding(.vertical, 14)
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
                .activityBackgroundTint(page.opacity(0.92))
                .activitySystemActionForegroundColor(ink)
        } dynamicIsland: { context in
            let state = displayState(context)
            let sum = "\(state.digits.reduce(0, +))"
            // 灵动岛底色永远是黑的
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Text("第 \(String(state.issue)) 期").font(.system(size: 13, weight: .bold)).foregroundStyle(.white)
                        .lineLimit(1).fixedSize().padding(.leading, 6)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if state.phase == .normal {
                        Countdown(state: state, size: 18, color: hex(0x5a9dff)).frame(width: 56).padding(.trailing, 4)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    switch state.phase {
                    case .normal:
                        Balls(digits: state.digits, size: 42, face: .white, number: hex(0x0a5fe0), caption: .white.opacity(0.65))
                            .padding(.top, 4)
                    case .stale:
                        VStack(spacing: 6) {
                            Balls(digits: state.digits, size: 42, face: .white, number: hex(0x0a5fe0), caption: .white.opacity(0.65))
                            Text("打开 App 查看最新").font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                        }
                        .padding(.top, 4)
                    case .late:
                        Label("开奖结果延迟", systemImage: "clock").font(.system(size: 16, weight: .bold)).foregroundStyle(orange)
                    case .maintenance:
                        Label("系统维护中 · \(state.resume) 恢复开奖", systemImage: "wrench")
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(orange)
                    }
                }
            } compactLeading: {
                LockBall(text: sum, size: 24, hot: true)
            } compactTrailing: {
                switch state.phase {
                case .normal: Countdown(state: state, size: 14, color: hex(0x5a9dff)).frame(width: 42)
                case .stale: Text("待更新").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.65))
                case .late: Image(systemName: "clock").foregroundStyle(orange)
                case .maintenance: Image(systemName: "wrench").foregroundStyle(orange)
                }
            } minimal: {
                LockBall(text: sum, size: 22, hot: true)
            }
        }
    }
}
