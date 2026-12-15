import Foundation

final class PresentedHits {
    private let lock = NSLock()
    private let defaults: UserDefaults?
    private static let key = "simPresentedHitsV1"
    private var recent: [String: Date]

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults
        recent = defaults?.dictionary(forKey: Self.key) as? [String: Date] ?? [:]
    }

    func accept(_ id: String, now: Date = Date()) -> Bool {
        guard id.hasPrefix("hit-") else { return true }
        lock.lock()
        defer { lock.unlock() }
        let expiry = now.addingTimeInterval(600)
        recent = recent.filter { $0.value > now && $0.value <= expiry }
        guard recent[id] == nil else { return false }
        recent[id] = expiry
        defaults?.set(recent, forKey: Self.key)
        return true
    }
}
