import SwiftUI

/// 分析页柱状图，样子和网页版走势图（chart.js、desktop.css 的 .gc-*）一样：柱子、刻度、横线、底部文字、浮窗的尺寸和颜色都照着它。
/// 长按（或慢慢拖）后左右滑动查看，跟着手指出白卡（倍数、次数、间隔、时间）；
/// 松手 1.5 秒后白卡淡出；快划滚动看更早的；轻点看那一次
struct GapChart: View {
    let stats: Stats
    let shown: Int
    let odds: Double                    // 1 倍 = 赔率这么多期
    let latest: Int                     // 最新一期的期号，用来推出每一次开出在哪一期
    let time: (Int) -> String?          // 期号 → 开奖时间，没取到是 nil
    private let timesLoaded: Int        // 取到了多少期的时间：变了就重画，白卡上的「…」换成时间
    private let needTime: (Int, [Int]) async -> Void
    @State private var hide: Task<Void, Never>?
    @State private var fading = false

    @State private var back: CGFloat = 0            // 从最右端（当前）往回滚了多远
    @State private var selected: Int?
    @State private var touch: Touch?
    @State private var hold: Task<Void, Never>?     // 长按
    @State private var coast: Task<Void, Never>?    // 惯性滚动结束后收尾
    @State private var glide: Glide?                // 正在惯性滚动
    @State private var drift: Drift?                // 拖到边上自动翻

    private enum Kind { case pan, scrub }
    /// 惯性滚动按时间算位置（每毫秒速度乘 0.994），跟着屏幕刷新逐帧画，不靠 16ms 定时器，120Hz 屏也不抖
    private struct Glide {
        static let decay = 0.994
        let start: Date
        let from: CGFloat
        let speed: CGFloat              // 每毫秒多少点
        let limit: CGFloat              // 最多能往回滚多远
        var duration: Double {          // 毫秒，速度降到 0.02 以下就停
            abs(speed) <= 0.02 ? 0 : log(0.02 / Double(abs(speed))) / log(Self.decay)
        }
        func position(at date: Date) -> CGFloat {
            let ms = min(duration, max(0, date.timeIntervalSince(start) * 1000))
            return max(0, min(limit, from + speed * CGFloat((1 - pow(Self.decay, ms)) / -log(Self.decay))))
        }
    }
    /// 按住拖到边上时匀速往那边翻，同样按时间算位置、逐帧画
    private struct Drift {
        let start: Date
        let from: CGFloat
        let way: CGFloat
        let rate: CGFloat               // 每毫秒多少点
        let limit: CGFloat
        func position(at date: Date) -> CGFloat {
            let ms = CGFloat(max(0, date.timeIntervalSince(start) * 1000))
            return max(0, min(limit, from + way * rate * ms))
        }
    }
    private struct Touch { let origin: CGPoint; let start: Date; let back: CGFloat; var x: CGFloat; var kind: Kind? }

    /// 图里的字也跟着系统的文字大小放大，和别处一样最多 1.2 倍；默认大小时和网页版一样
    @ScaledMetric(relativeTo: .body) private var metric: CGFloat = 1
    private var zoom: CGFloat { min(1.2, max(1, metric)) }
    private var left: CGFloat { 40 * zoom }
    private var footer: CGFloat { 18 * zoom }
    private let top: CGFloat = 12

    /// 要画的那一段数据只在换组合、换次数时算一次；拖动时每帧重画不再复制整段历史
    private let data: [Int]
    private let peak: Int

    init(stats: Stats, shown: Int, odds: Double, latest: Int, timesLoaded: Int, time: @escaping (Int) -> String?,
         needTime: @escaping (Int, [Int]) async -> Void) {
        self.timesLoaded = timesLoaded
        self.needTime = needTime
        self.stats = stats
        self.shown = shown
        self.odds = odds
        self.latest = latest
        self.time = time
        data = Array(stats.gaps.suffix(max(1, shown)))
        peak = data.max() ?? 1
    }

    private struct Plot {
        let data: [Int]
        let odds: Double
        let unit: Int                   // 每隔几倍写一个刻度
        let k: Int                      // 刻度最高几倍，跟着最高的那根柱子走
        let width: CGFloat
        let height: CGFloat
        let step: CGFloat               // 每根柱子占多宽
        let bar: CGFloat
        let top: CGFloat
        var maxOffset: CGFloat { max(0, CGFloat(data.count) * step - width) }
        func x(_ i: Int, _ offset: CGFloat) -> CGFloat { CGFloat(i) * step + step / 2 - offset }
        func y(_ v: Double) -> CGFloat { height - CGFloat(v / (Double(k) * odds)) * (height - top) }
        func index(_ x: CGFloat, _ offset: CGFloat) -> Int {
            max(0, min(data.count - 1, Int(((x + offset) / step).rounded(.down))))
        }
    }

    private func plot(_ size: CGSize) -> Plot {
        let height = max(60, size.height - footer)
        // 两条刻度线至少隔 22 点（字放大时跟着放大），放不下就隔 2、5、10… 倍写一个
        let need = max(2, Double(peak) / odds)
        let most = max(2, Int((height - top) / (22 * zoom)))
        let unit = [1, 2, 5, 10, 20, 50, 100].first { Int((need / Double($0)).rounded(.up)) <= most }
            ?? Int((need / Double(most)).rounded(.up))
        let k = Int((need / Double(unit)).rounded(.up)) * unit
        let width = max(1, size.width - left)
        let step = max(6, width / CGFloat(max(1, data.count)))
        return Plot(data: data, odds: odds, unit: unit, k: k, width: width, height: height,
                    step: step, bar: max(1.5, min(16, step * 0.7)), top: top)
    }

    private func clamp(_ v: CGFloat, _ p: Plot) -> CGFloat { max(0, min(p.maxOffset, v)) }
    private func offset(_ p: Plot) -> CGFloat { p.maxOffset - clamp(back, p) }
    private func current(_ p: Plot, at date: Date) -> CGFloat { drift?.position(at: date) ?? glide?.position(at: date) ?? back }

    var body: some View {
        GeometryReader { geo in
            let p = plot(geo.size)
            TimelineView(.animation(paused: glide == nil && drift == nil)) { timeline in
                let now = current(p, at: timeline.date)
                let pick = drift != nil ? touch.map { p.index($0.x - left, p.maxOffset - now) } ?? selected : selected
                ZStack {
                    Canvas { ctx, size in draw(&ctx, size, p, back: now, selected: pick) }
                    Canvas { ctx, size in card(&ctx, p, back: now, selected: pick) }
                        .opacity(fading ? 0 : 1)
                }
            }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { changed($0, p) }
                    .onEnded { ended($0, p) })
        }
        // 停在一根柱子上还没有时间：连同左右各 250 根一起去取
        .task(id: selected) {
            guard let i = selected, i < data.count - 1, time(issue(i)) == nil else { return }
            do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
            var issues = [issue(min(data.count - 2, i + 250))]
            for j in stride(from: min(data.count - 2, i + 250), to: max(0, i - 248), by: -1) { issues.append(issues[issues.count - 1] - data[j]) }
            await needTime(issue(i), issues)
        }
        .accessibilityElement()
        .accessibilityLabel("遗漏走势图")
        .accessibilityValue(spoken)
        .accessibilityHint("上下轻扫，一次一次往前看")
        .accessibilityAdjustableAction { way in
            let i = selected ?? data.count - 1
            selected = max(0, min(data.count - 1, way == .decrement ? i - 1 : i + 1))
        }
        .onDisappear { hold?.cancel(); hide?.cancel(); stopGlide(); drift = nil; touch = nil }
        #if DEBUG
        .onAppear { if Model.shotScene == "anachart" { selected = max(0, data.count - 9) } }
        #endif
    }

    /// 旁白读的内容：选中的那一次，没选就是当前遗漏
    private var spoken: String {
        let i = min(selected ?? data.count - 1, data.count - 1)
        if i == data.count - 1 { return "当前遗漏 \(stats.current) 期，最大间隔 \(stats.maximum) 期" }
        return "第 \(max(1, stats.count - data.count + 2) + i) 次，间隔 \(data[i]) 期，\(time(issue(i)) ?? "")"
    }

    // MARK: 手势

    private func changed(_ value: DragGesture.Value, _ p: Plot) {
        if touch?.origin != value.startLocation {
            stopGlide()
            hide?.cancel(); hide = nil
            fading = false
            touch = Touch(origin: value.startLocation, start: value.time, back: clamp(back, p), x: value.location.x)
            hold?.cancel()
            hold = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled, let t = touch, t.kind == nil else { return }
                touch?.kind = .scrub
                selected = p.index(t.x - left, offset(p))
                Haptics.light()
            }
        }
        guard var t = touch else { return }
        t.x = value.location.x
        let dx = value.translation.width
        if t.kind == nil {
            if abs(dx) < 6 { touch = t; return }
            hold?.cancel()
            let ms = value.time.timeIntervalSince(t.start) * 1000
            t.kind = ms < 160 && Double(abs(dx)) / max(1, ms) > 0.25 ? .pan : .scrub
        }
        touch = t
        if t.kind == .pan {
            back = clamp(t.back + dx, p)
        } else {
            selected = p.index(t.x - left, offset(p))
            followEdge(p)
        }
    }

    private func ended(_ value: DragGesture.Value, _ p: Plot) {
        hold?.cancel(); stopDrift(p)
        defer { touch = nil; fadeLater() }
        guard let t = touch else { return }
        switch t.kind {
        case nil:                                   // 轻点
            let i = p.index(value.location.x - left, offset(p))
            selected = selected == i ? nil : i
        case .pan:
            let g = Glide(start: Date(), from: clamp(back, p), speed: value.velocity.width / 1000, limit: p.maxOffset)
            guard g.duration > 0 else { break }
            glide = g
            coast = Task { @MainActor in
                // 到边或者停下的时候把最终位置写回 back
                var wait = g.duration
                // 会碰到边的话，算出碰边的时刻，碰边即停
                let toEdge = Double(g.speed > 0 ? g.limit - g.from : g.from)
                let ratio = 1 - toEdge * -log(Glide.decay) / Double(abs(g.speed))
                if ratio > 0 { wait = min(wait, log(ratio) / log(Glide.decay)) }
                try? await Task.sleep(for: .milliseconds(Int(wait.rounded(.up))))
                if Task.isCancelled { return }
                stopGlide()
            }
        case .scrub:
            break                                   // 松手后气泡留着
        }
    }

    /// 松手 1.5 秒后白卡淡出（0.3 秒），然后取消选中
    private func fadeLater() {
        hide?.cancel()
        guard selected != nil else { return }
        hide = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(1500))
            if Task.isCancelled { return }
            withAnimation(.easeOut(duration: 0.3)) { fading = true }
            try? await Task.sleep(for: .milliseconds(300))
            if Task.isCancelled { return }
            selected = nil
            fading = false
        }
    }

    /// 停下惯性滚动，把当前看到的位置定下来
    private func stopGlide() {
        coast?.cancel(); coast = nil
        guard let g = glide else { return }
        back = g.position(at: Date())
        glide = nil
    }

    private func followEdge(_ p: Plot) {
        guard let t = touch else { return stopDrift(p) }
        let x = t.x - left
        let way: CGFloat = x < 28 ? 1 : x > p.width - 28 ? -1 : 0
        if way == 0 { return stopDrift(p) }
        if drift?.way == way { return }
        stopDrift(p)
        // 原来每 16ms 翻 max(4, 1.2 根柱子)，速度保持不变
        drift = Drift(start: Date(), from: clamp(back, p), way: way, rate: max(4, p.step * 1.2) / 16, limit: p.maxOffset)
    }

    /// 停下自动翻页，把位置和选中的柱子定下来
    private func stopDrift(_ p: Plot) {
        guard let d = drift else { return }
        back = d.position(at: Date())
        drift = nil
        if let t = touch { selected = p.index(t.x - left, offset(p)) }
    }

    // MARK: 画图

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ p: Plot, back: CGFloat, selected: Int?) {
        let n = p.data.count
        let off = p.maxOffset - clamp(back, p)
        let first = max(1, stats.count - n + 2)
        func name(_ i: Int) -> String { i == n - 1 ? "当前" : "第 \(first + i) 次" }
        func text(_ s: String, _ font: CGFloat, _ weight: Font.Weight, _ color: Color) -> Text {
            Text(s).font(.system(size: font * zoom, weight: weight)).foregroundStyle(color)
        }

        // 横线：1 倍是蓝色虚线；0 倍不画线
        let marks = Array(stride(from: 0, through: p.k, by: p.unit))
        for m in marks.dropFirst() + (p.unit > 1 ? [1] : []) {
            let one = m == 1
            let y = p.y(Double(m) * p.odds) + 0.5
            var line = Path()
            line.move(to: CGPoint(x: left, y: y)); line.addLine(to: CGPoint(x: size.width, y: y))
            ctx.stroke(line, with: .color(one ? Look.one : Look.grid),
                       style: StrokeStyle(lineWidth: 1, dash: one ? [3, 2] : []))
        }
        // 左边的刻度，靠右对齐
        for m in marks {
            let color = m == 1 ? Theme.blue : Look.axis
            var c = ctx
            c.opacity = m == 0 ? 0.55 : 1
            let unit = c.resolve(text("倍", 11, .medium, color.opacity(0.8)))
            let number = c.resolve(text("\(m)", 13, .bold, color).monospacedDigit())
            let y = p.y(Double(m) * p.odds), w = unit.measure(in: size).width
            c.draw(unit, at: CGPoint(x: left - 8, y: y), anchor: .trailing)
            c.draw(number, at: CGPoint(x: left - 10 - w, y: y), anchor: .trailing)
        }

        var bars = ctx
        bars.clip(to: Path(CGRect(x: left, y: 0, width: p.width, height: p.height)))
        bars.translateBy(x: left, y: 0)
        let from = max(0, Int(off / p.step) - 1)
        let to = min(n - 1, Int((off + p.width) / p.step) + 1)
        // 上面两个角 4，下面两个角 1.5；柱子窄的时候按比例缩小
        let shrink = min(1, p.bar / 8)
        let corners = RectangleCornerRadii(topLeading: 4 * shrink, bottomLeading: 1.5 * shrink,
                                           bottomTrailing: 1.5 * shrink, topTrailing: 4 * shrink)
        if from <= to {
            for i in from...to {
                let v = Double(p.data[i])
                let y = min(p.height - 3, p.y(v))
                let rect = CGRect(x: p.x(i, off) - p.bar / 2, y: y, width: p.bar, height: p.height - y)
                let shape = UnevenRoundedRectangle(cornerRadii: corners).path(in: rect)
                let tier = Tier.of(Int((v / p.odds * 100).rounded()))
                var one = bars
                one.opacity = selected == nil || selected == i ? 1 : 0.4
                if i == n - 1 {
                    // 当前遗漏：蓝色斜条纹
                    one.fill(shape, with: .color(Color(0x0a5fe0, 0x0a5fe0)))
                    one.clip(to: shape)
                    var stripes = Path()
                    let wide = 4 * CGFloat(2).squareRoot()
                    var x = rect.minX + wide
                    while x < rect.maxX + rect.height {
                        stripes.move(to: CGPoint(x: x, y: rect.minY)); stripes.addLine(to: CGPoint(x: x + wide, y: rect.minY))
                        stripes.addLine(to: CGPoint(x: x + wide - rect.height, y: rect.maxY))
                        stripes.addLine(to: CGPoint(x: x - rect.height, y: rect.maxY)); stripes.closeSubpath()
                        x += wide * 2
                    }
                    one.fill(stripes, with: .color(Color(0x3d86f2, 0x3d86f2)))
                } else {
                    one.fill(shape, with: .linearGradient(Gradient(colors: tier == 0 ? Look.bar : Tier.fills[tier]),
                                                          startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
                }
            }
        }

        // 底部：左右是看到的第一根和最后一根，中间写 1 倍是多少期
        let fa = max(0, min(n - 1, Int((off / p.step - 0.3).rounded(.up))))
        let fb = max(0, min(n - 1, Int(((off + p.width) / p.step - 0.7).rounded(.down))))
        let fy = p.height + footer / 2, last = fb >= n - 1
        let start = ctx.resolve(text(name(fa), 10.5, .medium, Theme.muted))
        let middle = ctx.resolve(text("1 倍 = 赔率 \(odds == odds.rounded() ? String(Int(odds)) : String(odds)) 期", 10.5, .medium, Theme.muted))
        let end = ctx.resolve(text(last ? "当前" : name(fb), 10.5, last ? .bold : .medium, last ? Theme.blue : Theme.muted))
        let ws = start.measure(in: size).width, wm = middle.measure(in: size).width, we = end.measure(in: size).width
        ctx.draw(start, at: CGPoint(x: left, y: fy), anchor: .leading)
        ctx.draw(middle, at: CGPoint(x: left + ws + max(0, p.width - ws - wm - we) / 2, y: fy), anchor: .leading)
        ctx.draw(end, at: CGPoint(x: size.width, y: fy), anchor: .trailing)
    }

    /// 网页版只有浅色；深色是按同样的深浅关系配的
    private enum Look {
        static let bar = [Color(0xdde2ec, 0x565c6b), Color(0xc8d0dc, 0x444956)]
        static let axis = Color(0x4a5262, 0xb4b9c6)
        static let grid = Color(0x283c64, 0xffffff, alpha: 0.1)
        static let one = Color(0x0a5fe0, 0x5a9dff, alpha: 0.55)
        static let ink = Color(0x3a3f4b, 0xd5d8e0)
        static let card = Color(0xffffff, 0x2a2c33, alpha: 0.97)
    }

    /// 第 i 根柱子是在哪一期开出的（最后一根是当前遗漏，还没开出）
    private func issue(_ i: Int) -> Int { latest - stats.current - data[(i + 1)..<max(i + 1, data.count - 1)].reduce(0, +) }

    /// 选中那根柱子的竖线、圆点和旁边的白卡：倍数，第几次和间隔，开奖时间
    private func card(_ ctx: inout GraphicsContext, _ p: Plot, back: CGFloat, selected: Int?) {
        let n = p.data.count
        guard let i = selected, i < n else { return }
        let x = p.x(i, p.maxOffset - clamp(back, p))
        guard x >= -p.step && x <= p.width + p.step else { return }
        var c = ctx
        c.translateBy(x: left, y: 0)
        let v = p.data[i], ratio = Double(v) / p.odds
        let tint = Tier.text[ratio >= 3 ? 3 : ratio >= 2 ? 2 : ratio >= 1 ? 1 : 0]
        let color = ratio >= 1 ? tint : Theme.muted
        var guide = Path()
        guide.move(to: CGPoint(x: x, y: 0)); guide.addLine(to: CGPoint(x: x, y: p.height))
        c.stroke(guide, with: .color(Theme.blue.opacity(0.7)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        let dot = Path(ellipseIn: CGRect(x: x - 3.8, y: max(p.top, p.y(Double(v))) - 3.8, width: 7.6, height: 7.6))
        c.fill(dot, with: .color(.white))
        c.stroke(dot, with: .color(color), lineWidth: 2.4)

        let current = i == n - 1
        var r = String(format: "%.2f", ratio)
        while r.hasSuffix("0") { r.removeLast() }
        if r.hasSuffix(".") { r.removeLast() }
        let area = CGSize(width: 400, height: 200)
        let number = c.resolve(Text(r).font(.system(size: 28 * zoom, weight: .heavy)).monospacedDigit().foregroundStyle(color))
        let unit = c.resolve(Text("倍").font(.system(size: 13 * zoom, weight: .heavy)).foregroundStyle(color))
        func line(_ s: String, _ alpha: Double) -> GraphicsContext.ResolvedText {
            c.resolve(Text(s).font(.system(size: 11.5 * zoom, weight: .semibold)).monospacedDigit().foregroundStyle(Look.ink.opacity(alpha)))
        }
        let first = max(1, stats.count - n + 2)
        let what = line(current ? "当前遗漏 \(v) 期" : "第 \(first + i) 次　间隔 \(v) 期", 1)
        let when = line(current ? "还没开出" : time(issue(i)) ?? "…", 0.7)
        let wn = number.measure(in: area), wu = unit.measure(in: area)
        // 手机窄，卡片宽度跟着文字走；先放在竖线左边，放不下放右边，都放不下就贴边
        let w = max((current ? 130 : 146) * zoom, what.measure(in: area).width + 24, wn.width + wu.width + 26)
        let bx = x - w - 14 >= 2 ? x - w - 14 : x + 14 + w <= p.width - 2 ? x + 14 : x > p.width / 2 ? 2 : p.width - w - 2
        let box = Path(roundedRect: CGRect(x: bx, y: 2, width: w, height: 87 * zoom), cornerRadius: 15)
        c.drawLayer { layer in
            layer.addFilter(.shadow(color: Color(0x141e3c, 0x000000, alpha: 0.25), radius: 6, x: 0, y: 5))
            layer.fill(box, with: .color(Look.card))
        }
        c.stroke(box, with: .color(Theme.line), lineWidth: 1)
        let mid = bx + w / 2, nx = mid - (wn.width + 2 + wu.width) / 2
        let base = 27 * zoom + number.firstBaseline(in: area) - wn.height / 2
        c.draw(number, at: CGPoint(x: nx, y: 27 * zoom), anchor: .leading)
        c.draw(unit, at: CGPoint(x: nx + wn.width + 2, y: base - unit.firstBaseline(in: area) + wu.height / 2), anchor: .leading)
        c.draw(what, at: CGPoint(x: mid, y: 53 * zoom))
        c.draw(when, at: CGPoint(x: mid, y: 71.5 * zoom))
    }
}
