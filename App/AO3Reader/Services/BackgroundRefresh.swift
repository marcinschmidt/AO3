import BackgroundTasks
import Foundation

/// Periodic check of followed works while the app is in the background.
/// iOS decides when the task actually runs (typically a few times a day).
enum BackgroundRefresh {
    static var identifier: String { (Bundle.main.bundleIdentifier ?? "AO3Reader") + ".refresh" }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 4 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }
}
