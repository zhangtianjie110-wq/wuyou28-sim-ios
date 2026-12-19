import SwiftUI
import Observation
import UserNotifications
import Network

private extension UNAuthorizationStatus {
    var permitsAlerts: Bool { self == .authorized || self == .provisional || self == .ephemeral }
}

#if DEBUG
struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
#endif

struct Draw: Identifiable, Equatable, Codable {
    let issue: Int
    let minutes: Int
    let digits: [Int]
    var id: Int { issue }
    var sum: Int { digits[0] + digits[1] + digits[2] }
    var time: String { let m = ((minutes % 1440) + 1440) % 1440; return String(format: "%02d:%02d", m / 60, m % 60) }
    var form: String { (sum >= 14 ? "大" : "小") + (sum % 2 == 0 ? "双" : "单") }
}

let waysTable: [Int] = (0..<28).map { s in
    var n = 0
    for a in 0..<10 { for b in 0..<10 { let c = s - a - b; if c >= 0 && c < 10 { n += 1 } } }
    return n
}
func ways(_ sum: Int) -> Int { waysTable[sum] }
/// 赔率只留一位小数，多余的直接舍去：单个和值赔率 = 1000 ÷ 组合数（13 → 13.3333 → 13.3），
/// 串投赔率 = 各号码赔率相乘后再舍到一位（03 13 → 100 × 13.3333… = 1333.3）
func oddsTenths(_ nums: [Int]) -> Int {
    let top = nums.reduce(10) { total, _ in total * 1000 }
    return top / nums.reduce(1) { $0 * ways($1) }
}
func oddsOf(_ nums: [Int]) -> Decimal { Decimal(oddsTenths(nums)) / 10 }
func oddsValue(_ nums: [Int]) -> Double { Double(oddsTenths(nums)) / 10 }
/// 13.3、1000（整数不写 .0）
func oddsText(_ nums: [Int]) -> String {
    let t = oddsTenths(nums)
    return t % 10 == 0 ? String(t / 10) : "\(t / 10).\(t % 10)"
}
/// 尾数条件 a → b 记成 a × 10 + b；收藏和消息里写成「尾37」
func tailKey(_ tail: Int) -> String { "尾\(tail / 10)\(tail % 10)" }
func parseTail(_ key: String) -> Int? {
    guard key.count == 3, key.hasPrefix("尾"), let value = Int(key.dropFirst()), (0...99).contains(value) else { return nil }
    return value
}
func joinCode(_ nums: [Int]) -> String { nums.map { String(format: "%02d", $0) }.joined() }
func joinKey(_ nums: [Int]) -> String { nums.map { String(format: "%02d", $0) }.joined(separator: " ") }
func parseKey(_ key: String) -> [Int] { key.split(separator: " ").compactMap { Int($0) } }
func customPoints(_ text: String) -> Decimal? {
    guard text.range(of: #"\A(?:[0-9]+(?:\.[0-9]*)?|\.[0-9]+)\z"#, options: .regularExpression) != nil,
          let value = Decimal(string: text, locale: Locale(identifier: "en_US_POSIX")),
          value >= 0.5, value <= 10000 else { return nil }
    return value
}

func money(_ value: Decimal, sign: Bool = true) -> String {
    var original = value
    var rounded = Decimal.zero
    NSDecimalRound(&rounded, &original, 2, .plain)
    if rounded == 0 { return "0" }
    let text = NSDecimalNumber(decimal: abs(rounded)).stringValue
    if rounded < 0 { return "−" + text }
    return sign ? "+" + text : text
}

struct Summary { let current: Int; let average: Int; let count: Int; let odds: String; let mean: Double }
struct Stats { let current: Int; let average: Int; let count: Int; let odds: String; let maximum: Int; let gaps: [Int] }
/// 分析页「出现记录」的一项：第 seq 次在 issue 期开出，距上一次 gap 期；seq 为 nil 是还没开出的当前遗漏
struct Occurrence: Identifiable, Equatable {
    let seq: Int?
    let issue: Int
    let gap: Int
    let percent: Int
    var id: Int { seq ?? 0 }
}
struct MissItem: Identifiable { let id: Int; let current: Int; let average: Int; let maximum: Int }

struct SimTask: Codable, Identifiable {
    var id: Int
    var nums: [Int]
    var done = 0
    var total: Int
    var stake: Decimal
    var profit: Decimal = 0
    var running = true
    var ended: Bool { done >= total }
}

struct Message: Codable, Identifiable, Equatable {
    var id = UUID()
    var code: String?          // nil = 系统消息
    var title: String
    var detail: String
    var date = Date()
    var unread = true
}

/// 条件筛选：当前倍数、上次倍数、实际赔率、出现占比（四项同时生效）
struct CondFilter: Codable, Equatable {
    var tab = 0                 // 面板里打开的是哪一项
    var curLo = 0.0
    var curHi: Double?          // nil = 不限
    var lastLo = 0.0
    var lastHi: Double?
    var oddLo = CondFilter.oddFloor
    var oddHi: Double?
    var oddBase: Double? = CondFilter.oddFloor   // 旧版本没有这一项，那时赔率从 1000 起
    var shareK = 2.5            // 统计倍数
    var shareP: Double?         // 最低占比（%）

    var isOn: Bool {
        curLo != 0 || curHi != nil || lastLo != 0 || lastHi != nil || oddLo != CondFilter.oddFloor || oddHi != nil || shareP != nil
    }

    static let oddFloor = 100.0

    /// 旧版本存下的筛选：最小赔率 1000 表示不筛，换成现在的 100
    static func migrated(_ saved: CondFilter?) -> CondFilter? {
        guard var f = saved, f.oddBase == nil else { return saved }
        if f.oddLo == 1000 { f.oddLo = oddFloor }
        f.oddBase = oddFloor
        return f.isOn ? f : nil
    }
}

enum DrawTiming {
    /// 倒计时到 0 后，服务器抓到结果再传到手机常要十几到几十秒，宽限太短会误报“开奖延迟”
    static let grace: TimeInterval = 60

    static func deadline(previous: Date, received: Date, sameIssue: Bool, now: Date) -> Date {
        guard sameIssue, previous != .distantPast, received <= now else { return received }
        return min(previous, received)
    }

    static func delayed(deadline: Date, now: Date) -> Bool {
        now.timeIntervalSince(deadline) >= grace
    }
}

enum Sheet: Equatable { case period, count, keypad, filter, simNew, simEdit, calendar, records, record }
enum Screen: Equatable { case tabs, messages }
enum Tab: Int, CaseIterable {
    case home, miss, cond, analysis, sim
    var title: String { ["首页", "遗漏", "条件", "分析", "模拟"][rawValue] }
    var icon: String { ["ic-house", "ic-history", "ic-sliders-horizontal", "ic-chart-column", "ic-sim"][rawValue] }
}

private let store = UserDefaults.standard
private func load<T: Decodable>(_ key: String, _ fallback: T) -> T {
    guard let data = store.data(forKey: key), let value = try? JSONDecoder().decode(T.self, from: data) else { return fallback }
    return value
}
private func save<T: Encodable>(_ key: String, _ value: T) {
    guard let encoded = try? JSONEncoder().encode(value) else { return }
    store.set(encoded, forKey: key)
}

/// 用 @Observable：每个页面只在自己读到的数据变化时才刷新，不再是任何一个值变了所有页面一起重算
@MainActor
@Observable
final class Model {
    static var interval = 150

    var tab: Tab = .home
    var screen: Screen = .tabs
    var sheet: Sheet?
    var toast: String?
    var loggedIn = false
    var registering = false

    var draws: [Draw] = []       // 新的在前
    /// 倒计时每秒跳一次。单独放在 countdown 里，只让显示倒计时的小视图跟着刷新，
    /// 不再让所有页面（条件网格、遗漏、分析图表等）每秒整页重算。
    let countdown = Countdown()
    var seconds: Int {
        get { countdown.seconds }
        set { if countdown.seconds != newValue { countdown.seconds = newValue } }
    }
    private(set) var waitingForDraw = false
    var drawing: Bool { waitingForDraw || rolling != nil }
    nonisolated static let rollDuration = 0.58
    nonisolated static let rollStagger = 0.12
    var rolling: Draw?
    var landed: Int?
    var period: Int = load("period", 20) { didSet { save("period", period) } }
    var count: Int = load("count", 100) { didSet { save("count", count) } }   // 0 = 全部

    var segment = 3
    var numbers = [7, 7, 7]
    var slot = 2
    var tail: Int?               // 分析页在看尾数条件（a × 10 + b）；nil = 看号码
    var records: Int = load("records", 20) { didSet { save("records", records) } }   // 出现记录条数
    var record: Occurrence?      // 点开的那条出现记录
    @ObservationIgnored private var profile: LocalProfile?
    @ObservationIgnored private var favoriteStarts: [String: Int] = [:]
    var starred: [String] = [] {
        didSet { favoriteRevision += 1 }
    }
    private(set) var favoriteRevision = 0

    var missSel: Int?            // nil = 倍数最高的那个
    var condKind = 1             // 1 二串 2 三串（0 全部、3 收藏只在内部用）
    var condTail = false         // 条件页在「尾数」标签
    var condSearching = false    // 条件页标题行展开成搜索框
    var condFirst: Int?
    var condQuery = ""
    var condDir: Int = load("condDir", -1) { didSet { save("condDir", condDir) } }   // -1 从高到低
    var filter: CondFilter? = CondFilter.migrated(load("filter", nil)) { didSet { save("filter", filter) } }
    @ObservationIgnored var condCache: [String: [Condition]] = [:]

    private var simulation = LocalProfile.Simulation()
    var tasks: [SimTask] { simulation.tasks }
    var ledger: [String: Decimal] { simulation.ledger }

    func saveTasks(_ list: [SimTask], ledger: [String: Decimal]? = nil) -> Bool {
        let next = LocalProfile.Simulation(tasks: list, ledger: ledger ?? simulation.ledger)
        // 和后台写排在同一个队列里，保证磁盘上的先后顺序和操作顺序一致
        if let profile, !diskQueue.sync(execute: { profile.saveSimulation(next) }) { return false }
        simulation = next
        return true
    }

    /// 模拟每 4 秒跑一轮，写盘放到后台，不占主线程。
    /// 每次写的是完整状态，某次写失败下一轮会整份重写。
    private func saveTasksInBackground(_ list: [SimTask], ledger: [String: Decimal]) -> Bool {
        // 本地数据损坏、不允许覆盖时，和原来一样不推进
        if let profile, !profile.simulationWritable { return false }
        let next = LocalProfile.Simulation(tasks: list, ledger: ledger)
        simulation = next
        guard let profile else { return true }
        diskQueue.async {
            if !profile.saveSimulation(next) { NSLog("Simulation write failed; retrying next round") }
        }
        return true
    }
    private let diskQueue = DispatchQueue(label: "com.wuyou28.sim.disk", qos: .utility)
    var selectedTask = 0
    var newNumbers = [7, 14, 21]

    private typealias Inbox = LocalProfile.Inbox
    @ObservationIgnored private var checkedIssue = 0
    @ObservationIgnored private var inboxNeedsRetry = false
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?
    var messages: [Message] = [] {
        didSet {
            guard profile != nil, pendingWrite == nil else { return }
            pendingWrite = Task { [weak self] in
                guard !Task.isCancelled else { return }
                self?.flushMessages()
            }
        }
    }
    private func flushMessages() {
        pendingWrite?.cancel()
        pendingWrite = nil
        if let profile { inboxNeedsRetry = !profile.writeInbox(messages, issue: checkedIssue) }
    }
    var theme = store.string(forKey: "theme") ?? "auto" { didSet { store.set(theme, forKey: "theme") } }
    var remindHit = store.bool(forKey: "remindHit") { didSet { store.set(remindHit, forKey: "remindHit") } }
    var remindSound = store.object(forKey: "remindSound") as? Bool ?? true { didSet { store.set(remindSound, forKey: "remindSound") } }
    var remindQuiet = store.bool(forKey: "remindQuiet") { didSet { store.set(remindQuiet, forKey: "remindQuiet") } }


    // 首页状态：接真实数据后由数据层设置
    var offline = false          // 断网页
    var loading = false          // 加载中
    var late = false             // 开奖结果延迟
    var maintenance = 0          // 维护剩余秒数，0 = 没在维护
    var maintenanceEnd = "00:30" // 恢复开奖的时间

    private let client = LiveFeed(origin: URL(string: "https://wuyoujnd28.com")!)
    private let presenter = HitPresenter()
    private let network = NWPathMonitor()
    @ObservationIgnored private var connected: Bool?
    private var history = HistoryIndex() {
        didSet {
            clearStatistics()
            historyRevision += 1
        }
    }
    private(set) var historyRevision = 0
    @ObservationIgnored private var gapCache: [[Int]: Stats] = [:]
    @ObservationIgnored private var missCache: [MissItem]?
    @ObservationIgnored private var tailCache: [Summary]?
    @ObservationIgnored private var timeCache: (issue: Int, times: [Int: String])?
    @ObservationIgnored private var shares: [[Int]: Double] = [:]
    @ObservationIgnored private var shareFactor = 0.0
    private func clearStatistics() {
        condCache.removeAll()
        gapCache.removeAll()
        shares.removeAll()
        missCache = nil
        tailCache = nil
    }
    private var clock: Task<Void, Never>?   // 视图不读它，不会引起刷新
    @ObservationIgnored private var simClock: Task<Void, Never>?
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var refreshRequested = true
    @ObservationIgnored private var nextPoll = Date.distantPast
    @ObservationIgnored private var nextAudit = Date.distantPast
    @ObservationIgnored private var retryDelay = 2
    /// 首页“加载中”最多等多久（有缓存时只是补几期，没缓存要下载全部历史，给长一点）
    private static let loadTimeout: Duration = .seconds(15)
    private static let firstLoadTimeout: Duration = .seconds(45)
    @ObservationIgnored private var loadWatchdog: Task<Void, Never>?
    @ObservationIgnored private var loadTimedOut = false
    @ObservationIgnored private var loadRetried = false
    private(set) var deadline = Date.distantPast

    private func openProfile(_ name: String) {
        if pendingWrite != nil || inboxNeedsRetry { flushMessages() }
        inboxNeedsRetry = false
        profile = nil
        let local = LocalProfile(name: name)
        let migrate = name == store.string(forKey: "simLegacyOwnerV2") && !local.migrated
        let initial = [Message(title: "系统消息", detail: "消息中心已支持分类查看")]
        let legacy = migrate ? load("simInboxV1", Inbox(issue: store.integer(forKey: "simAnnouncedIssue"),
            messages: load("messages", initial))) : Inbox(issue: 0, messages: initial)
        var seenStars = Set<String>()
        let savedFavorites = local.read("favoritesV3", fallback: LocalProfile.Favorites?.none)
        let keys = savedFavorites?.keys ?? local.read("stars", fallback: migrate ? load("starred2", [String]()) : [])
        starred = keys.filter {
            let nums = parseKey($0)
            let valid = parseTail($0) != nil || ((1...3).contains(nums.count) && nums.allSatisfy { (0...27).contains($0) } && joinKey(nums) == $0)
            return valid && seenStars.insert($0).inserted
        }
        let savedStarts = savedFavorites?.starts ?? [:]
        favoriteStarts = savedStarts.filter { seenStars.contains($0.key) && $0.value >= 0 }
        var restored = local.restoreSimulation(legacy: LocalProfile.Simulation(
            tasks: migrate ? load("tasks", [SimTask]()) : [],
            ledger: migrate ? load("ledger", [String: Decimal]()) : [:]))
        var seenTasks = Set<Int>()
        restored.tasks = restored.tasks.filter { task in
            task.id > 0 && (1...3).contains(task.nums.count) &&
            task.nums.allSatisfy { (0...27).contains($0) } && (1...1000).contains(task.total) &&
            (0...task.total).contains(task.done) && task.stake >= 0.5 && task.stake <= 10000 &&
            task.profit.isFinite && seenTasks.insert(task.id).inserted
        }
        restored.ledger = restored.ledger.filter {
            $0.value.isFinite && $0.key.range(of: #"^[0-9]{4}-[0-9]{2}-[0-9]{2}$"#, options: .regularExpression) != nil
        }
        simulation = restored
        let inbox = local.restoreInbox()
        checkedIssue = inbox?.issue ?? max(legacy.issue, migrate ? store.integer(forKey: "simCheckedIssueV1") : 0)
        var seenMessages = Set<UUID>()
        messages = (inbox?.messages ?? legacy.messages).filter { seenMessages.insert($0.id).inserted }
        selectedTask = tasks.first?.id ?? 0
        profile = local
        if !local.migrated, local.save("stars", starred, onlyIfMissing: true),
           local.saveSimulation(simulation),
           local.writeInbox(messages, issue: checkedIssue, onlyIfMissing: true) {
            local.save("migrated", true)
        }
    }

    init() {
        #if DEBUG
        if applyShot() {
            var random = Seeded(state: 28)
            // 分析和条件的截图多给一段历史，出现记录和尾数才有内容；期号和历史条数对得上
            let extra = Model.longShot ? 30_000 : 0
            let older = (0..<extra).map { _ in UInt8((0..<3).reduce(0) { total, _ in total + Int.random(in: 0...9, using: &random) }) }
            let newest = extra > 0 ? extra + 100 : 3_651_286
            draws = (0..<100).map { offset in
                Draw(issue: newest - offset, minutes: 580 - offset * 5 / 2,
                     digits: (0..<3).map { _ in Int.random(in: 0...9, using: &random) })
            }
            history.append(Data(older) + Data(draws.reversed().map { UInt8($0.sum) }))
            if record != nil { record = occurrences(analysisStats(), limit: records).dropFirst().first }
            return
        }
        #endif
        let previous = store.string(forKey: "username") ?? ""
        if store.object(forKey: "simLegacyOwnerV2") == nil {
            store.set(accounts[previous] != nil ? previous : "", forKey: "simLegacyOwnerV2")
        }
        if !previous.isEmpty, accounts[previous] != nil, store.double(forKey: "sessionUntil") > Date().timeIntervalSince1970 {
            openProfile(previous)
            loggedIn = true
        }
        loading = true
        Task.detached(priority: .utility) { _ = ConditionCatalog.searchable.count }
        UNUserNotificationCenter.current().delegate = presenter
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.pendingWrite != nil || self.inboxNeedsRetry { self.flushMessages() }
                self.trimStatistics()
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshRequested = true
                if let self, self.loggedIn { await self.askNotification(requestIfNeeded: false) }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.significantTimeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshRequested = true
                self?.nextAudit = .distantPast
            }
        }
        start()
    }

    func retry() {
        loadRetried = false
        loading = true
        offline = false
        refreshRequested = true
        pollIfNeeded()
        armLoadWatchdog()
    }

    /// 第一次进首页时用系统自带的框问通知权限（iOS 只会弹这一次）
    func askNotification(requestIfNeeded: Bool = true) async {
        #if DEBUG
        // 打包截图时不弹，只有 notify 这一张例外
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-shot") && !args.contains("notify") { return }
        #endif
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        if status == .notDetermined {
            guard requestIfNeeded else { return }
            remindHit = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) == true
        } else {
            remindHit = status.permitsAlerts
        }
        PushRegistration.shared.setPermission(remindHit)
    }

    // MARK: 开奖

    private func start() {
        network.pathUpdateHandler = { [weak self] path in
            let available = path.status == .satisfied
            Task { @MainActor in
                guard let self, self.connected != available else { return }
                self.connected = available
                if available {
                    self.refreshRequested = true
                    self.retryDelay = 2
                } else {
                    self.offline = true
                    self.loading = false
                }
            }
        }
        network.start(queue: .main)
        NotificationCenter.default.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.clearStatistics() }
        }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                guard self != nil else { return }
                if self?.loggedIn == true && UIApplication.shared.applicationState == .active {
                    self?.updateTime()
                    self?.pollIfNeeded()
                }
                try? await Task.sleep(for: self?.nextTick() ?? .seconds(1))
            }
        }
        simClock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                guard !Task.isCancelled, let self else { return }
                guard self.loggedIn, UIApplication.shared.applicationState == .active else { continue }
                self.runSimulation()
            }
        }
    }

    /// 切到后台只丢掉占内存大的间隔数据；条件列表和遗漏结果留着，回来时条件页不用全部重算。
    /// 系统内存紧张时仍然全部清空（见 didReceiveMemoryWarning）
    private func trimStatistics() {
        gapCache.removeAll()
        shares.removeAll()
    }

    /// 对齐到倒计时的整秒边界再醒来：固定睡 1 秒会慢慢漂移，偶尔一次跳两秒（74 直接到 72）
    private func nextTick() -> Duration {
        let left = deadline.timeIntervalSinceNow
        guard deadline != .distantPast, left > 0 else { return .seconds(1) }
        var wait = left - left.rounded(.down)
        if wait < 0.05 { wait += 1 }
        return .milliseconds(Int(((wait + 0.015) * 1000).rounded()))
    }

    private func updateTime() {
        guard !offline, !loading, !draws.isEmpty else { return }
        let remaining = max(0, Int(deadline.timeIntervalSinceNow.rounded(.up)))
        if maintenance > 0 {
            if maintenance != remaining { maintenance = remaining }
        } else if seconds != remaining { seconds = remaining }
        let expired = remaining == 0
        let delayed = expired && DrawTiming.delayed(deadline: deadline, now: Date())
        if expired && !waitingForDraw && !late { refreshRequested = true }
        if late != delayed { late = delayed }
        let waiting = expired && !delayed
        if waitingForDraw != waiting { waitingForDraw = waiting }
    }

    private func pollIfNeeded() {
        guard loggedIn, polling == nil, refreshRequested || Date() >= nextPoll else { return }
        let verify = refreshRequested || offline || Date() >= nextAudit
        refreshRequested = false
        polling = Task {
            defer { polling = nil }
            if draws.isEmpty, let cached = await client.cached() {
                history = cached.index
                draws = cached.recent
            }
            guard connected != false else {
                offline = true
                loading = false
                nextPoll = .distantFuture
                return
            }
            do {
                let update = try await client.refresh(verifyRecent: verify)
                let previous = draws.first?.issue
                let now = Date()
                let sameIssue = update.recent.first?.issue == nil || update.recent.first?.issue == previous
                deadline = DrawTiming.deadline(previous: deadline, received: update.deadline,
                                               sameIssue: sameIssue && update.maintenanceUntil == nil, now: now)
                let remaining = max(0, Int(deadline.timeIntervalSinceNow.rounded(.up)))
                if let resume = update.maintenanceUntil, maintenanceEnd != resume { maintenanceEnd = resume }
                let maintenanceSeconds = update.maintenanceUntil == nil ? 0 : remaining
                if maintenance != maintenanceSeconds { maintenance = maintenanceSeconds }
                Model.interval = max(150, maintenance > 0 ? 150 : remaining)
                let countdown = maintenance > 0 ? 0 : remaining
                if seconds != countdown { seconds = countdown }
                if let latest = update.recent.first {
                    history = update.index
                    draws = update.recent
                    if let previous, latest.issue == previous + 1, !offline, !loading, maintenance == 0,
                       remaining > 0, tab == .home, screen == .tabs,
                       !UIAccessibility.isReduceMotionEnabled, UIApplication.shared.applicationState == .active {
                        animateDraw(latest)
                    }
                }
                guard !draws.isEmpty else { throw URLError(.cannotParseResponse) }
                if loading { loading = false }
                loadWatchdog?.cancel()
                loadTimedOut = false
                loadRetried = false
                if offline != (connected == false) { offline = connected == false }
                updateTime()
                if inboxNeedsRetry { flushMessages() }
                if let active = profile, checkedIssue < history.sums.count {
                    let savedFavorites = starred
                    let favorites = savedFavorites.filter { ConditionCatalog.includes(parseKey($0)) }
                    let starts = favoriteStarts
                    var tails: [Int: Int] = [:]
                    for key in savedFavorites { if let t = parseTail(key) { tails[t] = starts[key] ?? 0 } }
                    let latest = history.sums.count
                    while checkedIssue < latest && !inboxNeedsRetry {
                        let end = checkedIssue == 0 || (favorites.isEmpty && tails.isEmpty) ? latest : min(checkedIssue + 4096, latest)
                        let matches = await client.matches(after: checkedIssue, through: end, favorites: favorites, starts: starts)
                        let tailHits = await client.tailMatches(after: checkedIssue, through: end, tails: tails)
                        guard !Task.isCancelled, profile === active, savedFavorites == starred, starts == favoriteStarts else {
                            refreshRequested = true
                            break
                        }
                        var hits: [FavoriteHit] = []
                        for (issue, nums) in matches {
                            hits.append(FavoriteHit(issue: issue, code: joinCode(nums), text: nums.map(String.init).joined(separator: " - "), favorite: joinKey(nums)))
                        }
                        for (issue, t) in tailHits {
                            hits.append(FavoriteHit(issue: issue, code: tailKey(t), text: "尾\(t / 10) 接 尾\(t % 10)", favorite: tailKey(t)))
                        }
                        announce(hits, latest: end)
                        if end < latest { await Task.yield() }
                    }
                }
                syncLockScreen()
                if verify { nextAudit = Date().addingTimeInterval(300) }
                let wait = late ? min(15, retryDelay) : min(maintenance > 0 ? 120 : 45, max(1, Int(deadline.timeIntervalSinceNow)))
                nextPoll = Date().addingTimeInterval(Double(wait))
                retryDelay = late ? min(15, retryDelay + 2) : 2
            } catch {
                let timedOut = loadTimedOut
                loadTimedOut = false
                if timedOut && loading && !loadRetried {
                    // 加载超时：自动再试一次，仍保持“加载中”
                    loadRetried = true
                    refreshRequested = true
                    return
                }
                offline = true
                loading = false
                nextPoll = Date().addingTimeInterval(Double(retryDelay))
                retryDelay = min(60, retryDelay * 2)
            }
        }
        if loading { armLoadWatchdog() }
    }

    /// “加载中”超过时限就取消这次请求，避免一直转圈；第一次超时自动重试，第二次进断网页
    private func armLoadWatchdog() {
        loadWatchdog?.cancel()
        guard let request = polling else { return }
        loadWatchdog = Task { [weak self] in
            do { try await Task.sleep(for: Self.loadTimeout) } catch { return }
            if self?.draws.isEmpty == true {
                do { try await Task.sleep(for: Self.firstLoadTimeout - Self.loadTimeout) } catch { return }
            }
            guard let self, self.loading, self.polling == request else { return }
            self.loadTimedOut = true
            request.cancel()
        }
    }

    private func animateDraw(_ next: Draw) {
        rolling = next
        Task {
            try? await Task.sleep(for: .seconds(Self.rollDuration + 3 * Self.rollStagger))
            guard rolling?.issue == next.issue else { return }
            rolling = nil
            guard draws.first?.issue == next.issue, tab == .home, screen == .tabs,
                  UIApplication.shared.applicationState == .active else { return }
            landed = next.issue
            Haptics.success()
            try? await Task.sleep(for: .milliseconds(1500))
            if landed == next.issue { landed = nil }
        }
    }

    /// 收藏的组合开出时记一条消息
    private struct FavoriteHit { let issue: Int; let code: String; let text: String; let favorite: String }

    private func announce(_ matches: [FavoriteHit], latest: Int) {
        var additions: [Message] = []
        for hit in matches.sorted(by: { $0.issue > $1.issue }) {
            let issue = hit.issue, code = hit.code, favorite = hit.favorite
            let detail = hit.text + " · 第 \(issue) 期"
            additions.append(Message(code: code, title: "\(code) 收藏开奖", detail: detail))
            if issue == latest, issue == history.sums.count, canNotifyFavorite {
                let content = UNMutableNotificationContent()
                content.title = "收藏组合 \(code) 开出了"
                content.body = detail
                if remindSound { content.sound = .default }
                let request = UNNotificationRequest(identifier: "hit-\(issue)-\(code)", content: content, trigger: nil)
                deliver(request, issue: issue, favorite: favorite)
            }
        }
        checkedIssue = latest
        if additions.isEmpty, pendingWrite == nil, !inboxNeedsRetry, profile?.advanceInbox(to: latest) == true { return }
        if !additions.isEmpty { messages.insert(contentsOf: additions, at: 0) }
        flushMessages()
    }

    func show(_ message: String) {
        toastTask?.cancel()
        withAnimation { toast = message }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(1.8))
            if !Task.isCancelled { withAnimation { toast = nil } }
        }
    }

    func open(_ s: Sheet) { withAnimation(.spring(duration: 0.35)) { sheet = s } }
    func close() { withAnimation(.spring(duration: 0.3)) { sheet = nil } }
    func go(_ s: Screen) { withAnimation(.easeInOut(duration: 0.25)) { screen = s; sheet = nil } }
    func go(tab t: Tab) { withAnimation(.spring(duration: 0.35, bounce: 0.25)) { screen = .tabs; tab = t; sheet = nil } }

    // MARK: 统计

    var picked: [Int] { Array(numbers.prefix(segment)) }
    var key: String { tail.map(tailKey) ?? joinKey(picked) }

    func summary(_ nums: [Int]) -> Summary { history.summary(nums) }
    /// 当前历史数据的副本（写时复制，不会真的拷贝），给后台计算用
    var historySnapshot: HistoryIndex { history }

    func stats(_ nums: [Int]) -> Stats {
        if let result = gapCache[nums] { return result }
        let result = history.stats(nums)
        if gapCache.count >= 8 { gapCache.removeAll() }
        if result.gaps.count < 200_000 { gapCache[nums] = result }
        return result
    }

    func lastGap(_ nums: [Int]) -> Int { history.previous(nums) ?? 0 }
    func share(_ nums: [Int], within multiple: Double) -> Double {
        if multiple != shareFactor {
            shares.removeAll(keepingCapacity: true)
            shareFactor = multiple
        }
        if let saved = shares[nums] { return saved }
        let result = history.share(nums, within: multiple) ?? 0
        shares[nums] = result
        return result
    }
    func missItems() -> [MissItem] {
        if let missCache { return missCache }
        let result = history.misses()
        missCache = result
        return result
    }

    // MARK: 跳转

    /// 带着这组号码去分析页
    func analyse(_ nums: [Int]) {
        tail = nil
        for (i, n) in nums.enumerated() { numbers[i] = n }
        segment = nums.count
        slot = nums.count - 1
        go(tab: .analysis)
    }

    /// 分析页正在看的那个：号码组合或尾数条件
    func analysisStats() -> Stats {
        guard let tail else { return stats(picked) }
        if let result = gapCache[[-1, tail]] { return result }
        let result = history.tailStats(tail / 10, tail % 10)
        if gapCache.count >= 8 { gapCache.removeAll() }
        gapCache[[-1, tail]] = result
        return result
    }

    /// 分析页的赔率：尾数条件按 100 算
    var analysisOdds: Double { tail == nil ? oddsValue(picked) : 100 }

    /// 100 个尾数条件（下标 = a × 10 + b）
    func tailItems() -> [Summary] {
        if let tailCache { return tailCache }
        let result = history.tailSummaries()
        tailCache = result
        return result
    }

    /// 出现记录：当前遗漏排第一，后面是最近 limit 次开出，按百分比（间隔 ÷ 赔率）从高到低
    func occurrences(_ s: Stats, limit: Int) -> [Occurrence] {
        let odds = analysisOdds
        func percent(_ gap: Int) -> Int { Int((Double(gap) / odds * 100).rounded()) }
        var list = [Occurrence(seq: nil, issue: history.sums.count, gap: s.current, percent: percent(s.current))]
        var issue = history.sums.count - s.current
        var seq = s.count
        while seq >= 2 && list.count <= limit {
            let gap = s.gaps[seq - 2]
            list.append(Occurrence(seq: seq, issue: issue, gap: gap, percent: percent(gap)))
            issue -= gap
            seq -= 1
        }
        return [list[0]] + list.dropFirst().sorted { $0.percent != $1.percent ? $0.percent > $1.percent : $0.issue > $1.issue }
    }

    var latestIssue: Int { history.sums.count }
    func sum(at issue: Int) -> Int? { history.sum(at: issue) }

    /// 最近 100 期里的那一期（有三个号码和开奖时间）
    func draw(at issue: Int) -> Draw? {
        guard let newest = draws.first?.issue else { return nil }
        let i = newest - issue
        return draws.indices.contains(i) && draws[i].issue == issue ? draws[i] : nil
    }

    /// 开奖时间「2026/12/16 09:14」。服务器只给最近 100 期的时分，日期从最新一期往回推；更早的期没有时间
    func drawTime(_ issue: Int) -> String? {
        guard let newest = draws.first else { return nil }
        if timeCache?.issue != newest.issue {
            let calendar = Calendar.current
            let now = Date()
            let today = calendar.startOfDay(for: now)
            let minutes = calendar.component(.hour, from: now) * 60 + calendar.component(.minute, from: now)
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.dateFormat = "yyyy/MM/dd"
            var day = newest.minutes > minutes + 30 ? -1 : 0
            var previous = newest.minutes
            var times: [Int: String] = [:]
            for draw in draws {
                if draw.minutes > previous { day -= 1 }
                previous = draw.minutes
                if let date = calendar.date(byAdding: .day, value: day, to: today) {
                    times[draw.issue] = format.string(from: date) + " " + draw.time
                }
            }
            timeCache = (newest.issue, times)
        }
        return timeCache?.times[issue]
    }

    /// 带着尾数条件 a → b 去分析页
    func analyseTail(_ value: Int) {
        tail = value
        go(tab: .analysis)
    }

    /// 带着这组号码去模拟页并打开「开始模拟」
    func simulate(_ nums: [Int]) {
        guard sheet == nil else { return }
        newNumbers = nums
        if screen != .tabs { screen = .tabs }
        if tab != .sim { tab = .sim }
        open(.simNew)
    }

    // MARK: 收藏

    func toggleStar(_ nums: [Int]? = nil) {
        let key = nums.map(joinKey) ?? self.key
        let removing = starred.contains(key)
        var updated = starred
        var starts = favoriteStarts
        if removing {
            updated.removeAll { $0 == key }
            starts.removeValue(forKey: key)
        } else {
            updated.append(key)
            starts[key] = max(checkedIssue, history.sums.count)
        }
        if let profile {
            guard profile.save("favoritesV3", LocalProfile.Favorites(keys: updated, starts: starts)) else { return }
        }
        favoriteStarts = starts
        starred = updated
        show(removing ? "已取消收藏" : "已收藏组合 \(key)")
        Haptics.light()
    }

    // MARK: 模拟

    nonisolated static func dayKey(_ date: Date, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    var task: SimTask? { tasks.first { $0.id == selectedTask } ?? tasks.first }

    private func runSimulation() {
        var list = tasks
        var change = Decimal.zero
        var played = false
        var hits: [[Int]] = []
        for i in list.indices where list[i].running && !list[i].ended {
            let t = list[i]
            let hit = t.nums.allSatisfy { Int.random(in: 0..<1000) < ways($0) }   // 每一关各开一次
            let delta = hit ? t.stake * (oddsOf(t.nums) - 1) : -t.stake
            list[i].done += 1
            list[i].profit += delta
            if list[i].ended { list[i].running = false }
            change += delta
            played = true
            if hit { hits.append(t.nums) }
        }
        guard played else { return }
        var totals = ledger
        totals[Model.dayKey(Date()), default: 0] += change
        guard saveTasksInBackground(list, ledger: totals) else { return }
        for numbers in hits {
            show("\(joinCode(numbers)) 全部中了")
            Haptics.success()
        }
    }

    /// 同一组号码只有一个任务，再次开始就用新设置重新跑
    func startTask(stake: Decimal, rounds: Int) {
        guard sheet == .simNew else { return }
        let nums = newNumbers
        guard (1...3).contains(nums.count), nums.allSatisfy({ (0...27).contains($0) }),
              (1...1000).contains(rounds), stake >= 0.5, stake <= 10000, stake.isFinite else { return }
        var list = tasks
        if let i = tasks.firstIndex(where: { $0.nums == nums }) {
            list[i] = SimTask(id: tasks[i].id, nums: nums, total: rounds, stake: stake)
            guard saveTasks(list) else { return }
            selectedTask = tasks[i].id
            show("\(joinCode(nums)) 重新开始")
        } else {
            let used = Set(tasks.map(\.id))
            var id = 1
            while used.contains(id) { id += 1 }
            list.append(SimTask(id: id, nums: nums, total: rounds, stake: stake))
            guard saveTasks(list) else { return }
            selectedTask = id
            show("\(joinCode(nums)) 开始模拟")
        }
        close()
    }

    // MARK: 账号（只存在本机）

    private var canNotifyFavorite: Bool {
        remindHit && (!remindQuiet || (8..<23).contains(Calendar.current.component(.hour, from: Date())))
    }

    private func deliver(_ request: UNNotificationRequest, issue: Int, favorite: String) {
        Task { [weak self, weak owner = profile] in
            let center = UNUserNotificationCenter.current()
            for attempt in 0...1 {
                let status = await center.notificationSettings().authorizationStatus
                guard status.permitsAlerts,
                      !Task.isCancelled, let self, let owner, self.profile === owner, self.canNotifyFavorite,
                      self.starred.contains(favorite), ConditionCatalog.includes(parseKey(favorite)),
                      issue > (self.favoriteStarts[favorite] ?? 0),
                      self.draws.first?.issue == issue else { return }
                do {
                    try await center.add(request)
                    return
                } catch {
                    NSLog("Local notification failed (%ld)", (error as NSError).code)
                    guard attempt == 0, !Task.isCancelled else { return }
                    do { try await Task.sleep(for: .seconds(2)) } catch { return }
                }
            }
        }
    }

    @ObservationIgnored private var authenticating = false { didSet { if signingIn != authenticating { signingIn = authenticating } } }
    /// 登录、注册时校验密码要半秒到一秒，按钮上显示转圈
    private(set) var signingIn = false
    private var accounts: [String: String] {
        get { load("accounts", [:]) }
        set { save("accounts", newValue) }
    }

    func login(_ name: String, _ password: String, remember: Bool) async {
        guard !authenticating, !loggedIn else { return }
        authenticating = true
        defer { authenticating = false }
        let name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || password.isEmpty { return show("请输入账号和密码") }
        guard let saved = accounts[name], let record = await Task.detached(priority: .userInitiated, operation: {
            LocalPassword.record(password, existing: saved)
        }).value else { return show("账号或密码不对") }
        guard !registering, !Task.isCancelled else { return }
        if record != saved { accounts[name] = record }
        openProfile(name)
        store.set(name, forKey: "username")
        store.set(remember ? Date().timeIntervalSince1970 + 7 * 86400 : 0, forKey: "sessionUntil")
        withAnimation { loggedIn = true; screen = .tabs; tab = .home }
    }
    func register(_ name: String, _ password: String, _ again: String) async {
        guard !authenticating, !loggedIn else { return }
        authenticating = true
        defer { authenticating = false }
        let name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty { return show("请设置账号") }
        if let data = store.data(forKey: "accounts"), (try? JSONDecoder().decode([String: String].self, from: data)) == nil {
            NSLog("Local account data unavailable; registration not saved")
            return
        }
        if accounts[name] != nil { return show("这个账号已经注册过") }
        if password.count < 6 { return show("密码至少 6 位") }
        if password != again { return show("两次输入的密码不一致") }
        guard let record = await Task.detached(priority: .userInitiated, operation: {
            LocalPassword.record(password)
        }).value, registering, !Task.isCancelled else { return }
        accounts[name] = record
        show("注册成功，请登录")
        withAnimation { registering = false }
    }

    #if DEBUG
    /// 打包时给每个页面截图用
    /// 截图场景名（-shot 后面那个），没在截图就是 nil
    static let shotScene: String? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-shot"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }()
    static var longShot: Bool {
        ["cond", "cond3", "condtail", "condsearch", "anachart", "anarecs", "anatail", "record", "records"].contains(shotScene ?? "")
    }

    private func applyShot() -> Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-shot"), i + 1 < args.count else { return false }
        let name = args[i + 1]
        loggedIn = name != "login" && name != "reg"
        registering = name == "reg"
        seconds = 74
        let tabs: [String: Tab] = ["home": .home, "period": .home, "miss": .miss, "cond": .cond, "filter": .cond,
                                   "ana": .analysis, "count": .analysis, "keypad": .analysis, "sim": .sim,
                                   "simtask": .sim, "simnew": .sim, "simedit": .sim, "calendar": .sim]
        if let t = tabs[name] { tab = t }
        if name == "cond3" { tab = .cond; condKind = 2 }
        if name == "condtail" { tab = .cond; condTail = true }
        if name == "condsearch" { tab = .cond; condSearching = true; condQuery = "0315" }
        if name == "anatail" { tab = .analysis; tail = 37 }
        if ["anachart", "anarecs", "record", "records"].contains(name) { tab = .analysis; segment = 1; numbers = [13, 14, 15]; slot = 0 }
        if name == "record" { record = Occurrence(seq: nil, issue: 100, gap: 3, percent: 0); sheet = .record }
        if name == "records" { sheet = .records }
        count = 100; period = 20; records = 20; filter = nil; condDir = -1
        offline = name == "offline"
        loading = name == "loading"
        late = name == "late"
        maintenance = name == "maint" ? 24 * 60 : 0
        let screens: [String: Screen] = ["msg": .messages]
        if let s = screens[name] { screen = s }
        if name == "msg" {
            messages = [Message(code: "0315", title: "0315 收藏开奖", detail: "03 - 15"),
                        Message(title: "系统消息", detail: "消息中心已支持分类查看")]
        }
        let sheets: [String: Sheet] = ["period": .period, "count": .count, "keypad": .keypad, "filter": .filter,
                                       "simnew": .simNew, "simedit": .simEdit, "calendar": .calendar]
        if let s = sheets[name] { sheet = s }
        starred = name == "sim" ? [] : ["03 15", "04 07", "07 07 07"]
        simulation.tasks = ["simtask", "simedit"].contains(name) ? [SimTask(id: 1, nums: [7, 14, 21], done: 12, total: 50, stake: 0.5, profit: -6)] : []
        selectedTask = 1
        return true
    }
    #endif
}

/// 倒计时秒数，单独发布变化
@MainActor
final class Countdown: ObservableObject {
    var seconds = 0
}
