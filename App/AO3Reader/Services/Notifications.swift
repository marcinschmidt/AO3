import Foundation
import UserNotifications
import AO3Kit

enum Notifications {
    static func requestAuthorization() async {
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound])
    }

    /// One notification per updated work. The identifier contains the chapter
    /// count, so repeated checks replace the notification instead of duplicating it.
    static func post(_ updates: [WorkUpdate]) async {
        let center = UNUserNotificationCenter.current()
        for update in updates {
            let content = UNMutableNotificationContent()
            content.title = update.work.title
            content.body = update.newChapters == 1
                ? "Nowy rozdział (\(update.work.chapterLabel))"
                : "Nowe rozdziały: \(update.newChapters) (\(update.work.chapterLabel))"
            content.sound = .default
            content.userInfo = ["workID": update.work.id]
            let request = UNNotificationRequest(identifier: "update-\(update.work.id)-\(update.work.chapterCount)",
                                                content: content, trigger: nil)
            try? await center.add(request)
        }
    }

    static func setBadge(_ count: Int) async {
        try? await UNUserNotificationCenter.current().setBadgeCount(count)
    }
}
