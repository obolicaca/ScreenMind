import AppKit
import Foundation
import UniformTypeIdentifiers

/// Unified dual-mode local export manager shared by OCR, Screenshot/Pin, Recording, and Settings.
/// Supports both:
/// 1. Direct save into default/customized directory (with automatic directory creation);
/// 2. Interactive macOS native `NSSavePanel` / `NSOpenPanel` path picker.
@MainActor
public struct ExportDestinationManager {
    private let fileManager: FileManager

    public init(fileManager: FileManager = .default) {
        self.fileManager = fileManager
    }

    /// Resolves a local file URL according to either the global save mode or an explicit override.
    public func resolveExportFileURL(
        category: ExportCategory,
        suggestedFileName: String,
        allowedContentTypes: [UTType] = [],
        settings: AppSettings,
        overrideMode: ExportSaveMode? = nil
    ) throws -> URL? {
        let effectiveMode = overrideMode ?? settings.exportSaveMode
        let defaultDir = settings.directoryURL(for: category)

        switch effectiveMode {
        case .defaultDirectory:
            try fileManager.createDirectory(at: defaultDir, withIntermediateDirectories: true)
            return defaultDir.appendingPathComponent(suggestedFileName)

        case .askEveryTime:
            try? fileManager.createDirectory(at: defaultDir, withIntermediateDirectories: true)
            let panel = NSSavePanel()
            panel.title = "选择\(category.displayName)保存位置"
            panel.prompt = "存储"
            panel.canCreateDirectories = true
            panel.directoryURL = defaultDir
            panel.nameFieldStringValue = suggestedFileName
            if !allowedContentTypes.isEmpty {
                panel.allowedContentTypes = allowedContentTypes
            }
            NSApp.activate(ignoringOtherApps: true)
            return panel.runModal() == .OK ? panel.url : nil
        }
    }

    /// Presents native macOS `NSOpenPanel` so the user can pick a custom default directory.
    public func pickDefaultDirectory(
        for category: ExportCategory,
        currentSettings: AppSettings
    ) -> URL? {
        let panel = NSOpenPanel()
        panel.title = "自定义\(category.displayName)默认保存路径"
        panel.prompt = "选择此文件夹"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = currentSettings.directoryURL(for: category)
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
