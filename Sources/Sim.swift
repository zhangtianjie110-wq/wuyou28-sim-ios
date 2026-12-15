import SwiftUI

private let upColor = Color(0xe5362c, 0xff6b62)
private let downColor = Color(0x14a58c, 0x35c9b0)
private func tone(_ v: Decimal) -> Color { v > 0 ? upColor : v < 0 ? downColor : Theme.muted }
private let stages = ["第一关", "第二关", "第三关"]

/// 周一开头的日历
struct Days {
    static var calendar: Calendar { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; return c }
    static func month(_ date: Date) -> [Date?] {
        let c = calendar
        let first = c.date(from: c.dateComponents([.year, .month], from: date))!
        let blank = (c.component(.weekday, from: first) + 5) % 7
        let count = c.range(of: .day, in: .month, for: first)!.count
        return Array(repeating: nil, count: blank) + (0..<count).map { c.date(byAdding: .day, value: $0, to: first) }
    }
    /// 包含今天的两周
    static func fortnight(_ date: Date) -> [Date?] {
        let c = calendar
        let back = (c.component(.weekday, from: date) + 5) % 7
        let monday = c.date(byAdding: .day, value: -back - 7, to: c.startOfDay(for: date))!
        return (0..<14).map { c.date(byAdding: .day, value: $0, to: monday) }
    }
    static func monthSum(_ ledger: [String: Decimal], _ date: Date) -> Decimal {
        let prefix = String(Model.dayKey(date).prefix(7))
        return ledger.filter { $0.key.hasPrefix(prefix) }.values.reduce(0, +)
    }
}

struct DayGrid: View {
    @EnvironmentObject private var model: Model
    let days: [Date?]
    let height: CGFloat
    var picked = Date()
    var pick: ((Date) -> Void)?
    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        VStack(spacing: 4) {
            LazyVGrid(columns: columns) {
                ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { Text($0).font(.system(size: 11)).foregroundStyle(Theme.muted) }
            }
            LazyVGrid(columns: columns, spacing: 4) {
                ForEach(days.indices, id: \.self) { i in
                    if let day = days[i] { cell(day) } else { Color.clear.frame(height: height) }
                }
            }
        }
    }
    private func cell(_ day: Date) -> some View {
        let value = model.ledger[Model.dayKey(day)]
        let selected = Model.dayKey(day) == Model.dayKey(picked)
        let fill = (value ?? 0) > 0 ? upColor.opacity(0.13) : (value ?? 0) < 0 ? downColor.opacity(0.14) : Color.clear
        return VStack(spacing: 2) {
            Text("\(Days.calendar.component(.day, from: day))").font(.system(size: 13, weight: .semibold))
                .foregroundStyle(value != nil || selected ? Theme.ink : Theme.muted)
            if let value { Text(money(value)).font(.system(size: 10, weight: .heavy)).foregroundStyle(tone(value)).lineLimit(1).minimumScaleFactor(0.6) }
        }
        .frame(maxWidth: .infinity).frame(height: height)
        .background(fill, in: RoundedRectangle(cornerRadius: 14))
        .overlay { if selected { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.blue, lineWidth: 2) } }
        .contentShape(Rectangle())
        .onTapGesture { if let pick { pick(day) } else { model.open(.calendar) } }
    }
}

struct SimView: View {
    @EnvironmentObject private var model: Model
    let bottomSpace: CGFloat
    @State private var asking: Int?

    var body: some View {
        GeometryReader { geo in
            let tall = geo.size.height > 720
            let day: CGFloat = geo.size.height > 780 ? 62 : tall ? 46 : 32
            let sum = Days.monthSum(model.ledger, Date())
            VStack(spacing: 10) {
                PageTitle(title: "模拟", icon: "ic-calendar", action: { model.open(.calendar) })
                VStack(spacing: 8) {
                    HStack(spacing: 6) {
                        Text("盈亏日历").font(.system(size: 15, weight: .bold))
                        Text("\(Days.calendar.component(.month, from: Date()))月").font(.system(size: 13)).foregroundStyle(Theme.muted)
                        Spacer()
                        Text("本月").font(.system(size: 13)).foregroundStyle(Theme.muted)
                        Text(money(sum)).font(.system(size: 15, weight: .bold)).foregroundStyle(tone(sum))
                        Text("›").foregroundStyle(Theme.muted)
                    }
                    .padding(.horizontal, 4)
                    DayGrid(days: Days.fortnight(Date()), height: day)
                }
                .padding(.horizontal, 10).padding(.vertical, 12).card(28)
                .contentShape(Rectangle())
                .onTapGesture { model.open(.calendar) }
                if let task = model.task {
                    detail(task, tall: tall)
                } else {
                    empty
                }
            }
            .padding(.horizontal, 16)
        }
        .padding(.bottom, bottomSpace)
    }

    /// 还没有任务：三个空白玻璃球
    private var empty: some View {
        VStack(spacing: 0) {
            VStack(spacing: 24) {
                HStack(spacing: 18) {
                    ForEach(0..<3, id: \.self) { _ in Ball(text: "", size: 60) }
                }
                Text("暂时没有模拟任务").font(.system(size: 14)).foregroundStyle(Theme.muted)
            }
            .frame(maxHeight: .infinity)
            BigButton(title: "去分析页选号码", height: 56) { model.go(tab: .analysis) }
        }
    }

    private func detail(_ task: SimTask, tall: Bool) -> some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(model.tasks) { t in
                        let on = t.id == task.id
                        Button { model.selectedTask = t.id } label: {
                            Text(joinCode(t.nums)).font(.system(size: 14, weight: on ? .bold : .regular))
                                .foregroundStyle(on ? Theme.blue : Theme.ink)
                                .frame(minWidth: 88).frame(height: 36)
                                .background { if on { Capsule().fill(Theme.white).shadow(color: .black.opacity(0.1), radius: 4, y: 2) } }
                        }.buttonStyle(.plain)
                    }
                }
                .padding(4)
            }
            .scrollIndicators(.hidden)
            .card(23)
            HStack {
                ForEach(task.nums.indices, id: \.self) { i in
                    VStack(spacing: tall ? 6 : 2) {
                        Ball(text: String(format: "%02d", task.nums[i]), size: tall ? 60 : 46, hot: true, font: tall ? 21 : 17)
                        Text(stages[i]).font(.system(size: 12)).foregroundStyle(Theme.muted)
                    }.frame(maxWidth: .infinity)
                }
            }
            .padding(.vertical, tall ? 13 : 6).card(30)
            .contentShape(Rectangle())
            .onTapGesture {
                for (i, n) in task.nums.prefix(3).enumerated() { model.numbers[i] = n }
                model.segment = min(3, task.nums.count)
                model.slot = model.segment - 1
                model.go(tab: .analysis)
            }
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    tile("本组盈亏", money(task.profit), tone(task.profit))
                    tile("赔率", "\(oddsOf(task.nums))", Theme.blue)
                }
                HStack(spacing: 10) {
                    tile("模拟积分", money(task.stake, sign: false), Theme.blue, edit: true)
                    tile("轮数", "\(task.done)/\(task.total)", Theme.blue, edit: true)
                }
            }
            buttons(task)
        }
    }

    private func tile(_ label: String, _ value: String, _ color: Color, edit: Bool = false) -> some View {
        VStack(spacing: 2) {
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.muted)
            Text(value).font(.system(size: 30, weight: .bold)).monospacedDigit().foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.4)
        }
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .overlay(alignment: .topTrailing) {
            if edit { Icon("ic-pencil", 14).foregroundStyle(Theme.muted).padding(13) }
        }
        .card(28)
        .contentShape(Rectangle())
        .onTapGesture { if edit { model.open(.simEdit) } }
    }

    private func buttons(_ task: SimTask) -> some View {
        let running = task.running && !task.ended
        let confirm = asking == task.id
        return HStack(spacing: 10) {
            Button { toggle(task) } label: {
                HStack(spacing: 9) {
                    Image(systemName: running ? "pause.fill" : "play.fill")
                    Text(running ? "暂停" : "开始")
                }
                .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                .frame(maxWidth: .infinity).frame(height: 56)
                .background(Theme.blueFill, in: Capsule())
            }.buttonStyle(PressStyle())
            Button { remove(task) } label: {
                HStack(spacing: 7) {
                    if !confirm { Icon("ic-trash-2", 18) }
                    Text(confirm ? "确认删除" : "删除")
                }
                .font(.system(size: 16, weight: .bold)).foregroundStyle(confirm ? Color.white : upColor)
                .frame(width: 112, height: 56)
                .background(confirm ? upColor : Theme.white, in: Capsule())
            }.buttonStyle(PressStyle())
        }
    }

    private func toggle(_ task: SimTask) {
        guard let i = model.tasks.firstIndex(where: { $0.id == task.id }) else { return }
        var list = model.tasks
        let restart = list[i].ended
        if restart {
            list[i].done = 0
            list[i].profit = 0
            list[i].running = true
        } else {
            list[i].running.toggle()
        }
        guard model.saveTasks(list) else { return }
        if restart { model.show("重新开始，之前的盈亏留在日历里") }
    }

    private func remove(_ task: SimTask) {
        if asking != task.id {
            asking = task.id
            Task {
                try? await Task.sleep(for: .seconds(3))
                if asking == task.id { asking = nil }
            }
            return
        }
        asking = nil
        guard model.saveTasks(model.tasks.filter { $0.id != task.id }) else { return }
        model.selectedTask = model.tasks.first?.id ?? 0
        model.show("已删除，日历里的盈亏保留")
    }
}

/// 开始模拟 / 修改模拟
struct SimPanel: View {
    @EnvironmentObject private var model: Model
    @State private var editing: SimTask?
    private static let presets: [Decimal] = [0.5, 1, 2, 5]
    @State private var stake: Decimal
    @State private var rounds: Int
    @State private var customStake: Bool
    @State private var customRounds: Bool
    @State private var stakeText: String
    @State private var roundsText: String

    init(editing: SimTask?) {
        _editing = State(initialValue: editing)
        let s = editing?.stake ?? 0.5
        let r = editing?.total ?? 50
        _stake = State(initialValue: s)
        _rounds = State(initialValue: r)
        _customStake = State(initialValue: !Self.presets.contains(s))
        _customRounds = State(initialValue: ![20, 50, 100, 200].contains(r))
        _stakeText = State(initialValue: NSDecimalNumber(decimal: s).stringValue)
        _roundsText = State(initialValue: "\(r)")
    }

    var body: some View {
        BottomPanel(title: editing.map { "修改 \(joinCode($0.nums))" } ?? "开始模拟") {
            if editing == nil {
                HStack(spacing: 16) {
                    ForEach(model.newNumbers.indices, id: \.self) { i in
                        Ball(text: String(format: "%02d", model.newNumbers[i]), size: 52, hot: true, font: 19)
                    }
                }
                Text("赔率 \(oddsOf(model.newNumbers)) · 中了全部滚到下一关").font(.system(size: 13)).foregroundStyle(Theme.muted)
            }
            field("模拟积分", options: Self.presets.map { money($0, sign: false) },
                  selected: customStake ? nil : Self.presets.firstIndex(of: stake), custom: customStake, text: $stakeText, decimal: true) { i in
                if let i { stake = Self.presets[i]; customStake = false } else { customStake = true }
            }
            field("轮数", options: ["20", "50", "100", "200"],
                  selected: customRounds ? nil : [20, 50, 100, 200].firstIndex(of: rounds), custom: customRounds, text: $roundsText, decimal: false) { i in
                if let i { rounds = [20, 50, 100, 200][i]; customRounds = false } else { customRounds = true }
            }
            BigButton(title: editing == nil ? "开始模拟" : "保存") { confirm() }
        }
    }

    private func field(_ label: String, options: [String], selected: Int?, custom: Bool, text: Binding<String>,
                       decimal: Bool, pick: @escaping (Int?) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(label).font(.system(size: 13)).foregroundStyle(Theme.muted)
            HStack(spacing: 8) {
                ForEach(0...options.count, id: \.self) { i in
                    let other = i == options.count
                    let on = other ? custom : selected == i
                    Button { pick(other ? nil : i) } label: {
                        Text(other ? "其他" : options[i]).font(.system(size: 15, weight: .bold))
                            .foregroundStyle(on ? Color.white : Theme.ink)
                            .frame(maxWidth: .infinity).frame(height: 42)
                            .background(on ? Theme.blue : Theme.line, in: Capsule())
                    }.buttonStyle(PressStyle())
                }
            }
            if custom {
                TextField("输入\(label)", text: text).keyboardType(decimal ? .decimalPad : .numberPad)
                    .padding(.horizontal, 18).frame(height: 46).background(Theme.white, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func confirm() {
        let s = customStake ? customPoints(stakeText) ?? 0 : stake
        let r = customRounds ? Int(roundsText) ?? 0 : rounds
        var list = model.tasks
        let index = editing.flatMap { original in list.firstIndex { $0.id == original.id } }
        if editing != nil && index == nil { return model.close() }
        let done = index.map { list[$0].done } ?? 0
        if !(s >= 0.5 && s <= 10000) { return model.show("模拟积分要在 0.5 到 10000 之间") }
        if !(r > done && r <= 1000) { return model.show("轮数要大于 \(done)，最多 1000") }
        if let index {
            list[index].stake = s
            list[index].total = r
            guard model.saveTasks(list) else { return }
            model.close()
            model.show("已保存，下一轮生效")
        } else {
            model.startTask(stake: s, rounds: r)
        }
    }
}

struct CalendarPanel: View {
    @EnvironmentObject private var model: Model
    @State private var picked = Date()
    var body: some View {
        let month = Days.calendar.component(.month, from: Date())
        let sum = Days.monthSum(model.ledger, Date())
        let value = model.ledger[Model.dayKey(picked)]
        BottomPanel(title: "\(month)月盈亏") {
            HStack {
                Text("本月合计").font(.system(size: 13)).foregroundStyle(Theme.muted)
                Spacer()
                Text(money(sum)).font(.system(size: 26, weight: .bold)).foregroundStyle(tone(sum))
            }
            DayGrid(days: Days.month(Date()), height: 50, picked: picked) { picked = $0 }
            HStack {
                Text("\(month)月\(Days.calendar.component(.day, from: picked))日").font(.system(size: 15, weight: .bold))
                Spacer()
                if let value { Text(money(value)).font(.system(size: 22, weight: .bold)).foregroundStyle(tone(value)) }
                else { Text("没有模拟").font(.system(size: 14)).foregroundStyle(Theme.muted) }
            }
            .padding(.horizontal, 18).frame(height: 52).background(Theme.white, in: Capsule())
        }
    }
}
