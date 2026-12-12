import SwiftUI
import TimeTraceCore

/// 设置面板。
///
/// 目前只有一项（明细左栏排行怎么摆），所以不做侧边栏分页：一页从上到下排，
/// 以后加设置就往同一个 `VStack` 里追加一节，等真到了十几项再拆页（见 ADR-030）。
struct SettingsView: View {
    @ObservedObject var settings: AppSettings

    static let panelSize = CGSize(width: 464, height: 424)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    rankingSection
                }
                .padding(20)
            }
            Divider()
            footer
        }
        .frame(width: Self.panelSize.width, height: Self.panelSize.height)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("设置")
                .font(.system(size: 15, weight: .semibold))
            Text("只改这台机器上的显示方式，不动任何记录。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("改动立即生效 · 只保存在本机")
            Text("闲置阈值、开机自启等设置后续加在这里。")
                .foregroundStyle(.tertiary)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    // MARK: - 明细

    private var rankingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("明细")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Text("左栏排行")
                    .font(.callout.weight(.medium))

                Text("「按应用」和「网站排行」在左栏里怎么摆。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("", selection: $settings.detailRankingLayout) {
                    ForEach(DetailRankingLayout.allCases, id: \.self) { layout in
                        Text(layout.displayName).tag(layout)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }

            RankingLayoutPreview(layout: settings.detailRankingLayout)

            Text(settings.detailRankingLayout.summary)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .animation(.easeInOut(duration: 0.15), value: settings.detailRankingLayout)
        }
    }
}

/// 两种摆法的示意图：不画真实数据，只让两种形态的差异一眼看出来。
private struct RankingLayoutPreview: View {
    let layout: DetailRankingLayout

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if layout == .tabs {
                tabBar
                section(names: ["Xcode", "Chrome", "飞书"], fractions: [0.78, 0.5, 0.3], tint: .accentColor)
            } else {
                caption("按应用")
                section(names: ["Xcode", "Chrome"], fractions: [0.78, 0.5], tint: .accentColor)
                caption("网站排行")
                section(names: ["github.com", "bilibili.com"], fractions: [0.62, 0.34], tint: .teal)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.07)))
        .animation(.easeInOut(duration: 0.18), value: layout)
    }

    private var tabBar: some View {
        HStack(spacing: 2) {
            tabItem("应用", selected: true)
            tabItem("网站", selected: false)
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.12)))
    }

    private func tabItem(_ title: String, selected: Bool) -> some View {
        Text(title)
            .font(.system(size: 9, weight: selected ? .medium : .regular))
            .foregroundStyle(selected ? Color.white : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: 5)
                    .fill(selected ? Color.accentColor : Color.clear)
            )
    }

    private func caption(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.top, 2)
    }

    private func section(names: [String], fractions: [Double], tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(names.indices, id: \.self) { index in
                previewRow(names[index], fraction: fractions[index], tint: tint)
            }
        }
    }

    private func previewRow(_ name: String, fraction: Double, tint: Color) -> some View {
        HStack(spacing: 8) {
            Text(name)
                .font(.system(size: 9))
                .foregroundStyle(.primary)
                .frame(width: 78, alignment: .leading)
                .lineLimit(1)

            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.12))
                    Capsule()
                        .fill(tint.opacity(0.6))
                        .frame(width: max(3, geometry.size.width * fraction))
                }
            }
            .frame(height: 6)

            Text("\(Int(fraction * 100))%")
                .font(.system(size: 8).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 26, alignment: .trailing)
        }
    }
}
