import ActivityKit
import Foundation

/// 把最新一期放到锁屏和灵动岛。打开软件后自动开始，不需要开关。
extension Model {
    func syncLockScreen() {
        #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-shot") && !args.contains("lock") { return }
        #endif
        if !loggedIn {      // 退出登录后，锁屏上不再留着
            for activity in Activity<DrawActivityAttributes>.activities {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
            return
        }
        guard !loading, !offline, let last = draws.first,
              ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let next = deadline == .distantPast ? Date().addingTimeInterval(Double(max(1, seconds))) : deadline
        let state = DrawActivityAttributes.ContentState(
            phase: maintenance > 0 ? .maintenance : late ? .late : .normal,
            issue: last.issue, digits: last.digits,
            openedAt: min(Date(), next.addingTimeInterval(-Double(Model.interval))), nextAt: next,     // 离开奖超过一期时，倒计时也要马上走
            resume: maintenance > 0 ? maintenanceEnd : "")
        let content = ActivityContent(state: state, staleDate: late ? nil : next.addingTimeInterval(DrawTiming.grace))
        let existing = Activity<DrawActivityAttributes>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        if let activity = existing.max(by: { $0.content.state.issue < $1.content.state.issue }) {
            for extra in existing where extra.id != activity.id {
                Task { await extra.end(nil, dismissalPolicy: .immediate) }
            }
            PushRegistration.shared.observe(activity)
            let previous = activity.content.state
            guard state.issue >= previous.issue else { return }
            if activity.activityState == .active, previous.phase == state.phase, previous.issue == state.issue,
               previous.digits == state.digits, previous.resume == state.resume,
               abs(previous.nextAt.timeIntervalSince(next)) < 2 { return }
            Task {
                guard state.issue >= activity.content.state.issue else { return }
                await activity.update(content)
            }
        } else if !PushRegistration.shared.dismissedThisSession {
            let activity = (try? Activity.request(attributes: DrawActivityAttributes(), content: content, pushType: .token))
                ?? (try? Activity.request(attributes: DrawActivityAttributes(), content: content))
            PushRegistration.shared.observe(activity)
        }
    }
}
