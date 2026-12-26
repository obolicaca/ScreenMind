import React, { useEffect, useState } from 'react';
import { BrandLogo } from './shared/BrandLogo';
import { t } from './shared/i18n';
import type { AppLanguageId } from './shared/types';
import { ActiveWindowAI } from './windows/ActiveWindowAI';
import { CaptureWorkbenchWindow } from './windows/CaptureWorkbenchWindow';
import { OCRAISplitWindow } from './windows/OCRAISplitWindow';
import { RecorderStudioWindow } from './windows/RecorderStudioWindow';
import { SettingsWindow, type SettingsState } from './windows/SettingsWindow';
import { SuperClipboardWindow } from './windows/SuperClipboardWindow';
import { TrayPopover } from './windows/TrayPopover';

type ActiveView = 'settings' | 'tray' | 'capture' | 'ocr' | 'active-ai' | 'clipboard' | 'recorder';

const DEFAULT_SETTINGS: SettingsState = {
  theme: 'apple_monochrome',
  logo: 's_flow_flame',
  lang: 'zh-Hans',
  syncIconWithTheme: true,
  launchAtLogin: true,
  rememberWindowGeometry: true,
  aiProvider: 'openAICompatible',
  aiBaseUrl: '',
  aiModel: '',
  aiStreaming: true,
  activeWindowFrontmostOnly: true,
  ocrEngine: 'windows_media_ocr',
  onnxInstalled: false,
  autoCopyAfterOcr: true,
  mergeOcrLineBreaks: false,
  translateStyle: '技术文档 · 精准直白',
  translateTarget: '简体中文',
  confirmBeforeWriteMcp: true,
  chineseVerticalRouting: true,
  includeCitations: true,
  voiceEngine: 'windows_speech',
  voiceLocale: 'zh-CN',
  voiceSilenceSecs: 2.5,
  voiceAutoSend: false,
  completePinAndCopy: true,
  maskStyle: 'frosted_gaussian',
  pinSpaceInlineEdit: true,
  clipboardInitialLayout: 'slim_list',
  clipboardSingleClickPaste: true,
  clipboardBgImageOcr: true,
  clipboardSortOrder: 'added_time',
  clipboardRetentionDays: 30,
  clipboardMaxItems: 1000,
  ignoredApps: ['1Password.exe', 'Bitwarden.exe', 'KeePassXC.exe'],
  captureSystemAudio: true,
  recordingFps: 60,
  exportSaveMode: 'default_directory',
};

export const App: React.FC = () => {
  const [settings, setSettings] = useState<SettingsState>(DEFAULT_SETTINGS);
  const [view, setView] = useState<ActiveView>('settings');
  const [settingsTab, setSettingsTab] = useState<string>('appearance');

  useEffect(() => {
    document.documentElement.setAttribute('data-theme', settings.theme);
    document.documentElement.setAttribute('lang', settings.lang);
  }, [settings.theme, settings.lang]);

  const lang: AppLanguageId = settings.lang;
  const patchSettings = (patch: Partial<SettingsState>) =>
    setSettings((prev) => ({ ...prev, ...patch }));

  const navItems: { id: ActiveView; zh: string; en: string }[] = [
    { id: 'tray', zh: '托盘', en: 'Tray' },
    { id: 'settings', zh: '设置', en: 'Settings' },
    { id: 'capture', zh: '截图', en: 'Capture' },
    { id: 'ocr', zh: 'OCR/AI', en: 'OCR/AI' },
    { id: 'active-ai', zh: '抓窗口', en: 'Window AI' },
    { id: 'clipboard', zh: '剪贴板', en: 'Clipboard' },
    { id: 'recorder', zh: '录屏', en: 'Recorder' },
  ];

  return (
    <div
      style={{
        width: '100%',
        height: '100%',
        display: 'flex',
        flexDirection: 'column',
        background: 'var(--sm-bg-window)',
        backdropFilter: 'var(--sm-backdrop)',
        border: 'var(--sm-rim-width) solid var(--sm-border-outer)',
        textShadow: 'var(--sm-text-shadow)',
      }}
    >
      <header
        style={{
          height: 40,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 12px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 7 }}>
          <BrandLogo
            theme={settings.syncIconWithTheme ? settings.theme : 'apple_monochrome'}
            style={settings.logo}
            size={20}
          />
          <span style={{ fontSize: 12.8, fontWeight: 700 }}>ScreenMind</span>
        </div>
        <nav style={{ display: 'flex', gap: 4 }}>
          {navItems.map((n) => (
            <button
              key={n.id}
              type="button"
              onClick={() => setView(n.id)}
              style={{
                padding: '3px 8px',
                borderRadius: 6,
                border: 0,
                background: view === n.id ? 'var(--sm-accent-soft)' : 'transparent',
                color: view === n.id ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
                fontSize: 11.5,
                fontWeight: view === n.id ? 600 : 500,
                cursor: 'pointer',
              }}
            >
              {t(lang, n.zh, n.en)}
            </button>
          ))}
        </nav>
      </header>

      <div style={{ flex: 1, minHeight: 0, display: 'flex', alignItems: 'center', justifyContent: 'center', overflow: 'hidden' }}>
        {view === 'settings' && (
          <SettingsWindow
            initialTab={settingsTab}
            state={settings}
            onChange={patchSettings}
          />
        )}
        {view === 'tray' && (
          <TrayPopover
            theme={settings.theme}
            logo={settings.logo}
            lang={lang}
            syncIcon={settings.syncIconWithTheme}
            ready={true}
            pinCount={0}
            hotkeyConflictCount={0}
            onOpenWindow={(w) => {
              if (w === 'ocr' || w === 'active-ai' || w === 'clipboard' || w === 'recorder') {
                setView(w);
              }
            }}
            onOpenSettings={(tab) => {
              if (tab) setSettingsTab(tab);
              setView('settings');
            }}
          />
        )}
        {view === 'capture' && (
          <CaptureWorkbenchWindow lang={lang} onSendToOcr={() => setView('ocr')} />
        )}
        {view === 'ocr' && <OCRAISplitWindow lang={lang} />}
        {view === 'active-ai' && (
          <ActiveWindowAI lang={lang} onExpandToSplit={() => setView('ocr')} />
        )}
        {view === 'clipboard' && <SuperClipboardWindow lang={lang} />}
        {view === 'recorder' && <RecorderStudioWindow lang={lang} />}
      </div>
    </div>
  );
};
