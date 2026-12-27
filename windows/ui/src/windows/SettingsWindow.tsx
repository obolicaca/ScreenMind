import React, { useEffect, useState } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { BrandLogo, MenuBarGlyph, WindowBrandBadge } from '../shared/BrandLogo';
import {
  PrimaryButton,
  SecondaryButton,
  SettingsCard,
  SettingsDivider,
  SettingsPaneHeader,
  SettingsRow,
  SettingsSectionLabel,
  SettingsSegmentedControl,
  ThemedSwitch,
} from '../shared/components';
import { SfIcon } from '../shared/Icons';
import { HOTKEY_SPECS, SETTINGS_TABS, UNIFIED_WEB_ENGINES, t, type UnifiedWebEngine } from '../shared/i18n';
import {
  CompactPopover,
  emitToast,
  handleTitlebarDoubleClick,
  handleTitlebarMouseDown,
  ThemedCombobox,
  ThemedSelect,
  WindowCaptionControls,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent, syncWindowMinSize, type WindowsCapabilities } from '../shared/tauriBridge';
import {
  ALL_LOGOS,
  ALL_THEMES,
  type AppLanguageId,
  type AppLogoStyleId,
  type AppThemeId,
  type ThemeMeta,
} from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

export interface SettingsState {
  theme: AppThemeId;
  logo: AppLogoStyleId;
  lang: AppLanguageId;
  syncIconWithTheme: boolean;
  launchAtLogin: boolean;
  rememberWindowGeometry: boolean;
  aiProvider: string;
  aiBaseUrl: string;
  aiModel: string;
  providerBaseUrls?: Record<string, string>;
  providerDefaultModels?: Record<string, string>;
  providerFetchedModels?: Record<string, string[]>;
  aiStreaming: boolean;
  activeWindowFrontmostOnly: boolean;
  ocrEngine: 'windows_media_ocr' | 'onnx_offline';
  onnxInstalled: boolean;
  autoCopyAfterOcr: boolean;
  mergeOcrLineBreaks: boolean;
  vlmModel?: string;
  translateStyle: string;
  translateTarget: string;
  confirmBeforeWriteMcp: boolean;
  defaultWebSearch?: boolean;
  chineseVerticalRouting: boolean;
  includeCitations: boolean;
  searxngBaseUrl?: string;
  unifiedSearchEngines?: {
    id: string;
    nameZh: string;
    nameEn: string;
    host: string;
    kind: string;
    enabled: boolean;
    urlTemplate: string;
    modelName: string;
    mcpToolName: string;
    whenHint?: string;
    extractScript?: string;
  }[];
  splitWindowRatio?: number;
  voiceEngine: 'windows_speech' | 'openai_whisper';
  voiceLocale: string;
  voicePreferOffline?: boolean;
  voiceSilenceSecs: number;
  voiceAutoSend: boolean;
  voiceMicId?: string;
  voiceWhisperReuseKey?: boolean;
  voiceWhisperBaseUrl?: string;
  voiceWhisperModel?: string;
  completePinAndCopy: boolean;
  maskStyle: 'frosted_gaussian' | 'pixel_mosaic';
  pinSpaceInlineEdit: boolean;
  clipboardInitialLayout: 'slim_list' | 'split_preview';
  clipboardSingleClickPaste: boolean;
  clipboardBgImageOcr: boolean;
  clipboardSortOrder: 'added_time' | 'recent_used';
  clipboardRetentionDays: number;
  clipboardMaxItems: number;
  ignoredApps: string[];
  captureSystemAudio: boolean;
  recordingFps: 30 | 60;
  defaultRecordingFormat?: string;
  exportSaveMode: 'default_directory' | 'ask_every_time';
  customHotkeys?: Record<string, string>;
}

const PROVIDER_DEFAULT_URLS: Record<string, string> = {
  openAICompatible: '',
  openAI: 'https://api.openai.com/v1',
  claude: 'https://api.anthropic.com',
  gemini: 'https://generativelanguage.googleapis.com',
  ollama: 'http://127.0.0.1:11434',
  lmStudio: 'http://127.0.0.1:1234/v1',
};

const PROVIDER_DEFAULT_MODELS: Record<string, string> = {
  openAICompatible: '',
  openAI: 'gpt-4o',
  claude: 'claude-3-7-sonnet-latest',
  gemini: 'gemini-2.5-flash',
  ollama: 'llama3.2',
  lmStudio: '',
};

const TAB_SF_ICONS: Record<string, string> = {
  appearance: 'sun.max',
  models: 'cpu',
  mcp: 'point.3.connected.trianglepath.dotted',
  ocr: 'text.viewfinder',
  search: 'magnifyingglass',
  voice: 'waveform.and.mic',
  capture: 'record.circle',
  clipboard: 'clipboard',
  hotkeys: 'keyboard',
  about: 'info.circle',
  permissions: 'checkmark.shield',
};

const ThemeMiniCard: React.FC<{
  meta: ThemeMeta;
  isSelected: boolean;
  lang: AppLanguageId;
  onSelect: () => void;
}> = ({ meta, isSelected, lang, onSelect }) => {
  const dots = (
    <span style={{ display: 'inline-flex', gap: 3 }}>
      <i style={{ width: 5, height: 5, borderRadius: '50%', background: '#ff5f57' }} />
      <i style={{ width: 5, height: 5, borderRadius: '50%', background: '#febc2e' }} />
      <i style={{ width: 5, height: 5, borderRadius: '50%', background: '#28c840' }} />
    </span>
  );

  const preview =
    meta.id === 'liquid_crystal' ? (
      <div
        style={{
          height: 52,
          borderRadius: 7.5,
          padding: 6,
          background: 'linear-gradient(135deg,#B7C6BC 0%,#7C9389 55%,#5C736B 100%)',
          border: '1.2px solid rgba(255,255,255,0.84)',
          display: 'flex',
          flexDirection: 'column',
          justifyContent: 'space-between',
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
          {dots}
          <span
            style={{
              fontSize: 8.5,
              fontWeight: 600,
              padding: '1.5px 5px',
              borderRadius: 999,
              background: 'rgba(255,255,255,0.22)',
              color: '#fff',
              border: '0.6px solid rgba(255,255,255,0.45)',
            }}
          >
            {t(lang, meta.tagZh, meta.tagEn)}
          </span>
        </div>
        <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 4 }}>
          <div style={{ height: 18, borderRadius: 4.5, background: 'rgba(255,255,255,0.16)', border: '0.9px solid rgba(76,194,255,0.88)' }} />
          <div style={{ height: 18, borderRadius: 4.5, background: 'rgba(20,34,30,0.34)', border: '0.8px solid rgba(255,255,255,0.34)' }} />
        </div>
      </div>
    ) : (() => {
      const cfg = {
        apple_monochrome: { bg: '#F5F5F7', b: '0.85px solid rgba(0,0,0,0.08)', pb: 'rgba(29,29,31,0.09)', pt: '#1D1D1F' },
        citrus_frost: { bg: '#FAF5F0', b: '0.85px solid rgba(234,88,12,0.18)', pb: '#FDECE2', pt: '#EA580C' },
        mist_frosted: { bg: 'linear-gradient(135deg,#EDF4F2 0%,#DCE8EE 100%)', b: '0.85px solid rgba(255,255,255,0.90)', pb: 'rgba(10,132,255,0.14)', pt: '#0A84FF' },
        obsidian_smoked: { bg: 'linear-gradient(135deg,#1B2838 0%,#111827 100%)', b: '0.85px solid rgba(255,255,255,0.26)', pb: 'rgba(56,189,248,0.22)', pt: '#38BDF8' },
        sakura_mist: { bg: 'linear-gradient(135deg,#FFF1F6 0%,#FFE0EC 55%,#F9C8DC 100%)', b: '0.85px solid rgba(255,255,255,0.94)', pb: 'rgba(242,139,176,0.28)', pt: '#A83862' },
      }[meta.id];
      const barBg = meta.isDark ? 'rgba(255,255,255,0.08)' : 'rgba(255,255,255,0.88)';
      const barBorder = meta.isDark ? 'rgba(255,255,255,0.14)' : 'rgba(0,0,0,0.07)';
      return (
        <div
          style={{
            height: 52,
            borderRadius: 7.5,
            padding: 6,
            background: cfg.bg,
            border: cfg.b,
            display: 'flex',
            flexDirection: 'column',
            justifyContent: 'space-between',
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
            {dots}
            <span style={{ fontSize: 8.5, fontWeight: 600, padding: '1.5px 5px', borderRadius: 999, background: cfg.pb, color: cfg.pt }}>
              {t(lang, meta.tagZh, meta.tagEn)}
            </span>
          </div>
          <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
            <div style={{ flex: 1, height: 18, borderRadius: 4.5, background: barBg, border: `1px solid ${barBorder}` }} />
            <div style={{ width: 18, height: 18, borderRadius: 4.5, background: meta.accentHex, flexShrink: 0 }} />
          </div>
        </div>
      );
    })();

  return (
    <button
      type="button"
      onClick={onSelect}
      style={{
        padding: 8,
        borderRadius: 11.5,
        background: 'var(--sm-card-surface)',
        border: isSelected ? '1.8px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
        boxShadow: isSelected ? '0 0 0 3px var(--sm-accent-soft)' : 'none',
        textAlign: 'left',
        display: 'flex',
        flexDirection: 'column',
        gap: 7,
        cursor: 'pointer',
      }}
    >
      {preview}
      <div style={{ display: 'flex', flexDirection: 'column', gap: 2, padding: '0 1px', minWidth: 0 }}>
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 4 }}>
          <span style={{ fontSize: 11.8, fontWeight: 600, color: 'var(--sm-text-primary)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
            {t(lang, meta.nameZh, meta.nameEn)}
          </span>
          {isSelected && (
            <span
              style={{
                width: 15,
                height: 15,
                borderRadius: '50%',
                background: 'var(--sm-accent)',
                color: 'var(--sm-accent-fg)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                flexShrink: 0,
              }}
            >
              <SfIcon name="checkmark" pt={8} />
            </span>
          )}
        </div>
        <div style={{ fontSize: 9.8, color: 'var(--sm-text-tertiary)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
          {t(lang, meta.subtitleZh, meta.subtitleEn)}
        </div>
      </div>
    </button>
  );
};

interface McpServerItem {
  id: string;
  name: string;
  transport: 'streamable-http' | 'sse' | 'stdio';
  endpointOrCommand: string;
  status: 'connected' | 'auth_required' | 'error';
  enabled: boolean;
  lastVerified?: string;
  errorMessage?: string;
  tools: { name: string; desc: string; mutating: boolean; enabled: boolean }[];
}

const DEFAULT_MCP_SERVERS: McpServerItem[] = [];

const DEFAULT_PRIVACY_BLOCKLIST = [
  '1Password.exe',
  '1Password7.exe',
  'Bitwarden.exe',
  'KeePassXC.exe',
  'LastPass.exe',
];

export const SettingsWindow: React.FC<{
  initialTab?: string;
  state: SettingsState;
  onChange: (patch: Partial<SettingsState>) => void;
  hotkeyConflicts?: Record<string, string>;
  embedded?: boolean;
  onBack?: () => void;
  pinned?: boolean;
  onTogglePin?: () => void;
}> = ({ initialTab = 'appearance', state, onChange, hotkeyConflicts = {}, embedded = false, onBack, pinned = false, onTogglePin }) => {
  const [activeTab, setActiveTab] = useState(initialTab);
  const [apiKeyDraft, setApiKeyDraft] = useState('');
  const [showApiKey, setShowApiKey] = useState(false);
  const [hasSavedKey, setHasSavedKey] = useState(false);
  const [fetchedModels, setFetchedModels] = useState<string[]>(['claude-sonnet-4', 'gpt-4.1-mini', 'gemini-2.5-flash', 'qwen3-vl-plus']);
  const [modelActionStatus, setModelActionStatus] = useState('');
  const [busyModels, setBusyModels] = useState<'fetch' | 'test' | 'save' | null>(null);
  const [mcpBusy, setMcpBusy] = useState<string | null>(null);
  const [busyOnnx, setBusyOnnx] = useState(false);

  useEffect(() => {
    if (!embedded && !onBack) {
      void syncWindowMinSize(720, 500, false);
    }
  }, [embedded, onBack]);
  const [onnxInstalledLocal, setOnnxInstalledLocal] = useState(state.onnxInstalled);
  const [standalonePinned, setStandalonePinned] = useState(false);
  const [testingEngineId, setTestingEngineId] = useState<string | null>(null);
  const [pruningClipboard, setPruningClipboard] = useState(false);
  const [refreshingCaps, setRefreshingCaps] = useState(false);

  // MCP sub-modes matching blueprint
  const [mcpSubMode, setMcpSubMode] = useState<'list' | 'add' | 'import_step1' | 'import_step2'>('list');
  const [mcpTransport, setMcpTransport] = useState<'streamable-http' | 'sse' | 'stdio'>('streamable-http');
  const [mcpAuth, setMcpAuth] = useState<'none' | 'bearer' | 'oauth'>('bearer');
  const [mcpBearerDraft, setMcpBearerDraft] = useState('');
  const [mcpServers, setMcpServers] = useState<McpServerItem[]>(DEFAULT_MCP_SERVERS);
  const [mcpExpandedId, setMcpExpandedId] = useState<string | null>('github-mcp');
  const [mcpToolSearchOpen, setMcpToolSearchOpen] = useState(false);
  const [mcpToolQuery, setMcpToolQuery] = useState('');
  const [mcpJsonDraft, setMcpJsonDraft] = useState('');
  const [mcpImportPreview, setMcpImportPreview] = useState<{ name: string; transport: string; endpoint: string; secrets: number }[]>([]);
  const [mcpStatus, setMcpStatus] = useState('');
  const [newMcpName, setNewMcpName] = useState('');
  const [newMcpUrlOrCmd, setNewMcpUrlOrCmd] = useState('');
  const [newMcpArgs, setNewMcpArgs] = useState('');

  // Unified 14-engine Web Search list + inline config drawer & add card
  const [webEngines, setWebEngines] = useState<UnifiedWebEngine[]>(UNIFIED_WEB_ENGINES);
  const [expandedEngineId, setExpandedEngineId] = useState<string | null>(null);
  const [engineApiKeys, setEngineApiKeys] = useState<Record<string, string>>({});
  const [engineHasKey, setEngineHasKey] = useState<Record<string, boolean>>({});
  const [engineDomScripts, setEngineDomScripts] = useState<Record<string, string>>({});
  const [hasWhisperKey, setHasWhisperKey] = useState(false);
  const [searchAddOpen, setSearchAddOpen] = useState(false);
  const [engineMenuId, setEngineMenuId] = useState<string | null>(null);
  const [newEngineName, setNewEngineName] = useState('');
  const [newEngineUrl, setNewEngineUrl] = useState('');
  const [newEngineHint, setNewEngineHint] = useState('');
  const [showWhisperKey, setShowWhisperKey] = useState(false);

  // Voice mic test 18-bar red-peak meter + real WASAPI devices + Whisper config
  const [testingMic, setTestingMic] = useState(false);
  const [micLevel, setMicLevel] = useState(0.0);
  const [micDevices, setMicDevices] = useState<{ id: string; name: string; isDefault: boolean }[]>([]);
  const [whisperKeyDraft, setWhisperKeyDraft] = useState('');
  const [appDataDir, setAppDataDir] = useState('');
  const [runningProcs, setRunningProcs] = useState<string[]>([]);
  const [onnxStatusText, setOnnxStatusText] = useState('');

  // Capture folder paths (hydrated from backend `resolve_export_directory`)
  const [folderPaths, setFolderPaths] = useState({
    screenshot: '%USERPROFILE%\\Pictures\\ScreenMind',
    recording: '%USERPROFILE%\\Videos\\ScreenMind',
    ocrText: '%USERPROFILE%\\Documents\\ScreenMind',
  });

  // Clipboard blacklist & shortcuts recording
  const [newBlacklistApp, setNewBlacklistApp] = useState('');
  const [hotkeyMap, setHotkeyMap] = useState<Record<string, string>>(
    Object.fromEntries(HOTKEY_SPECS.map((h) => [h.id, state.customHotkeys?.[h.id] || h.defaultCombo])),
  );
  const [recordingHotkeyId, setRecordingHotkeyId] = useState<string | null>(null);

  const [caps, setCaps] = useState<WindowsCapabilities | null>(null);
  const [ocrLangs, setOcrLangs] = useState<string[]>([]);
  const ime = useImeGuard();
  const { lang } = state;

  const voicePreferOffline = state.voicePreferOffline ?? true;
  const voiceReuseKey = state.voiceWhisperReuseKey ?? true;
  const whisperBaseUrl = state.voiceWhisperBaseUrl ?? 'https://api.openai.com/v1';
  const whisperModelId = state.voiceWhisperModel ?? 'whisper-1';
  const defaultExportFormat = state.defaultRecordingFormat ?? 'mp4_h264';
  const defaultWebSearch = state.defaultWebSearch ?? false;

  const syncWebEnginesToSettings = (nextList: UnifiedWebEngine[], nextScripts?: Record<string, string>) => {
    setWebEngines(nextList);
    const scripts = nextScripts ?? engineDomScripts;
    onChange({
      unifiedSearchEngines: nextList.map((e) => ({
        id: e.id,
        nameZh: e.nameZh,
        nameEn: e.nameEn,
        host: e.domain,
        kind: e.kind === 'web' ? 'free' : e.kind === 'searxng' ? 'selfhost' : e.kind,
        enabled: e.enabled,
        urlTemplate: e.url ?? `https://${e.domain}/search?q={query}`,
        modelName: e.id === 'perplexity' ? 'sonar' : '',
        mcpToolName: '',
        whenHint: e.hintZh || e.hintEn || '',
        extractScript: scripts[e.id] ?? '',
      })),
    });
  };

  useEffect(() => {
    if (state.customHotkeys && Object.keys(state.customHotkeys).length > 0) {
      setHotkeyMap(Object.fromEntries(HOTKEY_SPECS.map((h) => [h.id, state.customHotkeys?.[h.id] || h.defaultCombo])));
    }
  }, [state.customHotkeys]);

  useEffect(() => {
    if (state.unifiedSearchEngines && state.unifiedSearchEngines.length > 0) {
      const scriptsMap: Record<string, string> = {};
      setWebEngines(
        state.unifiedSearchEngines.map((e) => {
          const fallback = UNIFIED_WEB_ENGINES.find((u) => u.id === e.id);
          if (e.extractScript) scriptsMap[e.id] = e.extractScript;
          const cleanHost = (e.host || '')
            .split('·')[0]
            .trim();
          const normalizedDomain =
            e.id === 'mcp_search' && /[\u4e00-\u9fff]/.test(cleanHost)
              ? 'mcp://enabled-servers'
              : cleanHost || fallback?.domain || '';
          const rawHint = (e.whenHint || '').trim();
          return {
            id: e.id,
            kind: e.kind === 'api' ? 'api' : e.kind === 'selfhost' ? 'searxng' : e.kind === 'mcp' ? 'mcp' : 'web',
            nameZh: e.nameZh || fallback?.nameZh || e.id,
            nameEn: e.nameEn || fallback?.nameEn || e.id,
            domain: normalizedDomain,
            url: e.urlTemplate || fallback?.url,
            hintZh: rawHint || fallback?.hintZh,
            hintEn: rawHint || fallback?.hintEn,
            badgeZh: fallback?.badgeZh || (e.kind === 'api' ? 'API' : e.kind === 'selfhost' ? '自托管' : e.kind === 'mcp' ? 'MCP' : '自定义'),
            badgeEn: fallback?.badgeEn || (e.kind === 'api' ? 'API' : e.kind === 'selfhost' ? 'Self-Host' : e.kind === 'mcp' ? 'MCP' : 'Custom'),
            enabled: e.enabled,
          };
        }),
      );
      if (Object.keys(scriptsMap).length > 0) {
        setEngineDomScripts((prev) => ({ ...prev, ...scriptsMap }));
      }
    }
  }, [state.unifiedSearchEngines]);

  useEffect(() => {
    const cached = state.providerFetchedModels?.[state.aiProvider];
    if (cached && cached.length > 0) {
      setFetchedModels(cached);
    }
  }, [state.aiProvider, state.providerFetchedModels]);

  useEffect(() => {
    setActiveTab(initialTab);
  }, [initialTab]);

  useEffect(() => {
    setOnnxInstalledLocal(state.onnxInstalled);
  }, [state.onnxInstalled]);

  useEffect(() => {
    const unsubTab = subscribeEvent<string>('screenmind://settings-tab', (tabId) => {
      if (tabId) setActiveTab(tabId);
    });
    const unsubOauth = subscribeEvent<{ serverName: string; ok: boolean }>('mcp-oauth-completed', (payload) => {
      if (payload?.ok) {
        emitToast(t(lang, `${payload.serverName} OAuth 授权成功，令牌已存入凭据库`, `${payload.serverName} OAuth succeeded`));
        refreshMcpServers();
      }
    });
    return () => {
      unsubTab();
      unsubOauth();
    };
  }, [lang]);

  const mapBackendMcp = (list: {
    id: string;
    name: string;
    transport: string;
    endpointOrCommand: string;
    enabled: boolean;
    disabledTools: string[];
    status: string;
    lastError?: string | null;
    latencyMs?: number | null;
    tools: { name: string; description: string; isMutating: boolean }[];
  }[]): McpServerItem[] =>
    list.map((s) => ({
      id: s.id,
      name: s.name,
      transport: s.transport === 'stdio' ? 'stdio' : s.transport === 'sse' ? 'sse' : 'streamable-http',
      endpointOrCommand: s.endpointOrCommand || '',
      status: s.status === 'connected' ? 'connected' : s.status === 'needs_auth' ? 'auth_required' : 'error',
      enabled: s.enabled,
      lastVerified: s.latencyMs != null ? `${s.latencyMs} ms` : undefined,
      errorMessage: s.lastError ?? undefined,
      tools: (s.tools || []).map((tl) => ({
        name: tl.name,
        desc: tl.description || '',
        mutating: tl.isMutating,
        enabled: !(s.disabledTools || []).includes(tl.name),
      })),
    }));

  const refreshMcpServers = () => {
    safeInvoke<Parameters<typeof mapBackendMcp>[0]>('list_mcp_servers').then((list) => {
      if (list) setMcpServers(mapBackendMcp(list));
    });
  };

  const refreshAudioDevices = () => {
    safeInvoke<{ id: string; name: string; isDefault: boolean }[]>('list_audio_input_devices_cmd').then((devs) => {
      if (devs) setMicDevices(devs);
    });
  };

  const refreshExportDirs = () => {
    safeInvoke<string>('resolve_export_directory', { category: 'screenshot' }).then((p) => {
      if (p) setFolderPaths((prev) => ({ ...prev, screenshot: p }));
    });
    safeInvoke<string>('resolve_export_directory', { category: 'recording' }).then((p) => {
      if (p) setFolderPaths((prev) => ({ ...prev, recording: p }));
    });
    safeInvoke<string>('resolve_export_directory', { category: 'ocrText' }).then((p) => {
      if (p) setFolderPaths((prev) => ({ ...prev, ocrText: p }));
    });
  };

  useEffect(() => {
    safeInvoke<boolean>('has_secret', { namespace: 'ai', id: state.aiProvider }).then((ok) => {
      if (ok !== null) setHasSavedKey(ok);
    });
  }, [state.aiProvider]);

  useEffect(() => {
    safeInvoke<WindowsCapabilities>('get_capabilities').then((c) => {
      if (c) setCaps(c);
    });
    safeInvoke<string[]>('list_ocr_languages').then((langs) => {
      if (langs) setOcrLangs(langs);
    });
    safeInvoke<string>('get_app_data_dir').then((d) => {
      if (d) setAppDataDir(d);
    });
    safeInvoke<{ installed?: boolean; state?: string; sizeBytes?: number; modelId?: string; version?: string }>('get_onnx_model_status').then((st) => {
      if (st) {
        const isInstalled = Boolean(st.installed || st.state === 'installed');
        setOnnxInstalledLocal(isInstalled);
        if (isInstalled) {
          const mb = ((st.sizeBytes || 0) / (1024 * 1024)).toFixed(1);
          setOnnxStatusText(`${st.modelId || st.version || 'rapidocr-v4'} (${mb} MB)`);
        } else {
          setOnnxStatusText('');
        }
      }
    });
    safeInvoke<boolean>('has_secret', { namespace: 'voice', id: 'whisper' }).then((ok) => {
      if (ok !== null) setHasWhisperKey(ok);
    });
    for (const engId of ['tavily', 'perplexity', 'brave_api']) {
      safeInvoke<boolean>('has_secret', { namespace: 'search', id: engId }).then((ok) => {
        if (ok !== null) setEngineHasKey((prev) => ({ ...prev, [engId]: ok }));
      });
    }
    safeInvoke<string[]>('list_running_processes').then((procs) => {
      if (procs) setRunningProcs(procs);
    });
    refreshMcpServers();
    refreshAudioDevices();
    refreshExportDirs();
  }, []);

  // Stop live microphone test automatically whenever leaving the Voice tab or unmounting
  useEffect(() => {
    if (activeTab !== 'voice' && testingMic) {
      safeInvoke('stop_voice_test');
      setTestingMic(false);
      setMicLevel(0);
    }
  }, [activeTab, testingMic]);

  useEffect(() => {
    return () => {
      safeInvoke('stop_voice_test');
    };
  }, []);

  useEffect(() => {
    if (!testingMic) return;
    const id = setInterval(() => {
      safeInvoke<number>('get_voice_rms').then((rms) => {
        if (typeof rms === 'number') setMicLevel(Math.min(1, rms * 5.5));
      });
    }, 90);
    return () => clearInterval(id);
  }, [testingMic]);

  const SETTINGS_CONTROL_W = 200;
  const inputStyle: React.CSSProperties = {
    height: 28,
    padding: '0 9px',
    borderRadius: 7,
    background: 'var(--sm-control-fill)',
    color: 'var(--sm-text-primary)',
    border: '1px solid var(--sm-border-card)',
    fontSize: 12,
    outline: 'none',
    boxSizing: 'border-box',
  };

  const handleRecordKeyDown = (specId: string, e: React.KeyboardEvent) => {
    if (ime.isComposing(e)) return;
    e.preventDefault();
    e.stopPropagation();
    if (e.key === 'Escape') {
      setRecordingHotkeyId(null);
      return;
    }
    if (e.key === 'Backspace') {
      const def = HOTKEY_SPECS.find((h) => h.id === specId)?.defaultCombo ?? '';
      const nextMap = { ...hotkeyMap, [specId]: def };
      setHotkeyMap(nextMap);
      const nextCustom = { ...(state.customHotkeys || {}) };
      delete nextCustom[specId];
      onChange({ customHotkeys: nextCustom });
      setRecordingHotkeyId(null);
      emitToast(t(lang, '已恢复默认快捷键并重新注册', 'Shortcut reset & re-registered'));
      return;
    }
    const parts: string[] = [];
    if (e.ctrlKey) parts.push('Ctrl');
    if (e.altKey) parts.push('Alt');
    if (e.shiftKey) parts.push('Shift');
    const key = e.key.length === 1 ? e.key.toUpperCase() : e.key;
    if (!['Control', 'Shift', 'Alt', 'Meta'].includes(e.key) && parts.length > 0) {
      const combo = [...parts, key].join('+');
      const nextMap = { ...hotkeyMap, [specId]: combo };
      setHotkeyMap(nextMap);
      onChange({ customHotkeys: { ...(state.customHotkeys || {}), [specId]: combo } });
      setRecordingHotkeyId(null);
      emitToast(t(lang, `已更新并热注册快捷键：${combo}`, `Updated & registered: ${combo}`));
    }
  };

  const conflictEntries = Object.entries(hotkeyConflicts);

  const renderContent = () => {
    switch (activeTab) {
      case 'appearance': {
        const previewTheme: AppThemeId = state.syncIconWithTheme ? state.theme : 'apple_monochrome';
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="sun.max" pt={14} />}
              title={t(lang, '外观与主题', 'Appearance')}
              subtitle={t(lang, '6 套内置主题与界面语言实时切换。', '6 built-in themes and live language switching.')}
            />

            <div className="sm-theme-grid" style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0, 1fr))', gap: 9 }}>
              {ALL_THEMES.map((meta) => (
                <ThemeMiniCard
                  key={meta.id}
                  meta={meta}
                  isSelected={state.theme === meta.id}
                  lang={lang}
                  onSelect={() => onChange({ theme: meta.id })}
                />
              ))}
            </div>

            <SettingsSectionLabel text={t(lang, '应用 Logo', 'App Logo')} />
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
              {ALL_LOGOS.map((l) => {
                const selected = state.logo === l.id;
                return (
                  <button
                    key={l.id}
                    type="button"
                    onClick={() => onChange({ logo: l.id })}
                    style={{
                      padding: '10px 11px',
                      borderRadius: 11,
                      background: 'var(--sm-card-surface)',
                      border: selected ? '1.8px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                      boxShadow: selected ? '0 0 0 3px var(--sm-accent-soft)' : 'none',
                      display: 'flex',
                      alignItems: 'center',
                      gap: 11,
                      textAlign: 'left',
                      cursor: 'pointer',
                    }}
                  >
                    <div style={{ width: 38, height: 38, borderRadius: 9, overflow: 'hidden', flexShrink: 0, lineHeight: 0 }}>
                      <BrandLogo theme={previewTheme} style={l.id} size={38} />
                    </div>
                    <div style={{ flex: 1, minWidth: 0, display: 'flex', flexDirection: 'column', gap: 3 }}>
                      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6 }}>
                        <span style={{ fontSize: 12.2, fontWeight: 600, color: 'var(--sm-text-primary)' }}>
                          {t(lang, l.nameZh, l.nameEn)}
                        </span>
                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5, flexShrink: 0 }}>
                          <span
                            style={{
                              padding: '3px 6px',
                              borderRadius: 5.5,
                              background: 'var(--sm-control-fill)',
                              border: '0.7px solid var(--sm-border-card)',
                              display: 'inline-flex',
                              alignItems: 'center',
                              justifyContent: 'center',
                              color: 'var(--sm-text-primary)',
                            }}
                          >
                            <MenuBarGlyph style={l.id} size={13} />
                          </span>
                          {selected && (
                            <span
                              style={{
                                width: 15,
                                height: 15,
                                borderRadius: '50%',
                                background: 'var(--sm-accent)',
                                color: 'var(--sm-accent-fg)',
                                display: 'inline-flex',
                                alignItems: 'center',
                                justifyContent: 'center',
                              }}
                            >
                              <SfIcon name="checkmark" pt={8} />
                            </span>
                          )}
                        </span>
                      </div>
                      <span style={{ display: 'block', fontSize: 10.2, color: 'var(--sm-text-tertiary)' }}>
                        {l.id === 's_flow_flame'
                          ? t(lang, '焰心 S 光丝 · 托盘镂空 S 焰', 'Tapered S-wisp · S-cutout tray icon')
                          : t(lang, '对角取景灵焰 · 托盘纯净火焰', 'Framed flame · Pure flame tray icon')}
                      </span>
                    </div>
                  </button>
                );
              })}
            </div>

            <SettingsSectionLabel text={t(lang, '界面语言', 'Language')} />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '显示语言', 'Display Language')}
                subtitle={t(lang, '实时切换界面与右键菜单语言', 'Applies immediately across windows and menus')}
                right={
                  <SettingsSegmentedControl
                    options={[
                      { value: 'zh-Hans', label: '简体中文' },
                      { value: 'en', label: 'English' },
                    ]}
                    value={state.lang}
                    onChange={(next) => onChange({ lang: next })}
                  />
                }
              />
            </SettingsCard>

            <SettingsSectionLabel text={t(lang, '窗口与启动', 'Window & Startup')} />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '图标跟随主题切换', 'Sync Icon with Theme')}
                subtitle={t(lang, '同步更新应用与任务栏/托盘图标配色', 'Matches app and taskbar/tray icon to active theme')}
                right={<ThemedSwitch checked={state.syncIconWithTheme} onChange={(v) => onChange({ syncIconWithTheme: v })} label="sync-icon" />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '开机自启并常驻托盘与任务栏', 'Launch at Login')}
                subtitle={t(lang, '开机自动启动，常驻系统托盘与任务栏', 'Launches automatically in system tray and taskbar')}
                right={<ThemedSwitch checked={state.launchAtLogin} onChange={(v) => onChange({ launchAtLogin: v })} label="launch-login" />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '记住窗口尺寸与分栏位置', 'Remember Window Geometry')}
                subtitle={t(lang, '恢复 OCR/AI 与超级剪贴板上次布局', 'Restores layout for Split OCR/AI & Super Clipboard')}
                right={<ThemedSwitch checked={state.rememberWindowGeometry} onChange={(v) => onChange({ rememberWindowGeometry: v })} label="remember-geo" />}
              />
            </SettingsCard>
          </div>
        );
      }

      case 'models':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="cpu" pt={14} />}
              title={t(lang, '大模型', 'AI Models')}
              subtitle={t(lang, '连接云端或本地多模态模型，密钥仅存 Windows 凭据管理器。', 'Connect cloud or local models. API keys stay in Credential Manager.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认服务商', 'Default Provider')}
                subtitle={t(lang, '各服务商独立保存地址、模型与密钥', 'Each provider saves its own URL, model, and key')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '默认服务商', 'Default Provider')}
                    value={state.aiProvider}
                    onChange={(nextProv) => {
                      const prevUrls = { ...(state.providerBaseUrls || {}) };
                      const prevModels = { ...(state.providerDefaultModels || {}) };
                      if (state.aiBaseUrl.trim()) prevUrls[state.aiProvider] = state.aiBaseUrl.trim();
                      if (state.aiModel.trim()) prevModels[state.aiProvider] = state.aiModel.trim();
                      const nextUrl = prevUrls[nextProv] ?? PROVIDER_DEFAULT_URLS[nextProv] ?? '';
                      const nextModel = prevModels[nextProv] ?? PROVIDER_DEFAULT_MODELS[nextProv] ?? '';
                      setModelActionStatus('');
                      onChange({
                        aiProvider: nextProv,
                        aiBaseUrl: nextUrl,
                        aiModel: nextModel,
                        providerBaseUrls: prevUrls,
                        providerDefaultModels: prevModels,
                      });
                    }}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    options={[
                      { value: 'openAICompatible', label: t(lang, 'OpenAI 兼容（自定义端点）', 'OpenAI Compatible') },
                      { value: 'openAI', label: 'OpenAI' },
                      { value: 'claude', label: 'Anthropic Claude' },
                      { value: 'gemini', label: 'Google Gemini' },
                      { value: 'ollama', label: 'Ollama (Local)' },
                      { value: 'lmStudio', label: 'LM Studio (Local)' },
                    ]}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认模型', 'Default Model')}
                subtitle={t(lang, '手动输入或点击下方获取模型列表', 'Type model ID or fetch available models below')}
                right={
                  <ThemedCombobox
                    ariaLabel={t(lang, '默认模型', 'Default Model')}
                    value={state.aiModel}
                    options={fetchedModels}
                    onChange={(v) =>
                      onChange({
                        aiModel: v,
                        providerDefaultModels: { ...(state.providerDefaultModels || {}), [state.aiProvider]: v.trim() },
                      })
                    }
                    placeholder="claude-sonnet-4"
                    emptyText={t(lang, '暂无匹配模型，可直接回车使用当前输入', 'No matching model — press Enter to use typed ID')}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    mono
                  />
                }
              />
              <SettingsDivider />
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 10, padding: '8px 0' }}>
                <div style={{ flex: 1, minWidth: 0 }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                    <span style={{ fontSize: 12.8, fontWeight: 500 }}>API Key</span>
                    {hasSavedKey && (
                      <span className="sm-badge sm-badge-ok" style={{ fontSize: 10 }}>
                        ● {t(lang, '已存凭据库', 'Saved')}
                      </span>
                    )}
                  </div>
                  <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', marginTop: 2 }}>
                    {t(lang, '仅存 Windows 凭据管理器 / DPAPI，绝不落盘明文', 'Stored exclusively in Windows Credential Manager / DPAPI')}
                  </div>
                </div>
                <div style={{ display: 'flex', gap: 5, alignItems: 'center', width: SETTINGS_CONTROL_W, flexShrink: 0 }}>
                  <input
                    type={showApiKey ? 'text' : 'password'}
                    autoComplete="off"
                    spellCheck={false}
                    value={apiKeyDraft}
                    onChange={(e) => setApiKeyDraft(e.target.value)}
                    placeholder={hasSavedKey ? 'sk-••••••••••••••••' : 'sk-...'}
                    style={{ ...inputStyle, flex: 1, minWidth: 0, width: 0, fontFamily: 'var(--font-mono)' }}
                  />
                  <button
                    type="button"
                    className="sm-secondary-btn"
                    style={{ width: 26, height: 26, padding: 0, flexShrink: 0 }}
                    aria-label="Toggle reveal"
                    onClick={() => setShowApiKey((v) => !v)}
                  >
                    <SfIcon name="eye" pt={11.5} />
                  </button>
                  {hasSavedKey && (
                    <button
                      type="button"
                      className="sm-secondary-btn is-danger"
                      style={{ width: 26, height: 26, padding: 0, flexShrink: 0 }}
                      aria-label="Delete API key"
                      onClick={async () => {
                        await safeInvoke('delete_secret', { namespace: 'ai', id: state.aiProvider });
                        setHasSavedKey(false);
                        emitToast(t(lang, '已从凭据管理器删除 API Key', 'Removed API key from Credential Store'));
                      }}
                    >
                      <SfIcon name="trash" pt={11} />
                    </button>
                  )}
                </div>
              </div>
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '自定义 Base URL', 'Custom Base URL')}
                subtitle={t(lang, '留空使用官方默认地址，支持代理中转', 'Leave blank for official endpoint')}
                right={
                  <input autoComplete="off"
                    value={state.aiBaseUrl}
                    onChange={(e) => {
                      const v = e.target.value;
                      onChange({
                        aiBaseUrl: v,
                        providerBaseUrls: { ...(state.providerBaseUrls || {}), [state.aiProvider]: v.trim() },
                      });
                    }}
                    placeholder="https://api.example.com/v1"
                    style={{ ...inputStyle, width: SETTINGS_CONTROL_W, fontFamily: 'var(--font-mono)', fontSize: 11.2 }}
                  />
                }
              />
              <SettingsDivider />
              <div style={{ display: 'flex', alignItems: 'center', gap: 8, padding: '8px 0 4px' }}>
                <SecondaryButton
                  disabled={busyModels !== null}
                  onClick={async () => {
                    if (busyModels) return;
                    setBusyModels('fetch');
                    setModelActionStatus(t(lang, '正在拉取模型列表…', 'Fetching models…'));
                    try {
                      const resolvedUrl = state.aiBaseUrl.trim() || PROVIDER_DEFAULT_URLS[state.aiProvider] || '';
                      const models = await safeInvoke<string[]>('list_ai_models', {
                        baseUrl: resolvedUrl,
                        providerId: state.aiProvider,
                      });
                      if (models && models.length > 0) {
                        setFetchedModels(models);
                        onChange({
                          providerFetchedModels: { ...(state.providerFetchedModels || {}), [state.aiProvider]: models },
                        });
                        setModelActionStatus(t(lang, `获取到 ${models.length} 个模型`, `Fetched ${models.length} models`));
                      } else {
                        setModelActionStatus(t(lang, '未返回模型，请检查 Base URL 与密钥', 'No models returned — check URL & key'));
                      }
                    } catch (e) {
                      const msg = String(e);
                      setModelActionStatus(msg);
                      emitToast(msg, { tone: 'error' });
                    } finally {
                      setBusyModels(null);
                    }
                  }}
                >
                  {busyModels === 'fetch' ? t(lang, '拉取中…', 'Fetching…') : t(lang, '自动获取模型', 'Fetch Models')}
                </SecondaryButton>
                <span className="tabular" style={{ flex: 1, fontSize: 10.8, color: 'var(--sm-text-secondary)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{modelActionStatus}</span>
                <SecondaryButton
                  disabled={busyModels !== null}
                  onClick={async () => {
                    if (busyModels) return;
                    setBusyModels('test');
                    setModelActionStatus(t(lang, '正在探测端点连通性…', 'Testing endpoint…'));
                    try {
                      const res = await safeInvoke<{ ok: boolean; latencyMs: number; message: string }>(
                        'test_ai_connectivity',
                        {
                          providerId: state.aiProvider,
                          baseUrl: state.aiBaseUrl.trim() || PROVIDER_DEFAULT_URLS[state.aiProvider] || '',
                        },
                      );
                      if (res) {
                        setModelActionStatus(res.message);
                        emitToast(res.message, { tone: res.ok ? 'default' : 'error' });
                      } else {
                        setModelActionStatus(t(lang, '当前为预览环境，需在桌面端实测连通性', 'Desktop runtime required for live probe'));
                      }
                    } catch (e) {
                      const msg = String(e);
                      setModelActionStatus(msg);
                      emitToast(msg, { tone: 'error' });
                    } finally {
                      setBusyModels(null);
                    }
                  }}
                >
                  {busyModels === 'test' ? t(lang, '探测中…', 'Testing…') : t(lang, '测试连通性', 'Test Connection')}
                </SecondaryButton>
                <PrimaryButton
                  disabled={busyModels !== null || !apiKeyDraft.trim()}
                  onClick={async () => {
                    const trimmed = apiKeyDraft.trim();
                    if (!trimmed || busyModels) return;
                    setBusyModels('save');
                    try {
                      await safeInvoke('save_secret', {
                        namespace: 'ai',
                        id: state.aiProvider,
                        value: trimmed,
                      });
                      setHasSavedKey(true);
                      setApiKeyDraft('');
                      emitToast(t(lang, 'API Key 已加密存入凭据管理器', 'Saved API key to Credential Store'));
                    } catch (e) {
                      emitToast(String(e), { tone: 'error' });
                    } finally {
                      setBusyModels(null);
                    }
                  }}
                >
                  {busyModels === 'save' ? t(lang, '保存中…', 'Saving…') : t(lang, '保存至凭据库', 'Save to Vault')}
                </PrimaryButton>
              </div>
            </SettingsCard>
            <SettingsCard>
              <SettingsRow
                title={t(lang, '抓窗口问 AI（Ctrl+Alt+A）仅发送当前活动窗口', 'Ask Active Window (Ctrl+Alt+A) Captures Frontmost Only')}
                subtitle={t(lang, '避免将整块桌面无关内容上传至模型端点', 'Avoids uploading unrelated desktop windows to the model')}
                right={<ThemedSwitch checked={state.activeWindowFrontmostOnly} onChange={(v) => onChange({ activeWindowFrontmostOnly: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '开启流式逐字输出（SSE）', 'Enable Streaming Output (SSE)')}
                subtitle={t(lang, '实时呈现思考过程与正文进度，支持随时中断生成', 'Streams reasoning and answer tokens live with instant cancel')}
                right={<ThemedSwitch checked={state.aiStreaming} onChange={(v) => onChange({ aiStreaming: v })} />}
              />
            </SettingsCard>
          </div>
        );

      case 'mcp': {
        const totalTools = mcpServers.reduce((acc, s) => acc + s.tools.length, 0);
        const addActive = mcpSubMode === 'add';
        const impActive = mcpSubMode === 'import_step1' || mcpSubMode === 'import_step2';
        const pillBtn = (label: string, active: boolean, onClick: () => void) => (
          <button
            type="button"
            onClick={onClick}
            style={{
              height: 25,
              padding: '0 10px',
              borderRadius: 7.5,
              fontSize: 11.6,
              fontWeight: active ? 600 : 500,
              background: active ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
              color: active ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
              border: active ? '1px solid color-mix(in srgb,var(--sm-accent) 65%,transparent)' : '1px solid var(--sm-border-card)',
              cursor: 'pointer',
            }}
          >
            {label}
          </button>
        );
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="point.3.connected.trianglepath.dotted" pt={14} />}
              title={t(lang, 'MCP 扩展', 'MCP Extensions')}
              subtitle={t(lang, '支持 STDIO 与 HTTP / SSE，密钥自动托管凭据管理器。', 'STDIO & HTTP/SSE servers with Credential Manager secrets.')}
              trailing={
                <div
                  style={{
                    display: 'inline-flex',
                    alignItems: 'center',
                    gap: 8,
                    padding: '6px 10px',
                    borderRadius: 8.5,
                    background: 'var(--sm-card-surface)',
                    border: '1px solid var(--sm-border-card)',
                  }}
                >
                  <span style={{ fontSize: 11.5, fontWeight: 500 }}>{t(lang, '写入前确认', 'Confirm Writes')}</span>
                  <ThemedSwitch checked={state.confirmBeforeWriteMcp} onChange={(v) => onChange({ confirmBeforeWriteMcp: v })} />
                </div>
              }
            />

            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
              <button
                type="button"
                onClick={() => setMcpSubMode(addActive ? 'list' : 'add')}
                style={{
                  height: 30,
                  borderRadius: 8,
                  background: addActive ? 'var(--sm-accent-soft)' : 'var(--sm-btn-sec-bg)',
                  border: addActive ? '1px solid color-mix(in srgb,var(--sm-accent) 65%,transparent)' : '1px solid var(--sm-border-strong)',
                  color: addActive ? 'var(--sm-accent-ink)' : 'var(--sm-text-primary)',
                  fontSize: 12,
                  fontWeight: addActive ? 600 : 500,
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: 5,
                  cursor: 'pointer',
                }}
              >
                <SfIcon name="plus" pt={11.2} /> {t(lang, '添加 MCP 服务器', 'Add MCP Server')}
              </button>
              <button
                type="button"
                onClick={() => setMcpSubMode(impActive ? 'list' : 'import_step1')}
                style={{
                  height: 30,
                  borderRadius: 8,
                  background: impActive ? 'var(--sm-accent-soft)' : 'var(--sm-btn-sec-bg)',
                  border: impActive ? '1px solid color-mix(in srgb,var(--sm-accent) 65%,transparent)' : '1px solid var(--sm-border-strong)',
                  color: impActive ? 'var(--sm-accent-ink)' : 'var(--sm-text-primary)',
                  fontSize: 12,
                  fontWeight: impActive ? 600 : 500,
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: 5,
                  cursor: 'pointer',
                }}
              >
                <SfIcon name="curlybraces" pt={11.2} /> {t(lang, '导入 JSON', 'Import JSON')}
              </button>
            </div>

            {addActive && (
              <div
                className="sm-card"
                style={{
                  padding: '12px 15px',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 11,
                  borderColor: 'color-mix(in srgb,var(--sm-accent) 45%,var(--sm-border-card))',
                }}
              >
                <div>
                  <div style={{ fontSize: 11.8, fontWeight: 600, marginBottom: 5 }}>{t(lang, '名称', 'Name')}</div>
                  <input autoComplete="off"
                    value={newMcpName}
                    onChange={(e) => setNewMcpName(e.target.value)}
                    placeholder={mcpTransport === 'stdio' ? 'filesystem' : 'github-mcp'}
                    style={{ ...inputStyle, width: '100%' }}
                  />
                </div>
                <div>
                  <div style={{ fontSize: 11.8, fontWeight: 600, marginBottom: 5 }}>{t(lang, '传输协议', 'Transport')}</div>
                  <div style={{ display: 'flex', gap: 6 }}>
                    {pillBtn('streamable-http', mcpTransport === 'streamable-http', () => setMcpTransport('streamable-http'))}
                    {pillBtn('sse', mcpTransport === 'sse', () => setMcpTransport('sse'))}
                    {pillBtn('stdio', mcpTransport === 'stdio', () => setMcpTransport('stdio'))}
                  </div>
                </div>
                {mcpTransport !== 'stdio' ? (
                  <>
                    <div>
                      <div style={{ fontSize: 11.8, fontWeight: 600, marginBottom: 5 }}>URL</div>
                      <input autoComplete="off"
                        value={newMcpUrlOrCmd}
                        onChange={(e) => setNewMcpUrlOrCmd(e.target.value)}
                        placeholder="https://api.example.com/mcp"
                        style={{ ...inputStyle, width: '100%', fontFamily: 'var(--font-mono)' }}
                      />
                    </div>
                    <div>
                      <div style={{ fontSize: 11.8, fontWeight: 600, marginBottom: 5 }}>{t(lang, '认证方式', 'Authentication')}</div>
                      <div style={{ display: 'flex', gap: 6, marginBottom: 7 }}>
                        {pillBtn(t(lang, '无', 'None'), mcpAuth === 'none', () => setMcpAuth('none'))}
                        {pillBtn('Bearer Token', mcpAuth === 'bearer', () => setMcpAuth('bearer'))}
                        {pillBtn(t(lang, 'OAuth 浏览器登录', 'OAuth (Browser)'), mcpAuth === 'oauth', () => setMcpAuth('oauth'))}
                      </div>
                      {mcpAuth === 'bearer' && (
                        <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                          <input autoComplete="off" spellCheck={false}
                            type="password"
                            value={mcpBearerDraft}
                            onChange={(e) => setMcpBearerDraft(e.target.value)}
                            placeholder="Bearer ••••••••••••••"
                            style={{ ...inputStyle, flex: 1, fontFamily: 'var(--font-mono)' }}
                          />
                          <span style={{ padding: '3px 7px', borderRadius: 5, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 10, fontWeight: 600, display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                            <SfIcon name="lock.fill" pt={8.5} /> {t(lang, '凭据库托管', 'Vault')}
                          </span>
                        </div>
                      )}
                      {mcpAuth === 'oauth' && (
                        <div style={{ padding: '7px 9px', borderRadius: 7, background: 'var(--sm-control-fill)', fontSize: 11, color: 'var(--sm-text-secondary)' }}>
                          {t(lang, '保存后遇到 401 将自动通过 127.0.0.1 本地回环与默认浏览器完成 OAuth 2.1 + PKCE 授权。', 'Auto-discovers OAuth 2.1 + PKCE and opens default browser via 127.0.0.1 callback.')}
                        </div>
                      )}
                    </div>
                  </>
                ) : (
                  <>
                    <div>
                      <div style={{ fontSize: 11.8, fontWeight: 600, marginBottom: 5 }}>{t(lang, '命令（Command）', 'Command')}</div>
                      <input autoComplete="off"
                        value={newMcpUrlOrCmd}
                        onChange={(e) => setNewMcpUrlOrCmd(e.target.value)}
                        placeholder="npx"
                        style={{ ...inputStyle, width: '100%', fontFamily: 'var(--font-mono)' }}
                      />
                    </div>
                    <div>
                      <div style={{ fontSize: 11.8, fontWeight: 600, marginBottom: 5 }}>{t(lang, '参数（Args，空格分隔）', 'Arguments (space-separated)')}</div>
                      <input autoComplete="off"
                        value={newMcpArgs}
                        onChange={(e) => setNewMcpArgs(e.target.value)}
                        placeholder="-y @modelcontextprotocol/server-filesystem"
                        style={{ ...inputStyle, width: '100%', fontFamily: 'var(--font-mono)' }}
                      />
                    </div>
                  </>
                )}
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', paddingTop: 8, borderTop: '1px solid var(--sm-border-subtle)' }}>
                  <span style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)' }}>
                    {t(lang, '新增服务器在保存后会自动连接并验证。', 'New servers auto-connect and verify on save.')}
                  </span>
                  <div style={{ display: 'flex', gap: 6 }}>
                    <SecondaryButton onClick={() => setMcpSubMode('list')}>{t(lang, '取消', 'Cancel')}</SecondaryButton>
                    <PrimaryButton
                      disabled={mcpBusy !== null}
                      onClick={async () => {
                        if (mcpBusy) return;
                        setMcpBusy('save');
                        try {
                          const name = newMcpName.trim() || 'custom-mcp';
                          const id = `${name}-${Date.now()}`;
                          const transportBackend =
                            mcpTransport === 'stdio' ? 'stdio' : mcpTransport === 'sse' ? 'sse' : 'streamableHttp';
                          const record = {
                            id,
                            name,
                            transport: transportBackend,
                            endpointOrCommand: newMcpUrlOrCmd.trim(),
                            args: newMcpArgs.trim() ? newMcpArgs.trim().split(/\s+/) : [],
                            publicEnv: {},
                            secretEnvKeys: [],
                            publicHeaders: {},
                            secretHeaderKeys: [],
                            enabled: true,
                            disabledTools: [],
                            status: 'disconnected',
                            lastError: null,
                            latencyMs: null,
                            tools: [],
                          };
                          const savedList = await safeInvoke<Parameters<typeof mapBackendMcp>[0]>('save_mcp_server', {
                            server: record,
                            bearerToken: mcpAuth === 'bearer' && mcpBearerDraft.trim() ? mcpBearerDraft.trim() : null,
                            secretEnv: null,
                            secretHeaders: null,
                          });
                          if (savedList) {
                            setMcpServers(mapBackendMcp(savedList));
                            const probed = await safeInvoke<Parameters<typeof mapBackendMcp>[0][number]>('probe_mcp_server_cmd', { id });
                            if (probed) {
                              refreshMcpServers();
                              emitToast(
                                probed.status === 'connected'
                                  ? t(lang, `MCP ${name} 已连接（${probed.tools.length} 个工具）`, `Connected ${name} (${probed.tools.length} tools)`)
                                  : probed.lastError || t(lang, `已保存 MCP ${name}`, `Saved ${name}`),
                                { tone: probed.status === 'connected' ? 'default' : 'error' },
                              );
                            }
                          } else {
                            setMcpServers((prev) => [
                              { id, name, transport: mcpTransport, endpointOrCommand: newMcpUrlOrCmd.trim(), status: 'connected', enabled: true, lastVerified: new Date().toLocaleString(), tools: [] },
                              ...prev,
                            ]);
                          }
                          setNewMcpName('');
                          setNewMcpUrlOrCmd('');
                          setNewMcpArgs('');
                          setMcpBearerDraft('');
                          setMcpSubMode('list');
                        } catch (e) {
                          emitToast(String(e), { tone: 'error' });
                        } finally {
                          setMcpBusy(null);
                        }
                      }}
                    >
                      {mcpBusy === 'save' ? t(lang, '连接中…', 'Connecting…') : t(lang, '保存', 'Save')}
                    </PrimaryButton>
                  </div>
                </div>
              </div>
            )}

            {impActive && (
              <div
                className="sm-card"
                style={{
                  padding: '12px 15px',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 9,
                  borderColor: 'color-mix(in srgb,var(--sm-accent) 45%,var(--sm-border-card))',
                }}
              >
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <span style={{ fontSize: 12.4, fontWeight: 600 }}>
                    {mcpSubMode === 'import_step2'
                      ? t(lang, `预览配置 (${mcpImportPreview.length} 台服务器)`, `Preview Import (${mcpImportPreview.length})`)
                      : t(lang, '粘贴 MCP 配置 JSON', 'Paste MCP Config JSON')}
                  </span>
                  {mcpSubMode === 'import_step1' && (
                    <button
                      type="button"
                      style={{ border: 0, background: 'none', fontSize: 11.2, fontWeight: 500, color: 'var(--sm-accent-ink)', cursor: 'pointer' }}
                      onClick={() =>
                        setMcpJsonDraft(
                          JSON.stringify(
                            {
                              mcpServers: {
                                github: { url: 'https://api.example.com/mcp', headers: { Authorization: 'Bearer ***' } },
                                fs: { command: 'npx', args: ['-y', '@mcp/server-fs'] },
                              },
                            },
                            null,
                            2,
                          ),
                        )
                      }
                    >
                      {t(lang, '填入示例', 'Load Sample')}
                    </button>
                  )}
                </div>
                {mcpSubMode === 'import_step1' ? (
                  <>
                    <textarea
                      value={mcpJsonDraft}
                      onChange={(e) => setMcpJsonDraft(e.target.value)}
                      rows={4}
                      placeholder='{"mcpServers": {"github": {"url": "https://api.example.com/mcp"}}}'
                      style={{ ...inputStyle, height: 'auto', padding: '9px 10px', fontFamily: 'var(--font-mono)', fontSize: 10.8 }}
                    />
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                      <SecondaryButton
                        onClick={async () => {
                          const picked = await safeInvoke<string | null>('pick_local_file', {
                            filterLabel: 'MCP JSON (*.json)',
                            filterPattern: '*.json',
                          });
                          if (picked) {
                            const content = await safeInvoke<string>('read_local_text_file', { path: picked });
                            if (content) {
                              setMcpJsonDraft(content);
                              setMcpStatus('');
                              emitToast(t(lang, `已加载配置：${picked}`, `Loaded ${picked}`));
                            } else {
                              emitToast(t(lang, '无法读取所选 JSON 文件', 'Failed to read JSON file'));
                            }
                          }
                        }}
                      >
                        <SfIcon name="square.and.arrow.up" pt={11} /> {t(lang, '上传 JSON', 'Upload JSON')}
                      </SecondaryButton>
                      <div style={{ display: 'flex', gap: 6 }}>
                        <SecondaryButton onClick={() => setMcpSubMode('list')}>{t(lang, '取消', 'Cancel')}</SecondaryButton>
                        <PrimaryButton
                          onClick={async () => {
                            try {
                              const previews = await safeInvoke<
                                { name: string; transport?: string; commandOrUrl?: string; secretEnvKeys: string[]; secretHeaderKeys: string[] }[]
                              >('preview_mcp_import', { rawJson: mcpJsonDraft });
                              if (previews) {
                                setMcpImportPreview(
                                  previews.map((p) => ({
                                    name: p.name,
                                    transport: (p.transport || 'STREAMABLE-HTTP').toUpperCase(),
                                    endpoint: p.commandOrUrl || p.name,
                                    secrets: p.secretEnvKeys.length + p.secretHeaderKeys.length,
                                  })),
                                );
                              } else {
                                const parsed = JSON.parse(mcpJsonDraft);
                                const entries = Object.entries(parsed.mcpServers ?? parsed.servers ?? {});
                                setMcpImportPreview(
                                  entries.map(([name, cfg]) => {
                                    const obj = cfg as Record<string, unknown>;
                                    return {
                                      name,
                                      transport: obj?.command ? 'STDIO' : 'STREAMABLE-HTTP',
                                      endpoint: String(obj?.url ?? obj?.command ?? ''),
                                      secrets: Object.keys((obj?.headers as Record<string, unknown>) ?? {}).length,
                                    };
                                  }),
                                );
                              }
                              setMcpStatus('');
                              setMcpSubMode('import_step2');
                            } catch {
                              setMcpStatus(t(lang, 'JSON 格式无效', 'Invalid JSON format'));
                            }
                          }}
                        >
                          {t(lang, '预览配置', 'Preview Config')}
                        </PrimaryButton>
                      </div>
                    </div>
                    {mcpStatus && <span style={{ fontSize: 11, color: 'var(--sm-status-danger)' }}>{mcpStatus}</span>}
                  </>
                ) : (
                  <>
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 6, fontSize: 11.6 }}>
                      {mcpImportPreview.map((p) => (
                        <div
                          key={p.name}
                          style={{
                            display: 'flex',
                            alignItems: 'center',
                            justifyContent: 'space-between',
                            padding: '7px 9px',
                            borderRadius: 7,
                            background: 'var(--sm-control-fill)',
                          }}
                        >
                          <div>
                            <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                              <strong>{p.name}</strong>
                              <span style={{ padding: '1px 5px', borderRadius: 5, background: 'var(--sm-card-surface)', fontFamily: 'var(--font-mono)', fontSize: 9.2 }}>
                                {p.transport}
                              </span>
                              <span className="sm-badge sm-badge-ok" style={{ fontSize: 9.5 }}>{t(lang, '新增', 'New')}</span>
                            </div>
                            <div style={{ fontFamily: 'var(--font-mono)', fontSize: 10.2, color: 'var(--sm-text-secondary)', marginTop: 2 }}>{p.endpoint}</div>
                          </div>
                          {p.secrets > 0 && (
                            <span style={{ padding: '2px 6px', borderRadius: 5, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 10, fontWeight: 600 }}>
                              {t(lang, `${p.secrets} 项密钥 → 凭据库`, `${p.secrets} secret(s) → Vault`)}
                            </span>
                          )}
                        </div>
                      ))}
                    </div>
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                      <SecondaryButton onClick={() => setMcpSubMode('import_step1')}>{t(lang, '返回修改', 'Back to Edit')}</SecondaryButton>
                      <div style={{ display: 'flex', gap: 6 }}>
                        <SecondaryButton onClick={() => setMcpSubMode('list')}>{t(lang, '取消', 'Cancel')}</SecondaryButton>
                        <PrimaryButton
                          onClick={async () => {
                            const updated = await safeInvoke<Parameters<typeof mapBackendMcp>[0]>('confirm_mcp_json_import', {
                              rawJson: mcpJsonDraft,
                            });
                            if (updated) setMcpServers(mapBackendMcp(updated));
                            setMcpSubMode('list');
                            setMcpJsonDraft('');
                            emitToast(t(lang, `已持久化导入 ${mcpImportPreview.length} 台 MCP 服务器`, `Imported ${mcpImportPreview.length} MCP server(s)`));
                          }}
                        >
                          {t(lang, `确认导入 (${mcpImportPreview.length})`, `Confirm Import (${mcpImportPreview.length})`)}
                        </PrimaryButton>
                      </div>
                    </div>
                  </>
                )}
              </div>
            )}

            {/* Collapsible Cross-Server Tool Search (chevron LEFT, count RIGHT) */}
            <div className="sm-card" style={{ padding: '8px 12px' }}>
              <button
                type="button"
                onClick={() => setMcpToolSearchOpen((v) => !v)}
                style={{ width: '100%', border: 0, background: 'none', color: 'inherit', display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 12, cursor: 'pointer', padding: 0 }}
              >
                <span style={{ display: 'inline-flex', alignItems: 'center', gap: 7, fontWeight: 500 }}>
                  <SfIcon name={mcpToolSearchOpen ? 'chevron.down' : 'chevron.right'} pt={10} />
                  {t(lang, '搜索工具 · 来源排序', 'Search Tools · Sort by Source')}
                </span>
                <span className="tabular" style={{ fontSize: 11.2, color: 'var(--sm-text-tertiary)' }}>
                  {totalTools} {t(lang, '个工具', 'tools')}
                </span>
              </button>
              {mcpToolSearchOpen && (
                <div style={{ marginTop: 8, paddingTop: 8, borderTop: '1px solid var(--sm-border-subtle)' }}>
                  <input autoComplete="off"
                    value={mcpToolQuery}
                    onChange={(e) => setMcpToolQuery(e.target.value)}
                    placeholder={t(lang, '按名称或描述搜索工具…', 'Search tools…')}
                    style={{ ...inputStyle, width: '100%', height: 26 }}
                  />
                </div>
              )}
            </div>

            {/* 3-State Server Cards */}
            <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
              {mcpServers.map((srv) => {
                const expanded = mcpExpandedId === srv.id;
                const dotColor =
                  srv.status === 'connected'
                    ? 'var(--sm-status-success)'
                    : srv.status === 'auth_required'
                      ? 'var(--sm-text-tertiary)'
                      : 'var(--sm-status-danger)';
                const visibleTools = srv.tools.filter((tl) => !mcpToolQuery || tl.name.toLowerCase().includes(mcpToolQuery.toLowerCase()));
                return (
                  <div key={srv.id} className="sm-card" style={{ padding: '10px 12px', display: 'flex', flexDirection: 'column', gap: 7 }}>
                    <div>
                      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6 }}>
                        <button
                          type="button"
                          onClick={() => setMcpExpandedId(expanded ? null : srv.id)}
                          style={{ border: 0, background: 'none', color: 'inherit', display: 'flex', alignItems: 'center', gap: 6, cursor: 'pointer', padding: 0, minWidth: 0 }}
                        >
                          <SfIcon name={expanded ? 'chevron.down' : 'chevron.right'} pt={10} />
                          <span style={{ width: 7.5, height: 7.5, borderRadius: '50%', background: dotColor, flexShrink: 0 }} />
                          <span style={{ fontSize: 12.5, fontWeight: 600 }}>{srv.name}</span>
                        </button>
                        <div style={{ display: 'flex', alignItems: 'center', gap: 4, flexShrink: 0 }}>
                          <span style={{ padding: '2px 5px', borderRadius: 5, background: 'var(--sm-control-fill)', fontFamily: 'var(--font-mono)', fontSize: 9.2, color: 'var(--sm-text-secondary)' }}>
                            {srv.transport.toUpperCase()}
                          </span>
                          {srv.status === 'connected' && (
                            <>
                              <span style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)' }}>{t(lang, '已连接', 'Connected')}</span>
                              <span className="tabular" style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)' }}>
                                {srv.tools.length} {t(lang, '个工具', 'tools')}
                              </span>
                            </>
                          )}
                          {srv.status === 'auth_required' && (
                            <button
                              type="button"
                              onClick={async () => {
                                const res = await safeInvoke<{ redirectUri: string; authorizeUrl: string }>(
                                  'start_mcp_oauth_flow',
                                  { serverName: srv.name, serverUrl: srv.endpointOrCommand || '' },
                                );
                                emitToast(
                                  res
                                    ? t(lang, `已在浏览器打开 OAuth 授权（回调 ${res.redirectUri}）`, `Opened browser OAuth (${res.redirectUri})`)
                                    : t(lang, '已启动本地 127.0.0.1 OAuth 2.1 PKCE 授权', 'Started local 127.0.0.1 OAuth 2.1 PKCE'),
                                );
                              }}
                              style={{
                                height: 25,
                                padding: '0 8px',
                                borderRadius: 6.5,
                                background: 'var(--sm-accent-soft)',
                                color: 'var(--sm-accent-ink)',
                                border: '1px solid color-mix(in srgb,var(--sm-accent) 55%,transparent)',
                                fontSize: 11,
                                fontWeight: 600,
                                display: 'inline-flex',
                                alignItems: 'center',
                                gap: 4,
                                cursor: 'pointer',
                              }}
                            >
                              <SfIcon name="arrow.up.right.square" pt={10.5} /> {t(lang, '进行身份验证', 'Authenticate')}
                            </button>
                          )}
                          {srv.status === 'error' && (
                            <span style={{ fontSize: 11.2, color: 'var(--sm-status-danger)' }}>{t(lang, '需要处理', 'Needs Attention')}</span>
                          )}
                          <ThemedSwitch
                            checked={srv.enabled}
                            onChange={async (v) => {
                              setMcpServers((prev) => prev.map((x) => (x.id === srv.id ? { ...x, enabled: v } : x)));
                              await safeInvoke('toggle_mcp_server_state', { id: srv.id, enabled: v, disabledTools: null });
                            }}
                          />
                          <button
                            type="button"
                            className="sm-btn-24"
                            disabled={mcpBusy === srv.id}
                            data-sm-tip={t(lang, '重新连接并拉取工具', 'Reconnect & Probe')}
                            aria-label="Reconnect"
                            onClick={async () => {
                              if (mcpBusy === srv.id) return;
                              setMcpBusy(srv.id);
                              try {
                                const probed = await safeInvoke<Parameters<typeof mapBackendMcp>[0][number]>('probe_mcp_server_cmd', { id: srv.id });
                                if (probed) {
                                  refreshMcpServers();
                                  emitToast(
                                    probed.status === 'connected'
                                      ? t(lang, `${srv.name} 连接成功 · ${probed.tools.length} 个工具`, `${srv.name} connected (${probed.tools.length} tools)`)
                                      : probed.lastError || t(lang, `${srv.name} 需要处理`, `${srv.name} probe failed`),
                                    { tone: probed.status === 'connected' ? 'default' : 'error' },
                                  );
                                }
                              } catch (e) {
                                emitToast(String(e), { tone: 'error' });
                              } finally {
                                setMcpBusy(null);
                              }
                            }}
                          >
                            <SfIcon name="arrow.clockwise" pt={11.5} />
                          </button>
                          <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
                          <button
                            type="button"
                            className="sm-btn-24"
                            style={{ color: 'var(--sm-status-danger)' }}
                            data-sm-tip={t(lang, '删除服务器与密钥', 'Delete')}
                            aria-label="Delete"
                            onClick={async () => {
                              const next = await safeInvoke<Parameters<typeof mapBackendMcp>[0]>('delete_mcp_server', { id: srv.id });
                              if (next) setMcpServers(mapBackendMcp(next));
                              else setMcpServers((prev) => prev.filter((x) => x.id !== srv.id));
                            }}
                          >
                            <SfIcon name="trash" pt={11.5} />
                          </button>
                        </div>
                      </div>
                      {srv.lastVerified && (
                        <div className="tabular" style={{ fontSize: 10.6, color: 'var(--sm-text-secondary)', paddingLeft: 18, marginTop: 3 }}>
                          {t(lang, `上次验证：${srv.lastVerified}`, `Verified: ${srv.lastVerified}`)}
                        </div>
                      )}
                    </div>

                    {expanded && visibleTools.length > 0 && (
                      <div style={{ paddingTop: 7, borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 5 }}>
                        {visibleTools.map((tl) => (
                          <button
                            key={tl.name}
                            type="button"
                            onClick={async () => {
                              const nextTools = srv.tools.map((item) =>
                                item.name === tl.name ? { ...item, enabled: !item.enabled } : item,
                              );
                              setMcpServers((prev) =>
                                prev.map((x) => (x.id === srv.id ? { ...x, tools: nextTools } : x)),
                              );
                              const disabledTools = nextTools.filter((item) => !item.enabled).map((item) => item.name);
                              await safeInvoke('toggle_mcp_server_state', {
                                id: srv.id,
                                enabled: null,
                                disabledTools,
                              });
                            }}
                            style={{
                              padding: '6px 8px',
                              borderRadius: 6.5,
                              border: 0,
                              background: 'var(--sm-control-fill)',
                              display: 'flex',
                              alignItems: 'center',
                              justifyContent: 'space-between',
                              gap: 8,
                              textAlign: 'left',
                              cursor: 'pointer',
                            }}
                          >
                            <div style={{ display: 'flex', alignItems: 'flex-start', gap: 7 }}>
                              <span style={{ color: tl.enabled ? 'var(--sm-accent)' : 'var(--sm-text-tertiary)', paddingTop: 1 }}>
                                <SfIcon name={tl.enabled ? 'checkmark.square.fill' : 'square'} pt={13} />
                              </span>
                              <div>
                                <div style={{ fontFamily: 'var(--font-mono)', fontSize: 11.5, fontWeight: 500 }}>{tl.name}</div>
                                <div style={{ fontSize: 10.6, color: 'var(--sm-text-secondary)' }}>{tl.desc}</div>
                              </div>
                            </div>
                            <span
                              style={{
                                padding: '2px 5.5px',
                                borderRadius: 4.5,
                                background: tl.mutating
                                  ? 'color-mix(in srgb,var(--sm-status-warning) 16%,transparent)'
                                  : 'color-mix(in srgb,var(--sm-status-success) 16%,transparent)',
                                color: tl.mutating ? 'var(--sm-status-warning)' : 'var(--sm-status-success)',
                                fontSize: 9.6,
                                fontWeight: 600,
                              }}
                            >
                              {tl.mutating ? t(lang, '写入', 'Write') : t(lang, '只读', 'Read')}
                            </span>
                          </button>
                        ))}
                      </div>
                    )}

                    {srv.errorMessage && (
                      <div style={{ paddingTop: 6, borderTop: '1px solid var(--sm-border-subtle)', color: 'var(--sm-status-danger)', fontSize: 11.5 }}>
                        {srv.errorMessage}
                      </div>
                    )}
                  </div>
                );
              })}
            </div>
          </div>
        );
      }

      case 'ocr':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="text.viewfinder" pt={14} />}
              title={t(lang, 'OCR 与翻译', 'OCR & Translation')}
              subtitle={t(lang, '离线 Windows.Media.Ocr / RapidOCR 识字与双栏翻译配置。', 'Offline OCR and dual-pane translation settings.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '识别后自动复制', 'Auto-Copy OCR Text')}
                subtitle={t(lang, '同步写入系统剪贴板与历史记录', 'Also copies extracted text to clipboard and history')}
                right={<ThemedSwitch checked={state.autoCopyAfterOcr} onChange={(v) => onChange({ autoCopyAfterOcr: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认合并段落断行', 'Merge Paragraph Line Breaks')}
                subtitle={t(lang, '清理 PDF 与论文截图中的多余换行', 'Removes stray line breaks from PDFs and articles')}
                right={<ThemedSwitch checked={state.mergeOcrLineBreaks} onChange={(v) => onChange({ mergeOcrLineBreaks: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, 'AI 增强视觉模型（VLM）', 'AI Vision Model (VLM)')}
                right={
                  <input autoComplete="off"
                    value={state.vlmModel ?? ''}
                    onChange={(e) => onChange({ vlmModel: e.target.value })}
                    placeholder={t(lang, '留空则沿用默认对话模型', 'Uses default chat model if blank')}
                    style={{ ...inputStyle, width: SETTINGS_CONTROL_W, fontFamily: 'var(--font-mono)', fontSize: 11.2 }}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '离线 OCR 引擎', 'Offline OCR Engine')}
                subtitle={
                  onnxStatusText
                    ? t(lang, `已装增强模型：${onnxStatusText}`, `Installed: ${onnxStatusText}`)
                    : t(lang, '默认 Windows.Media.Ocr，可选按需下载 RapidOCR / ONNX 增强', 'Windows.Media.Ocr default; optional RapidOCR / ONNX')
                }
                right={
                  <div style={{ display: 'flex', gap: 4, alignItems: 'center', width: SETTINGS_CONTROL_W, flexShrink: 0 }}>
                    <ThemedSelect
                      ariaLabel={t(lang, '离线 OCR 引擎', 'Offline OCR Engine')}
                      value={state.ocrEngine}
                      onChange={(v) => onChange({ ocrEngine: v as SettingsState['ocrEngine'] })}
                      width={136}
                      menuWidth={168}
                      align="right"
                      options={[
                        { value: 'windows_media_ocr', label: 'Windows.Media.Ocr' },
                        { value: 'onnx_offline', label: 'RapidOCR / ONNX' },
                      ]}
                    />
                    <SecondaryButton
                      disabled={busyOnnx}
                      onClick={async () => {
                        if (busyOnnx) return;
                        setBusyOnnx(true);
                        try {
                          if (onnxInstalledLocal) {
                            await safeInvoke('delete_onnx_model_cmd');
                            setOnnxInstalledLocal(false);
                            onChange({ onnxInstalled: false, ocrEngine: 'windows_media_ocr' });
                            setOnnxStatusText('');
                            emitToast(t(lang, '已删除离线 ONNX 模型并切回 Windows.Media.Ocr', 'Deleted ONNX model'));
                          } else {
                            const st = await safeInvoke<{ installed?: boolean; state?: string; sizeBytes?: number; modelId?: string; modelDir?: string }>('get_onnx_model_status');
                            if (st?.installed || st?.state === 'installed') {
                              const mb = ((st.sizeBytes || 0) / (1024 * 1024)).toFixed(1);
                              setOnnxInstalledLocal(true);
                              onChange({ onnxInstalled: true });
                              setOnnxStatusText(`${st.modelId || 'rapidocr-v4'} (${mb} MB)`);
                              emitToast(t(lang, '离线 ONNX 模型已就绪', 'ONNX model ready'));
                            } else {
                              emitToast(
                                t(
                                  lang,
                                  `未检测到 ONNX 模型文件（目录：${st?.modelDir || '%LOCALAPPDATA%\\ScreenMind\\models\\ocr'}），当前自动使用 Windows.Media.Ocr`,
                                  `ONNX model files not found in ${st?.modelDir || 'models/ocr'}; using Windows.Media.Ocr`,
                                ),
                              );
                            }
                          }
                        } catch (e) {
                          emitToast(String(e), { tone: 'error' });
                        } finally {
                          setBusyOnnx(false);
                        }
                      }}
                    >
                      {busyOnnx ? t(lang, '检查中…', 'Checking…') : onnxInstalledLocal ? t(lang, '删除模型', 'Delete') : t(lang, '检查增强', 'Check ONNX')}
                    </SecondaryButton>
                  </div>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认翻译目标语言', 'Default Target Language')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '默认翻译目标语言', 'Default Target Language')}
                    value={state.translateTarget}
                    onChange={(v) => onChange({ translateTarget: v })}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    options={[
                      { value: '简体中文', label: '简体中文' },
                      { value: 'English', label: 'English' },
                      { value: '日本語', label: '日本語' },
                      { value: '한국어', label: '한국어' },
                    ]}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认翻译风格', 'Default Translation Style')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '默认翻译风格', 'Default Translation Style')}
                    value={state.translateStyle}
                    onChange={(v) => onChange({ translateStyle: v })}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    options={[
                      { value: '技术文档 · 精准直白', label: t(lang, '技术文档 · 精准直白', 'Technical · Direct') },
                      { value: '自然流畅 · 地道表达', label: t(lang, '自然流畅 · 地道表达', 'Natural · Idiomatic') },
                      { value: '学术论文 · 严谨正式', label: t(lang, '学术论文 · 严谨正式', 'Academic · Formal') },
                    ]}
                  />
                }
              />
            </SettingsCard>
          </div>
        );

      case 'search': {
        const renderExpandedConfig = (eng: UnifiedWebEngine) => {
          if (eng.kind === 'api') {
            return (
              <div
                style={{
                  margin: '4px 0 8px 36px',
                  padding: 10,
                  borderRadius: 8,
                  background: 'color-mix(in srgb, var(--sm-control-fill) 65%, transparent)',
                  border: '1px solid var(--sm-border-subtle)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 8,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <span style={{ width: 62, fontSize: 11.4, color: 'var(--sm-text-secondary)' }}>API Key</span>
                  {engineHasKey[eng.id] && (
                    <span className="sm-badge sm-badge-ok" style={{ fontSize: 9.5, flexShrink: 0 }}>
                      ● {t(lang, '已存', 'Saved')}
                    </span>
                  )}
                  <input autoComplete="off" spellCheck={false}
                    type="password"
                    value={engineApiKeys[eng.id] ?? ''}
                    onChange={(e) => setEngineApiKeys((p) => ({ ...p, [eng.id]: e.target.value }))}
                    placeholder={engineHasKey[eng.id] ? '••••••••••••' : t(lang, '输入 API Key（加密存至凭据管理器）', 'Enter API Key (stored in Credential Manager)')}
                    style={{ ...inputStyle, flex: 1, height: 26, fontFamily: 'var(--font-mono)', fontSize: 11 }}
                  />
                  <PrimaryButton
                    style={{ height: 26, padding: '0 9px', fontSize: 11.2 }}
                    onClick={async () => {
                      const val = (engineApiKeys[eng.id] ?? '').trim();
                      if (!val) return;
                      await safeInvoke('save_secret', { namespace: 'search', id: eng.id, value: val });
                      setEngineApiKeys((p) => ({ ...p, [eng.id]: '' }));
                      setEngineHasKey((p) => ({ ...p, [eng.id]: true }));
                      emitToast(t(lang, `${eng.nameZh} API Key 已加密保存`, `Saved ${eng.nameEn} API key`));
                    }}
                  >
                    {t(lang, '保存', 'Save')}
                  </PrimaryButton>
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <span style={{ width: 62, fontSize: 11.4, color: 'var(--sm-text-secondary)' }}>{t(lang, '适用场景', 'When')}</span>
                  <input autoComplete="off"
                    value={t(lang, eng.hintZh ?? '', eng.hintEn ?? '')}
                    onChange={(e) =>
                      syncWebEnginesToSettings(
                        webEngines.map((x) => (x.id === eng.id ? { ...x, hintZh: e.target.value, hintEn: e.target.value } : x)),
                      )
                    }
                    style={{ ...inputStyle, flex: 1, height: 26, fontSize: 11.2 }}
                  />
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <SecondaryButton
                    style={{ height: 24, fontSize: 11 }}
                    disabled={testingEngineId === eng.id}
                    onClick={async () => {
                      if (testingEngineId) return;
                      setTestingEngineId(eng.id);
                      try {
                        const res = await safeInvoke<{ ok?: boolean; message: string }>('test_web_search_engine', { engineId: eng.id, query: 'ScreenMind' });
                        emitToast(res?.message || t(lang, `已完成 ${eng.nameZh} 检查`, `Checked ${eng.nameEn}`), {
                          tone: res && res.ok === false ? 'error' : 'default',
                        });
                      } catch (e) {
                        emitToast(String(e), { tone: 'error' });
                      } finally {
                        setTestingEngineId(null);
                      }
                    }}
                  >
                    {testingEngineId === eng.id ? t(lang, '测试中…', 'Testing…') : t(lang, '测试搜索', 'Test Search')}
                  </SecondaryButton>
                  <SecondaryButton style={{ height: 24, fontSize: 11 }} onClick={() => setExpandedEngineId(null)}>
                    {t(lang, '收起', 'Done')}
                  </SecondaryButton>
                </div>
              </div>
            );
          }
          if (eng.kind === 'searxng') {
            return (
              <div
                style={{
                  margin: '4px 0 8px 36px',
                  padding: 10,
                  borderRadius: 8,
                  background: 'color-mix(in srgb, var(--sm-control-fill) 65%, transparent)',
                  border: '1px solid var(--sm-border-subtle)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 8,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <span style={{ width: 62, fontSize: 11.4, color: 'var(--sm-text-secondary)' }}>{t(lang, '实例地址', 'Base URL')}</span>
                  <input autoComplete="off"
                    value={state.searxngBaseUrl || eng.domain}
                    onChange={(e) => {
                      const val = e.target.value;
                      onChange({ searxngBaseUrl: val });
                      syncWebEnginesToSettings(webEngines.map((x) => (x.id === eng.id ? { ...x, domain: val } : x)));
                    }}
                    style={{ ...inputStyle, flex: 1, height: 26, fontFamily: 'var(--font-mono)', fontSize: 11 }}
                  />
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <SecondaryButton
                    style={{ height: 24, fontSize: 11 }}
                    disabled={testingEngineId === 'searxng'}
                    onClick={async () => {
                      if (testingEngineId) return;
                      setTestingEngineId('searxng');
                      try {
                        const res = await safeInvoke<{ ok?: boolean; message: string }>('test_web_search_engine', { engineId: 'searxng', query: 'ScreenMind' });
                        emitToast(res?.message || t(lang, '已完成 SearXNG 探测', 'Probed SearXNG'), {
                          tone: res && res.ok === false ? 'error' : 'default',
                        });
                      } catch (e) {
                        emitToast(String(e), { tone: 'error' });
                      } finally {
                        setTestingEngineId(null);
                      }
                    }}
                  >
                    {testingEngineId === 'searxng' ? t(lang, '测试中…', 'Testing…') : t(lang, '测试搜索', 'Test Search')}
                  </SecondaryButton>
                  <SecondaryButton style={{ height: 24, fontSize: 11 }} onClick={() => setExpandedEngineId(null)}>
                    {t(lang, '收起', 'Done')}
                  </SecondaryButton>
                </div>
              </div>
            );
          }
          if (eng.kind === 'mcp') {
            return (
              <div
                style={{
                  margin: '4px 0 8px 36px',
                  padding: 10,
                  borderRadius: 8,
                  background: 'color-mix(in srgb, var(--sm-control-fill) 65%, transparent)',
                  border: '1px solid var(--sm-border-subtle)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 8,
                }}
              >
                <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', lineHeight: 1.45 }}>
                  {t(
                    lang,
                    '开启后，将自动调用当前在「偏好设置 → MCP 扩展」中已启用的搜索类 MCP 工具。',
                    'Automatically invokes enabled search MCP tools from Preferences → MCP Extensions.',
                  )}
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                  <SecondaryButton style={{ height: 24, fontSize: 11 }} onClick={() => setActiveTab('mcp')}>
                    {t(lang, '管理 MCP 工具', 'Manage MCP Tools')}
                  </SecondaryButton>
                  <SecondaryButton style={{ height: 24, fontSize: 11 }} onClick={() => setExpandedEngineId(null)}>
                    {t(lang, '收起', 'Done')}
                  </SecondaryButton>
                </div>
              </div>
            );
          }
          return (
            <div
              style={{
                margin: '4px 0 8px 36px',
                padding: 10,
                borderRadius: 8,
                background: 'color-mix(in srgb, var(--sm-control-fill) 65%, transparent)',
                border: '1px solid var(--sm-border-subtle)',
                display: 'flex',
                flexDirection: 'column',
                gap: 8,
              }}
            >
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <span style={{ width: 62, fontSize: 11.4, color: 'var(--sm-text-secondary)' }}>{t(lang, '名称', 'Name')}</span>
                  <input autoComplete="off"
                    value={t(lang, eng.nameZh, eng.nameEn)}
                    onChange={(e) =>
                      syncWebEnginesToSettings(
                        webEngines.map((x) => (x.id === eng.id ? { ...x, nameZh: e.target.value, nameEn: e.target.value } : x)),
                      )
                    }
                    style={{ ...inputStyle, flex: 1, height: 26, fontSize: 11.2 }}
                  />
                </div>
                <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                  <span style={{ width: 62, fontSize: 11.4, color: 'var(--sm-text-secondary)' }}>{t(lang, 'URL 模板', 'URL')}</span>
                  <input autoComplete="off"
                    value={eng.url ?? `https://${eng.domain}/search?q={query}`}
                    onChange={(e) =>
                      syncWebEnginesToSettings(
                        webEngines.map((x) => (x.id === eng.id ? { ...x, url: e.target.value } : x)),
                      )
                    }
                    style={{ ...inputStyle, flex: 1, height: 26, fontFamily: 'var(--font-mono)', fontSize: 10.8 }}
                  />
                </div>
              <div>
                <div style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)', marginBottom: 4 }}>
                  {t(lang, 'DOM 抽取脚本（留空使用默认内置脚本）', 'DOM Extraction Script (leave blank for built-in)')}
                </div>
                <textarea
                  value={engineDomScripts[eng.id] ?? ''}
                  onChange={(e) => {
                    const nextScripts = { ...engineDomScripts, [eng.id]: e.target.value };
                    setEngineDomScripts(nextScripts);
                    syncWebEnginesToSettings(webEngines, nextScripts);
                  }}
                  placeholder="function extract({ document, query }) { return { status: 'ok', results: [] }; }"
                  style={{
                    width: '100%',
                    height: 64,
                    padding: '7px 8px',
                    borderRadius: 6,
                    background: 'var(--sm-card-surface)',
                    border: '1px solid var(--sm-border-card)',
                    fontFamily: 'var(--font-mono)',
                    fontSize: 10.4,
                    color: 'var(--sm-text-primary)',
                    resize: 'vertical',
                    outline: 'none',
                  }}
                />
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between' }}>
                <SecondaryButton
                  style={{ height: 24, fontSize: 11 }}
                  disabled={testingEngineId === eng.id}
                  onClick={async () => {
                    if (testingEngineId) return;
                    setTestingEngineId(eng.id);
                    try {
                      const res = await safeInvoke<{ ok?: boolean; message: string }>('test_web_search_engine', { engineId: eng.id, query: 'ScreenMind' });
                      emitToast(res?.message || t(lang, `已完成 ${eng.nameZh} 搜索探测`, `Tested ${eng.nameEn}`), {
                        tone: res && res.ok === false ? 'error' : 'default',
                      });
                    } catch (e) {
                      emitToast(String(e), { tone: 'error' });
                    } finally {
                      setTestingEngineId(null);
                    }
                  }}
                >
                  {testingEngineId === eng.id ? t(lang, '测试中…', 'Testing…') : t(lang, '测试搜索', 'Test Search')}
                </SecondaryButton>
                <SecondaryButton style={{ height: 24, fontSize: 11 }} onClick={() => setExpandedEngineId(null)}>
                  {t(lang, '收起', 'Done')}
                </SecondaryButton>
              </div>
            </div>
          );
        };

        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="magnifyingglass" pt={14} />}
              title={t(lang, '搜索与联网', 'Search & Web')}
              subtitle={t(lang, '统一管理所有 AI 联网与划词搜索引擎，支持拖拽排优与自动回退。', 'Manage all AI web search and selection engines in one unified fallback list.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认开启 AI 联网', 'Enable Web Search by Default')}
                subtitle={t(lang, '新会话默认启用实时网页检索', 'Auto-enable live web search in new AI chats')}
                right={<ThemedSwitch checked={defaultWebSearch} onChange={(v) => onChange({ defaultWebSearch: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '附带来源引用角标', 'Include Source Citations')}
                subtitle={t(lang, '在回答中标注 [1][2] 原始链接', 'Append [1][2] source links to answers')}
                right={<ThemedSwitch checked={state.includeCitations} onChange={(v) => onChange({ includeCitations: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '中文垂直意图路由', 'Chinese Vertical Intent Routing')}
                subtitle={t(lang, '中文查询自动切 cn.bing，含知乎/微信/头条时优先对应引擎', 'Auto-use cn.bing & promote Zhihu/WeChat/Toutiao for Chinese queries')}
                right={<ThemedSwitch checked={state.chineseVerticalRouting} onChange={(v) => onChange({ chineseVerticalRouting: v })} />}
              />
            </SettingsCard>

            <div>
              <div style={{ fontSize: 13, fontWeight: 600, marginBottom: 2 }}>{t(lang, '联网搜索引擎', 'Search Engines')}</div>
              <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', lineHeight: 1.4 }}>
                {t(
                  lang,
                  '设置搜索引擎的尝试顺序，第一个启用的引擎为首选。免 Key、API、自托管与自定义引擎统一排序；被拦截、无结果或失败时自动回退至下一个。',
                  'Set priority order for all engines (no-key, API, self-hosted, MCP, custom). The first enabled engine is preferred and falls back automatically.',
                )}
              </div>
            </div>

            <SettingsCard>
              {webEngines.map((eng, idx) => {
                const isExp = expandedEngineId === eng.id;
                const firstEnabledIdx = webEngines.findIndex((x) => x.enabled);
                const isPref = eng.enabled && idx === firstEnabledIdx;
                const hint = t(lang, eng.hintZh ?? '', eng.hintEn ?? '');
                return (
                  <React.Fragment key={eng.id}>
                    {idx > 0 && <SettingsDivider />}
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8, padding: '5px 0' }}>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 8, minWidth: 0, flex: 1 }}>
                        <button
                          type="button"
                          className="sm-btn-24"
                          data-sm-tip={t(lang, '上移优先级', 'Move up')} aria-label={t(lang, '上移优先级', 'Move up')}
                          style={{ color: 'var(--sm-text-tertiary)' }}
                          onClick={() => {
                            if (idx === 0) return;
                            const copy = [...webEngines];
                            [copy[idx - 1], copy[idx]] = [copy[idx], copy[idx - 1]];
                            syncWebEnginesToSettings(copy);
                          }}
                        >
                          <SfIcon name="line.3.horizontal" pt={10.5} />
                        </button>
                        <span className="tabular" style={{ width: 16, textAlign: 'center', fontFamily: 'var(--font-mono)', fontSize: 11.5, color: 'var(--sm-text-secondary)', flexShrink: 0 }}>
                          {idx + 1}
                        </span>
                        <button
                          type="button"
                          onClick={() => setExpandedEngineId(isExp ? null : eng.id)}
                          style={{ border: 0, background: 'none', color: 'inherit', padding: 0, textAlign: 'left', minWidth: 0, flex: 1, cursor: 'pointer' }}
                        >
                          <div style={{ display: 'flex', alignItems: 'center', gap: 5, flexWrap: 'wrap' }}>
                            <span style={{ fontSize: 12.8, fontWeight: 600 }}>{t(lang, eng.nameZh, eng.nameEn)}</span>
                            {isPref && (
                              <span style={{ padding: '1.5px 5px', borderRadius: 4.5, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 9.6, fontWeight: 600 }}>
                                {t(lang, '首选', 'Preferred')}
                              </span>
                            )}
                            <span style={{ padding: '1.5px 5px', borderRadius: 4.5, background: 'var(--sm-control-fill)', border: '0.8px solid var(--sm-border-subtle)', color: 'var(--sm-text-secondary)', fontSize: 9.6, fontWeight: 500 }}>
                              {t(lang, eng.badgeZh, eng.badgeEn)}
                            </span>
                          </div>
                          <div style={{ fontSize: 10.6, color: 'var(--sm-text-secondary)', marginTop: 1, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                            <span style={{ fontFamily: 'var(--font-mono)' }}>{eng.domain}</span>
                            {hint && <span> · {hint}</span>}
                          </div>
                        </button>
                      </div>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 6, flexShrink: 0 }}>
                        <button
                          type="button"
                          onClick={() => setExpandedEngineId(isExp ? null : eng.id)}
                          aria-label={`Expand ${eng.id}`}
                          style={{ border: 0, background: 'none', width: 20, height: 24, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-text-tertiary)', cursor: 'pointer', padding: 0 }}
                        >
                          <SfIcon name={isExp ? 'chevron.down' : 'chevron.right'} pt={10} />
                        </button>
                        <ThemedSwitch
                          checked={eng.enabled}
                          onChange={(v) => syncWebEnginesToSettings(webEngines.map((x) => (x.id === eng.id ? { ...x, enabled: v } : x)))}
                        />
                        <span style={{ position: 'relative', display: 'inline-flex' }}>
                          <button
                            type="button"
                            className={`sm-btn-24 ${engineMenuId === eng.id ? 'is-active' : ''}`}
                            style={{ color: 'var(--sm-text-secondary)' }}
                            data-sm-tip={t(lang, '更多操作', 'More actions')}
                            aria-label={t(lang, '更多操作', 'More actions')}
                            onClick={() => setEngineMenuId(engineMenuId === eng.id ? null : eng.id)}
                          >
                            <SfIcon name="ellipsis" pt={12} />
                          </button>
                          <CompactPopover
                            open={engineMenuId === eng.id}
                            onClose={() => setEngineMenuId(null)}
                            width={172}
                            align="right"
                            style={{ padding: 5 }}
                          >
                            <button
                              type="button"
                              className="sm-pop-row"
                              onClick={() => {
                                syncWebEnginesToSettings([webEngines[idx], ...webEngines.filter((_, i) => i !== idx)]);
                                setEngineMenuId(null);
                                emitToast(t(lang, `已将 ${eng.nameZh} 设为首选并保存`, `Promoted ${eng.nameEn} to #1`));
                              }}
                            >
                              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                <SfIcon name="arrow.up.to.line" pt={11} /> {t(lang, '设为首选', 'Set Preferred')}
                              </span>
                            </button>
                            <button
                              type="button"
                              className="sm-pop-row"
                              disabled={idx === 0}
                              style={{ opacity: idx === 0 ? 0.4 : 1 }}
                              onClick={() => {
                                if (idx === 0) return;
                                const copy = [...webEngines];
                                [copy[idx - 1], copy[idx]] = [copy[idx], copy[idx - 1]];
                                syncWebEnginesToSettings(copy);
                                setEngineMenuId(null);
                              }}
                            >
                              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                <SfIcon name="arrow.up" pt={11} /> {t(lang, '上移一位', 'Move Up')}
                              </span>
                            </button>
                            <button
                              type="button"
                              className="sm-pop-row"
                              disabled={idx === webEngines.length - 1}
                              style={{ opacity: idx === webEngines.length - 1 ? 0.4 : 1 }}
                              onClick={() => {
                                if (idx === webEngines.length - 1) return;
                                const copy = [...webEngines];
                                [copy[idx], copy[idx + 1]] = [copy[idx + 1], copy[idx]];
                                syncWebEnginesToSettings(copy);
                                setEngineMenuId(null);
                              }}
                            >
                              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                <SfIcon name="arrow.down" pt={11} /> {t(lang, '下移一位', 'Move Down')}
                              </span>
                            </button>
                            <div className="sm-menu-sep" />
                            <button
                              type="button"
                              className="sm-pop-row"
                              onClick={() => {
                                setExpandedEngineId(isExp ? null : eng.id);
                                setEngineMenuId(null);
                              }}
                            >
                              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                <SfIcon name="slider.horizontal.3" pt={11} /> {t(lang, '展开配置', 'Configure')}
                              </span>
                            </button>
                            <button
                              type="button"
                              className="sm-pop-row"
                              onClick={async () => {
                                setEngineMenuId(null);
                                const res = await safeInvoke<{ message: string }>('test_web_search_engine', { engineId: eng.id, query: 'ScreenMind' });
                                emitToast(res?.message || t(lang, `已完成 ${eng.nameZh} 搜索探测`, `Tested ${eng.nameEn}`));
                              }}
                            >
                              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                <SfIcon name="magnifyingglass" pt={11} /> {t(lang, '测试搜索', 'Test Search')}
                              </span>
                            </button>
                          </CompactPopover>
                        </span>
                      </div>
                    </div>
                    {isExp && renderExpandedConfig(eng)}
                  </React.Fragment>
                );
              })}
            </SettingsCard>

            {searchAddOpen ? (
              <div className="sm-card" style={{ padding: '12px 15px', display: 'flex', flexDirection: 'column', gap: 9 }}>
                <div>
                  <div style={{ fontSize: 12.8, fontWeight: 600 }}>{t(lang, '添加自定义搜索引擎', 'Add Custom Search Engine')}</div>
                  <div style={{ fontSize: 11, color: 'var(--sm-text-secondary)', marginTop: 1 }}>
                    {t(lang, '同时可用于 AI 联网与划词搜索', 'Works for both AI web search and selection search')}
                  </div>
                </div>
                <input autoComplete="off"
                  value={newEngineName}
                  onChange={(e) => setNewEngineName(e.target.value)}
                  placeholder={t(lang, '名称（例如：MDN Docs）', 'Name (e.g. MDN Docs)')}
                  style={{ ...inputStyle, width: '100%' }}
                />
                <input autoComplete="off"
                  value={newEngineUrl}
                  onChange={(e) => setNewEngineUrl(e.target.value)}
                  placeholder="https://developer.mozilla.org/search?q={query}"
                  style={{ ...inputStyle, width: '100%', fontFamily: 'var(--font-mono)', fontSize: 11 }}
                />
                <input autoComplete="off"
                  value={newEngineHint}
                  onChange={(e) => setNewEngineHint(e.target.value)}
                  placeholder={t(lang, '适用场景提示（可选）', 'When to use hint (optional)')}
                  style={{ ...inputStyle, width: '100%' }}
                />
                <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 6, paddingTop: 4, borderTop: '1px solid var(--sm-border-subtle)' }}>
                  <SecondaryButton onClick={() => setSearchAddOpen(false)}>{t(lang, '取消', 'Cancel')}</SecondaryButton>
                  <PrimaryButton
                    onClick={() => {
                      const name = newEngineName.trim() || t(lang, '自定义引擎', 'Custom Engine');
                      const url = newEngineUrl.trim() || 'https://search.example.com?q={query}';
                      let domain = url;
                      try {
                        domain = new URL(url.replace('{query}', 'test')).host;
                      } catch {
                        // keep raw
                      }
                      syncWebEnginesToSettings([
                        ...webEngines,
                        {
                          id: `custom-${Date.now()}`,
                          kind: 'web',
                          nameZh: name,
                          nameEn: name,
                          domain,
                          url,
                          hintZh: newEngineHint.trim() || undefined,
                          hintEn: newEngineHint.trim() || undefined,
                          badgeZh: '自定义',
                          badgeEn: 'Custom',
                          enabled: true,
                        },
                      ]);
                      setNewEngineName('');
                      setNewEngineUrl('');
                      setNewEngineHint('');
                      setSearchAddOpen(false);
                      emitToast(t(lang, `已添加搜索引擎「${name}」`, `Added engine "${name}"`));
                    }}
                  >
                    {t(lang, '保存引擎', 'Save Engine')}
                  </PrimaryButton>
                </div>
              </div>
            ) : (
              <button
                type="button"
                onClick={() => setSearchAddOpen(true)}
                style={{
                  width: '100%',
                  height: 36,
                  borderRadius: 10,
                  background: 'var(--sm-card-surface)',
                  border: '1px solid var(--sm-border-card)',
                  color: 'var(--sm-text-primary)',
                  fontSize: 12.2,
                  fontWeight: 500,
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  gap: 5,
                  cursor: 'pointer',
                }}
              >
                <SfIcon name="plus" pt={11.5} /> {t(lang, '添加引擎', 'Add Engine')}
              </button>
            )}
          </div>
        );
      }

      case 'voice': {
        const isWhisper = state.voiceEngine === 'openai_whisper';
        const litBars = Math.round(micLevel * 18);
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="waveform.and.mic" pt={14} />}
              title={t(lang, '语音输入', 'Voice Input')}
              subtitle={t(lang, 'AI 对话语音转文字引擎与快捷键 (Ctrl+Shift+M)。', 'Voice dictation engine and shortcut (Ctrl+Shift+M).')}
            />

            {/* Section 1: 2 Engine Cards */}
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
              <button
                type="button"
                onClick={() => onChange({ voiceEngine: 'windows_speech' })}
                style={{
                  textAlign: 'left',
                  padding: 12,
                  borderRadius: 11,
                  background: 'var(--sm-card-surface)',
                  border: !isWhisper ? '1.6px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 5,
                  cursor: 'pointer',
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: 12.4, fontWeight: 600 }}>
                    <SfIcon name="waveform" pt={12} /> {t(lang, 'Windows 原生语音识别', 'Windows Native Speech')}
                  </span>
                  {!isWhisper && (
                    <span style={{ color: 'var(--sm-accent)' }}>
                      <SfIcon name="checkmark.circle.fill" pt={13.5} />
                    </span>
                  )}
                </div>
                <div>
                  <span style={{ padding: '1.5px 6px', borderRadius: 999, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 10, fontWeight: 600 }}>
                    {t(lang, '推荐 · 实时上屏', 'Recommended · Live')}
                  </span>
                </div>
                <div style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)', lineHeight: 1.4 }}>
                  {t(lang, '免费低延迟，优先端侧离线识别，边说边上屏。', 'Free low-latency on-device recognition with live transcription.')}
                </div>
              </button>
              <button
                type="button"
                onClick={() => onChange({ voiceEngine: 'openai_whisper' })}
                style={{
                  textAlign: 'left',
                  padding: 12,
                  borderRadius: 11,
                  background: 'var(--sm-card-surface)',
                  border: isWhisper ? '1.6px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 5,
                  cursor: 'pointer',
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: 12.4, fontWeight: 600 }}>
                    <SfIcon name="cloud" pt={12} /> {t(lang, 'Whisper 接口', 'Whisper API')}
                  </span>
                  {isWhisper && (
                    <span style={{ color: 'var(--sm-accent)' }}>
                      <SfIcon name="checkmark.circle.fill" pt={13.5} />
                    </span>
                  )}
                </div>
                <div>
                  <span style={{ padding: '1.5px 6px', borderRadius: 999, background: 'var(--sm-control-fill)', color: 'var(--sm-text-secondary)', fontFamily: 'var(--font-mono)', fontSize: 10 }}>
                    /audio/transcriptions
                  </span>
                </div>
                <div style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)', lineHeight: 1.4 }}>
                  {t(lang, '兼容 OpenAI / Groq / 本地 whisper.cpp，专业术语更准。', 'Compatible with OpenAI / Groq / local whisper.cpp endpoints.')}
                </div>
              </button>
            </div>

            {/* Section 2: Recognition Behavior */}
            <SettingsCard>
              <SettingsRow
                title={t(lang, '语音识别语种', 'Recognition Language')}
                subtitle={t(lang, '影响原生语音识别模型及 Whisper 语言提示', 'Sets native speech locale and Whisper language hint')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '语音识别语种', 'Recognition Language')}
                    value={state.voiceLocale}
                    onChange={(v) => onChange({ voiceLocale: v })}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    options={[
                      { value: 'zh-CN', label: t(lang, '简体中文（普通话）', 'Chinese (Mandarin)') },
                      { value: 'en-US', label: 'English (US)' },
                      { value: 'ja-JP', label: '日本語' },
                      { value: 'ko-KR', label: '한국어' },
                      { value: 'zh-HK', label: '粵語 (HK)' },
                      { value: 'zh-TW', label: '繁體中文 (TW)' },
                    ]}
                  />
                }
              />
              {!isWhisper && (
                <>
                  <SettingsDivider />
                  <SettingsRow
                    title={t(lang, '优先离线识别', 'Prefer On-Device')}
                    subtitle={t(lang, '优先使用本机离线语音模型，减少网络依赖', 'Prefer local offline speech model when installed')}
                    right={<ThemedSwitch checked={voicePreferOffline} onChange={(v) => onChange({ voicePreferOffline: v })} />}
                  />
                </>
              )}
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '静音自动停止', 'Auto-Stop on Silence')}
                subtitle={t(lang, '持续静音超过设定时长自动结束录音', 'Stops recording after continuous silence')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '静音自动停止', 'Auto-Stop on Silence')}
                    value={String(state.voiceSilenceSecs)}
                    onChange={(v) => onChange({ voiceSilenceSecs: Number(v) })}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    options={[
                      { value: '1.5', label: t(lang, '1.5 秒', '1.5s') },
                      { value: '2.5', label: t(lang, '2.5 秒（推荐）', '2.5s (Recommended)') },
                      { value: '4', label: t(lang, '4.0 秒', '4.0s') },
                    ]}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '说完后自动发送', 'Auto-Send After Dictation')}
                subtitle={t(lang, '语音识别结束后自动提交给 AI 对话', 'Submit prompt automatically once speech ends')}
                right={<ThemedSwitch checked={state.voiceAutoSend} onChange={(v) => onChange({ voiceAutoSend: v })} />}
              />
            </SettingsCard>

            {/* Section 3: Microphone + Exact 18 Uniform 10px Bars (Bars 14..17 Red Peak!) */}
            <SettingsCard>
              <SettingsRow
                title={t(lang, '麦克风输入设备', 'Microphone Input Device')}
                subtitle={t(lang, '可固定使用外接 USB 麦、蓝牙耳机或跟随系统默认输入', 'Choose a specific microphone or follow Windows default')}
                right={
                  <div style={{ display: 'flex', alignItems: 'center', gap: 5, width: SETTINGS_CONTROL_W, flexShrink: 0 }}>
                    <ThemedSelect
                      ariaLabel={t(lang, '麦克风输入设备', 'Microphone Input Device')}
                      value={state.voiceMicId || 'default'}
                      onChange={(v) => onChange({ voiceMicId: v })}
                      width={SETTINGS_CONTROL_W - 29}
                      align="right"
                      options={[
                        { value: 'default', label: t(lang, '跟随系统默认麦克风', 'System Default Microphone') },
                        ...micDevices.map((d) => ({
                          value: d.id,
                          label: d.isDefault ? `${d.name} (${t(lang, '默认', 'Default')})` : d.name,
                        })),
                      ]}
                    />
                    <button
                      type="button"
                      className="sm-btn-24"
                      data-sm-tip={t(lang, '刷新麦克风列表', 'Refresh Microphones')}
                      aria-label={t(lang, '刷新麦克风列表', 'Refresh Microphones')}
                      style={{ border: '1px solid var(--sm-border-subtle)' }}
                      onClick={() => {
                        refreshAudioDevices();
                        emitToast(t(lang, '已刷新音频输入设备', 'Refreshed audio devices'));
                      }}
                    >
                      <SfIcon name="arrow.clockwise" pt={11.5} />
                    </button>
                  </div>
                }
              />
              <SettingsDivider />
              <div style={{ display: 'flex', alignItems: 'center', gap: 12, padding: '8px 0' }}>
                <button
                  type="button"
                  className={`sm-secondary-btn ${testingMic ? 'is-danger' : ''}`}
                  onClick={async () => {
                    if (!testingMic) {
                      await safeInvoke('start_voice_input', {
                        silenceSecs: 0,
                        deviceId: state.voiceMicId === 'default' ? null : state.voiceMicId,
                      });
                      setTestingMic(true);
                    } else {
                      await safeInvoke('stop_voice_test');
                      setTestingMic(false);
                      setMicLevel(0);
                    }
                  }}
                >
                  <SfIcon name={testingMic ? 'stop.circle.fill' : 'mic'} pt={12} />
                  {testingMic ? t(lang, '停止试麦', 'Stop Test') : t(lang, '测试麦克风', 'Test Mic')}
                </button>
                <div style={{ flex: 1, display: 'flex', alignItems: 'center', gap: 3 }}>
                  {Array.from({ length: 18 }, (_, i) => {
                    const lit = testingMic ? i < litBars : false;
                    const bg = !lit
                      ? 'var(--sm-meter-off)'
                      : i >= 14
                        ? 'var(--sm-status-danger)'
                        : 'var(--sm-accent)';
                    return <span key={i} style={{ flex: 1, height: 10, borderRadius: 2, background: bg }} />;
                  })}
                </div>
              </div>
            </SettingsCard>

            {/* Section 4: Whisper Config Card */}
            {isWhisper && (
              <SettingsCard>
                <SettingsRow
                  title={t(lang, '复用「大模型」页的 Base URL 与凭据库密钥', 'Reuse AI Provider Base URL & Vault Key')}
                  right={<ThemedSwitch checked={voiceReuseKey} onChange={(v) => onChange({ voiceWhisperReuseKey: v })} />}
                />
                {!voiceReuseKey && (
                  <>
                    <SettingsDivider />
                    <SettingsRow
                      title="Whisper Base URL"
                      right={
                        <input autoComplete="off"
                          value={whisperBaseUrl}
                          onChange={(e) => onChange({ voiceWhisperBaseUrl: e.target.value })}
                          style={{ ...inputStyle, width: SETTINGS_CONTROL_W, fontFamily: 'var(--font-mono)', fontSize: 11.2 }}
                        />
                      }
                    />
                    <SettingsDivider />
                    <SettingsRow
                      title={
                        hasWhisperKey
                          ? `${t(lang, '独立 Whisper API Key', 'Dedicated API Key')} · ● ${t(lang, '已存凭据库', 'Saved')}`
                          : t(lang, '独立 Whisper API Key', 'Dedicated API Key')
                      }
                      subtitle={t(lang, '加密存储于 Windows 凭据管理器（本地端点可留空）', 'Stored exclusively in Windows Credential Manager')}
                      right={
                        <div style={{ display: 'flex', gap: 4, alignItems: 'center', width: SETTINGS_CONTROL_W, flexShrink: 0 }}>
                          <input autoComplete="off"
                            type={showWhisperKey ? 'text' : 'password'}
                            value={whisperKeyDraft}
                            onChange={(e) => setWhisperKeyDraft(e.target.value)}
                            placeholder={hasWhisperKey ? 'sk-••••••••' : 'sk-...'}
                            style={{ ...inputStyle, flex: 1, minWidth: 0, width: 0, fontFamily: 'var(--font-mono)' }}
                          />
                          <button
                            type="button"
                            className="sm-secondary-btn"
                            style={{ width: 26, padding: 0 }}
                            onClick={() => setShowWhisperKey((v) => !v)}
                          >
                            <SfIcon name={showWhisperKey ? 'eye.slash' : 'eye'} pt={11} />
                          </button>
                          <button
                            type="button"
                            className="sm-btn-26"
                            style={{ color: 'var(--sm-status-danger)' }}
                            data-sm-tip={t(lang, '删除密钥', 'Delete Key')} aria-label={t(lang, '删除密钥', 'Delete Key')}
                            onClick={async () => {
                              await safeInvoke('delete_secret', { namespace: 'voice', id: 'whisper' });
                              setWhisperKeyDraft('');
                              setHasWhisperKey(false);
                              emitToast(t(lang, '已清除 Whisper 密钥', 'Deleted Whisper API key'));
                            }}
                          >
                            <SfIcon name="trash" pt={11.5} />
                          </button>
                          <PrimaryButton
                            onClick={async () => {
                              if (!whisperKeyDraft.trim()) return;
                              await safeInvoke('save_secret', { namespace: 'voice', id: 'whisper', value: whisperKeyDraft.trim() });
                              setWhisperKeyDraft('');
                              setHasWhisperKey(true);
                              emitToast(t(lang, 'Whisper API Key 已存入凭据管理器', 'Saved Whisper API key'));
                            }}
                          >
                            {t(lang, '保存', 'Save')}
                          </PrimaryButton>
                        </div>
                      }
                    />
                  </>
                )}
                <SettingsDivider />
                <div style={{ display: 'flex', flexDirection: 'column', gap: 6, padding: '8px 0' }}>
                  <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                    <div>
                      <div style={{ fontSize: 12.8 }}>{t(lang, '语音转写模型 ID', 'Transcription Model ID')}</div>
                      <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', marginTop: 2 }}>
                        {t(lang, '常用：whisper-1 / gpt-4o-mini-transcribe / whisper-large-v3-turbo', 'Common: whisper-1, gpt-4o-mini-transcribe, whisper-large-v3-turbo')}
                      </div>
                    </div>
                    <input autoComplete="off"
                      value={whisperModelId}
                      onChange={(e) => onChange({ voiceWhisperModel: e.target.value })}
                      style={{ ...inputStyle, width: SETTINGS_CONTROL_W, fontFamily: 'var(--font-mono)', fontSize: 11.2 }}
                    />
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'flex-start', gap: 5, flexWrap: 'wrap' }}>
                    {['whisper-1', 'gpt-4o-mini-transcribe', 'whisper-large-v3-turbo'].map((m) => {
                      const active = whisperModelId === m;
                      return (
                        <button
                          key={m}
                          type="button"
                          onClick={() => onChange({ voiceWhisperModel: m })}
                          style={{
                            padding: '2px 7px',
                            borderRadius: 999,
                            background: active ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                            color: active ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                            fontFamily: 'var(--font-mono)',
                            fontSize: 10,
                            fontWeight: active ? 600 : 500,
                            border: 0,
                            cursor: 'pointer',
                          }}
                        >
                          {m}
                        </button>
                      );
                    })}
                  </div>
                </div>
              </SettingsCard>
            )}
          </div>
        );
      }

      case 'capture':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="record.circle" pt={14} />}
              title={t(lang, '截图与录制', 'Capture & Recording')}
              subtitle={t(lang, '导出路径、贴图行为与录屏默认参数。', 'Export folders, pin behavior, and recording defaults.')}
            />
            <SettingsSectionLabel text={t(lang, '导出与保存路径', 'Export & Folders')} />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认保存方式', 'Default Save Mode')}
                subtitle={t(lang, '决定点击保存按钮时的默认动作', 'Controls default action when clicking Save')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '默认保存方式', 'Default Save Mode')}
                    value={state.exportSaveMode}
                    onChange={(v) => onChange({ exportSaveMode: v as SettingsState['exportSaveMode'] })}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    options={[
                      { value: 'default_directory', label: t(lang, '一键存至默认路径', 'Quick Save to Folder') },
                      { value: 'ask_every_time', label: t(lang, '每次另存为…', 'Ask Every Time') },
                    ]}
                  />
                }
              />
              {(
                [
                  ['screenshot', t(lang, '截图默认保存路径', 'Default Screenshots Folder')],
                  ['recording', t(lang, '录屏与 GIF 默认保存路径', 'Default Recordings & GIF Folder')],
                  ['ocrText', t(lang, 'OCR 与文本默认保存路径', 'Default OCR & Text Folder')],
                ] as const
              ).map(([cat, label]) => (
                <React.Fragment key={cat}>
                  <SettingsDivider />
                  <SettingsRow
                    title={label}
                    subtitle={folderPaths[cat]}
                    right={
                      <div style={{ display: 'flex', gap: 5 }}>
                        <SecondaryButton
                          onClick={async () => {
                            const picked = await safeInvoke<string | null>('pick_export_directory', { category: cat });
                            if (picked) {
                              setFolderPaths((p) => ({ ...p, [cat]: picked }));
                              emitToast(t(lang, `已更新保存目录：${picked}`, `Updated folder: ${picked}`));
                            }
                          }}
                        >
                          {t(lang, '更改…', 'Change…')}
                        </SecondaryButton>
                        <SecondaryButton
                          onClick={async () => {
                            await safeInvoke('reveal_in_explorer', { path: folderPaths[cat] });
                          }}
                        >
                          {t(lang, '打开', 'Open')}
                        </SecondaryButton>
                        <SecondaryButton
                          onClick={async () => {
                            const reset = await safeInvoke<string>('reset_export_directory', { category: cat });
                            if (reset) setFolderPaths((p) => ({ ...p, [cat]: reset }));
                            emitToast(t(lang, '已恢复默认保存目录', 'Reset export folder to default'));
                          }}
                        >
                          {t(lang, '重置', 'Reset')}
                        </SecondaryButton>
                      </div>
                    }
                  />
                </React.Fragment>
              ))}
            </SettingsCard>

            <SettingsSectionLabel text={t(lang, '默认参数', 'Defaults')} />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '完成截图时同时贴图并复制', 'Pin & Copy on Complete')}
                subtitle={t(lang, '按回车确认截图时同步置顶贴图与复制', 'Pins to desktop and copies on Enter')}
                right={<ThemedSwitch checked={state.completePinAndCopy} onChange={(v) => onChange({ completePinAndCopy: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '贴图按 Space 原地标注', 'Press Space on Pin to Annotate')}
                subtitle={t(lang, '选中贴图后按空格直接开启双层标注工具条', 'Press Space on any pin to edit annotations in place')}
                right={<ThemedSwitch checked={state.pinSpaceInlineEdit} onChange={(v) => onChange({ pinSpaceInlineEdit: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认打码样式', 'Default Blur Style')}
                right={
                  <SettingsSegmentedControl
                    options={[
                      { value: 'frosted_gaussian', label: t(lang, '高斯模糊', 'Gaussian') },
                      { value: 'pixel_mosaic', label: t(lang, '像素马赛克', 'Mosaic') },
                    ]}
                    value={state.maskStyle}
                    onChange={(v) => onChange({ maskStyle: v })}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '录屏默认录制系统音频', 'Record System Audio')}
                subtitle={t(lang, '开启 WASAPI Loopback 免虚拟声卡内录', 'Capture system audio via driverless WASAPI loopback')}
                right={<ThemedSwitch checked={state.captureSystemAudio} onChange={(v) => onChange({ captureSystemAudio: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认录屏帧率', 'Default Frame Rate')}
                right={
                  <SettingsSegmentedControl
                    options={[
                      { value: '60', label: '60 fps' },
                      { value: '30', label: '30 fps' },
                    ]}
                    value={String(state.recordingFps)}
                    onChange={(v) => onChange({ recordingFps: Number(v) as 30 | 60 })}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认导出格式', 'Default Export Format')}
                subtitle={t(lang, '剪辑工作台默认编码封装', 'Initial codec in Recording Studio')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '默认导出格式', 'Default Export Format')}
                    value={defaultExportFormat}
                    onChange={(v) => onChange({ defaultRecordingFormat: v })}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    options={[
                      { value: 'mp4_h264', label: t(lang, 'MP4 · H.264（全平台兼容）', 'MP4 · H.264 (Universal)') },
                      { value: 'mp4_hevc', label: t(lang, 'MP4 · HEVC（高压缩）', 'MP4 · HEVC (Compact)') },
                      { value: 'mov', label: 'MOV (QuickTime)' },
                    ]}
                  />
                }
              />
            </SettingsCard>
          </div>
        );

      case 'clipboard':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="clipboard" pt={14} />}
              title={t(lang, '超级剪贴板', 'Super Clipboard')}
              subtitle={t(lang, '本地全文检索、后台图片 OCR 与隐私拦截。', 'Local full-text search, image OCR, and privacy filtering.')}
            />
            <SettingsSectionLabel text={t(lang, '交互与后台 OCR', 'Behavior & Image OCR')} />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认窗口形态 (Ctrl+Shift+V)', 'Default Layout (Ctrl+Shift+V)')}
                subtitle={t(lang, '折叠列表或双栏详情预览', 'Compact list or split preview')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '默认窗口形态', 'Default Layout')}
                    value={state.clipboardInitialLayout}
                    onChange={(v) => onChange({ clipboardInitialLayout: v as SettingsState['clipboardInitialLayout'] })}
                    width={SETTINGS_CONTROL_W}
                    align="right"
                    options={[
                      { value: 'slim_list', label: t(lang, '极简单栏列表（480px）', 'Compact List (480px)') },
                      { value: 'split_preview', label: t(lang, '1:1 等宽双栏预览（960px）', '1:1 Split Preview (960px)') },
                    ]}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '单击条目直接粘贴', 'Single-Click to Paste')}
                subtitle={t(lang, '窗口不抢焦点，点击即写入上一个活动输入框', 'Pastes directly into prior active app without stealing focus')}
                right={<ThemedSwitch checked={state.clipboardSingleClickPaste} onChange={(v) => onChange({ clipboardSingleClickPaste: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '图片后台自动 OCR 索引', 'Background Image OCR')}
                subtitle={t(lang, '复制截图后静默提取图内文字，支持直接搜图', 'Indexes text inside copied images for instant search')}
                right={<ThemedSwitch checked={state.clipboardBgImageOcr} onChange={(v) => onChange({ clipboardBgImageOcr: v })} />}
              />
            </SettingsCard>

            <SettingsSectionLabel text={t(lang, '保留与清理（置顶项不受影响）', 'Retention & Cleanup (Pinned Protected)')} />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '非置顶历史保留周期', 'Unpinned Retention Period')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '非置顶历史保留周期', 'Unpinned Retention Period')}
                    value={String(state.clipboardRetentionDays)}
                    onChange={(v) => onChange({ clipboardRetentionDays: Number(v) })}
                    width={110}
                    align="right"
                    options={[
                      { value: '7', label: t(lang, '7 天', '7 Days') },
                      { value: '30', label: t(lang, '30 天', '30 Days') },
                      { value: '90', label: t(lang, '90 天', '90 Days') },
                    ]}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '非置顶最大保留条数', 'Max Unpinned Items')}
                right={
                  <ThemedSelect
                    ariaLabel={t(lang, '非置顶最大保留条数', 'Max Unpinned Items')}
                    value={String(state.clipboardMaxItems)}
                    onChange={(v) => onChange({ clipboardMaxItems: Number(v) })}
                    width={110}
                    align="right"
                    options={[
                      { value: '500', label: t(lang, '500 条', '500 Items') },
                      { value: '1000', label: t(lang, '1000 条', '1000 Items') },
                      { value: '5000', label: t(lang, '5000 条', '5000 Items') },
                    ]}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '自动清理过期历史与缓存', 'Auto-Prune Expired History')}
                subtitle={t(lang, '每 6 小时自动执行，也可立即清理', 'Runs every 6 hours or clean up manually')}
                right={
                  <SecondaryButton
                    disabled={pruningClipboard}
                    onClick={async () => {
                      if (pruningClipboard) return;
                      setPruningClipboard(true);
                      try {
                        const removed = await safeInvoke<number>('prune_clipboard_now');
                        emitToast(
                          t(
                            lang,
                            `已清理 ${removed ?? 0} 条过期/超限剪贴板记录（置顶已保留）`,
                            `Pruned ${removed ?? 0} expired clipboard item(s)`,
                          ),
                        );
                      } catch (e) {
                        emitToast(String(e), { tone: 'error' });
                      } finally {
                        setPruningClipboard(false);
                      }
                    }}
                  >
                    {pruningClipboard ? t(lang, '清理中…', 'Cleaning…') : t(lang, '立即清理', 'Clean Up')}
                  </SecondaryButton>
                }
              />
            </SettingsCard>

            <SettingsSectionLabel text={t(lang, '隐私黑名单（以下应用不入库）', 'Privacy Blocklist (Ignored Apps)')} />
            <SettingsCard>
              <div style={{ padding: '6px 0', display: 'flex', flexDirection: 'column', gap: 6 }}>
                <div style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>
                  {t(lang, '携带系统敏感标记的密码与验证码也会自动跳过。', 'Passwords and OTPs marked confidential by OS are skipped automatically.')}
                </div>
                <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                  {state.ignoredApps.map((appName) => (
                    <div
                      key={appName}
                      style={{
                        padding: '6px 9px',
                        borderRadius: 7,
                        background: 'var(--sm-control-fill)',
                        border: '1px solid var(--sm-border-subtle)',
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        gap: 8,
                      }}
                    >
                      <div style={{ display: 'flex', alignItems: 'center', gap: 8, minWidth: 0 }}>
                        <span style={{ width: 20, height: 20, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-status-success)', flexShrink: 0 }}>
                          <SfIcon name="lock.shield" pt={13} />
                        </span>
                        <div style={{ minWidth: 0, display: 'flex', flexDirection: 'column', gap: 1 }}>
                          <span style={{ fontSize: 12, fontWeight: 500, color: 'var(--sm-text-primary)' }}>{appName.replace(/\.exe$/i, '')}</span>
                          <span style={{ fontFamily: 'var(--font-mono)', fontSize: 10.8, color: 'var(--sm-text-secondary)', overflow: 'hidden', textOverflow: 'ellipsis' }}>{appName}</span>
                        </div>
                      </div>
                      <button
                        type="button"
                        aria-label={`Remove ${appName}`}
                        onClick={() => onChange({ ignoredApps: state.ignoredApps.filter((a) => a !== appName) })}
                        style={{ border: 0, background: 'none', color: 'var(--sm-text-tertiary)', display: 'inline-flex', cursor: 'pointer', padding: 0, flexShrink: 0 }}
                      >
                        <SfIcon name="xmark.circle.fill" pt={13} />
                      </button>
                    </div>
                  ))}
                </div>
                <div className="sm-hdiv" style={{ margin: '4px 0' }} />
                <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                  <ThemedCombobox
                    ariaLabel={t(lang, '隐私黑名单进程名', 'Privacy Blocklist Process')}
                    value={newBlacklistApp}
                    options={runningProcs.filter((p) => !state.ignoredApps.includes(p)).slice(0, 40)}
                    onChange={setNewBlacklistApp}
                    placeholder={t(lang, '选择运行中进程或输入 (如 app.exe)', 'Pick running app or type (e.g. app.exe)')}
                    emptyText={t(lang, '可直接输入进程名并点击添加', 'Type any .exe name and click Add')}
                    width="100%"
                    align="left"
                    mono
                  />
                  <SecondaryButton
                    onClick={() => {
                      const v = newBlacklistApp.trim();
                      if (v && !state.ignoredApps.includes(v)) {
                        onChange({ ignoredApps: [...state.ignoredApps, v] });
                        setNewBlacklistApp('');
                      }
                    }}
                  >
                    {t(lang, '添加', 'Add')}
                  </SecondaryButton>
                </div>
                <div style={{ textAlign: 'right', paddingTop: 2 }}>
                  <button
                    type="button"
                    onClick={() => onChange({ ignoredApps: DEFAULT_PRIVACY_BLOCKLIST })}
                    style={{ border: 0, background: 'none', fontSize: 11, color: 'var(--sm-accent-ink)', cursor: 'pointer', padding: 0 }}
                  >
                    {t(lang, '恢复默认密码管理器黑名单', 'Restore Default Password Managers')}
                  </button>
                </div>
              </div>
            </SettingsCard>
          </div>
        );

      case 'hotkeys': {
        const coreSpecs = HOTKEY_SPECS.slice(0, 5);
        const utilSpecs = HOTKEY_SPECS.slice(5);
        const anyModified = HOTKEY_SPECS.some((h) => (hotkeyMap[h.id] || h.defaultCombo) !== h.defaultCombo);
        const renderGroup = (specs: typeof HOTKEY_SPECS) => (
          <SettingsCard>
            {specs.map((spec, idx) => {
              const conflict = hotkeyConflicts[spec.id];
              const isRec = recordingHotkeyId === spec.id;
              const currentCombo = hotkeyMap[spec.id] || spec.defaultCombo;
              const isMod = currentCombo !== spec.defaultCombo;
              return (
                <React.Fragment key={spec.id}>
                  {idx > 0 && <SettingsDivider />}
                  <SettingsRow
                    title={t(lang, spec.labelZh, spec.labelEn)}
                    subtitle={conflict ? t(lang, `冲突：${conflict}`, `Conflict: ${conflict}`) : undefined}
                    right={
                      <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                        <span className="tabular" style={{ minWidth: 56, padding: '3px 8px', borderRadius: 6, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-card)', fontFamily: 'var(--font-mono)', fontSize: 11.5, textAlign: 'center', color: 'var(--sm-text-secondary)' }}>
                          {spec.macCombo}
                        </span>
                        <span style={{ fontSize: 10, color: 'var(--sm-text-tertiary)' }}>→</span>
                        <button
                          type="button"
                          {...ime.compositionProps}
                          onClick={() => setRecordingHotkeyId(isRec ? null : spec.id)}
                          onKeyDown={(e) => isRec && handleRecordKeyDown(spec.id, e)}
                          className="tabular"
                          style={{
                            minWidth: 118,
                            height: 24,
                            padding: '0 8px',
                            borderRadius: 6,
                            fontFamily: 'var(--font-mono)',
                            fontSize: 10.8,
                            fontWeight: 600,
                            cursor: 'pointer',
                            border: isRec
                              ? '1.5px solid var(--sm-accent)'
                              : conflict
                                ? '1px solid var(--sm-status-danger)'
                                : '1px solid var(--sm-border-card)',
                            background: 'var(--sm-accent-soft)',
                            color: conflict ? 'var(--sm-status-danger)' : 'var(--sm-accent-ink)',
                          }}
                        >
                          {isRec ? t(lang, '按下快捷键…', 'Press keys…') : currentCombo}
                        </button>
                        {isMod && (
                          <button
                            type="button"
                            className="sm-btn-24"
                            data-sm-tip={t(lang, '恢复默认', 'Reset')} aria-label={t(lang, '恢复默认', 'Reset')}
                            onClick={() => {
                              setHotkeyMap((prev) => ({ ...prev, [spec.id]: spec.defaultCombo }));
                              const nextCustom = { ...(state.customHotkeys || {}) };
                              delete nextCustom[spec.id];
                              onChange({ customHotkeys: nextCustom });
                            }}
                          >
                            <SfIcon name="arrow.counterclockwise" pt={11} />
                          </button>
                        )}
                      </div>
                    }
                  />
                </React.Fragment>
              );
            })}
          </SettingsCard>
        );
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="keyboard" pt={14} />}
              title={t(lang, '快捷键', 'Shortcuts')}
              subtitle={t(lang, '点击右侧按键自定义全局热键，Esc 取消，⌫ 恢复默认。', 'Click a shortcut to record. Esc cancels, ⌫ resets to default.')}
              trailing={
                anyModified ? (
                  <SecondaryButton
                    onClick={() => {
                      setHotkeyMap(Object.fromEntries(HOTKEY_SPECS.map((h) => [h.id, h.defaultCombo])));
                      onChange({ customHotkeys: {} });
                      emitToast(t(lang, '已恢复并重注册全部默认快捷键', 'Reset & re-registered all shortcuts'));
                    }}
                  >
                    {t(lang, '恢复默认', 'Reset All')}
                  </SecondaryButton>
                ) : undefined
              }
            />
            {conflictEntries.length > 0 && (
              <div
                style={{
                  padding: '9px 12px',
                  borderRadius: 9,
                  background: 'rgba(220, 38, 38, 0.12)',
                  border: '1px solid var(--sm-status-danger)',
                  fontSize: 12,
                  color: 'var(--sm-status-danger)',
                }}
              >
                {t(lang, `检测到 ${conflictEntries.length} 项全局快捷键冲突，请点击改绑。`, `${conflictEntries.length} hotkey conflict(s) detected. Rebind below.`)}
              </div>
            )}
            <SettingsSectionLabel text={t(lang, '核心工作流', 'Core Workflows')} />
            {renderGroup(coreSpecs)}
            <SettingsSectionLabel text={t(lang, '高频快捷辅助', 'Quick Utilities')} />
            {renderGroup(utilSpecs)}
          </div>
        );
      }

      case 'about': {
        const cards = [
          [t(lang, '纯原生低占用', '100% Native & Fast'), t(lang, 'Rust + DXGI / WGC + WebView2，零 Electron 负担', 'Rust + DXGI / WGC, zero Electron bloat')],
          [t(lang, '凭据库级安全', 'Vault Security'), t(lang, '所有 API Key 与 MCP 凭据仅存 Windows 凭据管理器', 'All API keys & MCP tokens stay in Credential Manager')],
          [t(lang, '数据留在本机', 'Local-First Privacy'), t(lang, '剪贴板 FTS5 与离线 OCR 全程本地完成', 'Clipboard FTS5 & offline OCR run 100% locally')],
        ];
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <div className="sm-card" style={{ padding: 16, borderRadius: 12, display: 'flex', alignItems: 'center', gap: 15 }}>
              <span style={{ width: 58, height: 58, flexShrink: 0, lineHeight: 0 }}>
                <BrandLogo theme={state.theme} style={state.logo} size={58} />
              </span>
              <div>
                <div style={{ display: 'flex', alignItems: 'center', gap: 7 }}>
                  <strong style={{ fontSize: 16, fontWeight: 700 }}>ScreenMind</strong>
                  <span className="tabular" style={{ padding: '2px 7px', borderRadius: 999, background: 'var(--sm-control-fill)', color: 'var(--sm-text-secondary)', fontFamily: 'var(--font-mono)', fontSize: 10.5, fontWeight: 500 }}>
                    v0.1.0
                  </span>
                </div>
                <div style={{ fontSize: 12.8, fontWeight: 500, color: 'var(--sm-text-primary)', marginTop: 4 }}>
                  {t(lang, '所见即所捕获，所捕获即所问答', 'Capture what you see, ask what you capture')}
                </div>
                <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', marginTop: 4 }}>
                  {t(lang, 'Windows 10 / 11 原生桌面效率套件 · Rust / Tauri 2 / WGC', 'Native Windows 10/11 Productivity Suite · Rust / Tauri 2 / WGC')}
                </div>
              </div>
            </div>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 8 }}>
              {cards.map(([title, desc]) => (
                <div key={title} className="sm-card-10" style={{ padding: 11, display: 'flex', flexDirection: 'column', gap: 4 }}>
                  <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--sm-text-primary)' }}>{title}</div>
                  <div style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)', lineHeight: 1.4 }}>{desc}</div>
                </div>
              ))}
            </div>
          </div>
        );
      }

      case 'permissions':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <SettingsPaneHeader
              icon={<SfIcon name="checkmark.shield" pt={14} />}
              title={t(lang, '系统权限', 'Permissions')}
              subtitle={t(lang, '按需检测捕获、自动粘贴与麦克风能力状态。', 'Inspect screen capture, direct paste, and microphone status.')}
              trailing={
                <SecondaryButton
                  disabled={refreshingCaps}
                  onClick={async () => {
                    if (refreshingCaps) return;
                    setRefreshingCaps(true);
                    try {
                      const c = await safeInvoke<WindowsCapabilities>('get_capabilities');
                      if (c) setCaps(c);
                      const langs = await safeInvoke<string[]>('list_ocr_languages');
                      if (langs) setOcrLangs(langs);
                      refreshAudioDevices();
                      emitToast(t(lang, '已刷新系统能力与设备检测', 'Refreshed capability & device status'));
                    } catch (e) {
                      emitToast(String(e), { tone: 'error' });
                    } finally {
                      setRefreshingCaps(false);
                    }
                  }}
                >
                  {refreshingCaps ? t(lang, '刷新中…', 'Refreshing…') : t(lang, '刷新', 'Refresh')}
                </SecondaryButton>
              }
            />
            <SettingsCard>
              {[
                {
                  title: t(lang, '屏幕录制与捕获 (DXGI / WGC)', 'Screen Recording (DXGI / WGC)'),
                  sub: caps
                    ? `Windows Build ${caps.osBuild} · ${caps.supportsCaptureExclusion ? 'WDA_EXCLUDEFROMCAPTURE' : 'Win10 1903 Fallback'} · ${caps.hasHwVideoEncoder !== false ? 'Media Foundation H.264/HEVC' : 'Software Fallback'} · ${caps.webview2Available !== false ? 'WebView2 OK' : 'WebView2 Missing'}`
                    : t(lang, '截图、录屏、内录音频与抓窗口问 AI', 'Screenshots, recording, system audio & active window AI'),
                  status: !caps || (caps.supportsCaptureExclusion && caps.hasHwVideoEncoder !== false) ? 'ok' : 'warn',
                  badge: !caps || (caps.supportsCaptureExclusion && caps.hasHwVideoEncoder !== false)
                    ? t(lang, '已就绪', 'Ready')
                    : t(lang, '兼容模式', 'Compat'),
                },
                {
                  title: t(lang, '自动粘贴与非激活浮窗', 'Direct Paste & Non-Activating Panel'),
                  sub: caps?.isElevated
                    ? t(lang, '当前以管理员运行（可直接粘贴至提权窗口）', 'Running elevated (can paste into admin windows)')
                    : t(lang, '剪贴板单击直贴到前一个应用（提权窗口优雅降级）', 'Single-click direct paste into prior app (UIPI fallback)'),
                  status: 'ok',
                  badge: caps?.isElevated ? t(lang, '管理员模式', 'Elevated') : t(lang, '已就绪', 'Ready'),
                },
                {
                  title: t(lang, '麦克风与系统内录 (WASAPI)', 'Microphone & System Audio'),
                  sub:
                    caps?.micPermissionGranted === false
                      ? t(lang, 'Windows 系统隐私设置已关闭麦克风权限，请点击下方按钮开启', 'Windows microphone privacy access is disabled')
                      : micDevices.length > 0
                        ? t(lang, `已检测到 ${micDevices.length} 台活动麦克风 · 免虚拟声卡内录就绪`, `${micDevices.length} active mic(s) detected · loopback ready`)
                        : t(lang, '未检测到可用麦克风设备（系统内录仍可用）', 'No active microphone detected (system loopback available)'),
                  status: caps?.micPermissionGranted === false ? 'danger' : micDevices.length > 0 || !caps ? 'ok' : 'warn',
                  badge:
                    caps?.micPermissionGranted === false
                      ? t(lang, '未授权', 'Denied')
                      : micDevices.length > 0 || !caps
                        ? t(lang, '已授权', 'Granted')
                        : t(lang, '无设备', 'No Mic'),
                },
                {
                  title: t(lang, '离线 OCR 与凭据管理器', 'Offline OCR & Credential Store'),
                  sub: ocrLangs.length > 0
                    ? `${ocrLangs.join(', ')} · DPAPI Credential Manager`
                    : t(lang, '未检测到已安装 Windows OCR 语言包（请在系统语言设置中添加）', 'No Windows.Media.Ocr language packs detected'),
                  status: !caps || ocrLangs.length > 0 ? 'ok' : 'warn',
                  badge: !caps || ocrLangs.length > 0 ? t(lang, '已就绪', 'Ready') : t(lang, '缺少语言包', 'No Lang Pack'),
                },
              ].map((item, idx) => (
                <React.Fragment key={item.title}>
                  {idx > 0 && <SettingsDivider />}
                  <SettingsRow
                    title={item.title}
                    subtitle={item.sub}
                    right={
                      <span
                        style={{
                          fontSize: 12,
                          fontWeight: 600,
                          color:
                            item.status === 'danger'
                              ? 'var(--sm-status-danger)'
                              : item.status === 'warn'
                                ? 'var(--sm-status-warning)'
                                : 'var(--sm-status-success)',
                          whiteSpace: 'nowrap',
                        }}
                      >
                        ● {item.badge}
                      </span>
                    }
                  />
                </React.Fragment>
              ))}
            </SettingsCard>
            <SettingsCard>
              <div style={{ padding: '6px 0', display: 'flex', flexDirection: 'column', gap: 6 }}>
                <div style={{ fontSize: 12.5, fontWeight: 600 }}>{t(lang, '数据目录与系统隐私设置', 'Data Directory & System Privacy')}</div>
                <div style={{ fontSize: 11, color: 'var(--sm-text-secondary)', lineHeight: 1.45 }}>
                  {t(lang, 'Windows 截屏与全局热键免弹窗即开即用；若遇管理员窗口无法直贴，剪贴板会自动回退为安全复制模式。', 'Screen capture and hotkeys work out-of-the-box on Windows; elevated target apps gracefully fall back to copy-only mode.')}
                </div>
                <div style={{ padding: '5px 8px', borderRadius: 6, background: 'var(--sm-control-fill)', fontFamily: 'var(--font-mono)', fontSize: 10.5, color: 'var(--sm-text-secondary)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                  {appDataDir || '%LOCALAPPDATA%\\ScreenMind'}
                </div>
                <div style={{ display: 'flex', gap: 8, paddingTop: 2 }}>
                  <SecondaryButton
                    onClick={async () => {
                      if (appDataDir) await safeInvoke('reveal_in_explorer', { path: appDataDir });
                    }}
                  >
                    {t(lang, '打开数据目录', 'Open Data Folder')}
                  </SecondaryButton>
                  <PrimaryButton
                    onClick={async () => {
                      await safeInvoke('open_external_url', { url: 'ms-settings:privacy-microphone' });
                    }}
                  >
                    {t(lang, '打开系统麦克风设置', 'Microphone Privacy Settings')}
                  </PrimaryButton>
                </div>
              </div>
            </SettingsCard>
          </div>
        );

      default:
        return null;
    }
  };

  return (
    <div
      className="sm-win"
      style={{
        display: 'flex',
        flexDirection: 'column',
        width: '100%',
        height: '100%',
        borderRadius: 'var(--sm-radius-window)',
        overflow: 'hidden',
      }}
    >
      {/* Unified Single-Row Theme-Adapted Titlebar (Standalone 34px vs Inline Embedded 44px) */}
      {embedded ? (
        <div
          data-tauri-drag-region
          onMouseDown={handleTitlebarMouseDown}
          onDoubleClick={handleTitlebarDoubleClick}
          style={{
            height: 44,
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '0 10px 0 12px',
            borderBottom: '1px solid var(--sm-border-subtle)',
            background: 'var(--sm-titlebar-bg)',
            position: 'relative',
            flexShrink: 0,
          }}
        >
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
            <WindowBrandBadge
              theme={state.syncIconWithTheme ? state.theme : 'apple_monochrome'}
              logo={state.logo}
              size={18}
            />
            <button
              type="button"
              onClick={onBack}
              style={{
                padding: '4px 9px',
                borderRadius: 7,
                background: 'var(--sm-control-fill)',
                border: '1px solid var(--sm-border-subtle)',
                color: 'var(--sm-text-primary)',
                fontSize: 12,
                fontWeight: 500,
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
                whiteSpace: 'nowrap',
                cursor: 'pointer',
              }}
            >
              <SfIcon name="chevron.left" pt={11} /> {t(lang, '返回识别结果', 'Back to OCR')}
            </button>
            <strong style={{ fontSize: 13, fontWeight: 600, color: 'var(--sm-text-primary)' }}>
              {t(lang, '偏好设置', 'Settings')}
            </strong>
          </div>
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
            {onTogglePin && (
              <button
                type="button"
                className={`sm-tile-28-r7 ${pinned ? 'is-soft-active' : ''}`}
                onClick={onTogglePin}
                data-sm-tip={t(lang, '窗口置顶', 'Always on Top')} aria-label={t(lang, '窗口置顶', 'Always on Top')}
              >
                <SfIcon name={pinned ? 'pin.fill' : 'pin'} pt={12.5} />
              </button>
            )}
            <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)', margin: '0 2px' }} />
            <WindowCaptionControls lang={lang} />
          </div>
        </div>
      ) : (
        <div
          data-tauri-drag-region
          onMouseDown={handleTitlebarMouseDown}
          onDoubleClick={handleTitlebarDoubleClick}
          style={{
            height: 40,
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '0 10px 0 12px',
            borderBottom: '1px solid var(--sm-border-subtle)',
            background: 'var(--sm-titlebar-bg)',
            position: 'relative',
            flexShrink: 0,
          }}
        >
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 7 }}>
            <WindowBrandBadge
              theme={state.syncIconWithTheme ? state.theme : 'apple_monochrome'}
              logo={state.logo}
              size={18}
            />
            <span style={{ fontSize: 12.6, fontWeight: 600, color: 'var(--sm-text-primary)' }}>
              {t(lang, 'ScreenMind 偏好设置', 'ScreenMind Preferences')}
            </span>
          </div>
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
            <button
              type="button"
              className={`sm-tile-28-r7 ${standalonePinned ? 'is-soft-active' : ''}`}
              onClick={() => {
                const next = !standalonePinned;
                setStandalonePinned(next);
                if (isTauriRuntime()) getCurrentWindow().setAlwaysOnTop(next).catch(() => {});
                emitToast(next ? t(lang, '已置顶窗口', 'Window pinned') : t(lang, '已取消置顶', 'Window unpinned'));
              }}
              data-sm-tip={t(lang, '窗口置顶', 'Always on Top')}
              aria-label={t(lang, '窗口置顶', 'Always on Top')}
            >
              <SfIcon name={standalonePinned ? 'pin.fill' : 'pin'} pt={12.5} />
            </button>
            <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)', margin: '0 2px' }} />
            <WindowCaptionControls lang={lang} />
          </div>
        </div>
      )}

      <div className="sm-settings-shell" style={{ flex: 1, display: 'flex', minHeight: 0, containerType: 'inline-size' }}>
      {/* Responsive Grouped Sidebar matching blueprint & macOS `SettingsWindowView.swift` */}
      <aside
        className="sm-settings-sidebar"
        style={{
          padding: '12px 10px',
          borderRight: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-bg-pane-alt)',
          display: 'flex',
          flexDirection: 'column',
          gap: 2,
          overflowY: 'auto',
          flexShrink: 0,
        }}
      >
        {SETTINGS_TABS.map((tab) => {
          const active = tab.id === activeTab;
          const sfName = TAB_SF_ICONS[tab.id] || 'info.circle';
          return (
            <React.Fragment key={tab.id}>
              {tab.groupZh && (
                <div
                  style={{
                    fontSize: 10.5,
                    fontWeight: 600,
                    color: 'var(--sm-text-tertiary)',
                    padding: `${tab.id === 'appearance' ? 2 : 10}px 10px 2px`,
                  }}
                >
                  {t(lang, tab.groupZh, tab.groupEn ?? tab.groupZh)}
                </div>
              )}
              <button
                type="button"
                className="sm-sidebar-btn"
                data-selected={active ? 'true' : 'false'}
                onClick={() => setActiveTab(tab.id)}
              >
                <span className="sm-sidebar-icon" style={{ display: 'inline-flex', width: 16, justifyContent: 'center', flexShrink: 0 }}>
                  <SfIcon name={sfName} pt={12.5} />
                </span>
                <span style={{ whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {t(lang, tab.labelZh, tab.labelEn)}
                </span>
              </button>
            </React.Fragment>
          );
        })}
      </aside>
      <main style={{ flex: 1, padding: '16px 20px', overflowY: 'auto', minWidth: 0, background: 'var(--sm-pane-bg)', containerType: 'inline-size' }}>
        <div
          className="sm-settings-content-inner"
          data-testid="settings-content-inner"
          style={{ width: '100%', maxWidth: 540, margin: '0 auto' }}
        >
          {renderContent()}
        </div>
      </main>
      </div>
    </div>
  );
};
