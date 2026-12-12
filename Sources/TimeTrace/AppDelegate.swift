import AppKit
import TimeTraceCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let environment = AppEnvironment.current
    private var logger: FileLogger?
    private var database: TimeTraceDatabase?
    private var engine: MonitorEngine?
    private var model: AppModel?
    private var monitor: WorkspaceMonitor?
    private var windowController: MainWindowController?
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let logger = FileLogger(fileURL: environment.logURL)
        self.logger = logger
        logger?.log("时迹启动，数据库：\(environment.databaseURL.path)")

        let database: TimeTraceDatabase
        do {
            database = try TimeTraceDatabase(path: environment.databaseURL.path)
        } catch {
            logger?.log("数据库初始化失败：\(error)", tag: "ERROR")
            presentFatalError("无法打开数据库", detail: "\(error)\n\n路径：\(environment.databaseURL.path)")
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

        let windowController = MainWindowController(model: model)
        self.windowController = windowController

        let menuBar = MenuBarController(
            model: model,
            showWindow: { [weak self] in self?.showMainWindow() },
            quit: { NSApp.terminate(nil) }
        )
        self.menuBar = menuBar

        let monitor = WorkspaceMonitor(engine: engine, logger: logger)
        self.monitor = monitor
        monitor.start()
        scheduleTestHooks()

        if environment.testMode {
            NSApp.setActivationPolicy(.accessory)
            logger?.log("测试模式：不显示主窗口")
        } else {
            windowController.show()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        logger?.log("应用即将退出")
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
    }

    private func presentFatalError(_ message: String, detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = message
        alert.informativeText = detail
        alert.addButton(withTitle: "退出")
        alert.runModal()
        NSApp.terminate(nil)
    }
}
