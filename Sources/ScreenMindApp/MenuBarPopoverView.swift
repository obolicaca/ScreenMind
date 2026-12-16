import AppKit
import ScreenMindCore
import SwiftUI

/// ScreenMind's original macOS Control Center-style Menu Bar NSPopover (312pt wide).
/// Zero duplicate menu clutter: 2x2 core pillars + active-window AI hero + 3 atomic tools + minimal footer.
struct MenuBarPopoverView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var settingsStore: SettingsStore

    init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.settingsStore = coordinator.settingsStore
    }

    private var palette: ThemePalette {
        settingsStore.settings.theme.palette
    }

    var body: some View {
        VStack(spacing: 9) {
            // 1. Minimal brand header + live permission pill
            HStack {
                HStack(spacing: 7) {
                    Image(nsImage: BrandIcons.appIconImage(for: settingsStore.settings.theme, size: 40))
                        .resizable()
                        .frame(width: 20, height: 20)
                        .clipShape(RoundedRectangle(cornerRadius: 5.5, style: .continuous))
                    Text(AppConstants.appName)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                }

                Spacer()

                Button {
                    coordinator.openSettings(tab: .permissions)
                } label: {
                    let dotColor: Color = coordinator.permissions.isCoreReady
                        ? Color(hex: palette.statusSuccessHex)
                        : (coordinator.permissions.isCaptureReady
                            ? Color(hex: palette.statusSuccessHex)
                            : Color(hex: palette.statusDangerHex))
                    let pillText: String = coordinator.permissions.isCoreReady
                        ? "权限已就绪"
                        : (coordinator.permissions.isCaptureReady ? "录屏已就绪" : "待授权")
                    HStack(spacing: 5) {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 6.5, height: 6.5)
                        Text(pillText)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    .padding(.horizontal, 8)
                    .frame(height: 22)
                    .background(Color(hex: palette.bgWindowHex))
                    .clipShape(Capsule())
                    .overlay(Capsule().stroke(Color.black.opacity(0.08), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }

            // 2. 2x2 Core Workflow Tiles (strict 1:1 mapping to Sub-PRDs 02–05)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                workflowTile(
                    icon: "crop",
                    title: "截图与贴图",
                    subtitle: "选区 · 窗口吸附 · Pin",
                    shortcut: "⇧⌘A",
                    action: .captureArea
                )
                workflowTile(
                    icon: "text.viewfinder",
                    title: "OCR 与翻译",
                    subtitle: "本地识字 · 双栏问答",
                    shortcut: "⇧⌘O",
                    action: .ocrArea
                )
                workflowTile(
                    icon: "record.circle",
                    title: "屏幕录制",
                    subtitle: "区域 / 全屏 · 剪辑导出",
                    shortcut: "⇧⌘R",
                    action: .recordScreen
                )
                workflowTile(
                    icon: "clipboard",
                    title: "超级剪贴板",
                    subtitle: "历史记忆 · 图内 OCR",
                    shortcut: "⇧⌘V",
                    action: .clipboardHistory
                )
            }

            // 3. Signature ScreenMind hero strip: capture frontmost active window -> AI
            Button {
                coordinator.trigger(.askActiveWindow)
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "macwindow")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 26, height: 26)
                        .background(Color(hex: palette.accentPrimaryHex))
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    VStack(alignment: .leading, spacing: 1.5) {
                        Text("抓取当前窗口并问 AI")
                            .font(.system(size: 12.2, weight: .semibold))
                            .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        Text("当前活动窗口：\(coordinator.frontmostAppName)")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                            .lineLimit(1)
                    }

                    Spacer()

                    Text("⌥⌘A")
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(hex: palette.accentSoftHex))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color(hex: palette.accentPrimaryHex).opacity(0.22), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            // 4. Three independent atomic utility pills
            HStack(spacing: 6) {
                utilityPill(
                    icon: "pin",
                    label: coordinator.pinsVisible ? "贴图显示 (\(coordinator.activePinCount))" : "贴图已隐藏 (\(coordinator.activePinCount))",
                    isActive: coordinator.pinsVisible
                ) {
                    coordinator.trigger(.togglePins)
                }

                utilityPill(icon: "arrow.counterclockwise", label: "重复选区", isActive: false) {
                    coordinator.trigger(.repeatLastCapture)
                }

                utilityPill(icon: "eyedropper", label: "屏幕取色", isActive: false) {
                    coordinator.trigger(.colorPicker)
                }
            }

            if coordinator.clickThroughPinCount > 0 {
                Button {
                    coordinator.restoreClickThroughPins()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "cursorarrow.click")
                            .font(.system(size: 11, weight: .semibold))
                        Text("恢复穿透中的贴图 (\(coordinator.clickThroughPinCount))")
                            .font(.system(size: 11.2, weight: .medium))
                        Spacer()
                        Text("退出穿透")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    }
                    .foregroundStyle(Color(hex: palette.accentPrimaryHex))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Color(hex: palette.accentSoftHex))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                .buttonStyle(.plain)
            }

            Divider()

            // 5. Minimal footer
            HStack {
                Button {
                    coordinator.openSettings()
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 11.5))
                        Text("偏好设置…")
                            .font(.system(size: 11.8, weight: .medium))
                        Text("⌘,")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                }
                .buttonStyle(.plain)

                Spacer()

                Button {
                    NSApp.terminate(nil)
                } label: {
                    HStack(spacing: 4) {
                        Text("退出")
                            .font(.system(size: 11.8, weight: .medium))
                        Text("⌘Q")
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(.tertiary)
                    }
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 2)
        }
        .padding(11)
        .frame(width: 312)
        .background(Color(hex: palette.bgCanvasHex))
    }

    private func workflowTile(
        icon: String,
        title: String,
        subtitle: String,
        shortcut: String,
        action: HotkeyAction
    ) -> some View {
        Button {
            coordinator.trigger(action)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color(hex: palette.textPrimaryHex))
                        .frame(width: 24, height: 24)
                        .background(Color(hex: palette.bgCanvasHex))
                        .clipShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
                    Spacer()
                    Text(shortcut)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(Color(hex: palette.textSecondaryHex))
                }

                Text(title)
                    .font(.system(size: 12.2, weight: .semibold))
                    .foregroundStyle(Color(hex: palette.textPrimaryHex))
                Text(subtitle)
                    .font(.system(size: 10.2))
                    .foregroundStyle(Color(hex: palette.textSecondaryHex))
                    .lineLimit(1)
            }
            .padding(9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(hex: palette.bgWindowHex))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color.black.opacity(0.08), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private func utilityPill(
        icon: String,
        label: String,
        isActive: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: icon)
                    .font(.system(size: 11.5, weight: .medium))
                Text(label)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(isActive ? Color(hex: palette.accentPrimaryHex) : Color(hex: palette.textPrimaryHex))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(isActive ? Color(hex: palette.accentSoftHex) : Color(hex: palette.bgWindowHex))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .stroke(
                        isActive ? Color(hex: palette.accentPrimaryHex).opacity(0.28) : Color.black.opacity(0.08),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
    }
}
