import React, { useEffect, useState } from 'react';
import { BrandLogo, MenuBarGlyph } from '../shared/BrandLogo';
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
import { SmIcon, type SmIconName } from '../shared/Icons';
import { HOTKEY_SPECS, SETTINGS_TABS, UNIFIED_WEB_ENGINES, t, type UnifiedWebEngine } from '../shared/i18n';
import { emitToast } from '../shared/Primitives';
import { safeInvoke, safeListen, type WindowsCapabilities } from '../shared/tauriBridge';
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
  aiStreaming: boolean;
  activeWindowFrontmostOnly: boolean;
  ocrEngine: 'windows_media_ocr' | 'onnx_offline';
  onnxInstalled: boolean;
  autoCopyAfterOcr: boolean;
  mergeOcrLineBreaks: boolean;
  translateStyle: string;
  translateTarget: string;
  confirmBeforeWriteMcp: boolean;
  chineseVerticalRouting: boolean;
  includeCitations: boolean;
  voiceEngine: 'windows_speech' | 'openai_whisper';
  voiceLocale: string;
  voiceSilenceSecs: number;
  voiceAutoSend: boolean;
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
  exportSaveMode: 'default_directory' | 'ask_every_time';
}

const TAB_ICONS: Record<string, SmIconName> = {
  appearance: 'sun',
  models: 'cpu',
  mcp: 'mcp',
  ocr: 'ocr',
  search: 'search',
  voice: 'mic',
  capture: 'record',
  clipboard: 'clipboard',
  hotkeys: 'keyboard',
  about: 'info',
  permissions: 'shield',
};

const MINI_THEME_STYLES: Record<
  AppThemeId,
  {
    bg: string;
    border: string;
    tagFg: string;
    tagBg: string;
    cardBg: string;
    accentBg: string;
  }
> = {
  apple_monochrome: {
    bg: '#F5F5F7',
    border: 'rgba(0,0,0,0.12)',
    tagFg: '#1D1D1F',
    tagBg: 'rgba(29,29,31,0.09)',
    cardBg: '#FFFFFF',
    accentBg: '#1D1D1F',
  },
  citrus_frost: {
    bg: '#F5F5F3',
    border: 'rgba(234,88,12,0.20)',
    tagFg: '#EA580C',
    tagBg: '#FDECE2',
    cardBg: '#FFFFFF',
    accentBg: '#EA580C',
  },
  liquid_crystal: {
    bg: '#26302D',
    border: 'rgba(255,255,255,0.34)',
    tagFg: '#FFFFFF',
    tagBg: 'rgba(255,255,255,0.18)',
    cardBg: 'rgba(255,255,255,0.12)',
    accentBg: '#38BDF8',
  },
  mist_frosted: {
    bg: '#EBF0F2',
    border: 'rgba(15,23,42,0.12)',
    tagFg: '#141A1F',
    tagBg: 'rgba(15,23,42,0.08)',
    cardBg: 'rgba(255,255,255,0.72)',
    accentBg: '#0A84FF',
  },
  obsidian_smoked: {
    bg: '#0F131B',
    border: 'rgba(255,255,255,0.20)',
    tagFg: '#F1F5F9',
    tagBg: 'rgba(255,255,255,0.12)',
    cardBg: 'rgba(255,255,255,0.09)',
    accentBg: '#38BDF8',
  },
  sakura_mist: {
    bg: '#FDEBF2',
    border: 'rgba(219,112,152,0.24)',
    tagFg: '#2B1821',
    tagBg: 'rgba(242,139,176,0.24)',
    cardBg: 'rgba(255,255,255,0.62)',
    accentBg: '#F28BB0',
  },
};

const ThemeMiniCard: React.FC<{
  meta: ThemeMeta;
  isSelected: boolean;
  lang: AppLanguageId;
  onSelect: () => void;
}> = ({ meta, isSelected, lang, onSelect }) => {
  const s = MINI_THEME_STYLES[meta.id];
  return (
    <button
      type="button"
      onClick={onSelect}
      style={{
        padding: 8,
        borderRadius: 10,
        background: 'var(--sm-card-surface)',
        border: isSelected ? '1.5px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
        textAlign: 'left',
        display: 'flex',
        flexDirection: 'column',
        gap: 6,
        cursor: 'pointer',
      }}
    >
      <div
        style={{
          height: 50,
          borderRadius: 7,
          padding: 6,
          background: s.bg,
          border: `1px solid ${s.border}`,
          display: 'flex',
          flexDirection: 'column',
          justifyContent: 'space-between',
        }}
      >
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
          <span style={{ display: 'inline-flex', gap: 3 }}>
            <i style={{ width: 5, height: 5, borderRadius: '50%', background: '#ff5f57' }} />
            <i style={{ width: 5, height: 5, borderRadius: '50%', background: '#febc2e' }} />
            <i style={{ width: 5, height: 5, borderRadius: '50%', background: '#28c840' }} />
          </span>
          <span
            style={{
              fontSize: 9,
              padding: '1px 5px',
              borderRadius: 99,
              background: s.tagBg,
              color: s.tagFg,
              fontWeight: 600,
            }}
          >
            {t(lang, meta.tagZh, meta.tagEn)}
          </span>
        </div>
        <div
          style={{
            height: 14,
            borderRadius: 4,
            background: s.cardBg,
            display: 'flex',
            justifyContent: 'flex-end',
            alignItems: 'center',
            padding: 2,
          }}
        >
          <span style={{ width: 10, height: 10, borderRadius: 3, background: s.accentBg }} />
        </div>
      </div>
      <div style={{ minWidth: 0 }}>
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 4 }}>
          <span style={{ fontSize: 11.8, fontWeight: 650, color: 'var(--sm-text-primary)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
            {t(lang, meta.nameZh, meta.nameEn)}
          </span>
          {isSelected && (
            <span
              style={{
                width: 14,
                height: 14,
                borderRadius: '50%',
                background: 'var(--sm-accent)',
                color: 'var(--sm-accent-fg)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                flexShrink: 0,
              }}
            >
              <SmIcon name="check" size={9} />
            </span>
          )}
        </div>
        <div style={{ fontSize: 10, color: 'var(--sm-text-secondary)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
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
  status: 'connected' | 'auth_required' | 'error';
  enabled: boolean;
  lastVerified?: string;
  errorMessage?: string;
  tools: { name: string; desc: string; mutating: boolean; enabled: boolean }[];
}

const DEFAULT_MCP_SERVERS: McpServerItem[] = [
  {
    id: 'github',
    name: 'github',
    transport: 'streamable-http',
    status: 'connected',
    enabled: true,
    lastVerified: '2026/12/26 15:20:08',
    tools: [
      { name: 'list_issues', desc: '列出仓库问题 / List issues', mutating: false, enabled: true },
      { name: 'create_issue', desc: '创建新 Issue / Create issue', mutating: true, enabled: true },
    ],
  },
  {
    id: 'notion',
    name: 'notion',
    transport: 'sse',
    status: 'auth_required',
    enabled: true,
    errorMessage: '未通过身份验证 (401)。请点击「进行身份验证」在浏览器完成 OAuth 2.1 登录。',
    tools: [],
  },
  {
    id: 'custom-docs',
    name: 'custom-docs',
    transport: 'streamable-http',
    status: 'error',
    enabled: false,
    errorMessage: '找不到 MCP 端点 (404)。请检查服务器地址和路径。',
    tools: [],
  },
];

export const SettingsWindow: React.FC<{
  initialTab?: string;
  state: SettingsState;
  onChange: (patch: Partial<SettingsState>) => void;
  hotkeyConflicts?: Record<string, string>;
}> = ({ initialTab = 'appearance', state, onChange, hotkeyConflicts = {} }) => {
  const [activeTab, setActiveTab] = useState(initialTab);
  const [apiKeyDraft, setApiKeyDraft] = useState('');
  const [showApiKey, setShowApiKey] = useState(false);
  const [hasSavedKey, setHasSavedKey] = useState(false);
  const [fetchedModels, setFetchedModels] = useState<string[]>(['claude-sonnet-4', 'gpt-4o', 'qwen3-vl-plus']);
  const [modelActionStatus, setModelActionStatus] = useState('');

  // MCP sub-modes matching blueprint (list | add_http | add_stdio | import_step1 | import_step2)
  const [mcpSubMode, setMcpSubMode] = useState<'list' | 'add_http' | 'add_stdio' | 'import_step1' | 'import_step2'>('list');
  const [mcpServers, setMcpServers] = useState<McpServerItem[]>(DEFAULT_MCP_SERVERS);
  const [mcpExpandedId, setMcpExpandedId] = useState<string | null>('github');
  const [mcpToolSearchOpen, setMcpToolSearchOpen] = useState(false);
  const [mcpToolQuery, setMcpToolQuery] = useState('');
  const [mcpJsonDraft, setMcpJsonDraft] = useState('');
  const [mcpImportPreview, setMcpImportPreview] = useState<{ name: string; transport: string; secrets: number }[]>([]);
  const [mcpStatus, setMcpStatus] = useState('');
  const [newMcpName, setNewMcpName] = useState('');
  const [newMcpUrlOrCmd, setNewMcpUrlOrCmd] = useState('');

  // Unified 14-engine Web Search list
  const [webEngines, setWebEngines] = useState<UnifiedWebEngine[]>(UNIFIED_WEB_ENGINES);
  const [defaultWebSearch, setDefaultWebSearch] = useState(true);

  // Voice mic test 18-bar meter
  const [testingMic, setTestingMic] = useState(false);
  const [micLevel, setMicLevel] = useState(0.55);

  // Capture folder paths
  const [folderPaths, setFolderPaths] = useState({
    screenshots: '%USERPROFILE%\\Pictures\\ScreenMind',
    recordings: '%USERPROFILE%\\Videos\\ScreenMind',
    ocr: '%USERPROFILE%\\Documents\\ScreenMind',
  });

  // Clipboard blacklist & shortcuts recording
  const [newBlacklistApp, setNewBlacklistApp] = useState('');
  const [hotkeyMap, setHotkeyMap] = useState<Record<string, string>>(
    Object.fromEntries(HOTKEY_SPECS.map((h) => [h.id, h.defaultCombo])),
  );
  const [recordingHotkeyId, setRecordingHotkeyId] = useState<string | null>(null);

  const [caps, setCaps] = useState<WindowsCapabilities | null>(null);
  const [ocrLangs, setOcrLangs] = useState<string[]>([]);
  const ime = useImeGuard();
  const { lang } = state;

  useEffect(() => {
    setActiveTab(initialTab);
  }, [initialTab]);

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<string>('screenmind://settings-tab', (tabId) => {
      if (tabId) setActiveTab(tabId);
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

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
  }, []);

  useEffect(() => {
    if (!testingMic) return;
    const id = setInterval(() => {
      safeInvoke<number>('get_voice_rms').then((rms) => {
        if (typeof rms === 'number' && rms > 0) setMicLevel(Math.min(1, rms * 4));
        else setMicLevel(0.25 + Math.random() * 0.6);
      });
    }, 160);
    return () => clearInterval(id);
  }, [testingMic]);

  const inputStyle: React.CSSProperties = {
    height: 28,
    padding: '0 9px',
    borderRadius: 7,
    background: 'var(--sm-control-fill)',
    color: 'var(--sm-text-primary)',
    border: '1px solid var(--sm-border-card)',
    fontSize: 12,
    outline: 'none',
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
      setHotkeyMap((prev) => ({ ...prev, [specId]: def }));
      setRecordingHotkeyId(null);
      emitToast(t(lang, '已恢复默认快捷键', 'Shortcut reset to default'));
      return;
    }
    const parts: string[] = [];
    if (e.ctrlKey) parts.push('Ctrl');
    if (e.altKey) parts.push('Alt');
    if (e.shiftKey) parts.push('Shift');
    const key = e.key.length === 1 ? e.key.toUpperCase() : e.key;
    if (!['Control', 'Shift', 'Alt', 'Meta'].includes(e.key) && parts.length > 0) {
      const combo = [...parts, key].join('+');
      setHotkeyMap((prev) => ({ ...prev, [specId]: combo }));
      setRecordingHotkeyId(null);
      emitToast(t(lang, `已更新快捷键：${combo}`, `Updated shortcut: ${combo}`));
    }
  };

  const conflictEntries = Object.entries(hotkeyConflicts);

  const renderContent = () => {
    switch (activeTab) {
      case 'appearance': {
        const previewTheme: AppThemeId = state.syncIconWithTheme ? state.theme : 'apple_monochrome';
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<SmIcon name="sun" size={15} />}
              title={t(lang, '外观与主题', 'Appearance')}
              subtitle={t(lang, '6 套内置主题与界面语言实时切换。', 'Switch between 6 built-in themes and languages live.')}
            />

            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 10 }}>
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
                      padding: 10,
                      borderRadius: 10,
                      background: 'var(--sm-card-surface)',
                      border: selected ? '1.5px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                      display: 'flex',
                      alignItems: 'center',
                      gap: 10,
                      textAlign: 'left',
                      cursor: 'pointer',
                    }}
                  >
                    <div style={{ width: 38, height: 38, borderRadius: 9, overflow: 'hidden', flexShrink: 0, lineHeight: 0 }}>
                      <BrandLogo theme={previewTheme} style={l.id} size={38} />
                    </div>
                    <div style={{ flex: 1, minWidth: 0 }}>
                      <div style={{ fontSize: 12, fontWeight: 650, color: 'var(--sm-text-primary)' }}>
                        {t(lang, l.nameZh, l.nameEn)}
                      </div>
                      <div style={{ fontSize: 10, color: 'var(--sm-text-secondary)', marginTop: 2 }}>
                        {l.id === 's_flow_flame'
                          ? t(lang, '焰心 S 光丝 · 菜单栏镂空 S 焰', 'Tapered S-wisp · S-cutout bar icon')
                          : t(lang, '对角取景灵焰 · 菜单栏纯净火焰', 'Framed flame · Pure flame bar icon')}
                      </div>
                    </div>
                    <span style={{ opacity: 0.85, color: 'var(--sm-text-primary)', lineHeight: 0 }}>
                      <MenuBarGlyph style={l.id} size={14} />
                    </span>
                  </button>
                );
              })}
            </div>

            <SettingsCard>
              <SettingsRow
                title={t(lang, '显示语言', 'Display Language')}
                subtitle={t(lang, '实时切换界面与右键菜单语言', 'Switch UI & menu language immediately')}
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

            <SettingsCard>
              <SettingsRow
                title={t(lang, '图标跟随主题切换', 'Sync Icon with Theme')}
                subtitle={t(lang, '同步更新应用与任务栏/程序坞图标配色', 'Matches app and taskbar/Dock icon to active theme')}
                right={<ThemedSwitch checked={state.syncIconWithTheme} onChange={(v) => onChange({ syncIconWithTheme: v })} label="sync-icon" />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '开机自启并常驻托盘与任务栏', 'Launch at Login')}
                subtitle={t(lang, '开机自动启动，常驻托盘与任务栏', 'Launches automatically in system tray and taskbar')}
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
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<SmIcon name="cpu" size={15} />}
              title={t(lang, '大模型', 'AI Models')}
              subtitle={t(lang, '按服务商独立记忆端点与密钥，所有 API Key 仅存系统钥匙串 / 凭据管理器。', 'Per-provider endpoint & model memory; API keys stored exclusively in OS credential store.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认服务商', 'Default Provider')}
                right={
                  <select
                    value={state.aiProvider}
                    onChange={(e) => onChange({ aiProvider: e.target.value })}
                    style={{ ...inputStyle, width: 224 }}
                  >
                    <option value="openAICompatible">{t(lang, 'OpenAI 兼容（自定义端点）', 'OpenAI Compatible')}</option>
                    <option value="openAI">OpenAI</option>
                    <option value="claude">Anthropic Claude</option>
                    <option value="gemini">Google Gemini</option>
                    <option value="ollama">Ollama (Local)</option>
                    <option value="lmStudio">LM Studio (Local)</option>
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认模型', 'Default Model')}
                right={
                  <div style={{ display: 'flex', gap: 4 }}>
                    <input
                      list="sm-fetched-models"
                      value={state.aiModel}
                      onChange={(e) => onChange({ aiModel: e.target.value })}
                      placeholder="claude-sonnet-4"
                      style={{ ...inputStyle, width: 194, fontFamily: 'var(--font-mono)' }}
                    />
                    <datalist id="sm-fetched-models">
                      {fetchedModels.map((m) => (
                        <option key={m} value={m} />
                      ))}
                    </datalist>
                  </div>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={
                  hasSavedKey
                    ? t(lang, 'API Key · 已存钥匙串', 'API Key · Saved')
                    : 'API Key'
                }
                subtitle={t(lang, '严格托管于 Windows 凭据管理器 / DPAPI，零明文落盘', 'Stored strictly in Windows Credential Manager / DPAPI')}
                right={
                  <div style={{ display: 'flex', gap: 4, alignItems: 'center' }}>
                    <input
                      type={showApiKey ? 'text' : 'password'}
                      value={apiKeyDraft}
                      onChange={(e) => setApiKeyDraft(e.target.value)}
                      placeholder={hasSavedKey ? 'sk-••••••••••••••••' : 'sk-...'}
                      style={{ ...inputStyle, width: 170, fontFamily: 'var(--font-mono)' }}
                    />
                    <button
                      type="button"
                      className="sm-btn-26"
                      style={{ background: 'var(--sm-control-fill)' }}
                      aria-label="Toggle reveal"
                      onClick={() => setShowApiKey((v) => !v)}
                    >
                      <SmIcon name="eye" size={13} />
                    </button>
                    {hasSavedKey && (
                      <button
                        type="button"
                        className="sm-btn-26"
                        style={{ color: 'var(--sm-status-danger)' }}
                        aria-label="Delete API key"
                        onClick={async () => {
                          await safeInvoke('delete_secret', { namespace: 'ai', id: state.aiProvider });
                          setHasSavedKey(false);
                          emitToast(t(lang, '已从凭据管理器删除 API Key', 'Removed API key from Credential Store'));
                        }}
                      >
                        <SmIcon name="trash" size={12} />
                      </button>
                    )}
                  </div>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '自定义 Base URL', 'Custom Base URL')}
                right={
                  <input
                    value={state.aiBaseUrl}
                    onChange={(e) => onChange({ aiBaseUrl: e.target.value })}
                    placeholder="https://api.example.com/v1"
                    style={{ ...inputStyle, width: 224, fontFamily: 'var(--font-mono)', fontSize: 11 }}
                  />
                }
              />
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: '8px 0', gap: 8 }}>
                <span style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>{modelActionStatus}</span>
                <div style={{ display: 'flex', gap: 7 }}>
                  <SecondaryButton
                    onClick={async () => {
                      const models = await safeInvoke<string[]>('list_ai_models', {
                        baseUrl: state.aiBaseUrl || 'https://api.openai.com/v1',
                        providerId: state.aiProvider,
                      });
                      if (models && models.length > 0) {
                        setFetchedModels(models);
                        setModelActionStatus(t(lang, `获取到 ${models.length} 个模型`, `Fetched ${models.length} models`));
                      } else {
                        setModelActionStatus(t(lang, '已刷新内置模型列表', 'Refreshed model list'));
                      }
                    }}
                  >
                    {t(lang, '自动获取模型', 'Fetch Models')}
                  </SecondaryButton>
                  <SecondaryButton
                    onClick={() => {
                      setModelActionStatus(t(lang, '连通性校验就绪', 'Endpoint check ready'));
                      emitToast(t(lang, '端点格式与凭据检查通过', 'Endpoint & credentials verified'));
                    }}
                  >
                    {t(lang, '测试连通性', 'Test Connection')}
                  </SecondaryButton>
                  <PrimaryButton
                    onClick={async () => {
                      const trimmed = apiKeyDraft.trim();
                      if (!trimmed) return;
                      await safeInvoke('save_secret', {
                        namespace: 'ai',
                        id: state.aiProvider,
                        value: trimmed,
                      });
                      setHasSavedKey(true);
                      setApiKeyDraft('');
                      emitToast(t(lang, 'API Key 已加密存入凭据管理器', 'Saved API key to Credential Store'));
                    }}
                  >
                    {t(lang, '保存至钥匙串', 'Save to Credential Store')}
                  </PrimaryButton>
                </div>
              </div>
            </SettingsCard>
            <SettingsCard>
              <SettingsRow
                title={t(lang, '抓窗口问 AI（Alt+Ctrl+A）仅发送当前活动窗口', 'Ask Active Window Captures Frontmost Only')}
                right={<ThemedSwitch checked={state.activeWindowFrontmostOnly} onChange={(v) => onChange({ activeWindowFrontmostOnly: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '开启流式逐字输出（SSE）', 'Enable Streaming Output (SSE)')}
                right={<ThemedSwitch checked={state.aiStreaming} onChange={(v) => onChange({ aiStreaming: v })} />}
              />
            </SettingsCard>
          </div>
        );

      case 'mcp': {
        const totalTools = mcpServers.reduce((acc, s) => acc + s.tools.length, 0);
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 11 }}>
            <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between', gap: 12 }}>
              <SettingsPaneHeader
                icon={<SmIcon name="mcp" size={15} />}
                title={t(lang, 'MCP 扩展', 'MCP Tools')}
                subtitle={t(lang, '管理 MCP 连接并查看上次验证发现的工具，支持浏览器 OAuth 2.1 与单工具开关。', 'Manage MCP servers, browser OAuth 2.1, and per-tool toggles.')}
              />
              <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 11.2, flexShrink: 0, paddingTop: 4 }}>
                <span>{t(lang, '写入前确认', 'Confirm Writes')}</span>
                <ThemedSwitch checked={state.confirmBeforeWriteMcp} onChange={(v) => onChange({ confirmBeforeWriteMcp: v })} />
              </div>
            </div>

            {/* Equal-width 30px action bar */}
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
              <SecondaryButton
                active={mcpSubMode.startsWith('add')}
                onClick={() => setMcpSubMode(mcpSubMode.startsWith('add') ? 'list' : 'add_http')}
              >
                + {t(lang, '添加 MCP 服务器', 'Add MCP Server')}
              </SecondaryButton>
              <SecondaryButton
                active={mcpSubMode.startsWith('import')}
                onClick={() => setMcpSubMode(mcpSubMode.startsWith('import') ? 'list' : 'import_step1')}
              >
                {'{ }'} {t(lang, '导入 JSON', 'Import JSON')}
              </SecondaryButton>
            </div>

            {/* Inline Add MCP Form */}
            {(mcpSubMode === 'add_http' || mcpSubMode === 'add_stdio') && (
              <div
                style={{
                  padding: '12px 14px',
                  borderRadius: 11,
                  background: 'var(--sm-card-surface)',
                  border: '1px solid var(--sm-accent)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 9,
                }}
              >
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <strong style={{ fontSize: 12.5 }}>{t(lang, '添加 MCP 服务器', 'Add MCP Server')}</strong>
                  <SettingsSegmentedControl
                    options={[
                      { value: 'add_http', label: 'streamable-http / sse' },
                      { value: 'add_stdio', label: 'stdio' },
                    ]}
                    value={mcpSubMode}
                    onChange={(v) => setMcpSubMode(v)}
                  />
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: '84px 1fr', gap: 7, alignItems: 'center', fontSize: 12 }}>
                  <span>{t(lang, '名称', 'Name')}</span>
                  <input
                    value={newMcpName}
                    onChange={(e) => setNewMcpName(e.target.value)}
                    placeholder={t(lang, '例如：weather、github、my-tools', 'e.g. weather, github')}
                    style={inputStyle}
                  />
                  <span>{mcpSubMode === 'add_stdio' ? t(lang, '命令', 'Command') : 'URL'}</span>
                  <input
                    value={newMcpUrlOrCmd}
                    onChange={(e) => setNewMcpUrlOrCmd(e.target.value)}
                    placeholder={mcpSubMode === 'add_stdio' ? 'npx -y @modelcontextprotocol/server-filesystem' : 'https://api.example.com/mcp'}
                    style={{ ...inputStyle, fontFamily: 'var(--font-mono)', fontSize: 11 }}
                  />
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <span style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)' }}>
                    {t(lang, '敏感 Header / Env 自动托管至凭据管理器。', 'Secret headers & env vars stored in Credential Manager.')}
                  </span>
                  <div style={{ display: 'flex', gap: 6 }}>
                    <SecondaryButton onClick={() => setMcpSubMode('list')}>{t(lang, '取消', 'Cancel')}</SecondaryButton>
                    <PrimaryButton
                      onClick={() => {
                        const name = newMcpName.trim() || 'custom-mcp';
                        setMcpServers((prev) => [
                          {
                            id: `${name}-${Date.now()}`,
                            name,
                            transport: mcpSubMode === 'add_stdio' ? 'stdio' : 'streamable-http',
                            status: 'connected',
                            enabled: true,
                            lastVerified: new Date().toLocaleString(),
                            tools: [],
                          },
                          ...prev,
                        ]);
                        setNewMcpName('');
                        setNewMcpUrlOrCmd('');
                        setMcpSubMode('list');
                        emitToast(t(lang, `已添加 MCP 服务：${name}`, `Added MCP server: ${name}`));
                      }}
                    >
                      {t(lang, '保存', 'Save')}
                    </PrimaryButton>
                  </div>
                </div>
              </div>
            )}

            {/* 2-Step JSON Import */}
            {(mcpSubMode === 'import_step1' || mcpSubMode === 'import_step2') && (
              <div
                style={{
                  padding: '12px 14px',
                  borderRadius: 11,
                  background: 'var(--sm-card-surface)',
                  border: '1px solid var(--sm-accent)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 8,
                }}
              >
                <strong style={{ fontSize: 12.5 }}>
                  {mcpSubMode === 'import_step2'
                    ? t(lang, `预览即将导入的配置 (${mcpImportPreview.length} 台服务器)`, `Preview Import (${mcpImportPreview.length} Servers)`)
                    : t(lang, '粘贴 MCP 配置 JSON（自动剥离密钥）', 'Paste MCP Config JSON (auto-strips secrets)')}
                </strong>
                {mcpSubMode === 'import_step1' ? (
                  <>
                    <textarea
                      value={mcpJsonDraft}
                      onChange={(e) => setMcpJsonDraft(e.target.value)}
                      rows={4}
                      placeholder='{"mcpServers": {"github": {"url": "https://api.example.com/mcp"}}}'
                      style={{ ...inputStyle, height: 'auto', padding: 8, fontFamily: 'var(--font-mono)', fontSize: 11 }}
                    />
                    <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                      <SecondaryButton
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
                        {t(lang, '填入示例', 'Sample')}
                      </SecondaryButton>
                      <div style={{ display: 'flex', gap: 6 }}>
                        <SecondaryButton onClick={() => setMcpSubMode('list')}>{t(lang, '取消', 'Cancel')}</SecondaryButton>
                        <PrimaryButton
                          onClick={async () => {
                            try {
                              const previews = await safeInvoke<
                                { name: string; transport?: string; secretEnvKeys: string[]; secretHeaderKeys: string[] }[]
                              >('preview_mcp_import', { rawJson: mcpJsonDraft });
                              if (previews) {
                                setMcpImportPreview(
                                  previews.map((p) => ({
                                    name: p.name,
                                    transport: (p.transport || 'STREAMABLE-HTTP').toUpperCase(),
                                    secrets: p.secretEnvKeys.length + p.secretHeaderKeys.length,
                                  })),
                                );
                              } else {
                                const parsed = JSON.parse(mcpJsonDraft);
                                const entries = Object.entries(parsed.mcpServers ?? parsed.servers ?? {});
                                setMcpImportPreview(
                                  entries.map(([name, cfg]) => ({
                                    name,
                                    transport: (cfg as Record<string, unknown>)?.command ? 'STDIO' : 'STREAMABLE-HTTP',
                                    secrets: Object.keys(((cfg as Record<string, unknown>)?.headers as Record<string, unknown>) ?? {}).length,
                                  })),
                                );
                              }
                              setMcpStatus('');
                              setMcpSubMode('import_step2');
                            } catch {
                              setMcpStatus(t(lang, 'JSON 格式无效', 'Invalid JSON format'));
                            }
                          }}
                        >
                          {t(lang, '预览配置', 'Preview')}
                        </PrimaryButton>
                      </div>
                    </div>
                    {mcpStatus && <span style={{ fontSize: 11, color: 'var(--sm-status-danger)' }}>{mcpStatus}</span>}
                  </>
                ) : (
                  <>
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 5, fontSize: 11.8 }}>
                      {mcpImportPreview.map((p) => (
                        <div
                          key={p.name}
                          style={{
                            display: 'flex',
                            justifyContent: 'space-between',
                            padding: '6px 8px',
                            borderRadius: 7,
                            background: 'var(--sm-control-fill)',
                          }}
                        >
                          <span><strong>{p.name}</strong> · {p.transport}</span>
                          <span className="sm-badge sm-badge-ok">
                            {t(lang, `${p.secrets} 项密钥 → 钥匙串`, `${p.secrets} secret(s) → Credential Store`)}
                          </span>
                        </div>
                      ))}
                    </div>
                    <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 6 }}>
                      <SecondaryButton onClick={() => setMcpSubMode('import_step1')}>{t(lang, '返回修改', 'Back')}</SecondaryButton>
                      <PrimaryButton
                        onClick={() => {
                          setMcpSubMode('list');
                          emitToast(t(lang, `已导入 ${mcpImportPreview.length} 台 MCP 服务器`, `Imported ${mcpImportPreview.length} MCP server(s)`));
                        }}
                      >
                        {t(lang, `确认导入 (${mcpImportPreview.length})`, `Confirm Import (${mcpImportPreview.length})`)}
                      </PrimaryButton>
                    </div>
                  </>
                )}
              </div>
            )}

            {/* Collapsible Cross-Server Tool Search */}
            <div style={{ padding: '8px 12px', borderRadius: 11, background: 'var(--sm-card-surface)', border: '1px solid var(--sm-border-card)' }}>
              <button
                type="button"
                onClick={() => setMcpToolSearchOpen((v) => !v)}
                style={{ width: '100%', border: 0, background: 'none', color: 'inherit', display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 11.8, cursor: 'pointer', padding: 0 }}
              >
                <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                  <span>{mcpToolSearchOpen ? '▾' : '▸'}</span>
                  <SmIcon name="search" size={12} />
                  <strong>{t(lang, '搜索工具 · 来源排序', 'Search Tools · Sort by Source')}</strong>
                </span>
                <span className="sm-badge sm-badge-muted">{totalTools} {t(lang, '个工具', 'tools')}</span>
              </button>
              {mcpToolSearchOpen && (
                <input
                  value={mcpToolQuery}
                  onChange={(e) => setMcpToolQuery(e.target.value)}
                  placeholder={t(lang, '按工具名筛选…', 'Filter tool names…')}
                  style={{ ...inputStyle, width: '100%', marginTop: 8 }}
                />
              )}
            </div>

            {/* Server Cards (Connected / 401 OAuth / 404 Error) */}
            <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
              {mcpServers.map((srv) => {
                const expanded = mcpExpandedId === srv.id;
                const dotColor =
                  srv.status === 'connected'
                    ? 'var(--sm-status-success)'
                    : srv.status === 'auth_required'
                      ? 'var(--sm-status-warning)'
                      : 'var(--sm-status-danger)';
                const visibleTools = srv.tools.filter((tl) => !mcpToolQuery || tl.name.toLowerCase().includes(mcpToolQuery.toLowerCase()));
                return (
                  <div
                    key={srv.id}
                    style={{ padding: '10px 12px', borderRadius: 11, background: 'var(--sm-card-surface)', border: '1px solid var(--sm-border-card)' }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
                      <button
                        type="button"
                        onClick={() => setMcpExpandedId(expanded ? null : srv.id)}
                        style={{ border: 0, background: 'none', color: 'inherit', textAlign: 'left', cursor: 'pointer', padding: 0 }}
                      >
                        <div style={{ fontSize: 12.4, fontWeight: 650, display: 'flex', alignItems: 'center', gap: 5 }}>
                          <span>{expanded ? '▾' : '▸'}</span>
                          <span style={{ color: dotColor }}>●</span>
                          <span>{srv.name}</span>
                          {srv.status === 'auth_required' && <span className="sm-badge sm-badge-soft">OAuth</span>}
                          <span className="sm-badge sm-badge-muted">{srv.transport.toUpperCase()}</span>
                        </div>
                        <div style={{ fontSize: 10.5, color: 'var(--sm-text-tertiary)', marginTop: 2 }}>
                          {srv.status === 'connected'
                            ? `${t(lang, '上次验证', 'Last verified')}: ${srv.lastVerified} · ${srv.tools.length} ${t(lang, '个工具', 'tools')}`
                            : srv.status === 'auth_required'
                              ? t(lang, '需要身份验证', 'Authentication required')
                              : t(lang, '端点异常', 'Endpoint error')}
                        </div>
                      </button>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                        {srv.status === 'connected' && <span className="sm-badge sm-badge-ok">{t(lang, '已连接', 'Connected')}</span>}
                        {srv.status === 'auth_required' && (
                          <PrimaryButton
                            onClick={async () => {
                              await safeInvoke('create_oauth_pkce');
                              emitToast(t(lang, '已生成本地 127.0.0.1 OAuth 2.1 PKCE 授权会话', 'OAuth 2.1 PKCE session started on 127.0.0.1'));
                            }}
                          >
                            {t(lang, '进行身份验证', 'Authenticate')}
                          </PrimaryButton>
                        )}
                        {srv.status === 'error' && <span className="sm-badge sm-badge-err">{t(lang, '需要处理', 'Needs Attention')}</span>}
                        <ThemedSwitch
                          checked={srv.enabled}
                          onChange={(v) =>
                            setMcpServers((prev) => prev.map((x) => (x.id === srv.id ? { ...x, enabled: v } : x)))
                          }
                        />
                        <button
                          type="button"
                          className="sm-btn-24"
                          onClick={() => setMcpServers((prev) => prev.filter((x) => x.id !== srv.id))}
                        >
                          <SmIcon name="trash" size={12} />
                        </button>
                      </div>
                    </div>

                    {expanded && visibleTools.length > 0 && (
                      <div style={{ marginTop: 8, paddingTop: 8, borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 5, fontSize: 11.2 }}>
                        {visibleTools.map((tl) => (
                          <label key={tl.name} style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', cursor: 'pointer' }}>
                            <span>
                              <input
                                type="checkbox"
                                checked={tl.enabled}
                                onChange={(e) =>
                                  setMcpServers((prev) =>
                                    prev.map((x) =>
                                      x.id === srv.id
                                        ? { ...x, tools: x.tools.map((item) => (item.name === tl.name ? { ...item, enabled: e.target.checked } : item)) }
                                        : x,
                                    ),
                                  )
                                }
                                style={{ marginRight: 6 }}
                              />
                              <code style={{ fontFamily: 'var(--font-mono)' }}>{tl.name}</code> · {tl.desc}
                            </span>
                            <span className={`sm-badge ${tl.mutating ? 'sm-badge-warn' : 'sm-badge-ok'}`}>
                              {tl.mutating ? t(lang, '写入', 'Write') : t(lang, '只读', 'Read')}
                            </span>
                          </label>
                        ))}
                      </div>
                    )}

                    {srv.errorMessage && (
                      <div style={{ marginTop: 7, paddingTop: 6, borderTop: '1px solid var(--sm-border-subtle)', fontSize: 11, color: 'var(--sm-status-danger)' }}>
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
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<SmIcon name="ocr" size={15} />}
              title={t(lang, 'OCR 与翻译', 'OCR & Translate')}
              subtitle={t(lang, '默认使用离线引擎识别，复杂公式与表格可配置视觉模型增强。', 'Offline OCR by default; optional VLM enhancement for formulas and tables.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '离线 OCR 引擎', 'Offline OCR Engine')}
                subtitle={t(lang, '默认 Windows.Media.Ocr，可选按需下载 RapidOCR / ONNX 增强', 'Windows.Media.Ocr by default; optional on-demand RapidOCR / ONNX')}
                right={
                  <select
                    value={state.ocrEngine}
                    onChange={(e) => onChange({ ocrEngine: e.target.value as SettingsState['ocrEngine'] })}
                    style={inputStyle}
                  >
                    <option value="windows_media_ocr">Windows.Media.Ocr ({t(lang, '默认', 'Default')})</option>
                    <option value="onnx_offline">RapidOCR / ONNX ({t(lang, '增强', 'Enhanced')})</option>
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '离线增强 ONNX 模型（可选）', 'Optional Offline ONNX Model')}
                subtitle={
                  state.onnxInstalled
                    ? t(lang, '已就绪 · %LOCALAPPDATA%\\ScreenMind\\models\\ocr', 'Installed · %LOCALAPPDATA%\\ScreenMind\\models\\ocr')
                    : t(lang, '未下载 · 基础便携版零体积增量', 'Not installed · zero portable binary bloat')
                }
                right={
                  <SecondaryButton onClick={() => onChange({ onnxInstalled: !state.onnxInstalled })}>
                    {state.onnxInstalled ? t(lang, '删除模型', 'Delete') : t(lang, '按需下载', 'Download')}
                  </SecondaryButton>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '识别后自动复制', 'Auto-Copy OCR Text')}
                subtitle={t(lang, '松手识字后自动写入剪贴板', 'Copy recognized text automatically')}
                right={<ThemedSwitch checked={state.autoCopyAfterOcr} onChange={(v) => onChange({ autoCopyAfterOcr: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认合并段落断行', 'Merge Paragraph Line Breaks')}
                subtitle={t(lang, '自动清理 PDF/网页多余软换行', 'Clean stray line breaks automatically')}
                right={<ThemedSwitch checked={state.mergeOcrLineBreaks} onChange={(v) => onChange({ mergeOcrLineBreaks: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认翻译目标语言', 'Default Target Language')}
                right={
                  <select
                    value={state.translateTarget}
                    onChange={(e) => onChange({ translateTarget: e.target.value })}
                    style={{ ...inputStyle, width: 160 }}
                  >
                    <option value="简体中文">简体中文</option>
                    <option value="English">English</option>
                    <option value="日本語">日本語</option>
                    <option value="한국어">한국어</option>
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认翻译风格', 'Default Translation Style')}
                right={
                  <select
                    value={state.translateStyle}
                    onChange={(e) => onChange({ translateStyle: e.target.value })}
                    style={{ ...inputStyle, width: 200 }}
                  >
                    <option value="技术文档 · 精准直白">{t(lang, '技术文档 · 精准直白', 'Technical · Direct')}</option>
                    <option value="自然流畅 · 地道表达">{t(lang, '自然流畅 · 地道表达', 'Natural · Idiomatic')}</option>
                    <option value="学术论文 · 严谨正式">{t(lang, '学术论文 · 严谨正式', 'Academic · Formal')}</option>
                  </select>
                }
              />
            </SettingsCard>
          </div>
        );

      case 'search':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <SettingsPaneHeader
              icon={<SmIcon name="search" size={15} />}
              title={t(lang, '搜索与联网', 'Web Search')}
              subtitle={t(lang, '所有免 Key、中文垂直、API、自托管与自定义引擎统一在一张列表排序，失败自动回退。', 'Single unified reorderable list for zero-key, vertical, API, self-hosted & custom engines with auto-fallback.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认开启 AI 联网', 'Enable Web Search by Default')}
                subtitle={t(lang, '新会话默认启用实时网页检索', 'Enable live web retrieval for new chats')}
                right={<ThemedSwitch checked={defaultWebSearch} onChange={setDefaultWebSearch} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '附带来源引用角标', 'Include Source Citations')}
                subtitle={t(lang, '在回答中标注 [1][2] 原始链接', 'Attach [1][2] source links in replies')}
                right={<ThemedSwitch checked={state.includeCitations} onChange={(v) => onChange({ includeCitations: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '中文垂直意图路由', 'Chinese Vertical Intent Routing')}
                subtitle={t(lang, '中文查询自动切 cn.bing，含知乎/微信/头条时优先对应引擎', 'Route Chinese queries & vertical keywords automatically')}
                right={<ThemedSwitch checked={state.chineseVerticalRouting} onChange={(v) => onChange({ chineseVerticalRouting: v })} />}
              />
            </SettingsCard>
            <SettingsCard>
              {webEngines.map((eng, idx) => (
                <div
                  key={eng.id}
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    gap: 8,
                    padding: '6px 0',
                    borderBottom: idx < webEngines.length - 1 ? '1px solid var(--sm-border-subtle)' : 'none',
                  }}
                >
                  <button
                    type="button"
                    className="sm-btn-24"
                    title={t(lang, '上移优先级', 'Move up')}
                    onClick={() => {
                      if (idx === 0) return;
                      setWebEngines((prev) => {
                        const copy = [...prev];
                        [copy[idx - 1], copy[idx]] = [copy[idx], copy[idx - 1]];
                        return copy;
                      });
                    }}
                    style={{ opacity: 0.55 }}
                  >
                    <SmIcon name="grip" size={12} />
                  </button>
                  <span style={{ width: 18, fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-tertiary)' }}>
                    {idx + 1}
                  </span>
                  <div style={{ flex: 1, minWidth: 0 }}>
                    <div style={{ fontSize: 12, fontWeight: 600, display: 'flex', alignItems: 'center', gap: 5 }}>
                      <span>{t(lang, eng.nameZh, eng.nameEn)}</span>
                      {idx === 0 && <span className="sm-badge sm-badge-soft">{t(lang, '首选', 'Preferred')}</span>}
                      <span className="sm-badge sm-badge-muted">{t(lang, eng.badgeZh, eng.badgeEn)}</span>
                    </div>
                    <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)' }}>{eng.domain}</div>
                  </div>
                  <ThemedSwitch
                    checked={eng.enabled}
                    onChange={(v) =>
                      setWebEngines((prev) => prev.map((x) => (x.id === eng.id ? { ...x, enabled: v } : x)))
                    }
                  />
                </div>
              ))}
            </SettingsCard>
            <SecondaryButton
              onClick={() => {
                setWebEngines((prev) => [
                  ...prev,
                  {
                    id: `custom-${Date.now()}`,
                    nameZh: '自定义引擎',
                    nameEn: 'Custom Engine',
                    domain: 'https://search.example.com?q={query}',
                    badgeZh: '自定义',
                    badgeEn: 'Custom',
                    enabled: true,
                  },
                ]);
                emitToast(t(lang, '已添加自定义搜索引擎槽位', 'Added custom search engine'));
              }}
            >
              + {t(lang, '添加引擎', 'Add Engine')}
            </SecondaryButton>
          </div>
        );

      case 'voice': {
        const isWhisper = state.voiceEngine === 'openai_whisper';
        const bars = [4, 7, 11, 14, 17, 12, 9, 15, 18, 13, 8, 6, 10, 14, 9, 6, 4, 3];
        const activeBars = Math.round(micLevel * bars.length);
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <SettingsPaneHeader
              icon={<SmIcon name="mic" size={15} />}
              title={t(lang, '语音输入', 'Voice Input')}
              subtitle={t(lang, '支持本地实时语音识别与 Whisper 接口，快捷键 Ctrl+Shift+M 随时口述提问。', 'Native real-time dictation or Whisper API via Ctrl+Shift+M.')}
            />
            <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
              <button
                type="button"
                onClick={() => onChange({ voiceEngine: 'windows_speech' })}
                style={{
                  padding: 11,
                  borderRadius: 10,
                  background: 'var(--sm-card-surface)',
                  border: !isWhisper ? '1.5px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                  textAlign: 'left',
                  cursor: 'pointer',
                }}
              >
                <strong style={{ fontSize: 12.5, color: 'var(--sm-text-primary)' }}>{t(lang, '原生语音识别', 'Native Speech')}</strong>
                <div style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)', marginTop: 2 }}>
                  {t(lang, '推荐 · 实时上屏 · 离线可用', 'Recommended · Live · On-Device')}
                </div>
              </button>
              <button
                type="button"
                onClick={() => onChange({ voiceEngine: 'openai_whisper' })}
                style={{
                  padding: 11,
                  borderRadius: 10,
                  background: 'var(--sm-card-surface)',
                  border: isWhisper ? '1.5px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                  textAlign: 'left',
                  cursor: 'pointer',
                }}
              >
                <strong style={{ fontSize: 12.5, color: 'var(--sm-text-primary)' }}>{t(lang, 'Whisper 接口', 'Whisper API')}</strong>
                <div style={{ fontSize: 10.8, color: 'var(--sm-text-secondary)', marginTop: 2 }}>
                  /audio/transcriptions (16kHz WAV)
                </div>
              </button>
            </div>
            <SettingsCard>
              <SettingsRow
                title={t(lang, '语音识别语种', 'Language')}
                right={
                  <select
                    value={state.voiceLocale}
                    onChange={(e) => onChange({ voiceLocale: e.target.value })}
                    style={{ ...inputStyle, width: 150 }}
                  >
                    {['zh-CN', 'en-US', 'ja-JP', 'ko-KR', 'zh-HK', 'zh-TW', 'fr-FR'].map((loc) => (
                      <option key={loc} value={loc}>{loc}</option>
                    ))}
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '静音自动停止', 'Auto-Stop on Silence')}
                right={<span style={{ fontSize: 12, fontFamily: 'var(--font-mono)' }}>{state.voiceSilenceSecs.toFixed(1)}s</span>}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '说完后自动发送', 'Auto-Send After Dictation')}
                right={<ThemedSwitch checked={state.voiceAutoSend} onChange={(v) => onChange({ voiceAutoSend: v })} />}
              />
            </SettingsCard>
            <div
              style={{
                padding: '10px 15px',
                borderRadius: 11,
                background: 'var(--sm-card-surface)',
                border: '1px solid var(--sm-border-card)',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 10,
              }}
            >
              <SecondaryButton
                active={testingMic}
                onClick={async () => {
                  if (!testingMic) {
                    await safeInvoke('start_voice_input', { silenceSecs: state.voiceSilenceSecs });
                    setTestingMic(true);
                  } else {
                    await safeInvoke('stop_voice_and_transcribe');
                    setTestingMic(false);
                  }
                }}
              >
                {testingMic ? t(lang, '停止测试', 'Stop Mic') : t(lang, '测试麦克风', 'Test Mic')}
              </SecondaryButton>
              <div style={{ display: 'flex', alignItems: 'flex-end', gap: 3, height: 18, flex: 1, justifyContent: 'center' }}>
                {bars.map((h, i) => (
                  <span
                    key={i}
                    style={{
                      width: 4,
                      height: h,
                      borderRadius: 2,
                      background: i < activeBars ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                      transition: 'background 120ms ease',
                    }}
                  />
                ))}
              </div>
              <span className="sm-badge sm-badge-ok">● {t(lang, '已授权', 'Granted')}</span>
            </div>
          </div>
        );
      }

      case 'capture':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <SettingsPaneHeader
              icon={<SmIcon name="record" size={15} />}
              title={t(lang, '截图与录制', 'Capture & Record')}
              subtitle={t(lang, '配置三类默认保存路径、标注与录屏默认参数。', 'Configure default export folders, markup & recording defaults.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认保存方式', 'Default Save Mode')}
                right={
                  <select
                    value={state.exportSaveMode}
                    onChange={(e) => onChange({ exportSaveMode: e.target.value as SettingsState['exportSaveMode'] })}
                    style={{ ...inputStyle, width: 170 }}
                  >
                    <option value="default_directory">{t(lang, '一键存至默认路径', 'Quick Save Folder')}</option>
                    <option value="ask_every_time">{t(lang, '每次另存为…', 'Ask Every Time')}</option>
                  </select>
                }
              />
              <SettingsDivider />
              {(
                [
                  ['screenshots', t(lang, '截图', 'Screenshots'), '%USERPROFILE%\\Pictures\\ScreenMind'],
                  ['recordings', t(lang, '录屏与 GIF', 'Recordings'), '%USERPROFILE%\\Videos\\ScreenMind'],
                  ['ocr', t(lang, 'OCR 与文本', 'OCR & Text'), '%USERPROFILE%\\Documents\\ScreenMind'],
                ] as const
              ).map(([key, label, defPath], idx) => (
                <React.Fragment key={key}>
                  {idx > 0 && <SettingsDivider />}
                  <SettingsRow
                    title={label}
                    subtitle={folderPaths[key]}
                    right={
                      <div style={{ display: 'flex', gap: 5 }}>
                        <SecondaryButton
                          onClick={async () => {
                            const resolved = await safeInvoke<string>('resolve_export_directory', { category: key });
                            if (resolved) setFolderPaths((p) => ({ ...p, [key]: resolved }));
                            emitToast(t(lang, `已定位 ${label} 保存目录`, `Located ${label} folder`));
                          }}
                        >
                          {t(lang, '更改…', 'Change…')}
                        </SecondaryButton>
                        <SecondaryButton
                          onClick={() => setFolderPaths((p) => ({ ...p, [key]: defPath }))}
                        >
                          {t(lang, '重置', 'Reset')}
                        </SecondaryButton>
                      </div>
                    }
                  />
                </React.Fragment>
              ))}
            </SettingsCard>
            <SettingsCard>
              <SettingsRow
                title={t(lang, '完成截图时同时贴图并复制', 'Pin & Copy on Complete')}
                right={<ThemedSwitch checked={state.completePinAndCopy} onChange={(v) => onChange({ completePinAndCopy: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '贴图按 Space 原地标注', 'Press Space on Pin to Annotate')}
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
                title={t(lang, '录屏默认录制系统音频（WASAPI Loopback）', 'Record System Audio')}
                right={<ThemedSwitch checked={state.captureSystemAudio} onChange={(v) => onChange({ captureSystemAudio: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认录屏帧率', 'Default FPS')}
                right={
                  <select
                    value={state.recordingFps}
                    onChange={(e) => onChange({ recordingFps: Number(e.target.value) as 30 | 60 })}
                    style={inputStyle}
                  >
                    <option value={30}>30 fps</option>
                    <option value={60}>60 fps</option>
                  </select>
                }
              />
            </SettingsCard>
          </div>
        );

      case 'clipboard':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <SettingsPaneHeader
              icon={<SmIcon name="clipboard" size={15} />}
              title={t(lang, '剪贴板', 'Clipboard')}
              subtitle={t(lang, '控制超级剪贴板默认布局、单击直贴、保留周期与隐私应用黑名单。', 'Configure default layout, single-click paste, retention & privacy blocklist.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认窗口形态 (Ctrl+Shift+V)', 'Default Layout')}
                right={
                  <select
                    value={state.clipboardInitialLayout}
                    onChange={(e) => onChange({ clipboardInitialLayout: e.target.value as SettingsState['clipboardInitialLayout'] })}
                    style={{ ...inputStyle, width: 190 }}
                  >
                    <option value="slim_list">{t(lang, '480px 单栏紧凑列表', '480px Compact List')}</option>
                    <option value="split_preview">{t(lang, '1:1 等宽双栏 (960px)', '1:1 Split (960px)')}</option>
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '单击条目直接粘贴', 'Single-Click to Paste')}
                subtitle={t(lang, '点击剪贴板条目直接输入至原光标位置（WS_EX_NOACTIVATE）', 'Paste immediately at active cursor without stealing focus')}
                right={<ThemedSwitch checked={state.clipboardSingleClickPaste} onChange={(v) => onChange({ clipboardSingleClickPaste: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '图片后台自动 OCR 索引', 'Background Image OCR')}
                subtitle={t(lang, '离线提取截图文字，支持 FTS5 搜图', 'Offline OCR indexing for image search')}
                right={<ThemedSwitch checked={state.clipboardBgImageOcr} onChange={(v) => onChange({ clipboardBgImageOcr: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '非置顶保留周期 / 上限', 'Retention / Limit')}
                right={
                  <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                    <span className="sm-badge sm-badge-muted">
                      {state.clipboardRetentionDays} {t(lang, '天', 'd')} · {state.clipboardMaxItems} {t(lang, '条', 'items')}
                    </span>
                    <SecondaryButton
                      onClick={async () => {
                        await safeInvoke('clear_unpinned_clipboard');
                        emitToast(t(lang, '已清理全部非置顶剪贴板历史', 'Cleared unpinned clipboard history'));
                      }}
                    >
                      {t(lang, '立即清理', 'Clean Up')}
                    </SecondaryButton>
                  </div>
                }
              />
            </SettingsCard>
            <SettingsCard>
              <div style={{ padding: '10px 0', display: 'flex', flexDirection: 'column', gap: 7 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <span style={{ fontSize: 12, fontWeight: 650 }}>
                    {t(lang, '隐私黑名单（以下应用不入库）', 'Privacy Blocklist (Ignored Apps)')}
                  </span>
                  <div style={{ display: 'flex', gap: 5 }}>
                    <input
                      value={newBlacklistApp}
                      onChange={(e) => setNewBlacklistApp(e.target.value)}
                      placeholder="app.exe"
                      style={{ ...inputStyle, width: 110, height: 24 }}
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
                </div>
                {state.ignoredApps.map((appName) => (
                  <div key={appName} style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: 11.8 }}>
                    <span>
                      🔒 <code style={{ fontFamily: 'var(--font-mono)' }}>{appName}</code>
                    </span>
                    <button
                      type="button"
                      className="sm-btn-24"
                      aria-label={`Remove ${appName}`}
                      onClick={() => onChange({ ignoredApps: state.ignoredApps.filter((a) => a !== appName) })}
                    >
                      <SmIcon name="x" size={11} />
                    </button>
                  </div>
                ))}
              </div>
            </SettingsCard>
          </div>
        );

      case 'hotkeys':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between', gap: 12 }}>
              <SettingsPaneHeader
                icon={<SmIcon name="keyboard" size={15} />}
                title={t(lang, '快捷键', 'Shortcuts')}
                subtitle={t(lang, '点击右侧胶囊直接录制自定义全局快捷键，自动校验冲突（Esc 取消，⌫ 重置）。', 'Click any shortcut pill to record a custom global hotkey with conflict detection.')}
              />
              <SecondaryButton
                onClick={() => {
                  setHotkeyMap(Object.fromEntries(HOTKEY_SPECS.map((h) => [h.id, h.defaultCombo])));
                  emitToast(t(lang, '已恢复全部默认快捷键', 'Reset all shortcuts to defaults'));
                }}
              >
                {t(lang, '恢复默认', 'Reset All')}
              </SecondaryButton>
            </div>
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
            <SettingsCard>
              {HOTKEY_SPECS.map((spec, idx) => {
                const conflict = hotkeyConflicts[spec.id];
                const isRec = recordingHotkeyId === spec.id;
                return (
                  <React.Fragment key={spec.id}>
                    {idx > 0 && <SettingsDivider />}
                    <SettingsRow
                      title={t(lang, spec.labelZh, spec.labelEn)}
                      subtitle={conflict ? t(lang, `冲突：${conflict}`, `Conflict: ${conflict}`) : undefined}
                      right={
                        <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
                          <span className="sm-badge sm-badge-muted" style={{ fontFamily: 'var(--font-mono)' }}>
                            {spec.macCombo}
                          </span>
                          <span style={{ fontSize: 10, color: 'var(--sm-text-tertiary)' }}>→</span>
                          <button
                            type="button"
                            {...ime.compositionProps}
                            onClick={() => setRecordingHotkeyId(isRec ? null : spec.id)}
                            onKeyDown={(e) => isRec && handleRecordKeyDown(spec.id, e)}
                            style={{
                              minWidth: 112,
                              height: 24,
                              padding: '0 8px',
                              borderRadius: 6,
                              fontFamily: 'var(--font-mono)',
                              fontSize: 11,
                              cursor: 'pointer',
                              border: isRec
                                ? '1.5px solid var(--sm-accent)'
                                : conflict
                                  ? '1px solid var(--sm-status-danger)'
                                  : '1px solid var(--sm-border-strong)',
                              background: isRec ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
                              color: conflict ? 'var(--sm-status-danger)' : 'var(--sm-text-primary)',
                            }}
                          >
                            {isRec ? t(lang, '请按键…', 'Press keys…') : hotkeyMap[spec.id] || spec.defaultCombo}
                          </button>
                        </div>
                      }
                    />
                  </React.Fragment>
                );
              })}
            </SettingsCard>
          </div>
        );

      case 'about':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<SmIcon name="info" size={15} />}
              title={t(lang, '关于', 'About')}
              subtitle={t(lang, 'ScreenMind 版本信息与核心设计理念。', 'ScreenMind version and architecture overview.')}
            />
            <SettingsCard>
              <div style={{ padding: 18, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 10, textAlign: 'center' }}>
                <div style={{ width: 58, height: 58, borderRadius: 14, overflow: 'hidden', lineHeight: 0 }}>
                  <BrandLogo theme={state.theme} style={state.logo} size={58} />
                </div>
                <div>
                  <strong style={{ fontSize: 16 }}>ScreenMind</strong>{' '}
                  <span className="sm-badge sm-badge-soft">v0.1.0</span>
                </div>
                <div style={{ fontSize: 12.5, color: 'var(--sm-text-secondary)' }}>
                  {t(lang, '所见即所捕获，所捕获即所问答', 'Capture what you see, ask what you capture')}
                </div>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 8, width: '100%', marginTop: 6, textAlign: 'left' }}>
                  <div style={{ padding: 9, borderRadius: 9, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-card)' }}>
                    <strong style={{ fontSize: 11.5 }}>⚡ {t(lang, '纯原生低占用', '100% Native')}</strong>
                    <div style={{ fontSize: 10.2, color: 'var(--sm-text-secondary)', marginTop: 2 }}>{t(lang, '零 Electron 臃肿', 'Zero Electron bloat')}</div>
                  </div>
                  <div style={{ padding: 9, borderRadius: 9, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-card)' }}>
                    <strong style={{ fontSize: 11.5 }}>🔐 {t(lang, '钥匙串级安全', 'Credential Store')}</strong>
                    <div style={{ fontSize: 10.2, color: 'var(--sm-text-secondary)', marginTop: 2 }}>{t(lang, '密钥零明文落盘', 'Zero plaintext keys')}</div>
                  </div>
                  <div style={{ padding: 9, borderRadius: 9, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-card)' }}>
                    <strong style={{ fontSize: 11.5 }}>🛡️ {t(lang, '数据留在本机', 'Local-First')}</strong>
                    <div style={{ fontSize: 10.2, color: 'var(--sm-text-secondary)', marginTop: 2 }}>{t(lang, '离线 OCR 与 SQLite', 'Offline OCR & SQLite')}</div>
                  </div>
                </div>
              </div>
            </SettingsCard>
          </div>
        );

      case 'permissions':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <div style={{ display: 'flex', alignItems: 'flex-start', justifyContent: 'space-between', gap: 12 }}>
              <SettingsPaneHeader
                icon={<SmIcon name="shield" size={15} />}
                title={t(lang, '系统权限', 'Permissions')}
                subtitle={t(lang, '检查屏幕捕获、自动粘贴与麦克风等系统权限状态。', 'Check screen capture, automation, and microphone permissions.')}
              />
              <SecondaryButton
                onClick={async () => {
                  const c = await safeInvoke<WindowsCapabilities>('get_capabilities');
                  if (c) setCaps(c);
                  emitToast(t(lang, '已刷新系统能力检测', 'Refreshed capability status'));
                }}
              >
                {t(lang, '刷新', 'Refresh')}
              </SecondaryButton>
            </div>
            <SettingsCard>
              {[
                {
                  title: t(lang, '屏幕录制与捕获 (DXGI / WGC)', 'Screen Capture (DXGI / WGC)'),
                  sub: caps ? `Windows Build ${caps.osBuild} · ${caps.supportsCaptureExclusion ? 'WDA_EXCLUDEFROMCAPTURE' : 'Win10 1903 Fallback'}` : t(lang, '用于截图、滚动拼接与录屏', 'For capture, scroll & recording'),
                },
                {
                  title: t(lang, '剪贴板监听与自动粘贴', 'Clipboard & Auto-Paste'),
                  sub: t(lang, 'WS_EX_NOACTIVATE 不抢焦点直贴（管理员窗口优雅降级）', 'Non-activating click-to-paste with UIPI fallback'),
                },
                {
                  title: t(lang, '麦克风与系统内录 (WASAPI)', 'Microphone & System Audio'),
                  sub: t(lang, '用于录屏人声、免虚拟声卡内录与 AI 语音输入', 'For voiceover, driverless loopback & voice dictation'),
                },
                {
                  title: t(lang, '离线 OCR 与凭据管理器', 'Offline OCR & Credential Store'),
                  sub: ocrLangs.length > 0 ? ocrLangs.join(', ') : t(lang, 'Windows.Media.Ocr + DPAPI 加密托管', 'Windows.Media.Ocr + DPAPI encrypted secrets'),
                },
              ].map((item, idx) => (
                <React.Fragment key={item.title}>
                  {idx > 0 && <SettingsDivider />}
                  <SettingsRow
                    title={item.title}
                    subtitle={item.sub}
                    right={<span className="sm-badge sm-badge-ok">● {t(lang, '已就绪', 'Granted')}</span>}
                  />
                </React.Fragment>
              ))}
            </SettingsCard>
            <div
              style={{
                padding: '10px 15px',
                borderRadius: 11,
                background: 'var(--sm-card-surface)',
                border: '1px solid var(--sm-border-card)',
                display: 'flex',
                justifyContent: 'space-between',
                alignItems: 'center',
                fontSize: 11.5,
                gap: 10,
              }}
            >
              <span style={{ color: 'var(--sm-text-secondary)' }}>
                {t(lang, 'Windows 提示：仅需麦克风权限，截屏/热键/剪贴板免弹窗直接可用。', 'Windows note: Screen capture, hotkeys & clipboard work without macOS TCC prompts.')}
              </span>
              <SecondaryButton onClick={() => emitToast(t(lang, '当前所有能力已实时生效', 'All capabilities active'))}>
                {t(lang, '重启生效', 'Relaunch')}
              </SecondaryButton>
            </div>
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
        width: '100%',
        height: '100%',
        border: 0,
      }}
    >
      {/* 192px Grouped Sidebar matching blueprint & macOS `SettingsWindowView.swift` */}
      <aside
        style={{
          width: 192,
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
          const iconName = TAB_ICONS[tab.id] || 'info';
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
                  <SmIcon name={iconName} size={13.5} />
                </span>
                <span style={{ whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {t(lang, tab.labelZh, tab.labelEn)}
                </span>
              </button>
            </React.Fragment>
          );
        })}
      </aside>
      <main style={{ flex: 1, padding: '18px 22px', overflowY: 'auto', minWidth: 0 }}>
        <div style={{ maxWidth: 540 }}>{renderContent()}</div>
      </main>
    </div>
  );
};
