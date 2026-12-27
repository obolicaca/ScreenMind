import React, { useCallback, useEffect, useRef, useState } from 'react';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { GlobalDarkTooltipLayer, ToastHUD, WindowResizeHandles } from './shared/Primitives';
import {
  isTauriRuntime,
  refreshWindowMaximizedState,
  safeInvoke,
  setWindowMaximizedState,
  subscribeEvent,
} from './shared/tauriBridge';
import { ActiveWindowAI } from './windows/ActiveWindowAI';
import { CaptureWorkbenchWindow } from './windows/CaptureWorkbenchWindow';
import { OCRAISplitWindow } from './windows/OCRAISplitWindow';
import { PinWindow } from './windows/PinWindow';
import { RecorderHudWindow } from './windows/RecorderHudWindow';
import { RecorderBorderWindow, RecorderLiveOverlayWindow } from './windows/RecorderLiveOverlayWindow';
import { RecorderStudioWindow } from './windows/RecorderStudioWindow';
import {
  ScrollBorderOverlayWindow,
  ScrollHudOverlayWindow,
  ScrollPreviewOverlayWindow,
} from './windows/ScrollOverlaySurfaces';
import { SelectionOverlayWindow } from './windows/SelectionOverlayWindow';
import { SettingsWindow, type SettingsState } from './windows/SettingsWindow';
import { SuperClipboardWindow } from './windows/SuperClipboardWindow';
import { TrayPopover } from './windows/TrayPopover';

interface TrayStatusSnapshot {
  pinCount: number;
  pinsVisible: boolean;
  clickThroughCount: number;
  isRecording: boolean;
  isRecordingPaused: boolean;
  recordingElapsedSecs: number;
  activeWindowTitle: string;
}

function isBareFunctionKey(key: string): boolean {
  return /^F([1-9]|1[0-2])$/i.test(key.trim());
}

function parseRemoteHotkeys(rawHk: unknown): Record<string, string> {
  const customHkMap: Record<string, string> = {};
  if (!rawHk || typeof rawHk !== 'object') return customHkMap;
  for (const [k, v] of Object.entries(rawHk as Record<string, Record<string, unknown>>)) {
    if (!v || typeof v !== 'object' || typeof v.key !== 'string' || !v.key.trim()) continue;
    const mods: string[] = [];
    if (v.ctrl) mods.push('Ctrl');
    if (v.alt) mods.push('Alt');
    if (v.shift) mods.push('Shift');
    if (v.win) mods.push('Win');
    // Fallback for legacy array format
    if (mods.length === 0 && Array.isArray(v.modifiers)) {
      for (const m of v.modifiers as string[]) {
        const l = m.toLowerCase();
        mods.push(l === 'ctrl' ? 'Ctrl' : l === 'alt' ? 'Alt' : l === 'shift' ? 'Shift' : l === 'win' ? 'Win' : m);
      }
    }
    const key = v.key.trim();
    if (mods.length > 0) {
      customHkMap[k] = [...mods, key].join('+');
    } else if (isBareFunctionKey(key)) {
      customHkMap[k] = key.toUpperCase();
    }
  }
  return customHkMap;
}

function serializeHotkeysToRust(
  customHotkeys: Record<string, string> | undefined,
): Record<string, { ctrl: boolean; shift: boolean; alt: boolean; win: boolean; key: string }> {
  const out: Record<string, { ctrl: boolean; shift: boolean; alt: boolean; win: boolean; key: string }> = {};
  for (const [id, combo] of Object.entries(customHotkeys || {})) {
    const parts = combo.split('+').map((p) => p.trim()).filter(Boolean);
    if (parts.length === 1 && isBareFunctionKey(parts[0])) {
      out[id] = { ctrl: false, shift: false, alt: false, win: false, key: parts[0].toUpperCase() };
    } else if (parts.length >= 2) {
      const key = parts[parts.length - 1];
      const modSet = new Set(parts.slice(0, -1).map((m) => m.toLowerCase()));
      out[id] = {
        ctrl: modSet.has('ctrl') || modSet.has('control'),
        shift: modSet.has('shift'),
        alt: modSet.has('alt') || modSet.has('option'),
        win: modSet.has('win') || modSet.has('meta') || modSet.has('super'),
        key,
      };
    }
  }
  return out;
}

function applyRemoteSettings(remote: Record<string, unknown>, prev: SettingsState): SettingsState {
  const customHkMap =
    remote.customHotkeys !== undefined ? parseRemoteHotkeys(remote.customHotkeys) : prev.customHotkeys;
  return {
    ...prev,
    theme: (remote.theme as SettingsState['theme']) ?? prev.theme,
    logo: (remote.logoStyle as SettingsState['logo']) ?? prev.logo,
    lang: (remote.language as SettingsState['lang']) ?? prev.lang,
    syncIconWithTheme: (remote.syncIconWithTheme as boolean) ?? prev.syncIconWithTheme,
    launchAtLogin: (remote.launchAtLogin as boolean) ?? prev.launchAtLogin,
    rememberWindowGeometry: (remote.rememberWindowGeometry as boolean) ?? prev.rememberWindowGeometry,
    aiProvider: (remote.defaultAiProviderId as string) ?? prev.aiProvider,
    aiBaseUrl: (remote.customAiBaseUrl as string) ?? prev.aiBaseUrl,
    aiModel: (remote.defaultAiModelName as string) ?? prev.aiModel,
    providerBaseUrls: (remote.providerBaseUrls as Record<string, string>) ?? prev.providerBaseUrls,
    providerDefaultModels: (remote.providerDefaultModels as Record<string, string>) ?? prev.providerDefaultModels,
    providerFetchedModels: (remote.providerFetchedModels as Record<string, string[]>) ?? prev.providerFetchedModels,
    aiStreaming: (remote.enableAiStreaming as boolean) ?? prev.aiStreaming,
    activeWindowFrontmostOnly: (remote.activeWindowAiOnlyFrontmost as boolean) ?? prev.activeWindowFrontmostOnly,
    ocrEngine: (remote.ocrEngine as SettingsState['ocrEngine']) ?? prev.ocrEngine,
    autoCopyAfterOcr: (remote.autoCopyAfterOcr as boolean) ?? prev.autoCopyAfterOcr,
    mergeOcrLineBreaks: (remote.mergeOcrLineBreaksByDefault as boolean) ?? prev.mergeOcrLineBreaks,
    vlmModel: (remote.defaultVlmModelName as string) ?? prev.vlmModel,
    translateTarget: (remote.defaultTranslateTarget as string) ?? prev.translateTarget,
    translateStyle: (remote.defaultTranslateStyle as string) ?? prev.translateStyle,
    confirmBeforeWriteMcp: (remote.confirmBeforeWriteMcpTool as boolean) ?? prev.confirmBeforeWriteMcp,
    defaultWebSearch: (remote.aiWebSearchEnabledByDefault as boolean) ?? prev.defaultWebSearch,
    chineseVerticalRouting: (remote.enableChineseVerticalSearchRouting as boolean) ?? prev.chineseVerticalRouting,
    includeCitations: (remote.includeSearchCitations as boolean) ?? prev.includeCitations,
    searxngBaseUrl: (remote.searxngBaseUrl as string) ?? prev.searxngBaseUrl,
    unifiedSearchEngines: (remote.unifiedSearchEngines as SettingsState['unifiedSearchEngines']) ?? prev.unifiedSearchEngines,
    voiceEngine: (remote.voiceInputEngine as SettingsState['voiceEngine']) ?? prev.voiceEngine,
    voiceLocale: (remote.voiceInputLocaleId as string) ?? prev.voiceLocale,
    voicePreferOffline: (remote.voicePreferOffline as boolean) ?? prev.voicePreferOffline,
    voiceSilenceSecs: (remote.voiceAutoStopSilenceSeconds as number) ?? prev.voiceSilenceSecs,
    voiceAutoSend: (remote.voiceAutoSendAfterRecognition as boolean) ?? prev.voiceAutoSend,
    voiceMicId:
      remote.voicePreferredMicrophoneUid !== undefined
        ? ((remote.voicePreferredMicrophoneUid as string | null) ?? 'default')
        : prev.voiceMicId,
    voiceWhisperReuseKey: (remote.voiceWhisperReuseAiProvider as boolean) ?? prev.voiceWhisperReuseKey,
    voiceWhisperBaseUrl: (remote.voiceWhisperBaseUrl as string) ?? prev.voiceWhisperBaseUrl,
    voiceWhisperModel: (remote.voiceWhisperModelName as string) ?? prev.voiceWhisperModel,
    completePinAndCopy: (remote.completeActionPinAndCopy as boolean) ?? prev.completePinAndCopy,
    maskStyle: (remote.defaultMaskStyle as SettingsState['maskStyle']) ?? prev.maskStyle,
    pinSpaceInlineEdit: (remote.enablePinSpaceInlineEdit as boolean) ?? prev.pinSpaceInlineEdit,
    clipboardInitialLayout: (remote.clipboardInitialLayout as SettingsState['clipboardInitialLayout']) ?? prev.clipboardInitialLayout,
    clipboardSingleClickPaste: (remote.clipboardSingleClickCopies as boolean) ?? prev.clipboardSingleClickPaste,
    clipboardBgImageOcr: (remote.clipboardBackgroundImageOcr as boolean) ?? prev.clipboardBgImageOcr,
    clipboardSortOrder: (remote.clipboardSortOrder as SettingsState['clipboardSortOrder']) ?? prev.clipboardSortOrder,
    clipboardRetentionDays: (remote.clipboardRetentionDays as number) ?? prev.clipboardRetentionDays,
    clipboardMaxItems: (remote.clipboardMaxItems as number) ?? prev.clipboardMaxItems,
    ignoredApps: (remote.ignoredProcessNames as string[]) ?? prev.ignoredApps,
    captureSystemAudio: (remote.captureSystemAudioByDefault as boolean) ?? prev.captureSystemAudio,
    recordingFps: remote.defaultRecordingFps !== undefined ? ((remote.defaultRecordingFps as number) === 30 ? 30 : 60) : prev.recordingFps,
    defaultRecordingFormat: (remote.defaultRecordingFormat as string) ?? prev.defaultRecordingFormat,
    exportSaveMode: (remote.exportSaveMode as SettingsState['exportSaveMode']) ?? prev.exportSaveMode,
    customHotkeys: customHkMap,
    splitWindowRatio: (remote.splitWindowRatio as number) ?? prev.splitWindowRatio,
  };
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
  providerBaseUrls: {},
  providerDefaultModels: {},
  providerFetchedModels: {},
  aiStreaming: true,
  activeWindowFrontmostOnly: true,
  ocrEngine: 'windows_media_ocr',
  onnxInstalled: false,
  autoCopyAfterOcr: true,
  mergeOcrLineBreaks: false,
  vlmModel: '',
  translateStyle: '技术文档 · 精准直白',
  translateTarget: '简体中文',
  confirmBeforeWriteMcp: true,
  defaultWebSearch: false,
  chineseVerticalRouting: true,
  includeCitations: true,
  searxngBaseUrl: 'http://127.0.0.1:8080',
  voiceEngine: 'windows_speech',
  voiceLocale: 'zh-CN',
  voicePreferOffline: true,
  voiceSilenceSecs: 2.5,
  voiceAutoSend: false,
  voiceMicId: 'default',
  voiceWhisperReuseKey: true,
  voiceWhisperBaseUrl: 'https://api.openai.com/v1',
  voiceWhisperModel: 'whisper-1',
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
  defaultRecordingFormat: 'mp4_h264',
  exportSaveMode: 'default_directory',
  customHotkeys: {},
};

function parseSurfaceHash(): { surface: string; params: URLSearchParams } {
  const raw = typeof window !== 'undefined' ? window.location.hash.replace(/^#/, '') : '';
  const params = new URLSearchParams(raw);
  return { surface: params.get('surface') || 'main', params };
}

const VALID_THEMES = new Set<SettingsState['theme']>([
  'apple_monochrome',
  'citrus_frost',
  'liquid_crystal',
  'mist_frosted',
  'obsidian_smoked',
  'sakura_mist',
]);

function readInitialCachedSettings(params: URLSearchParams): SettingsState {
  try {
    const rawTheme = params.get('theme') || (typeof localStorage !== 'undefined' ? localStorage.getItem('sm_theme') : null);
    const rawLang = params.get('lang') || (typeof localStorage !== 'undefined' ? localStorage.getItem('sm_lang') : null);
    const theme = rawTheme && VALID_THEMES.has(rawTheme as SettingsState['theme'])
      ? (rawTheme as SettingsState['theme'])
      : DEFAULT_SETTINGS.theme;
    const lang: SettingsState['lang'] = rawLang === 'en' ? 'en' : DEFAULT_SETTINGS.lang;
    return { ...DEFAULT_SETTINGS, theme, lang };
  } catch {
    return DEFAULT_SETTINGS;
  }
}

export const App: React.FC = () => {
  const { surface, params } = parseSurfaceHash();
  const [settings, setSettings] = useState<SettingsState>(() => readInitialCachedSettings(params));
  const settingsRef = useRef<SettingsState>(settings);
  settingsRef.current = settings;
  const settingsHydratedRef = useRef<boolean>(!isTauriRuntime());
  const saveChainRef = useRef<Promise<void>>(Promise.resolve());
  const [hotkeyConflicts, setHotkeyConflicts] = useState<Record<string, string>>({});
  const [capsReady, setCapsReady] = useState(true);
  const [trayStatus, setTrayStatus] = useState<TrayStatusSnapshot>({
    pinCount: 0,
    pinsVisible: true,
    clickThroughCount: 0,
    isRecording: false,
    isRecordingPaused: false,
    recordingElapsedSecs: 0,
    activeWindowTitle: '',
  });

  useEffect(() => {
    document.documentElement.setAttribute('data-theme', settings.theme);
    document.documentElement.setAttribute('lang', settings.lang);
    try {
      localStorage.setItem('sm_theme', settings.theme);
      localStorage.setItem('sm_lang', settings.lang);
    } catch {
      // ignore storage restrictions
    }
  }, [settings.theme, settings.lang]);

  // Synchronize `data-maximized="true|false"` and `data-window-shadow="true|false"` on document root so:
  // - Standard app windows render a true GPU-rounded 16px drop shadow inside a small transparent halo
  //   (clearly separating light/dark windows from any background with ZERO sharp DWM corners),
  // - Fullscreen overlays / Pins stay 0-padding flush, and maximized windows switch cleanly to 0px flush corners.
  useEffect(() => {
    const shadowedSurface =
      surface === 'main' ||
      surface === 'settings' ||
      surface === 'tray-popover' ||
      surface === 'ocr-split' ||
      surface === 'recorder-studio' ||
      surface === 'long-image-studio' ||
      surface === 'clipboard-panel' ||
      surface === 'active-window-ai' ||
      surface === 'recorder-hud';
    document.documentElement.setAttribute('data-window-shadow', shadowedSurface ? 'true' : 'false');
    setWindowMaximizedState(false);
    if (!isTauriRuntime()) return;
    let active = true;
    let unlisten: (() => void) | null = null;
    const win = getCurrentWindow();
    const sync = async () => {
      if (!active) return;
      await refreshWindowMaximizedState();
    };
    void sync();
    win.onResized(() => {
      void sync();
    }).then((u) => {
      if (active) unlisten = u;
      else u();
    }).catch(() => {});
    return () => {
      active = false;
      unlisten?.();
    };
  }, []);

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
    safeInvoke<Record<string, unknown>>('get_settings').then((remote) => {
      settingsHydratedRef.current = true;
      if (!remote) return;
      setSettings((prev) => {
        const next = applyRemoteSettings(remote, prev);
        settingsRef.current = next;
        return next;
      });
    });

    safeInvoke<{ osBuild: number; webview2Available?: boolean }>('get_capabilities').then((c) => {
      if (c) setCapsReady(c.osBuild === 0 || (c.osBuild >= 18362 && c.webview2Available !== false));
    });

    const applyConflicts = (list: { action: string; status: string; combo: string }[] | null) => {
      if (!list) return;
      const map: Record<string, string> = {};
      for (const c of list) {
        if (c.status !== 'registered') map[c.action] = `${c.combo} (${c.status})`;
      }
      setHotkeyConflicts(map);
    };

    safeInvoke<{ action: string; status: string; combo: string }[]>('get_hotkey_conflicts').then(applyConflicts);

    const unsubSettings = subscribeEvent<Record<string, unknown>>('screenmind://settings-changed', (next) => {
      if (!next || typeof next !== 'object') return;
      settingsHydratedRef.current = true;
      setSettings((prev) => {
        const updated = applyRemoteSettings(next, prev);
        settingsRef.current = updated;
        return updated;
      });
    });
    const unsubConflicts = subscribeEvent<{ action: string; status: string; combo: string }[]>(
      'screenmind://hotkey-conflicts',
      (list) => applyConflicts(list),
    );
    return () => {
      unsubSettings();
      unsubConflicts();
    };
  }, []);

  useEffect(() => {
    if (surface !== 'tray-popover') return;
    let focused = !document.hidden;
    const refresh = () => {
      safeInvoke<TrayStatusSnapshot>('get_tray_status').then((st) => {
        if (st) setTrayStatus(st);
      });
    };
    refresh();
    const timer = setInterval(() => {
      if (focused && !document.hidden) refresh();
    }, 1000);
    const onFocus = () => {
      focused = true;
      refresh();
    };
    const onBlur = () => {
      focused = false;
    };
    const onVis = () => {
      focused = !document.hidden;
      if (focused) refresh();
    };
    window.addEventListener('focus', onFocus);
    window.addEventListener('blur', onBlur);
    document.addEventListener('visibilitychange', onVis);
    return () => {
      clearInterval(timer);
      window.removeEventListener('focus', onFocus);
      window.removeEventListener('blur', onBlur);
      document.removeEventListener('visibilitychange', onVis);
    };
  }, [surface]);

  const lang = settings.lang;
  const patchSettings = useCallback((patch: Partial<SettingsState>) => {
    const next: SettingsState = { ...settingsRef.current, ...patch };
    settingsRef.current = next;
    setSettings(next);

    // Do not persist to disk until initial get_settings hydration has completed,
    // and serialize saves so rapid toggles never race out-of-order.
    if (!settingsHydratedRef.current) return;

    saveChainRef.current = saveChainRef.current
      .then(async () => {
        const remote = await safeInvoke<Record<string, unknown>>('get_settings');
        if (!remote) return;
        const latest = settingsRef.current;
        const serializedHotkeys = serializeHotkeysToRust(latest.customHotkeys);
        const merged = {
          ...remote,
          theme: latest.theme,
          logoStyle: latest.logo,
          language: latest.lang,
          syncIconWithTheme: latest.syncIconWithTheme,
          launchAtLogin: latest.launchAtLogin,
          rememberWindowGeometry: latest.rememberWindowGeometry,
          defaultAiProviderId: latest.aiProvider,
          customAiBaseUrl: latest.aiBaseUrl,
          defaultAiModelName: latest.aiModel,
          providerBaseUrls: latest.providerBaseUrls,
          providerDefaultModels: latest.providerDefaultModels,
          providerFetchedModels: latest.providerFetchedModels,
          enableAiStreaming: latest.aiStreaming,
          activeWindowAiOnlyFrontmost: latest.activeWindowFrontmostOnly,
          ocrEngine: latest.ocrEngine,
          autoCopyAfterOcr: latest.autoCopyAfterOcr,
          mergeOcrLineBreaksByDefault: latest.mergeOcrLineBreaks,
          defaultVlmModelName: latest.vlmModel ?? '',
          defaultTranslateTarget: latest.translateTarget,
          defaultTranslateStyle: latest.translateStyle,
          confirmBeforeWriteMcpTool: latest.confirmBeforeWriteMcp,
          aiWebSearchEnabledByDefault: latest.defaultWebSearch,
          enableChineseVerticalSearchRouting: latest.chineseVerticalRouting,
          includeSearchCitations: latest.includeCitations,
          searxngBaseUrl: latest.searxngBaseUrl,
          ...(latest.unifiedSearchEngines ? { unifiedSearchEngines: latest.unifiedSearchEngines } : {}),
          voiceInputEngine: latest.voiceEngine,
          voiceInputLocaleId: latest.voiceLocale,
          voicePreferOffline: latest.voicePreferOffline,
          voiceAutoStopSilenceSeconds: latest.voiceSilenceSecs,
          voiceAutoSendAfterRecognition: latest.voiceAutoSend,
          voicePreferredMicrophoneUid: latest.voiceMicId === 'default' ? null : latest.voiceMicId,
          voiceWhisperReuseAiProvider: latest.voiceWhisperReuseKey,
          voiceWhisperBaseUrl: latest.voiceWhisperBaseUrl,
          voiceWhisperModelName: latest.voiceWhisperModel,
          completeActionPinAndCopy: latest.completePinAndCopy,
          defaultMaskStyle: latest.maskStyle,
          enablePinSpaceInlineEdit: latest.pinSpaceInlineEdit,
          clipboardInitialLayout: latest.clipboardInitialLayout,
          clipboardSingleClickCopies: latest.clipboardSingleClickPaste,
          clipboardSortOrder: latest.clipboardSortOrder,
          clipboardBackgroundImageOcr: latest.clipboardBgImageOcr,
          clipboardRetentionDays: latest.clipboardRetentionDays,
          clipboardMaxItems: latest.clipboardMaxItems,
          ignoredProcessNames: latest.ignoredApps,
          captureSystemAudioByDefault: latest.captureSystemAudio,
          defaultRecordingFps: latest.recordingFps,
          defaultRecordingFormat: latest.defaultRecordingFormat,
          exportSaveMode: latest.exportSaveMode,
          customHotkeys: serializedHotkeys,
          ...(typeof latest.splitWindowRatio === 'number' ? { splitWindowRatio: latest.splitWindowRatio } : {}),
        };
        const conflicts = await safeInvoke<{ action: string; status: string; combo: string }[]>('save_settings', {
          next: merged,
        });
        if (!conflicts) return;
        const map: Record<string, string> = {};
        for (const c of conflicts) {
          if (c.status !== 'registered') map[c.action] = `${c.combo} (${c.status})`;
        }
        setHotkeyConflicts(map);
      })
      .catch(() => {});
  }, []);

  const brandTheme = settings.syncIconWithTheme ? settings.theme : 'apple_monochrome';

  const renderSurface = () => {
    if (surface === 'tray-popover') {
      return (
        <TrayPopover
          theme={settings.theme}
          logo={settings.logo}
          lang={lang}
          syncIcon={settings.syncIconWithTheme}
          ready={capsReady}
          pinCount={trayStatus.pinCount}
          pinsVisible={trayStatus.pinsVisible}
          clickThroughCount={trayStatus.clickThroughCount}
          isRecording={trayStatus.isRecording}
          isRecordingPaused={trayStatus.isRecordingPaused}
          recordingElapsedSecs={trayStatus.recordingElapsedSecs}
          activeWindowTitle={trayStatus.activeWindowTitle}
          hotkeyConflictCount={Object.keys(hotkeyConflicts).length}
          customHotkeys={settings.customHotkeys}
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
          }}
          onExitClickThrough={() => safeInvoke('exit_all_click_through_pins')}
          onQuit={() => safeInvoke('quit_app')}
        />
      );
    }
    if (surface === 'selection-overlay') {
      return (
        <SelectionOverlayWindow
          lang={lang}
          settings={{
            completePinAndCopy: settings.completePinAndCopy,
            maskStyle: settings.maskStyle,
            exportSaveMode: settings.exportSaveMode,
            autoCopyAfterOcr: settings.autoCopyAfterOcr,
            mergeOcrLineBreaks: settings.mergeOcrLineBreaks,
            recordingFps: settings.recordingFps,
            captureSystemAudio: settings.captureSystemAudio,
          }}
        />
      );
    }
    if (surface === 'long-image-studio') {
      return (
        <CaptureWorkbenchWindow
          lang={lang}
          theme={brandTheme}
          logo={settings.logo}
          exportSaveMode={settings.exportSaveMode}
          maskStyle={settings.maskStyle}
        />
      );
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
      return (
        <RecorderStudioWindow
          lang={lang}
          theme={brandTheme}
          logo={settings.logo}
          defaultRecordingFormat={settings.defaultRecordingFormat}
          recordingFps={settings.recordingFps}
          captureSystemAudio={settings.captureSystemAudio}
          exportSaveMode={settings.exportSaveMode}
        />
      );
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
          defaultWebSearch={settings.defaultWebSearch}
          voiceSilenceSecs={settings.voiceSilenceSecs}
          voiceMicId={settings.voiceMicId}
          voiceAutoSend={settings.voiceAutoSend}
          onExpandToSplit={() => {
            // Handoff payload (imagePath + ocrText + rich messages + focusAi) is sent directly by ActiveWindowAI.
          }}
        />
      );
    }
    if (surface === 'pin') {
      return (
        <PinWindow
          lang={lang}
          label={params.get('label') || 'pin'}
          imagePath={params.get('path') || ''}
          allowSpaceInlineEdit={settings.pinSpaceInlineEdit}
          defaultMaskStyle={settings.maskStyle}
        />
      );
    }
    if (surface === 'pin-ct-exit') {
      return (
        <button
          type="button"
          onClick={() => void safeInvoke('exit_all_click_through_pins')}
          style={{
            position: 'fixed',
            inset: 2,
            borderRadius: 'var(--sm-radius-pill)',
            border: '1px solid rgba(255,255,255,0.28)',
            background: 'var(--sm-accent)',
            color: 'var(--sm-accent-fg)',
            fontSize: 11,
            fontWeight: 600,
            cursor: 'pointer',
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'center',
            gap: 4,
            boxShadow: 'var(--sm-shadow-floating)',
          }}
        >
          {lang === 'zh-Hans' ? '退出穿透' : 'Exit Click-Through'}
        </button>
      );
    }
    if (surface === 'recorder-hud') return <RecorderHudWindow lang={lang} />;
    if (surface === 'recorder-live-overlay') return <RecorderLiveOverlayWindow />;
    if (surface === 'recorder-border') return <RecorderBorderWindow />;
    if (surface === 'scroll-border') return <ScrollBorderOverlayWindow />;
    if (surface === 'scroll-hud') return <ScrollHudOverlayWindow lang={lang} />;
    if (surface === 'scroll-preview') return <ScrollPreviewOverlayWindow lang={lang} />;

    return (
      <SettingsWindow
        initialTab={params.get('tab') || 'appearance'}
        state={settings}
        hotkeyConflicts={hotkeyConflicts}
        onChange={patchSettings}
      />
    );
  };

  const resizableSurface =
    surface === 'main' ||
    surface === 'settings' ||
    surface === 'ocr-split' ||
    surface === 'recorder-studio' ||
    surface === 'long-image-studio' ||
    surface === 'clipboard-panel' ||
    surface === 'active-window-ai';

  return (
    <>
      {renderSurface()}
      <WindowResizeHandles enabled={resizableSurface} />
      <ToastHUD />
      <GlobalDarkTooltipLayer />
    </>
  );
};
