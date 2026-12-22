import Foundation
import UserNotifications

final class HitPresenter: NSObject, UNUserNotificationCenterDelegate {
    private let hits = PresentedHits(defaults: .standard)
    /// 点了收藏开奖的通知
    @MainActor var open: ((String) -> Void)?

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let request = notification.request
        let id = request.content.userInfo["hitID"] as? String ?? request.identifier
        completionHandler(hits.accept(id) ? [.banner, .list, .sound] : [])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let favorite = response.notification.request.content.userInfo["favorite"] as? String
        Task { @MainActor in
            if let favorite, response.actionIdentifier == UNNotificationDefaultActionIdentifier { open?(favorite) }
            completionHandler()
        }
    }
}
