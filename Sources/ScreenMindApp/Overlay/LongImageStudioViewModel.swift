import AppKit
import CaptureEngine
import CoreGraphics
import Foundation
import ScreenMindCore
import UniformTypeIdentifiers

enum StudioEditTool: Equatable {
    case rectangle
    case ellipse
    case arrow
    case pen
    case highlighter
    case text
    case step
    case mosaic
    case eraser
}

@MainActor
final class LongImageStudioViewModel: ObservableObject {
    let originalAsset: CapturedImageAsset
    let settingsStore: SettingsStore
    private let annotationRenderer = AnnotationRenderer()

    @Published var activeTab: LongImageStudioInitialTab
    @Published var isPinnedOnTop: Bool = false

    // MARK: - Edit State
    @Published var workingCGImage: CGImage
    @Published var workingNSImage: NSImage
    @Published var annotations = AnnotationDocument()
    @Published var activeTool: StudioEditTool? = nil // nil == pan/hand mode
    @Published var strokeColorHex: UInt32 = 0xFF3B30
    @Published var strokeWidth: CGFloat = 3.0
    @Published var zoomScale: CGFloat = 1.0
    @Published var isFitMode: Bool = true
    @Published var isCropping: Bool = false
    @Published var cropNormalizedRect: CGRect = CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84)
    @Published var pendingTextPointNormalized: CGPoint?
    @Published var pendingTextInput: String = ""

    private var imageHistory: [CGImage] = []
    private var imageRedoStack: [CGImage] = []

    // MARK: - Split State
    @Published var splitSpec: ImageSplitSpec {
        didSet { recomputeSplitPlan() }
    }
    @Published var splitPlan: ImageSplitPlan
    private var splitUndoStack: [ImageSplitSpec] = []
    private var splitRedoStack: [ImageSplitSpec] = []

    var onRequestCopy: ((CapturedImageAsset) -> Void)?
    var onRequestSave: ((CapturedImageAsset, ExportSaveMode?, ImageExportFormat) -> Void)?
    var onRequestPin: ((CapturedImageAsset) -> Void)?
    var onRequestOCR: ((CapturedImageAsset) -> Void)?
    var onRequestAI: ((CapturedImageAsset) -> Void)?
    var onRequestClose: (() -> Void)?

    var palette: ThemePalette { settingsStore.settings.resolvedPalette }
    var theme: AppTheme { settingsStore.settings.theme }
    var lang: AppLanguage { settingsStore.settings.language }

    var canUndoEdit: Bool { annotations.canUndo || !imageHistory.isEmpty }
    var canRedoEdit: Bool { annotations.canRedo || !imageRedoStack.isEmpty }
    var canUndoSplit: Bool { !splitUndoStack.isEmpty }
    var canRedoSplit: Bool { !splitRedoStack.isEmpty }

    init(
        asset: CapturedImageAsset,
        initialTab: LongImageStudioInitialTab,
        settingsStore: SettingsStore
    ) {
        self.originalAsset = asset
        self.settingsStore = settingsStore
        self.activeTab = initialTab
        self.workingCGImage = asset.cgImage
        self.workingNSImage = asset.makeNSImage()

        // Default to vertical split for wide images, horizontal split for tall images
        let defaultDirection: ImageSplitDirection = asset.cgImage.width > Int(Double(asset.cgImage.height) * 1.4)
            ? .vertical
            : .horizontal
        let initialSpec = ImageSplitSpec(
            direction: defaultDirection,
            splitType: .smart,
            overlapPx: 0,
            pieceCount: 2,
            exactSize: 50,
            exactUnit: .percent,
            gridRows: 2,
            gridCols: 2
        )
        self.splitSpec = initialSpec
        self.splitPlan = ImageSplitter.computePlan(for: asset.cgImage, spec: initialSpec)
    }

    // MARK: - Edit Operations

    func compositeCurrentCGImage() -> CGImage {
        let base = workingCGImage
        guard !annotations.elements.isEmpty else { return base }
        let logical = CGSize(
            width: CGFloat(base.width) / max(1.0, originalAsset.backingScaleFactor),
            height: CGFloat(base.height) / max(1.0, originalAsset.backingScaleFactor)
        )
        return annotationRenderer.renderComposite(
            baseImage: base,
            logicalSize: logical,
            document: annotations
        ) ?? base
    }

    func makeExportAsset() -> CapturedImageAsset {
        let cg = compositeCurrentCGImage()
        let scale = max(1.0, originalAsset.backingScaleFactor)
        return CapturedImageAsset(
            cgImage: cg,
            logicalSize: CGSize(width: CGFloat(cg.width) / scale, height: CGFloat(cg.height) / scale),
            backingScaleFactor: scale,
            region: originalAsset.region,
            sourceTitle: originalAsset.sourceTitle
        )
    }

    func rotate(clockwise: Bool) {
        commitAnnotationsToWorkingImageIfNeeded()
        let turns = clockwise ? 1 : 3
        guard let transformed = ImageSplitter.transformImage(workingCGImage, rotateQuarterTurns: turns) else { return }
        pushWorkingImage(transformed)
    }

    func flip(horizontal: Bool) {
        commitAnnotationsToWorkingImageIfNeeded()
        guard let transformed = ImageSplitter.transformImage(
            workingCGImage,
            flipHorizontal: horizontal,
            flipVertical: !horizontal
        ) else { return }
        pushWorkingImage(transformed)
    }

    func applyCrop() {
        commitAnnotationsToWorkingImageIfNeeded()
        guard let cropped = ImageSplitter.transformImage(workingCGImage, cropNormalizedRect: cropNormalizedRect) else { return }
        pushWorkingImage(cropped)
        isCropping = false
        cropNormalizedRect = CGRect(x: 0.08, y: 0.08, width: 0.84, height: 0.84)
    }

    func undoEdit() {
        if annotations.canUndo {
            annotations.undo()
            objectWillChange.send()
        } else if let previous = imageHistory.popLast() {
            imageRedoStack.append(workingCGImage)
            setWorkingImage(previous)
        }
    }

    func redoEdit() {
        if annotations.canRedo {
            annotations.redo()
            objectWillChange.send()
        } else if let next = imageRedoStack.popLast() {
            imageHistory.append(workingCGImage)
            setWorkingImage(next)
        }
    }

    func resetToOriginal() {
        annotations.clearAll()
        imageHistory.removeAll()
        imageRedoStack.removeAll()
        isCropping = false
        setWorkingImage(originalAsset.cgImage)
    }

    func addAnnotation(_ element: AnnotationElement) {
        annotations.addElement(element, recordUndo: true, autoSelectIfEditable: false)
        objectWillChange.send()
    }

    func addStepMarker(at logicalPoint: CGPoint) {
        let style = AnnotationStyle(
            color: AnnotationRGBA(hex: strokeColorHex),
            opacity: 1.0,
            lineWidth: strokeWidth,
            fontSize: 18
        )
        annotations.addStepCounter(at: logicalPoint, style: style)
        objectWillChange.send()
    }

    func eraseAnnotation(nearImagePoint pt: CGPoint) {
        if annotations.eraseWholeObject(at: pt, tolerance: 12, recordUndo: true) != nil {
            objectWillChange.send()
        }
    }

    func commitPendingText() {
        guard let normPt = pendingTextPointNormalized else { return }
        let trimmed = pendingTextInput.trimmingCharacters(in: .whitespacesAndNewlines)
        pendingTextPointNormalized = nil
        pendingTextInput = ""
        guard !trimmed.isEmpty else { return }

        let scale = max(1.0, originalAsset.backingScaleFactor)
        let logicalW = CGFloat(workingCGImage.width) / scale
        let logicalH = CGFloat(workingCGImage.height) / scale
        let pt = CGPoint(x: normPt.x * logicalW, y: normPt.y * logicalH)
        let element = AnnotationElement(
            payload: .text(content: trimmed, origin: pt, fontSize: 18, textStyle: AnnotationTextStyle()),
            color: AnnotationRGBA(hex: strokeColorHex),
            opacity: 1.0,
            lineWidth: strokeWidth
        )
        addAnnotation(element)
    }

    func syncWorkingImageForSplitTab() {
        commitAnnotationsToWorkingImageIfNeeded()
        recomputeSplitPlan()
    }

    private func commitAnnotationsToWorkingImageIfNeeded() {
        guard !annotations.elements.isEmpty else { return }
        let merged = compositeCurrentCGImage()
        imageHistory.append(workingCGImage)
        imageRedoStack.removeAll()
        annotations.clearAll()
        setWorkingImage(merged)
    }

    private func pushWorkingImage(_ newImage: CGImage) {
        imageHistory.append(workingCGImage)
        imageRedoStack.removeAll()
        setWorkingImage(newImage)
    }

    private func setWorkingImage(_ newImage: CGImage) {
        workingCGImage = newImage
        let scale = max(1.0, originalAsset.backingScaleFactor)
        workingNSImage = NSImage(
            cgImage: newImage,
            size: NSSize(width: CGFloat(newImage.width) / scale, height: CGFloat(newImage.height) / scale)
        )
        // Clear manual cuts if dimensions changed
        splitSpec.manualVerticalCuts = nil
        splitSpec.manualHorizontalCuts = nil
        recomputeSplitPlan()
    }

    // MARK: - Split Operations

    func updateSplitSpec(_ mutate: (inout ImageSplitSpec) -> Void, recordUndo: Bool = true) {
        if recordUndo {
            splitUndoStack.append(splitSpec)
            if splitUndoStack.count > 40 { splitUndoStack.removeFirst() }
            splitRedoStack.removeAll()
        }
        mutate(&splitSpec)
    }

    func updateManualCut(isVertical: Bool, index: Int, newPixelPosition: Int) {
        var cuts = isVertical ? splitPlan.verticalCuts : splitPlan.horizontalCuts
        guard cuts.indices.contains(index) else { return }
        let limit = isVertical ? workingCGImage.width : workingCGImage.height
        let minPos = (index > 0 ? cuts[index - 1] + 16 : 16)
        let maxPos = (index + 1 < cuts.count ? cuts[index + 1] - 16 : limit - 16)
        guard minPos <= maxPos else { return }
        cuts[index] = max(minPos, min(maxPos, newPixelPosition))

        if isVertical {
            splitSpec.manualVerticalCuts = cuts
        } else {
            splitSpec.manualHorizontalCuts = cuts
        }
    }

    func pushSplitUndoCheckpoint() {
        splitUndoStack.append(splitSpec)
        if splitUndoStack.count > 40 { splitUndoStack.removeFirst() }
        splitRedoStack.removeAll()
    }

    func undoSplit() {
        guard let prev = splitUndoStack.popLast() else { return }
        splitRedoStack.append(splitSpec)
        splitSpec = prev
    }

    func redoSplit() {
        guard let next = splitRedoStack.popLast() else { return }
        splitUndoStack.append(splitSpec)
        splitSpec = next
    }

    func resetSplitCuts() {
        updateSplitSpec { spec in
            spec.manualVerticalCuts = nil
            spec.manualHorizontalCuts = nil
            spec.overlapPx = 0
        }
    }

    private func recomputeSplitPlan() {
        splitPlan = ImageSplitter.computePlan(for: workingCGImage, spec: splitSpec)
    }

    // MARK: - Split Export (All Images & Multi-Page PDF)

    func exportSplitPDF() {
        let currentImage = compositeCurrentCGImage()
        let plan = ImageSplitter.computePlan(for: currentImage, spec: splitSpec)
        let tiles = ImageSplitter.cropTiles(from: currentImage, plan: plan)
        guard let pdfData = ImageSplitter.makePDFData(
            from: tiles,
            backingScaleFactor: max(1.0, originalAsset.backingScaleFactor)
        ) else {
            ToastHUD.shared.show(
                L10n.text("PDF 生成失败", "Failed to generate PDF", language: lang),
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "ScreenMind_split_\(Self.timestampString()).pdf"
        panel.directoryURL = settingsStore.settings.directoryURL(for: .screenshot)
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try pdfData.write(to: url, options: .atomic)
            ToastHUD.shared.show(
                L10n.text("已导出 \(tiles.count) 页 PDF", "Exported \(tiles.count)-page PDF", language: lang),
                systemImage: "doc.richtext",
                palette: palette
            )
        } catch {
            ToastHUD.shared.show(
                error.localizedDescription,
                systemImage: "exclamationmark.triangle",
                palette: palette
            )
        }
    }

    func exportAllSplitImages() {
        let currentImage = compositeCurrentCGImage()
        let plan = ImageSplitter.computePlan(for: currentImage, spec: splitSpec)
        let tiles = ImageSplitter.cropTiles(from: currentImage, plan: plan)
        guard !tiles.isEmpty else { return }

        let openPanel = NSOpenPanel()
        openPanel.canChooseFiles = false
        openPanel.canChooseDirectories = true
        openPanel.canCreateDirectories = true
        openPanel.directoryURL = settingsStore.settings.directoryURL(for: .screenshot)
        openPanel.prompt = L10n.text("保存到此文件夹", "Save Here", language: lang)
        guard openPanel.runModal() == .OK, let folderURL = openPanel.url else { return }

        let stamp = Self.timestampString()
        var savedCount = 0
        for (idx, tileCG) in tiles.enumerated() {
            let fileURL = folderURL.appendingPathComponent(String(format: "ScreenMind_%@_%02d.png", stamp, idx + 1))
            if let png = Self.encodePNG(tileCG) {
                do {
                    try png.write(to: fileURL, options: .atomic)
                    savedCount += 1
                } catch {
                    AppLogger.capture.error("Failed to save split tile \(idx + 1): \(error.localizedDescription, privacy: .public)")
                }
            }
        }

        ToastHUD.shared.show(
            L10n.text("已保存 \(savedCount) 张分割图像", "Saved \(savedCount) split images", language: lang),
            systemImage: "square.and.arrow.down.on.square",
            palette: palette
        )
    }

    private static func encodePNG(_ cgImage: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        return CGImageDestinationFinalize(dest) ? (data as Data) : nil
    }

    private static func timestampString() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd_HHmmss"
        return f.string(from: Date())
    }
}
