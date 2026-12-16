import AppKit
import ScreenMindCore
import SwiftUI

/// Lightweight non-blocking floating toast pill shared across Capture, Pin, Export, and Settings flows.
@MainActor
final class ToastHUD {
    static let shared = ToastHUD()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?

    private init() {}

    func show(
        _ message: String,
        systemImage: String = "checkmark.circle.fill",
        palette: ThemePalette = AppTheme.appleMonochrome.palette,
        duration: TimeInterval = 1.8
    ) {
        dismissWorkItem?.cancel()

        let view = ToastPillView(message: message, systemImage: systemImage, palette: palette)
        let hosting = NSHostingController(rootView: view)
        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize

        let targetPanel: NSPanel
        if let existing = panel {
            existing.contentViewController = hosting
            targetPanel = existing
        } else {
            let created = NSPanel(
                contentRect: NSRect(origin: .zero, size: size),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            created.level = .statusBar
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.ignoresMouseEvents = true
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            created.contentViewController = hosting
            self.panel = created
            targetPanel = created
        }

        let mouseScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = mouseScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let origin = NSPoint(
            x: visibleFrame.midX - size.width / 2,
            y: visibleFrame.minY + 72
        )

        targetPanel.setFrame(NSRect(origin: origin, size: size), display: true)
        targetPanel.alphaValue = 1.0
        targetPanel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            guard let panel = self?.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                panel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    panel.orderOut(nil)
                }
            })
        }
        dismissWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }
}

private struct ToastPillView: View {
    let message: String
    let systemImage: String
    let palette: ThemePalette

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.accentPrimaryColor)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimaryColor)
                .lineLimit(1)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(
            Group {
                if palette.isGlass {
                    ZStack {
                        VisualEffectBackdropView(
                            material: palette.isDarkSurface ? .hudWindow : .popover,
                            blendingMode: .behindWindow,
                            appearance: NSAppearance(named: palette.isDarkSurface ? .darkAqua : .aqua)
                        )
                        palette.chromeTintColor
                    }
                } else {
                    Color(hex: palette.bgWindowHex).opacity(0.96)
                }
            }
        )
        .clipShape(Capsule())
        .overlay(
            Capsule().stroke(palette.outerBorderColor, lineWidth: palette.hasLuminousRim ? 1.2 : 1)
        )
        .fixedSize()
        .padding(6)
    }
}
