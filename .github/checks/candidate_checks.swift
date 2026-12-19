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
            let within = gaps.filter { Double($0) <= mean }.count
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
        let utc = TimeZone(secondsFromGMT: 0)!
        precondition(Model.dayKey(midnight, timeZone: utc) == "2026-01-01")
        precondition(Model.dayKey(midnight.addingTimeInterval(-1), timeZone: utc) == "2025-12-31")
        precondition(Model.dayKey(midnight, timeZone: TimeZone(secondsFromGMT: -3600)!) == "2025-12-31")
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
        precondition(model.allConditions().first?.nums == [0, 9])
        model.condDir = 1
        precondition(model.allConditions().last?.nums == [0, 9])
        var filter = CondFilter()
        filter.curLo = 1
        filter.curHi = 1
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
    }
    static func checkOdds() {
        precondition(oddsText([0]) == "1000" && oddsText([3]) == "100" && oddsText([13]) == "13.3")
        precondition(oddsText([4]) == "66.6" && oddsText([6]) == "35.7" && oddsText([9, 21]) == "649.3")
        precondition(oddsText([3, 13]) == "1333.3" && oddsOf([13]) == Decimal(string: "13.3"))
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
    static func checkFavoriteScope() {
        let model = Model()
        let saved = ["00", "27", "00 09", "10 15 06", "00 15 06"]
        model.starred = saved
        model.condKind = 3
        let visible = model.allConditions().map { joinKey($0.nums) }
        precondition(visible.sorted() == saved.dropLast().sorted())
        precondition(model.starred == saved)
        for invalid in [[], [-1], [28], [0, 15, 6], [0, 9, 0, 9]] as [[Int]] {
            precondition(!ConditionCatalog.includes(invalid))
        }
        model.condFirst = 27
        precondition(model.allConditions().map(\.nums) == [[27]])
        model.condQuery = "0001"
        precondition(model.allConditions().map(\.nums) == [[0, 9]])
        model.condQuery = "101506"
        precondition(model.allConditions().map(\.nums) == [[10, 15, 6]])
        model.condFirst = nil
        model.condQuery = ""
        let previousKey = model.condListKey
        model.starred = ["00 15 06"]
        precondition(previousKey != model.condListKey && !model.hasCatalogFavorites)
        precondition(model.allConditions().isEmpty)
        model.condKind = 0
        model.condQuery = "abc"
        precondition(model.allConditions().isEmpty && model.conditionCount(CondFilter()) == 0)
        model.condQuery = "0001"
        precondition(model.allConditions().contains { $0.id == "0001" })
        precondition(model.conditionCount(CondFilter()) == model.allConditions().count)
    }
    static func checkPoints() throws {
        guard let stake = customPoints("1.005") else { fatalError("Invalid decimal input") }
        precondition(money(stake) == "+1.01" && money(-stake) == "−1.01")
        precondition(money(stake, sign: false) == "1.01" && money(stake / 1000) == "0")
        precondition(customPoints("0.5") == 0.5 && customPoints("10000") == 10000)
        for invalid in ["", "0.4999", "10000.001", "1.0.5", "1x", "NaN", "-1"] {
            precondition(customPoints(invalid) == nil)
        }
        var total = Decimal.zero
        for count in 1...1000 {
            total += stake
            let cents = (1005 * count + 5) / 10
            let expected = Decimal(cents) / 100
            precondition(money(total) == money(expected) && money(-total) == money(-expected))
        }
        precondition(total == 1005)
        let legacy = Data(#"{"tasks":[{"id":1,"nums":[7],"done":1,"total":2,"stake":1.005,"profit":-1.005,"running":true}],"ledger":{"2026-12-15":-1.005}}"#.utf8)
        let restored = try JSONDecoder().decode(LocalProfile.Simulation.self, from: legacy)
        let roundTrip = try JSONDecoder().decode(LocalProfile.Simulation.self, from: JSONEncoder().encode(restored))
        precondition(roundTrip.tasks.first?.stake == stake && roundTrip.tasks.first?.profit == -stake)
        precondition(roundTrip.ledger["2026-12-15"] == -stake)
    }

    static func checkSimulation(_ root: URL, directory: URL, profile: LocalProfile) throws {
        let day = "2026-12-15"
        let task = SimTask(id: 1, nums: [7], done: 1, total: 3, stake: 0.5, profit: -0.5)
        let legacy = LocalProfile.Simulation(tasks: [task], ledger: [day: -0.5])
        precondition(profile.save("tasks", legacy.tasks))
        precondition(profile.save("ledger", legacy.ledger))
        var next = profile.restoreSimulation(legacy: .init())
        precondition(next.tasks.first?.done == 1 && next.ledger[day] == -0.5)
        precondition(profile.saveSimulation(next))
        next.tasks[0].done += 1
        next.tasks[0].profit -= 0.5
        next.ledger[day] = -1
        precondition(profile.saveSimulation(next))
        func reopen() -> LocalProfile.Simulation {
            LocalProfile(name: "fixture", root: root).restoreSimulation(legacy: .init())
        }
        let current = reopen()
        precondition(current.tasks.first?.done == 2 && current.ledger[day] == -1)
        let other = LocalProfile(name: "other", root: root)
        let empty = other.restoreSimulation(legacy: .init())
        precondition(empty.tasks.isEmpty && empty.ledger.isEmpty && other.restoreInbox() == nil)
        precondition(other.saveSimulation(.init(ledger: [day: 123.45])))
        let isolated = LocalProfile(name: "other", root: root).restoreSimulation(legacy: .init())
        precondition(isolated.ledger[day] == 123.45 && reopen().ledger[day] == -1)
        let primary = directory.appendingPathComponent("simulationV1")
        try Data([0]).write(to: primary)
        let previous = reopen()
        precondition(previous.tasks.first?.done == 1 && previous.ledger[day] == -0.5)
        try Data([0]).write(to: primary.appendingPathExtension("bak"))
        let blocked = LocalProfile(name: "fixture", root: root)
        precondition(blocked.restoreSimulation(legacy: legacy).tasks.isEmpty)
        precondition(!blocked.saveSimulation(next))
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
        try checkSimulation(root, directory: folders[0], profile: profile)
        try checkHistory()
        try checkPoints()
        checkConditions()
        checkOdds()
        checkFavoriteScope()
        try Data([0]).write(to: folders[0].appendingPathComponent("stars"))
        precondition(profile.read("stars", fallback: [String]()) == ["07"])
        precondition(LocalProfile(name: "second", root: root).read("stars", fallback: [String]()).isEmpty)
        let file = root.appendingPathComponent("file")
        try Data([1]).write(to: file)
        precondition(!LocalProfile(name: "blocked", root: file).save("stars", ["08"]))
        precondition(!LocalProfile(name: "blocked", root: file).writeInbox([], issue: 1))
        precondition(!LocalProfile(name: "blocked", root: file).saveSimulation(.init()))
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
        print("Native candidate checks passed")
    }
}
