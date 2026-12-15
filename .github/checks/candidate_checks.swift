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
    }
}

@main struct CandidateChecks {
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
        try Data([0]).write(to: folders[0].appendingPathComponent("stars"))
        precondition(profile.read("stars", fallback: [String]()) == ["07"])
        precondition(LocalProfile(name: "second", root: root).read("stars", fallback: [String]()).isEmpty)
        let file = root.appendingPathComponent("file")
        try Data([1]).write(to: file)
        precondition(!LocalProfile(name: "blocked", root: file).save("stars", ["08"]))
        precondition(!LocalProfile(name: "blocked", root: file).writeInbox([], issue: 1))
        let feed = LiveFeed(origin: URL(string: "https://example.invalid")!)
        try await feed.checkBatch(file)
        var index = HistoryIndex()
        for _ in 0..<125 { index.append(Data((0..<28000).map { UInt8($0 % 28) })) }
        precondition(index.sums.count == 3500000 && index.summary([0, 1, 2]).count == 125000)
        precondition(index.summary([27, 0]).count == 124999 && index.summary([27]).current == 0)
        print("Native candidate checks passed")
    }
}
