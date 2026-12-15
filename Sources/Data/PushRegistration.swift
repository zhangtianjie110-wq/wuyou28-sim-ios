import ActivityKit
import UIKit

@MainActor
final class PushDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
        PushRegistration.shared.registered(token)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        PushRegistration.shared.registered(nil)
        NSLog("APNs registration failed (%ld)", (error as NSError).code)
    }
}

@MainActor
final class PushRegistration {
    static let shared = PushRegistration()
    private(set) var deviceToken: Data?
    private(set) var activityToken: Data?
    private var allowed = false
    private var lastAttempt: ContinuousClock.Instant?
    private var activityID: String?
    private(set) var dismissedThisSession = false
    private var tokenTask: Task<Void, Never>?
    private var stateTask: Task<Void, Never>?

    func setPermission(_ granted: Bool) {
        allowed = granted
        if granted {
            guard deviceToken == nil else { return }
            if let lastAttempt, lastAttempt.duration(to: .now) < .seconds(60) { return }
            lastAttempt = .now
            UIApplication.shared.registerForRemoteNotifications()
        } else {
            lastAttempt = nil
            deviceToken = nil
        }
    }

    func registered(_ token: Data?) {
        deviceToken = allowed ? token : nil
    }

    func observe(_ activity: Activity<DrawActivityAttributes>?) {
        guard activityID != activity?.id else { return }
        tokenTask?.cancel()
        stateTask?.cancel()
        activityID = activity?.id
        activityToken = activity?.pushToken
        guard let activity else { return }
        tokenTask = Task {
            for await token in activity.pushTokenUpdates {
                guard !Task.isCancelled, activityID == activity.id else { return }
                activityToken = token
            }
        }
        stateTask = Task {
            for await state in activity.activityStateUpdates {
                guard !Task.isCancelled, activityID == activity.id else { return }
                if state == .dismissed || state == .ended {
                    if state == .dismissed { dismissedThisSession = true }
                    observe(nil)
                    return
                }
            }
        }
    }
}
