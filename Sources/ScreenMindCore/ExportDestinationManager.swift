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

    /// Formats the localized `NSSavePanel` title with clean CJK-ASCII spacing (e.g. `"选择录屏与 GIF 保存位置"`).
    public static func localizedSavePanelTitle(for category: ExportCategory, language: AppLanguage) -> String {
        let categoryName = category.localizedDisplayName(for: language)
        let zhGap = (categoryName.last?.isASCII == true) ? " " : ""
        return L10n.text("选择\(categoryName)\(zhGap)保存位置", "Choose Save Location for \(categoryName)", language: language)
    }

    /// Formats the localized `NSOpenPanel` title for choosing a default export folder.
    public static func localizedDefaultFolderTitle(for category: ExportCategory, language: AppLanguage) -> String {
        let categoryName = category.localizedDisplayName(for: language)
        let zhGap = (categoryName.last?.isASCII == true) ? " " : ""
        return L10n.text("自定义\(categoryName)\(zhGap)默认保存路径", "Choose Default Folder for \(categoryName)", language: language)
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
            let lang = settings.language
            let panel = NSSavePanel()
            panel.title = Self.localizedSavePanelTitle(for: category, language: lang)
            panel.prompt = L10n.text("存储", "Save", language: lang)
            panel.canCreateDirectories = true
            panel.directoryURL = defaultDir
            panel.nameFieldStringValue = suggestedFileName
            panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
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
        let lang = currentSettings.language
        let panel = NSOpenPanel()
        panel.title = Self.localizedDefaultFolderTitle(for: category, language: lang)
        panel.prompt = L10n.text("选择此文件夹", "Choose Folder", language: lang)
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = currentSettings.directoryURL(for: category)
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 2)
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }
}
