import BackgroundTasks
import Foundation

/// iOS 后台执行是「尽力而为」：系统会在合适时机唤醒 App，通常几十分钟一次。
/// 想要严格 15 分钟，必须在服务端加推送，这与「不装 Agent、不接第三方云」冲突，
/// 所以这里按 BGAppRefreshTask 实现，并在设置页如实告知用户。
enum BackgroundRefresher {
    static let identifier = "com.happy.serverops.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: identifier, using: nil) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            handle(refreshTask)
        }
    }

    static func schedule() {
        let request = BGAppRefreshTaskRequest(identifier: identifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: identifier)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handle(_ task: BGAppRefreshTask) {
        schedule()
        let work = Task {
            var success = true
            for profile in ProfileStore.load() where !profile.isDemo {
                if Task.isCancelled { success = false; break }
                do {
                    let session = SessionFactory.make(profile)
                    try await session.connect(timeout: 15)
                    let sample = try await MetricCollector.collect(session)
                    let items = try await ServiceCollector.collect(session)
                    await SampleStore.shared.append(sample, for: profile.id)
                    AlertEvaluator.evaluate(sample: sample, services: items, profile: profile)
                    await session.close()
                } catch {
                    success = false
                }
            }
            task.setTaskCompleted(success: success)
        }
        task.expirationHandler = { work.cancel() }
    }
}
