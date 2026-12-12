import AppKit
import TimeTraceCore

// 顶层入口：纯 AppKit 生命周期 + SwiftUI 视图，避免 SwiftUI App 对窗口关闭行为的额外控制。
// 顶层代码在主线程执行，用 assumeIsolated 把 AppKit 的 MainActor 约束表达清楚。

/// 单实例守卫。
///
/// 项目里的构建产物和 `/Applications/TimeTrace.app` 安装副本共用同一个 bundle id、
/// 同一个数据库和同一个 socket；两者同时运行会双写 `app_usage`、抢占 tab socket。
/// 因此第二个实例直接激活已有窗口后退出。见 DECISIONS.md ADR-019。
///
/// 自动化验收会用 `TIMETRACE_DB_PATH` / `TIMETRACE_SOCKET_PATH` 等环境变量启动独立实例，
/// 这些运行必须放行，所以只要检测到测试环境变量就跳过守卫。
private func exitIfAnotherInstanceIsRunning() {
    let env = ProcessInfo.processInfo.environment
    let isAutomatedRun = env["TIMETRACE_TEST_MODE"] == "1"
        || env["TIMETRACE_DB_PATH"] != nil
        || env["TIMETRACE_SOCKET_PATH"] != nil
        || env["TIMETRACE_SNAPSHOT_PATH"] != nil
    guard !isAutomatedRun else { return }

    guard let bundleID = Bundle.main.bundleIdentifier else { return }
    let selfPID = ProcessInfo.processInfo.processIdentifier
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != selfPID && !$0.isTerminated }
    guard let other = others.first else { return }

    FileLogger(fileURL: AppEnvironment.current.logURL)?
        .log("已有实例在运行（pid=\(other.processIdentifier)），本次启动（\(Bundle.main.bundlePath)）退出", tag: "SINGLE")
    other.activate(from: NSRunningApplication.current, options: [.activateAllWindows])
    exit(0)
}

MainActor.assumeIsolated {
    exitIfAnotherInstanceIsRunning()

    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)

    // 用 SIGTERM/SIGINT 触发优雅退出（会走到 applicationWillTerminate，正常封口记录）。
    // SIGKILL 无法拦截，由下次启动的心跳封口规则兜底，见 docs/design.md。
    signal(SIGTERM, SIG_IGN)
    signal(SIGINT, SIG_IGN)

    let sigtermSource = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    sigtermSource.setEventHandler { NSApp.terminate(nil) }
    sigtermSource.resume()

    let sigintSource = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    sigintSource.setEventHandler { NSApp.terminate(nil) }
    sigintSource.resume()

    app.run()
}
