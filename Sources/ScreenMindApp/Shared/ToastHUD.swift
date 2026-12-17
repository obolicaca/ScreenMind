import AppKit
import ScreenMindCore
import SwiftUI

/// Lightweight non-blocking floating toast pill shared across Capture, Pin, Export, and Settings flows.
@MainActor
final class ToastHUD {
    static let shared = ToastHUD()

    private var panel: NSPanel?
    private var dismissWorkItem: DispatchWorkItem?
    private var showGeneration: UInt64 = 0

    private init() {}

    func show(
        _ message: String,
        systemImage: String = "checkmark.circle.fill",
        palette: ThemePalette = AppTheme.appleMonochrome.palette,
        duration: TimeInterval = 1.8
    ) {
        dismissWorkItem?.cancel()
        showGeneration &+= 1
        let activeGeneration = showGeneration

        let mouseScreen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens.first
        let visibleFrame = mouseScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let maxToastWidth = max(280, min(520, visibleFrame.width - 64))

        let view = ToastPillView(
            message: message,
            systemImage: systemImage,
            palette: palette,
            maxWidth: maxToastWidth
        )
        let hosting = NSHostingController(rootView: view)
        hosting.view.wantsLayer = true
        hosting.view.layer?.backgroundColor = NSColor.clear.cgColor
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
            created.level = NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue + 6)
            created.isOpaque = false
            created.backgroundColor = .clear
            created.hasShadow = true
            created.ignoresMouseEvents = true
            created.hidesOnDeactivate = false
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            created.contentViewController = hosting
            self.panel = created
            targetPanel = created
        }

        let originX = max(
            visibleFrame.minX + 16,
            min(visibleFrame.maxX - size.width - 16, visibleFrame.midX - size.width / 2)
        )
        let origin = NSPoint(
            x: originX.rounded(),
            y: (visibleFrame.minY + 72).rounded()
        )

        targetPanel.setFrame(NSRect(origin: origin, size: size), display: true)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            targetPanel.animator().alphaValue = 1.0
        }
        targetPanel.alphaValue = 1.0
        targetPanel.orderFrontRegardless()

        let work = DispatchWorkItem { [weak self] in
            guard let self, self.showGeneration == activeGeneration, let panel = self.panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.22
                panel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor [weak self] in
                    guard let self, self.showGeneration == activeGeneration else { return }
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
    let maxWidth: CGFloat

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(palette.accentPrimaryColor)
            Text(message)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(palette.textPrimaryColor)
                .lineLimit(2)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(maxWidth: maxWidth)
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
            Capsule().strokeBorder(palette.outerBorderColor, lineWidth: palette.hasLuminousRim ? 1.2 : 1)
        )
        .preferredColorScheme(palette.isDarkSurface ? .dark : .light)
        .fixedSize(horizontal: false, vertical: true)
        .padding(6)
    }
}
