import AppKit
import TimeTraceCore

/// 菜单栏常驻控制：打开主窗口 / 暂停恢复 / 退出。
@MainActor
final class MenuBarController: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let showWindow: () -> Void
    private let showSettings: () -> Void
    private let quit: () -> Void
    private var refreshTimer: Timer?

    private let statusItem: NSStatusItem
    private let menu = NSMenu()
    private let summaryItem = NSMenuItem(title: "今日 0 分", action: nil, keyEquivalent: "")
    private let stateItem = NSMenuItem(title: "运行中", action: nil, keyEquivalent: "")
    private let toggleItem = NSMenuItem(title: "暂停记录", action: nil, keyEquivalent: "")

    init(model: AppModel,
         showWindow: @escaping () -> Void,
         showSettings: @escaping () -> Void,
         quit: @escaping () -> Void) {
        self.model = model
        self.showWindow = showWindow
        self.showSettings = showSettings
        self.quit = quit
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "hourglass", accessibilityDescription: "时迹")
            image?.isTemplate = true
            button.image = image
            button.toolTip = "时迹 TimeTrace"
        }

        menu.autoenablesItems = false
        buildMenu()
        statusItem.menu = menu
        refresh()

        // 独立 2 秒刷新，和主窗口互不依赖。
        let timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func buildMenu() {
        summaryItem.isEnabled = false
        stateItem.isEnabled = false

        toggleItem.target = self
        toggleItem.action = #selector(togglePause)

        let openItem = NSMenuItem(title: "打开主窗口", action: #selector(openWindow), keyEquivalent: "o")
        openItem.target = self

        let settingsItem = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: "")
        settingsItem.target = self

        let exportItem = NSMenuItem(title: "导出某天数据…", action: #selector(exportDay), keyEquivalent: "")
        exportItem.target = self

        let importItem = NSMenuItem(title: "导入分析结果…", action: #selector(importAnalysis), keyEquivalent: "")
        importItem.target = self

        let quitItem = NSMenuItem(title: "退出时迹", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self

        menu.addItem(summaryItem)
        menu.addItem(stateItem)
        menu.addItem(.separator())
        menu.addItem(toggleItem)
        menu.addItem(openItem)
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        menu.addItem(exportItem)
        menu.addItem(importItem)
        menu.addItem(.separator())
        menu.addItem(quitItem)
    }

    func refresh() {
        summaryItem.title = "今日 \(DurationFormat.human(model.todaySeconds))"
        var state = model.status.displayName
        if let app = model.currentAppName, model.status == .running {
            state += " · \(app)"
        }
        stateItem.title = "状态：\(state)"
        toggleItem.title = model.isPaused ? "恢复记录" : "暂停记录"
        statusItem.button?.toolTip = "时迹 · 今日 \(DurationFormat.compact(model.todaySeconds)) · \(state)"
    }

    @objc private func togglePause() {
        model.togglePause()
    }

    @objc private func openWindow() {
        showWindow()
    }

    @objc private func openSettings() {
        // 菜单栏处于 accessory 时也能把设置窗口拉出来（showSettings 会把策略切回 regular）。
        showSettings()
    }

    @objc private func exportDay() {
        showWindow()
        // 等窗口成为 key window 再开 sheet，否则新窗口还没挂上时 sheet 会被吞掉。
        DispatchQueue.main.async { [weak self] in
            self?.model.requestDataSheet(.exportDay)
        }
    }

    @objc private func importAnalysis() {
        showWindow()
        DispatchQueue.main.async { [weak self] in
            self?.model.requestDataSheet(.importAnalysis)
        }
    }

    @objc private func quitApp() {
        quit()
    }
}
