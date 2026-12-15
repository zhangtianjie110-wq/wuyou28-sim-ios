import Foundation
import CryptoKit

final class LocalProfile {
    struct Favorites: Codable {
        let keys: [String]
        let starts: [String: Int]
    }

    struct Inbox: Codable {
        let issue: Int
        let messages: [Message]
    }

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
        save("inbox", Inbox(issue: issue, messages: messages), onlyIfMissing: onlyIfMissing)
    }

    func restoreInbox() -> Inbox? {
        guard let inbox = read("inbox", fallback: Inbox?.none) else { return nil }
        return Inbox(issue: max(inbox.issue, read("cursor", fallback: 0)), messages: inbox.messages)
    }
}
