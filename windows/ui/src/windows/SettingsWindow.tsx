import React, { useEffect, useState } from 'react';
import { BrandLogo } from '../shared/BrandLogo';
import {
  PrimaryButton,
  SecondaryButton,
  SettingsCard,
  SettingsDivider,
  SettingsRow,
  ThemedSwitch,
} from '../shared/components';
import { BUILTIN_WEB_ENGINES, HOTKEY_SPECS, SETTINGS_TABS, t } from '../shared/i18n';
import { safeInvoke, type WindowsCapabilities } from '../shared/tauriBridge';
import { ALL_LOGOS, ALL_THEMES, type AppLanguageId, type AppLogoStyleId, type AppThemeId } from '../shared/types';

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

  const conflictEntries = Object.entries(hotkeyConflicts);

  const renderContent = () => {
    switch (activeTab) {
      case 'appearance':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 14 }}>
            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, 1fr)', gap: 9 }}>
              {ALL_THEMES.map((th) => {
                const selected = th.id === state.theme;
                return (
                  <button
                    key={th.id}
                    type="button"
                    onClick={() => onChange({ theme: th.id })}
                    style={{
                      padding: 10,
                      borderRadius: 'var(--radius-card)',
                      border: selected ? '1.5px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                      background: selected ? 'var(--sm-accent-soft)' : 'var(--sm-card-surface)',
                      textAlign: 'left',
                      cursor: 'pointer',
                      color: 'var(--sm-text-primary)',
                    }}
                  >
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', marginBottom: 6 }}>
                      <BrandLogo theme={th.id} style={state.logo} size={24} />
                      <span style={{ fontSize: 10, color: 'var(--sm-text-tertiary)' }}>
                        {t(lang, th.tagZh, th.tagEn)}
                      </span>
                    </div>
                    <div style={{ fontSize: 12.2, fontWeight: 600 }}>{t(lang, th.nameZh, th.nameEn)}</div>
                    <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)', marginTop: 2 }}>
                      {t(lang, th.subtitleZh, th.subtitleEn)}
                    </div>
                  </button>
                );
              })}
            </div>
            <SettingsCard>
              <SettingsRow
                title={t(lang, '品牌 Logo 样式', 'Brand Logo Style')}
                subtitle={t(lang, '托盘与任务栏图标同步联动', 'Syncs with tray and taskbar icons')}
                right={
                  <div style={{ display: 'flex', gap: 6 }}>
                    {ALL_LOGOS.map((l) => (
                      <SecondaryButton key={l.id} active={state.logo === l.id} onClick={() => onChange({ logo: l.id })}>
                        {t(lang, l.nameZh, l.nameEn)}
                      </SecondaryButton>
                    ))}
                  </div>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '界面语言', 'Language')}
                right={
                  <SecondaryButton onClick={() => onChange({ lang: lang === 'zh-Hans' ? 'en' : 'zh-Hans' })}>
                    {lang === 'zh-Hans' ? '简体中文 / EN' : 'English / 中文'}
                  </SecondaryButton>
                }
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '图标跟随主题变化', 'Sync Icon with Theme')}
                right={<ThemedSwitch checked={state.syncIconWithTheme} onChange={(v) => onChange({ syncIconWithTheme: v })} label="sync-icon" />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '开机自启并常驻托盘', 'Launch at Login')}
                subtitle={t(lang, '写入当前用户启动项，后台轻量常驻', 'Registers HKCU startup entry')}
                right={<ThemedSwitch checked={state.launchAtLogin} onChange={(v) => onChange({ launchAtLogin: v })} label="launch-login" />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '记住窗口位置与尺寸', 'Remember Window Geometry')}
                right={<ThemedSwitch checked={state.rememberWindowGeometry} onChange={(v) => onChange({ rememberWindowGeometry: v })} label="remember-geo" />}
              />
            </SettingsCard>
          </div>
        );

      case 'models':
        return (
          <SettingsCard>
            <SettingsRow
              title={t(lang, '默认提供商', 'Default Provider')}
              right={
                <select
                  value={state.aiProvider}
                  onChange={(e) => onChange({ aiProvider: e.target.value })}
                  style={{ padding: '4px 8px', borderRadius: 6, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', border: '1px solid var(--sm-border-card)', fontSize: 12 }}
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
                  style={{ width: 220, padding: '4px 8px', borderRadius: 6, background: 'var(--sm-surface-read)', color: 'var(--sm-text-primary)', border: '1px solid var(--sm-border-card)', fontSize: 12 }}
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
                  style={{ width: 220, padding: '4px 8px', borderRadius: 6, background: 'var(--sm-surface-read)', color: 'var(--sm-text-primary)', border: '1px solid var(--sm-border-card)', fontSize: 12 }}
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
                    style={{ width: 130, padding: '4px 8px', borderRadius: 6, background: 'var(--sm-surface-read)', color: 'var(--sm-text-primary)', border: '1px solid var(--sm-border-card)', fontSize: 12 }}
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
        );

      case 'mcp':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <SettingsCard>
              <SettingsRow
                title={t(lang, '写入类工具执行前确认', 'Confirm Before Write Tools')}
                subtitle={t(lang, '只读工具自动执行，副作用工具弹出审批卡片', 'Auto-run read-only tools; gate mutating tools')}
                right={<ThemedSwitch checked={state.confirmBeforeWriteMcp} onChange={(v) => onChange({ confirmBeforeWriteMcp: v })} />}
              />
            </SettingsCard>
            <SettingsCard>
              <div style={{ padding: 12, display: 'flex', flexDirection: 'column', gap: 8 }}>
                <div style={{ fontSize: 12.5, fontWeight: 600 }}>
                  {t(lang, '导入标准 mcp.json（自动剥离敏感密钥）', 'Import Standard mcp.json (auto-strips secrets)')}
                </div>
                <textarea
                  value={mcpJsonDraft}
                  onChange={(e) => setMcpJsonDraft(e.target.value)}
                  rows={4}
                  placeholder='{"mcpServers": {"demo": {"command": "npx", "args": []}}}'
                  style={{ width: '100%', padding: 8, borderRadius: 8, border: '1px solid var(--sm-border-card)', background: 'var(--sm-surface-read)', color: 'var(--sm-text-primary)', fontFamily: 'var(--font-mono)', fontSize: 11.5 }}
                />
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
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
          <SettingsCard>
            <SettingsRow
              title={t(lang, '离线 OCR 引擎', 'Offline OCR Engine')}
              subtitle={t(lang, '默认使用系统自带 Windows.Media.Ocr，零额外安装包体积', 'Uses built-in Windows.Media.Ocr by default with zero extra bloat')}
              right={
                <div style={{ display: 'flex', gap: 6 }}>
                  <SecondaryButton active={state.ocrEngine === 'windows_media_ocr'} onClick={() => onChange({ ocrEngine: 'windows_media_ocr' })}>
                    Windows OCR
                  </SecondaryButton>
                  <SecondaryButton active={state.ocrEngine === 'onnx_offline'} onClick={() => onChange({ ocrEngine: 'onnx_offline' })}>
                    ONNX
                  </SecondaryButton>
                </div>
              }
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '离线增强 ONNX 模型（可选）', 'Optional Enhanced ONNX Model')}
              subtitle={
                state.onnxInstalled
                  ? t(lang, '已缓存至 %LOCALAPPDATA%\\ScreenMind\\models\\ocr', 'Cached locally and verified')
                  : t(lang, '按需下载 PaddleOCR 精简中英日韩模型（约 18MB），可随时删除', 'Optional compact multilingual model (~18MB), removable anytime')
              }
              right={
                state.onnxInstalled ? (
                  <SecondaryButton onClick={() => onChange({ onnxInstalled: false, ocrEngine: 'windows_media_ocr' })}>
                    {t(lang, '删除模型', 'Delete')}
                  </SecondaryButton>
                ) : (
                  <PrimaryButton onClick={() => onChange({ onnxInstalled: true, ocrEngine: 'onnx_offline' })}>
                    {t(lang, '下载离线模型', 'Download Model')}
                  </PrimaryButton>
                )
              }
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '识别后自动复制', 'Auto-copy After OCR')}
              right={<ThemedSwitch checked={state.autoCopyAfterOcr} onChange={(v) => onChange({ autoCopyAfterOcr: v })} />}
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '默认智能合并断行', 'Merge Line Breaks by Default')}
              right={<ThemedSwitch checked={state.mergeOcrLineBreaks} onChange={(v) => onChange({ mergeOcrLineBreaks: v })} />}
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '默认翻译风格', 'Default Translation Style')}
              right={
                <span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>{state.translateStyle}</span>
              }
            />
          </SettingsCard>
        );

      case 'search':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <SettingsCard>
              <SettingsRow
                title={t(lang, '中文垂直意图路由', 'Chinese Vertical Routing')}
                subtitle={t(lang, '自动优先匹配知乎、搜狗微信、今日头条与 360 搜索', 'Promotes Zhihu, WeChat, Toutiao & 360 on CJK queries')}
                right={<ThemedSwitch checked={state.chineseVerticalRouting} onChange={(v) => onChange({ chineseVerticalRouting: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '回答附带 [1][2] 引用角标', 'Include Search Citations')}
                right={<ThemedSwitch checked={state.includeCitations} onChange={(v) => onChange({ includeCitations: v })} />}
              />
            </SettingsCard>
            <SettingsCard>
              {BUILTIN_WEB_ENGINES.map((eng, idx) => (
                <React.Fragment key={eng.id}>
                  {idx > 0 && <SettingsDivider />}
                  <SettingsRow
                    title={`${eng.name} (${eng.kind === 'vertical' ? t(lang, '垂直', 'Vertical') : t(lang, '通用', 'General')})`}
                    subtitle={eng.url}
                    right={<span style={{ fontSize: 10.5, color: 'var(--sm-accent-ink)' }}>{t(lang, '免 Key', 'No Key')}</span>}
                  />
                </React.Fragment>
              ))}
            </SettingsCard>
          </div>
        );

      case 'voice':
        return (
          <SettingsCard>
            <SettingsRow
              title={t(lang, '语音识别引擎', 'Voice Input Engine')}
              right={
                <div style={{ display: 'flex', gap: 6 }}>
                  <SecondaryButton active={state.voiceEngine === 'windows_speech'} onClick={() => onChange({ voiceEngine: 'windows_speech' })}>
                    Windows Speech
                  </SecondaryButton>
                  <SecondaryButton active={state.voiceEngine === 'openai_whisper'} onClick={() => onChange({ voiceEngine: 'openai_whisper' })}>
                    Whisper
                  </SecondaryButton>
                </div>
              }
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '识别语言', 'Recognition Locale')}
              right={<span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>{state.voiceLocale}</span>}
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, `静音自动停止（${state.voiceSilenceSecs.toFixed(1)}s）`, `Silence Auto-Stop (${state.voiceSilenceSecs.toFixed(1)}s)`)}
              right={
                <input
                  type="range"
                  min={1}
                  max={5}
                  step={0.5}
                  value={state.voiceSilenceSecs}
                  onChange={(e) => onChange({ voiceSilenceSecs: Number(e.target.value) })}
                />
              }
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '识别完成后自动发送', 'Auto-send After Dictation')}
              right={<ThemedSwitch checked={state.voiceAutoSend} onChange={(v) => onChange({ voiceAutoSend: v })} />}
            />
          </SettingsCard>
        );

      case 'capture':
        return (
          <SettingsCard>
            <SettingsRow
              title={t(lang, '完成截图后自动贴图并复制', 'Pin & Copy on Complete')}
              right={<ThemedSwitch checked={state.completePinAndCopy} onChange={(v) => onChange({ completePinAndCopy: v })} />}
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '默认遮罩打码样式', 'Default Mask Style')}
              right={
                <div style={{ display: 'flex', gap: 6 }}>
                  <SecondaryButton active={state.maskStyle === 'frosted_gaussian'} onClick={() => onChange({ maskStyle: 'frosted_gaussian' })}>
                    {t(lang, '高斯模糊', 'Gaussian')}
                  </SecondaryButton>
                  <SecondaryButton active={state.maskStyle === 'pixel_mosaic'} onClick={() => onChange({ maskStyle: 'pixel_mosaic' })}>
                    {t(lang, '像素马赛克', 'Mosaic')}
                  </SecondaryButton>
                </div>
              }
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '贴图按 Space 原地二次标注', 'Press Space to Re-edit Pin')}
              right={<ThemedSwitch checked={state.pinSpaceInlineEdit} onChange={(v) => onChange({ pinSpaceInlineEdit: v })} />}
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '录屏默认帧率', 'Default Recording FPS')}
              right={
                <div style={{ display: 'flex', gap: 6 }}>
                  {([30, 60] as const).map((f) => (
                    <SecondaryButton key={f} active={state.recordingFps === f} onClick={() => onChange({ recordingFps: f })}>
                      {f} FPS
                    </SecondaryButton>
                  ))}
                </div>
              }
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '默认内录系统声音 (WASAPI)', 'Capture System Audio (WASAPI)')}
              right={<ThemedSwitch checked={state.captureSystemAudio} onChange={(v) => onChange({ captureSystemAudio: v })} />}
            />
            <SettingsDivider />
            <SettingsRow
              title={t(lang, '导出保存策略', 'Export Save Mode')}
              subtitle={t(lang, '截图/录屏/OCR 默认分别存于 Pictures/Videos/Documents\\ScreenMind', 'Defaults to Pictures/Videos/Documents\\ScreenMind')}
              right={
                <SecondaryButton onClick={() => onChange({ exportSaveMode: state.exportSaveMode === 'default_directory' ? 'ask_every_time' : 'default_directory' })}>
                  {state.exportSaveMode === 'default_directory' ? t(lang, '默认目录', 'Default Dir') : t(lang, '每次询问', 'Ask Always')}
                </SecondaryButton>
              }
            />
          </SettingsCard>
        );

      case 'clipboard':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 12 }}>
            <SettingsCard>
              <SettingsRow
                title={t(lang, '单击条目直接粘贴回原光标', 'Click to Paste Without Focus Steal')}
                right={<ThemedSwitch checked={state.clipboardSingleClickPaste} onChange={(v) => onChange({ clipboardSingleClickPaste: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '后台离线图片 OCR 索引', 'Background Image OCR Indexing')}
                right={<ThemedSwitch checked={state.clipboardBgImageOcr} onChange={(v) => onChange({ clipboardBgImageOcr: v })} />}
              />
              <SettingsDivider />
              <SettingsRow
                title={t(lang, '保留周期 / 上限', 'Retention / Max Items')}
                right={<span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>{state.clipboardRetentionDays}d · {state.clipboardMaxItems}</span>}
              />
            </SettingsCard>
            <SettingsCard>
              <div style={{ padding: 12, display: 'flex', flexDirection: 'column', gap: 8 }}>
                <div style={{ fontSize: 12.4, fontWeight: 600 }}>{t(lang, '隐私过滤进程黑名单', 'Privacy Process Blacklist')}</div>
                <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                  {state.ignoredApps.map((app) => (
                    <button
                      key={app}
                      type="button"
                      onClick={() => onChange({ ignoredApps: state.ignoredApps.filter((x) => x !== app) })}
                      style={{ padding: '2px 8px', borderRadius: 999, border: '1px solid var(--sm-border-card)', background: 'var(--sm-control-fill)', color: 'var(--sm-text-secondary)', fontSize: 11, cursor: 'pointer' }}
                    >
                      {app} ×
                    </button>
                  ))}
                </div>
                <div style={{ display: 'flex', gap: 6 }}>
                  <input
                    value={newBlacklistApp}
                    onChange={(e) => setNewBlacklistApp(e.target.value)}
                    placeholder="KeePass.exe"
                    style={{ flex: 1, padding: '4px 8px', borderRadius: 6, border: '1px solid var(--sm-border-card)', background: 'var(--sm-surface-read)', color: 'var(--sm-text-primary)', fontSize: 12 }}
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
            </SettingsCard>
          </div>
        );

      case 'hotkeys':
        return (
          <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
            {conflictEntries.length > 0 && (
              <div
                style={{
                  padding: '9px 12px',
                  borderRadius: 9,
                  border: '1px solid var(--sm-status-danger)',
                  background: 'var(--sm-card-surface)',
                  color: 'var(--sm-status-danger)',
                  fontSize: 12,
                }}
              >
                {t(
                  lang,
                  `检测到 ${conflictEntries.length} 项全局快捷键冲突，请重新录制冲突组合键。`,
                  `${conflictEntries.length} global shortcut conflict(s) detected. Please rebind.`,
                )}
              </div>
            )}
            <SettingsCard>
              {HOTKEY_SPECS.map((spec, idx) => {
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
                            fontSize: 11.5,
                            padding: '3px 9px',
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
          <SettingsCard>
            <div style={{ padding: 20, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 8, textAlign: 'center' }}>
              <BrandLogo theme={state.theme} style={state.logo} size={52} />
              <div style={{ fontSize: 16, fontWeight: 700 }}>ScreenMind for Windows</div>
              <div style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>v0.1.0 · Tauri 2 + Rust + React 19</div>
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
        );

      case 'permissions':
        return (
          <SettingsCard>
            {[
              {
                title: 'Edge WebView2 Runtime',
                sub: caps ? `Windows Build ${caps.osBuild}` : t(lang, '用于毛玻璃界面与免 Key 联网搜索', 'Powers UI and zero-key web search'),
              },
              {
                title: 'Windows.Media.Ocr',
                sub: ocrLangs.length > 0 ? `${ocrLangs.join(', ')}` : t(lang, '系统原生离线识字引擎（默认启用）', 'Built-in offline OCR engine (default)'),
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
        );

      default:
        return null;
    }
  };

  return (
    <div style={{ display: 'flex', width: '100%', height: '100%', minHeight: 500 }}>
      <aside
        style={{
          width: 192,
          padding: 12,
          borderRight: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-bg-pane-alt)',
          display: 'flex',
          flexDirection: 'column',
          gap: 3,
          overflowY: 'auto',
        }}
      >
        {SETTINGS_TABS.map((tab) => {
          const active = tab.id === activeTab;
          return (
            <React.Fragment key={tab.id}>
              {tab.groupZh && (
                <div style={{ fontSize: 10.5, fontWeight: 600, color: 'var(--sm-text-tertiary)', padding: '8px 8px 3px' }}>
                  {t(lang, tab.groupZh, tab.groupEn ?? tab.groupZh)}
                </div>
              )}
              <button
                type="button"
                onClick={() => setActiveTab(tab.id)}
                style={{
                  textAlign: 'left',
                  padding: '6px 10px',
                  borderRadius: 7,
                  border: 0,
                  background: active ? 'var(--sm-accent-soft)' : 'transparent',
                  color: active ? 'var(--sm-accent-ink)' : 'var(--sm-text-primary)',
                  fontSize: 12.4,
                  fontWeight: active ? 600 : 400,
                  cursor: 'pointer',
                }}
              >
                {t(lang, tab.labelZh, tab.labelEn)}
              </button>
            </React.Fragment>
          );
        })}
      </aside>
      <main style={{ flex: 1, padding: 18, overflowY: 'auto' }}>
        <div style={{ maxWidth: 540, margin: '0 auto' }}>{renderContent()}</div>
      </main>
    </div>
  );
};
