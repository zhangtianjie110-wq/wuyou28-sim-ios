import SwiftUI

struct AnalysisView: View {
    @EnvironmentObject private var model: Model
    let bottomSpace: CGFloat
    var body: some View {
        let s = model.stats(model.picked)
        VStack(spacing: 10) {
            PageTitle(title: "分析", icon: "ic-star", action: { model.toggleStar() })
                .overlay(alignment: .trailing) {
                    if model.starred.contains(model.key) {
                        Image(systemName: "star.fill").font(.system(size: 19)).foregroundStyle(Theme.blue)
                            .frame(width: 42, height: 42).allowsHitTesting(false).padding(.trailing, 4)
                            .background(Circle().fill(Theme.white).padding(.trailing, 4))
                    }
                }
            SegmentBar(items: ["一串", "二串", "三串"], selected: model.segment - 1) { model.segment = $0 + 1; model.slot = $0 }
            picker
            chartCard(s)
            tiles(s)
            BigButton(title: "开始模拟") {
                model.newNumbers = model.picked
                model.go(tab: .sim)
                model.open(.simNew)
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, bottomSpace)
    }

    private var picker: some View {
        HStack(spacing: 20) {
            ForEach(0..<model.segment, id: \.self) { i in
                Button {
                    model.slot = i
                    model.open(.keypad)
                } label: {
                    VStack(spacing: 8) {
                        Ball(text: String(format: "%02d", model.numbers[i]), hot: true, font: 22)
                        Text("号码 \(i + 1)").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                    }
                }.buttonStyle(PressStyle())
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 16).card(30)
    }

    private func chartCard(_ s: Stats) -> some View {
        VStack(spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("当前遗漏").font(.system(size: 11.5)).foregroundStyle(Theme.muted)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(s.current)).font(.system(size: 32, weight: .bold)).monospacedDigit()
                        Text("期").font(.system(size: 14, weight: .bold))
                    }.foregroundStyle(Theme.blue)
                }
                Spacer()
                Button { model.open(.count) } label: {
                    PillLabel(text: model.count == 0 ? "全部" : "最近 \(model.count) 次")
                }.buttonStyle(PressStyle()).modifier(PopSource(model: model))
            }
            GapChart(stats: s, shown: model.count == 0 ? s.gaps.count : model.count)
                .id("\(model.key)-\(model.count)")
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 10)
        .frame(minHeight: 230, maxHeight: 350)
        .card(30)
        .layoutPriority(1)
    }

    private func tiles(_ s: Stats) -> some View {
        let items = [("出现次数", s.count), ("赔率", s.odds), ("平均间隔", s.average), ("最大间隔", s.maximum)]
        return HStack(spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                VStack(spacing: 2) {
                    Text(items[i].0).font(.system(size: 11)).foregroundStyle(Theme.muted)
                    Text(String(items[i].1)).font(.system(size: 17, weight: .bold)).monospacedDigit()
                        .foregroundStyle(Theme.blue).lineLimit(1).minimumScaleFactor(0.5)
                }
                .padding(.horizontal, 4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .card(22)
            }
        }
        .frame(minHeight: 60, maxHeight: 110)
    }
}
