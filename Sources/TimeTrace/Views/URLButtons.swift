import AppKit
import SwiftUI
import TimeTraceCore

/// 复制 / 打开一个页面地址。右键菜单与行内小按钮共用这里的实现,
/// 免得「能不能打开」这种判断在两处写出两套。
enum URLActions {
    static func copy(_ url: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(url, forType: .string)
    }

    static func canOpen(_ url: String) -> Bool {
        guard let target = URL(string: url),
              let scheme = target.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }

    static func open(_ url: String) {
        guard canOpen(url), let target = URL(string: url) else { return }
        NSWorkspace.shared.open(target)
    }
}

/// 地址后面的复制按钮: 点完图标变成对勾 1.2 秒, 给一次明确的"已经复制"反馈。
struct CopyURLButton: View {
    let url: String

    @State private var copied = false
    @State private var hovering = false

    var body: some View {
        Button {
            URLActions.copy(url)
            withAnimation(.easeOut(duration: 0.12)) { copied = true }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_200_000_000)
                withAnimation(.easeOut(duration: 0.2)) { copied = false }
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(copied ? AnyShapeStyle(Color.green) : AnyShapeStyle(Color.secondary))
                .frame(width: 20, height: 17)
                .background(
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.secondary.opacity(hovering ? 0.20 : 0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.secondary.opacity(hovering ? 0.35 : 0.22), lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .pointerOnHover()
        .help(copied ? L("common.copied") : L("common.copyAddress"))
        .onHover { hovering = $0 }
    }
}

/// 地址后面的「打开」按钮: 交给系统默认浏览器, 不在应用内部内嵌网页。
struct OpenURLButton: View {
    let url: String

    @State private var hovering = false

    var body: some View {
        Button {
            URLActions.open(url)
        } label: {
            HStack(spacing: 3) {
                Image(systemName: "arrow.up.right.square")
                    .font(.system(size: 9, weight: .semibold))
                Text(L("common.open"))
                    .font(.system(size: 10, weight: .medium))
            }
            .foregroundStyle(hovering ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.secondary))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(
                Capsule().fill(Color.accentColor.opacity(hovering ? 0.18 : 0.10))
            )
            .overlay(
                Capsule().stroke(Color.accentColor.opacity(hovering ? 0.45 : 0.28), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .pointerOnHover()
        .help(L("common.openBrowserHelp"))
        .disabled(!URLActions.canOpen(url))
        .onHover { hovering = $0 }
    }
}
