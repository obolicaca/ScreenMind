import React, { useEffect, useState } from 'react';
import { GlobalDarkTooltipLayer, ToastHUD } from './shared/Primitives';
import { safeInvoke, safeListen } from './shared/tauriBridge';
import { ActiveWindowAI } from './windows/ActiveWindowAI';
import { CaptureWorkbenchWindow } from './windows/CaptureWorkbenchWindow';
import { OCRAISplitWindow } from './windows/OCRAISplitWindow';
import { PinWindow } from './windows/PinWindow';
import { RecorderHudWindow } from './windows/RecorderHudWindow';
import { RecorderStudioWindow } from './windows/RecorderStudioWindow';
import { SelectionOverlayWindow } from './windows/SelectionOverlayWindow';
import { SettingsWindow, type SettingsState } from './windows/SettingsWindow';
import { SuperClipboardWindow } from './windows/SuperClipboardWindow';
import { TrayPopover } from './windows/TrayPopover';

interface TrayStatusSnapshot {
  pinCount: number;
  clickThroughCount: number;
  isRecording: boolean;
  isRecordingPaused: boolean;
  recordingElapsedSecs: number;
  activeWindowTitle: string;
}

const DEFAULT_SETTINGS: SettingsState = {
  theme: 'mist_frosted',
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
  clipboardInitialLayout: 'split_preview',
  clipboardSingleClickPaste: true,
  clipboardBgImageOcr: true,
  clipboardSortOrder: 'added_time',
  clipboardRetentionDays: 30,
  clipboardMaxItems: 1000,
  ignoredApps: ['1Password.exe', '1Password7.exe', 'Bitwarden.exe', 'KeePassXC.exe', 'LastPass.exe'],
  captureSystemAudio: true,
  recordingFps: 60,
  exportSaveMode: 'default_directory',
};

function parseSurfaceHash(): { surface: string; params: URLSearchParams } {
  const raw = typeof window !== 'undefined' ? window.location.hash.replace(/^#/, '') : '';
  const params = new URLSearchParams(raw);
  return { surface: params.get('surface') || 'main', params };
}

export const App: React.FC = () => {
  const [settings, setSettings] = useState<SettingsState>(DEFAULT_SETTINGS);
  const [hotkeyConflicts, setHotkeyConflicts] = useState<Record<string, string>>({});
  const [trayStatus, setTrayStatus] = useState<TrayStatusSnapshot>({
    pinCount: 0,
    clickThroughCount: 0,
    isRecording: false,
    isRecordingPaused: false,
    recordingElapsedSecs: 0,
    activeWindowTitle: '',
  });
  const { surface, params } = parseSurfaceHash();

  useEffect(() => {
    document.documentElement.setAttribute('data-theme', settings.theme);
    document.documentElement.setAttribute('lang', settings.lang);
  }, [settings.theme, settings.lang]);

  // Suppress default WebView2 browser context menu everywhere except editable text inputs,
  // and guarantee autocomplete="off" on all focused inputs to suppress Edge autofill popups.
  useEffect(() => {
    const onContextMenu = (e: MouseEvent) => {
      if (e.defaultPrevented) return;
      const target = e.target as HTMLElement | null;
      if (target?.closest('input, textarea, [contenteditable="true"]')) return;
      e.preventDefault();
    };
    const onFocusIn = (e: FocusEvent) => {
      const target = e.target as HTMLElement | null;
      if (target instanceof HTMLInputElement && !target.hasAttribute('autocomplete')) {
        target.setAttribute('autocomplete', 'off');
      }
    };
    window.addEventListener('contextmenu', onContextMenu);
    window.addEventListener('focusin', onFocusIn, true);
    return () => {
      window.removeEventListener('contextmenu', onContextMenu);
      window.removeEventListener('focusin', onFocusIn, true);
    };
  }, []);

  useEffect(() => {
    safeInvoke<{
      theme?: SettingsState['theme'];
      logoStyle?: SettingsState['logo'];
      language?: SettingsState['lang'];
      syncIconWithTheme?: boolean;
      launchAtLogin?: boolean;
      defaultAiProviderId?: string;
      customAiBaseUrl?: string;
      defaultAiModelName?: string;
    }>('get_settings').then((remote) => {
      if (!remote) return;
      setSettings((prev) => ({
        ...prev,
        theme: remote.theme ?? prev.theme,
        logo: remote.logoStyle ?? prev.logo,
        lang: remote.language ?? prev.lang,
        syncIconWithTheme: remote.syncIconWithTheme ?? prev.syncIconWithTheme,
        launchAtLogin: remote.launchAtLogin ?? prev.launchAtLogin,
        aiProvider: remote.defaultAiProviderId ?? prev.aiProvider,
        aiBaseUrl: remote.customAiBaseUrl ?? prev.aiBaseUrl,
        aiModel: remote.defaultAiModelName ?? prev.aiModel,
      }));
    });

    safeInvoke<{ action: string; status: string; combo: string }[]>('get_hotkey_conflicts').then(
      (list) => {
        if (!list) return;
        const map: Record<string, string> = {};
        for (const c of list) {
          if (c.status !== 'registered') map[c.action] = `${c.combo} (${c.status})`;
        }
        setHotkeyConflicts(map);
      },
    );

    let unlistenSettings: (() => void) | undefined;
    safeListen<{
      theme?: SettingsState['theme'];
      logoStyle?: SettingsState['logo'];
      language?: SettingsState['lang'];
      syncIconWithTheme?: boolean;
    }>('screenmind://settings-changed', (next) => {
      setSettings((prev) => ({
        ...prev,
        theme: next.theme ?? prev.theme,
        logo: next.logoStyle ?? prev.logo,
        lang: next.language ?? prev.lang,
        syncIconWithTheme: next.syncIconWithTheme ?? prev.syncIconWithTheme,
      }));
    }).then((fn) => {
      unlistenSettings = fn;
    });
    return () => {
      if (unlistenSettings) unlistenSettings();
    };
  }, []);

  useEffect(() => {
    if (surface !== 'tray-popover') return;
    const refresh = () => {
      safeInvoke<TrayStatusSnapshot>('get_tray_status').then((st) => {
        if (st) setTrayStatus(st);
      });
    };
    refresh();
    const timer = setInterval(refresh, 1000);
    window.addEventListener('focus', refresh);
    return () => {
      clearInterval(timer);
      window.removeEventListener('focus', refresh);
    };
  }, [surface]);

  const lang = settings.lang;
  const patchSettings = (patch: Partial<SettingsState>) =>
    setSettings((prev) => {
      const next = { ...prev, ...patch };
      safeInvoke('get_settings').then((remote) => {
        if (!remote) return;
        const merged = {
          ...(remote as Record<string, unknown>),
          theme: next.theme,
          logoStyle: next.logo,
          language: next.lang,
          syncIconWithTheme: next.syncIconWithTheme,
          launchAtLogin: next.launchAtLogin,
          rememberWindowGeometry: next.rememberWindowGeometry,
          defaultAiProviderId: next.aiProvider,
          customAiBaseUrl: next.aiBaseUrl,
          defaultAiModelName: next.aiModel,
          enableAiStreaming: next.aiStreaming,
          activeWindowAiOnlyFrontmost: next.activeWindowFrontmostOnly,
          ocrEngine: next.ocrEngine,
          autoCopyAfterOcr: next.autoCopyAfterOcr,
          mergeOcrLineBreaksByDefault: next.mergeOcrLineBreaks,
          confirmBeforeWriteMcpTool: next.confirmBeforeWriteMcp,
          enableChineseVerticalSearchRouting: next.chineseVerticalRouting,
          includeSearchCitations: next.includeCitations,
          completeActionPinAndCopy: next.completePinAndCopy,
          enablePinSpaceInlineEdit: next.pinSpaceInlineEdit,
          clipboardSingleClickCopies: next.clipboardSingleClickPaste,
          clipboardBackgroundImageOcr: next.clipboardBgImageOcr,
          clipboardRetentionDays: next.clipboardRetentionDays,
          clipboardMaxItems: next.clipboardMaxItems,
          ignoredProcessNames: next.ignoredApps,
          captureSystemAudioByDefault: next.captureSystemAudio,
          defaultRecordingFps: next.recordingFps,
          exportSaveMode: next.exportSaveMode,
        };
        safeInvoke<{ action: string; status: string; combo: string }[]>('save_settings', {
          next: merged,
        }).then((conflicts) => {
          if (!conflicts) return;
          const map: Record<string, string> = {};
          for (const c of conflicts) {
            if (c.status !== 'registered') map[c.action] = `${c.combo} (${c.status})`;
          }
          setHotkeyConflicts(map);
        });
      });
      return next;
    });

  const brandTheme = settings.syncIconWithTheme ? settings.theme : 'apple_monochrome';

  const renderSurface = () => {
    if (surface === 'tray-popover') {
      return (
        <TrayPopover
          theme={settings.theme}
          logo={settings.logo}
          lang={lang}
          syncIcon={settings.syncIconWithTheme}
          ready={true}
          pinCount={trayStatus.pinCount}
          clickThroughCount={trayStatus.clickThroughCount}
          isRecording={trayStatus.isRecording}
          isRecordingPaused={trayStatus.isRecordingPaused}
          recordingElapsedSecs={trayStatus.recordingElapsedSecs}
          activeWindowTitle={trayStatus.activeWindowTitle}
          hotkeyConflictCount={Object.keys(hotkeyConflicts).length}
          onOpenWindow={(w) => {
            if (w === 'capture') safeInvoke('open_selection_overlay', { mode: 'capture' });
            else if (w === 'ocr') safeInvoke('open_selection_overlay', { mode: 'ocr' });
            else if (w === 'recorder') safeInvoke('open_selection_overlay', { mode: 'record' });
            else if (w === 'clipboard') safeInvoke('toggle_clipboard_panel');
            else if (w === 'active-ai') safeInvoke('open_active_window_ai');
            else if (w === 'pins') safeInvoke('toggle_all_pins');
            else if (w === 'repeat') safeInvoke('trigger_repeat_last_capture');
            else if (w === 'picker') safeInvoke('open_selection_overlay', { mode: 'colorPicker' });
          }}
          onOpenSettings={(tab) => safeInvoke('open_settings_window', { tab: tab || 'appearance' })}
          onTogglePauseRecording={() =>
            safeInvoke(trayStatus.isRecordingPaused ? 'resume_screen_recording' : 'pause_screen_recording')
          }
          onStopRecording={async () => {
            await safeInvoke('stop_and_export_recording', { format: 'mp4' });
            await safeInvoke('close_recorder_hud');
            await safeInvoke('open_recorder_studio_window');
          }}
          onExitClickThrough={() => safeInvoke('exit_all_click_through_pins')}
          onQuit={() => safeInvoke('quit_app')}
        />
      );
    }
    if (surface === 'selection-overlay') return <SelectionOverlayWindow lang={lang} />;
    if (surface === 'long-image-studio') {
      return <CaptureWorkbenchWindow lang={lang} theme={brandTheme} logo={settings.logo} />;
    }
    if (surface === 'ocr-split') {
      return (
        <OCRAISplitWindow
          lang={lang}
          theme={brandTheme}
          logo={settings.logo}
          settingsState={settings}
          onChangeSettings={patchSettings}
          hotkeyConflicts={hotkeyConflicts}
        />
      );
    }
    if (surface === 'recorder-studio') {
      return <RecorderStudioWindow lang={lang} theme={brandTheme} logo={settings.logo} />;
    }
    if (surface === 'clipboard-panel') {
      return <SuperClipboardWindow lang={lang} theme={brandTheme} logo={settings.logo} />;
    }
    if (surface === 'active-window-ai') {
      return (
        <ActiveWindowAI
          lang={lang}
          theme={brandTheme}
          logo={settings.logo}
          onExpandToSplit={() =>
            safeInvoke('expand_active_ai_to_split', {
              payload: { imagePath: null, ocrText: '', prompt: null, messages: [] },
            })
          }
        />
      );
    }
    if (surface === 'pin') {
      return (
        <PinWindow
          lang={lang}
          label={params.get('label') || 'pin'}
          imagePath={params.get('path') || ''}
        />
      );
    }
    if (surface === 'recorder-hud') return <RecorderHudWindow lang={lang} />;

    return (
      <SettingsWindow
        state={settings}
        hotkeyConflicts={hotkeyConflicts}
        onChange={patchSettings}
      />
    );
  };

  return (
    <>
      {renderSurface()}
      <ToastHUD />
      <GlobalDarkTooltipLayer />
    </>
  );
};
