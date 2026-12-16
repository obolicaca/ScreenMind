import AppKit
import ClipboardEngine
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

/// Dedicated Settings Tab 7 (`剪贴板与隐私`):
/// Controls initial layout (`480pt` vs `960pt`), single-click copy, background Vision OCR,
/// retention days/max items + immediate cleanup trigger, and visual privacy Bundle ID blacklist management.
struct SettingsClipboardPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var manualBundleIDInput: String = ""
    @State private var isCleaningUp: Bool = false

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    private let retentionOptions: [Int] = [7, 15, 30, 90, 365]
    private let maxItemsOptions: [Int] = [200, 500, 1000, 3000]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: "clipboard")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                    .frame(width: 34, height: 34)
                    .background(Color(hex: palette.accentSoftHex))
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("超级剪贴板与隐私记忆库")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Text("SQLite3 WAL + FTS5 毫秒全文检索，自动跳过密码管理器，支持后台离线图片 OCR。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                }
            }

            sectionLabel("窗口交互与后台 OCR")
            groupedCard {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("默认唤出形态（⇧⌘V）")
                            .font(.system(size: 12.8))
                        Text("折叠态 480pt 轻盈秒走，展开态严格 1:1 等宽双栏预览")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Picker("", selection: $settingsStore.settings.clipboardInitialLayout) {
                        ForEach(ClipboardInitialLayout.allCases, id: \.self) { layout in
                            Text(layout.displayName).tag(layout)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 210)
                }
                .padding(.vertical, 6)

                Divider()

                toggleRow(
                    title: "左键单击条目即刻复制到剪贴板",
                    subtitle: "实时更新上次复制时间并累加复制次数，避免重复入库",
                    isOn: $settingsStore.settings.clipboardSingleClickCopies
                )

                Divider()

                toggleRow(
                    title: "复制图片后后台自动 Vision OCR 索引",
                    subtitle: "低优先级单并发离线识字，1–2 秒内可凭图内关键词搜出历史截图",
                    isOn: $settingsStore.settings.clipboardBackgroundImageOCR
                )
            }

            sectionLabel("自动保留与磁盘清理（置顶收藏永不受影响）")
            groupedCard {
                HStack {
                    Text("非置顶历史保留周期")
                        .font(.system(size: 12.8))
                    Spacer()
                    Picker("", selection: $settingsStore.settings.clipboardRetentionDays) {
                        ForEach(retentionOptions, id: \.self) { days in
                            Text("\(days) 天").tag(days)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    Text("非置顶最大保留条数")
                        .font(.system(size: 12.8))
                    Spacer()
                    Picker("", selection: $settingsStore.settings.clipboardMaxItems) {
                        ForEach(maxItemsOptions, id: \.self) { count in
                            Text("\(count) 条").tag(count)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 140)
                }
                .padding(.vertical, 6)

                Divider()

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("启动与每 6 小时自动清理过期历史与孤立截图缓存")
                            .font(.system(size: 12.4))
                        Text("点击右侧按钮可立即按上方策略清理并回收磁盘空间")
                            .font(.system(size: 10.8))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        runManualRetentionCleanup()
                    } label: {
                        if isCleaningUp {
                            ProgressView().controlSize(.small)
                        } else {
                            Text("立即清理过期历史")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(isCleaningUp)
                }
                .padding(.vertical, 6)
            }

            sectionLabel("隐私黑名单（以下应用的复制内容 100% 跳过不入库）")
            groupedCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("除下列应用外，任何携带 ConcealedType / TransientType / AutoGeneratedType 敏感标记的密码与验证码也会自动拦截。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)

                    if settingsStore.settings.ignoredBundleIDs.isEmpty {
                        Text("当前黑名单为空，建议恢复默认密码管理器保护列表。")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color(hex: palette.statusWarningHex))
                            .padding(.vertical, 6)
                    } else {
                        VStack(spacing: 4) {
                            ForEach(settingsStore.settings.ignoredBundleIDs, id: \.self) { bundleID in
                                blacklistRow(bundleID: bundleID)
                            }
                        }
                    }

                    Divider().padding(.vertical, 2)

                    HStack(spacing: 7) {
                        TextField("手动输入 Bundle ID（如 com.example.vault）", text: $manualBundleIDInput)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.8, design: .monospaced))
                            .onSubmit { addManualBundleID() }

                        Button("添加") {
                            addManualBundleID()
                        }
                        .buttonStyle(.bordered)
                        .disabled(manualBundleIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                        Button("选择 .app…") {
                            pickApplicationBundle()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: palette.accentPrimaryHex))
                    }

                    HStack {
                        Spacer()
                        Button("恢复默认密码管理器黑名单") {
                            settingsStore.settings.ignoredBundleIDs = AppSettings().ignoredBundleIDs
                            ToastHUD.shared.show("已恢复默认隐私黑名单", systemImage: "checkmark.shield", palette: palette)
                        }
                        .font(.system(size: 11))
                        .buttonStyle(.link)
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func blacklistRow(bundleID: String) -> some View {
        let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let appName = appURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String }
            ?? appURL.flatMap { Bundle(url: $0)?.object(forInfoDictionaryKey: "CFBundleName") as? String }
            ?? appURL?.deletingPathExtension().lastPathComponent
        let appIcon = appURL.map { NSWorkspace.shared.icon(forFile: $0.path) }

        return HStack(spacing: 8) {
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 18, height: 18)
            } else {
                Image(systemName: "lock.shield")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(hex: palette.statusSuccessHex))
                    .frame(width: 18, height: 18)
            }

            VStack(alignment: .leading, spacing: 1) {
                if let appName, !appName.isEmpty {
                    Text(appName)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                }
                Text(bundleID)
                    .font(.system(size: 10.8, design: .monospaced))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
            }

            Spacer()

            Button {
                settingsStore.settings.ignoredBundleIDs.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex).opacity(0.75))
            }
            .buttonStyle(.plain)
            .darkTooltip("从隐私黑名单移除", edge: .bottom)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color(hex: palette.bgCanvasHex))
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
    }

    private func addManualBundleID() {
        let trimmed = manualBundleIDInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if !settingsStore.settings.ignoredBundleIDs.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            settingsStore.settings.ignoredBundleIDs.append(trimmed)
        }
        manualBundleIDInput = ""
    }

    private func pickApplicationBundle() {
        let panel = NSOpenPanel()
        panel.title = "选择要加入隐私黑名单的 macOS 应用"
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundleID = Bundle(url: url)?.bundleIdentifier, !bundleID.isEmpty else {
            ToastHUD.shared.show("未能读取所选应用的 Bundle ID", systemImage: "exclamationmark.triangle", palette: palette)
            return
        }
        if !settingsStore.settings.ignoredBundleIDs.contains(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame }) {
            settingsStore.settings.ignoredBundleIDs.append(bundleID)
            ToastHUD.shared.show("已将 \(bundleID) 加入隐私黑名单", systemImage: "checkmark.shield", palette: palette)
        }
    }

    private func runManualRetentionCleanup() {
        isCleaningUp = true
        Task {
            defer { isCleaningUp = false }
            do {
                let report = try await coordinator.clipboardService.runRetentionCleanupNow()
                let msg = (report.prunedRecords == 0 && report.sweptOrphanFiles == 0)
                    ? "当前暂无过期记录或孤立截图文件需要清理"
                    : "已清理 \(report.prunedRecords) 条过期记录与 \(report.sweptOrphanFiles) 个孤立媒体文件"
                ToastHUD.shared.show(msg, systemImage: "sparkles", palette: palette)
            } catch {
                ToastHUD.shared.show("清理失败：\(error.localizedDescription)", systemImage: "exclamationmark.triangle", palette: palette)
            }
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .font(.system(size: 11.2, weight: .semibold))
            .foregroundStyle(Color(hex: palette.textSecondaryHex))
            .padding(.top, 2)
    }

    private func groupedCard<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            content()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(hex: palette.bgWindowHex))
        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .stroke(Color.black.opacity(0.08), lineWidth: 1)
        )
    }

    private func toggleRow(title: String, subtitle: String, isOn: Binding<Bool>) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.8))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary)
            }
            Spacer()
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(Color(hex: palette.accentPrimaryHex))
        }
        .padding(.vertical, 6)
    }
}
