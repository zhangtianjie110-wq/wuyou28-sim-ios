private actor Replay {
    private var pending: CheckedContinuation<Data, Never>?
    private var step = 0

    func load(_ request: URLRequest) async throws -> Data {
        step += 1
        let cursors = [0, 1, 1, 1, 2, 0]
        let after = cursors[step - 1]
        precondition(request.url?.query == "after=\(after)")
        if step == 2 { throw URLError(.notConnectedToInternet) }
        if step == 3 { return await withCheckedContinuation { pending = $0 } }
        if step == 5 { return Data([0]) }
        let last = step == 6 ? 3 : after + 1
        let recent = (1...last).reversed().map { Draw(issue: $0, minutes: 1, digits: [0, 0, 7]) }
        return try JSONEncoder().encode(Snapshot(after: after, last: last, sums: Data(repeating: 7, count: last - after), recent: recent, seconds: 60))
    }

    func waitForPending() async {
        while pending == nil { await Task.yield() }
    }

    func release() {
        pending?.resume(returning: Data([0]))
        pending = nil
    }
}

extension LiveFeed {
    static func checkRecovery(_ directory: URL) async throws {
        let replay = Replay()
        let origin = URL(string: "https://example.invalid")!
        let feed = LiveFeed(origin: origin, directory: directory) { try await replay.load($0) }
        let first = try await feed.refresh(verifyRecent: false)
        precondition(first.index.sums == [7])
        do {
            _ = try await feed.refresh(verifyRecent: false)
            fatalError("expected offline")
        } catch let error as URLError where error.code == .notConnectedToInternet {}
        let slow = Task { try await feed.refresh(verifyRecent: false) }
        await replay.waitForPending()
        let newest = try await feed.refresh(verifyRecent: false)
        await replay.release()
        do {
            _ = try await slow.value
            fatalError("accepted stale response")
        } catch is CancellationError {}
        precondition(newest.index.sums == [7, 7])
        let restored = await LiveFeed(origin: origin, directory: directory).cached()
        precondition(restored?.index.sums == [7, 7])
        let rebuilt = try await feed.refresh(verifyRecent: false)
        precondition(rebuilt.index.sums == [7, 7, 7])
        let reopened = await LiveFeed(origin: origin, directory: directory).cached()
        precondition(reopened?.index.sums == rebuilt.index.sums)
        let base = directory.appending(path: "sim-history-v1.json")
        var damaged = try Data(contentsOf: base)
        damaged[damaged.count - 1] ^= 1
        try damaged.write(to: base)
        let recovery = LiveFeed(origin: origin, directory: directory) { request in
            precondition(request.url?.query == "after=0")
            let recent = (1...4).reversed().map { Draw(issue: $0, minutes: 2, digits: [0, 0, 7]) }
            return try JSONEncoder().encode(Snapshot(after: 0, last: 4, sums: Data(repeating: 7, count: 4), recent: recent, seconds: 30))
        }
        let rejected = await recovery.cached()
        precondition(rejected == nil)
        let recovered = try await recovery.refresh(verifyRecent: false)
        let verified = await LiveFeed(origin: origin, directory: directory).cached()
        precondition(recovered.index.sums == [7, 7, 7, 7] && verified?.index.sums == recovered.index.sums)
    }
    func checkBatch(_ file: URL) throws {
        let values = Data(repeating: 7, count: 8195)
        let recent = (0..<100).map { Draw(issue: values.count - $0, minutes: 0, digits: [0, 0, 7]) }
        let snapshot = Snapshot(after: 0, last: values.count, sums: values, recent: recent, seconds: 10)
        var bytes = try JSONEncoder().encode(snapshot)
        let digest = SHA256.hash(data: bytes)
        bytes.append(contentsOf: digest)
        try Data(bytes.dropLast()).write(to: file)
        precondition(readPart(file) == nil && index.sums.isEmpty)
        try bytes.write(to: file)
        precondition(readPart(file) != nil && index.sums.count == values.count)
        let favorites = ["07", "07 07", "07 07 07"]
        let first = matches(after: 2, through: 4098, favorites: favorites, starts: ["07": 4098])
        let second = matches(after: 4098, through: 8194, favorites: favorites, starts: ["07": 4098])
        precondition(first.count == 8192 && second.count == 12288)
        precondition(first.first?.0 == 4098 && second.last?.0 == 4099)
        let root = file.deletingLastPathComponent().appendingPathComponent("batch-recovery")
        let profile = LocalProfile(name: "batch", root: root)
        func messages(_ hits: [(Int, [Int])]) -> [Message] {
            hits.map { Message(title: joinCode($0.1), detail: String($0.0)) }
        }
        var saved = messages(first)
        saved[0].unread = false
        precondition(profile.writeInbox(saved, issue: 4098))
        let folders = try FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("ProfilesV2"), includingPropertiesForKeys: nil)
        precondition(folders.count == 1)
        let obstruction = folders[0].appendingPathComponent("inbox-v3.bak")
        try FileManager.default.createDirectory(at: obstruction, withIntermediateDirectories: false)
        precondition(!profile.writeInbox(messages(second) + saved, issue: 8194))
        try FileManager.default.removeItem(at: obstruction)
        let retry = LocalProfile(name: "batch", root: root)
        guard let previous = retry.restoreInbox() else { fatalError("missing first batch") }
        precondition(previous.issue == 4098 && previous.messages == saved)
        let replay = matches(after: previous.issue, through: 8194, favorites: favorites, starts: ["07": 4098])
        let merged = messages(replay) + previous.messages
        precondition(merged.count == 20480 && retry.writeInbox(merged, issue: 8194))
        precondition(!retry.writeInbox(saved, issue: 4098))
        let restored = LocalProfile(name: "batch", root: root).restoreInbox()
        precondition(restored?.issue == 8194 && restored?.messages == merged)
        precondition(Set(merged.map { $0.title + ":" + $0.detail }).count == merged.count)
        precondition(matches(after: 8194, through: 8195, favorites: [], starts: [:]).isEmpty)
        precondition(matches(after: 8195, through: 8195, favorites: favorites, starts: [:]).isEmpty)
        precondition(index.stats([7, 7, 7]).maximum == 1)
        precondition(index.summary([7, 7]).count == 8194)
        let boundary = matches(after: 8193, through: 8195, favorites: ["07", "07"], starts: ["07": 8194])
        precondition(boundary.count == 1 && boundary.first?.0 == 8195)
        let started = Date(timeIntervalSince1970: 1_767_225_599)
        let received = started.addingTimeInterval(2)
        var paused = snapshot
        paused.maintenanceUntil = "00:30"
        let waiting = update(paused, recent: recent, started: started, received: received)
        precondition(waiting.maintenanceUntil == "00:30" && waiting.deadline == started.addingTimeInterval(11))
        let resumed = update(snapshot, recent: recent, started: received, received: received)
        precondition(resumed.maintenanceUntil == nil && resumed.deadline == received.addingTimeInterval(10))
        for jump in [-3600.0, 3600.0] {
            let changed = started.addingTimeInterval(jump)
            let corrected = update(snapshot, recent: recent, started: started, received: changed)
            precondition(corrected.deadline == changed.addingTimeInterval(10))
        }
    }

    func checkCatalog() {
        var values = Data()
        var favorites = [String]()
        for first in 0..<28 {
            favorites.append(joinKey([first]))
            for second in 0..<28 {
                favorites.append(joinKey([first, second]))
                for third in 0..<28 {
                    favorites.append(joinKey([first, second, third]))
                    values.append(contentsOf: [UInt8(first), UInt8(second), UInt8(third)])
                }
            }
        }
        index = HistoryIndex()
        var positions = [[Int]: [Int]]()
        for end in 1...values.count {
            for width in 1...min(3, end) {
                let numbers = values[(end - width)..<end].map { Int($0) }
                positions[numbers, default: []].append(end)
            }
        }
        precondition(positions.count == 22764 && favorites.count == positions.count)
        for start in stride(from: 0, to: values.count, by: 4096) {
            index.append(values.subdata(in: start..<min(start + 4096, values.count)))
        }
        for (numbers, issues) in positions {
            let stats = index.stats(numbers)
            let gaps = zip(issues.dropFirst(), issues).map { $0.0 - $0.1 }
            let current = values.count - issues.last!
            precondition(stats.count == issues.count && stats.current == current)
            precondition(stats.maximum == (gaps.max() ?? 0) && stats.gaps == gaps + [current])
            precondition(index.previous(numbers) == gaps.last)
            let mean = gaps.isEmpty ? 0 : Double(gaps.reduce(0, +)) / Double(gaps.count)
            precondition(index.summary(numbers).mean == mean && stats.average == max(1, Int(mean.rounded())))
            let within = gaps.filter { Double($0) <= oddsValue(numbers) }.count
            let expected: Double? = gaps.isEmpty ? nil : 100 * Double(within) / Double(gaps.count)
            precondition(index.share(numbers, within: 1) == expected)
        }
        let last = values.count
        let hits = matches(after: last - 4096, through: last, favorites: favorites, starts: [:])
        precondition(hits.count == 4096 * 3)
        for (offset, hit) in hits.enumerated() {
            let end = last - offset / 3
            let width = offset % 3 + 1
            precondition(hit.0 == end && hit.1 == values[(end - width)..<end].map { Int($0) })
        }
    }
}

@main struct CandidateChecks {
    static func checkConditions() {
        let midnight = Date(timeIntervalSince1970: 1_767_225_600)
        let model = Model()
        precondition(ConditionCatalog.ids.count == 5870 && ConditionCatalog.ids[[0, 9]] == "0001")
        precondition(model.allConditions().count == 5870)
        model.condKind = 2
        precondition(model.allConditions().count == 5195)
        model.condKind = 1
        model.condFirst = 0
        precondition(model.allConditions().map { $0.nums } == (9...17).map { [0, $0] })
        model.condFirst = nil
        precondition(model.allConditions().count == 675)
        model.condFirst = 0
        model.condKind = 0
        model.condQuery = "0315"
        precondition(Set(model.allConditions().map(\.id)) == Set(["0064", "0315", "0397", "2562"]))
        model.condQuery = ""
        model.condKind = 1
        model.append(Data([0, 9, 0, 9, 0, 2]))
        // 倍数 = 遗漏 ÷ 赔率：0 9 刚开过，倍数最低
        precondition(model.allConditions().last?.nums == [0, 9])
        model.condDir = 1
        precondition(model.allConditions().first?.nums == [0, 9])
        var filter = CondFilter()
        filter.curLo = 0.0001
        filter.curHi = 0.0002
        precondition(model.conditionCount(filter) == 1)
        model.filter = filter
        precondition(model.allConditions().map { $0.nums } == [[0, 9]])
        precondition(model.stats([0, 9]).count == 2 && model.missItems()[9].current == 2)
        let revision = model.historyRevision
        model.append(Data([0, 9]))
        precondition(model.historyRevision > revision && model.conditionCount(filter) == 0)
        precondition(model.allConditions().isEmpty && model.stats([0, 9]).count == 3)
        precondition(model.missItems()[9].current == 0)
        let later = midnight.addingTimeInterval(60)
        precondition(!DrawTiming.delayed(deadline: midnight, now: midnight.addingTimeInterval(59.99)))
        precondition(DrawTiming.delayed(deadline: midnight, now: later))
        precondition(DrawTiming.deadline(previous: midnight, received: later, sameIssue: true, now: later) == midnight)
        precondition(DrawTiming.deadline(previous: midnight, received: later, sameIssue: false, now: later) == later)
        precondition(DrawTiming.deadline(previous: .distantPast, received: midnight, sameIssue: true, now: later) == midnight)
        precondition(DrawTiming.deadline(previous: midnight, received: later, sameIssue: true, now: midnight) == later)
        // 北京时间 19:29 / 19:30 / 19:39 / 19:40，最新一期是维护前的 18:58 或恢复后的 19:33
        let resume = midnight.addingTimeInterval(11.5 * 3600)
        precondition(!DrawTiming.resuming(lastDraw: 1138, now: resume.addingTimeInterval(-1)))
        precondition(DrawTiming.resuming(lastDraw: 1138, now: resume))
        precondition(DrawTiming.resuming(lastDraw: 1138, now: resume.addingTimeInterval(599)))
        precondition(!DrawTiming.resuming(lastDraw: 1138, now: resume.addingTimeInterval(600)))
        precondition(!DrawTiming.resuming(lastDraw: 1173, now: resume.addingTimeInterval(300)))
    }
    static func checkOdds() {
        precondition(oddsText([0]) == "1000" && oddsText([3]) == "100" && oddsText([13]) == "13.3")
        precondition(oddsText([4]) == "66.6" && oddsText([6]) == "35.7" && oddsText([9, 21]) == "649.3")
        precondition(oddsText([3, 13]) == "1333.3" && oddsValue([13]) == 13.3)
        precondition(oddsTenths([0, 0, 0]) == 10_000_000_000)
        let model = Model()
        model.condKind = 1
        precondition(model.allConditions().count == 675 && model.conditionCount(CondFilter()) == 675)
        var filter = CondFilter()
        precondition(!filter.isOn)
        filter.oddLo = 1000
        precondition(filter.isOn && model.conditionCount(filter) == 359)
        filter.oddLo = 100
        filter.oddHi = 500
        precondition(model.conditionCount(filter) == 192)
        var saved = CondFilter()
        saved.oddLo = 1000
        saved.oddBase = nil
        precondition(CondFilter.migrated(saved) == nil)
        saved.oddHi = 5000
        let migrated = CondFilter.migrated(saved)
        precondition(migrated?.oddLo == 100 && migrated?.oddHi == 5000 && migrated?.oddBase == 100)
        filter = CondFilter()
        filter.oddLo = 1000
        precondition(CondFilter.migrated(filter) == filter)
    }
    /// 开奖动画：和网页版 home.js 的 reelAt 逐项一致（下面的数由网页版代码算出），停住的数字一定是结果
    static func checkReel() {
        let start = Date(timeIntervalSince1970: 1_800_000_000), values = [8, 6, 8, 22]
        // 等了多久、结果到了多久（-1 = 没到）、第几个球、位置、速度
        let web: [(Double, Double, Int, Double, Double)] = [
            (0.3, -1, 0, 4.350000, 9.000000),
            (0.3, -1, 1, 5.793500, 6.900000),
            (0.3, -1, 2, 8.384000, 4.800000),
            (0.3, -1, 3, 16.137700, 3.060000),
            (4, -1, 0, 59.250000, 15.000000),
            (4, -1, 1, 60.200000, 15.000000),
            (4, -1, 2, 62.150000, 15.000000),
            (4, -1, 3, 76.180000, 17.000000),
            (4, 0.3, 0, 65.149699, 6.818182),
            (4, 0.3, 1, 63.717421, 9.886364),
            (4, 0.3, 2, 67.135038, 11.280992),
            (4, 0.3, 3, 82.061162, 14.034884),
            (4, 1, 0, 68.000000, 0.000000),
            (4, 1, 1, 66.000000, 0.000000),
            (4, 1, 2, 77.185280, 2.603306),
            (4, 1, 3, 97.677560, 7.116279),
            (0, 0.2, 0, 4.502630, 0.000000),
            (0, 0.2, 1, 6.446281, 0.000000),
            (0, 0.2, 2, 8.729300, 0.000000),
            (0, 0.2, 3, 16.224509, 0.000000),
            (0.2, 1.5, 0, 8.000000, 0.000000),
            (0.2, 1.5, 1, 16.000000, 0.000000),
            (0.2, 1.5, 2, 18.000000, 0.000000),
            (0.2, 1.5, 3, 21.730627, 0.000000),
            (63.7, 0.8, 0, 968.000000, 0.000000),
            (63.7, 0.8, 1, 965.859279, 1.363636),
            (63.7, 0.8, 2, 966.618098, 5.082645),
            (63.7, 0.8, 3, 1105.233612, 9.093023)
        ]
        for (wait, since, ball, position, speed) in web {
            var reel = DrawReel(start: start, from: [3, 5, 8, 16])
            if since >= 0 { reel.arrived = start.addingTimeInterval(wait) }
            let f = reel.frame(ball, value: values[ball], at: start.addingTimeInterval(wait + max(0, since)))
            precondition(abs(f.position - position) < 0.001 && abs(f.speed - speed) < 0.001, "reel \(wait) \(since) \(ball)")
        }
        for wait in [0, 0.05, 0.6, 3.3, 61] {
            for ball in 0..<4 {
                for value in 0..<DrawReel.count(ball) {
                    let reel = DrawReel(start: start, from: [9, 0, 4, 13], arrived: start.addingTimeInterval(wait))
                    var last = -1.0
                    for step in 0...240 {
                        let f = reel.frame(ball, value: value, at: start.addingTimeInterval(Double(step) / 240 * (wait + DrawReel.length)))
                        precondition(f.position >= last - 0.0001)      // 只往前滚，不倒退
                        last = f.position
                    }
                    let end = reel.frame(ball, value: value, at: start.addingTimeInterval(wait + DrawReel.length))
                    precondition(end.settled > 0 && Int(end.position) % DrawReel.count(ball) == value && end.position == end.position.rounded())
                }
            }
        }
    }

    static func checkTimes() async throws {
        let feed = LiveFeed(origin: URL(string: "https://example.invalid")!) { request in
            precondition(request.url?.path == "/api/public/draw-times" && request.url?.query == "issues=3521718,3000000,9")
            return Data(#"{"items":[{"issue":3521718,"time":"2026-12-22 18:56:30","digits":[3,5,8],"sum":16},{"issue":3000000,"time":"2023-05-23 12:14:00"},{"issue":9,"time":""}],"last":3521718}"#.utf8)
        }
        let times = try await feed.times([3_521_718, 3_000_000, 9])
        precondition(times == [3_521_718: "12-22 18:56", 3_000_000: "05-23 12:14"])
    }

    /// 安装包里带的历史：先只补后面几期；和服务器对不上时重新下载全部
    static func checkBundled(_ root: URL) async throws {
        let origin = URL(string: "https://example.invalid")!
        let old = Data((0..<300).map { UInt8($0 * 7 % 28) })
        let file = root.appending(path: "History.bin")
        try ((old as NSData).compressed(using: .zlib) as Data).write(to: file)
        func reply(_ all: Data, after: Int, digest: Data?) throws -> Data {
            let last = all.count
            let recent = (0..<100).map { offset -> Draw in
                let sum = Int(all[last - offset - 1])
                return Draw(issue: last - offset, minutes: offset, digits: [min(9, sum), min(9, max(0, sum - 9)), max(0, sum - 18)])
            }
            return try JSONEncoder().encode(Snapshot(audit: digest.map { Snapshot.Audit(start: 0, end: after, digest: $0) },
                                                     after: after, last: last, sums: Data(all[after...]), recent: recent, seconds: 30))
        }
        UserDefaults.standard.removeObject(forKey: "simHistoryAuditOffsetV1")
        let grown = old + Data([3, 4])
        let folder = root.appending(path: "bundled")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let feed = LiveFeed(origin: origin, directory: folder, bundled: file) { request in
            precondition(request.url?.query == "after=300&verify_recent=true&audit=0")
            return try reply(grown, after: 300, digest: Data(SHA256.hash(data: old)))
        }
        let before = await feed.cached()
        precondition(before == nil)                 // 没有最近开奖，先不显示
        let again = await feed.cached()
        precondition(again == nil)
        let update = try await feed.refresh(verifyRecent: false)
        precondition(update.index.sums == [UInt8](grown) && update.recent.first?.issue == 302)
        let saved = await LiveFeed(origin: origin, directory: folder, bundled: file).cached()
        precondition(saved?.index.sums == [UInt8](grown))      // 之后用手机里的缓存

        // 包里的历史和服务器不一样：校验不过，改成下载全部
        var fixed = grown
        fixed[5] = 27
        let other = root.appending(path: "bundled-other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let wrong = LiveFeed(origin: origin, directory: other, bundled: file) { request in
            if request.url?.query == "after=0" { return try reply(fixed, after: 0, digest: nil) }
            return try reply(fixed, after: 300, digest: Data(SHA256.hash(data: fixed.prefix(300))))
        }
        _ = await wrong.cached()
        let replaced = try await wrong.refresh(verifyRecent: true)
        precondition(replaced.index.sums == [UInt8](fixed))

        // 包里的文件坏了：当作没有，照旧下载全部
        let broken = root.appending(path: "Broken.bin")
        try Data([1, 2, 3]).write(to: broken)
        let empty = root.appending(path: "bundled-broken")
        try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
        let plain = LiveFeed(origin: origin, directory: empty, bundled: broken) { request in
            precondition(request.url?.query == "after=0")
            return try reply(grown, after: 0, digest: nil)
        }
        _ = await plain.cached()
        let full = try await plain.refresh(verifyRecent: true)
        precondition(full.index.sums == [UInt8](grown))
    }

    /// 发给服务器的消息请求和约定的格式一样；旧服务器没有这个功能时单独认出来
    static func checkMessageRequests() async throws {
        let origin = URL(string: "https://example.invalid")!
        guard let defaults = UserDefaults(suiteName: "message-checks") else { fatalError("defaults") }
        defaults.set("token", forKey: "webCSRF")
        let account = WebAccount(origin: origin, defaults: defaults) { request in
            let path = request.url?.path ?? ""
            let body = request.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? NSDictionary
            switch path {
            case "/api/app/messages": precondition(request.httpMethod == "GET" && body == nil)
            case "/api/app/messages/read": precondition(body == NSDictionary(dictionary: ["ids": ["101:03 15"]]))
            case "/api/app/messages/delete": precondition(body == NSDictionary(dictionary: ["through": 104]))
            case "/api/app/messages/import":
                let items: [[String: Any]] = [["issue": 101, "key": "03 15", "read": true], ["issue": 102, "key": "尾37", "read": false]]
                precondition(body == NSDictionary(dictionary: ["items": items]))
            default: fatalError(path)
            }
            if request.httpMethod != "GET" { precondition(request.value(forHTTPHeaderField: "X-CSRF-Token") == "token") }
            return (Data(#"{"items":[{"id":"101:03 15","issue":101,"key":"03 15","time":null,"read":true}],"unread":0,"last":104}"#.utf8), 200)
        }
        guard let pair = MessageBox.hit(issue: 101, key: "03 15", unread: false), let tail = MessageBox.hit(issue: 102, key: "尾37") else { fatalError("hit") }
        let all = try await account.messages()
        precondition(all.last == 104 && all.items.first?.read == true && all.items.first?.time == nil)
        _ = try await account.change(PendingInbox.Step(delete: false, ids: ["101:03 15"], through: 0))
        _ = try await account.change(PendingInbox.Step(delete: true, ids: [], through: 104))
        _ = try await account.importMessages([pair, tail])
        for (status, expected) in [(404, "missing"), (401, "signedOut")] {
            let other = WebAccount(origin: origin, defaults: defaults) { _ in (Data(#"{"detail":"Not Found"}"#.utf8), status) }
            do {
                _ = try await other.messages()
                fatalError("accepted \(status)")
            } catch let error as AccountError { precondition("\(error)" == expected) }
        }
    }

    /// 消息跟着账号走：编号、合并、没网时排队的已读和删除
    static func checkMessages() throws {
        func remote(_ items: String, last: Int) throws -> RemoteMessages {
            try JSONDecoder().decode(RemoteMessages.self, from: Data("{\"items\":[\(items)],\"unread\":0,\"last\":\(last)}".utf8))
        }
        guard let pair = MessageBox.hit(issue: 101, key: "03 15"), let tail = MessageBox.hit(issue: 102, key: "尾37"),
              let single = MessageBox.hit(issue: 105, key: "13") else { fatalError("hit") }
        precondition(pair.hitID == "101:03 15" && tail.hitID == "102:尾37" && single.hitID == "105:13")
        precondition(pair.title == "0315 收藏开奖" && pair.detail == "3 - 15 · 第 101 期" && tail.detail == "尾3 接 尾7 · 第 102 期")
        precondition(MessageBox.hit(issue: 1, key: "3 15") == nil && MessageBox.hit(issue: 1, key: "99") == nil)
        let system = Message(title: "系统消息", detail: "消息中心已支持分类查看", date: Date(timeIntervalSince1970: 0))
        precondition(system.hitID == nil && Message(code: "0315", title: "", detail: "03 - 15").hitID == nil)

        let items = """
            {"id":"103:03 15","issue":103,"key":"03 15","time":"2026-12-22 18:46:00","read":true},
            {"id":"101:03 15","issue":101,"key":"03 15","time":"2026-12-22 18:39:00","read":false}
            """
        let local = [single, tail, pair, system]
        let server = try remote(items, last: 103)
        let merged = MessageBox.merge(local, server, pending: PendingInbox(), limit: 500)
        // 105 服务器还没算到，留着；102 在别处删了，没了；101 编号不变；系统消息留着
        precondition(merged.map(\.hitID) == ["105:13", "103:03 15", "101:03 15", nil])
        precondition(merged.map(\.unread) == [true, false, true, true] && merged[2].id == pair.id)
        precondition(merged[2].date.timeIntervalSince1970 == 1_797_935_940)
        precondition(MessageBox.merge(merged, server, pending: PendingInbox(), limit: 500) == merged)

        var pending = PendingInbox()
        pending.markRead("101:03 15")
        pending.markDeleted("103:03 15")
        let waiting = MessageBox.merge(merged, server, pending: pending, limit: 500)
        precondition(waiting.map(\.hitID) == ["105:13", "101:03 15", nil] && !waiting[1].unread)

        // 先发删除再发已读；发的途中新加的留到下一步
        guard let first = pending.next else { fatalError("step") }
        precondition(first == PendingInbox.Step(delete: true, ids: ["103:03 15"], through: 0))
        pending.markDeleted("102:尾37")
        pending.finish(first)
        precondition(pending.next?.ids == ["102:尾37"])
        pending.deleteAll(through: 104)
        guard let clear = pending.next else { fatalError("step") }
        precondition(clear.through == 104 && clear.ids.isEmpty && pending.read.isEmpty && pending.delete.isEmpty)
        pending.deleteAll(through: 106)
        pending.finish(clear)
        precondition(pending.next?.through == 106)
        guard let last = pending.next else { fatalError("step") }
        pending.finish(last)
        precondition(pending.next == nil && pending == PendingInbox())
        for issue in 1...900 { pending.markRead("\(issue):13") }
        var sent = 0
        while let step = pending.next { precondition(step.ids.count <= PendingInbox.batch); sent += step.ids.count; pending.finish(step) }
        precondition(sent == 900)
        pending.deleteAll(through: 7)
        let stored = try JSONDecoder().decode(PendingInbox.self, from: JSONEncoder().encode(pending))
        precondition(stored == pending)
    }

    static func checkFavoriteScope() {
        let model = Model()
        let previousKey = model.condListKey
        model.starred = ["00 15 06"]
        precondition(previousKey != model.condListKey)
        model.condKind = 0
        model.condQuery = "abc"
        precondition(model.allConditions().isEmpty && model.conditionCount(CondFilter()) == 0)
        model.condQuery = "0001"
        precondition(model.allConditions().contains { $0.id == "0001" })
        precondition(model.conditionCount(CondFilter()) == model.allConditions().count)
        // 开着筛选时，搜索照样能找到
        model.append(Data([0, 9]))
        var filter = CondFilter()
        filter.curLo = 1000
        model.filter = filter
        precondition(model.allConditions().isEmpty)
        model.condSearching = true
        precondition(model.allConditions().contains { $0.id == "0001" })
    }

    /// 倍数和筛选和网页版一致：下面的数由网页版 core.js 在同一段 60000 期数据上算出
    static func checkWebNumbers() {
        var state: UInt64 = 28
        func digit() -> Int { state = state &* 6364136223846793005 &+ 1442695040888963407; return Int((state >> 33) % 10) }
        let model = Model()
        model.append(Data((0..<60_000).map { _ in UInt8(digit() + digit() + digit()) }))
        func filter(_ set: (inout CondFilter) -> Void) -> CondFilter { var f = CondFilter(); set(&f); return f }
        let filters = [filter { $0.curLo = 1.5; $0.curHi = 3 }, filter { $0.lastLo = 2 }, filter { $0.lastHi = 0.5 },
                       filter { $0.shareK = 1; $0.shareP = 65 },
                       filter { $0.curLo = 0.5; $0.lastHi = 2; $0.oddHi = 5000; $0.shareK = 2; $0.shareP = 80 },
                       filter { $0.shareP = 92 }, filter { $0.shareP = 92; $0.shareN = 50 }, filter { $0.shareP = 92; $0.shareN = 10 },
                       filter { $0.shareK = 1; $0.shareP = 65; $0.shareN = 100 }, filter { $0.shareK = 1; $0.shareP = 65; $0.shareN = 5 }]
        let top: [Int: [(String, Int, Double)]] = [
            1: [("6473", 5901, 6.108063), ("6410", 2191, 5.443478), ("6704", 5616, 5.307125), ("0289", 33906, 5.085951)],
            2: [("2430", 49139, 8.422288), ("3553", 31043, 7.857794), ("4941", 39887, 6.636220), ("1702", 38834, 6.631942)]]
        let counts = [1: [121, 82, 273, 304, 280, 385, 412, 321, 320, 308],
                      2: [919, 616, 1987, 2857, 594, 3582, 3582, 3365, 2857, 2464]]
        let few = [1: [0, 0, 0, 0, 0, 0, 206, 71, 218, 21], 2: [0, 0, 0, 0, 0, 0, 3582, 2268, 2857, 498]]
        for kind in 1...2 {
            model.condKind = kind
            for (found, web) in zip(model.allConditions(), top[kind]!) {
                precondition(found.id == web.0 && found.current == web.1 && abs(found.multiple - web.2) < 0.000001, web.0)
            }
            let tallies = filters.map { model.conditionTallyJob($0)() }
            precondition(tallies.map(\.count) == counts[kind]! && tallies.map(\.few) == few[kind]!)
            // 列表里的和面板上数的一样多
            for (f, count) in zip(filters, counts[kind]!) {
                model.filter = f
                precondition(model.allConditions().count == count && model.quickConditionTally(f)?.count == count)
            }
            model.filter = nil
        }
        // 尾数用同一份筛选，实际赔率那一项不算
        model.condTail = true
        precondition(model.tailConditions().prefix(4).map(\.id) == ["90", "96", "66", "67"])
        precondition(filters.map { model.conditionCount($0) } == [16, 15, 44, 22, 51, 46, 67, 43, 42, 40])
        for f in filters {
            model.filter = f
            precondition(model.tailConditions().count == model.conditionCount(f))
        }
        precondition(filter { $0.oddLo = 5000 }.forTails.isOn == false)
        let one = model.historySnapshot.tailStats(107), pair = model.historySnapshot.tailStats(37)
        precondition(one.odds == "10" && one.current == 1 && one.count == 5977 && one.maximum == 89 && one.gaps.suffix(3) == [19, 9, 1])
        precondition(pair.odds == "100" && pair.current == 1 && pair.count == 615 && pair.maximum == 723 && pair.gaps.suffix(3) == [107, 28, 1])
        precondition(tailKey(107) == "尾7" && parseTail(tailKey(107)) == nil && tailKey(37) == "尾37" && parseTail("尾37") == 37)
    }

    /// 「最近出现」和「最低占比」互相带动，发给账号的字段和网页版一样
    static func checkShareChoice() throws {
        precondition(CondFilter.usualShare(2.5) == 92 && CondFilter.usualShare(0.1) == 30 && CondFilter.usualShare(10) == 99)
        var f = CondFilter()
        var choice = ShareChoice(f)
        choice.pickTimes(200, in: &f)
        precondition(f.shareN == 200 && f.shareP == 92 && f.isOn)
        choice.pickTimes(nil, in: &f)           // 自动带上的占比跟着取消
        precondition(f.shareN == nil && f.shareP == nil && !f.isOn)
        choice.pickTimes(100, in: &f)
        choice.pickShare(80, in: &f)            // 自己改过的占比留着
        choice.pickTimes(nil, in: &f)
        precondition(f.shareP == 80 && f.shareN == nil)
        choice.pickTimes(50, in: &f)
        choice.pickShare(nil, in: &f)           // 不限：次数一起取消，再选回来时恢复
        precondition(f.shareN == nil && !f.isOn)
        choice.pickShare(70, in: &f)
        precondition(f.shareN == 50 && f.shareP == 70)
        func sent(_ f: CondFilter) throws -> [String: Any] {
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(RemoteFilter(f))) as? [String: Any] ?? [:]
        }
        let picked = try sent(f)
        precondition(picked["shareN"] as? Int == 50)
        f.shareN = nil
        let cleared = try sent(f)
        precondition(cleared["shareN"] is NSNull)       // 不发的话服务器会保留网页上选的次数
        let web = #"{"curLo":0,"curHi":null,"lastLo":0,"lastHi":null,"oddLo":100,"oddHi":null,"shareK":2.5,"shareP":92,"shareN":300}"#
        let local = try JSONDecoder().decode(RemoteFilter.self, from: Data(web.utf8)).local(tab: 1)
        precondition(local?.shareN == 300 && local?.shareP == 92 && local?.tab == 1)
        let old = web.replacingOccurrences(of: #","shareN":300"#, with: "")
        let without = try JSONDecoder().decode(RemoteFilter.self, from: Data(old.utf8)).local(tab: 0)
        precondition(without?.shareP == 92 && without?.shareN == nil)
    }

    static func checkHistory() throws {
        var history = HistoryIndex()
        history.append(Data([7, 1, 7, 1, 1, 7, 1]))
        let summary = history.summary([7])
        precondition(summary.current == 1 && summary.mean == 2.5 && summary.average == 3)
        precondition(history.stats([7]).maximum == 3 && history.summary([27]).current == 7)
        history.append(Data([7]))
        precondition(history.summary([7]).current == 0 && history.summary([7]).count == 4)
        precondition(history.previous([7]) == 2 && history.summary([1, 7]).count == 3)
        let draws = history.sums.reversed().enumerated().map { offset, value in
            Draw(issue: 8 - offset, minutes: offset, digits: [0, 0, Int(value)])
        }
        let update = Snapshot(after: 8, last: 8, sums: Data(), recent: draws, seconds: 5)
        try update.validate(previous: history)
        var swapped = draws
        swapped.swapAt(0, 1)
        let unordered = Snapshot(after: 8, last: 8, sums: Data(), recent: swapped, seconds: 5)
        for invalid in [unordered, Snapshot(after: 9, last: 9, sums: Data(), recent: [], seconds: 5),
                        Snapshot(after: 7, last: 7, sums: Data(), recent: [], seconds: 5)] {
            do {
                try invalid.validate(previous: history)
                fatalError("Invalid sequence accepted")
            } catch let error as URLError where error.code == .cannotParseResponse {}
        }
        try update.validate(previous: history)
    }

    static func checkInbox(_ root: URL, directory: URL, profile: LocalProfile) throws {
        let history = (0..<10000).map { Message(title: "fixture", detail: String($0)) }
        precondition(profile.save("inbox", LocalProfile.Inbox(issue: 10000, messages: history)))
        precondition(profile.save("cursor", 10002))
        precondition(profile.restoreInbox()?.issue == 10002)
        precondition(profile.writeInbox(history, issue: 10002))
        func pages() throws -> Set<String> {
            Set(try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0.hasPrefix("messages-") })
        }
        let first = try pages()
        precondition(first.count == 40)
        var updated = history
        updated.insert(Message(title: "next", detail: "10003"), at: 0)
        precondition(profile.writeInbox(updated, issue: 10003))
        let changed = try pages().subtracting(first)
        precondition(changed.count == 1)
        let fresh = LocalProfile(name: "fixture", root: root)
        let inbox = fresh.restoreInbox()
        precondition(inbox?.issue == 10003 && inbox?.messages.map(\.id) == updated.map(\.id))
        try Data([0]).write(to: directory.appendingPathComponent(changed.first!))
        let recovered = LocalProfile(name: "fixture", root: root)
        let fallback = recovered.restoreInbox()
        precondition(fallback?.issue == 10002 && fallback?.messages.map(\.id) == history.map(\.id))
        updated[500].unread = false
        updated.removeLast()
        precondition(recovered.writeInbox(updated, issue: 10003))
        let reopened = LocalProfile(name: "fixture", root: root)
        precondition(reopened.restoreInbox()?.messages.map(\.unread) == updated.map(\.unread))
        precondition(reopened.advanceInbox(to: 10004))
        precondition(!reopened.advanceInbox(to: 10003))
        let latest = LocalProfile(name: "fixture", root: root).restoreInbox()
        precondition(latest?.issue == 10004 && latest?.messages.map(\.id) == updated.map(\.id))
        for name in ["inbox-v3", "inbox-v3.bak"] {
            try Data([0]).write(to: directory.appendingPathComponent(name))
        }
        let damaged = LocalProfile(name: "fixture", root: root)
        _ = damaged.restoreInbox()
        precondition(!damaged.writeInbox([], issue: 10005))
    }


    /// 打印主要计算在 3,520,000 期真实规模数据上的耗时（不设门槛，只记录）
    static func benchmark(_ root: URL) async throws {
        var state: UInt64 = 28
        func digit() -> Int { state = state &* 6364136223846793005 &+ 1442695040888963407; return Int((state >> 33) % 10) }
        let total = 3_520_000
        let values = Data((0..<total).map { _ in UInt8(digit() + digit() + digit()) })
        let clock = ContinuousClock()
        func time<T>(_ label: String, _ work: () throws -> T) rethrows -> T {
            var result: T?
            let elapsed = try clock.measure { result = try work() }
            print(String(format: "BENCH %-28@ %8.1f ms", label as NSString, Double(elapsed.components.attoseconds) / 1e15 + Double(elapsed.components.seconds) * 1000))
            return result!
        }
        var index = HistoryIndex()
        time("build index (all)") { index.append(values) }
        let tails = time("tailSummaries") { index.tailSummaries() }
        // 逐期累加的尾数概况必须和整段重扫一致
        for k in 0..<100 {
            let full = index.tailStats(k)
            precondition(tails[k].count == full.count && tails[k].current == full.current && tails[k].average == full.average)
        }
        var small = HistoryIndex()
        small.append(Data([3, 7, 13, 17, 7, 27]))
        let few = small.tailSummaries()
        precondition(few[37].count == 2 && few[37].current == 2 && few[37].average == 2 && few[77].count == 2 && few[77].current == 0)
        precondition(few[0].count == 0 && few[0].current == 6 && HistoryIndex().tailSummaries()[0].current == 0)
        _ = time("tailStats 3->7") { index.tailStats(37) }
        _ = time("stats [13]") { index.stats([13]) }
        _ = time("stats [3 13]") { index.stats([3, 13]) }
        _ = time("misses") { index.misses() }
        let model = Model()
        model.append(values)
        model.condKind = 1
        _ = time("allConditions 二串 (cold)") { model.allConditions() }
        model.condKind = 2
        _ = time("allConditions 三串 (cold)") { model.allConditions() }
        var filter = CondFilter()
        filter.shareP = 50
        _ = time("conditionCount share50") { model.conditionCount(filter) }
        filter = CondFilter(); filter.curLo = 1.5
        _ = time("conditionCount cur>=1.5") { model.conditionCount(filter) }
        var copy = index
        time("append 1 draw (shared copy)") { copy.append(Data([13])) }
        let recent = (0..<100).map { offset -> Draw in
            let sum = Int(values[total - offset - 1])
            return Draw(issue: total - offset, minutes: offset, digits: [min(9, sum), min(9, max(0, sum - 9)), max(0, sum - 18)])
        }
        let folder = root.appending(path: "bench")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let feed = LiveFeed(origin: URL(string: "https://example.invalid")!, directory: folder) { _ in
            try JSONEncoder().encode(Snapshot(after: 0, last: total, sums: values, recent: recent, seconds: 60))
        }
        let start = clock.now
        _ = try await feed.refresh(verifyRecent: false)
        print("BENCH first download+index+save  \(clock.now - start)")
        let reopen = clock.now
        _ = await LiveFeed(origin: URL(string: "https://example.invalid")!, directory: folder).cached()
        print("BENCH cold start cache load      \(clock.now - reopen)")
    }

    static func main() async throws {
        let suite = "sim-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date(timeIntervalSince1970: 1800000000)
        precondition(PresentedHits(defaults: defaults).accept("hit-1-07", now: now))
        let reopened = PresentedHits(defaults: defaults)
        precondition(!reopened.accept("hit-1-07", now: now.addingTimeInterval(599)))
        precondition(reopened.accept("hit-1-07", now: now.addingTimeInterval(600)))
        precondition(reopened.accept("hit-1-08", now: now.addingTimeInterval(600)))
        let hits = PresentedHits()
        precondition(hits.accept("hit-3-001506"))
        precondition(!hits.accept("hit-3-001506"))
        precondition(hits.accept("hit-3-06") && hits.accept("hit-4-001506"))
        precondition(!hits.accept("hit-3-06"))
        precondition(hits.accept("hit-5-06") && hits.accept("hit-2-07"))
        precondition(hits.accept("system") && hits.accept("system"))
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let sample = UUID().uuidString
        guard let fresh = LocalPassword.record(sample) else { fatalError("new local account") }
        precondition(LocalPassword.record(sample, existing: fresh) == fresh)
        precondition(LocalPassword.record(sample + "x", existing: fresh) == nil)
        precondition(LocalPassword.record(sample, existing: "v2:invalid") == nil)
        let legacy = SHA256.hash(data: Data(sample.utf8)).map { String(format: "%02x", $0) }.joined()
        guard let upgraded = LocalPassword.record(sample, existing: legacy) else { fatalError() }
        precondition(upgraded.hasPrefix("v2:") && LocalPassword.record(sample, existing: upgraded) == upgraded)
        precondition(LocalPassword.record(sample + "x", existing: upgraded) == nil)
        let profile = LocalProfile(name: "fixture", root: root)
        precondition(profile.save("stars", ["07"]))
        precondition(profile.save("stars", ["08"]))
        let profiles = root.appendingPathComponent("ProfilesV2")
        let folders = try FileManager.default.contentsOfDirectory(at: profiles, includingPropertiesForKeys: nil)
        precondition(folders.count == 1)
        try checkInbox(root, directory: folders[0], profile: profile)
        try checkHistory()
        checkConditions()
        checkOdds()
        checkFavoriteScope()
        checkWebNumbers()
        try checkShareChoice()
        checkReel()
        try await checkTimes()
        try checkMessages()
        try await checkMessageRequests()
        try await checkBundled(root)
        try Data([0]).write(to: folders[0].appendingPathComponent("stars"))
        precondition(profile.read("stars", fallback: [String]()) == ["07"])
        precondition(LocalProfile(name: "second", root: root).read("stars", fallback: [String]()).isEmpty)
        let file = root.appendingPathComponent("file")
        try Data([1]).write(to: file)
        precondition(!LocalProfile(name: "blocked", root: file).save("stars", ["08"]))
        precondition(!LocalProfile(name: "blocked", root: file).writeInbox([], issue: 1))
        let feed = LiveFeed(origin: URL(string: "https://example.invalid")!)
        try await feed.checkBatch(file)
        try await LiveFeed.checkRecovery(root)
        await feed.checkCatalog()
        let total = 3_518_707
        let full = LiveFeed(origin: URL(string: "https://example.invalid")!, directory: root) { request in
            precondition(request.url?.query == "after=0")
            let values = Data((0..<total).map { UInt8($0 % 28) })
            let recent = (0..<100).map { offset -> Draw in
                let sum = Int(values[total - offset - 1])
                return Draw(issue: total - offset, minutes: offset, digits: [min(9, sum), min(9, max(0, sum - 9)), max(0, sum - 18)])
            }
            return try JSONEncoder().encode(Snapshot(after: 0, last: total, sums: values, recent: recent, seconds: 60))
        }
        let initial = try await full.refresh(verifyRecent: false)
        precondition(initial.index.sums.count == total && initial.index.summary([0, 1, 2]).count == (total + 25) / 28)
        precondition(initial.index.summary([27, 0]).count == (total - 1) / 28 && initial.index.summary([27]).current == total % 28)
        let fromDisk = await LiveFeed(origin: URL(string: "https://example.invalid")!, directory: root).cached()
        precondition(fromDisk?.index.sums == initial.index.sums && fromDisk?.recent == initial.recent)
        try await benchmark(root)
        print("Native candidate checks passed")
    }
}
