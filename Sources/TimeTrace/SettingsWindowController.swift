import AppKit
import SwiftUI
import TimeTraceCore

/// 设置窗口：独立小窗（macOS 习惯），关掉它主窗口不受影响。
///
/// 主窗口关闭时应用会切到 `.accessory`（只留菜单栏）。设置窗口若由此打开，
/// 关掉它时也得把 Dock 图标收回，不然会剩一个没有窗口的图标。
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private var hasPositioned = false

    init(settings: AppSettings) {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: SettingsView.panelSize),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = L("window.settings")
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: SettingsView(settings: settings))
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        if !hasPositioned {
            hasPositioned = true
            window?.center()
        }
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    func windowWillClose(_ notification: Notification) {
        let hasOtherWindow = NSApp.windows.contains { other in
            other !== window && other.isVisible && other.canBecomeMain
        }
        guard !hasOtherWindow else { return }
        NSApp.setActivationPolicy(.accessory)
    }
}
