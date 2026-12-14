import SwiftUI

struct MissView: View {
    @EnvironmentObject private var model: Model
    let bottomSpace: CGFloat
    @State private var shown = 0        // 当前大卡片

    var body: some View {
        let items = model.missItems()
        // 28 个号码都有大卡片，遗漏倍数高的排前面；下面的号码固定按数字顺序，点哪个球卡片就滑到哪个
        let top = items.sorted { ratio($0) > ratio($1) }
        let selected = model.missSel ?? top[0].id
        VStack(spacing: 16) {
            PageTitle(title: "遗漏")
                .padding(.horizontal, 16)
            Carousel(count: top.count, index: Binding(
                get: { top.firstIndex { $0.id == model.missSel } ?? min(shown, top.count - 1) },
                set: { shown = $0; model.missSel = top[min($0, top.count - 1)].id }
            ), card: { i in
                let x = top[min(i, top.count - 1)]
                HeroNumber(title: i == 0 ? "最冷和值" : "和值", label: "\(x.id)", value: x.current,
                           pills: [("平均", "\(x.average)"), ("最大遗漏", "\(x.maximum)")])
            }, tapCentered: { i in
                model.analyse([top[min(i, top.count - 1)].id])
            })
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 10) {
                ForEach(items) { x in
                    NumberCell(label: "\(x.id)", value: x.current, hot: x.current > x.average, selected: x.id == selected, size: 34)
                        .onTapGesture {
                            if let k = top.firstIndex(where: { $0.id == x.id }) { shown = k; model.missSel = x.id }
                        }
                        .comboMenu([x.id], model: model)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 14)
            .card(30)
            .padding(.horizontal, 16)
        }
        .padding(.bottom, bottomSpace)
        .onAppear {
            // 记下当前看的那张，开奖后也不跳走
            if model.missSel == nil { model.missSel = top[0].id }
            shown = top.firstIndex { $0.id == model.missSel } ?? 0
        }
    }

    private func ratio(_ x: MissItem) -> Double { Double(x.current) / Double(x.average) }
}
