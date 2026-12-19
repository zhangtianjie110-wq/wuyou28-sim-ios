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

    func misses() -> [MissItem] {
        (0..<28).map { number in
            let entry =  buckets[number]
            let current = sums.count - entry.last
            return MissItem(id: number, current: current, average: entry.average,
                            maximum: entry.maximum)
        }
    }
}
