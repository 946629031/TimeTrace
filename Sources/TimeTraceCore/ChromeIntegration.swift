import Foundation

// MARK: - Chrome 集成常量
//
// 这些值是扩展、Native Messaging host、主 App 三方共享的“契约”：
// - 扩展 ID 由 `manifest.json` 的 `key`（RSA 公钥）决定，必须写死，
//   否则 Chrome 传给 host 的 origin 与 host 清单里的 allowed_origins 对不上。
// - host 名必须与 `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/`
//   下的清单文件名一致。
// - socket 文件在主 App 与 host 之间共享，仅本机、无网络监听。
public enum ChromeIntegration {
    /// Native Messaging host 名（也是清单文件名去掉 .json）。
    public static let hostName = "com.timetrace.timetrace"

    /// 固定扩展 ID。由 `chrome-extension/keys/extension-private-key.pem` 对应的公钥
    /// 的 SHA-256 前 16 字节映射到 a-p 得到。重新生成密钥后必须同步改这里、
    /// `install-host.sh` 与扩展 `manifest.json`。
    public static let extensionID = "dfdhmnbnckefaeeiiphdblpenkmignkj"

    /// Chrome 启动 host 时 argv[1] 传入的 origin。
    public static let extensionOrigin = "chrome-extension://\(extensionID)/"

    /// 只允许固定扩展 ID 的 origin，其他一律拒绝（Chrome 官方要求校验）。
    public static func isAllowedOrigin(_ origin: String) -> Bool {
        // Chrome 传入形如 chrome-extension://<id>/，末尾斜杠可能存在差异，统一处理。
        let trimmed = origin.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed == extensionOrigin || trimmed == "chrome-extension://\(extensionID)" else {
            return false
        }
        return true
    }

    /// 这些 bundle id 都视为“Chrome”。扩展本身只支持 Chrome 稳定版，
    /// 但 beta/canary 走同一个 host，先把前台判定覆盖掉，避免漏记。
    public static let bundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.canary"
    ]

    public static func isChrome(_ app: AppIdentity?) -> Bool {
        guard let bundleID = app?.bundleID else { return false }
        return bundleIDs.contains(bundleID)
    }

    /// 界面上显示的短名称。系统给的是 `Google Chrome`，列表里太长，统一显示 `Chrome`。
    /// 只改展示，库里仍按系统名 `Google Chrome` 存，历史数据不用迁移。
    public static let displayName = "Chrome"

    /// 主 App 与 host 之间的 Unix domain socket 文件名。
    public static let socketFileName = "timetrace-tabs.sock"

    /// 默认支持目录：`~/Library/Application Support/com.timetrace.TimeTrace/`。
    /// 与主 App 的数据库/日志同目录，便于排查。
    public static func supportDirectory() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("com.timetrace.TimeTrace", isDirectory: true)
    }

    /// socket 路径。测试可用 `TIMETRACE_SOCKET_PATH` 覆盖（host 与 App 必须一致），
    /// 正常启动不要设置。
    public static func socketPath(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let override = environment["TIMETRACE_SOCKET_PATH"], !override.isEmpty {
            return override
        }
        return supportDirectory().appendingPathComponent(socketFileName).path
    }
}

// MARK: - 域名归一

public enum DomainNormalizer {
    /// 完整 host：小写、去掉末尾的点；不做 www 去除。
    public static func normalizedHost(_ raw: String) -> String {
        var host = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        return host
    }

    /// 统计维度 domain：在 host 基础上去掉最前面的 `www.`。
    public static func domain(fromHost raw: String) -> String {
        let host = normalizedHost(raw)
        if host.hasPrefix("www."), host.count > 4 {
            return String(host.dropFirst(4))
        }
        return host
    }

    /// 只接受 http/https 且 host 非空的页面；其他（chrome://、扩展页、about:、file: 等）
    /// 不进入网站排行，而是记为“未归类”间隙，见 TabMonitor。
    public static func page(from url: URL) -> (url: String, domain: String, host: String)? {
        guard let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return nil
        }
        guard let rawHost = url.host, !rawHost.isEmpty else { return nil }
        let host = normalizedHost(rawHost)
        guard !host.isEmpty else { return nil }
        return (url.absoluteString, domain(fromHost: host), host)
    }
}
