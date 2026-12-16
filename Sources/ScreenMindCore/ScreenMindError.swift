import Foundation

/// Unified domain errors mapped to human-readable Chinese messages in the UI layer.
public enum ScreenMindError: Error, LocalizedError, Sendable, Equatable {
    case permissionDenied(SystemPermissionKind)
    case captureFailed(String)
    case exportFailed(String)
    case invalidImageData
    case noLastCaptureRegion
    case storageError(String)
    case ocrFailed(String)
    case aiConfigurationMissing(String)
    case aiNetworkFailed(String)
    case aiStreamParseFailed(String)
    case webSearchFailed(String)
    case mcpConnectionFailed(String)
    case mcpToolExecutionFailed(String)
    case voiceInputFailed(String)
    case unsupportedOperation(String)

    public var errorDescription: String? {
        switch self {
        case .permissionDenied(.screenRecording):
            return "尚未授予「屏幕录制」权限，无法捕获屏幕或窗口画面。"
        case .permissionDenied(.accessibility):
            return "尚未授予「辅助功能」权限，无法执行自动粘贴或全局事件模拟。"
        case .permissionDenied(.microphone):
            return "尚未授予「麦克风」权限，无法录制语音或人声音轨。"
        case .permissionDenied(.speechRecognition):
            return "尚未授予「语音识别」权限，无法使用 Apple 原生实时语音转文字。"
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
        case let .ocrFailed(detail):
            return "本地 OCR 识别失败：\(detail)"
        case let .aiConfigurationMissing(detail):
            return "AI 模型配置不完整：\(detail)"
        case let .aiNetworkFailed(detail):
            return "AI 接口请求失败：\(detail)"
        case let .aiStreamParseFailed(detail):
            return "AI 流式响应解析失败：\(detail)"
        case let .webSearchFailed(detail):
            return "联网检索失败：\(detail)"
        case let .mcpConnectionFailed(detail):
            return "MCP 服务连接失败：\(detail)"
        case let .mcpToolExecutionFailed(detail):
            return "MCP 工具执行失败：\(detail)"
        case let .voiceInputFailed(detail):
            return "语音识别失败：\(detail)"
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
        case .permissionDenied(.speechRecognition):
            return "请前往「系统设置 → 隐私与安全性 → 语音识别」勾选 ScreenMind，或在「偏好设置 → 语音输入」切换为云端 Whisper 模式。"
        case .voiceInputFailed:
            return "请检查麦克风输入设备、语音识别权限或 Whisper 接口配置后重试。"
        case .aiConfigurationMissing:
            return "请前往「偏好设置 → 大模型」配置服务商 Base URL、模型名称与 Keychain API Key。"
        case .aiNetworkFailed:
            #if DEBUG
            return "请检查网络连接、代理端口（如本机 LocalProxy / Ollama 是否已启动）或 API Key 权限。"
            #else
            return "请检查网络连接、自定义 Base URL、本地模型服务（如 Ollama / LM Studio）或 API Key 权限。"
            #endif
        case .webSearchFailed:
            return "请前往「偏好设置 → 搜索与联网」检查检索服务 API Key 或服务地址。"
        case .mcpConnectionFailed:
            return "请前往「偏好设置 → MCP 扩展」检查命令路径、环境变量或服务地址后重新连接。"
        default:
            return nil
        }
    }
}
