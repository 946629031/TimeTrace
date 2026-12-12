import AppKit
import Foundation
import CoreGraphics
import TimeTraceCore

/// 把 NSWorkspace 通知、休眠/锁屏通知、闲置轮询翻译成 MonitorEngine 的事件。
///
/// 注意：只读取"前台应用是谁"和"键鼠闲置了多少秒"，不申请辅助功能权限，
/// 不监听具体按键，不截图，不联网。见 README 隐私章节。
final class WorkspaceMonitor {
    private let engine: MonitorEngine
    private let workspace = NSWorkspace.shared
    private let logger: FileLogger?
    private let environment = AppEnvironment.current

    private var workspaceObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var idleTimer: Timer?
    private var started = false

    /// 5 秒轮询一次闲置秒数。这个定时器只改内存状态，不写业务表。
    private let tickInterval: TimeInterval = 5

    init(engine: MonitorEngine, logger: FileLogger?) {
        self.engine = engine
        self.logger = logger
    }

    func start() {
        guard !started else { return }   // 防止重复注册监听（自查项）
        started = true

        let center = workspace.notificationCenter

        observe(center, NSWorkspace.didActivateApplicationNotification) { [weak self] note in
            guard let self else { return }
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self.engine.noteFrontmost(AppIdentity(app))
        }

        observe(center, NSWorkspace.didTerminateApplicationNotification) { [weak self] note in
            guard let self else { return }
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            self.engine.noteTerminated(AppIdentity(app))
        }

        observe(center, NSWorkspace.willSleepNotification) { [weak self] _ in
            self?.engine.beginSleep()
        }

        observe(center, NSWorkspace.didWakeNotification) { [weak self] _ in
            self?.engine.endSleep()
        }

        // 锁屏：兼容新旧两条通知路径（分布式通知 + 会话失活），两者都幂等。
        distribute("com.apple.screenIsLocked") { [weak self] _ in self?.engine.lockScreen() }
        distribute("com.apple.screenIsUnlocked") { [weak self] _ in self?.engine.unlockScreen() }
        observe(center, NSWorkspace.sessionDidResignActiveNotification) { [weak self] _ in
            self?.engine.lockScreen()
        }
        observe(center, NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] _ in
            self?.engine.unlockScreen()
        }

        // 验收辅助：冻结真实闲置轮询，改由 TIMETRACE_TEST_ACTIVE_AT / IDLE_AT 注入 tick。
        // 自动化环境产生不了键鼠输入，真实闲置秒数会一直增长，会和注入事件互相打架。
        if environment.testHooks.freezeIdlePoll {
            logger?.log("测试钩子：已冻结真实闲置轮询，闲置状态由注入 tick 驱动")
        } else {
            let timer = Timer(timeInterval: tickInterval, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.engine.tick(idleSeconds: Self.currentIdleSeconds())
            }
            RunLoop.main.add(timer, forMode: .common)
            idleTimer = timer
        }

        engine.bootstrap(frontmost: Self.frontmostIdentity(),
                         idleSeconds: Self.currentIdleSeconds())
    }

    func stop() {
        guard started else { return }
        started = false
        workspaceObservers.forEach { workspace.notificationCenter.removeObserver($0) }
        workspaceObservers.removeAll()
        distributedObservers.forEach { DistributedNotificationCenter.default().removeObserver($0) }
        distributedObservers.removeAll()
        idleTimer?.invalidate()
        idleTimer = nil
        logger?.log("WorkspaceMonitor 已停止并移除全部监听")
    }

    // MARK: - 辅助

    /// 无辅助功能权限也可用：读取的是系统级闲置时长，不涉及按键内容。
    /// `~0` 表示"任意事件类型"（CGEventType rawValue）。
    static func currentIdleSeconds() -> Double {
        let anyEvent = CGEventType(rawValue: ~0)!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyEvent)
    }

    static func frontmostIdentity() -> AppIdentity? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        return AppIdentity(app)
    }

    private func observe(_ center: NotificationCenter,
                         _ name: Notification.Name,
                         handler: @escaping (Notification) -> Void) {
        let token = center.addObserver(forName: name, object: nil, queue: .main, using: handler)
        workspaceObservers.append(token)
    }

    private func distribute(_ name: String, handler: @escaping (Notification) -> Void) {
        let token = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name(name), object: nil, queue: .main, using: handler
        )
        distributedObservers.append(token)
    }
}
