import Foundation

// MARK: - 应用身份

/// 前台应用的最小身份信息。用于去重与写库，不包含任何窗口标题/内容（隐私红线）。
public struct AppIdentity: Equatable, Sendable {
    public let name: String
    public let bundleID: String?
    public let pid: Int32?

    public init(name: String, bundleID: String?, pid: Int32? = nil) {
        self.name = name
        self.bundleID = bundleID
        self.pid = pid
    }

    /// 去重键：优先 BundleID；没有 BundleID 时退回本地化名称。
    /// 说明见 docs/design.md「去重规则」。
    public var key: String {
        if let bundleID, !bundleID.isEmpty { return "bundle:\(bundleID)" }
        return "name:\(name)"
    }

    public static func == (lhs: AppIdentity, rhs: AppIdentity) -> Bool {
        lhs.key == rhs.key
    }
}

// MARK: - 记录策略

public enum AppPolicy {
    /// 不记录的应用。
    ///
    /// - 自身: 打开时迹面板查看统计不应计入"使用某 APP 的时长", 否则统计会自我污染。
    /// - 系统 UI 进程: Dock/控制中心/通知中心/登录窗口/屏保不属于用户"使用应用"的时长。
    /// - Finder (2026-12-13 起, 用户要求): 桌面与 Finder 窗口不再产生 app_usage 行。
    ///   切到 Finder 会封口当前片段; 切回原应用时若空隙 ≤10 秒会走写入时接续 (ADR-033),
    ///   所以桌面停留不会被算进任何应用, 短暂回桌面也不会把原应用拆成两行。
    public static let ignoredBundleIDs: Set<String> = [
        "com.timetrace.TimeTrace",
        "com.apple.finder",
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.loginwindow",
        "com.apple.ScreenSaver.Engine",
        "com.apple.WindowManager",
        "com.apple.UserNotificationCenter"
    ]

    /// 没有 bundle id 时的名称回退。Finder 在少数环境里拿不到 bundle id,
    /// 中英文名称都要挡住, 否则策略会因系统语言而漂移。
    private static let ignoredNames: Set<String> = [
        "TimeTrace", "时迹", "时迹 TimeTrace", "Finder", "访达"
    ]

    public static func shouldRecord(_ app: AppIdentity) -> Bool {
        if let bundleID = app.bundleID, ignoredBundleIDs.contains(bundleID) {
            return false
        }
        if (app.bundleID ?? "").isEmpty, ignoredNames.contains(app.name) {
            return false
        }
        return true
    }
}

// MARK: - 监控状态

public enum MonitorStatus: String, Sendable {
    case running
    case paused
    case idle
    case asleep
    case locked

    /// UI 文案。
    public var displayName: String {
        switch self {
        case .running: return L("status.running")
        case .paused: return L("status.paused")
        case .idle: return L("status.idle")
        case .asleep: return L("status.asleep")
        case .locked: return L("status.locked")
        }
    }
}

// MARK: - 时钟

/// 可注入的时间源，便于单元测试推进时间。
public protocol TimeSource: AnyObject {
    var now: Date { get }
    /// 单调时钟纳秒。用 DispatchTime（mach_absolute_time）。
    var uptimeNanoseconds: UInt64 { get }
}

public final class SystemTimeSource: TimeSource {
    public init() {}
    public var now: Date { Date() }
    public var uptimeNanoseconds: UInt64 { DispatchTime.now().uptimeNanoseconds }
}

// MARK: - 段接续

/// 「写入时接续」的判定参数。
///
/// 明细里经常出现两条相邻、同一应用（Chrome 还是同一个 URL）的记录：中间那几秒
/// 用户切到了不记录的应用（Dock/通知中心）或另一个窗格又切回来，采集器把段封了口。
/// 视觉上就是同一件事被拆成两行。
///
/// 处理办法不是事后改数据，而是**在新段开始时接续上一条**：空隙够小就把上一条
/// 重新打开继续累积，库里从头到尾只有一行。历史行一条不改，只在写入路径生效。
public enum RecordContinuity {
    /// 允许接续的最大空隙（秒）。空隙超过它说明用户真的离开过，应当分成两段。
    public static let maxReuseGap: Double = 10

    /// 空隙小时一并计入时长，这里给出判定容差：负数空隙（重叠的坏数据）不接续。
    public static let minReuseGap: Double = 0
}

// MARK: - 时间格式

public enum Timestamp {
    /// 统一 ISO8601 UTC，带毫秒、固定宽度（可安全按字符串排序/比较）。
    /// 例：2026-12-12T13:04:05.123Z
    public static func string(from date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: date)
    }

    public static func date(from string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        if let date = formatter.date(from: string) { return date }
        // 兼容没有毫秒的旧数据。
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }
}

// MARK: - 展示格式化

public enum DurationFormat {
    /// 人类可读时长：45 秒 / 3 分 20 秒 / 1 小时 05 分。
    /// 文案随 `L10n.language` 走（英文界面是 45s / 3m 20s / 1h 05m）。
    public static func human(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s < 60 { return L("dur.sec", s) }
        if s < 3600 {
            let m = s / 60, r = s % 60
            return r == 0 ? L("dur.min", m) : L("dur.min.sec", m, r)
        }
        let h = s / 3600
        let m = (s % 3600) / 60
        return L("dur.hour.min", h, m)
    }

    /// 紧凑格式用于菜单栏：1:23 / 12:05 / 1:02:03。
    public static func compact(_ seconds: Int) -> String {
        let s = max(0, seconds)
        if s < 3600 {
            return String(format: "%d:%02d", s / 60, s % 60)
        }
        return String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
    }

    /// 百分比：34%。
    public static func percent(_ fraction: Double) -> String {
        String(format: "%.0f%%", max(0, min(1, fraction)) * 100)
    }
}

// MARK: - 日志

/// 极简文件日志（同时输出 stderr），避免引入第三方依赖。
/// 只记录应用/状态/错误信息，不记录用户输入内容。
public final class FileLogger: @unchecked Sendable {
    private let lock = NSLock()
    private let handle: FileHandle?
    private let maxBytes: UInt64 = 2 * 1024 * 1024

    public init?(fileURL: URL?) {
        guard let fileURL else { return nil }
        let fm = FileManager.default
        try? fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: fileURL.path) {
            fm.createFile(atPath: fileURL.path, contents: nil)
        }
        // 简单轮转：超过 2MB 就截断，避免日志无限增长。
        if let attrs = try? fm.attributesOfItem(atPath: fileURL.path),
           let size = attrs[.size] as? UInt64, size > maxBytes {
            try? Data().write(to: fileURL)
        }
        // 用 O_APPEND 打开：多个进程（正常实例 + 单实例守卫判定退出的那一瞬间）
        // 同时追加写也不会互相覆盖半行；FileHandle(forWritingTo:) 会按各自偏移写，出现乱码。
        let fd = open(fileURL.path, O_WRONLY | O_APPEND | O_CREAT, 0o644)
        guard fd >= 0 else { return nil }
        self.handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    public func log(_ message: String, tag: String = "INFO") {
        let line = "[\(Timestamp.string(from: Date()))] [\(tag)] \(message)\n"
        lock.lock()
        defer { lock.unlock() }
        if let data = line.data(using: .utf8) {
            handle?.write(data)
        }
        FileHandle.standardError.write(Data(line.utf8))
    }

    public func close() {
        lock.lock()
        defer { lock.unlock() }
        try? handle?.close()
    }
}
