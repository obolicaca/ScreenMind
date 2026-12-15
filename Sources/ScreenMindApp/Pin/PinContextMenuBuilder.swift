import AppKit
import CaptureEngine

/// Builds the complete 5-group native macOS frosted `NSMenu` for `PinnedImagePanel` (`FR-03.3`).
@MainActor
enum PinContextMenuBuilder {
    static func buildMenu(for panel: PinnedImagePanel, availableGroups: [String]) -> NSMenu {
        let menu = NSMenu(title: "贴图菜单")
        menu.autoenablesItems = false
        let state = panel.transformState

        // MARK: Group 1 — 输出与 AI 联动
        menu.addItem(makeItem("复制图像", key: "c", modifiers: [.command], target: panel, action: #selector(PinnedImagePanel.menuCopyImage)))
        menu.addItem(makeItem("保存到默认路径", key: "s", modifiers: [.command], target: panel, action: #selector(PinnedImagePanel.menuSaveDefault)))
        menu.addItem(makeItem("自选路径另存为…", key: "s", modifiers: [.command, .shift], target: panel, action: #selector(PinnedImagePanel.menuSaveAskPath)))

        let aiSubmenu = NSMenu(title: "OCR / 问 AI")
        aiSubmenu.addItem(makeItem("OCR 提取文字", key: "o", modifiers: [.command, .shift], target: panel, action: #selector(PinnedImagePanel.menuSendToOCR)))
        aiSubmenu.addItem(makeItem("发给 AI 问答", key: "a", modifiers: [.command, .option], target: panel, action: #selector(PinnedImagePanel.menuSendToAI)))
        let aiParent = NSMenuItem(title: "OCR / 问 AI", action: nil, keyEquivalent: "")
        aiParent.submenu = aiSubmenu
        menu.addItem(aiParent)

        menu.addItem(.separator())

        // MARK: Group 2 — 显示与窗口行为
        let toolbarItem = makeItem("显示工具条 (Space)", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleInlineToolbar))
        toolbarItem.state = panel.isInlineEditing ? .on : .off
        menu.addItem(toolbarItem)

        let shadowItem = makeItem("窗口阴影", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleShadow))
        shadowItem.state = state.hasShadow ? .on : .off
        menu.addItem(shadowItem)

        let topItem = makeItem("置顶于所有窗口之上", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleAlwaysOnTop))
        topItem.state = state.alwaysOnTop ? .on : .off
        menu.addItem(topItem)

        let clickThroughItem = makeItem("鼠标穿透模式", key: "t", modifiers: [.command, .option], target: panel, action: #selector(PinnedImagePanel.menuToggleClickThrough))
        clickThroughItem.state = state.isClickThrough ? .on : .off
        menu.addItem(clickThroughItem)

        menu.addItem(.separator())

        // MARK: Group 3 — 图像变换与显示（缩放 / 不透明度 / 图像处理）
        let zoomSubmenu = NSMenu(title: "缩放")
        zoomSubmenu.addItem(makeItem("原始大小 (100%)", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuSetZoom(_:)), represented: 1.0))
        zoomSubmenu.addItem(makeItem("放大 +20%", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuZoomStep(_:)), represented: 0.2))
        zoomSubmenu.addItem(makeItem("缩小 -20%", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuZoomStep(_:)), represented: -0.2))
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
        let thumbItem = makeItem("缩略图模式 (⇧+双击)", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleThumbnailMode))
        thumbItem.state = state.isThumbnailMode ? .on : .off
        zoomSubmenu.addItem(thumbItem)
        let zoomParent = NSMenuItem(title: "缩放", action: nil, keyEquivalent: "")
        zoomParent.submenu = zoomSubmenu
        menu.addItem(zoomParent)

        let opacitySubmenu = NSMenu(title: "不透明度")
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
        let opacityParent = NSMenuItem(title: "不透明度", action: nil, keyEquivalent: "")
        opacityParent.submenu = opacitySubmenu
        menu.addItem(opacityParent)

        let processSubmenu = NSMenu(title: "图像处理")
        processSubmenu.addItem(makeItem("顺时针旋转 90°", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuRotateCW)))
        processSubmenu.addItem(makeItem("逆时针旋转 90°", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuRotateCCW)))
        processSubmenu.addItem(.separator())
        let flipH = makeItem("水平翻转", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuFlipHorizontal))
        flipH.state = state.flippedHorizontal ? .on : .off
        processSubmenu.addItem(flipH)
        let flipV = makeItem("垂直翻转", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuFlipVertical))
        flipV.state = state.flippedVertical ? .on : .off
        processSubmenu.addItem(flipV)
        let gray = makeItem("灰度显示", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleGrayscale))
        gray.state = state.isGrayscale ? .on : .off
        processSubmenu.addItem(gray)
        processSubmenu.addItem(.separator())
        processSubmenu.addItem(makeItem("重置所有变换", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuResetTransforms)))
        let processParent = NSMenuItem(title: "图像处理", action: nil, keyEquivalent: "")
        processParent.submenu = processSubmenu
        menu.addItem(processParent)

        menu.addItem(.separator())

        // MARK: Group 4 — 贴图资产管理
        menu.addItem(makeItem("从剪贴板新建贴图", key: "v", modifiers: [.command], target: panel, action: #selector(PinnedImagePanel.menuNewFromClipboard)))
        menu.addItem(makeItem("替换为文件…", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuReplaceWithFile)))

        let groupSubmenu = NSMenu(title: "移动到分组")
        for group in availableGroups {
            let item = makeItem(group, key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuMoveToGroup(_:)), represented: group)
            item.state = (group == state.groupName) ? .on : .off
            groupSubmenu.addItem(item)
        }
        groupSubmenu.addItem(.separator())
        groupSubmenu.addItem(makeItem("新建分组…", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuCreateNewGroup)))
        let groupParent = NSMenuItem(title: "移动到分组", action: nil, keyEquivalent: "")
        groupParent.submenu = groupSubmenu
        menu.addItem(groupParent)

        let revealItem = makeItem("在 Finder 中查看", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuRevealInFinder))
        revealItem.isEnabled = (state.savedFileURL != nil)
        menu.addItem(revealItem)

        menu.addItem(.separator())

        // MARK: Group 5 — 生命周期与只读信息
        menu.addItem(makeItem("关闭贴图 (双击)", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuClosePin)))
        menu.addItem(makeItem("销毁", key: "w", modifiers: [.command, .shift], target: panel, action: #selector(PinnedImagePanel.menuDestroyPin)))

        let pixelW = panel.currentTransformedImage.width
        let pixelH = panel.currentTransformedImage.height
        let zoomPct = state.isThumbnailMode ? "缩略图" : "\(Int((state.scale * 100).rounded()))%"
        let infoTitle = "\(pixelW) × \(pixelH) (\(zoomPct))"
        let infoSubmenu = NSMenu(title: infoTitle)
        infoSubmenu.addItem(makeItem("复制尺寸 (\(pixelW) × \(pixelH))", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuCopySize)))
        let originX = Int(panel.frame.origin.x.rounded())
        let originY = Int(panel.frame.origin.y.rounded())
        infoSubmenu.addItem(makeItem("复制坐标 (\(originX), \(originY))", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuCopyOrigin)))
        infoSubmenu.addItem(.separator())
        let lockItem = makeItem("锁定位置与缩放", key: "", modifiers: [], target: panel, action: #selector(PinnedImagePanel.menuToggleLockPositionAndScale))
        lockItem.state = state.isPositionAndScaleLocked ? .on : .off
        infoSubmenu.addItem(lockItem)

        let infoParent = NSMenuItem(title: infoTitle, action: nil, keyEquivalent: "")
        infoParent.submenu = infoSubmenu
        menu.addItem(infoParent)

        return menu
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
