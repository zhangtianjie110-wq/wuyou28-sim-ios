import Foundation
import UserNotifications

final class HitPresenter: NSObject, UNUserNotificationCenterDelegate {
    private let hits = PresentedHits(defaults: .standard)

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        let request = notification.request
        let id = request.content.userInfo["hitID"] as? String ?? request.identifier
        completionHandler(hits.accept(id) ? [.banner, .list, .sound] : [])
    }
}
