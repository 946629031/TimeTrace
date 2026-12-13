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
    private let summaryItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let stateItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let toggleItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    // 静态项也留引用: 语言切换时不重建菜单, refresh() 直接改标题 (ADR-034)。
    private let openItem = NSMenuItem(title: "", action: nil, keyEquivalent: "o")
    private let settingsItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let exportItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let importItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let quitItem = NSMenuItem(title: "", action: nil, keyEquivalent: "q")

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
            let image = NSImage(systemSymbolName: "hourglass", accessibilityDescription: L("menu.accessibility"))
            image?.isTemplate = true
            button.image = image
        }

        menu.autoenablesItems = false
        buildMenu()
        statusItem.menu = menu
        refresh()

        // 独立 2 秒刷新，和主窗口互不依赖。语言切换后最迟 2 秒也会换到新语言。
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

        openItem.action = #selector(openWindow)
        openItem.target = self
        settingsItem.action = #selector(openSettings)
        settingsItem.target = self
        exportItem.action = #selector(exportDay)
        exportItem.target = self
        importItem.action = #selector(importAnalysis)
        importItem.target = self
        quitItem.action = #selector(quitApp)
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
        summaryItem.title = L("menu.summaryToday", DurationFormat.human(model.todaySeconds))
        var state = model.status.displayName
        if let app = model.currentAppName, model.status == .running {
            state += " · \(app)"
        }
        stateItem.title = L("menu.status", state)
        toggleItem.title = model.isPaused ? L("header.resume") : L("header.pause")
        openItem.title = L("menu.openWindow")
        settingsItem.title = L("common.settings") + "…"
        exportItem.title = L("menu.exportDay")
        importItem.title = L("menu.importAnalysis")
        quitItem.title = L("menu.quit")
        if let button = statusItem.button {
            button.toolTip = L("menu.tooltipDetail", DurationFormat.compact(model.todaySeconds), state)
        }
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
