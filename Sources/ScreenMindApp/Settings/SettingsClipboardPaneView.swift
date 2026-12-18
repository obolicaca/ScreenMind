import AppKit
import ClipboardEngine
import ScreenMindCore
import SwiftUI
import UniformTypeIdentifiers

/// Dedicated Settings Tab 8 (`剪贴板与隐私`):
/// Controls initial layout (`480pt` vs `960pt`), single-click copy, background Vision OCR,
/// retention days/max items + immediate cleanup trigger, and visual privacy Bundle ID blacklist management.
struct SettingsClipboardPaneView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    @State private var manualBundleIDInput: String = ""
    @State private var isCleaningUp: Bool = false

    private var palette: ThemePalette {
        settingsStore.settings.resolvedPalette
    }

    private var lang: AppLanguage {
        settingsStore.settings.language
    }

    private let retentionOptions: [Int] = [7, 15, 30, 90, 365]
    private let maxItemsOptions: [Int] = [200, 500, 1000, 3000]

    private var normalizedRetentionBinding: Binding<Int> {
        Binding(
            get: {
                let current = settingsStore.settings.clipboardRetentionDays
                return retentionOptions.min(by: { abs($0 - current) < abs($1 - current) }) ?? 30
            },
            set: { settingsStore.settings.clipboardRetentionDays = $0 }
        )
    }

    private var normalizedMaxItemsBinding: Binding<Int> {
        Binding(
            get: {
                let current = settingsStore.settings.clipboardMaxItems
                return maxItemsOptions.min(by: { abs($0 - current) < abs($1 - current) }) ?? 1000
            },
            set: { settingsStore.settings.clipboardMaxItems = $0 }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SettingsPaneHeader(
                icon: "clipboard",
                title: L10n.text("超级剪贴板与隐私记忆库", "Super Clipboard & Privacy Vault", language: lang),
                subtitle: L10n.text(
                    "SQLite3 WAL + FTS5 毫秒全文检索，自动跳过密码管理器，支持后台离线图片 OCR。",
                    "Millisecond SQLite3 WAL + FTS5 search with automatic password-manager filtering and offline image OCR.",
                    language: lang
                ),
                palette: palette
            )

            SettingsSectionLabel(
                text: L10n.text("窗口交互与后台 OCR", "Window Behavior & Background OCR", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("默认唤出形态（⇧⌘V）", "Default Panel Layout (⇧⌘V)", language: lang))
                            .font(.system(size: 12.8))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text(L10n.text("折叠态 480pt 轻盈秒走，展开态严格 1:1 等宽双栏预览", "Compact 480pt list for speed or 960pt 1:1 split detail preview", language: lang))
                            .font(.system(size: 11.2))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    Picker("", selection: $settingsStore.settings.clipboardInitialLayout) {
                        ForEach(ClipboardInitialLayout.allCases, id: \.self) { layout in
                            Text(layout.localizedDisplayName(for: lang)).tag(layout)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)

                SettingsCardDivider(palette: palette)

                SettingsToggleRow(
                    title: L10n.text("左键单击条目即刻复制到剪贴板", "Single-Click Row to Copy Immediately", language: lang),
                    subtitle: L10n.text("实时更新上次复制时间并累加复制次数，避免重复入库", "Updates last-copied timestamp and counter in place without duplicating entries", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.clipboardSingleClickCopies
                )

                SettingsCardDivider(palette: palette)

                SettingsToggleRow(
                    title: L10n.text("复制图片后后台自动 Vision OCR 索引", "Automatic Background Vision OCR for Images", language: lang),
                    subtitle: L10n.text("低优先级单并发离线识字，1–2 秒内可凭图内关键词搜出历史截图", "Runs offline at low priority so copied screenshots become searchable by text within seconds", language: lang),
                    palette: palette,
                    isOn: $settingsStore.settings.clipboardBackgroundImageOCR
                )
            }

            SettingsSectionLabel(
                text: L10n.text("自动保留与磁盘清理（置顶收藏永不受影响）", "Retention & Disk Cleanup (Pinned Items Protected)", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                HStack(spacing: 12) {
                    Text(L10n.text("非置顶历史保留周期", "Unpinned Retention Period", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Spacer(minLength: 8)
                    Picker("", selection: normalizedRetentionBinding) {
                        ForEach(retentionOptions, id: \.self) { days in
                            Text(L10n.text("\(days) 天", "\(days) days", language: lang)).tag(days)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)

                SettingsCardDivider(palette: palette)

                HStack(spacing: 12) {
                    Text(L10n.text("非置顶最大保留条数", "Max Unpinned Items", language: lang))
                        .font(.system(size: 12.8))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                    Spacer(minLength: 8)
                    Picker("", selection: normalizedMaxItemsBinding) {
                        ForEach(maxItemsOptions, id: \.self) { count in
                            Text(L10n.text("\(count) 条", "\(count) items", language: lang)).tag(count)
                        }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.vertical, 6)

                SettingsCardDivider(palette: palette)

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.text("启动与每 6 小时自动清理过期历史与孤立截图缓存", "Auto-Prune Expired History & Orphan Caches Every 6h", language: lang))
                            .font(.system(size: 12.4))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n.text("点击右侧按钮可立即按上方策略清理并回收磁盘空间", "Run retention cleanup right now to reclaim disk space", language: lang))
                            .font(.system(size: 10.8))
                            .foregroundStyle(palette.textSecondaryColor)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    SettingsSecondaryButton(palette: palette, disabled: isCleaningUp, action: {
                        runManualRetentionCleanup()
                    }) {
                        if isCleaningUp {
                            ProgressView().controlSize(.small).scaleEffect(0.7)
                        } else {
                            Text(L10n.text("立即清理过期历史", "Clean Up Now", language: lang))
                        }
                    }
                }
                .padding(.vertical, 6)
            }

            SettingsSectionLabel(
                text: L10n.text("隐私黑名单（以下应用的复制内容 100% 跳过不入库）", "Privacy Blocklist (100% Ignored Apps)", language: lang),
                palette: palette
            )
            SettingsGroupedCard(palette: palette) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        L10n.text(
                            "除下列应用外，任何携带 ConcealedType / TransientType / AutoGeneratedType 敏感标记的密码与验证码也会自动拦截。",
                            "In addition to the apps below, pasteboard items marked Concealed, Transient, or AutoGenerated are automatically ignored.",
                            language: lang
                        )
                    )
                    .font(.system(size: 11))
                    .foregroundStyle(palette.textSecondaryColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)

                    if settingsStore.settings.ignoredBundleIDs.isEmpty {
                        Text(L10n.text("当前黑名单为空，建议恢复默认密码管理器保护列表。", "Blocklist is empty — restoring the default password-manager list is recommended.", language: lang))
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

                    SettingsCardDivider(palette: palette).padding(.vertical, 2)

                    HStack(spacing: 7) {
                        TextField(
                            L10n.text("手动输入 Bundle ID（如 com.example.vault）", "Enter Bundle ID (e.g. com.example.vault)", language: lang),
                            text: $manualBundleIDInput
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 11.8, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .onSubmit { addManualBundleID() }

                        SettingsSecondaryButton(
                            palette: palette,
                            disabled: manualBundleIDInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                            action: { addManualBundleID() }
                        ) {
                            Text(L10n.text("添加", "Add", language: lang))
                        }

                        SettingsPrimaryButton(
                            title: L10n.text("选择 .app…", "Choose .app…", language: lang),
                            palette: palette
                        ) {
                            pickApplicationBundle()
                        }
                    }

                    HStack {
                        Spacer()
                        SettingsLinkButton(
                            title: L10n.text("恢复默认密码管理器黑名单", "Restore Default Password Managers", language: lang),
                            palette: palette
                        ) {
                            settingsStore.settings.ignoredBundleIDs = AppSettings().ignoredBundleIDs
                            ToastHUD.shared.show(
                                L10n.text("已恢复默认隐私黑名单", "Restored default privacy blocklist", language: lang),
                                systemImage: "checkmark.shield",
                                palette: palette
                            )
                        }
                    }
                }
                .padding(.vertical, 6)
            }
        }
    }

    private func blacklistRow(bundleID: String) -> some View {
        let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
        let appName = localizedAppDisplayName(for: bundleID, appURL: appURL, language: lang)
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
                    .foregroundStyle(palette.textSecondaryColor)
            }

            Spacer(minLength: 8)

            Button {
                settingsStore.settings.ignoredBundleIDs.removeAll { $0.caseInsensitiveCompare(bundleID) == .orderedSame }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(palette.textSecondaryColor.opacity(0.75))
            }
            .buttonStyle(.plain)
            .darkTooltip(L10n.text("从隐私黑名单移除", "Remove from blocklist", language: lang), edge: .bottom)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(palette.controlFillColor)
        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(palette.subtleBorderColor, lineWidth: 1)
        )
    }

    private func localizedAppDisplayName(for bundleID: String, appURL: URL?, language: AppLanguage) -> String? {
        switch bundleID.lowercased() {
        case "com.apple.keychainaccess":
            return L10n.text("钥匙串访问", "Keychain Access", language: language)
        case "com.1password.1password", "com.agilebits.onepassword7":
            return "1Password"
        case "com.bitwarden.desktop":
            return "Bitwarden"
        case "org.keepassxc.keepassxc":
            return "KeePassXC"
        default:
            break
        }
        guard let appURL else { return nil }
        if language == .en {
            let info = Bundle(url: appURL)?.infoDictionary
            return (info?["CFBundleDisplayName"] as? String)
                ?? (info?["CFBundleName"] as? String)
                ?? appURL.deletingPathExtension().lastPathComponent
        }
        return Bundle(url: appURL)?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? Bundle(url: appURL)?.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? appURL.deletingPathExtension().lastPathComponent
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
        let currentLang = lang
        let panel = NSOpenPanel()
        panel.title = L10n.text("选择要加入隐私黑名单的 macOS 应用", "Choose macOS App to Ignore", language: currentLang)
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)

        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let bundleID = Bundle(url: url)?.bundleIdentifier, !bundleID.isEmpty else {
            ToastHUD.shared.show(
                L10n.text("未能读取所选应用的 Bundle ID", "Could not read Bundle ID for selected app", language: currentLang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
            return
        }
        if !settingsStore.settings.ignoredBundleIDs.contains(where: { $0.caseInsensitiveCompare(bundleID) == .orderedSame }) {
            settingsStore.settings.ignoredBundleIDs.append(bundleID)
            ToastHUD.shared.show(
                L10n.text("已将 \(bundleID) 加入隐私黑名单", "Added \(bundleID) to privacy blocklist", language: currentLang),
                systemImage: "checkmark.shield",
                palette: palette
            )
        }
    }

    private func runManualRetentionCleanup() {
        isCleaningUp = true
        let currentLang = lang
        Task {
            defer { isCleaningUp = false }
            do {
                let report = try await coordinator.clipboardService.runRetentionCleanupNow()
                let msg: String
                if report.prunedRecords == 0 && report.sweptOrphanFiles == 0 {
                    msg = L10n.text("当前暂无过期记录或孤立截图文件需要清理", "No expired records or orphan image caches to clean", language: currentLang)
                } else {
                    msg = L10n.text(
                        "已清理 \(report.prunedRecords) 条过期记录与 \(report.sweptOrphanFiles) 个孤立媒体文件",
                        "Cleaned \(report.prunedRecords) expired records and \(report.sweptOrphanFiles) orphan media files",
                        language: currentLang
                    )
                }
                ToastHUD.shared.show(msg, systemImage: "sparkles", palette: palette)
            } catch {
                ToastHUD.shared.show(
                    L10n.text("清理失败：\(error.localizedDescription)", "Cleanup failed: \(error.localizedDescription)", language: currentLang),
                    systemImage: "exclamationmark.triangle",
                    palette: palette
                )
            }
        }
    }
}
