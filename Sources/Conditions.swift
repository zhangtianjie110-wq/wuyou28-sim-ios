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
    static func includes(_ numbers: [Int]) -> Bool {
        if numbers.count == 1 { return (0...27).contains(numbers[0]) }
        return ids[numbers] != nil
    }

    static let all = ids.keys.sorted { $0.lexicographicallyPrecedes($1) }
    static let byFirst = Dictionary(grouping: all, by: { $0[0] })
    static let searchable = all.map { numbers in
        (numbers: numbers, id: ids[numbers] ?? "", digits: numbers.map { twoDigits[$0] }.joined())
    }
    static let ids: [[Int]: String] = {
        guard let url = Bundle.main.url(forResource: "ConditionIDs", withExtension: "txt"),
              let content = try? String(contentsOf: url, encoding: .utf8) else { return [:] }
        var ids: [[Int]: String] = [:]
        var previous = 0
        for line in content.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: " ")
            guard parts.count == 2, let code = Int(parts[0]), code > previous,
                  parts[0] == String(format: "%04d", code) else { return [:] }
            previous = code
            let digits = Array(parts[1])
            guard digits.count == 4 || digits.count == 6 else { return [:] }
            let numbers = stride(from: 0, to: digits.count, by: 2).compactMap { Int(String(digits[$0...($0 + 1)])) }
            guard numbers.count == digits.count / 2, numbers.allSatisfy({ (0...27).contains($0) }),
                  ids[numbers] == nil else { return [:] }
            ids[numbers] = String(parts[0])
        }
        guard ids.count == 5870 else { return [:] }
        return ids
    }()
}

extension Model {
    /// kind：0 全部 1 二串 2 三串；first 为 nil 时包含所有首号
    private func condNumbers(kind: Int, first: Int?) -> [[Int]] {
        let pool = first.map { ConditionCatalog.byFirst[$0] ?? [] } ?? ConditionCatalog.all
        return kind == 0 ? pool : pool.filter { $0.count == kind + 1 }
    }

    private func condition(_ nums: [Int]) -> Condition {
        let s = summary(nums)
        return Condition(nums: nums, id: ConditionCatalog.ids[nums] ?? joinCode(nums), current: s.current, average: s.average, mean: s.mean)
    }

    private func matches(_ c: Condition, _ f: CondFilter?) -> Bool {
        Self.passes(c, f, lastGap: { lastGap($0) }, share: { share($0, within: $1) })
    }

    /// 筛选规则本身；不读写 Model，后台线程也能用
    nonisolated static func passes(_ c: Condition, _ f: CondFilter?, lastGap: ([Int]) -> Int,
                       share: ([Int], Double) -> Double) -> Bool {
        guard let f, f.isOn else { return true }
        func inRange(_ v: Double, _ lo: Double, _ hi: Double?, _ base: Double) -> Bool {
            (lo == base && hi == nil) || (v >= lo && v <= (hi ?? .infinity))
        }
        if !inRange(c.multiple, f.curLo, f.curHi, 0) { return false }
        if f.lastLo != 0 || f.lastHi != nil,
           (c.mean == 0 || !inRange(Double(lastGap(c.nums)) / c.mean, f.lastLo, f.lastHi, 0)) { return false }
        if f.oddLo != CondFilter.oddFloor || f.oddHi != nil,
           !inRange(oddsValue(c.nums), f.oddLo, f.oddHi, CondFilter.oddFloor) { return false }
        if let least = f.shareP, share(c.nums, f.shareK) < least { return false }
        return true
    }

    private func cached(_ key: String, _ build: () -> [Condition]) -> [Condition] {
        if let list = condCache[key] { return list }
        if condCache.count >= 8, let victim = condCache.keys.first {
            condCache.removeValue(forKey: victim)
        }
        let list = build()
        condCache[key] = list
        return list
    }

    var hasCatalogFavorites: Bool {
        starred.contains { ConditionCatalog.includes(parseKey($0)) }
    }

    /// 搜索时不分二串三串、不看首号，在全部条件里找
    private func searchPool() -> [[Int]] {
        let kind = condSearching ? 0 : condKind
        let first = condSearching ? nil : condFirst
        let digits = condQuery.filter(\.isNumber)
        if !condQuery.isEmpty && digits.isEmpty { return [] }
        if kind == 3 {
            return starred.map(parseKey).filter { numbers in
                guard ConditionCatalog.includes(numbers) else { return false }
                if digits.isEmpty { return first == nil || numbers.first == first }
                return ConditionCatalog.ids[numbers]?.contains(digits) == true || joinCode(numbers).contains(digits)
            }
        }
        if digits.isEmpty { return condNumbers(kind: kind, first: first) }
        return ConditionCatalog.searchable.compactMap { item in
            guard kind == 0 || item.numbers.count == kind + 1 else { return nil }
            return item.id.contains(digits) || item.digits.contains(digits) ? item.numbers : nil
        }
    }

    private var rankingKey: String {
        let f = filter.map { "\($0.curLo),\($0.curHi ?? -1),\($0.lastLo),\($0.lastHi ?? -1),\($0.oddLo),\($0.oddHi ?? -1),\($0.shareK),\($0.shareP ?? -1)" } ?? ""
        return "\(historyRevision)-\(condKind)-\(condSearching)-\(condFirst ?? -1)-\(condQuery)-\(f)-\(condKind == 3 ? favoriteRevision : 0)"
    }

    var condListKey: String { "\(rankingKey)-\(condDir)-\(favoriteRevision)" }

    func allConditions() -> [Condition] {
        let key = rankingKey
        let ranked = cached(key) {
            let list = searchPool().map(condition).filter { matches($0, filter) }
            return list.sorted { $0.multiple > $1.multiple }
        }
        return condDir < 0 ? ranked : cached("reverse-" + key) { Array(ranked.reversed()) }
    }

    /// 同步数一遍（检查脚本用）；和面板在后台用的是同一段计算
    func conditionCount(_ draft: CondFilter) -> Int { conditionCountJob(draft)() }

    /// 不用算或者已经算好的数量，马上就能给出；否则返回 nil，交给后台去数
    func quickConditionCount(_ draft: CondFilter) -> Int? {
        if !draft.isOn { return searchPool().count }
        if draft == filter { return allConditions().count }
        return nil
    }

    /// 把要数的条件和历史数据打包好，可以拿到后台线程去数，转滚轮时主线程不卡
    func conditionCountJob(_ draft: CondFilter) -> @Sendable () -> Int {
        let pool = searchPool()
        let index = historySnapshot
        return {
            guard draft.isOn else { return pool.count }
            var shares: [[Int]: Double] = [:]
            return pool.reduce(into: 0) { count, numbers in
                let s = index.summary(numbers)
                let c = Condition(nums: numbers, id: "", current: s.current, average: s.average, mean: s.mean)
                let ok = Model.passes(c, draft, lastGap: { index.previous($0) ?? 0 }, share: { nums, k in
                    if let saved = shares[nums] { return saved }
                    let value = index.share(nums, within: k) ?? 0
                    shares[nums] = value
                    return value
                })
                if ok { count += 1 }
            }
        }
    }
}

struct ConditionsView: View {
    @Environment(Model.self) private var model
    let bottomSpace: CGFloat
    @FocusState private var typing: Bool

    var body: some View {
        VStack(spacing: 10) {
            header
            if !model.condSearching {
                SegmentBar(items: ["二串", "三串", "尾数"], selected: model.condTail ? 2 : max(0, min(1, model.condKind - 1))) { i in
                    model.condTail = i == 2
                    if i < 2 { model.condKind = i + 1 }
                }
                .padding(.horizontal, 16)
            }
            if model.condTail && !model.condSearching {
                TailGrid(items: model.tailItems(), dir: model.condDir) { model.analyseTail($0) }
            } else {
                if !model.condSearching { firstPicker }
                CondGrid(key: model.condListKey, place: "\(model.condKind)-\(model.condSearching)-\(model.condFirst ?? -1)-\(model.condDir)-\(model.condQuery)", list: model.allConditions(), model: model) { c in
                    typing = false
                    model.analyse(c.nums)
                }
                .equatable()
            }
        }
        .padding(.bottom, bottomSpace)
    }

    /// 标题行：右边是搜索、筛选、排序；点搜索后整行变成搜索框
    @ViewBuilder private var header: some View {
        if model.condSearching {
            HStack(spacing: 10) {
                HStack(spacing: 8) {
                    Icon("ic-search", 18).foregroundStyle(Theme.muted)
                    TextField("搜索条件编号，如 0315", text: Bindable(model).condQuery)
                        .font(.system(size: 16)).keyboardType(.numberPad).focused($typing)
                        .onChange(of: model.condQuery) { _, q in
                            let clean = String(q.filter { !$0.isWhitespace }.prefix(6))
                            if clean != q { model.condQuery = clean }
                        }
                    if !model.condQuery.isEmpty {
                        Button { model.condQuery = "" } label: {
                            Image(systemName: "xmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
                                .frame(width: 28, height: 28)
                        }.buttonStyle(.plain).accessibilityLabel("清空")
                    }
                }
                .padding(.horizontal, 14).frame(height: 42).card(21)
                Button {
                    typing = false
                    withAnimation(.spring(duration: 0.3)) {
                        model.condQuery = ""
                        model.condSearching = false
                    }
                } label: {
                    Text("取消").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.blue)
                }.buttonStyle(.plain)
            }
            .frame(height: 56)
            .padding(.horizontal, 16)
            .transition(.opacity)
            .task {
                try? await Task.sleep(for: .milliseconds(60))
                typing = true
            }
        } else {
            HStack(spacing: 10) {
                Text("条件").font(.system(size: 28, weight: .heavy))
                Spacer(minLength: 0)
                RoundButton(icon: "ic-search") {
                    withAnimation(.spring(duration: 0.3)) { model.condSearching = true }
                }
                .accessibilityLabel("搜索")
                RoundButton(icon: "ic-sliders-horizontal", active: model.filter?.isOn == true) { typing = false; model.open(.filter) }
                    .accessibilityLabel("筛选")
                RoundButton(icon: "ic-arrow-down-up", flip: model.condDir > 0) {
                    model.condDir = -model.condDir
                    model.show(model.condDir < 0 ? "遗漏倍数从高到低" : "遗漏倍数从低到高")
                }
                .accessibilityLabel("排序")
            }
            .frame(height: 56)
            .padding(.horizontal, 20)
        }
    }

    /// 首号左右滑；点一下只看这个首号，再点一下看全部
    private var firstPicker: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(0..<28, id: \.self) { i in
                        Ball(text: twoDigits[i], size: 38, hot: i == model.condFirst, font: 13)
                            .id(i)
                            .accessibilityIdentifier("first-\(i)")
                            .accessibilityAddTraits(model.condFirst == i ? .isSelected : [])
                            .onTapGesture {
                                model.condFirst = model.condFirst == i ? nil : i
                                Haptics.selection()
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
            .padding(.vertical, -8)
            .onAppear { if let first = model.condFirst { proxy.scrollTo(first, anchor: .center) } }
        }
    }
}

/// 条件网格的外框：圆角玻璃卡片，里面上下滑
private struct GridCard<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        content()
            .frame(minHeight: 120)
            .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
            .card(30)
            .padding(.horizontal, 16)
    }
}

/// 一格：号码球 + 遗漏倍数，按四档上色
private struct CondCell: View {
    let text: String
    let multiple: Double
    var font: CGFloat = 12
    var body: some View {
        let tier = Tier.of(Int((multiple * 100).rounded()))
        VStack(spacing: 3) {
            TierBall(text: text, size: 38, tier: tier, font: font)
            Text(String(format: "%.1f倍", (multiple * 10).rounded() / 10)).font(.system(size: 13, weight: .bold)).monospacedDigit()
                .foregroundStyle(Tier.text[tier])
        }
        .frame(maxWidth: .infinity).frame(height: 74)
        .contentShape(Rectangle())
    }
}

/// 四列网格。条件很多，单独成一个视图：倒计时每秒跳动时不用跟着重算
private struct CondGrid: View, Equatable {
    let key: String
    let place: String           // 换了分类、首号、排序、搜索才回到顶部
    let list: [Condition]
    let model: Model
    let pick: (Condition) -> Void

    nonisolated static func == (a: CondGrid, b: CondGrid) -> Bool { a.key == b.key }

    var body: some View {
        GridCard {
            if list.isEmpty {
                Text("没有符合的条件").font(.system(size: 14)).foregroundStyle(Theme.muted)
                    .padding(.top, 70)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 0) {
                        ForEach(list, id: \.nums) { c in
                            CondCell(text: c.id, multiple: c.multiple, font: c.id.count > 4 ? 9 : 12)
                                .onTapGesture { pick(c) }
                                .comboMenu(c.nums, model: model)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.immediately)
                .id(place)
            }
        }
    }
}

/// 尾数：100 个条件（上一期尾 a、这一期尾 b），球里写 ab，赔率 100，倍数 = 当前遗漏 ÷ 100
private struct TailGrid: View {
    let items: [Summary]
    let dir: Int
    let pick: (Int) -> Void
    var body: some View {
        let order = items.indices.sorted {
            items[$0].current != items[$1].current ? (items[$0].current > items[$1].current) == (dir < 0) : $0 < $1
        }
        GridCard {
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 0) {
                    ForEach(order, id: \.self) { t in
                        CondCell(text: "\(t / 10)\(t % 10)", multiple: Double(items[t].current) / 100, font: 15)
                            .onTapGesture { pick(t) }
                            .accessibilityElement(children: .combine)
                            .accessibilityAddTraits(.isButton)
                            .accessibilityIdentifier("tail-\(t)")
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 6)
            }
            .scrollIndicators(.hidden)
            .id(dir)
        }
    }
}
