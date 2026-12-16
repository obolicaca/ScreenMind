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
        pinDelegate?.pinPanel(self, didRequestSave: makeCurrentExportAsset(), overrideMode: .defaultDirectory)
    }

    @objc func menuSaveAskPath() {
        if isInlineEditing { exitInlineEditing(commit: true, showSavedToast: false) }
        pinDelegate?.pinPanel(self, didRequestSave: makeCurrentExportAsset(), overrideMode: .askEveryTime)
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
        showBriefHUD(transformState.isThumbnailMode ? "缩略图模式" : "\(Int((transformState.scale * 100).rounded()))%")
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
        showBriefHUD("已重置变换")
    }

    @objc func menuNewFromClipboard() {
        pinDelegate?.pinPanelDidRequestNewFromClipboard(self)
    }

    @objc func menuReplaceWithFile() {
        let panel = NSOpenPanel()
        panel.title = "选择图片以替换当前贴图"
        panel.allowedContentTypes = [.image]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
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
        ToastHUD.shared.show("已移至分组「\(name)」", systemImage: "folder", palette: settingsProvider().theme.palette)
    }

    @objc func menuCreateNewGroup() {
        let alert = NSAlert()
        alert.messageText = "新建贴图分组"
        alert.informativeText = "输入分组名称，便于归类多张桌面贴图："
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        input.placeholderString = "例如：接口对照"
        alert.accessoryView = input
        alert.addButton(withTitle: "创建")
        alert.addButton(withTitle: "取消")
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            let trimmed = input.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                pinDelegate?.pinPanel(self, didCreateGroup: trimmed)
                transformState.groupName = trimmed
                ToastHUD.shared.show("已移至新分组「\(trimmed)」", systemImage: "folder.badge.plus", palette: settingsProvider().theme.palette)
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
        let text = "\(currentTransformedImage.width) × \(currentTransformedImage.height)"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUD.shared.show("已复制尺寸 \(text)", systemImage: "ruler", palette: settingsProvider().theme.palette)
    }

    @objc func menuCopyOrigin() {
        let text = "(\(Int(frame.origin.x.rounded())), \(Int(frame.origin.y.rounded())))"
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUD.shared.show("已复制坐标 \(text)", systemImage: "scope", palette: settingsProvider().theme.palette)
    }

    @objc func menuToggleLockPositionAndScale() {
        transformState.isPositionAndScaleLocked.toggle()
        showBriefHUD(transformState.isPositionAndScaleLocked ? "已锁定位置与缩放" : "已解锁位置与缩放")
    }
}
