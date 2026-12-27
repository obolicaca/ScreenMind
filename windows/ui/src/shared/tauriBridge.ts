import { invoke } from '@tauri-apps/api/core';
import { listen, type UnlistenFn } from '@tauri-apps/api/event';
import { getCurrentWindow } from '@tauri-apps/api/window';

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

/**
 * Synchronizes OS-level logical `min_inner_size` for the current window (DPI & TextScaleFactor safe).
 * When `ensureAtLeast` is true and the window is NOT maximized, smoothly expands to at least the new floor.
 */
export async function syncWindowMinSize(
  minWidth: number,
  minHeight: number,
  ensureAtLeast = true,
): Promise<void> {
  await safeInvoke('sync_window_min_size', {
    minWidth,
    minHeight,
    ensureAtLeast,
  }).catch(() => {});
}

// ── Atomic Window Maximized Store ────────────────────────────────────────────
// Keeps `document.documentElement[data-maximized]`, `#root` shadow padding / 0px corner radius,
// `.sm-resize-handle` visibility, `WindowCaptionControls` □/❐ icon, and all window layout locks
// strictly synchronized with zero race/flicker across titlebar button, double-click, and Win+Up/Down.
let maximizedState = false;
const maximizedListeners = new Set<(v: boolean) => void>();

export function getWindowMaximizedState(): boolean {
  return maximizedState;
}

export function setWindowMaximizedState(next: boolean): void {
  const normalized = Boolean(next);
  if (typeof document !== 'undefined') {
    document.documentElement.setAttribute('data-maximized', normalized ? 'true' : 'false');
  }
  if (maximizedState !== normalized) {
    maximizedState = normalized;
    for (const fn of maximizedListeners) {
      try {
        fn(normalized);
      } catch {
        // ignore subscriber error
      }
    }
  }
}

export function subscribeWindowMaximized(listener: (v: boolean) => void): () => void {
  maximizedListeners.add(listener);
  return () => {
    maximizedListeners.delete(listener);
  };
}

export async function refreshWindowMaximizedState(): Promise<boolean> {
  if (!isTauriRuntime()) return maximizedState;
  try {
    const val = await safeInvoke<boolean>('is_window_maximized_state');
    const resolved = val !== null ? Boolean(val) : await getCurrentWindow().isMaximized();
    setWindowMaximizedState(resolved);
    return resolved;
  } catch {
    return maximizedState;
  }
}

export async function toggleCurrentWindowMaximize(): Promise<boolean> {
  if (!isTauriRuntime()) {
    const next = !maximizedState;
    setWindowMaximizedState(next);
    return next;
  }
  try {
    const next = await safeInvoke<boolean>('toggle_window_maximize');
    if (next !== null) {
      setWindowMaximizedState(Boolean(next));
      return Boolean(next);
    }
    const win = getCurrentWindow();
    await win.toggleMaximize();
    const val = await win.isMaximized();
    setWindowMaximizedState(val);
    return val;
  } catch {
    return maximizedState;
  }
}
