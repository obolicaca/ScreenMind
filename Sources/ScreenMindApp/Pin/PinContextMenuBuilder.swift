import AppKit
import CaptureEngine
import ScreenMindCore

/// Builds the complete 5-group native macOS frosted `NSMenu` for `PinnedImagePanel` (`FR-03.3`).
@MainActor
enum PinContextMenuBuilder {
    static func buildMenu(for panel: PinnedImagePanel, availableGroups: [String]) -> NSMenu {
        let lang = panel.settingsProvider().language
        func t(_ zh: String, _ en: String) -> String { L10n.text(zh, en, language: lang) }

        let menu = NSMenu(title: t("贴图菜单", "Pin Menu"))
        menu.autoenablesItems = false
        let state = panel.transformState

        // MARK: Group 1 — 输出与 AI 联动
        menu.addItem(makeItem(AppCopy.copy(lang), key: "c", modifiers: [.command], target: panel, action: #selector(PinnedImagePanel.menuCopyImage)))
        menu.addItem(makeItem(AppCopy.save(lang), key: "s", modifiers: [.command], target: panel, action: #selector(PinnedImagePanel.menuSaveDefault)))
        menu.addItem(makeItem(AppCopy.saveAs(lang), key: "s", modifiers: [.command, .shift], target: panel, action: #selector(PinnedImagePanel.menuSaveAskPath)))

        let aiSubmenu = NSMenu(title: t("OCR / 问 AI", "OCR / AI"))
        aiSubmenu.addItem(makeItem(t("OCR 识别", "OCR"), key: "o", modifiers: [.command, .shift], target: panel, action: #selector(PinnedImagePanel.menuSendToOCR)))
        aiSubmenu.addItem(makeItem(AppCopy.askAI(lang), key: "a", modifiers: [.command, .option], target: panel, action: #selector(PinnedImagePanel.menuSendToAI)))
        let aiParent = NSMenuItem(title: t("OCR / 问 AI", "OCR / AI"), action: nil, keyEquivalent: "")
        aiParent.submenu = aiSubmenu
        menu.addItem(aiParent)

        menu.addItem(.separator())

        // MARK: Group 2 — 显示与窗口行为
        let toolbarItem = makeItem(t("标注工具条 (Space)", "Toolbar (Space)"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleInlineToolbar))
        toolbarItem.state = panel.isInlineEditing ? .on : .off
        menu.addItem(toolbarItem)

        let shadowItem = makeItem(t("阴影", "Shadow"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleShadow))
        shadowItem.state = state.hasShadow ? .on : .off
        menu.addItem(shadowItem)

        let topItem = makeItem(t("始终置顶", "Always on Top"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleAlwaysOnTop))
        topItem.state = state.alwaysOnTop ? .on : .off
        menu.addItem(topItem)

        let clickThroughItem = makeItem(t("鼠标穿透", "Click-Through"), key: "t", modifiers: [.command, .option], target: panel, action: #selector(PinnedImagePanel.menuToggleClickThrough))
        clickThroughItem.state = state.isClickThrough ? .on : .off
        menu.addItem(clickThroughItem)

        menu.addItem(.separator())

        // MARK: Group 3 — 图像变换与显示（缩放 / 不透明度 / 图像处理）
        let zoomSubmenu = NSMenu(title: t("缩放", "Zoom"))
        zoomSubmenu.addItem(makeItem(t("原尺寸 (100%)", "Actual Size (100%)"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuSetZoom(_:)), represented: 1.0))
        zoomSubmenu.addItem(makeItem(t("放大", "Zoom In"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuZoomStep(_:)), represented: 0.2))
        zoomSubmenu.addItem(makeItem(t("缩小", "Zoom Out"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuZoomStep(_:)), represented: -0.2))
        zoomSubmenu.addItem(.separator())
        for pct in [50, 75, 100, 150, 200] {
            let val = Double(pct) / 100.0
            let item = makeItem("\(pct)%", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuSetZoom(_:)), represented: val)
            if !state.isThumbnailMode && abs(Double(state.scale) - val) < 0.02 {
                item.state = .on
            }
            zoomSubmenu.addItem(item)
        }
        zoomSubmenu.addItem(.separator())
        let thumbItem = makeItem(t("缩略图 (⇧+双击)", "Thumbnail (⇧+Double-Click)"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleThumbnailMode))
        thumbItem.state = state.isThumbnailMode ? .on : .off
        zoomSubmenu.addItem(thumbItem)
        let zoomParent = NSMenuItem(title: t("缩放", "Zoom"), action: nil, keyEquivalent: "")
        zoomParent.submenu = zoomSubmenu
        menu.addItem(zoomParent)

        let opacitySubmenu = NSMenu(title: t("不透明度", "Opacity"))
        for pct in [100, 85, 70, 50, 25] {
            let val = Double(pct) / 100.0
            let item = makeItem("\(pct)%", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuSetOpacity(_:)), represented: val)
            if abs(Double(state.opacity) - val) < 0.03 {
                item.state = .on
            }
            opacitySubmenu.addItem(item)
        }
        opacitySubmenu.addItem(.separator())
        let sliderContainer = NSView(frame: NSRect(x: 0, y: 0, width: 170, height: 28))
        let slider = NSSlider(value: Double(state.opacity), minValue: 0.25, maxValue: 1.0, target: panel, action: #selector(PinnedImagePanel.menuOpacitySliderChanged(_:)))
        slider.frame = NSRect(x: 14, y: 4, width: 142, height: 20)
        slider.isContinuous = true
        sliderContainer.addSubview(slider)
        let sliderItem = NSMenuItem()
        sliderItem.view = sliderContainer
        opacitySubmenu.addItem(sliderItem)
        let opacityParent = NSMenuItem(title: t("不透明度", "Opacity"), action: nil, keyEquivalent: "")
        opacityParent.submenu = opacitySubmenu
        menu.addItem(opacityParent)

        let processSubmenu = NSMenu(title: t("变换", "Transform"))
        processSubmenu.addItem(makeItem(t("右转 90°", "Rotate 90° CW"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuRotateCW)))
        processSubmenu.addItem(makeItem(t("左转 90°", "Rotate 90° CCW"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuRotateCCW)))
        processSubmenu.addItem(.separator())
        let flipH = makeItem(t("水平翻转", "Flip Horizontal"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuFlipHorizontal))
        flipH.state = state.flippedHorizontal ? .on : .off
        processSubmenu.addItem(flipH)
        let flipV = makeItem(t("垂直翻转", "Flip Vertical"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuFlipVertical))
        flipV.state = state.flippedVertical ? .on : .off
        processSubmenu.addItem(flipV)
        let gray = makeItem(t("灰度", "Grayscale"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleGrayscale))
        gray.state = state.isGrayscale ? .on : .off
        processSubmenu.addItem(gray)
        processSubmenu.addItem(.separator())
        processSubmenu.addItem(makeItem(t("重置变换", "Reset"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuResetTransforms)))
        let processParent = NSMenuItem(title: t("变换", "Transform"), action: nil, keyEquivalent: "")
        processParent.submenu = processSubmenu
        menu.addItem(processParent)

        menu.addItem(.separator())

        // MARK: Group 4 — 贴图资产管理
        menu.addItem(makeItem(t("剪贴板新建贴图", "New Pin from Clipboard"), key: "v", modifiers: [.command], target: panel, action: #selector(PinnedImagePanel.menuNewFromClipboard)))
        menu.addItem(makeItem(t("替换图片…", "Replace…"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuReplaceWithFile)))

        let groupSubmenu = NSMenu(title: t("分组", "Group"))
        for group in availableGroups {
            let displayTitle = localizedGroupTitle(group, language: lang)
            let item = makeItem(displayTitle, key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuMoveToGroup(_:)), represented: group)
            item.state = (group == state.groupName) ? .on : .off
            groupSubmenu.addItem(item)
        }
        groupSubmenu.addItem(.separator())
        groupSubmenu.addItem(makeItem(t("新建分组…", "New Group…"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuCreateNewGroup)))
        let groupParent = NSMenuItem(title: t("分组", "Group"), action: nil, keyEquivalent: "")
        groupParent.submenu = groupSubmenu
        menu.addItem(groupParent)

        let revealItem = makeItem(AppCopy.revealInFinder(lang), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuRevealInFinder))
        revealItem.isEnabled = (state.savedFileURL != nil)
        menu.addItem(revealItem)

        menu.addItem(.separator())

        // MARK: Group 5 — 生命周期与只读信息
        menu.addItem(makeItem(t("关闭 (双击)", "Close (Double-Click)"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuClosePin)))
        menu.addItem(makeItem(t("销毁", "Destroy"), key: "w", modifiers: [.command, .shift], target: panel, action: #selector(PinnedImagePanel.menuDestroyPin)))

        let pixelW = panel.currentTransformedImage.width
        let pixelH = panel.currentTransformedImage.height
        let zoomPct = state.isThumbnailMode ? t("缩略图", "Thumb") : "\(Int((state.scale * 100).rounded()))%"
        let infoTitle = "\(pixelW) × \(pixelH) (\(zoomPct))"
        let infoSubmenu = NSMenu(title: infoTitle)
        infoSubmenu.addItem(makeItem(t("复制尺寸 (\(pixelW) × \(pixelH))", "Copy Dimensions (\(pixelW) × \(pixelH))"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuCopySize)))
        let originX = Int(panel.frame.origin.x.rounded())
        let originY = Int(panel.frame.origin.y.rounded())
        infoSubmenu.addItem(makeItem(t("复制坐标 (\(originX), \(originY))", "Copy Origin (\(originX), \(originY))"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuCopyOrigin)))
        infoSubmenu.addItem(.separator())
        let lockItem = makeItem(t("锁定位置与缩放", "Lock Position & Scale"), key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleLockPositionAndScale))
        lockItem.state = state.isPositionAndScaleLocked ? .on : .off
        infoSubmenu.addItem(lockItem)

        let infoParent = NSMenuItem(title: infoTitle, action: nil, keyEquivalent: "")
        infoParent.submenu = infoSubmenu
        menu.addItem(infoParent)

        return menu
    }

    private static func localizedGroupTitle(_ canonical: String, language: AppLanguage) -> String {
        switch canonical {
        case PinTransformState.defaultGroupName:
            return L10n.text(PinTransformState.defaultGroupName, "Default Group", language: language)
        case "参考资料":
            return L10n.text("参考资料", "References", language: language)
        case "代码与日志":
            return L10n.text("代码与日志", "Code & Logs", language: language)
        case "待办核对":
            return L10n.text("待办核对", "To-Do & Review", language: language)
        default:
            return canonical
        }
    }

    private static func makeItem(
        _ title: String,
        key: String,
        modifiers: NSEvent.ModifierFlags,
        target: AnyObject,
        action: Selector,
        represented: Any? = nil
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.target = target
        item.representedObject = represented
        return item
    }
}
