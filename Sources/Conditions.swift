import SwiftUI

/// 一个条件（二串或三串组合）在当期的数值
struct Condition: Identifiable {
    let nums: [Int]
    let id: String          // 条件编号
    let current: Int        // 当前遗漏
    let average: Int
    let mean: Double
    var multiple: Double { mean > 0 ? Double(current) / mean : 0 }
    var multipleText: String { String(format: "%.1f倍", (multiple * 10).rounded() / 10) }
}

private let twoDigits = (0..<28).map { String(format: "%02d", $0) }

enum ConditionCatalog {
    static let pairs = (0..<784).map { [$0 / 28, $0 % 28] }
    static let triples: [[Int]] = (0..<21952).map { number in
        [number / 784, (number / 28) % 28, number % 28]
    }
    static let all = pairs + triples
    static let ids: [[Int]: String] = {
        guard let url = Bundle.main.url(forResource: "ConditionIDs", withExtension: "txt"),
              let content = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var ids: [[Int]: String] = [:]
        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ")
            guard parts.count == 2, parts[0] == String(format: "%04d", ids.count + 1) else { return [:] }
            let digits = Array(parts[1])
            guard digits.count == 4 || digits.count == 6 else { return [:] }
            let numbers = stride(from: 0, to: digits.count, by: 2).compactMap { Int(String(digits[$0...($0 + 1)])) }
            guard numbers.count == digits.count / 2, numbers.allSatisfy({ (0...27).contains($0) }),
                  ids[numbers] == nil else { return [:] }
            ids[numbers] = String(parts[0])
        }
        guard ids.count == 6320 else { return [:] }
        for numbers in all where ids[numbers] == nil { ids[numbers] = String(ids.count + 1) }
        return ids
    }()
}

extension Model {
    /// kind：0 全部 1 二串 2 三串；first 为 nil 时包含所有首号
    private func condNumbers(kind: Int, first: Int?) -> [[Int]] {
        let pool = kind == 1 ? ConditionCatalog.pairs : kind == 2 ? ConditionCatalog.triples : ConditionCatalog.all
        guard let first else { return pool }
        var result: [[Int]] = []
        if kind != 2 { result += ConditionCatalog.pairs[(first * 28)..<((first + 1) * 28)] }
        if kind != 1 { result += ConditionCatalog.triples[(first * 784)..<((first + 1) * 784)] }
        return result
    }

    private func condition(_ nums: [Int]) -> Condition {
        let s = summary(nums)
        return Condition(nums: nums, id: ConditionCatalog.ids[nums] ?? joinCode(nums), current: s.current, average: s.average, mean: s.mean)
    }

    private func matches(_ c: Condition, _ f: CondFilter?) -> Bool {
        guard let f, f.isOn else { return true }
        func inRange(_ v: Double, _ lo: Double, _ hi: Double?, _ base: Double) -> Bool {
            (lo == base && hi == nil) || (v >= lo && v <= (hi ?? .infinity))
        }
        if !inRange(c.multiple, f.curLo, f.curHi, 0) { return false }
        if f.lastLo != 0 || f.lastHi != nil,
           (c.mean == 0 || !inRange(Double(lastGap(c.nums)) / c.mean, f.lastLo, f.lastHi, 0)) { return false }
        if !inRange(Double(oddsOf(c.nums)), f.oddLo, f.oddHi, 1000) { return false }
        if let least = f.shareP, share(c.nums, within: f.shareK) < least { return false }
        return true
    }

    private func cached(_ key: String, _ build: () -> [Condition]) -> [Condition] {
        if let list = condCache[key] { return list }
        if condCache.count >= 8 { condCache.removeAll(keepingCapacity: true) }
        let list = build()
        condCache[key] = list
        return list
    }

    /// 条件页主页面：倍数最高的 16 个；「收藏」里是全部收藏
    func homeConditions() -> [Condition] {
        // 全部条件里长按收藏的、分析页点星标的，都在这里
        if condHomeKind == 3 {
            return starred.map(parseKey).filter { !$0.isEmpty }.map(condition).sorted { $0.multiple > $1.multiple }
        }
        return cached("home-\(draws.first?.issue ?? 0)-\(condHomeKind)") {
            Array(condNumbers(kind: condHomeKind, first: nil).map(condition).sorted { $0.multiple > $1.multiple }.prefix(16))
        }
    }

    /// 子页面的候选：没有搜索时只看选中的首号，有搜索时跨全部首号找
    private func searchPool() -> [[Int]] {
        let pool = condNumbers(kind: condKind, first: condQuery.isEmpty ? condFirst : nil)
        if condQuery.isEmpty { return pool }
        let digits = condQuery.filter(\.isNumber)
        if digits.isEmpty { return [] }
        return pool.filter { ConditionCatalog.ids[$0]?.contains(digits) == true || $0.map { twoDigits[$0] }.joined().contains(digits) }
    }

    func allConditions() -> [Condition] {
        let f = filter.map { "\($0.curLo),\($0.curHi ?? -1),\($0.lastLo),\($0.lastHi ?? -1),\($0.oddLo),\($0.oddHi ?? -1),\($0.shareK),\($0.shareP ?? -1)" } ?? ""
        return cached("all-\(draws.first?.issue ?? 0)-\(condKind)-\(condFirst)-\(condQuery)-\(condDir)-\(f)") {
            let list = searchPool().map(condition).filter { matches($0, filter) }
            return list.sorted { condDir < 0 ? $0.multiple > $1.multiple : $0.multiple < $1.multiple }
        }
    }

    func conditionCount(_ draft: CondFilter) -> Int {
        searchPool().reduce(into: 0) { count, numbers in
            if matches(condition(numbers), draft) { count += 1 }
        }
    }
}

struct ConditionsView: View {
    @EnvironmentObject private var model: Model
    let bottomSpace: CGFloat

    var body: some View {
        Group {
            if model.condAll {
                AllConditionsView().swipeBack { model.condAll = false }
            } else {
                home
            }
        }
        .padding(.bottom, bottomSpace)
    }

    /// 上面大卡片和下面 16 个条件一一对应；点大卡片进分析页
    private var home: some View {
        let list = model.homeConditions()
        let selected = list.first { $0.id == model.condHomeSel }?.id ?? list.first?.id
        return VStack(spacing: 10) {
            PageTitle(title: "条件", icon: "ic-layout-grid", action: { withAnimation(.easeInOut(duration: 0.25)) { model.condAll = true } })
                .padding(.horizontal, 16)
            SegmentBar(items: ["全部", "二串", "三串", "收藏"], selected: model.condHomeKind) {
                model.condHomeKind = $0
                model.condHomeSel = nil
            }
            .padding(.horizontal, 16)
            if list.isEmpty {
                EmptyState(icon: "ic-star", title: "还没有收藏组合", sub: "在分析页点星标收藏的组合\n会出现在这里", button: "去分析页") { model.go(tab: .analysis) }
            } else {
                Carousel(count: list.count, index: Binding(
                    get: { list.firstIndex { $0.id == model.condHomeSel } ?? 0 },
                    set: { if $0 < list.count { model.condHomeSel = list[$0].id } }
                ), card: { i in
                    let c = list[min(i, list.count - 1)]
                    HeroNumber(title: i == 0 ? "最冷条件" : "第 \(i + 1) 冷", label: c.id, value: c.current,
                               pills: [("倍数", c.multipleText), ("平均", "\(c.average)")])
                }, tapCentered: { i in
                    model.analyse(list[min(i, list.count - 1)].nums)
                })
                .id("\(model.condHomeKind)-\(list.count)")
                Group {
                    if model.condHomeKind == 3 {
                        // 收藏可能不止 16 个：高度和 16 格一样，里面上下滑
                        homeGrid(Array(repeating: list[0], count: 16), selected: nil).hidden()
                            .overlay(alignment: .top) {
                                ScrollView { homeGrid(list, selected: selected) }.scrollIndicators(.hidden)
                            }
                    } else {
                        homeGrid(list, selected: selected)
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 14)
                .card(30)
                .padding(.horizontal, 16)
            }
        }
        .onAppear { if model.condHomeSel == nil { model.condHomeSel = list.first?.id } }
    }

    private func homeGrid(_ list: [Condition], selected: String?) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 10) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, c in
                NumberCell(label: c.id, value: 0, hot: c.multiple > 1, selected: c.id == selected, size: 38,
                           text: c.multipleText, tint: Theme.blue)
                    .onTapGesture { model.condHomeSel = c.id }
                    .comboMenu(c.nums, model: model)
            }
        }
    }
}

/// 子页面「全部条件」：搜索、首号快选、四列网格
struct AllConditionsView: View {
    @EnvironmentObject private var model: Model
    @FocusState private var typing: Bool

    var body: some View {
        let list = model.allConditions()
        VStack(spacing: 10) {
            header
            search
            SegmentBar(items: ["全部", "二串", "三串"], selected: model.condKind) { model.condKind = $0 }
                .padding(.horizontal, 16)
            firstPicker
            grid(list)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            RoundButton(icon: "ic-chevron-left") { withAnimation(.easeInOut(duration: 0.25)) { model.condAll = false } }
            Text("全部条件").font(.system(size: 28, weight: .heavy)).lineLimit(1)
            Spacer(minLength: 0)
            RoundButton(icon: "ic-sliders-horizontal", active: model.filter?.isOn == true) { typing = false; model.open(.filter) }
            RoundButton(icon: "ic-arrow-down-up", flip: model.condDir > 0) {
                model.condDir = -model.condDir
                model.show(model.condDir < 0 ? "遗漏倍数从高到低" : "遗漏倍数从低到高")
            }
        }
        .frame(height: 56)
        .padding(.horizontal, 16)
    }

    private var search: some View {
        HStack(spacing: 8) {
            Icon("ic-search", 18).foregroundStyle(Theme.muted)
            TextField("搜索条件编号，如 0315", text: $model.condQuery)
                .font(.system(size: 15)).keyboardType(.numberPad).focused($typing)
                .onChange(of: model.condQuery) { _, q in
                    let clean = String(q.filter { !$0.isWhitespace }.prefix(6))
                    if clean != q { model.condQuery = clean }
                }
            if !model.condQuery.isEmpty {
                Button { model.condQuery = ""; typing = false } label: {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                        .frame(width: 28, height: 28)
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 16).frame(height: 44).card(22)
        .padding(.horizontal, 16)
    }

    private var firstPicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(0..<28, id: \.self) { i in
                        Ball(text: twoDigits[i], size: 38, hot: i == model.condFirst, font: 13)
                            .id(i)
                            .onTapGesture {
                                model.condFirst = i
                                UISelectionFeedbackGenerator().selectionChanged()
                            }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .mask(HStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing).frame(width: 16)
                Color.black
                LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing).frame(width: 16)
            })
            .opacity(model.condQuery.isEmpty ? 1 : 0.35)
            .padding(.vertical, -8)
            .onAppear { proxy.scrollTo(model.condFirst, anchor: .center) }
        }
    }

    private func grid(_ list: [Condition]) -> some View {
        Group {
            if list.isEmpty {
                Text("没有符合的条件").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .padding(.top, 70)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 0) {
                        ForEach(list) { c in
                            let hot = c.current > c.average
                            VStack(spacing: 3) {
                                Ball(text: c.id, size: 38, hot: hot, font: c.id.count > 4 ? 9 : 12)
                                Text(c.multipleText).font(.system(size: 13, weight: .bold)).monospacedDigit()
                                    .foregroundStyle(hot ? Theme.blue : Theme.ink)
                            }
                            .frame(maxWidth: .infinity).frame(height: 74)
                            .contentShape(Rectangle())
                            .onTapGesture { typing = false; model.analyse(c.nums) }
                            .comboMenu(c.nums, model: model)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.immediately)
                .id("\(model.condKind)-\(model.condFirst)-\(model.condDir)-\(model.condQuery)")
            }
        }
        .frame(minHeight: 120)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .card(30)
        .padding(.horizontal, 16)
    }
}
