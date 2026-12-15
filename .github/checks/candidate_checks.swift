extension LiveFeed {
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
    }
}

@main struct CandidateChecks {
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
        precondition(LocalProfile(name: "other", root: root).restoreSimulation(legacy: .init()).tasks.isEmpty)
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
        let hits = PresentedHits()
        precondition(hits.accept("hit-3-001506"))
        precondition(!hits.accept("hit-3-001506"))
        precondition(hits.accept("hit-3-06") && hits.accept("hit-4-001506"))
        precondition(!hits.accept("hit-3-06"))
        precondition(hits.accept("hit-5-06") && hits.accept("hit-2-07"))
        precondition(hits.accept("system") && hits.accept("system"))
        let root = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let sample = UUID().uuidString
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
        var index = HistoryIndex()
        for _ in 0..<125 { index.append(Data((0..<28000).map { UInt8($0 % 28) })) }
        precondition(index.sums.count == 3500000 && index.summary([0, 1, 2]).count == 125000)
        precondition(index.summary([27, 0]).count == 124999 && index.summary([27]).current == 0)
        print("Native candidate checks passed")
    }
}
