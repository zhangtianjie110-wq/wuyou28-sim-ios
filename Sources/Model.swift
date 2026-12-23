import SwiftUI
import Observation
import UserNotifications
import Network
import BackgroundTasks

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
func oddsValue(_ nums: [Int]) -> Double { Double(oddsTenths(nums)) / 10 }
/// 13.3、1000（整数不写 .0）
func oddsText(_ nums: [Int]) -> String {
    let t = oddsTenths(nums)
    return t % 10 == 0 ? String(t / 10) : "\(t / 10).\(t % 10)"
}
/// 尾数：条件 a → b 记成 a × 10 + b（0～99），收藏和消息里写成「尾37」；
/// 只看一个尾数记成 100 + t（100～109），写成「尾7」，只能分析，不能收藏（和网页版一样）
func tailDigits(_ tail: Int) -> [Int] { tail >= 100 ? [tail - 100] : [tail / 10, tail % 10] }
func tailOdds(_ tail: Int) -> Double { tail >= 100 ? 10 : 100 }
func tailKey(_ tail: Int) -> String { "尾" + tailDigits(tail).map(String.init).joined() }
func parseTail(_ key: String) -> Int? {
    guard key.count == 3, key.hasPrefix("尾"), let value = Int(key.dropFirst()), (0...99).contains(value) else { return nil }
    return value
}
func joinCode(_ nums: [Int]) -> String { nums.map { String(format: "%02d", $0) }.joined() }
func joinKey(_ nums: [Int]) -> String { nums.map { String(format: "%02d", $0) }.joined(separator: " ") }
func parseKey(_ key: String) -> [Int] { key.split(separator: " ").compactMap { Int($0) } }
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
struct MissItem: Identifiable { let id: Int; let current: Int }

struct Message: Codable, Identifiable, Equatable {
    var id = UUID()
    var code: String?          // nil = 系统消息
    var title: String
    var detail: String
    var date = Date()
    var unread = true

    /// 收藏的写法："0315" → "03 15"，"尾37" 不变；系统消息是 nil
    var key: String? {
        guard let code else { return nil }
        if parseTail(code) != nil { return code }
        let digits = Array(code)
        return stride(from: 0, to: digits.count - 1, by: 2).map { String(digits[$0...($0 + 1)]) }.joined(separator: " ")
    }

    /// 和服务器上的编号一样：「期号:收藏」。系统消息、没写期号的旧消息是 nil
    var hitID: String? {
        guard let key, let mark = detail.range(of: "第 ", options: .backwards), detail.hasSuffix(" 期"),
              let issue = Int(detail[mark.upperBound...].dropLast(2)) else { return nil }
        return "\(issue):\(key)"
    }
}

/// 条件筛选：当前倍数、上次倍数、实际赔率、出现占比（四项同时生效）；「最近出现」决定出现占比看最近几次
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
    var shareN: Int?            // 最近出现：占比只看最近几次，nil = 全部

    var isOn: Bool {
        curLo != 0 || curHi != nil || lastLo != 0 || lastHi != nil || oddLo != CondFilter.oddFloor || oddHi != nil || shareP != nil
    }

    static let oddFloor = 100.0

    /// 尾数用的筛选：尾数的赔率都是 100，「实际赔率」这一项对它不起作用
    var forTails: CondFilter {
        var f = self
        f.oddLo = CondFilter.oddFloor
        f.oddHi = nil
        return f
    }

    /// 只选了「最近出现」时自动带上的最低占比：间隔不超过 k 倍赔率的平均比例，大约留下一半条件（2.5 倍是 92%）
    static func usualShare(_ k: Double) -> Double { min(99, max(30, (100 * (1 - exp(-k))).rounded())) }

    /// 旧版本存下的筛选：最小赔率 1000 表示不筛，换成现在的 100
    static func migrated(_ saved: CondFilter?) -> CondFilter? {
        guard var f = saved, f.oddBase == nil else { return saved }
        if f.oddLo == 1000 { f.oddLo = oddFloor }
        f.oddBase = oddFloor
        return f.isOn ? f : nil
    }
}

/// 筛选面板里「最近出现」和「最低占比」怎么互相带动，和网页版一样
struct ShareChoice {
    private var auto = false        // 最低占比是自动带上的，次数选回「全部」时一起取消
    private var times: Int?         // 占比选成「不限」前的次数，再选回来时恢复

    init(_ f: CondFilter) { auto = f.shareN != nil && f.shareP == CondFilter.usualShare(f.shareK) }

    mutating func pickTimes(_ n: Int?, in f: inout CondFilter) {
        f.shareN = n
        if n != nil && f.shareP == nil {
            f.shareP = CondFilter.usualShare(f.shareK)
            auto = true
        } else if n == nil && auto {
            f.shareP = nil
            auto = false
        }
    }

    mutating func pickShare(_ p: Double?, in f: inout CondFilter) {
        if p == nil {
            times = f.shareN ?? times
            f.shareN = nil
        } else if f.shareP == nil, let times {
            f.shareN = times
        }
        f.shareP = p
        auto = false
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

    /// 每天 19:00–19:30（北京时间）维护。恢复后第一期要等几分钟，19:40 之前最新一期还是维护前那期不算延迟
    /// （和服务器 draw_schedule.py 的规则一样）
    static func resuming(lastDraw minutes: Int, now: Date) -> Bool {
        let minute = (Int(now.timeIntervalSince1970) / 60 + 480) % 1440
        return (1170..<1180).contains(minute) && (1130..<1140).contains(minutes)
    }
}

enum Sheet: Equatable { case count, keypad, filter, records, record, tail, nickname, password }
enum Screen: Equatable { case tabs, messages, me }
enum Tab: Int, CaseIterable {
    case home, cond, analysis
    var title: String { ["首页", "条件", "分析"][rawValue] }
    var icon: String { ["ic-house", "ic-sliders-horizontal", "ic-chart-column"][rawValue] }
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
    static let interval = 210    // 一期 3 分半（和网页版一样）；进度条按它算，更新数据时不会往回跳

    var tab: Tab = .home
    var topTaps = 0              // 在当前页又点了一次底栏：条件网格回到顶部（首页和分析页系统自己会回）
    var screen: Screen = .tabs
    var sheet: Sheet?
    var toast: String?
    var loggedIn = false

    var draws: [Draw] = []       // 新的在前
    /// 倒计时每秒跳一次。单独放在 countdown 里，只让显示倒计时的小视图跟着刷新，
    /// 不再让所有页面（条件网格、首页遗漏、分析图表等）每秒整页重算。
    let countdown = Countdown()
    var seconds: Int {
        get { countdown.seconds }
        set { if countdown.seconds != newValue { countdown.seconds = newValue } }
    }
    private(set) var waitingForDraw = false
    var drawing: Bool { waitingForDraw || rolling != nil }
    var rolling: Draw?
    private(set) var reel: DrawReel?         // 开奖动画；nil = 没在播（或系统开了「减弱动态效果」）
    private var heldMisses: [MissItem]?      // 号码还在滚的时候，下面的遗漏先不变，免得提前看到结果
    var landed: Int?
    var count: Int = load("count", 100) { didSet { save("count", count) } }   // 0 = 全部

    var segment = 3 { didSet { saveAnalysis() } }
    var numbers = [7, 7, 7] { didSet { saveAnalysis() } }
    var slot = 2
    var tail: Int? { didSet { saveAnalysis() } }     // 分析页在看尾数（a × 10 + b，或 100 + t 只看一个）；nil = 看号码
    var tailSlot = 0             // 正在换第几个尾数
    /// 上次在分析页看的号码，下次打开接着看（和网页版一样，记在本机）
    private struct SavedAnalysis: Codable { let segment: Int; let numbers: [Int]; let tail: Int? }
    private func saveAnalysis() {
        #if DEBUG
        if Model.shotScene != nil { return }
        #endif
        save("analysis", SavedAnalysis(segment: segment, numbers: numbers, tail: tail))
    }
    private func restoreAnalysis() {
        guard let saved = load("analysis", SavedAnalysis?.none), (1...3).contains(saved.segment), saved.numbers.count == 3,
              saved.numbers.allSatisfy({ (0...27).contains($0) }), saved.tail.map({ (0...109).contains($0) }) ?? true else { return }
        numbers = saved.numbers
        segment = saved.segment
        slot = saved.segment - 1
        tail = saved.tail
    }
    var records: Int = load("records", 20) { didSet { save("records", records) } }   // 出现记录条数
    var record: Occurrence?      // 点开的那条出现记录
    @ObservationIgnored private var profile: LocalProfile?
    @ObservationIgnored private var favoriteStarts: [String: Int] = [:]
    var starred: [String] = [] {
        didSet { favoriteRevision += 1 }
    }
    private(set) var favoriteRevision = 0

    var condKind = 1             // 1 二串 2 三串（搜索时按 0 全部来找）
    var condTail = false         // 条件页在「尾数」标签
    var condFav = false          // 条件页在「收藏」标签
    var condSearching = false    // 条件页标题行展开成搜索框
    var condFirst: Int?
    var condQuery = ""
    private(set) var condDir: Int = load("condDir", -1) { didSet { save("condDir", condDir) } }   // -1 从高到低
    private(set) var filter: CondFilter? = CondFilter.migrated(load("filter", nil)) { didSet { save("filter", filter) } }
    @ObservationIgnored var condCache: [String: [Condition]] = [:]

    private typealias Inbox = LocalProfile.Inbox
    private static let messageLimit = 500        // 消息只留最近这么多条
    @ObservationIgnored private var checkedIssue = 0
    @ObservationIgnored private var inboxNeedsRetry = false
    @ObservationIgnored private var pendingWrite: Task<Void, Never>?
    var messages: [Message] = [] {
        didSet {
            updateBadge()
            guard profile != nil, pendingWrite == nil else { return }
            pendingWrite = Task { [weak self] in
                guard !Task.isCancelled else { return }
                self?.flushMessages()
            }
        }
    }
    @ObservationIgnored private var badge = -1
    /// App 图标上的未读数
    private func updateBadge() {
        #if DEBUG
        if Model.shotScene != nil { return }
        #endif
        let unread = messages.filter(\.unread).count
        guard badge != unread else { return }
        badge = unread
        UNUserNotificationCenter.current().setBadgeCount(unread)
    }

    private func flushMessages() {
        pendingWrite?.cancel()
        pendingWrite = nil
        if let profile { inboxNeedsRetry = !profile.writeInbox(messages, issue: checkedIssue) }
    }
    var remindHit = store.bool(forKey: "remindHit") { didSet { store.set(remindHit, forKey: "remindHit") } }
    var remindSound = store.object(forKey: "remindSound") as? Bool ?? true { didSet { store.set(remindSound, forKey: "remindSound") } }
    var remindQuiet = store.bool(forKey: "remindQuiet") { didSet { store.set(remindQuiet, forKey: "remindQuiet") } }


    // 首页状态：接真实数据后由数据层设置
    /// 连不上服务器。手机里有数据时页面照常显示，只提示一下；一点数据都没有才整页显示断网
    var offline = false {
        didSet { if offline && !oldValue { warnOffline() } }
    }
    private(set) var stalled = false     // 断网而且本期已经过点：开奖卡换成断网说明
    @ObservationIgnored private var failures = 0
    var loading = false          // 加载中
    var late = false             // 开奖结果延迟
    /// 最近一次拿到的数据里服务器自己也认为本期已过点（倒计时为 0）。
    /// 服务器已在倒数下一期、只是历史还没跟上时不算延迟；切到后台后清掉，回来要重新确认
    private var serverOverdue = false
    var maintenance = 0          // 维护剩余秒数，0 = 没在维护
    var maintenanceEnd = "00:30" // 恢复开奖的时间

    private let client = Model.makeFeed()
    private static func makeFeed() -> LiveFeed {
        let site = URL(string: "https://wuyoujnd28.com")!
        #if DEBUG
        if DemoDraw.on { return LiveFeed(origin: site, directory: DemoDraw.folder, transport: DemoDraw.transport) }
        if shotScene != nil { return LiveFeed(origin: site, transport: DemoDraw.times) }
        #endif
        return LiveFeed(origin: site, bundled: Bundle.main.url(forResource: "History", withExtension: "bin"))
    }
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
    @ObservationIgnored private var shares: [[Int]: Double] = [:]
    @ObservationIgnored private var shareFactor = 0.0
    @ObservationIgnored private var shareTimes: Int?
    private func clearStatistics() {
        condCache.removeAll()
        gapCache.removeAll()
        shares.removeAll()
        missCache = nil
        tailCache = nil
    }
    private var clock: Task<Void, Never>?   // 视图不读它，不会引起刷新
    private var times: [Int: String] = [:]                       // 期号 → 开奖时间（北京时间）
    var timesLoaded: Int { times.count }                         // 走势图靠它知道有新的时间可以显示了
    @ObservationIgnored private var timesPending = Set<Int>()
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored private var polling: Task<Void, Never>?
    @ObservationIgnored private var refreshRequested = true
    @ObservationIgnored private var nextPoll = Date.distantPast
    @ObservationIgnored private var nextAudit = Date.distantPast
    @ObservationIgnored private var retryDelay = 2
    /// 首页“加载中”最多等多久（有缓存时只是补几期，没缓存要下载全部历史，给长一点）
    private static let loadTimeout: Duration = .seconds(15)
    private static let firstLoadTimeout: Duration = .seconds(180)     // 约 2.7 MB，网速慢也让它下完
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
        let inbox = local.restoreInbox()
        checkedIssue = inbox?.issue ?? max(legacy.issue, migrate ? store.integer(forKey: "simCheckedIssueV1") : 0)
        var seenMessages = Set<UUID>()
        messages = Array((inbox?.messages ?? legacy.messages).filter { seenMessages.insert($0.id).inserted }.prefix(Self.messageLimit))
        profile = local
        if !local.migrated, local.save("stars", starred, onlyIfMissing: true),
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
        store.removeObject(forKey: "theme")      // 旧版本手动选过的白天、黑夜：现在一律跟随手机系统
        let previous = store.string(forKey: "username") ?? ""
        if store.object(forKey: "simLegacyOwnerV2") == nil {
            store.set(accounts[previous] != nil ? previous : "", forKey: "simLegacyOwnerV2")
        }
        // 登录用的是网页版账号；本机旧账号只在第一次登录时把收藏带上去
        let user = store.string(forKey: "webUser") ?? ""
        // 记住登录的一直算登录着：常用时服务器会自动往后延，真过期了会回 401
        if !user.isEmpty, store.double(forKey: "sessionUntil") > 0 {
            openProfile(user)
            loggedIn = true
        }
        #if DEBUG
        if DemoDraw.on { loggedIn = true }
        #endif
        loading = true
        restoreAnalysis()
        presenter.open = { [weak self] favorite in self?.openFavorite(favorite) }
        Task.detached(priority: .utility) { _ = ConditionCatalog.searchable.count }
        UNUserNotificationCenter.current().delegate = presenter
        NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.pendingWrite != nil || self.inboxNeedsRetry { self.flushMessages() }
                self.trimStatistics()
                self.serverOverdue = false
                self.scheduleBackgroundRefresh()
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshRequested = true
                if let self, self.loggedIn {
                    Task { await self.syncFavorites() }
                    Task { await self.syncFilter() }
                    Task { await self.syncMessages() }
                    await self.askNotification(requestIfNeeded: false)
                }
            }
        }
        NotificationCenter.default.addObserver(forName: UIApplication.significantTimeChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshRequested = true
                self?.nextAudit = .distantPast
            }
        }
        start()
        if loggedIn {
            Task { await syncFavorites() }
            Task { await syncFilter() }
            Task { await syncMessages() }
        }
    }

    func retry() {
        loadRetried = false
        loading = true
        offline = false
        refreshRequested = true
        pollIfNeeded()
        armLoadWatchdog()
    }

    /// 首页下拉刷新：等这次更新完（最多十来秒，断网马上结束）
    func pullRefresh() async {
        if polling == nil {
            refreshRequested = true
            pollIfNeeded()
        }
        // 至少转 0.4 秒，更新太快时不会一闪而过
        let started = Date()
        while Date().timeIntervalSince(started) < 0.4 || (polling != nil && Date().timeIntervalSince(started) < 12) {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
    }

    /// 第一次进首页时用系统自带的框问通知权限（iOS 只会弹这一次）
    func askNotification(requestIfNeeded: Bool = true) async {
        #if DEBUG
        // 打包截图时不弹，只有 notify 这一张例外
        let args = ProcessInfo.processInfo.arguments
        if (args.contains("-shot") || DemoDraw.on) && !args.contains("notify") { return }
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
                let state = UIApplication.shared.applicationState
                // 第一次打开会弹通知权限的框，这时 App 不算在最前面，也照样加载，不用等点完
                if self?.loggedIn == true && (state == .active || (state == .inactive && self?.loading == true)) {
                    self?.updateTime()
                    self?.pollIfNeeded()
                }
                try? await Task.sleep(for: self?.nextTick() ?? .seconds(1))
            }
        }
    }

    /// 切到后台只丢掉占内存大的间隔数据；条件列表和首页遗漏留着，回来时条件页不用全部重算。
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
        guard !loading, !draws.isEmpty else { return }
        let remaining = max(0, Int(deadline.timeIntervalSinceNow.rounded(.up)))
        if maintenance > 0 {
            if maintenance != remaining { maintenance = remaining }
        } else if seconds != remaining { seconds = remaining }
        let expired = remaining == 0
        let cut = expired && offline
        if stalled != cut { stalled = cut }
        let delayed = expired && !cut && serverOverdue && DrawTiming.delayed(deadline: deadline, now: Date())
            && !DrawTiming.resuming(lastDraw: draws[0].minutes, now: Date())
        if expired && !cut && !waitingForDraw && !late { refreshRequested = true }
        if late != delayed { late = delayed }
        let waiting = expired && !cut && !delayed
        if waitingForDraw != waiting { waitingForDraw = waiting }
        if waiting && reel == nil && !UIAccessibility.isReduceMotionEnabled { startReel(from: draws[0]) }
        if !waiting && rolling == nil && reel != nil { reel = nil }
    }

    /// 断网 2 秒还没恢复才提示，网络切换时闪一下不打扰
    private func warnOffline() {
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard let self, self.offline, self.loggedIn, !self.draws.isEmpty,
                  !self.stalled || self.tab != .home else { return }
            self.show("网络连接失败，正在自动重连")
        }
    }

    private func startReel(from last: Draw) {
        reel = DrawReel(start: Date(), from: last.digits + [last.sum])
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
                updateTime()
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
                serverOverdue = update.deadline.timeIntervalSince(now) < 1
                let remaining = max(0, Int(deadline.timeIntervalSinceNow.rounded(.up)))
                if let resume = update.maintenanceUntil, maintenanceEnd != resume { maintenanceEnd = resume }
                let maintenanceSeconds = update.maintenanceUntil == nil ? 0 : remaining
                if maintenance != maintenanceSeconds { maintenance = maintenanceSeconds }
                let countdown = maintenance > 0 ? 0 : remaining
                if seconds != countdown { seconds = countdown }
                if let latest = update.recent.first {
                    // 开奖前刚好断过一次网也照样播；还在滚的上一期不会被打断重播
                    let last = draws.first
                    let animate = last.map { $0.issue + 1 == latest.issue } == true && !loading && maintenance == 0
                        && remaining > 0 && tab == .home && screen == .tabs
                        && !UIAccessibility.isReduceMotionEnabled && UIApplication.shared.applicationState == .active
                    let misses = animate ? missItems() : nil
                    history = update.index
                    draws = update.recent
                    if animate, let last { animateDraw(latest, after: last, misses: misses) }
                }
                guard !draws.isEmpty else { throw URLError(.cannotParseResponse) }
                if loading { loading = false }
                loadWatchdog?.cancel()
                loadTimedOut = false
                loadRetried = false
                failures = 0
                if offline != (connected == false) { offline = connected == false }
                updateTime()
                if inboxNeedsRetry { flushMessages() }
                if let active = profile, checkedIssue < history.sums.count {
                    let savedFavorites = starred
                    let favorites = savedFavorites.filter { parseTail($0) == nil }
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
                failures += 1
                // 偶尔一次请求失败先悄悄重试；连着两次，或者还没拿到过倒计时，才算断网
                if failures >= 2 || draws.isEmpty || deadline == .distantPast { offline = true }
                loading = false
                updateTime()
                nextPoll = Date().addingTimeInterval(Double(retryDelay))
                retryDelay = min(60, retryDelay * 2)
            }
        }
        if loading { armLoadWatchdog() }
    }

    // MARK: 后台刷新

    /// 锁屏时 iOS 会不定时叫醒 App 一下（时间由系统决定），趁机拉一次最新开奖，更新锁屏和灵动岛
    nonisolated static let refreshTaskID = "com.wuyou28.sim.refresh"

    func scheduleBackgroundRefresh() {
        guard loggedIn else { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshTaskID)
        // 下一期开奖后 20 秒再来，系统只会更晚、不会更早
        let next = deadline.addingTimeInterval(20)
        request.earliestBeginDate = max(next, Date().addingTimeInterval(60))
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskID)
        do { try BGTaskScheduler.shared.submit(request) } catch { }
    }

    func backgroundRefresh() async {
        defer { scheduleBackgroundRefresh() }
        guard loggedIn else { return }
        if polling == nil {
            refreshRequested = true
            pollIfNeeded()
        }
        await polling?.value
        syncLockScreen()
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

    /// 首页遗漏：号码还在滚的时候显示开奖前的，停住以后再更新
    var shownMisses: [MissItem] { heldMisses ?? missItems() }
    /// 尾 0～9 的遗漏：个位是 t 的几个和值里，最近开出的那个
    var shownTailMisses: [MissItem] {
        let all = shownMisses
        return (0..<10).map { t in MissItem(id: t, current: all.filter { $0.id % 10 == t }.map(\.current).min() ?? 0) }
    }
    var missTail = false         // 首页遗漏在看尾数

    private func animateDraw(_ next: Draw, after last: Draw, misses: [MissItem]?) {
        if reel == nil || rolling != nil { startReel(from: last) }
        reel?.arrived = Date()
        rolling = next
        heldMisses = misses
        func watching() -> Bool {
            draws.first?.issue == next.issue && tab == .home && screen == .tabs && UIApplication.shared.applicationState == .active
        }
        Task {
            let last = DrawReel.stops[3]
            try? await Task.sleep(for: .seconds(last))
            guard rolling?.issue == next.issue else { return }
            if watching() { Haptics.success() }     // 和值停住的那一下震动
            try? await Task.sleep(for: .seconds(DrawReel.length - last))
            guard rolling?.issue == next.issue else { return }
            rolling = nil
            reel = nil
            heldMisses = nil
            guard watching() else { return }
            landed = next.issue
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
            // 账号上已经算到这一期的，消息以服务器为准，不再自己加
            if issue > remoteIssue, let message = MessageBox.hit(issue: issue, key: favorite) { additions.append(message) }
            if issue == latest, issue == history.sums.count, canNotifyFavorite {
                let content = UNMutableNotificationContent()
                content.title = "收藏组合 \(code) 开出了"
                content.body = detail
                if remindSound { content.sound = .default }
                content.userInfo = ["favorite": favorite]       // 点通知时打开这个组合
                let request = UNNotificationRequest(identifier: "hit-\(issue)-\(code)", content: content, trigger: nil)
                deliver(request, issue: issue, favorite: favorite)
            }
        }
        checkedIssue = latest
        if additions.isEmpty, pendingWrite == nil, !inboxNeedsRetry, profile?.advanceInbox(to: latest) == true { return }
        if !additions.isEmpty { messages = Array((additions + messages).prefix(Self.messageLimit)) }
        flushMessages()
        if !matches.isEmpty { Task { await syncMessages() } }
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

    func lastGap(_ nums: [Int]) -> Int? { history.previous(nums) }
    func share(_ nums: [Int], within multiple: Double, recent times: Int?) -> Double {
        if multiple != shareFactor || times != shareTimes {
            shares.removeAll(keepingCapacity: true)
            shareFactor = multiple
            shareTimes = times
        }
        if let saved = shares[nums] { return saved }
        let result = history.share(nums, within: multiple, recent: times) ?? 0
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

    /// 点通知或消息：打开开出的那个组合（"13"、"03 15"、"尾37"）
    func openFavorite(_ key: String) {
        guard loggedIn else { return }
        if let value = parseTail(key) { return analyseTail(value) }
        let nums = parseKey(key)
        guard validFavorite(key), !nums.isEmpty else { return }
        analyse(nums)
    }

    /// 点一条消息：标为已读，有组合的打开分析
    func openMessage(_ message: Message) {
        readMessage(message)
        if let key = message.key { openFavorite(key) }
    }

    /// 分析页正在看的那个：号码组合或尾数条件
    func analysisStats() -> Stats {
        guard let tail else { return stats(picked) }
        if let result = gapCache[[-1, tail]] { return result }
        let result = history.tailStats(tail)
        if gapCache.count >= 8 { gapCache.removeAll() }
        gapCache[[-1, tail]] = result
        return result
    }

    /// 分析页的赔率：尾数条件按 100 算，单个尾数按 10 算
    var analysisOdds: Double { tail.map(tailOdds) ?? oddsValue(picked) }

    /// 100 个尾数条件（下标 = a × 10 + b）
    func tailItems() -> [Summary] {
        if let tailCache { return tailCache }
        let result = history.tailSummaries()
        tailCache = result
        return result
    }

    /// 出现记录：当前遗漏排第一，后面是最近 limit 次开出，按出现顺序从新到旧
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
        return list
    }

    var latestIssue: Int { history.sums.count }
    func sum(at issue: Int) -> Int? { history.sum(at: issue) }

    /// 开奖时间，和网页版一样：北京时间「月-日 时:分」。还没取到是 nil
    func drawTime(_ issue: Int) -> String? { times[issue] }

    /// 向服务器要这些期的开奖时间（已经有的、正在取的不重复要）
    func loadTimes(_ issues: [Int]) async {
        let wanted = Set(issues).filter { $0 > 0 && times[$0] == nil && !timesPending.contains($0) }.sorted(by: >)
        guard !wanted.isEmpty else { return }
        timesPending.formUnion(wanted)
        defer { timesPending.subtract(wanted) }
        for start in stride(from: 0, to: wanted.count, by: LiveFeed.timesLimit) {
            let part = Array(wanted[start..<min(wanted.count, start + LiveFeed.timesLimit)])
            guard let found = try? await client.times(part), !found.isEmpty else { return }
            times.merge(found) { $1 }
        }
    }

    /// 正在看的这一期没有时间就去取，没取到隔 10 秒再试；不看了（任务取消）就停
    func waitForTime(_ issue: Int, near issues: [Int] = []) async {
        while !Task.isCancelled && times[issue] == nil {
            await loadTimes(issues + [issue])
            if times[issue] != nil { return }
            // 别处正在取同一期：很快再看一眼
            do { try await Task.sleep(for: .seconds(timesPending.contains(issue) ? 0.5 : 10)) } catch { return }
        }
    }

    /// 带着尾数去分析页：条件 a → b，或者只看一个
    func analyseTail(_ value: Int) {
        tail = value
        go(tab: .analysis)
    }

    // MARK: 收藏

    func toggleStar(_ nums: [Int]? = nil) {
        toggleStar(key: nums.map(joinKey) ?? self.key)
    }

    func toggleStar(key: String) {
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
        queueStar(PendingStar(key: key, saved: !removing, start: starts[key]))
        show(removing ? "已取消收藏" : "已收藏组合 \(key)")
        Haptics.light()
    }

    // MARK: 账号（网页版账号，收藏存在服务器上）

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
                      self.starred.contains(favorite),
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
    /// 旧版本存在本机的账号（只读，用来找出要带到网页账号上的收藏）
    private var accounts: [String: String] { load("accounts", [:]) }

    private static let site = URL(string: "https://wuyoujnd28.com")!
    private static func makeAccount() -> WebAccount {
        #if DEBUG
        if shotScene != nil { return WebAccount(origin: site, transport: WebAccount.demo) }
        #endif
        return WebAccount(origin: site)
    }
    private let account = Model.makeAccount()
    private var webUser: String? { store.string(forKey: "webUser").flatMap { $0.isEmpty ? nil : $0 } }
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var syncAgain = false

    func login(_ name: String, _ password: String, remember: Bool) async {
        guard !authenticating, !loggedIn else { return }
        authenticating = true
        defer { authenticating = false }
        let name = name.trimmingCharacters(in: .whitespaces)
        if name.isEmpty || password.isEmpty { return show("请输入账号和密码") }
        let user: String
        do {
            user = try await account.login(name, password, remember: remember)
        } catch {
            return show((error as? AccountError)?.text ?? AccountError.offline.text)
        }
        guard !Task.isCancelled, !loggedIn else { return }
        openProfile(user)
        store.set(user, forKey: "webUser")
        store.set(remember ? Date().timeIntervalSince1970 : 0, forKey: "sessionUntil")     // 大于 0 = 记住登录
        restoreFilter(user)
        withAnimation { loggedIn = true; screen = .tabs; tab = .home }
        Task { await syncFilter() }
        Task { await syncMessages() }
        await syncFavorites()
    }

    // MARK: 个人中心

    private(set) var nickname = store.string(forKey: "nickname") ?? ""
    private var registered: Double?
    var displayName: String { nickname.isEmpty ? accountName : nickname }
    /// 注册了多少天，和网页版一样不足一天算一天；没取到是 nil
    var registeredDays: Int? {
        registered.map { max(1, Int(((Date().timeIntervalSince1970 - $0) / 86400).rounded(.up))) }
    }

    func loadAccount() async {
        guard loggedIn else { return }
        let user = webUser
        do {
            let info = try await account.info()
            guard loggedIn, webUser == user else { return }
            registered = info.user.created
            setNickname(info.profile.nickname)
        } catch AccountError.signedOut {
            guard webUser == user else { return }
            signOut(AccountError.signedOut.text)
        } catch { }     // 没网：先显示上次的昵称
    }

    private func setNickname(_ name: String) {
        nickname = name
        store.set(name, forKey: "nickname")
    }

    /// 返回错误说明；nil = 改好了
    func saveNickname(_ name: String) async -> String? {
        let user = webUser
        do {
            let profile = try await account.saveNickname(name)
            guard loggedIn, webUser == user else { return nil }
            setNickname(profile.nickname)
            close()
            show("昵称已修改")
            return nil
        } catch {
            return failure(error, user: user)
        }
    }

    func changePassword(_ current: String, _ fresh: String) async -> String? {
        let user = webUser
        do {
            try await account.changePassword(current, fresh)
            guard loggedIn, webUser == user else { return nil }
            signOut("密码已修改，请重新登录")       // 服务器已经让所有登录失效
            return nil
        } catch {
            return failure(error, user: user)
        }
    }

    private func failure(_ error: Error, user: String?) -> String? {
        if case AccountError.signedOut = error {
            if webUser == user { signOut(AccountError.signedOut.text) }
            return nil
        }
        return (error as? AccountError)?.text ?? AccountError.offline.text
    }

    /// 正在用的账号名
    var accountName: String {
        #if DEBUG
        if Model.shotScene != nil { return "demo01" }
        #endif
        return webUser ?? ""
    }

    func logout() { signOut("已退出登录", notify: true) }

    /// 退出登录，或者服务器说登录失效了：回登录页。本机缓存的收藏和消息留着，下次登录同一个账号接着用
    private func signOut(_ reason: String, notify: Bool = false) {
        guard loggedIn else { return }
        if pendingWrite != nil || inboxNeedsRetry { flushMessages() }
        if let user = webUser { keepFilter(user) }
        store.removeObject(forKey: "webUser")
        store.set(0, forKey: "sessionUntil")
        Task { await account.signOut(notify: notify) }
        withAnimation { loggedIn = false; screen = .tabs; sheet = nil }
        profile = nil
        // 通知中心里这个账号的开奖通知一起清掉
        UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
        UNUserNotificationCenter.current().removeAllDeliveredNotifications()
        // 换别的账号登录时，不带上这个账号的东西
        starred = []
        favoriteStarts = [:]
        messages = []
        remoteIssue = 0
        setNickname("")
        registered = nil
        filter = nil
        condDir = -1
        condFav = false; condTail = false; condSearching = false
        condFirst = nil; condQuery = ""
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshTaskID)
        show(reason)
    }

    private func pendingKey(_ user: String) -> String { "pendingStars:" + user }

    private func queueStar(_ star: PendingStar) {
        guard let user = webUser else { return }
        var pending: [PendingStar] = load(pendingKey(user), [])
        pending.removeAll { $0.key == star.key }
        pending.append(star)
        save(pendingKey(user), pending)
        Task { await syncFavorites() }
    }

    /// 旧版本本机账号里的收藏，第一次用网页账号登录时并上去
    private func legacyFavorites() -> LocalProfile.Favorites? {
        guard !store.bool(forKey: "webMergedLegacy") else { return nil }
        let previous = store.string(forKey: "username") ?? ""
        guard !previous.isEmpty, accounts[previous] != nil else { return nil }
        let local = LocalProfile(name: previous)
        if let saved = local.read("favoritesV3", fallback: LocalProfile.Favorites?.none) { return saved }
        return LocalProfile.Favorites(keys: local.read("stars", fallback: [String]()), starts: [:])
    }

    private func validFavorite(_ key: String) -> Bool {
        let nums = parseKey(key)
        return parseTail(key) != nil || ((1...3).contains(nums.count) && nums.allSatisfy { (0...27).contains($0) } && joinKey(nums) == key)
    }

    /// 和服务器对一次收藏：先把没发出去的改动发掉，再拿回账号上的完整收藏
    func syncFavorites() async {
        #if DEBUG
        if Model.shotScene != nil { return }
        #endif
        guard loggedIn, let user = webUser else { return }
        if syncing { syncAgain = true; return }
        syncing = true
        defer {
            syncing = false
            if loggedIn, webUser != user { Task { await syncFavorites() } }     // 途中换了账号：换新账号的再来一次
        }
        repeat {
            syncAgain = false
            do {
                var remote: RemoteFavorites?
                if let legacy = legacyFavorites() {
                    let keys = legacy.keys.filter(validFavorite)
                    remote = try await account.merge(keys, starts: legacy.starts.filter { $0.value >= 0 })
                    store.set(true, forKey: "webMergedLegacy")
                }
                while let next = (load(pendingKey(user), [PendingStar]())).first {
                    guard loggedIn, webUser == user else { return }
                    remote = try await account.change(next)
                    var pending: [PendingStar] = load(pendingKey(user), [])
                    if pending.first == next { pending.removeFirst() }
                    save(pendingKey(user), pending)
                }
                if remote == nil || syncAgain { remote = try await account.favorites() }
                guard let remote, loggedIn, webUser == user else { return }
                applyFavorites(remote, user: user)
            } catch AccountError.signedOut {
                guard webUser == user else { return }
                return signOut(AccountError.signedOut.text)
            } catch {
                return   // 没网或服务器出错：先用本机缓存，下次回到 App 再同步
            }
        } while syncAgain
    }

    // MARK: 消息（收藏开奖存在账号上，和网页版共用；系统消息只在本机）

    @ObservationIgnored private var remoteIssue = 0          // 账号上的消息算到了哪一期；0 = 还没取过，或服务器没有这个功能
    @ObservationIgnored private var messageSyncing = false
    @ObservationIgnored private var messageAgain = false

    private func inboxKey(_ user: String) -> String { "pendingInbox:" + user }

    /// 记下已读和删除，再发给服务器
    private func queueInbox(_ change: (inout PendingInbox) -> Void) {
        guard let user = webUser else { return }
        var pending = load(inboxKey(user), PendingInbox())
        change(&pending)
        save(inboxKey(user), pending)
        Task { await syncMessages() }
    }

    /// 手机上看得到的最新一条是哪一期：全部已读、清空只到这一期，不会动到还没看到的新消息
    private var newestMessage: Int { messages.compactMap(\.hitID).map(PendingInbox.issue).max() ?? 0 }

    func readMessage(_ message: Message) {
        guard let i = messages.firstIndex(where: { $0.id == message.id }), messages[i].unread else { return }
        messages[i].unread = false
        if let id = message.hitID { queueInbox { $0.markRead(id) } }
    }

    func readAllMessages() {
        guard messages.contains(where: \.unread) else { return }
        var updated = messages
        for index in updated.indices { updated[index].unread = false }
        messages = updated
        let newest = newestMessage
        if newest > 0 { queueInbox { $0.readAll(through: newest) } }
    }

    func deleteMessage(_ message: Message) {
        messages.removeAll { $0.id == message.id }
        if let id = message.hitID { queueInbox { $0.markDeleted(id) } }
    }

    func clearMessages() {
        let newest = newestMessage
        messages = []
        if newest > 0 { queueInbox { $0.deleteAll(through: newest) } }
    }

    /// 和账号对一次消息：第一次先把手机上原有的并上去，再发没发出去的已读和删除，最后换成账号上的。
    /// 服务器还没有这个功能、没网时，继续用本机的
    func syncMessages() async {
        #if DEBUG
        if let scene = Model.shotScene, scene != "login" { return }      // 从登录页开始的界面测试用假服务器走一遍
        #endif
        guard loggedIn, let user = webUser else { return }
        if messageSyncing { messageAgain = true; return }
        messageSyncing = true
        defer {
            messageSyncing = false
            if loggedIn, webUser != user { Task { await syncMessages() } }      // 途中换了账号：换新账号的再来一次
        }
        let imported = "importedMessages:" + user
        repeat {
            messageAgain = false
            do {
                var remote: RemoteMessages?
                if !store.bool(forKey: imported) {
                    let old = messages.filter { $0.hitID != nil }
                    for start in stride(from: 0, to: old.count, by: PendingInbox.batch) {
                        remote = try await account.importMessages(Array(old[start..<min(old.count, start + PendingInbox.batch)]))
                        guard loggedIn, webUser == user else { return }
                    }
                }
                while let step = load(inboxKey(user), PendingInbox()).next {
                    remote = try await account.change(step)
                    var pending = load(inboxKey(user), PendingInbox())
                    pending.finish(step)
                    save(inboxKey(user), pending)
                    guard loggedIn, webUser == user else { return }
                }
                let latest: RemoteMessages
                if let remote { latest = remote } else { latest = try await account.messages() }
                guard loggedIn, webUser == user, profile != nil else { return }
                store.set(true, forKey: imported)
                remoteIssue = latest.last
                let next = MessageBox.merge(messages, latest, pending: load(inboxKey(user), PendingInbox()), limit: Self.messageLimit)
                if next != messages { messages = next }
            } catch AccountError.signedOut {
                guard webUser == user else { return }
                return signOut(AccountError.signedOut.text)
            } catch {
                return
            }
        } while messageAgain
    }

    // MARK: 筛选和排序（存在账号上，和网页版共用）

    func applyFilter(_ next: CondFilter?) {
        filter = next
        queueFilter()
    }

    func toggleSort() {
        condDir = -condDir
        queueFilter()
    }

    private func filterKey(_ user: String) -> String { "pendingFilter:" + user }

    /// 没网时改的筛选还没发出去就退出了：按账号存着，下次登录同一个账号再接着发
    private struct SavedFilter: Codable { let filter: CondFilter?; let dir: Int }
    private func savedFilterKey(_ user: String) -> String { "savedFilter:" + user }

    private func keepFilter(_ user: String) {
        guard store.bool(forKey: filterKey(user)) else { return }
        save(savedFilterKey(user), SavedFilter(filter: filter, dir: condDir))
    }

    private func restoreFilter(_ user: String) {
        defer { store.removeObject(forKey: savedFilterKey(user)) }
        guard store.bool(forKey: filterKey(user)) else { return }
        guard let saved = load(savedFilterKey(user), SavedFilter?.none) else { return store.set(false, forKey: filterKey(user)) }
        filter = saved.filter
        condDir = saved.dir > 0 ? 1 : -1
    }

    @ObservationIgnored private var filterSyncing = false

    private func queueFilter() {
        guard let user = webUser else { return }
        store.set(true, forKey: filterKey(user))
        Task { await syncFilter() }
    }

    /// 本机改过的先发上去；没改过就用账号上的。没网时先用本机的，下次回到 App 再同步
    func syncFilter() async {
        #if DEBUG
        if Model.shotScene != nil { return }
        #endif
        guard loggedIn, let user = webUser, !filterSyncing else { return }
        filterSyncing = true
        defer {
            filterSyncing = false
            // 等网络的时候换了账号：换新账号的再来一次
            if loggedIn, webUser != user { Task { await syncFilter() } }
        }
        do {
            if !store.bool(forKey: filterKey(user)) {
                let remote = try await account.conditionFilter()
                guard loggedIn, webUser == user, !store.bool(forKey: filterKey(user)) else { return await sendFilter(user) }
                if remote.updated != nil {
                    let next = remote.filter?.local(tab: filter?.tab ?? 0)
                    if next != filter { filter = next }
                    let dir = remote.sort == "asc" ? 1 : -1
                    if dir != condDir { condDir = dir }
                    return
                }
                guard filter != nil || condDir > 0 else { return }      // 账号上还没存过：把本机现在的带上去
                store.set(true, forKey: filterKey(user))
            }
        } catch { return }
        await sendFilter(user)
    }

    private func sendFilter(_ user: String) async {
        while loggedIn, webUser == user, store.bool(forKey: filterKey(user)) {
            let sent = filter, dir = condDir
            guard (try? await account.saveConditionFilter(sent.map(RemoteFilter.init), ascending: dir > 0)) != nil else { return }
            if webUser == user, sent == filter, dir == condDir { store.set(false, forKey: filterKey(user)) }
        }
    }

    private func applyFavorites(_ remote: RemoteFavorites, user: String) {
        var keys: [String] = []
        var seen = Set<String>()
        for key in remote.keys where validFavorite(key) && seen.insert(key).inserted { keys.append(key) }
        // 同步途中又点了收藏的，以本机这次操作为准
        for star in load(pendingKey(user), [PendingStar]()) {
            keys.removeAll { $0 == star.key }
            if star.saved { keys.append(star.key) }
        }
        let latest = max(checkedIssue, history.sums.count)
        var starts: [String: Int] = [:]
        for key in keys {
            // 网页上新收藏的没有起始期：从现在开始算，不会把以前开过的补发成提醒
            starts[key] = favoriteStarts[key] ?? remote.starts[key].map { max(0, $0) } ?? latest
        }
        guard keys != starred || starts != favoriteStarts else { return }
        profile?.save("favoritesV3", LocalProfile.Favorites(keys: keys, starts: starts))
        favoriteStarts = starts
        starred = keys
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
        ["cond", "cond3", "condtail", "condfav", "condsearch", "anachart", "anarecs", "anatail", "anaonetail", "record", "records"].contains(shotScene ?? "")
    }

    private func applyShot() -> Bool {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-shot"), i + 1 < args.count else { return false }
        let name = args[i + 1]
        loggedIn = name != "login"
        seconds = 74
        let tabs: [String: Tab] = ["home": .home, "cond": .cond, "filter": .cond,
                                   "ana": .analysis, "count": .analysis, "keypad": .analysis]
        if let t = tabs[name] { tab = t }
        if name == "cond3" { tab = .cond; condKind = 2 }
        if name == "condtail" { tab = .cond; condTail = true }
        if name == "condfav" { tab = .cond; condFav = true }
        if name == "condsearch" { tab = .cond; condSearching = true; condQuery = "0315" }
        if name == "anatail" { tab = .analysis; tail = 37 }
        if name == "anaonetail" { tab = .analysis; tail = 107 }
        if name == "hometail" { missTail = true }
        if ["anachart", "anarecs", "record", "records"].contains(name) { tab = .analysis; segment = 1; numbers = [13, 14, 15]; slot = 0 }
        if name == "record" { record = Occurrence(seq: nil, issue: 100, gap: 3, percent: 0); sheet = .record }
        count = 100; records = 20; filter = nil; condDir = -1
        offline = name == "offline"
        stalled = offline
        loading = name == "loading"
        late = name == "late"
        maintenance = name == "maint" ? 24 * 60 : 0
        let screens: [String: Screen] = ["msg": .messages, "me": .me, "nick": .me, "pwd": .me]
        if let s = screens[name] { screen = s }
        if name == "msg" {
            messages = [Message(code: "0315", title: "0315 收藏开奖", detail: "03 - 15"),
                        Message(title: "系统消息", detail: "消息中心已支持分类查看")]
        }
        let sheets: [String: Sheet] = ["count": .count, "keypad": .keypad, "filter": .filter,
                                       "records": .records, "nick": .nickname, "pwd": .password]
        if let s = sheets[name] { sheet = s }
        if name == "tailpad" { tab = .analysis; tail = 37; tailSlot = 1; sheet = .tail }
        if name == "filterrecent" {
            tab = .cond; sheet = .filter
            filter = CondFilter(tab: 4, shareP: 92, shareN: 200)
        }
        starred = ["03 15", "04 07", "07 07 07", "13", "尾37"]
        return true
    }
    #endif
}

/// 倒计时秒数，单独发布变化
@MainActor
final class Countdown: ObservableObject {
    @Published var seconds = 0
}
