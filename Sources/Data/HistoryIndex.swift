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
    private(set) var sums = [UInt8]()

    mutating func append(_ values: Data) {
        sums.reserveCapacity(sums.count + values.count)
        for value in values {
            let number = Int(value)
            let issue = sums.count + 1
            buckets[number].record(issue)
            if let previous = sums.last {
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

    func share(_ nums: [Int], within multiple: Double) -> Double? {
        let entry = hits(nums)
        guard entry.count > 1 else { return nil }
        let limit = multiple * entry.mean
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

    /// 100 个尾数条件一次算完（下标 = a × 10 + b）
    func tailSummaries() -> [Summary] {
        var count = Array(repeating: 0, count: 100), first = count, last = count
        if sums.count >= 2 {
            for i in 1..<sums.count {
                let k = Int(sums[i - 1] % 10) * 10 + Int(sums[i] % 10)
                if count[k] == 0 { first[k] = i + 1 }
                last[k] = i + 1
                count[k] += 1
            }
        }
        return (0..<100).map { k in
            let mean = count[k] > 1 ? Double(last[k] - first[k]) / Double(count[k] - 1) : 0
            return Summary(current: sums.count - last[k], average: max(1, Int(mean.rounded())), count: count[k], odds: "100", mean: mean)
        }
    }

    func misses() -> [MissItem] {
        (0..<28).map { number in
            let entry =  buckets[number]
            let current = sums.count - entry.last
            return MissItem(id: number, current: current, average: entry.average,
                            maximum: entry.maximum)
        }
    }
}
