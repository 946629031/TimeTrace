import AppKit
import TimeTraceCore

extension AppIdentity {
    init(_ app: NSRunningApplication) {
        self.init(
            name: app.localizedName ?? app.bundleIdentifier ?? L("app.unknown"),
            bundleID: app.bundleIdentifier,
            pid: app.processIdentifier
        )
    }
}
