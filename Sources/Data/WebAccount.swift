import Foundation

/// 网页版账号：App 和 wuyoujnd28.com 用同一个账号登录，收藏存在账号上，两边互通。
/// 登录后服务器发一个会话 Cookie（存在系统 Cookie 里）；记住登录的，常用时服务器会自动往后延，
/// 改收藏时还要带上登录时拿到的 CSRF 口令。
struct RemoteFavorites: Codable, Equatable {
    let keys: [String]
    let starts: [String: Int]
}

/// 账号上存的条件筛选和排序，字段和网页版一样。updated 是空的表示这个账号还没存过
struct RemoteFilter: Codable, Equatable {
    var curLo = 0.0
    var curHi: Double?
    var lastLo = 0.0
    var lastHi: Double?
    var oddLo = 100.0
    var oddHi: Double?
    var shareK = 2.5
    var shareP: Double?
    var shareN: Int?

    /// 「最近出现」没选也要明确发 null：不发这一项，服务器会保留网页上选的次数
    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        try box.encode(curLo, forKey: .curLo); try box.encode(curHi, forKey: .curHi)
        try box.encode(lastLo, forKey: .lastLo); try box.encode(lastHi, forKey: .lastHi)
        try box.encode(oddLo, forKey: .oddLo); try box.encode(oddHi, forKey: .oddHi)
        try box.encode(shareK, forKey: .shareK); try box.encode(shareP, forKey: .shareP)
        try box.encode(shareN, forKey: .shareN)
    }

    init(_ f: CondFilter) {
        curLo = f.curLo; curHi = f.curHi; lastLo = f.lastLo; lastHi = f.lastHi
        oddLo = f.oddLo; oddHi = f.oddHi; shareK = min(10, f.shareK); shareP = f.shareP
        shareN = f.shareP == nil ? nil : f.shareN
    }

    func local(tab: Int) -> CondFilter? {
        var f = CondFilter()
        f.tab = tab
        f.curLo = curLo; f.curHi = curHi; f.lastLo = lastLo; f.lastHi = lastHi
        f.oddLo = oddLo; f.oddHi = oddHi; f.shareK = shareK; f.shareP = shareP
        f.shareN = shareP == nil ? nil : shareN.map { min(10_000, max(1, $0)) }      // 没有最低占比，次数不起作用
        return f.isOn ? f : nil
    }
}
struct RemoteFilterState: Decodable {
    let filter: RemoteFilter?
    let sort: String
    let updated: Int?
}

/// 还没同步到服务器的一次收藏 / 取消收藏
struct PendingStar: Codable, Equatable {
    let key: String
    let saved: Bool
    let start: Int?
}

/// 个人中心用的账号信息
struct AccountInfo: Decodable {
    struct User: Decodable { let username: String; let created: Double }
    struct Profile: Decodable { let nickname: String }
    let user: User
    let profile: Profile
}

enum AccountError: Error {
    case signedOut               // 会话过期或被注销，要重新登录
    case offline                 // 连不上服务器
    case missing                 // 服务器版本旧，还没有这个功能
    case message(String)         // 服务器给的原因，比如“账号或密码不正确”

    var text: String {
        switch self {
        case .signedOut: return "登录已过期，请重新登录"
        case .offline: return "网络连接失败，请检查网络后重试"
        case .missing: return "服务器还没有这个功能"
        case .message(let text): return text
        }
    }
}

actor WebAccount {
    typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

    private struct Session: Decodable {
        struct User: Decodable { let username: String }
        let csrf: String
        let user: User
    }
    private struct Detail: Decodable { let detail: String }
    private struct Login: Encodable { let username: String; let password: String; let remember: Bool }
    private struct Change: Encodable { let key: String; let saved: Bool; let start: Int? }
    private struct FilterChange: Encodable { let filter: RemoteFilter?; let sort: String }
    private struct Merge: Encodable { let keys: [String]; let starts: [String: Int] }

    private let origin: URL
    private let transport: Transport
    private let defaults: UserDefaults
    private var csrf: String? {
        get { defaults.string(forKey: "webCSRF") }
        set { defaults.set(newValue, forKey: "webCSRF") }
    }

    init(origin: URL, defaults: UserDefaults = .standard, transport: Transport? = nil) {
        self.origin = origin
        self.defaults = defaults
        if let transport {
            self.transport = transport
        } else {
            let configuration = URLSessionConfiguration.default
            configuration.httpCookieStorage = .shared
            configuration.httpCookieAcceptPolicy = .always
            configuration.httpShouldSetCookies = true
            configuration.urlCache = nil
            configuration.timeoutIntervalForResource = 40
            let session = URLSession(configuration: configuration)
            self.transport = { request in
                let (data, response) = try await session.data(for: request)
                return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
            }
        }
    }

    /// 返回服务器上的账号名（统一小写）
    func login(_ username: String, _ password: String, remember: Bool) async throws -> String {
        let session: Session = try await send("POST", "/api/app/login",
                                              Login(username: username, password: password, remember: remember))
        csrf = session.csrf
        return session.user.username
    }

    /// 清掉本机的登录信息，马上生效；notify 时再请服务器注销这次登录（没网也不影响本机退出）
    func signOut(notify: Bool) async {
        let cookies = HTTPCookieStorage.shared.cookies(for: origin) ?? []
        let token = csrf
        csrf = nil
        for cookie in cookies { HTTPCookieStorage.shared.deleteCookie(cookie) }
        guard notify, let token, !cookies.isEmpty, let url = URL(string: "/api/logout", relativeTo: origin) else { return }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false      // 自己带上旧的 Cookie；退出后马上重新登录也不会互相影响
        for (name, value) in HTTPCookie.requestHeaderFields(with: cookies) { request.setValue(value, forHTTPHeaderField: name) }
        request.setValue(token, forHTTPHeaderField: "X-CSRF-Token")
        _ = try? await transport(request)
    }

    func favorites() async throws -> RemoteFavorites {
        try await send("GET", "/api/app/favorites", Optional<Merge>.none)
    }

    func change(_ star: PendingStar) async throws -> RemoteFavorites {
        try await send("PATCH", "/api/app/favorites", Change(key: star.key, saved: star.saved, start: star.start))
    }

    func info() async throws -> AccountInfo { try await send("GET", "/api/account", Optional<Merge>.none) }

    func saveNickname(_ name: String) async throws -> AccountInfo.Profile {
        struct Body: Encodable { let nickname: String }
        struct Saved: Decodable { let profile: AccountInfo.Profile }
        let saved: Saved = try await send("POST", "/api/account/profile", Body(nickname: name))
        return saved.profile
    }

    func changePassword(_ current: String, _ fresh: String) async throws {
        struct Body: Encodable { let current_password: String; let new_password: String }
        struct Done: Decodable { let ok: Bool }
        let _: Done = try await send("POST", "/api/settings/password", Body(current_password: current, new_password: fresh))
    }

    func conditionFilter() async throws -> RemoteFilterState {
        try await send("GET", "/api/app/condition-filter", Optional<Merge>.none)
    }

    func saveConditionFilter(_ filter: RemoteFilter?, ascending: Bool) async throws -> RemoteFilterState {
        try await send("PUT", "/api/app/condition-filter", FilterChange(filter: filter, sort: ascending ? "asc" : "desc"))
    }

    func messages() async throws -> RemoteMessages {
        try await send("GET", "/api/app/messages", Optional<Merge>.none)
    }

    /// 把已读或删除告诉服务器，拿回账号上完整的消息
    func change(_ step: PendingInbox.Step) async throws -> RemoteMessages {
        struct Body: Encodable { let ids: [String]?; let through: Int? }
        return try await send("POST", step.delete ? "/api/app/messages/delete" : "/api/app/messages/read",
                              step.through > 0 ? Body(ids: nil, through: step.through) : Body(ids: step.ids, through: nil))
    }

    /// 把这台手机上原有的收藏开奖消息并到账号上（重复的、对不上开奖结果的服务器会忽略）
    func importMessages(_ messages: [Message]) async throws -> RemoteMessages {
        struct Item: Encodable { let issue: Int; let key: String; let read: Bool }
        struct Body: Encodable { let items: [Item] }
        return try await send("POST", "/api/app/messages/import", Body(items: messages.compactMap { message in
            guard let id = message.hitID, let key = message.key else { return nil }
            return Item(issue: PendingInbox.issue(id), key: key, read: !message.unread)
        }))
    }

    /// 把这台手机上原来的收藏并到账号上（只加不删）。服务器单次最多收 500 个，分批发。
    func merge(_ keys: [String], starts: [String: Int]) async throws -> RemoteFavorites {
        var result = try await favorites()
        for offset in stride(from: 0, to: keys.count, by: 400) {
            let part = Array(keys[offset..<min(keys.count, offset + 400)])
            let partStarts = starts.filter { part.contains($0.key) }
            result = try await send("POST", "/api/app/favorites", Merge(keys: part, starts: partStarts))
        }
        return result
    }

    private func send<Body: Encodable, Value: Decodable>(_ method: String, _ path: String, _ body: Body?,
                                                         retried: Bool = false) async throws -> Value {
        guard let url = URL(string: path, relativeTo: origin) else { throw AccountError.offline }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = try JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if method != "GET", let csrf { request.setValue(csrf, forHTTPHeaderField: "X-CSRF-Token") }
        let data: Data
        let status: Int
        do {
            (data, status) = try await transport(request)
        } catch {
            throw AccountError.offline
        }
        let login = path == "/api/app/login"
        if status == 200 {
            guard let value = try? JSONDecoder().decode(Value.self, from: data) else {
                throw AccountError.message("服务器返回的数据不对，请稍后重试")
            }
            return value
        }
        if status == 401 && !login { throw AccountError.signedOut }
        // 口令和会话对不上（比如在别处重新登录过）：取一次新的口令再试
        if status == 403 && !login && !retried && method != "GET" {
            let session: Session = try await send("GET", "/api/session", Optional<Merge>.none, retried: true)
            csrf = session.csrf
            return try await send(method, path, body, retried: true)
        }
        if status == 404 && login { throw AccountError.message("服务器还没升级到 R99，暂时不能登录") }
        if status == 404 && path.hasPrefix("/api/app/messages") { throw AccountError.missing }
        if let detail = try? JSONDecoder().decode(Detail.self, from: data) { throw AccountError.message(detail.detail) }
        throw AccountError.message("服务器暂时不可用（\(status)），请稍后重试")
    }
}

#if DEBUG
extension WebAccount {
    /// 截图和界面测试用的假服务器：账号 demo01 / 密码 demo1234567，不联网
    /// 账号上的两条收藏开奖，删掉、已读以后记在内存里
    private final class DemoMessages: @unchecked Sendable {
        private let lock = NSLock()
        private var rows: [(issue: Int, key: String, read: Bool)] = [(3_651_280, "03 15", false), (3_651_270, "13", false)]
        private let last = 3_651_286

        func reply(_ action: String, _ body: [String: Any]?) throws -> Data {
            lock.lock()
            defer { lock.unlock() }
            let ids = body?["ids"] as? [String] ?? [], through = body?["through"] as? Int ?? 0
            func chosen(_ row: (issue: Int, key: String, read: Bool)) -> Bool {
                row.issue <= through || ids.contains("\(row.issue):\(row.key)")
            }
            if action == "delete" { rows.removeAll(where: chosen) }
            if action == "read" { for i in rows.indices where chosen(rows[i]) { rows[i].read = true } }
            let items = rows.map { ["id": "\($0.issue):\($0.key)", "issue": $0.issue, "key": $0.key,
                                    "time": "2026-12-22 18:46:00", "read": $0.read] as [String: Any] }
            return try JSONSerialization.data(withJSONObject: ["items": items, "unread": rows.filter { !$0.read }.count, "last": last])
        }
    }
    private static let demoMessages = DemoMessages()

    static let demo: Transport = { request in
        func json(_ value: String) -> Data { Data(value.utf8) }
        switch (request.httpMethod ?? "GET", request.url?.path ?? "") {
        case ("POST", "/api/app/login"):
            let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
            guard (body?["username"] as? String)?.lowercased() == "demo01", body?["password"] as? String == "demo1234567" else {
                return (json(#"{"detail":"账号或密码不正确"}"#), 401)
            }
            return (json(#"{"csrf":"demo","user":{"username":"demo01"}}"#), 200)
        case ("GET", "/api/account"):
            return (json(#"{"user":{"username":"demo01","created":1790000000},"profile":{"nickname":"向日葵"}}"#), 200)
        case ("POST", "/api/account/profile"):
            let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
            let name = body?["nickname"] as? String ?? ""
            return (try JSONSerialization.data(withJSONObject: ["profile": ["nickname": name]]), 200)
        case ("POST", "/api/settings/password"):
            let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
            if body?["current_password"] as? String != "demo1234567" { return (json(#"{"detail":"当前密码不正确"}"#), 400) }
            return (json(#"{"ok":true}"#), 200)
        case (_, let path) where path.hasPrefix("/api/app/messages"):
            let body = (try? JSONSerialization.jsonObject(with: request.httpBody ?? Data())) as? [String: Any]
            return (try demoMessages.reply((path as NSString).lastPathComponent, body), 200)
        default:
            return (json(#"{"keys":[],"starts":{}}"#), 200)
        }
    }
}
#endif
