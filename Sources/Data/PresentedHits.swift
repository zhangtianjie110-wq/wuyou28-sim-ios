import Foundation

final class PresentedHits {
    private let lock = NSLock()
    private var recent: [String: ContinuousClock.Instant] = [:]

    func accept(_ id: String) -> Bool {
        guard id.hasPrefix("hit-") else { return true }
        lock.lock()
        defer { lock.unlock() }
        let now = ContinuousClock.now
        recent = recent.filter { $0.value > now }
        guard recent[id] == nil else { return false }
        recent[id] = now.advanced(by: .seconds(600))
        return true
    }
}
