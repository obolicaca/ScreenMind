import React, { useEffect, useState } from 'react';
import {
  Check,
  CircleDot,
  Clipboard,
  Cpu,
  Info,
  Keyboard,
  Mic,
  Network,
  ScanText,
  Search,
  ShieldCheck,
  Sun,
} from 'lucide-react';
import { BrandLogo } from '../shared/BrandLogo';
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
import { BUILTIN_WEB_ENGINES, HOTKEY_SPECS, SETTINGS_TABS, t } from '../shared/i18n';
import { safeInvoke, safeListen, type WindowsCapabilities } from '../shared/tauriBridge';
import {
  ALL_LOGOS,
  ALL_THEMES,
  type AppLanguageId,
  type AppLogoStyleId,
  type AppThemeId,
} from '../shared/types';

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

const TAB_ICONS: Record<string, React.ComponentType<{ size?: number; strokeWidth?: number }>> = {
  appearance: Sun,
  models: Cpu,
  mcp: Network,
  ocr: ScanText,
  search: Search,
  voice: Mic,
  capture: CircleDot,
  clipboard: Clipboard,
  hotkeys: Keyboard,
  about: Info,
  permissions: ShieldCheck,
};

const MINI_THEME_STYLES: Record<
  AppThemeId,
  {
    bg: string;
    border: string;
    tagFg: string;
    tagBg: string;
    tagBorder?: string;
    blockLeftBg: string;
    blockLeftBorder: string;
    blockRightBg: string;
    blockRightBorder?: string;
  }
> = {
  apple_monochrome: {
    bg: '#F5F5F7',
    border: 'rgba(0,0,0,0.08)',
    tagFg: '#1D1D1F',
    tagBg: 'rgba(29,29,31,0.09)',
    blockLeftBg: '#FFFFFF',
    blockLeftBorder: 'rgba(0,0,0,0.08)',
    blockRightBg: '#1D1D1F',
  },
  citrus_frost: {
    bg: '#FAF5F0',
    border: 'rgba(234,88,12,0.18)',
    tagFg: '#EA580C',
    tagBg: '#FDECE2',
    blockLeftBg: '#FFFFFF',
    blockLeftBorder: 'rgba(234,88,12,0.18)',
    blockRightBg: '#EA580C',
  },
  liquid_crystal: {
    bg: 'linear-gradient(135deg, #B7C6BC 0%, #7C9389 50%, #5C736B 100%)',
    border: 'rgba(255,255,255,0.84)',
    tagFg: '#FFFFFF',
    tagBg: 'rgba(255,255,255,0.24)',
    tagBorder: 'rgba(255,255,255,0.65)',
    blockLeftBg: 'rgba(255,255,255,0.14)',
    blockLeftBorder: 'rgba(76,194,255,0.88)',
    blockRightBg: 'rgba(26,35,33,0.34)',
    blockRightBorder: 'rgba(255,255,255,0.36)',
  },
  mist_frosted: {
    bg: 'linear-gradient(135deg, #EDF4F2 0%, #DCE8EE 100%)',
    border: 'rgba(255,255,255,0.90)',
    tagFg: '#0A84FF',
    tagBg: 'rgba(10,132,255,0.14)',
    blockLeftBg: 'rgba(255,255,255,0.88)',
    blockLeftBorder: 'rgba(15,23,42,0.08)',
    blockRightBg: '#0A84FF',
  },
  obsidian_smoked: {
    bg: 'linear-gradient(135deg, #1B2838 0%, #111827 100%)',
    border: 'rgba(255,255,255,0.26)',
    tagFg: '#38BDF8',
    tagBg: 'rgba(56,189,248,0.22)',
    blockLeftBg: 'rgba(255,255,255,0.10)',
    blockLeftBorder: 'rgba(255,255,255,0.18)',
    blockRightBg: '#38BDF8',
  },
  sakura_mist: {
    bg: 'linear-gradient(135deg, #FFF1F6 0%, #FFE0EC 50%, #F9C8DC 100%)',
    border: 'rgba(255,255,255,0.94)',
    tagFg: '#A83862',
    tagBg: 'rgba(242,139,176,0.28)',
    blockLeftBg: 'rgba(255,255,255,0.82)',
    blockLeftBorder: 'rgba(255,255,255,0.94)',
    blockRightBg: '#F28BB0',
  },
};

const ThemeMiniCard: React.FC<{
  meta: (typeof ALL_THEMES)[number];
  isSelected: boolean;
  lang: AppLanguageId;
  onSelect: () => void;
}> = ({ meta, isSelected, lang, onSelect }) => {
  const s = MINI_THEME_STYLES[meta.id];
  return (
    <button
      type="button"
      className="sm-option-card"
      data-selected={isSelected ? 'true' : 'false'}
      onClick={onSelect}
      style={{
        padding: 8,
        display: 'flex',
        flexDirection: 'column',
        gap: 7,
        width: '100%',
      }}
    >
      {/* 52px macOS miniature window preview */}
      <div
        style={{
          height: 52,
          width: '100%',
          borderRadius: 7.5,
          padding: 6,
          background: s.bg,
          border: `${meta.id === 'liquid_crystal' ? 1.2 : 0.85}px solid ${s.border}`,
          display: 'flex',
          flexDirection: 'column',
          justifyContent: 'space-between',
          boxSizing: 'border-box',
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
          <div style={{ display: 'flex', gap: 3 }}>
            <span style={{ width: 5, height: 5, borderRadius: '50%', background: '#FF5F57' }} />
            <span style={{ width: 5, height: 5, borderRadius: '50%', background: '#FEBC2E' }} />
            <span style={{ width: 5, height: 5, borderRadius: '50%', background: '#28C840' }} />
          </div>
          <span
            style={{
              fontSize: 8.5,
              fontWeight: 600,
              color: s.tagFg,
              background: s.tagBg,
              border: s.tagBorder ? `0.6px solid ${s.tagBorder}` : 'none',
              padding: '1px 5px',
              borderRadius: 999,
              lineHeight: 1.2,
            }}
          >
            {t(lang, meta.tagZh, meta.tagEn)}
          </span>
        </div>
        <div style={{ display: 'flex', gap: 4, height: 18 }}>
          <div
            style={{
              flex: 1,
              borderRadius: 4.5,
              background: s.blockLeftBg,
              border: `0.8px solid ${s.blockLeftBorder}`,
            }}
          />
          <div
            style={{
              width: meta.id === 'liquid_crystal' ? '45%' : 18,
              borderRadius: 4.5,
              background: s.blockRightBg,
              border: s.blockRightBorder ? `0.8px solid ${s.blockRightBorder}` : 'none',
            }}
          />
        </div>
      </div>

      {/* Title + Checkmark + Subtitle */}
      <div style={{ padding: '0 2px', width: '100%' }}>
        <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 4 }}>
          <span
            style={{
              fontSize: 11.8,
              fontWeight: 600,
              color: 'var(--sm-text-primary)',
              whiteSpace: 'nowrap',
              overflow: 'hidden',
              textOverflow: 'ellipsis',
            }}
          >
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
              <Check size={9} strokeWidth={3} />
            </span>
          )}
        </div>
        <div
          style={{
            fontSize: 9.8,
            color: 'var(--sm-text-tertiary)',
            marginTop: 1.5,
            whiteSpace: 'nowrap',
            overflow: 'hidden',
            textOverflow: 'ellipsis',
          }}
        >
          {t(lang, meta.subtitleZh, meta.subtitleEn)}
        </div>
      </div>
    </button>
  );
};

export const SettingsWindow: React.FC<{
  initialTab?: string;
  state: SettingsState;
  onChange: (patch: Partial<SettingsState>) => void;
  hotkeyConflicts?: Record<string, string>;
}> = ({ initialTab = 'appearance', state, onChange, hotkeyConflicts = {} }) => {
  const [activeTab, setActiveTab] = useState(initialTab);
  const [apiKeyDraft, setApiKeyDraft] = useState('');
  const [hasSavedKey, setHasSavedKey] = useState(false);
  const [mcpJsonDraft, setMcpJsonDraft] = useState('');
  const [mcpStatus, setMcpStatus] = useState('');
  const [newBlacklistApp, setNewBlacklistApp] = useState('');
  const [caps, setCaps] = useState<WindowsCapabilities | null>(null);
  const [ocrLangs, setOcrLangs] = useState<string[]>([]);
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

  const inputStyle: React.CSSProperties = {
    padding: '4px 8px',
    borderRadius: 6,
    background: 'var(--sm-surface-read)',
    color: 'var(--sm-text-primary)',
    border: '1px solid var(--sm-border-card)',
    fontSize: 12,
    outline: 'none',
  };

  const conflictEntries = Object.entries(hotkeyConflicts);
  const coreHotkeys = HOTKEY_SPECS.slice(0, 5);
  const auxHotkeys = HOTKEY_SPECS.slice(5);

  const renderContent = () => {
    switch (activeTab) {
      case 'appearance': {
        const previewTheme: AppThemeId = state.syncIconWithTheme ? state.theme : 'apple_monochrome';
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<Sun size={15} />}
              title={t(lang, '外观与主题', 'Appearance')}
              subtitle={t(lang, '6 套内置主题与界面语言实时切换。', '6 built-in themes and live language switching.')}
            />

            {/* 2 rows × 3 columns ThemeMiniCard grid */}
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 9 }}>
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
                    className="sm-option-card"
                    data-selected={selected ? 'true' : 'false'}
                    onClick={() => onChange({ logo: l.id })}
                    style={{
                      padding: '10px 11px',
                      display: 'flex',
                      alignItems: 'center',
                      gap: 11,
                      width: '100%',
                    }}
                  >
                    <div
                      style={{
                        borderRadius: 9,
                        overflow: 'hidden',
                        flexShrink: 0,
                        boxShadow: '0 1.5px 3px rgba(0,0,0,0.10)',
                        lineHeight: 0,
                      }}
                    >
                      <BrandLogo theme={previewTheme} style={l.id} size={38} />
                    </div>
                    <div style={{ flex: 1, minWidth: 0 }}>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                        <span style={{ fontSize: 12.2, fontWeight: 600, color: 'var(--sm-text-primary)', whiteSpace: 'nowrap' }}>
                          {t(lang, l.nameZh, l.nameEn)}
                        </span>
                        <span style={{ flex: 1 }} />
                        <span
                          style={{
                            padding: '2px 5px',
                            borderRadius: 5.5,
                            background: 'var(--sm-control-fill)',
                            border: '0.7px solid var(--sm-border-card)',
                            lineHeight: 0,
                          }}
                        >
                          <BrandLogo theme="apple_monochrome" style={l.id} size={13} />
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
                              flexShrink: 0,
                            }}
                          >
                            <Check size={9} strokeWidth={3} />
                          </span>
                        )}
                      </div>
                      <div style={{ fontSize: 10.2, color: 'var(--sm-text-tertiary)', marginTop: 3 }}>
                        {l.id === 's_flow_flame'
                          ? t(lang, '流体双曲线 · 灵动精致', 'Fluid S-Curve · Refined')
                          : t(lang, '取景角框 · 工具属性鲜明', 'Viewfinder · Tool-Focused')}
                      </div>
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
                subtitle={t(lang, '同步更新应用与托盘图标配色', 'Matches app and tray icon to active theme')}
                right={<ThemedSwitch checked={state.syncIconWithTheme} onChange={(v) => onChange({ syncIconWithTheme: v })} label="sync-icon" />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '开机自启并常驻托盘', 'Launch at Login')}
                subtitle={t(lang, '开机自动启动，常驻系统托盘', 'Launches automatically in the system tray')}
                right={<ThemedSwitch checked={state.launchAtLogin} onChange={(v) => onChange({ launchAtLogin: v })} label="launch-login" />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '记住窗口尺寸与分栏位置', 'Remember Window Geometry')}
                subtitle={t(lang, '恢复 OCR/AI 与超级剪贴板上次布局', 'Restores layout for Split OCR/AI and Super Clipboard')}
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
              icon={<Cpu size={15} />}
              title={t(lang, '大模型', 'AI Models')}
              subtitle={t(lang, '统一流式协议接入云端与本地大模型，密钥仅存入凭据管理器。', 'Unified streaming providers with Credential Manager secret storage.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认提供商', 'Default Provider')}
                right={
                  <select
                    value={state.aiProvider}
                    onChange={(e) => onChange({ aiProvider: e.target.value })}
                    style={inputStyle}
                  >
                    <option value="openAICompatible">OpenAI Compatible</option>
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
                title="Base URL"
                right={
                  <input
                    value={state.aiBaseUrl}
                    onChange={(e) => onChange({ aiBaseUrl: e.target.value })}
                    placeholder="https://api.openai.com/v1"
                    style={{ ...inputStyle, width: 220, fontFamily: 'var(--font-mono)' }}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认模型', 'Default Model')}
                right={
                  <input
                    value={state.aiModel}
                    onChange={(e) => onChange({ aiModel: e.target.value })}
                    placeholder="gpt-4o"
                    style={{ ...inputStyle, width: 220, fontFamily: 'var(--font-mono)' }}
                  />
                }
              />
              <SettingsDivider />
              <SettingsRow
                title="API Key"
                subtitle={hasSavedKey ? t(lang, '已加密存入 Windows 凭据管理器', 'Stored securely in Credential Manager') : t(lang, '绝不写入明文配置文件', 'Never written to plain JSON or SQLite')}
                right={
                  <div style={{ display: 'flex', gap: 6 }}>
                    <input
                      type="password"
                      value={apiKeyDraft}
                      onChange={(e) => setApiKeyDraft(e.target.value)}
                      placeholder="••••••••"
                      style={{ ...inputStyle, width: 130 }}
                    />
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
                      }}
                    >
                      {t(lang, '保存', 'Save')}
                    </PrimaryButton>
                    {hasSavedKey && (
                      <SecondaryButton
                        onClick={async () => {
                          await safeInvoke('delete_secret', {
                            namespace: 'ai',
                            id: state.aiProvider,
                          });
                          setHasSavedKey(false);
                        }}
                      >
                        {t(lang, '清除', 'Clear')}
                      </SecondaryButton>
                    )}
                  </div>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '流式输出', 'Streaming Responses')}
                right={<ThemedSwitch checked={state.aiStreaming} onChange={(v) => onChange({ aiStreaming: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '抓窗口仅限当前活动窗口', 'Frontmost Window Only')}
                right={<ThemedSwitch checked={state.activeWindowFrontmostOnly} onChange={(v) => onChange({ activeWindowFrontmostOnly: v })} />}
              />
            </SettingsCard>
          </div>
        );

      case 'mcp':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<Network size={15} />}
              title={t(lang, 'MCP 扩展', 'MCP Tools')}
              subtitle={t(lang, '支持 STDIO、Streamable HTTP 与 SSE 三种协议及写入安全确认。', 'STDIO, Streamable HTTP, and SSE transports with write-safety gating.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '写入类工具执行前确认', 'Confirm Before Write Tools')}
                subtitle={t(lang, '只读工具自动执行，副作用工具弹出审批卡片', 'Auto-run read-only tools; gate mutating tools')}
                right={<ThemedSwitch checked={state.confirmBeforeWriteMcp} onChange={(v) => onChange({ confirmBeforeWriteMcp: v })} />}
              />
            </SettingsCard>
            <SettingsCard>
              <div style={{ padding: '8px 0', display: 'flex', flexDirection: 'column', gap: 8 }}>
                <div style={{ fontSize: 12.5, fontWeight: 600 }}>
                  {t(lang, '导入标准 mcp.json（自动剥离敏感密钥）', 'Import Standard mcp.json (auto-strips secrets)')}
                </div>
                <textarea
                  value={mcpJsonDraft}
                  onChange={(e) => setMcpJsonDraft(e.target.value)}
                  rows={4}
                  placeholder='{"mcpServers": {"demo": {"command": "npx", "args": []}}}'
                  style={{ ...inputStyle, width: '100%', padding: 8, fontFamily: 'var(--font-mono)', fontSize: 11.5 }}
                />
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
                  <span style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)' }}>{mcpStatus}</span>
                  <PrimaryButton
                    onClick={async () => {
                      try {
                        const previews = await safeInvoke<
                          { name: string; secretEnvKeys: string[]; secretHeaderKeys: string[] }[]
                        >('preview_mcp_import', { rawJson: mcpJsonDraft });
                        if (previews) {
                          const secCount = previews.reduce(
                            (acc, p) => acc + p.secretEnvKeys.length + p.secretHeaderKeys.length,
                            0,
                          );
                          setMcpStatus(
                            t(
                              lang,
                              `已解析 ${previews.length} 个服务，已剥离 ${secCount} 个敏感键转存凭据管理器`,
                              `Parsed ${previews.length} server(s); stripped ${secCount} secret key(s) for Credential Manager`,
                            ),
                          );
                          return;
                        }
                        const parsed = JSON.parse(mcpJsonDraft);
                        const count = Object.keys(parsed.mcpServers ?? parsed.servers ?? {}).length;
                        setMcpStatus(t(lang, `已解析 ${count} 个 MCP 服务，敏感项将转存凭据管理器`, `Parsed ${count} server(s); secrets routed to Credential Manager`));
                      } catch {
                        setMcpStatus(t(lang, 'JSON 格式无效', 'Invalid JSON format'));
                      }
                    }}
                  >
                    {t(lang, '预览并导入', 'Preview & Import')}
                  </PrimaryButton>
                </div>
              </div>
            </SettingsCard>
          </div>
        );

      case 'ocr':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<ScanText size={15} />}
              title={t(lang, 'OCR 与翻译', 'OCR & Translation')}
              subtitle={t(lang, '离线 Windows.Media.Ocr 与可选 ONNX 增强模型及双栏翻译配置。', 'Offline Windows.Media.Ocr, optional ONNX pack, and translation defaults.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '离线 OCR 引擎', 'Offline OCR Engine')}
                subtitle={t(lang, '默认使用零体积系统引擎 Windows.Media.Ocr', 'Defaults to built-in zero-bloat Windows.Media.Ocr')}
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
                    : t(lang, '未下载 · 基础安装包零体积增量', 'Not installed · zero base installer bloat')
                }
                right={
                  <div style={{ display: 'flex', gap: 6 }}>
                    <SecondaryButton onClick={() => onChange({ onnxInstalled: !state.onnxInstalled })}>
                      {state.onnxInstalled ? t(lang, '删除模型', 'Delete') : t(lang, '按需下载', 'Download')}
                    </SecondaryButton>
                  </div>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '识别后自动复制', 'Auto-Copy After OCR')}
                subtitle={t(lang, '同步写入系统剪贴板与历史记录', 'Copies text and saves to clipboard history')}
                right={<ThemedSwitch checked={state.autoCopyAfterOcr} onChange={(v) => onChange({ autoCopyAfterOcr: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认合并段落断行', 'Merge Paragraph Line Breaks')}
                subtitle={t(lang, '清理 PDF 与论文截图中的多余换行', 'Removes hard line wraps from PDFs and documents')}
                right={<ThemedSwitch checked={state.mergeOcrLineBreaks} onChange={(v) => onChange({ mergeOcrLineBreaks: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认翻译风格', 'Default Translation Style')}
                right={
                  <select
                    value={state.translateStyle}
                    onChange={(e) => onChange({ translateStyle: e.target.value })}
                    style={inputStyle}
                  >
                    <option value="技术文档 · 精准直白">{t(lang, '技术文档 · 精准直白', 'Technical')}</option>
                    <option value="自然流畅 · 地道表达">{t(lang, '自然流畅 · 地道表达', 'Natural')}</option>
                    <option value="学术论文 · 严谨正式">{t(lang, '学术论文 · 严谨正式', 'Academic')}</option>
                  </select>
                }
              />
            </SettingsCard>
          </div>
        );

      case 'search':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<Search size={15} />}
              title={t(lang, '搜索与联网', 'Web Search')}
              subtitle={t(lang, '内置 9 引擎免 API Key 统一联网搜索与中文垂直分流。', 'Built-in zero-key 9-engine web search with Chinese vertical routing.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '中文垂直意图路由', 'Chinese Vertical Routing')}
                subtitle={t(lang, '自动优先 360 / 搜狗微信 / 知乎 / 今日头条', 'Auto-prioritize 360, WeChat, Zhihu, and Toutiao')}
                right={<ThemedSwitch checked={state.chineseVerticalRouting} onChange={(v) => onChange({ chineseVerticalRouting: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '回答附带 [1][2] 引用标注', 'Include Citations')}
                right={<ThemedSwitch checked={state.includeCitations} onChange={(v) => onChange({ includeCitations: v })} />}
              />
            </SettingsCard>
            <SettingsSectionLabel text={t(lang, '内置 9 引擎优先级列表（免 Key）', 'Built-in 9 Zero-Key Engines')} />
            <SettingsCard>
              {BUILTIN_WEB_ENGINES.map((eng, idx) => (
                <React.Fragment key={eng.id}>
                  {idx > 0 && <SettingsDivider />}
                  <SettingsRow
                    title={eng.name}
                    subtitle={eng.url}
                    right={
                      <span
                        style={{
                          fontSize: 10.5,
                          padding: '2px 7px',
                          borderRadius: 999,
                          background: 'var(--sm-control-fill)',
                          color: 'var(--sm-text-secondary)',
                        }}
                      >
                        {eng.kind === 'general' ? t(lang, '通用', 'General') : t(lang, '垂直', 'Vertical')}
                      </span>
                    }
                  />
                </React.Fragment>
              ))}
            </SettingsCard>
          </div>
        );

      case 'voice':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<Mic size={15} />}
              title={t(lang, '语音输入', 'Voice Input')}
              subtitle={t(lang, 'WASAPI 16kHz 采集与 Whisper / Windows 语音双引擎。', 'WASAPI 16kHz capture with Whisper and system speech engines.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '语音识别引擎', 'Voice Engine')}
                right={
                  <select
                    value={state.voiceEngine}
                    onChange={(e) => onChange({ voiceEngine: e.target.value as SettingsState['voiceEngine'] })}
                    style={inputStyle}
                  >
                    <option value="windows_speech">Windows Local Speech</option>
                    <option value="openai_whisper">OpenAI Whisper API (16kHz WAV)</option>
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '识别语种预设', 'Locale Preset')}
                right={
                  <select
                    value={state.voiceLocale}
                    onChange={(e) => onChange({ voiceLocale: e.target.value })}
                    style={inputStyle}
                  >
                    {['zh-CN', 'en-US', 'ja-JP', 'ko-KR', 'zh-HK', 'zh-TW', 'fr-FR'].map((loc) => (
                      <option key={loc} value={loc}>{loc}</option>
                    ))}
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '静音自动停止阈值', 'Silence Auto-Stop')}
                right={<span style={{ fontSize: 12, fontFamily: 'var(--font-mono)' }}>{state.voiceSilenceSecs.toFixed(1)}s</span>}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '识别完成后自动发送', 'Auto-Send After Recognition')}
                right={<ThemedSwitch checked={state.voiceAutoSend} onChange={(v) => onChange({ voiceAutoSend: v })} />}
              />
            </SettingsCard>
          </div>
        );

      case 'capture':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<CircleDot size={15} />}
              title={t(lang, '截图与录制', 'Capture & Recording')}
              subtitle={t(lang, '导出路径、贴图行为与录屏默认参数。', 'Export folders, pin behavior, and recording defaults.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '默认保存模式', 'Default Save Mode')}
                subtitle={t(lang, '一键保存至默认目录或每次弹出另存为对话框', 'Save to default directory or ask every time')}
                right={
                  <select
                    value={state.exportSaveMode}
                    onChange={(e) => onChange({ exportSaveMode: e.target.value as SettingsState['exportSaveMode'] })}
                    style={inputStyle}
                  >
                    <option value="default_directory">{t(lang, '一键默认目录', 'Default Folder')}</option>
                    <option value="ask_every_time">{t(lang, '每次另存为…', 'Ask Every Time')}</option>
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '默认开启系统内录（WASAPI Loopback）', 'Capture System Audio')}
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
                    <option value={30}>30 FPS</option>
                    <option value={60}>60 FPS</option>
                  </select>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '贴图支持 Space 原地二次标注', 'Pin Space Inline Edit')}
                right={<ThemedSwitch checked={state.pinSpaceInlineEdit} onChange={(v) => onChange({ pinSpaceInlineEdit: v })} />}
              />
            </SettingsCard>
          </div>
        );

      case 'clipboard':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<Clipboard size={15} />}
              title={t(lang, '超级剪贴板', 'Super Clipboard')}
              subtitle={t(lang, 'SQLite WAL + FTS5 全文与图内 OCR 检索及隐私黑名单。', 'SQLite WAL + FTS5 search, image OCR, and privacy exclusions.')}
            />
            <SettingsCard>
              <SettingsRow
                title={t(lang, '单击直接粘贴到原光标处', 'Single-Click Direct Paste')}
                subtitle={t(lang, '基于 WS_EX_NOACTIVATE 不抢占目标窗口焦点', 'Non-activating float preserving previous focus')}
                right={<ThemedSwitch checked={state.clipboardSingleClickPaste} onChange={(v) => onChange({ clipboardSingleClickPaste: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '后台串行图内离线 OCR', 'Background Image OCR')}
                subtitle={t(lang, '截图入库后静默识别文字供 FTS5 搜图', 'Indexes screenshot text offline for FTS5 search')}
                right={<ThemedSwitch checked={state.clipboardBgImageOcr} onChange={(v) => onChange({ clipboardBgImageOcr: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '隐私排除应用 (.exe)', 'Ignored Processes (.exe)')}
                subtitle={state.ignoredApps.join(', ')}
                right={
                  <div style={{ display: 'flex', gap: 5 }}>
                    <input
                      value={newBlacklistApp}
                      onChange={(e) => setNewBlacklistApp(e.target.value)}
                      placeholder="app.exe"
                      style={{ ...inputStyle, width: 110 }}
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
                }
              />
            </SettingsCard>
          </div>
        );

      case 'hotkeys':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<Keyboard size={15} />}
              title={t(lang, '快捷键', 'Shortcuts')}
              subtitle={t(lang, '全局热键冲突实时检测与自定义配置。', 'Global hotkey conflict detection and customization.')}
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
            <SettingsCard>
              {coreHotkeys.map((spec, idx) => {
                const conflict = hotkeyConflicts[spec.id];
                return (
                  <React.Fragment key={spec.id}>
                    {idx > 0 && <SettingsDivider />}
                    <SettingsRow
                      title={t(lang, spec.labelZh, spec.labelEn)}
                      subtitle={conflict ? t(lang, `冲突：${conflict}`, `Conflict: ${conflict}`) : undefined}
                      right={
                        <span
                          style={{
                            fontFamily: 'var(--font-mono)',
                            fontSize: 11.8,
                            fontWeight: 500,
                            padding: '3.5px 10px',
                            borderRadius: 6,
                            border: conflict ? '1px solid var(--sm-status-danger)' : '1px solid var(--sm-border-card)',
                            color: conflict ? 'var(--sm-status-danger)' : 'var(--sm-text-primary)',
                            background: 'var(--sm-control-fill)',
                          }}
                        >
                          {spec.defaultCombo}
                        </span>
                      }
                    />
                  </React.Fragment>
                );
              })}
            </SettingsCard>
            <SettingsSectionLabel text={t(lang, '高频快捷辅助', 'Quick Utilities')} />
            <SettingsCard>
              {auxHotkeys.map((spec, idx) => {
                const conflict = hotkeyConflicts[spec.id];
                return (
                  <React.Fragment key={spec.id}>
                    {idx > 0 && <SettingsDivider />}
                    <SettingsRow
                      title={t(lang, spec.labelZh, spec.labelEn)}
                      subtitle={conflict ? t(lang, `冲突：${conflict}`, `Conflict: ${conflict}`) : undefined}
                      right={
                        <span
                          style={{
                            fontFamily: 'var(--font-mono)',
                            fontSize: 11.8,
                            fontWeight: 500,
                            padding: '3.5px 10px',
                            borderRadius: 6,
                            border: conflict ? '1px solid var(--sm-status-danger)' : '1px solid var(--sm-border-card)',
                            color: conflict ? 'var(--sm-status-danger)' : 'var(--sm-text-primary)',
                            background: 'var(--sm-control-fill)',
                          }}
                        >
                          {spec.defaultCombo}
                        </span>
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
              icon={<Info size={15} />}
              title={t(lang, '关于 ScreenMind', 'About ScreenMind')}
              subtitle="v0.1.0 · Tauri 2 + Rust + React 19"
            />
            <SettingsCard>
              <div style={{ padding: 20, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 8, textAlign: 'center' }}>
                <BrandLogo theme={state.theme} style={state.logo} size={56} />
                <div style={{ fontSize: 16, fontWeight: 700 }}>ScreenMind for Windows</div>
                <div style={{ fontSize: 12.2, color: 'var(--sm-text-secondary)' }}>
                  {t(lang, '所见即所捕获，所捕获即所问答', 'Capture what you see, ask what you capture')}
                </div>
                <a
                  href="https://github.com/obolicaca/ScreenMind"
                  target="_blank"
                  rel="noopener noreferrer"
                  style={{ fontSize: 12, color: 'var(--sm-accent-ink)', marginTop: 4 }}
                >
                  github.com/obolicaca/ScreenMind
                </a>
              </div>
            </SettingsCard>
          </div>
        );

      case 'permissions':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 13 }}>
            <SettingsPaneHeader
              icon={<ShieldCheck size={15} />}
              title={t(lang, '系统权限与能力', 'Capabilities & Permissions')}
              subtitle={t(lang, '实时检测当前 Windows 运行环境与系统组件状态。', 'Live runtime checks for Windows capabilities and components.')}
            />
            <SettingsCard>
              {[
                {
                  title: 'Edge WebView2 Runtime',
                  sub: caps ? `Windows Build ${caps.osBuild}` : t(lang, '用于毛玻璃界面与免 Key 联网搜索', 'Powers UI and zero-key web search'),
                },
                {
                  title: 'Windows.Media.Ocr',
                  sub: ocrLangs.length > 0 ? ocrLangs.join(', ') : t(lang, '系统原生离线识字引擎（默认启用）', 'Built-in offline OCR engine (default)'),
                },
                { title: t(lang, 'Windows 凭据管理器 / DPAPI', 'Credential Manager / DPAPI'), sub: t(lang, 'API Key 与 MCP 令牌加密托管', 'Encrypted secret storage') },
                {
                  title: 'WDA_EXCLUDEFROMCAPTURE',
                  sub: caps
                    ? caps.supportsCaptureExclusion
                      ? t(lang, '原生支持录屏不入画', 'Native capture exclusion supported')
                      : t(lang, 'Win10 1903 自动避让降级', 'Win10 1903 graceful fallback')
                    : t(lang, 'Win10 2004+/Win11 原生录屏不入画，1903 自动避让', 'Native on Win10 2004+/Win11; graceful fallback on 1903'),
                },
                { title: t(lang, 'UIPI 提权说明', 'UIPI Elevation Note'), sub: t(lang, '面对管理员窗口无法自动模拟粘贴，将优雅降级为复制 + 提示', 'Falls back gracefully to copy + toast on elevated targets') },
              ].map((item, idx) => (
                <React.Fragment key={item.title}>
                  {idx > 0 && <SettingsDivider />}
                  <SettingsRow
                    title={item.title}
                    subtitle={item.sub}
                    right={<span style={{ fontSize: 11.5, color: 'var(--sm-status-success)', fontWeight: 600 }}>{t(lang, '已就绪', 'Ready')}</span>}
                  />
                </React.Fragment>
              ))}
            </SettingsCard>
          </div>
        );

      default:
        return null;
    }
  };

  return (
    <div
      style={{
        display: 'flex',
        width: '100%',
        height: '100%',
        background: 'var(--sm-bg-pane-alt)',
        backdropFilter: 'var(--sm-backdrop)',
        textShadow: 'var(--sm-text-shadow)',
      }}
    >
      {/* 192px Grouped Sidebar matching macOS `SettingsWindowView.swift` */}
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
          const Icon = TAB_ICONS[tab.id] || Info;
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
                  <Icon size={13} strokeWidth={1.85} />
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
