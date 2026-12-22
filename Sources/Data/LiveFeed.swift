import Foundation
import CryptoKit
import OSLog

private struct Snapshot: Codable {
    struct Audit: Codable {
        let start: Int
        let end: Int
        let digest: Data
    }
    var audit: Audit? = nil
    let after: Int
    let last: Int
    let sums: Data
    let recent: [Draw]
    let seconds: Int
    var maintenanceUntil: String? = nil

    func validate(previous: HistoryIndex) throws {
        guard after == previous.sums.count, last > 0, last <= 20_000_000, last >= after,
              last - after == sums.count, sums.allSatisfy({ $0 < 28 }),
              (recent.count == min(100, last) || (after == last && recent.isEmpty)),
              (0...3660).contains(seconds) else { throw URLError(.cannotParseResponse) }
        for (offset, draw) in recent.enumerated() {
            guard draw.issue == last - offset, (0..<1440).contains(draw.minutes),
                  draw.digits.count == 3, draw.digits.allSatisfy({ (0...9).contains($0) })
            else { throw URLError(.cannotParseResponse) }
            let index = draw.issue - 1
            let sum = index < after ? previous.sums[index] : sums[index - after]
            guard draw.sum == Int(sum) else { throw URLError(.cannotParseResponse) }
        }
    }
}

struct FeedUpdate {
    let index: HistoryIndex
    let recent: [Draw]
    let deadline: Date
    var maintenanceUntil: String? = nil
}

actor LiveFeed {
    private let log = Logger(subsystem: "com.wuyou28.sim", category: "sync")
    private let origin: URL
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForResource = 200
        return URLSession(configuration: configuration)
    }()
    private var index = HistoryIndex()
    private var checkpoint = 0
    private var refreshGeneration = 0
    private var recentDraws: [Draw] = []
    private let cache: URL
    private let deltaCache: URL
    private let bundled: URL?
    private let transport: (@Sendable (URLRequest) async throws -> Data)?

    /// bundled：安装包里带的开奖历史（.github/scripts/pack_history.py 生成），手机里还没有缓存时先用它，只补后面的几期
    init(origin: URL, directory: URL = .cachesDirectory, bundled: URL? = nil,
         transport: (@Sendable (URLRequest) async throws -> Data)? = nil) {
        self.origin = origin
        cache = directory.appending(path: "sim-history-v1.json")
        deltaCache = directory.appending(path: "sim-history-v1.delta")
        self.bundled = bundled
        self.transport = transport
    }

    private func request(_ path: String) async throws -> Data {
        guard origin.scheme == "https", let url = URL(string: path, relativeTo: origin) else { throw URLError(.badURL) }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 25)
        if let transport { return try await transport(request) }
        let (data, response) = try await session.data(for: request)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }

    static let timesLimit = 500              // 服务器一次最多查 500 期
    private struct Times: Decodable {
        struct Item: Decodable { let issue: Int; let time: String }
        let items: [Item]
    }

    /// 期号 → 开奖时间。服务器给的是北京时间「2026-12-22 18:56:30」，只留「12-22 18:56」（和网页版一样）
    func times(_ issues: [Int]) async throws -> [Int: String] {
        let data = try await request("/api/public/draw-times?issues=" + issues.map(String.init).joined(separator: ","))
        var result: [Int: String] = [:]
        for item in try JSONDecoder().decode(Times.self, from: data).items where item.time.count >= 16 {
            result[item.issue] = String(item.time.prefix(16).suffix(11))
        }
        return result
    }

    private func readPart(_ url: URL) -> Snapshot? {
        guard let bytes = try? Data(contentsOf: url), bytes.count > 32,
              Data(SHA256.hash(data: bytes.dropLast(32))) == bytes.suffix(32),
              let snapshot = try? JSONDecoder().decode(Snapshot.self, from: bytes.dropLast(32)),
              !snapshot.recent.isEmpty, !snapshot.sums.isEmpty,
              (try? snapshot.validate(previous: index)) != nil else { return nil }
        index.append(snapshot.sums)
        return snapshot
    }

    /// 包里的历史对不对，refresh 会拿最近 100 期和一段校验值跟服务器核对，不对就重新下载全部
    private func unpack() {
        guard let bundled, let packed = try? Data(contentsOf: bundled),
              let sums = try? (packed as NSData).decompressed(using: .zlib) as Data,
              !sums.isEmpty, sums.allSatisfy({ $0 < 28 }) else { return }
        index.append(sums)
    }

    func cached() -> FeedUpdate? {
        if !recentDraws.isEmpty {
            return FeedUpdate(index: index, recent: recentDraws, deadline: .distantPast)
        }
        if !index.sums.isEmpty { return nil }       // 已经放好包里的历史，在等补完新的
        checkpoint = 0
        guard let snapshot = readPart(cache) else {
            unpack()
            return nil          // 包里的没有最近开奖，先不显示，等补完新的
        }
        checkpoint = snapshot.last
        let latest = readPart(deltaCache) ?? snapshot
        recentDraws = latest.recent
        return FeedUpdate(index: index, recent: latest.recent, deadline: .distantPast)
    }

    func matches(after cursor: Int, through end: Int, favorites: [String], starts: [String: Int]) -> [(Int, [Int])] {
        guard cursor > 0, cursor < end, end <= index.sums.count, !favorites.isEmpty else { return [] }
        let offsets = [0, 0, 28, 812]
        var keys: [Int: (numbers: [Int], start: Int)] = [:]
        for favorite in favorites {
            let numbers = parseKey(favorite)
            guard (1...3).contains(numbers.count), numbers.allSatisfy({ (0...27).contains($0) }) else { continue }
            keys[offsets[numbers.count] + numbers.reduce(0) { $0 * 28 + $1 }] = (numbers, starts[favorite] ?? 0)
        }
        var result: [(Int, [Int])] = []
        for issue in stride(from: end, to: cursor, by: -1) {
            var code = 0
            var place = 1
            for width in 1...min(3, issue) {
                code += Int(index.sums[issue - width]) * place
                if let match = keys[offsets[width] + code], issue > match.start { result.append((issue, match.numbers)) }
                place *= 28
            }
        }
        return result
    }

    /// 收藏的尾数条件（a × 10 + b → 收藏时的期数）在 cursor 之后、end 之前开出的期
    func tailMatches(after cursor: Int, through end: Int, tails: [Int: Int]) -> [(Int, Int)] {
        guard cursor > 0, cursor < end, end <= index.sums.count, !tails.isEmpty else { return [] }
        var result: [(Int, Int)] = []
        for issue in stride(from: end, to: max(cursor, 1), by: -1) {
            let tail = Int(index.sums[issue - 2]) % 10 * 10 + Int(index.sums[issue - 1]) % 10
            if let start = tails[tail], issue > start { result.append((issue, tail)) }
        }
        return result
    }

    func refresh(verifyRecent: Bool) async throws -> FeedUpdate {
        refreshGeneration += 1
        let generation = refreshGeneration
        let started = Date()
        let cursorKey = "simHistoryAuditOffsetV1"
        let saved = UserDefaults.standard.integer(forKey: cursorKey)
        let offset = index.sums.indices.contains(saved) ? saved : 0
        // 用包里的历史时一定要最近开奖
        let check = (verifyRecent || recentDraws.isEmpty) && !index.sums.isEmpty ? "&verify_recent=true&audit=\(offset)" : ""
        let data = try await request("/api/public/draw-history?after=\(index.sums.count)\(check)")
        guard generation == refreshGeneration else { throw CancellationError() }
        let received = Date()
        let snapshot: Snapshot
        do {
            snapshot = try JSONDecoder().decode(Snapshot.self, from: data)
            try snapshot.validate(previous: index)
            if let audit = snapshot.audit {
                guard audit.start == offset, audit.end == min(offset + 65536, snapshot.after), audit.end > offset,
                      Data(SHA256.hash(data: Data(index.sums[offset..<audit.end]))) == audit.digest
                else { throw URLError(.cannotParseResponse) }
                UserDefaults.standard.set(audit.end == snapshot.after ? 0 : audit.end, forKey: cursorKey)
            }
        } catch {
            guard !index.sums.isEmpty else { throw error }
            try Task.checkCancellation()
            let retryStarted = Date()
            let full = try await request("/api/public/draw-history?after=0")
            guard generation == refreshGeneration else { throw CancellationError() }
            let retryReceived = Date()
            let replacement = try JSONDecoder().decode(Snapshot.self, from: full)
            var rebuilt = HistoryIndex()
            try replacement.validate(previous: rebuilt)
            guard replacement.last >= index.sums.count else { throw error }
            rebuilt.append(replacement.sums)
            try Task.checkCancellation()
            index = rebuilt
            recentDraws = replacement.recent
            checkpoint = 0
            persist(replacement)
            return update(replacement, recent: recentDraws, started: retryStarted, received: retryReceived)
        }
        try Task.checkCancellation()
        let changed = !snapshot.sums.isEmpty || (!snapshot.recent.isEmpty && snapshot.recent != recentDraws)
        if changed {
            if !snapshot.sums.isEmpty { index.append(snapshot.sums) }
            recentDraws = snapshot.recent
            persist(snapshot)
        }
        return update(snapshot, recent: changed ? snapshot.recent : [], started: started, received: received)
    }

    private func update(_ snapshot: Snapshot, recent: [Draw], started: Date, received: Date) -> FeedUpdate {
        let elapsed = received.timeIntervalSince(started)
        let compensation = (0...120).contains(elapsed) ? elapsed / 2 : 0
        let deadline = received.addingTimeInterval(Double(snapshot.seconds) - compensation)
        return FeedUpdate(index: index, recent: recent, deadline: deadline,
                          maintenanceUntil: snapshot.maintenanceUntil)
    }

    private func persist(_ snapshot: Snapshot) {
        let full = checkpoint == 0 || snapshot.last == checkpoint || snapshot.last - checkpoint >= 64
        let start = full ? 0 : checkpoint
        let part = Snapshot(after: start, last: snapshot.last, sums: Data(index.sums[start...]), recent: snapshot.recent, seconds: 0)
        guard var bytes = try? JSONEncoder().encode(part) else { return }
        let digest = SHA256.hash(data: bytes)
        bytes.append(contentsOf: digest)
        do {
            try bytes.write(to: full ? cache : deltaCache, options: [.atomic, .completeFileProtection])
            if full { checkpoint = snapshot.last }
        } catch { log.error("History cache write failed: \((error as NSError).code)") }
    }
}
