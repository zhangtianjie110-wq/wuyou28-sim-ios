import SwiftUI

/// 去掉多余的 0：2.0→2，2.50→2.5
private func trimmed(_ v: Double) -> String {
    var s = String(format: "%.2f", v)
    while s.hasSuffix("0") { s.removeLast() }
    if s.hasSuffix(".") { s.removeLast() }
    return s
}

private func steps(_ from: Double, _ to: Double, _ by: Double) -> [Double?] {
    (0...Int(((to - from) / by).rounded())).map { (( from + Double($0) * by) * 100).rounded() / 100 }
}

private enum WheelKind {
    case multiple, odd, factor, percent
    func text(_ v: Double?) -> String {
        guard let v else { return "不限" }
        return self == .percent ? trimmed(v) + "%" : trimmed(v)
    }
    var hint: String {
        switch self {
        case .multiple: "0～1000 的倍数，最多两位小数"
        case .odd: "100～20000 的整数"
        case .factor: "大于 0、不超过 10 的倍数"
        case .percent: "30～100"
        }
    }
    /// 外层 nil = 输错了；.some(nil) = 不限
    func parse(_ raw: String) -> Double?? {
        let t = raw.filter { !"%倍,， ".contains($0) }
        if t.isEmpty || t == "不限" { return .some(nil) }
        guard t.wholeMatch(of: #/\d+(\.\d{1,2})?/#) != nil, let v = Double(t) else { return nil }
        switch self {
        case .multiple: return v <= 1000 ? v : nil
        case .odd: return v >= CondFilter.oddFloor && v <= 20000 && v == v.rounded() ? v : nil
        case .factor: return v > 0 && v <= 10 ? v : nil
        case .percent: return v >= 30 && v <= 100 ? v : nil
        }
    }
}

private struct WheelSpec {
    let title: String
    let kind: WheelKind
    let choices: [Double?]
    let value: Double?
    let set: (inout CondFilter, Double?) -> Void
}

/// 条件筛选：当前倍数、上次倍数、实际赔率、出现占比，四项同时生效
struct FilterPanel: View {
    @Environment(Model.self) private var model
    @State var draft: CondFilter
    @State private var matches = 0
    @State private var countedDraft: CondFilter?
    @State private var ordering: Task<Void, Never>?

    init(draft: CondFilter) { _draft = State(initialValue: draft) }

    var body: some View {
        BottomPanel(title: "筛选条件", dragAll: false) {
            HStack(spacing: 6) {
                ForEach(0..<4, id: \.self) { i in
                    let on = draft.tab == i
                    Button { draft.tab = i } label: {
                        Text(["当前倍数", "上次倍数", "实际赔率", "出现占比"][i]).font(.system(size: 12.5, weight: .bold))
                            .foregroundStyle(on ? Color.white : Theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 36)
                            .background { if on { Capsule().fill(Theme.blueFill) } else { Capsule().fill(Theme.white) } }
                    }.buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            HStack(spacing: 8) {
                wheel(0)
                wheel(1)
            }
            .padding(8).card(26)
            HStack(spacing: 10) {
                Button {
                    var fresh = CondFilter()
                    fresh.tab = draft.tab
                    draft = fresh
                } label: {
                    Text("重置").font(.system(size: 15, weight: .bold)).frame(width: 110, height: 48).background(Theme.white, in: Capsule())
                }.buttonStyle(PressStyle())
                BigButton(title: "查看 \(matches) 个条件", height: 48) {
                    keepOrder(0)
                    model.applyFilter(draft.isOn ? draft : nil)
                    model.close()
                }
            }
        }
        .onChange(of: model.historyRevision, initial: true) { _, _ in countedDraft = nil; quickCount() }
        .task(id: CountRequest(draft: draft, revision: model.historyRevision)) { @MainActor in
            guard countedDraft != draft else { return }
            do { try await Task.sleep(for: .milliseconds(80)) } catch { return }
            guard !Task.isCancelled, countedDraft != draft else { return }
            if quickCount() { return }
            // 5870 个组合逐个判断，放到后台去数，转滚轮和面板动画都不会被卡住
            let target = draft
            let job = model.conditionCountJob(target)
            let count = await Task.detached(priority: .userInitiated) { job() }.value
            guard !Task.isCancelled, draft == target else { return }
            matches = count
            countedDraft = target
        }
        .onDisappear { ordering?.cancel() }
    }

    private struct CountRequest: Equatable {
        let draft: CondFilter
        let revision: Int
    }

    /// 不用数或者已经数过的情况马上给结果
    @discardableResult
    private func quickCount() -> Bool {
        guard let count = model.quickConditionCount(draft) else { return false }
        matches = count
        countedDraft = draft
        return true
    }

    private func spec(_ side: Int) -> WheelSpec {
        let lo = side == 0
        let multiples = steps(0, 10, 0.5)
        let odds = steps(100, 900, 100) + steps(1000, 20000, 500)
        switch draft.tab {
        case 0:
            return WheelSpec(title: lo ? "最小倍数" : "最大倍数", kind: .multiple, choices: lo ? multiples : [nil] + multiples,
                             value: lo ? draft.curLo : draft.curHi, set: { f, v in if lo { f.curLo = v ?? f.curLo } else { f.curHi = v } })
        case 1:
            return WheelSpec(title: lo ? "最小倍数" : "最大倍数", kind: .multiple, choices: lo ? multiples : [nil] + multiples,
                             value: lo ? draft.lastLo : draft.lastHi, set: { f, v in if lo { f.lastLo = v ?? f.lastLo } else { f.lastHi = v } })
        case 2:
            return WheelSpec(title: lo ? "最小赔率" : "最大赔率", kind: .odd, choices: lo ? odds : [nil] + odds,
                             value: lo ? draft.oddLo : draft.oddHi, set: { f, v in if lo { f.oddLo = v ?? f.oddLo } else { f.oddHi = v } })
        default:
            return lo
                ? WheelSpec(title: "统计倍数", kind: .factor, choices: steps(0.1, 10, 0.1), value: draft.shareK,
                            set: { f, v in f.shareK = v ?? f.shareK })
                : WheelSpec(title: "最低占比", kind: .percent, choices: [nil] + steps(30, 100, 1), value: draft.shareP,
                            set: { f, v in f.shareP = v })
        }
    }

    private func wheel(_ side: Int) -> some View {
        let s = spec(side)
        var values = s.choices
        if !values.contains(s.value) {          // 手动输入的值也放进滚轮里
            values.append(s.value)
            values.sort { ($0 ?? -1) < ($1 ?? -1) }
        }
        return NumberWheel(title: s.title, kind: s.kind, values: values, value: s.value,
                           pick: { v in s.set(&draft, v); orderLater(side) },
                           done: { keepOrder(side) },
                           fail: { model.show("请输入" + s.kind.hint) })
            .id("\(draft.tab)-\(side)")
    }

    private func orderLater(_ side: Int) {
        ordering?.cancel()
        ordering = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(160))
            if !Task.isCancelled { keepOrder(side) }
        }
    }

    /// 最小值不能大于最大值：动了哪一边，就把另一边推过去
    private func keepOrder(_ side: Int) {
        if let hi = draft.curHi, draft.curLo > hi { if side == 0 { draft.curHi = draft.curLo } else { draft.curLo = hi } }
        if let hi = draft.lastHi, draft.lastLo > hi { if side == 0 { draft.lastHi = draft.lastLo } else { draft.lastLo = hi } }
        if let hi = draft.oddHi, draft.oddLo > hi { if side == 0 { draft.oddHi = draft.oddLo } else { draft.oddLo = hi } }
    }
}

/// 上下滚动的数字轮；点选中的数字可以直接用键盘输入
private struct NumberWheel: View {
    let title: String
    let kind: WheelKind
    let values: [Double?]
    let value: Double?
    let pick: (Double?) -> Void
    let done: () -> Void
    let fail: () -> Void

    @State private var position: Int?
    @State private var editing = false
    @State private var text = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 2) {
            Text(title).font(.system(size: 12)).foregroundStyle(Theme.muted)
            ScrollView(.vertical) {
                VStack(spacing: 0) {
                    ForEach(values.indices, id: \.self) { i in
                        let on = i == position
                        Text(kind.text(values[i])).font(.system(size: on ? 18 : 15, weight: on ? .bold : .medium))
                            .foregroundStyle(on ? Theme.blue : Theme.muted)
                            .frame(maxWidth: .infinity).frame(height: 34)
                            .background { if on { Capsule().fill(Theme.white).shadow(color: .black.opacity(0.1), radius: 4, y: 2) } }
                            .contentShape(Rectangle())
                            .onTapGesture { if on { begin() } else { withAnimation { position = i } } }
                            .id(i)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.vertical, 68, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $position, anchor: .center)
            .scrollIndicators(.hidden)
            .frame(height: 170)
            .overlay { if editing { field } }
        }
        .frame(maxWidth: .infinity)
        .onAppear { position = values.firstIndex(of: value) }
        .onChange(of: position) { old, i in
            if old != nil && !editing { Haptics.selection() }       // 每过一个数轻轻一下，和系统滚轮一样
            if let i, i < values.count, values[i] != value, !editing { pick(values[i]) }
        }
        .onChange(of: value) { _, v in
            if let i = values.firstIndex(of: v), i != position { withAnimation { position = i } }
        }
    }

    private var field: some View {
        HStack(spacing: 4) {
            TextField("不限", text: $text)
                .font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.blue).multilineTextAlignment(.center)
                .keyboardType(kind == .odd ? .numberPad : .decimalPad)
                .focused($typing)
                .accessibilityLabel(title + "，" + kind.hint)
            Button { typing = false } label: {
                Image(systemName: "checkmark").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.blue)
                    .frame(width: 30, height: 30)
            }.buttonStyle(.plain)
        }
        .padding(.leading, 30).padding(.trailing, 4)
        .frame(height: 36)
        .background(Theme.white, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.blue, lineWidth: 1.5))
        .onChange(of: text) { _, t in if let v = kind.parse(t) { pick(v) } }     // 输对了马上生效
        .onChange(of: typing) { _, on in if !on { finish() } }
        .onAppear { typing = true }
    }

    private func begin() {
        text = value.map(trimmed) ?? ""
        editing = true
    }

    private func finish() {
        guard editing else { return }
        editing = false
        if kind.parse(text) == nil { fail() }
        done()
        if let i = values.firstIndex(of: value) { position = i }
    }
}
