import SwiftUI

/// 遗漏页的大小：按可用高度分三档
private struct MissSize {
    let card: CGFloat, gap: CGFloat, ball: CGFloat, ballFont: CGFloat, countFont: CGFloat
    let hero: HeroStyle

    static func fit(_ height: CGFloat) -> MissSize {
        if height < 640 {
            return MissSize(card: 202, gap: 10, ball: 34, ballFont: 13, countFont: 12,
                            hero: HeroStyle(ball: 52, number: 48, top: 4, bottom: 6, pill: 5))
        }
        if height < 760 {
            return MissSize(card: 262, gap: 14, ball: 40, ballFont: 16, countFont: 14,
                            hero: HeroStyle(ball: 68, number: 68, top: 8, bottom: 12, pill: 10))
        }
        return MissSize(card: 300, gap: 16, ball: 42, ballFont: 16, countFont: 14,
                        hero: HeroStyle(ball: 76, number: 80, top: 10, bottom: 16, pill: 11))
    }
}

struct MissView: View {
    @EnvironmentObject private var model: Model
    let bottomSpace: CGFloat
    @State private var shown = 0        // 当前大卡片

    var body: some View {
        let items = model.missItems()
        // 28 个号码都有大卡片，遗漏倍数高的排前面；下面的号码固定按数字顺序，点哪个球卡片就滑到哪个
        let top = items.sorted { ratio($0) > ratio($1) }
        let selected = model.missSel ?? top[0].id
        GeometryReader { geo in
            let size = MissSize.fit(geo.size.height)
            if geo.size.height < 560 {
                // 特别矮的屏幕：整页可以上下滑
                ScrollView { page(items, top, selected, size, stretch: false) }.scrollIndicators(.hidden)
            } else {
                page(items, top, selected, size, stretch: true)
            }
        }
        .padding(.bottom, bottomSpace)
        .onAppear {
            // 记下当前看的那张，开奖后也不跳走
            if model.missSel == nil { model.missSel = top[0].id }
            shown = top.firstIndex { $0.id == model.missSel } ?? 0
        }
    }

    private func page(_ items: [MissItem], _ top: [MissItem], _ selected: Int, _ size: MissSize, stretch: Bool) -> some View {
        VStack(spacing: size.gap) {
            PageTitle(title: "遗漏")
                .padding(.horizontal, 16)
            Carousel(count: top.count, index: Binding(
                get: { top.firstIndex { $0.id == model.missSel } ?? min(shown, top.count - 1) },
                set: { shown = $0; model.missSel = top[min($0, top.count - 1)].id }
            ), inset: 16, card: { i in
                let x = top[min(i, top.count - 1)]
                HeroNumber(title: i == 0 ? "最冷和值" : "和值", label: "\(x.id)", value: x.current,
                           pills: [("平均", "\(x.average)"), ("最大遗漏", "\(x.maximum)")], style: size.hero)
            }, tapCentered: { i in
                model.analyse([top[min(i, top.count - 1)].id])
            })
            .frame(height: size.card + 28)
            grid(items, top, selected, size, stretch: stretch)
        }
    }

    /// 七列四行；有空间时四行平均铺开
    private func grid(_ items: [MissItem], _ top: [MissItem], _ selected: Int, _ size: MissSize, stretch: Bool) -> some View {
        VStack(spacing: stretch ? 0 : 6) {
            ForEach(0..<4, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(items[(row * 7)..<(row * 7 + 7)]) { x in
                        NumberCell(label: "\(x.id)", value: x.current, hot: x.current > x.average, selected: x.id == selected,
                                   size: size.ball, ballFont: size.ballFont, countFont: size.countFont)
                            .onTapGesture {
                                if let k = top.firstIndex(where: { $0.id == x.id }) { shown = k; model.missSel = x.id }
                            }
                            .comboMenu([x.id], model: model)
                    }
                }
                .frame(maxHeight: stretch ? .infinity : nil)
            }
        }
        .padding(.horizontal, 4).padding(.vertical, 10)
        .frame(maxHeight: stretch ? 360 : nil)
        .card(30)
        .padding(.horizontal, 16)
        .frame(maxHeight: stretch ? .infinity : nil, alignment: .top)
    }

    private func ratio(_ x: MissItem) -> Double { Double(x.current) / Double(x.average) }
}
