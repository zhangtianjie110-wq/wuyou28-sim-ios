import SwiftUI

/// 启动动画：图标上采下来的小方点从四处聚成图标，再出现名字。每次冷启动放一次，点一下跳过
struct SplashView: View {
    /// 首页数据已经能显示（或者不需要数据，比如登录页）
    var ready = true
    let done: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var start = Date()
    @State private var dots: [Dot] = []
    @State private var formed = false

    private struct Dot { let x: CGFloat; let y: CGFloat; let color: Color }
    private let side: CGFloat = 180
    private let cells = 36
    /// 比原来快 1.6 倍：同样的动画，图标聚好从 1.8 秒缩短到约 1.1 秒
    private static let pace = 1.6

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { ctx, size in
                draw(&ctx, size, timeline.date.timeIntervalSince(start) * 1000 * Self.pace)
            } symbols: {
                Image("LaunchIcon").resizable().frame(width: side, height: side).tag(0)
            }
        }
        .ignoresSafeArea()
        .background(Theme.bg.ignoresSafeArea())
        .contentShape(Rectangle())
        .onTapGesture { done() }
        .accessibilityLabel("无忧28 正在启动")
        .task {
            dots = sample()
            start = Date()
            // 图标聚好后，数据一就绪就进；数据慢的话最多播满约 1.5 秒
            try? await Task.sleep(for: .milliseconds(Int(1800 / Self.pace)))
            guard !Task.isCancelled else { return }
            formed = true
            if ready { return done() }
            try? await Task.sleep(for: .milliseconds(Int(550 / Self.pace)))
            if !Task.isCancelled { done() }
        }
        .onChange(of: ready) { _, now in if now && formed { done() } }
    }

    /// 把图标缩成 36×36，每格取一个颜色（圆角外面的不要）
    private func sample() -> [Dot] {
        guard let image = UIImage(named: "LaunchIcon")?.cgImage else { return [] }
        var pixels = [UInt8](repeating: 0, count: cells * cells * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let ctx = CGContext(data: buffer.baseAddress, width: cells, height: cells, bitsPerComponent: 8, bytesPerRow: cells * 4,
                                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: cells, height: cells))
            return true
        }
        guard drawn else { return [] }
        let cell = side / CGFloat(cells), radius = side * 230 / 1024
        var out: [Dot] = []
        for r in 0..<cells {
            for c in 0..<cells {
                let x = (CGFloat(c) + 0.5) * cell, y = (CGFloat(r) + 0.5) * cell
                let cx = max(radius - x, x - (side - radius), 0), cy = max(radius - y, y - (side - radius), 0)
                if cx * cx + cy * cy > radius * radius { continue }
                let j = (r * cells + c) * 4
                out.append(Dot(x: x, y: y, color: Color(red: Double(pixels[j]) / 255, green: Double(pixels[j + 1]) / 255, blue: Double(pixels[j + 2]) / 255)))
            }
        }
        return out
    }

    private func random(_ i: Int, _ k: Double) -> Double {
        let v = sin(Double(i) * 127.1 + k * 311.7) * 43758.5453
        return v - floor(v)
    }

    private func draw(_ ctx: inout GraphicsContext, _ size: CGSize, _ t: Double) {
        func unit(_ v: Double) -> Double { min(1, max(0, v)) }
        let left = (size.width - side) / 2, top = (size.height * 0.356).rounded()
        let solid = unit((t - 1500) / 300)
        let cell = side / CGFloat(cells)

        if solid < 1 {
            for (i, d) in dots.enumerated() {
                let k = 1 - pow(1 - unit((t - random(i, 3) * 600) / 1000), 3)
                let box = 3 + (cell + 0.5 - 3) * k
                let fromX = random(i, 1) * size.width, fromY = random(i, 2) * size.height
                let x = fromX + (left + d.x - fromX) * k, y = fromY + (top + d.y - fromY) * k
                var one = ctx
                one.opacity = unit(t / 300) * (1 - solid)
                one.fill(Path(CGRect(x: x - box / 2, y: y - box / 2, width: box, height: box)), with: .color(d.color))
            }
        }
        if solid > 0, let icon = ctx.resolveSymbol(id: 0) {
            var one = ctx
            one.opacity = solid
            let rect = CGRect(x: left, y: top, width: side, height: side)
            one.clip(to: Path(roundedRect: rect, cornerRadius: side * 230 / 1024))
            one.draw(icon, in: rect)
        }
        let name = unit((t - 1600) / 400)
        if name > 0 {
            var one = ctx
            one.opacity = name
            one.draw(Text("无忧28").font(.system(size: 24, weight: .heavy))
                        .foregroundStyle(scheme == .dark ? Color(0xf2f3f5, 0xf2f3f5) : Color(0x14151a, 0x14151a)),
                     at: CGPoint(x: size.width / 2, y: top + side + 44))
        }
    }
}
