import SwiftUI

struct SheetLayer: View {
    @EnvironmentObject private var model: Model
    @State private var middle = CGPoint(x: 195, y: 420)    // 屏幕中心

    /// 从按钮位置放大弹出，关闭时缩回去
    private var pop: AnyTransition {
        let from = model.popFrom ?? middle
        return .scale(scale: 0.15)
            .combined(with: .offset(x: from.x - middle.x, y: from.y - middle.y))
            .combined(with: .opacity)
    }

    var body: some View {
        ZStack {
            Color.clear.allowsHitTesting(false)
            if let sheet = model.sheet {
                Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { model.close() }
                    .transition(.opacity).zIndex(1)
                switch sheet {
                case .period:
                    CounterPanel(title: "显示期数", unit: "期", options: [10, 20, 50, 100], slots: 5, value: $model.period, done: model.close)
                        .padding(.horizontal, 36).transition(pop).zIndex(2)
                case .count:
                    CounterPanel(title: "显示次数", unit: "次", options: [100, 200, 500, 1000, 0], slots: 5, value: $model.count, done: model.close)
                        .padding(.horizontal, 36).transition(pop).zIndex(2)
                default:
                    VStack {
                        Spacer(minLength: 40)
                        bottom(sheet).padding(.horizontal, 8).padding(.bottom, 8)
                    }
                    .ignoresSafeArea(.container, edges: .bottom)
                    .transition(.move(edge: .bottom)).zIndex(2)
                }
            }
        }
        .onGeometryChange(for: CGPoint.self, of: {
            let f = $0.frame(in: .global)
            return CGPoint(x: f.midX, y: f.midY)
        }, action: { middle = $0 })
    }

    @ViewBuilder private func bottom(_ sheet: Sheet) -> some View {
        switch sheet {
        case .keypad: Keypad(draft: model.picked, current: min(model.slot, model.segment - 1), close: model.close)
        case .filter: FilterPanel(draft: model.filter ?? CondFilter())      // 打开时恢复上次确认的设置
        case .simNew: SimPanel(editing: nil)
        case .simEdit: SimPanel(editing: model.task)
        case .calendar: CalendarPanel()
        default: EmptyView()
        }
    }
}

/// 从底部弹出的面板
struct BottomPanel<Content: View>: View {
    @EnvironmentObject private var model: Model
    var title: String?
    @ViewBuilder var content: () -> Content
    @GestureState(resetTransaction: Transaction(animation: .easeOut(duration: 0.2))) private var pull: CGFloat = 0
    var body: some View {
        VStack(spacing: 14) {
            // 按住小横条往下拖可以关闭（不保存改动）
            Capsule().fill(Theme.muted.opacity(0.4)).frame(width: 36, height: 5)
                .frame(maxWidth: .infinity).padding(.vertical, 6).contentShape(Rectangle()).padding(.vertical, -6)
                .gesture(DragGesture(coordinateSpace: .global)
                    .updating($pull) { value, distance, _ in
                        distance = max(0, value.translation.height)
                    }
                    .onEnded { v in
                        if v.translation.height > 90 { model.close() }
                    })
            if let title {
                HStack {
                    Text(title).font(.system(size: 19, weight: .bold))
                    Spacer()
                    Button { model.close() } label: {
                        Icon("ic-x", 17).frame(width: 32, height: 32).background(Theme.line, in: Circle())
                    }.buttonStyle(.plain)
                }
            }
            content()
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 24)
        .glassEffect(.regular.tint(Theme.bg.opacity(0.75)), in: RoundedRectangle(cornerRadius: 40, style: .continuous))
        .offset(y: pull)
    }
}

struct CounterPanel: View {
    let title: String
    let unit: String
    let options: [Int]                  // 0 = 全部
    let slots: CGFloat
    @Binding var value: Int
    let done: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.muted)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value == 0 ? "全部" : "\(value)").font(.system(size: 66, weight: .heavy)).monospacedDigit().contentTransition(.numericText())
                if value != 0 { Text(unit).font(.system(size: 17, weight: .bold)) }
            }.foregroundStyle(Theme.blue)
            GeometryReader { geo in
                let width = (geo.size.width - 6 * (slots - 1)) / slots
                HStack(spacing: 6) {
                    ForEach(options, id: \.self) { n in
                        Button {
                            withAnimation { value = n }
                            UISelectionFeedbackGenerator().selectionChanged()
                        } label: {
                            Text(n == 0 ? "全部" : "\(n)").font(.system(size: 14, weight: .bold))
                                .foregroundStyle(value == n ? Color.white : Theme.ink)
                                .frame(width: width, height: 44)
                                .background { if value == n { Capsule().fill(Theme.blueFill) } else { Capsule().fill(Theme.white.opacity(0.7)) } }
                        }.buttonStyle(PressStyle())
                    }
                }
                .frame(maxWidth: .infinity)
            }
            .frame(height: 44)
            BigButton(title: "完成", height: 48, action: done).padding(.top, 6)
        }
        .padding(16).padding(.top, 8)
        .glassEffect(.regular.tint(Theme.bg.opacity(0.55)), in: RoundedRectangle(cornerRadius: 56, style: .continuous))
    }
}

struct Keypad: View {
    @EnvironmentObject private var model: Model
    @State var draft: [Int]
    @State var current: Int
    let close: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            Capsule().fill(Theme.muted.opacity(0.4)).frame(width: 36, height: 5)
            HStack {
                Text("选择号码").font(.system(size: 19, weight: .bold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 16, weight: .medium)).frame(width: 30, height: 30) }
                    .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                ForEach(draft.indices, id: \.self) { i in
                    Button { current = i } label: {
                        HStack(spacing: 8) {
                            Text("号\(i + 1)").font(.system(size: 11)).foregroundStyle(Theme.muted)
                            Text(String(format: "%02d", draft[i])).font(.system(size: 21, weight: .bold)).foregroundStyle(Theme.blue)
                        }
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(Theme.white, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.blue, lineWidth: current == i ? 2 : 0))
                    }.buttonStyle(.plain)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 12) {
                ForEach(0...27, id: \.self) { n in
                    Button {
                        draft[current] = n
                        if current < draft.count - 1 { current += 1 }
                        UISelectionFeedbackGenerator().selectionChanged()
                    } label: {
                        Text(String(format: "%02d", n)).font(.system(size: 15, weight: .bold)).monospacedDigit()
                            .foregroundStyle(draft[current] == n ? Color.white : Theme.blue)
                            .frame(width: 44, height: 44)
                            .background { if draft[current] == n { Circle().fill(Theme.blueFill) } else { Circle().fill(Theme.white) } }
                            .shadow(color: .black.opacity(0.10), radius: 5, y: 4)
                    }.buttonStyle(PressStyle())
                }
            }
            BigButton(title: "统计组合", height: 48) {
                for (i, v) in draft.enumerated() { model.numbers[i] = v }
                close()
            }
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 24)
        .glassEffect(.regular.tint(Theme.bg.opacity(0.75)), in: RoundedRectangle(cornerRadius: 40, style: .continuous))
    }
}
