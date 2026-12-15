import Foundation

/// Unified domain errors mapped to human-readable Chinese messages in the UI layer.
public enum ScreenMindError: Error, LocalizedError, Sendable, Equatable {
    case permissionDenied(SystemPermissionKind)
    case captureFailed(String)
    case exportFailed(String)
    case invalidImageData
    case noLastCaptureRegion
    case storageError(String)
    case unsupportedOperation(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied(.screenRecording):
            return "尚未授予「屏幕录制」权限，无法捕获屏幕或窗口画面。"
        case .permissionDenied(.accessibility):
            return "尚未授予「辅助功能」权限，无法执行自动粘贴或全局事件模拟。"
        case .permissionDenied(.microphone):
            return "尚未授予「麦克风」权限，无法录制人声音轨。"
        case let .captureFailed(detail):
            return "屏幕捕获失败：\(detail)"
        case let .exportFailed(detail):
            return "导出保存失败：\(detail)"
        case .invalidImageData:
            return "图像数据无效或编码失败。"
        case .noLastCaptureRegion:
            return "暂无历史截图选区记录，请先使用 ⇧⌘A 框选一次区域。"
        case let .storageError(detail):
            return "本地存储读写异常：\(detail)"
        case let .unsupportedOperation(detail):
            return detail
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .permissionDenied(.screenRecording):
            return "请前往「系统设置 → 隐私与安全性 → 屏幕录制」勾选 ScreenMind 后重试。"
        case .permissionDenied(.accessibility):
            return "请前往「系统设置 → 隐私与安全性 → 辅助功能」勾选 ScreenMind。"
        case .permissionDenied(.microphone):
            return "请前往「系统设置 → 隐私与安全性 → 麦克风」勾选 ScreenMind。"
        default:
            return nil
        }
    }
}
