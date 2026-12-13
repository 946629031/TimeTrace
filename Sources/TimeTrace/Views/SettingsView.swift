import SwiftUI
import TimeTraceCore

/// 设置面板。
///
/// 目前只有一项（明细左栏排行怎么摆），所以不做侧边栏分页：一页从上到下排，
/// 以后加设置就往同一个 `VStack` 里追加一节，等真到了十几项再拆页（见 ADR-030）。
struct SettingsView: View {
    @ObservedObject var settings: AppSettings

    static let panelSize = CGSize(width: 464, height: 536)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    generalSection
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
            Text(L("settings.title"))
                .font(.system(size: 15, weight: .semibold))
            Text(L("settings.subtitle"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
        .padding(.bottom, 12)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(L("settings.footer.immediate"))
            Text(L("settings.footer.future"))
                .foregroundStyle(.tertiary)
        }
        .font(.caption2)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
    }

    // MARK: - 通用

    /// 语言选择: 选项永远用语言自己的母语写 (中文 / English), 方便用户在
    /// 看不懂当前语言的情况下也能找到切回去的入口。
    private var generalSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("settings.section.general"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Text(L("settings.language.title"))
                    .font(.callout.weight(.medium))

                Text(L("settings.language.desc"))
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Picker("", selection: $settings.language) {
                    ForEach(AppLanguage.allCases, id: \.self) { language in
                        Text(language.displayName).tag(language)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    // MARK: - 明细

    private var rankingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("settings.section.detail"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Text(L("settings.ranking.title"))
                    .font(.callout.weight(.medium))

                Text(L("settings.ranking.desc"))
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
                section(names: ["Xcode", "Chrome", L("settings.preview.feishu")], fractions: [0.78, 0.5, 0.3], tint: .accentColor)
            } else {
                caption(L("summary.byApp"))
                section(names: ["Xcode", "Chrome"], fractions: [0.78, 0.5], tint: .accentColor)
                caption(L("summary.sitesRanking"))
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
            tabItem(L("ranking.apps"), selected: true)
            tabItem(L("ranking.sites"), selected: false)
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
