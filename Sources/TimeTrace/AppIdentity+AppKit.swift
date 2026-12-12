import AppKit
import TimeTraceCore

extension AppIdentity {
    init(_ app: NSRunningApplication) {
        self.init(
            name: app.localizedName ?? app.bundleIdentifier ?? "未知应用",
            bundleID: app.bundleIdentifier,
            pid: app.processIdentifier
        )
    }
}
