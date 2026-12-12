import Foundation
import TimeTraceCore

/// 运行时配置。支持少量环境变量覆盖，方便自动化验收（见 README「测试与验收」）。
struct AppEnvironment {
    let databaseURL: URL
    let logURL: URL?
    let supportDirectory: URL
    let socketPath: String
    let idleThreshold: Double
    let heartbeatInterval: Double
    let testMode: Bool
    let testHooks: TestHooks
    let snapshotPath: String?
    let snapshotDayOffset: Int
    /// 快照时默认打开哪一页（board / detail / diary）。正常启动为 nil，走应用默认页。
    let snapshotTab: String?
    /// 快照时截哪个窗口（main / settings / export / import）。正常启动为 nil，截主窗口。
    let snapshotWindow: String?
    /// 无界面导出的落盘路径（验收用）：启动后直接把所选日期的数据包写到这个文件并退出。
    let exportPath: String?
    /// 临时覆盖「明细左栏排行」形态（tabs / stacked），只作用于本次进程，不写偏好。
    let rankingLayoutOverride: DetailRankingLayout?

    /// 仅测试/验收使用的定时事件，正常启动全部为 nil。
    /// 触发的是与界面按钮、系统通知完全相同的 engine 方法。
    struct TestHooks {
        var autoCloseWindowAfter: Double?
        var pauseAt: Double?
        var resumeAt: Double?
        var sleepAt: Double?
        var wakeAt: Double?
        /// 模拟闲置轮询发现“恢复活动”（tick(idleSeconds: 0)）。
        var activeAt: Double?
        /// 模拟闲置轮询发现“已闲置”（tick(idleSeconds: 阈值)）。
        var idleAt: Double?
        /// 冻结真实闲置轮询（自动化环境无法产生键鼠输入，避免和注入 tick 打架）。
        var freezeIdlePoll: Bool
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
            wakeAt: AppEnvironment.positiveDouble(env["TIMETRACE_TEST_WAKE_AT"]),
            activeAt: AppEnvironment.positiveDouble(env["TIMETRACE_TEST_ACTIVE_AT"]),
            idleAt: AppEnvironment.positiveDouble(env["TIMETRACE_TEST_IDLE_AT"]),
            freezeIdlePoll: env["TIMETRACE_TEST_FREEZE_IDLE"] == "1"
        )

        return AppEnvironment(
            databaseURL: dbURL,
            logURL: logsDisabled ? nil : support.appendingPathComponent("timetrace.log"),
            supportDirectory: support,
            socketPath: ChromeIntegration.socketPath(environment: env),
            idleThreshold: idle,
            heartbeatInterval: heartbeat,
            testMode: testMode,
            testHooks: hooks,
            snapshotPath: env["TIMETRACE_SNAPSHOT_PATH"],
            snapshotDayOffset: Int(env["TIMETRACE_SNAPSHOT_DAY_OFFSET"] ?? "") ?? 0,
            snapshotTab: env["TIMETRACE_SNAPSHOT_TAB"],
            snapshotWindow: env["TIMETRACE_SNAPSHOT_WINDOW"],
            exportPath: env["TIMETRACE_EXPORT_PATH"],
            rankingLayoutOverride: env["TIMETRACE_RANKING_LAYOUT"].flatMap(DetailRankingLayout.init(rawValue:))
        )
    }

    private static func positiveDouble(_ raw: String?) -> Double? {
        guard let raw, let value = Double(raw), value > 0 else { return nil }
        return value
    }
}
