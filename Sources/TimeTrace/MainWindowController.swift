import AppKit
import TimeTraceCore
import SwiftUI

/// 主窗口：用 NSWindow + NSHostingView 托管 SwiftUI。
/// 关闭窗口不退出应用；关闭时切到 .accessory（菜单栏继续），打开时切回 .regular。
final class MainWindowController: NSWindowController, NSWindowDelegate {
    private let logger: FileLogger?

    init(model: AppModel,
         settings: AppSettings,
         logger: FileLogger?,
         initialTab: String? = nil,
         openSettings: @escaping () -> Void = {}) {
        self.logger = logger
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 980, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = L("window.main")
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 800, height: 580)
        window.center()
        window.contentView = NSHostingView(rootView: MainView(model: model,
                                                              settings: settings,
                                                              initialTab: initialTab,
                                                              openSettings: openSettings))
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        NSApp.setActivationPolicy(.regular)
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
        logger?.log("主窗口已打开（activationPolicy=regular）")
    }

    func windowWillClose(_ notification: Notification) {
        // 不在 Dock 里留一个空壳；菜单栏仍常驻，记录不受影响。
        NSApp.setActivationPolicy(.accessory)
        logger?.log("主窗口已关闭，后台继续记录（activationPolicy=accessory）")
    }
}
