import SwiftUI

struct HomeView: View {
    @Environment(Model.self) private var model
    @Environment(\.colorScheme) private var scheme
    @State private var leaving = false
    var body: some View {
        VStack(spacing: 12) {
            header
            if model.loading || (model.offline && model.draws.isEmpty) {
                netState
            } else {
                content
            }
        }
        .task { await model.askNotification() }
        .confirmationDialog("退出登录？", isPresented: $leaving, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) { model.logout() }
        } message: { Text("收藏和筛选存在账号上，重新登录后都还在") }
    }

    private var content: some View {
        ScrollView {
            VStack(spacing: 12) {
                hero
                sums
                misses
            }
            .padding(.horizontal, 16).padding(.bottom, 16)
        }
        .scrollIndicators(.hidden)
        .refreshable { await model.pullRefresh() }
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

    /// 维护、断网和延迟时，开奖卡大小不变，里面换成状态说明
    private var hero: some View {
        Group {
            if model.maintenance > 0 {
                drawFace.hidden().overlay { maintenanceFace }
            } else if model.stalled {
                drawFace.hidden().overlay { offlineFace }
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

    /// 断网而且过了开奖时间：卡片大小不变，下面的和值和遗漏照常能看
    private var offlineFace: some View {
        VStack(spacing: 0) {
            Icon("ic-wifi-off", 40).foregroundStyle(Theme.muted)
            Text("网络连接失败").font(.system(size: 19, weight: .bold)).padding(.top, 12)
            Text("正在自动重连，连上后自动更新")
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
            accountMenu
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
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel("消息中心")
        }
        .frame(height: 60).padding(.horizontal, 16)
        .overlay { Text("无忧28").font(.system(size: 20, weight: .bold)).allowsHitTesting(false) }
    }

    /// 账号：看是哪个账号、外观跟随系统、退出登录
    private var accountMenu: some View {
        Menu {
            Section("账号 " + model.accountName) {
                Picker("外观", selection: Bindable(model).theme) {
                    Label("跟随系统", systemImage: "circle.lefthalf.filled").tag("auto")
                    Label("白天", systemImage: "sun.max").tag("light")
                    Label("黑夜", systemImage: "moon").tag("dark")
                }.pickerStyle(.menu)
            }
            Button(role: .destructive) { leaving = true } label: {
                Label("退出登录", systemImage: "rectangle.portrait.and.arrow.right")
            }
        } label: {
            Icon("ic-user", 20).foregroundStyle(Theme.ink)
                .frame(width: 42, height: 42)
                .card(21)
        }
        .accessibilityLabel("账号")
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
            HStack(spacing: 0) {
                ForEach(0..<4, id: \.self) { i in
                    Group {
                        if model.drawing, let reel = model.reel {
                            ReelBall(reel: reel, ball: i, value: shown[i])
                        } else {
                            Ball(text: model.waitingForDraw ? "" : "\(shown[i])", hot: i == 3, font: 27)
                        }
                    }.frame(maxWidth: .infinity)
                }
            }
            .frame(height: 62)
            .padding(.top, 14)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Theme.line)
                    if model.drawing {
                        TimelineView(.animation) { time in
                            let t = time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                            let w = g.size.width * 0.36
                            FlowFill().frame(width: w).offset(x: w * (-1 + 3.8 * t))
                        }
                    } else {
                        CountdownFill(countdown: model.countdown, width: g.size.width)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 6).padding(.horizontal, 20).padding(.top, 16)
        }
        .padding(.top, 18).padding(.bottom, 16)
    }

    /// 最近 30 期和值（3 行 × 10 个），最新一期是蓝球；点一下去分析这个和值
    private var sums: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 10), spacing: 12) {
            // 号码还在滚的时候先不放最新一期，停住以后再落进来
            ForEach(Array(model.draws.dropFirst(model.rolling == nil ? 0 : 1).prefix(30).enumerated()), id: \.element.id) { i, d in
                Button {
                    Haptics.selection()
                    model.analyse([d.sum])
                } label: {
                    Ball(text: "\(d.sum)", size: 32, hot: i == 0, font: 14)
                }
                .buttonStyle(PressStyle())
                .accessibilityLabel(i == 0 ? "最新一期和值 \(d.sum)" : "往前第 \(i) 期和值 \(d.sum)")
                .modifier(Landing(active: i == 0 && model.landed == d.issue))
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 8).padding(.vertical, 18)
        .card(30)
    }

    /// 0–27 的遗漏：百分比 = 当前遗漏 ÷ 赔率；按档位上色，点一下去分析
    private var misses: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("遗漏").font(.system(size: 17, weight: .bold)).padding(.horizontal, 4)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 12) {
                ForEach(model.shownMisses) { x in
                    let percent = Int((Double(x.current) / oddsValue([x.id]) * 100).rounded())
                    let tier = Tier.of(percent)
                    Button {
                        Haptics.selection()
                        model.analyse([x.id])
                    } label: {
                        VStack(spacing: 3) {
                            TierBall(text: String(format: "%02d", x.id), size: 40, tier: tier, font: 15)
                            Text("\(percent)%").font(.system(size: 11, weight: tier > 0 ? .heavy : .medium))
                                .foregroundStyle(tier > 0 ? Tier.text[tier] : Theme.muted)
                                .lineLimit(1).minimumScaleFactor(0.7)
                                .offset(x: 2.5)     // 「%」把数字挤到左边：往右挪四分之一个字，和上面的号码对齐（同网页版）
                        }
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityIdentifier("miss-\(x.id)")
                    .accessibilityLabel("和值 \(x.id)，遗漏 \(percent)%")
                }
            }
            .monospacedDigit()
        }
        .padding(.horizontal, 12).padding(.vertical, 14)
        .card(30)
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
            .frame(width: width * Double(max(0, Model.interval - seconds)) / Double(Model.interval))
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

/// 数字在球里一直滚，结果到了逐个停住（见 DrawReel）。球本身不重画，每帧只动里面的两个数字
struct ReelBall: View {
    let reel: DrawReel
    let ball: Int
    let value: Int
    private let size: CGFloat = 62
    var body: some View {
        let hot = ball == 3
        TimelineView(.animation) { time in
            let f = reel.frame(ball, value: value, at: time.date)
            let whole = Int(f.position.rounded(.down)), part = f.position - Double(whole)
            Ball(text: "", hot: hot, font: 27)
                .overlay {
                    ZStack {
                        number(whole, speed: f.speed).offset(y: part * size * 0.82)
                        number(whole + 1, speed: f.speed).offset(y: (part - 1) * size * 0.82)
                    }
                    .frame(width: size - 2, height: size - 2)
                    .foregroundStyle(hot ? Color.white : Theme.blue)
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0.04), .init(color: .black, location: 0.32),
                                                 .init(color: .black, location: 0.68), .init(color: .clear, location: 0.96)],
                                         startPoint: .top, endPoint: .bottom))
                    .clipShape(Circle())
                    .opacity(1 - f.speed * 0.022)
                }
                .scaleEffect(f.scale)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("开奖中")
        .accessibilityIdentifier("reel-\(ball)")
    }

    private func number(_ n: Int, speed: Double) -> some View {
        Text(String(n % DrawReel.count(ball))).font(.system(size: 27, weight: .bold)).monospacedDigit()
            .scaleEffect(y: 1 + speed * 0.012)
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
