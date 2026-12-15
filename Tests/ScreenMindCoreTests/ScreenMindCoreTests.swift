import Foundation
import ScreenMindCore
import Testing

@Suite("ScreenMindCore Extensions & Settings")
struct ScreenMindCoreTests {
    @Test("Default hotkey actions match finalized 8 Carbon hotkeys")
    func defaultHotkeyActions() {
        #expect(HotkeyAction.allCases.count == 8)
        #expect(HotkeyAction.captureArea.defaultShortcutDescription == "⇧⌘A")
        #expect(HotkeyAction.ocrArea.defaultShortcutDescription == "⇧⌘O")
        #expect(HotkeyAction.askActiveWindow.defaultShortcutDescription == "⌥⌘A")
        #expect(HotkeyAction.togglePins.defaultShortcutDescription == "⌥⌘P")
        #expect(HotkeyAction.repeatLastCapture.defaultShortcutDescription == "⌃⇧⌘A")
        #expect(HotkeyAction.colorPicker.defaultShortcutDescription == "⌃⌘C")
    }

    @Test("Build configuration isolates local LocalProxy defaults to DEBUG only (ADR-0004)")
    func buildIsolatedLocalProxyDefaults() {
        let settings = AppSettings()
        #if DEBUG
        #expect(settings.customAIBaseURL == "http://127.0.0.1:8000/v1")
        #expect(settings.defaultAIModelName == "openai/gpt-4o")
        #else
        #expect(settings.customAIBaseURL.isEmpty)
        #expect(settings.defaultAIModelName.isEmpty)
        #endif
    }

    @Test("Legacy persisted AppSettings JSON without new Sub-PRD 03 keys decodes with safe defaults")
    func legacySettingsDecodeCompatibility() throws {
        let legacyJSON = """
        {
          "theme": "citrus_frost",
          "defaultAIProviderID": "claude",
          "defaultAIModelName": "claude-3-7-sonnet-latest",
          "customAIBaseURL": "https://api.anthropic.com",
          "autoCopyAfterOCR": false
        }
        """
        let decoded = try JSONDecoder().decode(AppSettings.self, from: Data(legacyJSON.utf8))
        #expect(decoded.theme == .citrusFrost)
        #expect(decoded.defaultAIProviderID == "claude")
        #expect(decoded.defaultAIModelName == "claude-3-7-sonnet-latest")
        #expect(decoded.autoCopyAfterOCR == false)
        #expect(decoded.splitWindowRatio == 0.5)
        #expect(decoded.splitWindowWidth == 1080)
        #expect(decoded.customSearchEngines.isEmpty)
        #expect(decoded.searxngBaseURL == "http://127.0.0.1:8080")
    }

    @Test("Keychain secret key names isolate MCP tokens and per-variable env secrets")
    func secretKeyNamespaces() {
        #expect(SecretKey.aiProviderAPIKey(providerID: "openAICompatible").accountName == "ai.provider.openAICompatible")
        #expect(SecretKey.mcpToken(serverName: "github").accountName == "mcp.server.github")
        #expect(SecretKey.mcpEnvSecret(serverName: "github", keyName: "GITHUB_TOKEN").accountName == "mcp.server.github.env.GITHUB_TOKEN")
    }

    @Test("Domain errors produce actionable Chinese descriptions for AI and MCP failures")
    func domainErrorMessages() {
        let missing = ScreenMindError.aiConfigurationMissing("未配置 API Key")
        #expect(missing.errorDescription?.contains("未配置") == true)
        #expect(missing.recoverySuggestion != nil)

        let mcpErr = ScreenMindError.mcpToolExecutionFailed("权限被拒绝")
        #expect(mcpErr.errorDescription?.contains("MCP") == true)
    }
}
