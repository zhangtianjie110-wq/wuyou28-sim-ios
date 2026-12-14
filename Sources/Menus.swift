import SwiftUI

/// 长按弹菜单（像 Telegram：项目浮起、背景变虚、上面是预览，下面是几个操作）
extension View {
    func comboMenu(_ nums: [Int], model: Model) -> some View {
        contextMenu {
            Button { model.analyse(nums) } label: { Label("看分析", systemImage: "chart.bar") }
            let starred = model.starred.contains(joinKey(nums))
            Button { model.toggleStar(nums) } label: {
                Label(starred ? "取消收藏" : "收藏", systemImage: starred ? "star.slash" : "star")
            }
            Button { model.simulate(nums) } label: { Label("开始模拟", systemImage: "play.circle") }
            Button {
                UIPasteboard.general.string = joinCode(nums)
                model.show("已复制 \(joinCode(nums))")
            } label: { Label("复制号码", systemImage: "doc.on.doc") }
        } preview: {
            ComboPeek(model: model, nums: nums)
        }
    }
}

/// 预览卡片。系统单独渲染它，所以直接把 model 传进来
private struct ComboPeek: View {
    let model: Model
    let nums: [Int]
    var body: some View {
        let s = model.summary(nums)
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                ForEach(nums.indices, id: \.self) { i in
                    Ball(text: String(format: "%02d", nums[i]), size: 52, hot: true, font: 18)
                }
            }
            VStack(spacing: 0) {
                Text("当前遗漏").font(.system(size: 12)).foregroundStyle(Theme.muted)
                Text("\(s.current)").font(.system(size: 48, weight: .bold)).monospacedDigit().foregroundStyle(Theme.blue)
            }
            HStack(spacing: 24) {
                item("平均", "\(s.average)")
                item("倍数", String(format: "%.1f倍", Double(s.current) / Double(s.average)))
                item("赔率", "\(s.odds)")
            }
        }
        .padding(24)
        .frame(width: 300)
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
    }

    private func item(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 11)).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 16, weight: .bold)).monospacedDigit()
        }
    }
}
