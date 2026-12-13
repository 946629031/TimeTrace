import AppKit
import SwiftUI
import Combine
import TimeTraceCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let environment = AppEnvironment.current
    private var logger: FileLogger?
    private var database: TimeTraceDatabase?
    private var engine: MonitorEngine?
    private var model: AppModel?
    private var monitor: WorkspaceMonitor?
    private var tabMonitor: TabMonitor?
    private var tabServer: TabEventServer?
    private var windowController: MainWindowController?
    private var menuBar: MenuBarController?
    private var settings: AppSettings?
    private var settingsWindow: SettingsWindowController?
    /// 监听语言切换, 把窗口标题换成新语言 (ADR-034)。
    private var languageCancellable: AnyCancellable?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let logger = FileLogger(fileURL: environment.logURL)
        self.logger = logger
        logger?.log("时迹启动，数据库：\(environment.databaseURL.path)")

        let database: TimeTraceDatabase
        do {
            database = try TimeTraceDatabase(path: environment.databaseURL.path)
        } catch {
            logger?.log("数据库初始化失败：\(error)", tag: "ERROR")
            presentFatalError(L("fatal.db.title"),
                              detail: L("fatal.db.detail", "\(error)", environment.databaseURL.path))
            return
        }
        self.database = database

        let engine = MonitorEngine(
            database: database,
            clock: SystemTimeSource(),
            idleThreshold: environment.idleThreshold,
            heartbeatInterval: environment.heartbeatInterval,
            logger: logger
        )
        self.engine = engine

        let model = AppModel(engine: engine, database: database)
        self.model = model

        // 偏好（UserDefaults）与设置窗口：主窗口、菜单栏、设置页共用同一份可观察对象，
        // 在设置里改一项，主窗口立刻跟着重排，不需要重启。
        let settings = AppSettings(layoutOverride: environment.rankingLayoutOverride)
        self.settings = settings
        let settingsWindow = SettingsWindowController(settings: settings)
        self.settingsWindow = settingsWindow

        // 语言切换: L10n.language 由 AppSettings.didSet 拨动, 这里只负责窗口标题。
        // 窗口内的 SwiftUI 因 MainView / SettingsView 观察同一个 settings 对象而自动重算。
        languageCancellable = settings.$language.dropFirst().sink { [weak self] _ in
            self?.windowController?.window?.title = L("window.main")
            self?.settingsWindow?.window?.title = L("window.settings")
        }

        // Phase 2：标签页事件接收。判定完全复用引擎（Chrome 前台 && 未闲置），
        // 这里只负责把引擎状态接到 TabMonitor。
        let tabMonitor = TabMonitor(database: database, clock: SystemTimeSource(), logger: logger)
        tabMonitor.isChromeForeground = { [weak engine] in engine?.isRecordingChrome ?? false }
        tabMonitor.currentAppUsageID = { [weak engine] in engine?.currentSegmentID }
        tabMonitor.chromeSegmentEnd = { [weak engine] in
            guard let last = engine?.lastClosedSegment, ChromeIntegration.isChrome(last.app) else { return nil }
            return last.endedAt
        }
        // 写入时接续：引擎要判断 Chrome 是不是"还是同一个页面"，URL 由标签页监控提供。
        // 顺序无环：这里只读取属性，不回调状态机。
        engine.currentPageURLKey = { [weak tabMonitor] in
            guard let tabMonitor else { return nil }
            return tabMonitor.currentPageURLKey
        }
        engine.onContextChange = { [weak tabMonitor] in tabMonitor?.contextDidChange() }
        self.tabMonitor = tabMonitor

        // 先封口上次崩溃留下的页面片段（用旧心跳），再让引擎 bootstrap 更新心跳。
        tabMonitor.sealOrphanedSegments(now: Date())

        let tabServer = TabEventServer(socketPath: environment.socketPath,
                                       onEvent: { [weak tabMonitor] event in tabMonitor?.handle(event) },
                                       logger: logger)
        self.tabServer = tabServer
        do {
            try tabServer.start()
        } catch {
            logger?.log("标签页 socket 启动失败（不影响应用计时）：\(error)", tag: "ERROR")
        }

        let windowController = MainWindowController(model: model,
                                                    settings: settings,
                                                    logger: logger,
                                                    initialTab: environment.snapshotTab,
                                                    openSettings: { [weak self] in self?.showSettings() })
        self.windowController = windowController

        let menuBar = MenuBarController(
            model: model,
            showWindow: { [weak self] in self?.showMainWindow() },
            showSettings: { [weak self] in self?.showSettings() },
            quit: { NSApp.terminate(nil) }
        )
        self.menuBar = menuBar

        let monitor = WorkspaceMonitor(engine: engine, logger: logger)
        self.monitor = monitor
        monitor.start()
        scheduleTestHooks()
        scheduleSnapshotIfNeeded()
        scheduleExportIfNeeded()

        if environment.testMode {
            NSApp.setActivationPolicy(.accessory)
            logger?.log("测试模式：不显示主窗口")
        } else {
            windowController.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        logger?.log("应用即将退出")
        tabMonitor?.shutdown()
        tabServer?.stop()
        monitor?.stop()
        engine?.shutdown()
        database?.checkpoint()
        logger?.close()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    private func showMainWindow() {
        windowController?.show()
    }

    private func showSettings() {
        settingsWindow?.show()
    }

    /// 验收辅助：把真实主窗口内容渲染成 PNG（无录屏权限时用来检查界面）。
    /// 仅当设置了 TIMETRACE_SNAPSHOT_PATH 才执行。
    private func scheduleSnapshotIfNeeded() {
        guard let path = environment.snapshotPath else { return }
        // 截设置窗时先把它打开：窗口里的 SwiftUI 要跑完一次布局才有非零尺寸。
        if environment.snapshotWindow == "settings" {
            settingsWindow?.show()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let model = self.model else { return }
                if self.environment.snapshotDayOffset != 0,
                   let date = Calendar.current.date(byAdding: .day, value: -self.environment.snapshotDayOffset, to: Date()) {
                    model.selectedDate = date
                }
                model.refresh()
                // 截导出/导入弹窗：数据要先就位，再开 sheet，等它挂上窗口。
                switch self.environment.snapshotWindow {
                case "export": model.dataSheet = .exportDay
                case "import": model.dataSheet = .importAnalysis
                default: break
                }
                // 等 SwiftUI 把新日期/数据渲染进窗口后再截图。
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { [weak self] in
                    MainActor.assumeIsolated {
                        self?.captureSnapshot(to: path)
                    }
                }
            }
        }
    }

    /// 验收辅助：不带界面把所选日期的导出包写到指定路径，然后退出。
    /// 用来在没有「保存」对话框的自动化环境里验证真实数据能导出成什么样。
    private func scheduleExportIfNeeded() {
        guard let path = environment.exportPath else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, let model = self.model else { return }
                do {
                    let payload = try model.makeExportPayload()
                    try payload.jsonData().write(to: URL(fileURLWithPath: path), options: .atomic)
                    self.logger?.log("导出包已写入 \(path)（\(payload.totals.appSegments) 段应用 / \(payload.totals.pageSegments) 条页面）")
                } catch {
                    self.logger?.log("导出包写入失败：\(error)", tag: "ERROR")
                }
                exit(0)
            }
        }
    }

    private func captureSnapshot(to path: String) {
        let target: NSWindow?
        switch environment.snapshotWindow {
        case "settings": target = settingsWindow?.window
        case "export", "import": target = windowController?.window?.attachedSheet ?? windowController?.window
        default: target = windowController?.window
        }
        guard let window = target,
              let view = window.contentView,
              view.bounds.width > 0 else {
            logger?.log("界面快照失败：目标窗口不可见", tag: "ERROR")
            return
        }
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            logger?.log("界面快照失败：无法创建位图", tag: "ERROR")
            return
        }
        view.cacheDisplay(in: view.bounds, to: rep)
        guard let png = rep.representation(using: .png, properties: [:]) else {
            logger?.log("界面快照失败：PNG 编码失败", tag: "ERROR")
            return
        }
        do {
            try png.write(to: URL(fileURLWithPath: path))
            logger?.log("界面快照已写入 \(path)（selected=\(model?.selectedDate ?? Date())）")
        } catch {
            logger?.log("界面快照写入失败：\(error)", tag: "ERROR")
        }

        // 验收快照进程用完就退。
        // 留着它会占住同一个 bundle id：用户点「open -a 时迹」时 LaunchServices 只会激活这个
        // 测试实例（它连的是临时库、日期还锁在截图那天），看起来就像「真实数据都不见了」。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            NSApp.terminate(nil)
        }
        // 兜底：弹窗是模态 sheet，terminate 有可能等 sheet 结束才生效；
        // 一次性截图进程没必要等，直接退出（用的都是临时库）。
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            exit(0)
        }
    }

    /// 验收用定时事件。正常启动时 environment.testHooks 全空，不会注册任何定时器。
    private func scheduleTestHooks() {
        let hooks = environment.testHooks

        if let delay = hooks.autoCloseWindowAfter {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let window = self.windowController?.window, window.isVisible else { return }
                    self.logger?.log("测试钩子：关闭主窗口（performClose）")
                    window.performClose(nil)
                }
            }
        }

        if let delay = hooks.pauseAt {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.logger?.log("测试钩子：暂停")
                    self.engine?.setPaused(true)
                    self.model?.refresh()
                }
            }
        }

        if let delay = hooks.resumeAt {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.logger?.log("测试钩子：恢复")
                    self.engine?.setPaused(false)
                    self.model?.refresh()
                }
            }
        }

        if let delay = hooks.sleepAt {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.logger?.log("测试钩子：模拟 willSleep")
                    self.engine?.beginSleep()
                    self.model?.refresh()
                }
            }
        }

        if let delay = hooks.wakeAt {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.logger?.log("测试钩子：模拟 didWake")
                    self.engine?.endSleep()
                    self.model?.refresh()
                }
            }
        }

        // 闲置轮询注入：走的是 WorkspaceMonitor 每 5 秒真正调用的 engine.tick(idleSeconds:)。
        // 本机自动化环境无法产生真实键鼠输入，用这两个钩子确定性地驱动“活动 ↔ 闲置”。
        if let delay = hooks.activeAt {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.logger?.log("测试钩子：模拟闲置轮询发现恢复活动")
                    self.engine?.tick(idleSeconds: 0)
                    self.model?.refresh()
                }
            }
        }

        if let delay = hooks.idleAt {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let engine = self.engine else { return }
                    self.logger?.log("测试钩子：模拟闲置轮询发现已闲置（\(Int(engine.idleThreshold))s）")
                    engine.tick(idleSeconds: engine.idleThreshold)
                    self.model?.refresh()
                }
            }
        }
    }

    private func presentFatalError(_ message: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: L("fatal.quit"))
        alert.runModal()
        NSApp.terminate(nil)
    }
}
