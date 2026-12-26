import { invoke } from '@tauri-apps/api/core';
import { listen, type UnlistenFn } from '@tauri-apps/api/event';

export interface WindowsCapabilities {
  osBuild: number;
  supportsCaptureExclusion: boolean;
  supportsWin11Backdrop: boolean;
  isElevated: boolean;
  webview2Available?: boolean;
  micPermissionGranted?: boolean;
  hasHwVideoEncoder?: boolean;
}

export interface HotkeyConflict {
  action: string;
  combo: string;
  status: 'registered' | 'systemConflict' | 'internalConflict' | 'invalidCombo' | 'disabled';
  conflictsWith?: string | null;
}

export function isTauriRuntime(): boolean {
  return typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
}

export async function safeInvoke<T>(cmd: string, args?: Record<string, unknown>): Promise<T | null> {
  if (!isTauriRuntime()) return null;
  return invoke<T>(cmd, args);
}

export async function safeListen<T>(
  event: string,
  handler: (payload: T) => void,
): Promise<UnlistenFn> {
  if (!isTauriRuntime()) return () => {};
  return listen<T>(event, (e) => handler(e.payload));
}
