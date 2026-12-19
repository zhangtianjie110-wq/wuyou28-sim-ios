import Foundation
import CryptoKit

final class LocalProfile {
    struct Favorites: Codable {
        let keys: [String]
        let starts: [String: Int]
    }

    struct Simulation: Codable {
        var tasks: [SimTask] = []
        var ledger: [String: Decimal] = [:]
    }

    private var simulationUnavailable = false

    func restoreSimulation(legacy: @autoclosure () -> Simulation) -> Simulation {
        func exists(_ key: String) -> Bool {
            let url = directory.appendingPathComponent(key)
            return files.fileExists(atPath: url.path) || files.fileExists(atPath: url.appendingPathExtension("bak").path)
        }
        if let saved = read("simulationV1", fallback: Simulation?.none) { return saved }
        let tasks = read("tasks", fallback: [SimTask]?.none)
        let ledger = read("ledger", fallback: [String: Decimal]?.none)
        simulationUnavailable = exists("simulationV1") || (tasks == nil && exists("tasks")) || (ledger == nil && exists("ledger"))
        guard !simulationUnavailable else { return Simulation() }
        let fallback = legacy()
        return Simulation(tasks: tasks ?? fallback.tasks, ledger: ledger ?? fallback.ledger)
    }

    /// 本地模拟数据损坏、拒绝覆盖时为 false
    var simulationWritable: Bool { !simulationUnavailable }

    func saveSimulation(_ value: Simulation) -> Bool {
        !simulationUnavailable && save("simulationV1", value)
    }

    struct Inbox: Codable {
        let issue: Int
        let messages: [Message]
    }

    private struct Manifest: Codable {
        let issue: Int
        let pages: [UUID]
    }

    private var committed: Manifest?
    private var savedMessages: [Message] = []
    private var inboxUnavailable = false

    private let directory: URL
    private let files = FileManager.default

    init(name: String, root: URL = .applicationSupportDirectory) {
        let normalized = name.precomposedStringWithCanonicalMapping
        let key = SHA256.hash(data: Data(normalized.utf8)).map { String(format: "%02x", $0) }.joined()
        directory = root.appendingPathComponent("ProfilesV2").appendingPathComponent(key)
    }

    private func payload(_ url: URL) -> Data? {
        guard let bytes = try? Data(contentsOf: url), bytes.count >= SHA256.Digest.byteCount else { return nil }
        let value = bytes.dropFirst(SHA256.Digest.byteCount)
        guard bytes.prefix(SHA256.Digest.byteCount).elementsEqual(SHA256.hash(data: value)) else { return nil }
        return Data(value)
    }

    func read<Value: Decodable>(_ key: String, fallback: Value) -> Value {
        let url = directory.appendingPathComponent(key)
        for candidate in [url, url.appendingPathExtension("bak")] {
            if let data = payload(candidate), let value = try? JSONDecoder().decode(Value.self, from: data) {
                return value
            }
        }
        return fallback
    }

    @discardableResult
    func save<Value: Codable>(_ key: String, _ value: Value, onlyIfMissing: Bool = false) -> Bool {
        let url = directory.appendingPathComponent(key)
        let backup = url.appendingPathExtension("bak")
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            let previous = payload(url)
            if onlyIfMissing && (files.fileExists(atPath: url.path) || files.fileExists(atPath: backup.path)) {
                return previous != nil || payload(backup) != nil
            }
            let data = try JSONEncoder().encode(value)
            if previous == data { return true }
            if let previous, (try? JSONDecoder().decode(Value.self, from: previous)) != nil {
                try Data(contentsOf: url).write(to: backup, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            }
            try (Data(SHA256.hash(data: data)) + data).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            return true
        } catch {
            NSLog("Local profile write failed: %@", key)
            return false
        }
    }

    var migrated: Bool { read("migrated", fallback: false) }

    @discardableResult
    func writeInbox(_ messages: [Message], issue: Int, onlyIfMissing: Bool = false) -> Bool {
        commitInbox(messages, issue: issue, onlyIfMissing: onlyIfMissing, reusePages: false)
    }

    func advanceInbox(to issue: Int) -> Bool {
        guard committed != nil else { return false }
        return commitInbox(savedMessages, issue: issue, onlyIfMissing: false, reusePages: true)
    }

    private func commitInbox(_ messages: [Message], issue: Int, onlyIfMissing: Bool, reusePages: Bool) -> Bool {
        guard !inboxUnavailable, issue >= 0 else { return false }
        if onlyIfMissing && committed != nil { return true }
        if let committed, issue < committed.issue { return false }
        let current = directory.appendingPathComponent("inbox-v3")
        let backup = current.appendingPathExtension("bak")
        let previousBackup = payload(backup).flatMap { try? JSONDecoder().decode(Manifest.self, from: $0) }
        var pages: [UUID] = reusePages ? (committed?.pages ?? []) : []
        var created: [URL] = []
        do {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            let options: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
            for offset in stride(from: 0, to: reusePages ? 0 : messages.count, by: 256) {
                let end = messages.count - offset
                let page = messages[max(0, end - 256)..<end]
                let oldEnd = savedMessages.count - offset
                if let committed, oldEnd > 0, pages.count < committed.pages.count,
                   page.elementsEqual(savedMessages[max(0, oldEnd - 256)..<oldEnd]) {
                    pages.append(committed.pages[pages.count])
                    continue
                }
                let id = UUID()
                let url = pageURL(id)
                let bytes = try JSONEncoder().encode(Array(page))
                try (Data(SHA256.hash(data: bytes)) + bytes).write(to: url, options: options)
                created.append(url)
                pages.append(id)
            }
            let next = Manifest(issue: issue, pages: pages)
            func write(_ manifest: Manifest, to url: URL) throws {
                let bytes = try JSONEncoder().encode(manifest)
                try (Data(SHA256.hash(data: bytes)) + bytes).write(to: url, options: options)
            }
            if let committed { try write(committed, to: backup) }
            try write(next, to: current)
            let live = Set(pages + (committed?.pages ?? []))
            savedMessages = messages
            committed = next
            for id in previousBackup?.pages ?? [] where !live.contains(id) {
                try? files.removeItem(at: pageURL(id))
            }
            return true
        } catch {
            for url in created { try? files.removeItem(at: url) }
            NSLog("Inbox commit failed (%ld)", (error as NSError).code)
            return false
        }
    }

    private func pageURL(_ id: UUID) -> URL {
        directory.appendingPathComponent("messages-" + id.uuidString)
    }

    func restoreInbox() -> Inbox? {
        let current = directory.appendingPathComponent("inbox-v3")
        let candidates = [current, current.appendingPathExtension("bak")]
        for candidate in candidates {
            guard let bytes = payload(candidate),
                  let manifest = try? JSONDecoder().decode(Manifest.self, from: bytes), manifest.issue >= 0 else { continue }
            var messages: [Message] = []
            var valid = true
            for id in manifest.pages.reversed() {
                guard let bytes = payload(pageURL(id)),
                      let page = try? JSONDecoder().decode([Message].self, from: bytes),
                      (1...256).contains(page.count) else { valid = false; break }
                messages.append(contentsOf: page)
            }
            guard valid else { continue }
            committed = manifest
            savedMessages = messages
            inboxUnavailable = false
            return Inbox(issue: manifest.issue, messages: messages)
        }
        inboxUnavailable = candidates.contains { files.fileExists(atPath: $0.path) }
        guard let inbox = read("inbox", fallback: Inbox?.none) else {
            if ["inbox", "inbox.bak"].contains(where: { files.fileExists(atPath: directory.appendingPathComponent($0).path) }) {
                inboxUnavailable = true
            }
            return nil
        }
        return Inbox(issue: max(inbox.issue, read("cursor", fallback: 0)), messages: inbox.messages)
    }
}
