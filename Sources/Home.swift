import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var model: Model
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        VStack(spacing: 12) {
            header
            if model.offline || model.loading {
                netState
            } else {
                content
            }
        }
        .task { await model.askNotification() }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: 12) {
                hero
                records
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .scrollClipDisabled()
        .zIndex(-1)
        // 只裁掉顶部（留 10 点给阴影），其它方向不裁。用矩形裁剪代替 mask，滚动时不用每帧离屏渲染
        .clipShape(TopEdgeClip(overflow: 10))
    }

    /// 加载中 / 断网：没有卡片，居中放在页面背景上
    private var netState: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                if model.offline {
                    Icon("ic-wifi-off", 48).foregroundStyle(Theme.muted)
                    Text("网络连接失败").font(.system(size: 19, weight: .bold)).padding(.top, 20)
                    Text("请检查网络后再试").font(.system(size: 13)).foregroundStyle(Theme.muted)
                        .padding(.top, 10).padding(.bottom, 26)
                    Button { model.retry() } label: {
                        Text("重新加载").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.blue)
                            .padding(.horizontal, 28).frame(height: 44).card(22)
                    }.buttonStyle(PressStyle())
                } else {
                    ProgressView().controlSize(.large)
                    Text("加载中").font(.system(size: 13)).foregroundStyle(Theme.muted).padding(.top, 14)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.top, geo.size.height * 0.25)
        }
    }

    /// 维护和延迟时，开奖卡大小不变，里面换成状态说明
    private var hero: some View {
        Group {
            if model.maintenance > 0 {
                drawFace.hidden().overlay { maintenanceFace }
            } else if model.late {
                drawFace.hidden().overlay { lateFace }
            } else {
                drawFace
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .card(30)
    }

    private var maintenanceFace: some View {
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Icon("ic-wrench", 18).foregroundStyle(Color(0xe8850c, 0xe8850c))
                Text("系统维护中").font(.system(size: 15, weight: .bold))
            }
            Text(String(format: "%02d:%02d", model.maintenance / 60, model.maintenance % 60))
                .font(.system(size: 52, weight: .bold)).monospacedDigit().foregroundStyle(Theme.blue)
                .padding(.top, 8).padding(.bottom, 2)
            Text("\(model.maintenanceEnd) 恢复开奖").font(.system(size: 13)).foregroundStyle(Theme.muted)
        }
    }

    private var lateFace: some View {
        VStack(spacing: 0) {
            Icon("ic-clock", 40).foregroundStyle(Color(0xe8850c, 0xe8850c))
            Text("开奖结果延迟").font(.system(size: 19, weight: .bold)).padding(.top, 12)
            Text("第 \(String((model.draws.first?.issue ?? 0) + 1)) 期 · 出结果后自动更新")
                .font(.system(size: 13)).foregroundStyle(Theme.muted).padding(.top, 8)
        }
    }

    private var header: some View {
        HStack {
            // 白天 / 黑夜切换
            Button {
                Haptics.selection()
                model.theme = scheme == .dark ? "light" : "dark"
            } label: {
                Icon(scheme == .dark ? "ic-moon" : "ic-sun", 20)
                    .frame(width: 42, height: 42)
                    .card(21)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(scheme == .dark ? "切换到白天" : "切换到黑夜")
            Spacer()
            Text("无忧28").font(.system(size: 20, weight: .bold))
            Spacer()
            Button { model.go(.messages) } label: {
                Icon("ic-bell", 20)
                    .frame(width: 42, height: 42)
                    .card(21)
                    .overlay(alignment: .topTrailing) {
                        let unread = model.messages.filter(\.unread).count
                        if unread > 0 {
                            Text("\(min(unread, 99))").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                                .frame(minWidth: 17, minHeight: 17).background(Color(0xff3b30, 0xff453a), in: Capsule())
                                .offset(x: 3, y: -3)
                        }
                    }
            }.buttonStyle(PressStyle())
        }
        .frame(height: 60).padding(.horizontal, 16)
    }

    private var drawFace: some View {
        let last = model.draws[0]
        let shown = last.digits + [last.sum]
        return VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text("第 \(String(model.waitingForDraw ? last.issue + 1 : last.issue)) 期").font(.system(size: 13.5, weight: .bold))
                Spacer()
                if model.drawing {
                    HStack(spacing: 7) {
                        PulsingDot()
                        Text("开奖中").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.blue)
                    }
                } else {
                    Text("下期").font(.system(size: 13)).foregroundStyle(Theme.muted)
                    CountdownText(countdown: model.countdown)
                }
            }
            .padding(.horizontal, 20).frame(height: 22)
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(0..<4, id: \.self) { i in
                        VStack(spacing: 8) {
                            if model.waitingForDraw {
                                Ball(text: "", hot: i == 3, font: 27)
                            } else if model.rolling?.issue == last.issue {
                                RollingBall(text: "\(shown[i])", hot: i == 3,
                                            distance: g.size.width / 4 * (Double(i) + 0.5) + 39,
                                            delay: Double(3 - i) * Model.rollStagger)
                            } else {
                                Ball(text: "\(shown[i])", hot: i == 3, font: 27)
                            }
                            Text(i == 3 ? "和值" : "号码 \(i + 1)").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                        }.frame(maxWidth: .infinity)
                    }
                }
            }
            .frame(height: 84)
            .padding(.top, 14)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    if model.drawing {
                        TimelineView(.animation) { time in
                            let t = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                            let w = g.size.width * 0.36
                            flowFill.frame(width: w).offset(x: w * (-1 + 3.8 * t))
                        }
                    } else {
                        CountdownFill(countdown: model.countdown, width: g.size.width)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 6).padding(.horizontal, 20).padding(.top, 18)
        }
        .padding(.top, 18).padding(.bottom, 16)
    }

    private var flowFill: some View { FlowFill() }

    private var records: some View {
        LazyVStack(spacing: 0) {
            HStack {
                Text("开奖记录").font(.system(size: 17, weight: .bold))
                Spacer()
                Button { model.open(.period) } label: {
                    PillLabel(text: "最近 \(model.period) 期")
                }.buttonStyle(PressStyle())
            }.frame(height: 48)
            row(issue: { Text("期号") }, numbers: { Text("号码") }, sum: { Text("和值") }, form: { Text("形态") })
                .font(.system(size: 11)).foregroundStyle(Theme.muted).frame(height: 32)
            ForEach(model.draws.prefix(model.period)) { d in
                VStack(spacing: 0) {
                    Theme.line.frame(height: 1)
                    row(issue: {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(String(d.issue)).font(.system(size: 15, weight: .bold))
                            Text(d.time).font(.system(size: 12)).foregroundStyle(Theme.muted)
                        }
                    }, numbers: {
                        HStack(spacing: 10) {
                            ForEach(0..<3, id: \.self) { Ball(text: "\(d.digits[$0])", size: 32, font: 15) }
                        }
                    }, sum: {
                        Ball(text: "\(d.sum)", size: 36, hot: true, font: 16)
                    }, form: {
                        Text(d.form).font(.system(size: 12)).foregroundStyle(Theme.muted)
                    })
                    .frame(height: 57)
                }
                .monospacedDigit()
                .modifier(Landing(active: model.landed == d.issue))
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
        .card(32)
    }

    private func row<A: View, B: View, C: View, D: View>(@ViewBuilder issue: () -> A, @ViewBuilder numbers: () -> B,
                                                          @ViewBuilder sum: () -> C, @ViewBuilder form: () -> D) -> some View {
        HStack(spacing: 0) {
            issue().frame(width: 96, alignment: .leading)
            numbers().frame(maxWidth: .infinity)
            sum().frame(width: 46)
            form().frame(width: 40, alignment: .trailing)
        }
    }
}

/// 只在顶边往上 overflow 处裁剪，左右和下方放开（等同原来的 mask + ignoresSafeArea）
struct TopEdgeClip: Shape {
    let overflow: CGFloat
    func path(in rect: CGRect) -> Path {
        let open: CGFloat = 10_000
        return Path(CGRect(x: rect.minX - open, y: rect.minY - overflow,
                           width: rect.width + open * 2, height: rect.height + overflow + open))
    }
}

struct FlowFill: View {
    var body: some View {
        Capsule().fill(LinearGradient(colors: [Color(0x6ea8ff, 0x6ea8ff), Theme.blue], startPoint: .leading, endPoint: .trailing))
    }
}

/// 只有这两个小视图订阅倒计时：每秒跳动时不会让整个首页和其它页面重算
struct CountdownText: View {
    @ObservedObject var countdown: Countdown
    var body: some View {
        Text(String(format: "%02d:%02d", countdown.seconds / 60, countdown.seconds % 60))
            .font(.system(size: 18, weight: .bold)).monospacedDigit()
    }
}

/// 进度条跟着真实时间匀速往前走，不再一秒一跳：每次跳秒后，用 1 秒匀速走到下一秒的位置；
/// 换期等大跳变直接到位
struct CountdownFill: View {
    @ObservedObject var countdown: Countdown
    let width: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Int?
    var body: some View {
        let seconds = shown ?? countdown.seconds
        FlowFill()
            .frame(width: width * Double(Model.interval - seconds) / Double(Model.interval))
            .onChange(of: countdown.seconds, initial: true) { old, new in
                if !reduceMotion && old - new == 1 && shown != nil && new > 0 {
                    // 上一段动画的终点就是当前秒，接着匀速走向下一秒，速度不断档
                    withAnimation(.linear(duration: 1)) { shown = new - 1 }
                } else {
                    var still = Transaction()
                    still.disablesAnimations = true
                    withTransaction(still) { shown = new }
                }
            }
    }
}

struct PulsingDot: View {
    @State private var faded = false
    var body: some View {
        Circle().fill(Theme.blue).frame(width: 6, height: 6).opacity(faded ? 0.3 : 1)
            .onAppear { withAnimation(.easeInOut(duration: 0.5).repeatForever(autoreverses: true)) { faded = true } }
    }
}

/// 从卡片左边滚进自己的位置
struct RollingBall: View {
    let text: String
    let hot: Bool
    let distance: Double
    let delay: Double
    @State private var arrived = false
    var body: some View {
        Ball(text: text, hot: hot, font: 27)
            .rotationEffect(.radians(arrived ? 0 : -distance / 31))
            .offset(x: arrived ? 0 : -distance)
            .onAppear { withAnimation(.timingCurve(0.22, 0.7, 0.3, 1, duration: Model.rollDuration).delay(delay)) { arrived = true } }
    }
}

/// 新一期记录从上方落下，蓝色底色慢慢褪掉
struct Landing: ViewModifier {
    let active: Bool
    @State private var settled = false
    @State private var faded = false
    func body(content: Content) -> some View {
        content
            .background(Color(0x0a5fe0, 0x5a9dff).opacity(active && !faded ? 0.14 : 0))
            .opacity(active && !settled ? 0 : 1)
            .offset(y: active && !settled ? -14 : 0)
            .onAppear { if active { run() } }
            .onChange(of: active) { _, on in if on { run() } else { settled = false; faded = false } }
    }
    private func run() {
        withAnimation(.easeOut(duration: 0.6)) { settled = true }
        withAnimation(.easeOut(duration: 0.9).delay(0.6)) { faded = true }
    }
}
