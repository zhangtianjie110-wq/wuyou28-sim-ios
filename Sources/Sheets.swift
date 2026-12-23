import SwiftUI

struct SheetLayer: View {
    @Environment(Model.self) private var model
    var body: some View {
        ZStack {
            Color.clear.allowsHitTesting(false)
            if let sheet = model.sheet {
                Color.black.opacity(0.22).ignoresSafeArea().onTapGesture { model.close() }
                    .transition(.opacity).zIndex(1)
                VStack {
                    Spacer(minLength: 40)
                    bottom(sheet).padding(.horizontal, 8).padding(.bottom, 8)
                }
                .ignoresSafeArea(.container, edges: .bottom)
                .transition(.move(edge: .bottom)).zIndex(2)
            }
        }
    }

    @ViewBuilder private func bottom(_ sheet: Sheet) -> some View {
        switch sheet {
        case .count:
            CounterPanel(title: "显示次数", unit: "次", options: [100, 200, 500, 1000, 0], value: Bindable(model).count, done: model.close)
        case .keypad: Keypad(draft: model.picked, current: min(model.slot, model.segment - 1), close: model.close)
        case .filter: FilterPanel(draft: model.filter ?? CondFilter())      // 打开时恢复上次确认的设置
        case .records:
            CounterPanel(title: "出现记录条数", unit: "次", options: [10, 20, 30, 50, 100], value: Bindable(model).records, done: model.close)
        case .record:
            if let record = model.record { RecordPanel(occurrence: record) }
        case .tail: TailPad(tail: model.tail ?? 0, slot: model.tailSlot)
        case .nickname: NicknamePanel(name: model.displayName)
        case .password: PasswordPanel()
        }
    }
}

/// 从底部弹出的面板
struct BottomPanel<Content: View>: View {
    @Environment(Model.self) private var model
    var title: String?
    var dragAll = true          // 整个面板都能往下拖着关；里面有滚轮的只有头部能拖
    @ViewBuilder var content: () -> Content
    @GestureState(resetTransaction: Transaction(animation: .spring(duration: 0.25))) private var pull: CGFloat = 0
    /// 往下拖可以关闭（不保存改动）
    private var drag: some Gesture {
        DragGesture(coordinateSpace: .global)
            .updating($pull) { value, offset, _ in offset = max(0, value.translation.height) }
            .onEnded { v in
                // 拖过 90 点，或者往下快速一甩，都关闭（和系统面板一样）
                if v.translation.height > 90 || (v.translation.height > 24 && v.velocity.height > 700) { model.close() }
            }
    }

    var body: some View {
        VStack(spacing: 14) {
            VStack(spacing: 14) {
                Capsule().fill(Theme.muted.opacity(0.4)).frame(width: 36, height: 5)
                    .frame(maxWidth: .infinity).padding(.vertical, 6).contentShape(Rectangle()).padding(.vertical, -6)
                    .accessibilityElement(children: .ignore)
                    .accessibilityIdentifier("panel-grip")
                if let title {
                    HStack {
                        Text(title).scaledFont(19, .bold)
                        Spacer()
                        Button { model.close() } label: {
                            Icon("ic-x", 17).frame(width: 32, height: 32).background(Theme.line, in: Circle())
                                .contentShape(Rectangle().inset(by: -6))
                        }.buttonStyle(.plain).accessibilityLabel("关闭")
                    }
                }
            }
            .contentShape(Rectangle())
            .gesture(drag, including: dragAll ? .subviews : .all)
            content()
        }
        .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 24)
        .contentShape(Rectangle())
        .gesture(drag, including: dragAll ? .all : .subviews)
        .glassEffect(.regular.tint(Theme.bg.opacity(0.75)), in: RoundedRectangle(cornerRadius: 40, style: .continuous))
        .offset(y: pull)
    }
}

/// 显示期数 / 显示次数：底部弹出的大格子
struct CounterPanel: View {
    let title: String
    let unit: String
    let options: [Int]                  // 0 = 全部（单独占一行）
    @Binding var value: Int
    let done: () -> Void
    var body: some View {
        BottomPanel {
            Text(title).scaledFont(14, .bold).foregroundStyle(Theme.muted)
            VStack(spacing: 12) {
                let numbers = options.filter { $0 != 0 }
                ForEach(Array(stride(from: 0, to: numbers.count, by: 2)), id: \.self) { i in
                    HStack(spacing: 12) {
                        ForEach(numbers[i..<min(i + 2, numbers.count)], id: \.self) { tile($0, height: 92) }
                    }
                }
                if options.contains(0) { tile(0, height: 64) }
            }
            BigButton(title: "完成", height: 50, action: done).padding(.top, 4)
        }
    }

    private func tile(_ n: Int, height: CGFloat) -> some View {
        let on = value == n
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)
        return Button {
            withAnimation(.spring(duration: 0.25)) { value = n }
            Haptics.selection()
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(n == 0 ? "全部" : "\(n)").scaledFont(n == 0 ? 24 : 38, .bold).monospacedDigit()
                if n != 0 { Text(unit).scaledFont(14).opacity(0.75) }
            }
            .foregroundStyle(on ? Color.white : Theme.ink)
            .frame(maxWidth: .infinity).frame(height: height)
            .background { if on { shape.fill(Theme.blueFill) } else { shape.fill(Theme.white) } }
            .shadow(color: on ? Color(0x0a5fe0, 0x0a5fe0, alpha: 0.3) : .black.opacity(0.08), radius: on ? 10 : 6, y: on ? 10 : 4)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("counter-\(n)")
    }
}

/// 换尾数：点一个马上换。两个的时候，第 1 个是上一期，第 2 个是这一期
struct TailPad: View {
    @Environment(Model.self) private var model
    let tail: Int
    let slot: Int
    var body: some View {
        let digits = tailDigits(tail)
        BottomPanel(title: digits.count == 1 ? "选尾数" : "选第 \(slot + 1) 个尾数") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 5), spacing: 14) {
                ForEach(0..<10, id: \.self) { d in
                    let on = digits.indices.contains(slot) && digits[slot] == d
                    Button {
                        var next = digits
                        if next.indices.contains(slot) { next[slot] = d }
                        model.tail = next.count == 1 ? 100 + next[0] : next[0] * 10 + next[1]
                        Haptics.selection()
                        model.close()
                    } label: {
                        Text("尾\(d)").scaledFont(15, .bold)
                            .foregroundStyle(on ? Color.white : Theme.blue)
                            .frame(width: 52, height: 52)
                            .background { if on { Circle().fill(Theme.blueFill) } else { Circle().fill(Theme.white) } }
                            .shadow(color: .black.opacity(0.10), radius: 5, y: 4)
                    }
                    .buttonStyle(PressStyle())
                    .accessibilityAddTraits(on ? .isSelected : [])
                    .accessibilityIdentifier("tailpad-\(d)")
                }
            }
        }
    }
}

struct Keypad: View {
    @Environment(Model.self) private var model
    @State var draft: [Int]
    @State var current: Int
    let close: () -> Void
    var body: some View {
        BottomPanel {
            HStack {
                Text("选择号码").scaledFont(19, .bold)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").scaledFont(16, .medium).frame(width: 30, height: 30).contentShape(Rectangle().inset(by: -7)) }
                    .buttonStyle(.plain).accessibilityLabel("关闭")
            }
            HStack(spacing: 8) {
                ForEach(draft.indices, id: \.self) { i in
                    Button { current = i } label: {
                        HStack(spacing: 8) {
                            Text("号\(i + 1)").scaledFont(11).foregroundStyle(Theme.muted)
                            Text(String(format: "%02d", draft[i])).scaledFont(21, .bold).foregroundStyle(Theme.blue)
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
                        Haptics.selection()
                    } label: {
                        Text(String(format: "%02d", n)).scaledFont(15, .bold).monospacedDigit()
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
    }
}
