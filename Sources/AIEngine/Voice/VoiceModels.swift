import Foundation
import ScreenMindCore

/// Metadata describing an available macOS microphone input device.
public struct AudioInputDeviceInfo: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let isDefault: Bool

    public init(id: String, name: String, isDefault: Bool = false) {
        self.id = id
        self.name = name
        self.isDefault = isDefault
    }
}

/// Lifecycle state of an interactive voice input session.
public enum VoiceInputState: Equatable, Sendable {
    case idle
    case requestingPermission
    case listening(startedAt: Date)
    case transcribing
    case error(String)

    public var isListening: Bool {
        if case .listening = self { return true }
        return false
    }

    public var isBusy: Bool {
        switch self {
        case .requestingPermission, .listening, .transcribing:
            return true
        case .idle, .error:
            return false
        }
    }
}

/// Runtime snapshot of user voice preferences & resolved Keychain credentials.
public struct VoiceTranscriptionConfig: Equatable, Sendable {
    public let engine: VoiceInputEngineKind
    public let localeID: String
    public let preferOnDevice: Bool
    public let autoSendAfterRecognition: Bool
    public let autoStopSilenceSeconds: Double
    public let preferredMicrophoneUID: String?
    public let whisperBaseURL: String
    public let whisperModelName: String
    public let whisperAPIKey: String?

    public init(
        engine: VoiceInputEngineKind,
        localeID: String,
        preferOnDevice: Bool,
        autoSendAfterRecognition: Bool,
        autoStopSilenceSeconds: Double,
        preferredMicrophoneUID: String?,
        whisperBaseURL: String,
        whisperModelName: String,
        whisperAPIKey: String?
    ) {
        self.engine = engine
        self.localeID = localeID
        self.preferOnDevice = preferOnDevice
        self.autoSendAfterRecognition = autoSendAfterRecognition
        self.autoStopSilenceSeconds = autoStopSilenceSeconds
        self.preferredMicrophoneUID = preferredMicrophoneUID
        self.whisperBaseURL = whisperBaseURL
        self.whisperModelName = whisperModelName
        self.whisperAPIKey = whisperAPIKey
    }

    /// Resolves voice configuration from `AppSettings` and `KeychainStore` without ever persisting secrets to disk.
    /// Offline Apple Speech never touches macOS Keychain.
    public static func resolve(settings: AppSettings, keychain: KeychainStore) -> VoiceTranscriptionConfig {
        let baseURL: String
        let apiKey: String?

        if settings.voiceInputEngine != .openAIWhisper {
            baseURL = settings.voiceWhisperBaseURL
            apiKey = nil
        } else if settings.voiceWhisperReuseAIProvider {
            let providerID = settings.defaultAIProviderID
            let resolvedURL = settings.resolvedBaseURL(for: providerID)
            baseURL = resolvedURL.isEmpty ? settings.voiceWhisperBaseURL : resolvedURL
            do {
                apiKey = try keychain.read(for: .aiProviderAPIKey(providerID: providerID))
            } catch {
                AppLogger.ai.error("Failed reading AI provider API key for Whisper reuse: \(error.localizedDescription, privacy: .public)")
                apiKey = nil
            }
        } else {
            baseURL = settings.voiceWhisperBaseURL
            do {
                apiKey = try keychain.read(for: .voiceAPIKey)
            } catch {
                AppLogger.ai.error("Failed reading dedicated voice API key from Keychain: \(error.localizedDescription, privacy: .public)")
                apiKey = nil
            }
        }

        let trimmedModel = settings.voiceWhisperModelName.trimmingCharacters(in: .whitespacesAndNewlines)
        return VoiceTranscriptionConfig(
            engine: settings.voiceInputEngine,
            localeID: settings.voiceInputLocaleID,
            preferOnDevice: settings.voicePreferOnDevice,
            autoSendAfterRecognition: settings.voiceAutoSendAfterRecognition,
            autoStopSilenceSeconds: settings.voiceAutoStopSilenceSeconds,
            preferredMicrophoneUID: settings.voicePreferredMicrophoneUID,
            whisperBaseURL: baseURL,
            whisperModelName: trimmedModel.isEmpty ? "whisper-1" : trimmedModel,
            whisperAPIKey: apiKey
        )
    }
}

/// Pure text merger that appends spoken recognition output cleanly onto an existing composer draft.
public enum VoiceTextMerger {
    public static func merge(existingDraft: String, spokenText: String) -> String {
        let trimmedSpoken = spokenText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedSpoken.isEmpty else { return existingDraft }

        let trimmedExisting = existingDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedExisting.isEmpty else { return trimmedSpoken }

        if existingDraft.last?.isWhitespace == true || existingDraft.last?.isNewline == true {
            return existingDraft + trimmedSpoken
        }

        if let lastChar = existingDraft.last, let firstChar = trimmedSpoken.first,
           shouldJoinWithoutSpace(left: lastChar, right: firstChar) {
            return existingDraft + trimmedSpoken
        }

        return existingDraft + " " + trimmedSpoken
    }

    private static func shouldJoinWithoutSpace(left: Character, right: Character) -> Bool {
        isCJKOrFullWidth(left) || isCJKOrFullWidth(right)
    }

    private static func isCJKOrFullWidth(_ character: Character) -> Bool {
        for scalar in character.unicodeScalars {
            switch scalar.value {
            case 0x3000...0x303F, // CJK punctuation
                 0x3040...0x30FF, // Hiragana / Katakana
                 0x3400...0x4DBF, // CJK Extension A
                 0x4E00...0x9FFF, // CJK Unified Ideographs
                 0xAC00...0xD7AF, // Hangul Syllables
                 0xFF00...0xFFEF: // Fullwidth forms
                return true
            default:
                continue
            }
        }
        return false
    }
}

/// Pure silence detector that triggers auto-stop only after actual speech has occurred
/// and stayed below `speechThreshold` for at least `silenceTimeoutSeconds`.
public struct SilenceAutoStopTracker: Equatable, Sendable {
    public let silenceTimeoutSeconds: TimeInterval
    public let speechThreshold: Float
    public private(set) var hasDetectedSpeech: Bool = false
    public private(set) var lastActiveTimestamp: TimeInterval?

    public init(silenceTimeoutSeconds: TimeInterval, speechThreshold: Float = 0.04) {
        self.silenceTimeoutSeconds = silenceTimeoutSeconds
        self.speechThreshold = speechThreshold
    }

    /// Records a normalized audio level (`0...1`) at `timestamp` and returns `true` if recording should auto-stop.
    public mutating func recordSample(level: Float, timestamp: TimeInterval) -> Bool {
        guard silenceTimeoutSeconds > 0 else { return false }

        if level >= speechThreshold {
            hasDetectedSpeech = true
            lastActiveTimestamp = timestamp
            return false
        }

        guard hasDetectedSpeech, let lastActive = lastActiveTimestamp else {
            return false
        }

        return (timestamp - lastActive) >= silenceTimeoutSeconds
    }

    public mutating func markSpeechActivity(timestamp: TimeInterval) {
        hasDetectedSpeech = true
        lastActiveTimestamp = timestamp
    }

    public mutating func reset() {
        hasDetectedSpeech = false
        lastActiveTimestamp = nil
    }
}
