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

    /// 尾数条件只记首末和次数：100 个尾数的概况随开奖逐期累加，不用每次把全部历史重扫一遍
    private struct TailHits {
        var first = 0
        var last = 0
        var count = 0
    }

    private var buckets = Array(repeating: Hits(), count: 28 + 784 + 21952)
    private var tails = Array(repeating: TailHits(), count: 100)
    private(set) var sums = [UInt8]()

    mutating func append(_ values: Data) {
        sums.reserveCapacity(sums.count + values.count)
        for value in values {
            let number = Int(value)
            let issue = sums.count + 1
            buckets[number].record(issue)
            if let previous = sums.last {
                let tail = Int(previous) % 10 * 10 + number % 10
                if tails[tail].count == 0 { tails[tail].first = issue }
                tails[tail].last = issue
                tails[tail].count += 1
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

    /// 出现占比：间隔不超过 multiple × 赔率的比例（%），和网页版一样
    func share(_ nums: [Int], within multiple: Double) -> Double? {
        let entry = hits(nums)
        guard entry.count > 1 else { return nil }
        let limit = multiple * oddsValue(nums)
        let matched = entry.intervals.reduce(into: 0) { count, interval in
            if Double(interval) <= limit { count += 1 }
        }
        return 100 * Double(matched) / Double(entry.count - 1)
    }

    func stats(_ nums: [Int]) -> Stats {
        let entry = hits(nums)
        let current = sums.count - entry.last
        var gaps = entry.intervals.map { Int($0) }
        gaps.append(current)
        return Stats(current: current, average: entry.average, count: entry.count, odds: oddsText(nums),
                     maximum: entry.maximum, gaps: gaps)
    }

    /// 第 issue 期（从 1 数起）的和值
    func sum(at issue: Int) -> Int? { sums.indices.contains(issue - 1) ? Int(sums[issue - 1]) : nil }

    /// 尾数条件：上一期和值个位是 a、这一期个位是 b（a == b 就是连开），理论间隔 100 期
    func tailStats(_ a: Int, _ b: Int) -> Stats {
        var entry = Hits()
        if sums.count >= 2 {
            for i in 1..<sums.count where Int(sums[i - 1]) % 10 == a && Int(sums[i]) % 10 == b { entry.record(i + 1) }
        }
        let current = sums.count - entry.last
        return Stats(current: current, average: entry.average, count: entry.count, odds: "100",
                     maximum: entry.maximum, gaps: entry.intervals.map { Int($0) } + [current])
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
