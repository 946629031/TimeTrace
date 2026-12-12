import Foundation
import TimeTraceCore

/// 运行时配置。支持少量环境变量覆盖，方便自动化验收（见 README「测试与验收」）。
struct AppEnvironment {
    let databaseURL: URL
    let logURL: URL?
    let supportDirectory: URL
    let idleThreshold: Double
    let heartbeatInterval: Double
    let testMode: Bool
    let testHooks: TestHooks
    let snapshotPath: String?
    let snapshotDayOffset: Int

    /// 仅测试/验收使用的定时事件，正常启动全部为 nil。
    /// 触发的是与界面按钮、系统通知完全相同的 engine 方法。
    struct TestHooks {
        var autoCloseWindowAfter: Double?
        var pauseAt: Double?
        var resumeAt: Double?
        var sleepAt: Double?
        var wakeAt: Double?
    }

    static var current: AppEnvironment {
        let env = ProcessInfo.processInfo.environment
        let bundleID = Bundle.main.bundleIdentifier ?? "com.timetrace.TimeTrace"

        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let support = base.appendingPathComponent(bundleID, isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)

        let dbURL: URL
        if let override = env["TIMETRACE_DB_PATH"], !override.isEmpty {
            dbURL = URL(fileURLWithPath: override)
            try? FileManager.default.createDirectory(
                at: dbURL.deletingLastPathComponent(), withIntermediateDirectories: true
            )
        } else {
            dbURL = support.appendingPathComponent("timetrace.sqlite3")
        }

        let idle = AppEnvironment.positiveDouble(env["TIMETRACE_IDLE_SECONDS"]) ?? 180
        let heartbeat = AppEnvironment.positiveDouble(env["TIMETRACE_HEARTBEAT_SECONDS"]) ?? 15
        let testMode = env["TIMETRACE_TEST_MODE"] == "1"
        let logsDisabled = env["TIMETRACE_LOG_DISABLED"] == "1"

        let hooks = TestHooks(
            autoCloseWindowAfter: AppEnvironment.positiveDouble(env["TIMETRACE_TEST_AUTOCLOSE_SECONDS"]),
            pauseAt: AppEnvironment.positiveDouble(env["TIMETRACE_TEST_PAUSE_AT"]),
            resumeAt: AppEnvironment.positiveDouble(env["TIMETRACE_TEST_RESUME_AT"]),
            sleepAt: AppEnvironment.positiveDouble(env["TIMETRACE_TEST_SLEEP_AT"]),
            wakeAt: AppEnvironment.positiveDouble(env["TIMETRACE_TEST_WAKE_AT"])
        )

        return AppEnvironment(
            databaseURL: dbURL,
            logURL: logsDisabled ? nil : support.appendingPathComponent("timetrace.log"),
            supportDirectory: support,
            idleThreshold: idle,
            heartbeatInterval: heartbeat,
            testMode: testMode,
            testHooks: hooks,
            snapshotPath: env["TIMETRACE_SNAPSHOT_PATH"],
            snapshotDayOffset: Int(env["TIMETRACE_SNAPSHOT_DAY_OFFSET"] ?? "") ?? 0
        )
    }

    private static func positiveDouble(_ raw: String?) -> Double? {
        guard let raw, let value = Double(raw), value > 0 else { return nil }
        return value
    }
}
