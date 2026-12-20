import ActivityKit
import Foundation

/// 锁屏和灵动岛用的开奖数据（App 和小组件共用）
struct DrawActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable { case normal, late, maintenance, stale }   // stale 只在小组件里用：锁屏久没刷新
        var phase: Phase
        var issue: Int          // 最新已开奖的期号
        var digits: [Int]       // 三个号码
        var openedAt: Date      // 本期倒计时起点
        var nextAt: Date        // 下期开奖时间
        var resume: String      // 维护后恢复开奖的时间，如 00:30
    }
}
