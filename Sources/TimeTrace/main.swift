import AppKit

// 顶层入口：纯 AppKit 生命周期 + SwiftUI 视图，避免 SwiftUI App 对窗口关闭行为的额外控制。
// 顶层代码在主线程执行，用 assumeIsolated 把 AppKit 的 MainActor 约束表达清楚。
MainActor.assumeIsolated {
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
