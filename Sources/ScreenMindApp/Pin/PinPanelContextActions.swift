import AppKit
import CaptureEngine
import ScreenMindCore
import UniformTypeIdentifiers

/// Context-menu `@objc` action handlers for `PinnedImagePanel` (`FR-03.3`), separated to keep panel lifecycle concise.
@MainActor
extension PinnedImagePanel {
    @objc func menuCopyImage() {
        if isInlineEditing { exitInlineEditing(commit: true, showSavedToast: false) }
        pinDelegate?.pinPanel(self, didRequestCopy: makeCurrentExportAsset())
    }

    @objc func menuSaveDefault() {
        if isInlineEditing { exitInlineEditing(commit: true, showSavedToast: false) }
        pinDelegate?.pinPanel(self, didRequestSave: makeCurrentExportAsset(), overrideMode: .defaultDirectory, format: .png)
    }

    @objc func menuSaveAskPath() {
        if isInlineEditing { exitInlineEditing(commit: true, showSavedToast: false) }
        pinDelegate?.pinPanel(self, didRequestSave: makeCurrentExportAsset(), overrideMode: .askEveryTime, format: .png)
    }

    @objc func menuSendToOCR() {
        if isInlineEditing { exitInlineEditing(commit: true, showSavedToast: false) }
        pinDelegate?.pinPanel(self, didRequestOCR: makeCurrentExportAsset())
    }

    @objc func menuSendToAI() {
        if isInlineEditing { exitInlineEditing(commit: true, showSavedToast: false) }
        pinDelegate?.pinPanel(self, didRequestAI: makeCurrentExportAsset())
    }

    @objc func menuToggleInlineToolbar() {
        pinCanvasDidPressSpace()
    }

    @objc func menuToggleShadow() {
        transformState.hasShadow.toggle()
        hasShadow = transformState.hasShadow
        canvasView.showsRimBorder = transformState.hasShadow
    }

    @objc func menuToggleAlwaysOnTop() {
        transformState.alwaysOnTop.toggle()
        level = transformState.alwaysOnTop ? .statusBar : .normal
    }

    @objc func menuToggleClickThrough() {
        setClickThrough(!transformState.isClickThrough)
    }

    @objc func menuSetZoom(_ sender: NSMenuItem) {
        guard !transformState.isPositionAndScaleLocked, let val = sender.representedObject as? Double else { return }
        setZoom(CGFloat(val))
    }

    @objc func menuZoomStep(_ sender: NSMenuItem) {
        guard !transformState.isPositionAndScaleLocked, let delta = sender.representedObject as? Double else { return }
        setZoom(transformState.scale + CGFloat(delta))
    }

    @objc func menuToggleThumbnailMode() {
        guard !transformState.isPositionAndScaleLocked else { return }
        if isInlineEditing { exitInlineEditing(commit: true) }
        transformState.isThumbnailMode.toggle()
        applyGeometryUpdate(keepCenter: true)
        let lang = settingsProvider().language
        showBriefHUD(
            transformState.isThumbnailMode
                ? L10n.text("缩略图模式", "Thumbnail Mode", language: lang)
                : "\(Int((transformState.scale * 100).rounded()))%"
        )
    }

    @objc func menuSetOpacity(_ sender: NSMenuItem) {
        guard let val = sender.representedObject as? Double else { return }
        setOpacity(CGFloat(val))
    }

    @objc func menuOpacitySliderChanged(_ sender: NSSlider) {
        setOpacity(CGFloat(sender.doubleValue))
    }

    @objc func menuRotateCW() {
        transformState.rotateClockwise()
        rebuildTransformedImage(keepCenter: true)
    }

    @objc func menuRotateCCW() {
        transformState.rotateCounterClockwise()
        rebuildTransformedImage(keepCenter: true)
    }

    @objc func menuFlipHorizontal() {
        transformState.flippedHorizontal.toggle()
        rebuildTransformedImage(keepCenter: false)
    }

    @objc func menuFlipVertical() {
        transformState.flippedVertical.toggle()
        rebuildTransformedImage(keepCenter: false)
    }

    @objc func menuToggleGrayscale() {
        transformState.isGrayscale.toggle()
        rebuildTransformedImage(keepCenter: false)
    }

    @objc func menuResetTransforms() {
        transformState.resetImageTransforms()
        alphaValue = 1.0
        rebuildTransformedImage(keepCenter: true)
        showBriefHUD(L10n.text("已重置变换", "Transforms Reset", language: settingsProvider().language))
    }

    @objc func menuNewFromClipboard() {
        pinDelegate?.pinPanelDidRequestNewFromClipboard(self)
    }

    @objc func menuReplaceWithFile() {
        let s = settingsProvider()
        let panel = NSOpenPanel()
        panel.title = L10n.text("选择图片以替换当前贴图", "Choose Image to Replace Pin", language: s.language)
        panel.allowedContentTypes = [.image]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.level = NSWindow.Level(rawValue: max(level.rawValue, NSWindow.Level.statusBar.rawValue) + 2)
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url,
              let nsImg = NSImage(contentsOf: url),
              let cgImg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return
        }
        let scale = screen?.backingScaleFactor ?? 2.0
        let logical = CGSize(width: CGFloat(cgImg.width) / scale, height: CGFloat(cgImg.height) / scale)
        self.asset = CapturedImageAsset(
            cgImage: cgImg,
            logicalSize: logical,
            backingScaleFactor: scale,
            sourceTitle: url.lastPathComponent
        )
        transformState.savedFileURL = url
        transformState.resetImageTransforms()
        alphaValue = 1.0
        rebuildTransformedImage(keepCenter: true)
    }

    @objc func menuMoveToGroup(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        transformState.groupName = name
        let s = settingsProvider()
        ToastHUD.shared.show(
            L10n.text("已移至分组「\(name)」", "Moved to group “\(name)”", language: s.language),
            systemImage: "folder",
            palette: s.resolvedPalette
        )
    }

    @objc func menuCreateNewGroup() {
        let s = settingsProvider()
        let alert = NSAlert()
        alert.messageText = L10n.text("新建贴图分组", "New Pin Group", language: s.language)
        alert.informativeText = L10n.text("输入分组名称，便于归类多张桌面贴图：", "Enter a name to organize pinned images:", language: s.language)
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        input.placeholderString = L10n.text("例如：接口对照", "e.g. API Reference", language: s.language)
        alert.accessoryView = input
        alert.addButton(withTitle: L10n.text("创建", "Create", language: s.language))
        alert.addButton(withTitle: L10n.text("取消", "Cancel", language: s.language))
        alert.window.level = NSWindow.Level(rawValue: max(level.rawValue, NSWindow.Level.statusBar.rawValue) + 2)
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            let trimmed = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                pinDelegate?.pinPanel(self, didCreateGroup: trimmed)
                transformState.groupName = trimmed
                ToastHUD.shared.show(
                    L10n.text("已移至新分组「\(trimmed)」", "Moved to new group “\(trimmed)”", language: s.language),
                    systemImage: "folder.badge.plus",
                    palette: s.resolvedPalette
                )
            }
        }
    }

    @objc func menuRevealInFinder() {
        guard let url = transformState.savedFileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func menuClosePin() {
        closeAndCleanup()
    }

    @objc func menuDestroyPin() {
        closeAndCleanup()
    }

    @objc func menuCopySize() {
        let s = settingsProvider()
        let text = "\(currentTransformedImage.width) × \(currentTransformedImage.height)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUD.shared.show(
            L10n.text("已复制尺寸 \(text)", "Copied size \(text)", language: s.language),
            systemImage: "ruler",
            palette: s.resolvedPalette
        )
    }

    @objc func menuCopyOrigin() {
        let s = settingsProvider()
        let text = "(\(Int(frame.origin.x.rounded())), \(Int(frame.origin.y.rounded())))"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUD.shared.show(
            L10n.text("已复制坐标 \(text)", "Copied origin \(text)", language: s.language),
            systemImage: "scope",
            palette: s.resolvedPalette
        )
    }

    @objc func menuToggleLockPositionAndScale() {
        transformState.isPositionAndScaleLocked.toggle()
        let lang = settingsProvider().language
        showBriefHUD(
            transformState.isPositionAndScaleLocked
                ? L10n.text("已锁定位置与缩放", "Position & Scale Locked", language: lang)
                : L10n.text("已解锁位置与缩放", "Position & Scale Unlocked", language: lang)
        )
    }
}
