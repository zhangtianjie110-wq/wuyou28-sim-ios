import SwiftUI

/// 一个条件（二串或三串组合）在当期的数值
struct Condition: Identifiable {
    let nums: [Int]
    let id: String          // 条件编号
    let current: Int        // 当前遗漏
    let odds: Double
    let times: Int          // 出现过几次
    var tail: Int?          // 尾数条件（a × 10 + b），这时 nums 是空的
    var multiple: Double { Double(current) / odds }     // 遗漏 ÷ 赔率，和网页版、首页、出现记录同一个算法
}

private let twoDigits = (0..<28).map { String(format: "%02d", $0) }

enum ConditionCatalog {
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
        return Condition(nums: nums, id: ConditionCatalog.ids[nums] ?? joinCode(nums), current: s.current, odds: oddsValue(nums), times: s.count)
    }

    private func matches(_ c: Condition, _ f: CondFilter?) -> Bool {
        Self.passes(c, f, lastGap: { lastGap(c.nums) }, share: { share(c.nums, within: $0, recent: $1) })
    }

    /// 筛选规则本身；不读写 Model，后台线程也能用
    nonisolated static func passes(_ c: Condition, _ f: CondFilter?, lastGap: () -> Int?,
                       share: (Double, Int?) -> Double) -> Bool {
        guard let f, f.isOn else { return true }
        func inRange(_ v: Double, _ lo: Double, _ hi: Double?, _ base: Double) -> Bool {
            (lo == base && hi == nil) || (v >= lo && v <= (hi ?? .infinity))
        }
        if !inRange(c.multiple, f.curLo, f.curHi, 0) { return false }
        if f.lastLo != 0 || f.lastHi != nil {
            guard let gap = lastGap(), inRange(Double(gap) / c.odds, f.lastLo, f.lastHi, 0) else { return false }
        }
        if f.oddLo != CondFilter.oddFloor || f.oddHi != nil,
           !inRange(c.odds, f.oddLo, f.oddHi, CondFilter.oddFloor) { return false }
        if let least = f.shareP, share(f.shareK, f.shareN) < least { return false }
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

    /// 搜索时不分二串三串、不看首号，在全部条件里找
    private func searchPool() -> [[Int]] {
        let kind = condSearching ? 0 : condKind
        let first = condSearching ? nil : condFirst
        let digits = condQuery.filter(\.isNumber)
        if !condQuery.isEmpty && digits.isEmpty { return [] }
        if digits.isEmpty { return condNumbers(kind: kind, first: first) }
        return ConditionCatalog.searchable.compactMap { item in
            guard kind == 0 || item.numbers.count == kind + 1 else { return nil }
            return item.id.contains(digits) || item.digits.contains(digits) ? item.numbers : nil
        }
    }

    /// 搜索是在全部条件里找，不受筛选影响
    private var activeFilter: CondFilter? { condSearching ? nil : filter }

    private func filterKey(_ f: CondFilter?) -> String {
        f.map { "\($0.curLo),\($0.curHi ?? -1),\($0.lastLo),\($0.lastHi ?? -1),\($0.oddLo),\($0.oddHi ?? -1),\($0.shareK),\($0.shareP ?? -1),\($0.shareN ?? -1)" } ?? ""
    }

    private var rankingKey: String {
        "\(historyRevision)-\(condKind)-\(condSearching)-\(condFirst ?? -1)-\(condQuery)-\(filterKey(activeFilter))"
    }

    var condListKey: String { "\(rankingKey)-\(condDir)-\(favoriteRevision)" }

    func allConditions() -> [Condition] {
        let key = rankingKey
        let ranked = cached(key) {
            let list = searchPool().map(condition).filter { matches($0, activeFilter) }
            return list.sorted { $0.multiple != $1.multiple ? $0.multiple > $1.multiple : $0.id < $1.id }
        }
        return condDir < 0 ? ranked : cached("reverse-" + key) { Array(ranked.reversed()) }
    }

    /// 条件页正在看尾数
    var onTails: Bool { condTail && !condFav && !condSearching }

    /// 「尾数」标签：100 个尾数条件，和二串、三串用同一份筛选
    func tailConditions() -> [Condition] {
        let f = filter?.forTails, dir = condDir
        return cached("tails-\(historyRevision)-\(filterKey(f))-\(dir)") {
            Self.tailConditions(tailItems(), f, historySnapshot).sorted {
                $0.current != $1.current ? ($0.current > $1.current) == (dir < 0) : $0.id < $1.id
            }
        }
    }

    nonisolated private static func tailConditions(_ items: [Summary], _ f: CondFilter?, _ index: HistoryIndex) -> [Condition] {
        items.indices.map { t in
            Condition(nums: [], id: "\(t / 10)\(t % 10)", current: items[t].current, odds: tailOdds(t), times: items[t].count, tail: t)
        }.filter { c in
            let t = c.tail ?? 0
            return passes(c, f, lastGap: { index.tailPrevious(t) }, share: { index.tailShare(t, within: $0, recent: $1) ?? 0 })
        }
    }

    /// 同步数一遍（检查脚本用）；和面板在后台用的是同一段计算
    func conditionCount(_ draft: CondFilter) -> Int { conditionTallyJob(draft)().count }

    /// 不用算或者已经算好的数量，马上就能给出；否则返回 nil，交给后台去数
    func quickConditionTally(_ draft: CondFilter) -> CondTally? {
        if onTails { return conditionTallyJob(draft)() }        // 只有 100 个，直接数
        if !draft.isOn { return CondTally(count: searchPool().count) }
        if draft == activeFilter { return CondTally(allConditions(), draft) }
        return nil
    }

    /// 把要数的条件和历史数据打包好，可以拿到后台线程去数，转滚轮时主线程不卡
    func conditionTallyJob(_ draft: CondFilter) -> @Sendable () -> CondTally {
        let index = historySnapshot
        if onTails {
            let items = tailItems()
            return { CondTally(Model.tailConditions(items, draft.forTails, index), draft) }
        }
        let pool = searchPool()
        return {
            guard draft.isOn else { return CondTally(count: pool.count) }
            return CondTally(pool.compactMap { numbers in
                let s = index.summary(numbers)
                let c = Condition(nums: numbers, id: "", current: s.current, odds: oddsValue(numbers), times: s.count)
                let ok = Model.passes(c, draft, lastGap: { index.previous(numbers) },
                                      share: { index.share(numbers, within: $0, recent: $1) ?? 0 })
                return ok ? c : nil
            }, draft)
        }
    }
}

/// 筛选面板要的数：剩多少个条件，其中多少个还没出现够「最近出现」选的次数
struct CondTally: Equatable {
    var count: Int
    var few = 0
}

extension CondTally {
    init(_ list: [Condition], _ f: CondFilter) {
        self.init(count: list.count, few: f.shareN.map { n in list.count(where: { $0.times < n }) } ?? 0)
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
                SegmentBar(items: ["二串", "三串", "尾数", "收藏"],
                           selected: model.condFav ? 3 : model.condTail ? 2 : max(0, min(1, model.condKind - 1))) { i in
                    model.condFav = i == 3
                    model.condTail = i == 2
                    if i < 2 { model.condKind = i + 1 }
                }
                .padding(.horizontal, 16)
            }
            if model.condFav && !model.condSearching {
                FavGrid(items: model.favoriteConditions(), model: model) { f in
                    if let t = f.tail { model.analyseTail(t) } else { model.analyse(f.nums) }
                }
            } else if model.condTail && !model.condSearching {
                TailGrid(list: model.tailConditions(), dir: model.condDir) { model.analyseTail($0) }
            } else {
                if !model.condSearching { firstPicker }
                CondGrid(key: model.condListKey, place: "\(model.condKind)-\(model.condSearching)-\(model.condFirst ?? -1)-\(model.condDir)-\(model.condQuery)", list: model.allConditions(), model: model) { c in
                    typing = false
                    model.analyse(c.nums)
                }
                .equatable()
            }
            Spacer(minLength: 0)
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
                        .scaledFont(16).keyboardType(.numberPad).focused($typing)
                        .onChange(of: model.condQuery) { _, q in
                            let clean = String(q.filter { !$0.isWhitespace }.prefix(6))
                            if clean != q { model.condQuery = clean }
                        }
                    if !model.condQuery.isEmpty {
                        Button { model.condQuery = "" } label: {
                            Image(systemName: "xmark").scaledFont(13, .semibold).foregroundStyle(Theme.muted)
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
                    Text("取消").scaledFont(15, .semibold).foregroundStyle(Theme.blue)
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
                Text("条件").scaledFont(28, .heavy)
                Spacer(minLength: 0)
                RoundButton(icon: "ic-search") {
                    withAnimation(.spring(duration: 0.3)) { model.condSearching = true }
                }
                .accessibilityLabel("搜索")
                if !model.condFav {     // 收藏不筛选（同网页版）
                    let filter = model.condTail ? model.filter?.forTails : model.filter
                    RoundButton(icon: "ic-sliders-horizontal", active: filter?.isOn == true) { typing = false; model.open(.filter) }
                        .accessibilityLabel("筛选")
                }
                RoundButton(icon: "ic-arrow-down-up", flip: model.condDir > 0) {
                    model.toggleSort()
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
                        Button {
                            model.condFirst = model.condFirst == i ? nil : i
                            Haptics.selection()
                        } label: {
                            Ball(text: twoDigits[i], size: 38, hot: i == model.condFirst, font: 13)
                        }
                        .buttonStyle(PressStyle())
                        .id(i)
                        .accessibilityLabel("首号 \(i)")
                        .accessibilityIdentifier("first-\(i)")
                        .accessibilityAddTraits(model.condFirst == i ? .isSelected : [])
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

/// 卡片高度跟着内容走：条件少时卡片就矮，下面不留空框；条件多时最高到底栏上面，里面上下滑
private struct FitScroll<Content: View>: View {
    @Environment(Model.self) private var model
    @ViewBuilder var content: () -> Content
    @State private var height: CGFloat = 0
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                content()
                    .id("top")
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height = $0 }
            }
            .onChange(of: model.topTaps) {
                if model.tab == .cond { withAnimation { proxy.scrollTo("top", anchor: .top) } }
            }
        }
        .frame(maxHeight: height > 0 ? height : .infinity)
        .scrollBounceBehavior(.basedOnSize)
    }
}

/// 一格：号码球 + 遗漏 ÷ 赔率的百分比，按四档上色
private struct CondCell: View {
    let text: String
    let multiple: Double
    var font: CGFloat = 12
    var body: some View {
        let tier = Tier.of(Int((multiple * 100).rounded()))
        VStack(spacing: 3) {
            TierBall(text: text, size: 38, tier: tier, font: font)
            Text("\(Int((multiple * 100).rounded()))%").scaledFont(13, .bold).monospacedDigit()
                .foregroundStyle(Tier.text[tier])
                .offset(x: 3)       // 和首页遗漏一样，数字对齐上面的号码
        }
        .frame(maxWidth: .infinity).frame(height: 74)
        .contentShape(Rectangle())
    }
}

/// 筛选以后一个都不剩
private struct NoMatch: View {
    var body: some View {
        Text("没有符合的条件").scaledFont(14).foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity).padding(.vertical, 50)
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
                NoMatch()
            } else {
                FitScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 0) {
                        ForEach(list, id: \.nums) { c in
                            Button { pick(c) } label: { CondCell(text: c.id, multiple: c.multiple, font: c.id.count > 4 ? 9 : 12) }
                                .buttonStyle(PressStyle())
                                .comboMenu(c.nums, model: model)
                                .accessibilityIdentifier("cond-" + joinCode(c.nums))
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

/// 收藏：分析页点星标、条件长按收藏的都在这里；长按可以取消收藏
private struct FavGrid: View {
    let items: [FavItem]
    let model: Model
    let pick: (FavItem) -> Void
    var body: some View {
        GridCard {
            if items.isEmpty {
                VStack(spacing: 8) {
                    Icon("ic-star", 34).foregroundStyle(Theme.muted)
                    Text("还没有收藏").scaledFont(15, .bold)
                    Text("长按条件，或在分析页点星标收藏").scaledFont(13).foregroundStyle(Theme.muted)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 40)
            } else {
                FitScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 0) {
                        ForEach(items) { f in
                            let cell = Button { pick(f) } label: {
                                CondCell(text: f.text, multiple: f.multiple, font: f.tail != nil ? 15 : f.text.count > 4 ? 9 : 12)
                            }
                                .buttonStyle(PressStyle())
                                .accessibilityIdentifier("fav-" + f.key)
                            if f.tail == nil {
                                cell.comboMenu(f.nums, model: model)
                            } else {
                                cell.contextMenu {
                                    Button { model.toggleStar(key: f.key) } label: {
                                        Label("取消收藏", systemImage: "star.slash")
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
            }
        }
    }
}

/// 尾数：100 个条件（上一期尾 a、这一期尾 b），球里写 ab，赔率 100，倍数 = 当前遗漏 ÷ 100
private struct TailGrid: View {
    let list: [Condition]
    let dir: Int
    let pick: (Int) -> Void
    var body: some View {
        GridCard {
            if list.isEmpty {
                NoMatch()
            } else {
                FitScroll {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 0) {
                        ForEach(list, id: \.id) { c in
                            Button { pick(c.tail ?? 0) } label: { CondCell(text: c.id, multiple: c.multiple, font: 15) }
                                .buttonStyle(PressStyle())
                                .accessibilityIdentifier("tail-\(c.tail ?? 0)")
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 6)
                }
                .scrollIndicators(.hidden)
                .id(dir)
            }
        }
    }
}

/// 收藏标签里的一格
struct FavItem: Identifiable {
    let key: String
    let text: String        // 条件编号，单个和值是两位数，尾数是 ab
    let nums: [Int]
    let tail: Int?
    let multiple: Double
    var id: String { key }
}

// 收藏标签要用尾数统计，放在检查脚本截取的范围外面
extension Model {
    /// 「收藏」标签：全部收藏（组合、单个和值、尾数），按遗漏倍数排序
    func favoriteConditions() -> [FavItem] {
        let tails = starred.contains { $0.hasPrefix("尾") } ? tailItems() : []
        let list: [FavItem] = starred.compactMap { key in
            if key.hasPrefix("尾") {
                guard let t = Int(key.dropFirst()), tails.indices.contains(t) else { return nil }
                return FavItem(key: key, text: "\(t / 10)\(t % 10)", nums: [], tail: t,
                               multiple: Double(tails[t].current) / 100)
            }
            let nums = parseKey(key)
            guard !nums.isEmpty else { return nil }     // 分析页可以收藏任意号码，不在条件库里的显示号码
            let c = condition(nums)
            return FavItem(key: key, text: c.id, nums: nums, tail: nil, multiple: c.multiple)
        }
        let ranked = list.sorted { $0.multiple != $1.multiple ? $0.multiple > $1.multiple : $0.text < $1.text }
        return condDir < 0 ? ranked : Array(ranked.reversed())
    }
}
