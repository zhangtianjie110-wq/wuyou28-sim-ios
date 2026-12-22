import Foundation

/// 开奖动画「数字滚轮」，和网页版同一套算法：四个球里的数字一直滚，结果到了从左到右逐个停住，和值最后停。
/// 画面只由时间算出来：中途重画会从同一时刻接着滚，不会从头再播；等多久都一直滚。
struct DrawReel: Equatable {
    static let length = 2.1                         // 结果到了以后整段动画多长（秒）
    static let stops = [0.55, 0.88, 1.21, 1.72]     // 结果到了以后，每个球多久停住

    let start: Date                                 // 开始等结果的时间
    let from: [Int]                                 // 从上一期的三个号码和和值滚起
    var arrived: Date?                              // 结果到的时间；nil = 还在等

    struct Frame {
        let position: Double        // 滚到第几格
        let speed: Double           // 每秒几格
        let settled: Double         // 停住了多久，还没停是 -1
        /// 停住时轻轻弹一下
        var scale: Double { settled < 0 ? 1 : 1 + exp(-8 * settled) * sin(17 * settled) * 0.17 }
    }

    /// 号码球 0–9 循环，和值球 0–27 循环
    static func count(_ ball: Int) -> Int { ball == 3 ? 28 : 10 }

    /// 0.5 秒内加速到匀速；停的时候用三次曲线，从当时的位置和速度滑到结果
    func frame(_ ball: Int, value: Int, at now: Date) -> Frame {
        let size = Double(Self.count(ball)), top = ball == 3 ? 17.0 : 15.0
        func run(_ date: Date) -> (position: Double, speed: Double) {
            let t = max(0, date.timeIntervalSince(start) - Double(ball) * 0.07)
            return (Double(from[ball]) + (t < 0.5 ? top * t * t : top * (t - 0.25)), top * min(1, t / 0.5))
        }
        guard let arrived, now >= arrived else {
            let r = run(now)
            return Frame(position: r.position, speed: r.speed, settled: -1)
        }
        let (p, v) = run(arrived)
        let T = Self.stops[ball], r = now.timeIntervalSince(arrived)
        let far = (p + max(v, 8) * T * 0.42).rounded(.up)
        let gap = (Double(value) - far).truncatingRemainder(dividingBy: size)
        let end = far + (gap < 0 ? gap + size : gap)
        if r >= T { return Frame(position: end, speed: 0, settled: r - T) }
        let q = r / T, q2 = q * q, q3 = q2 * q
        let position = p * (2 * q3 - 3 * q2 + 1) + v * T * (q3 - 2 * q2 + q) + end * (3 * q2 - 2 * q3)
        return Frame(position: position, speed: v * (1 - q), settled: -1)
    }
}
