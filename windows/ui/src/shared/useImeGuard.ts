import { useCallback, useRef } from 'react';
import type React from 'react';

/**
 * Pure predicate guarding Enter / Escape / Slash shortcuts during active Chinese/Japanese/Korean
 * IME composition (`isComposing` or legacy Win32 `keyCode === 229`).
 */
export type AnyKeyboardEvent = React.KeyboardEvent | KeyboardEvent;

export function isImeComposingEvent(
  e: Pick<React.KeyboardEvent, 'nativeEvent' | 'keyCode'> | KeyboardEvent,
  recentlyComposed = false,
): boolean {
  const native = ('nativeEvent' in e ? e.nativeEvent : e) as KeyboardEvent | undefined;
  return Boolean(native?.isComposing || e.keyCode === 229 || native?.keyCode === 229 || recentlyComposed);
}

/**
 * React hook tracking IME `compositionstart` / `compositionend` with a 35ms post-commit shield
 * to prevent Chromium/WebView2 from firing Enter-submit right after selecting a CJK candidate.
 */
export function useImeGuard() {
  const composingRef = useRef(false);
  const justEndedAtRef = useRef(0);

  const onCompositionStart = useCallback(() => {
    composingRef.current = true;
  }, []);

  const onCompositionEnd = useCallback(() => {
    composingRef.current = false;
    justEndedAtRef.current = Date.now();
  }, []);

  const isComposing = useCallback((e: AnyKeyboardEvent) => {
    const recentlyEnded = Date.now() - justEndedAtRef.current < 35;
    return composingRef.current || isImeComposingEvent(e, recentlyEnded);
  }, []);

  return {
    compositionProps: {
      onCompositionStart,
      onCompositionEnd,
    },
    isComposing,
  };
}
