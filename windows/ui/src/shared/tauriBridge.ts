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

/**
 * Race-safe event subscription for React `useEffect`:
 * If the component unmounts before Tauri's async `listen()` resolves,
 * the returned `unlisten` callback is invoked immediately on resolution (0 listener leaks).
 */
export function subscribeEvent<T>(
  event: string,
  handler: (payload: T) => void,
): () => void {
  if (!isTauriRuntime()) return () => {};
  let disposed = false;
  let unlisten: UnlistenFn | null = null;
  listen<T>(event, (e) => {
    if (!disposed) handler(e.payload);
  })
    .then((fn) => {
      if (disposed) {
        try {
          fn();
        } catch {
          // ignore cleanup error after unmount
        }
      } else {
        unlisten = fn;
      }
    })
    .catch(() => {});
  return () => {
    disposed = true;
    if (unlisten) {
      try {
        unlisten();
      } catch {
        // ignore cleanup error
      }
      unlisten = null;
    }
  };
}
