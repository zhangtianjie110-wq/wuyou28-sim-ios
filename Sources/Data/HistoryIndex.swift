import Foundation

struct HistoryIndex {
    private struct Hits {
        var first = 0
        var last = 0
        var count = 0
        var maximum = 0
        var intervals: [UInt32] = []

        mutating func record(_ issue: Int) {
            if count == 0 { first = issue }
            else {
                maximum = max(maximum, issue - last)
                intervals.append(UInt32(issue - last))
            }
            last = issue
            count += 1
        }

        var mean: Double { count > 1 ? Double(last - first) / Double(count - 1) : 0 }
        var average: Int { max(1, Int(mean.rounded())) }
    }

    private var buckets = Array(repeating: Hits(), count: 28 + 784 + 21952)
    /// 100 个尾数条件（上一期尾 a、这一期尾 b，下标 a × 10 + b），随开奖逐期累加，不用每次把全部历史重扫一遍
    private var tails = Array(repeating: Hits(), count: 100)
    private(set) var sums = [UInt8]()

    mutating func append(_ values: Data) {
        sums.reserveCapacity(sums.count + values.count)
        for value in values {
            let number = Int(value)
            let issue = sums.count + 1
            buckets[number].record(issue)
            if let previous = sums.last {
                tails[Int(previous) % 10 * 10 + number % 10].record(issue)
                let pair = Int(previous) * 28 + number
                buckets[28 + pair].record(issue)
                if issue >= 3 {
                    let triple = Int(sums[issue - 3]) * 784 + pair
                    buckets[812 + triple].record(issue)
                }
            }
            sums.append(value)
        }
    }

    private func hits(_ nums: [Int]) -> Hits {
        let offset = [0, 0, 28, 812][nums.count]
        return buckets[offset + nums.reduce(0) { $0 * 28 + $1 }]
    }

    func summary(_ nums: [Int]) -> Summary {
        let entry = hits(nums)
        return Summary(current: sums.count - entry.last, average: entry.average,
                       count: entry.count, odds: oddsText(nums), mean: entry.mean)
    }

    func previous(_ nums: [Int]) -> Int? { hits(nums).intervals.last.map { Int($0) } }
    func tailPrevious(_ tail: Int) -> Int? { tails[tail].intervals.last.map { Int($0) } }

    /// 出现占比：最近 times 次出现里（nil = 全部），间隔不超过 multiple × 赔率的比例（%），和网页版一样；不够 times 次的按实际次数算
    func share(_ nums: [Int], within multiple: Double, recent times: Int? = nil) -> Double? {
        share(hits(nums), limit: multiple * oddsValue(nums), recent: times)
    }

    func tailShare(_ tail: Int, within multiple: Double, recent times: Int? = nil) -> Double? {
        share(tails[tail], limit: multiple * tailOdds(tail), recent: times)
    }

    private func share(_ entry: Hits, limit: Double, recent times: Int?) -> Double? {
        let used = entry.intervals.suffix(times ?? .max)
        guard !used.isEmpty else { return nil }
        let matched = used.reduce(into: 0) { count, interval in
            if Double(interval) <= limit { count += 1 }
        }
        return 100 * Double(matched) / Double(used.count)
    }

    func stats(_ nums: [Int]) -> Stats { stats(hits(nums), odds: oddsText(nums)) }

    private func stats(_ entry: Hits, odds: String) -> Stats {
        let current = sums.count - entry.last
        var gaps = entry.intervals.map { Int($0) }
        gaps.append(current)
        return Stats(current: current, average: entry.average, count: entry.count, odds: odds,
                     maximum: entry.maximum, gaps: gaps)
    }

    /// 第 issue 期（从 1 数起）的和值
    func sum(at issue: Int) -> Int? { sums.indices.contains(issue - 1) ? Int(sums[issue - 1]) : nil }

    /// 尾数：0～99 是上一期和值个位 a、这一期个位 b（a == b 就是连开），理论间隔 100 期；
    /// 100～109 是只看一个尾数，理论间隔 10 期
    func tailStats(_ tail: Int) -> Stats {
        if tail < 100 { return stats(tails[tail], odds: "100") }
        var entry = Hits()
        for i in sums.indices where Int(sums[i]) % 10 == tail - 100 { entry.record(i + 1) }
        return stats(entry, odds: "10")
    }

    /// 100 个尾数条件的概况（下标 = a × 10 + b）
    func tailSummaries() -> [Summary] {
        tails.map { entry in
            let mean = entry.count > 1 ? Double(entry.last - entry.first) / Double(entry.count - 1) : 0
            return Summary(current: sums.count - entry.last, average: max(1, Int(mean.rounded())), count: entry.count, odds: "100", mean: mean)
        }
    }

    func misses() -> [MissItem] {
        (0..<28).map { MissItem(id: $0, current: sums.count - buckets[$0].last) }
    }
}
