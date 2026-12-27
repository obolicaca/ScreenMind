import React, { useEffect, useRef } from 'react';
import { BrandLogo } from '../shared/BrandLogo';
import { SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { isTauriRuntime, safeInvoke, subscribeEvent } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';

function formatElapsed(secs: number): string {
  const m = Math.floor(secs / 60);
  const s = secs % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 02 / macOS `MenuBarPopoverView.swift`:
 * - 312–324px Control Center (`pad 11`, `gap 8`, `r=12`, solid themes use `--sm-menubar-bg` canvas elevation)
 * - 2×2 tiles (`pad 9`, `r=10`, `24×24 r=6.5` icon chip, 12pt SF icon, mono tabular shortcut)
 * - Hero Strip (`pad 8×10`, `r=10`, `26×26 r=7` chip, 12.5pt `macwindow`)
 * - 3 Utility Pills (`padV 5`, `r=8`, `22×22` icon container, 11.5pt SF icon)
 * - Live Recording banner (`r=9`), Click-Through recovery bar (`cursorarrow.click`), always-visible Footer.
 */
export const TrayPopover: React.FC<{
  theme: AppThemeId;
  logo: AppLogoStyleId;
  lang: AppLanguageId;
  syncIcon: boolean;
  ready: boolean;
  pinCount: number;
  pinsVisible?: boolean;
  clickThroughCount?: number;
  isRecording?: boolean;
  isRecordingPaused?: boolean;
  recordingElapsedSecs?: number;
  activeWindowTitle?: string;
  hotkeyConflictCount: number;
  customHotkeys?: Record<string, string>;
  onOpenWindow: (win: string) => void;
  onOpenSettings: (tab?: string) => void;
  onTogglePauseRecording?: () => void;
  onStopRecording?: () => void;
  onExitClickThrough?: () => void;
  onQuit?: () => void;
}> = ({
  theme,
  logo,
  lang,
  syncIcon,
  ready,
  pinCount,
  pinsVisible = true,
  clickThroughCount = 0,
  isRecording = false,
  isRecordingPaused = false,
  recordingElapsedSecs = 0,
  activeWindowTitle,
  hotkeyConflictCount,
  customHotkeys = {},
  onOpenWindow,
  onOpenSettings,
  onTogglePauseRecording,
  onStopRecording,
  onExitClickThrough,
  onQuit,
}) => {
  const rootRef = useRef<HTMLDivElement | null>(null);

  useEffect(() => {
    const focusRoot = () => {
      if (isTauriRuntime()) {
        window.focus();
      }
      rootRef.current?.focus({ preventScroll: true });
    };
    focusRoot();
    window.addEventListener('focus', focusRoot);
    const unsubShown = subscribeEvent<boolean>('screenmind://tray-popover-shown', () => {
      focusRoot();
    });
    return () => {
      window.removeEventListener('focus', focusRoot);
      unsubShown();
    };
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === 'Escape') {
        e.preventDefault();
        safeInvoke('hide_tray_popover');
      } else if (e.ctrlKey && !e.altKey && !e.shiftKey && (e.key === ',' || e.code === 'Comma')) {
        e.preventDefault();
        onOpenSettings('appearance');
      } else if (e.ctrlKey && !e.altKey && !e.shiftKey && (e.key.toLowerCase() === 'q' || e.code === 'KeyQ')) {
        e.preventDefault();
        onQuit?.();
      } else if (['ArrowDown', 'ArrowUp', 'ArrowLeft', 'ArrowRight'].includes(e.key)) {
        const tilesEl = rootRef.current?.querySelectorAll<HTMLButtonElement>('button.sm-popover-tile');
        if (!tilesEl || tilesEl.length === 0) return;
        e.preventDefault();
        const arr = Array.from(tilesEl);
        const curIdx = arr.indexOf(document.activeElement as HTMLButtonElement);
        let nextIdx = curIdx;
        if (curIdx < 0) {
          nextIdx = 0;
        } else if (e.key === 'ArrowRight' || e.key === 'ArrowDown') {
          nextIdx = (curIdx + 1) % arr.length;
        } else {
          nextIdx = (curIdx - 1 + arr.length) % arr.length;
        }
        arr[nextIdx]?.focus();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [onOpenSettings, onQuit]);

  const iconTheme: AppThemeId = syncIcon ? theme : 'apple_monochrome';
  const tiles: { id: string; sfName: string; title: string; sub: string; key: string }[] = [
    {
      id: 'capture',
      sfName: 'crop',
      title: t(lang, '截图与贴图', 'Capture & Pin'),
      sub: t(lang, '选区 · 窗口吸附 · Pin', 'Area · Snap · Pin'),
      key: customHotkeys.captureArea || 'Ctrl+Shift+A',
    },
    {
      id: 'ocr',
      sfName: 'text.viewfinder',
      title: t(lang, 'OCR 与翻译', 'OCR & Translate'),
      sub: t(lang, '本地识字 · 双栏问答', 'Offline OCR · Split AI'),
      key: customHotkeys.ocrArea || 'Ctrl+Shift+O',
    },
    {
      id: 'recorder',
      sfName: 'record.circle',
      title: t(lang, '屏幕录制', 'Screen Record'),
      sub: t(lang, '区域 / 全屏 · 剪辑导出', 'Region · Trim · GIF/MP4'),
      key: customHotkeys.recordScreen || 'Ctrl+Shift+R',
    },
    {
      id: 'clipboard',
      sfName: 'clipboard',
      title: t(lang, '超级剪贴板', 'Super Clipboard'),
      sub: t(lang, '历史记忆 · 图内 OCR', 'FTS5 · Image OCR'),
      key: customHotkeys.clipboardHistory || 'Ctrl+Shift+V',
    },
  ];

  return (
    <div
      ref={rootRef}
      tabIndex={-1}
      className="sm-win"
      style={{
        width: '100%',
        height: '100%',
        outline: 'none',
        padding: 11,
        borderRadius: 'var(--sm-radius-window)',
        background: 'var(--sm-menubar-bg)',
        backgroundImage: 'var(--sm-sheen)',
        display: 'flex',
        flexDirection: 'column',
        gap: 8,
        boxSizing: 'border-box',
        overflow: 'hidden',
      }}
    >
      {/* 1. Brand header + 22px status pill */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexShrink: 0 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 7 }}>
          <div style={{ width: 20, height: 20, borderRadius: 'var(--sm-radius-sm)', overflow: 'hidden', lineHeight: 0 }}>
            <BrandLogo theme={iconTheme} style={logo} size={20} />
          </div>
          <span style={{ fontSize: 'var(--sm-font-title)', fontWeight: 700, color: 'var(--sm-text-primary)' }}>
            ScreenMind
          </span>
        </div>
        <button
          type="button"
          onClick={() => onOpenSettings(hotkeyConflictCount > 0 ? 'hotkeys' : 'permissions')}
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: 5,
            padding: '0 8px',
            height: 22,
            borderRadius: 'var(--sm-radius-pill)',
            background: 'var(--sm-card-surface)',
            border: '1px solid var(--sm-border-card)',
            fontSize: 10.5,
            fontWeight: 500,
            color: 'var(--sm-text-secondary)',
            cursor: 'pointer',
          }}
        >
          <span
            style={{
              width: 6,
              height: 6,
              borderRadius: '50%',
              background:
                hotkeyConflictCount > 0
                  ? 'var(--sm-status-warning)'
                  : ready
                    ? 'var(--sm-status-success)'
                    : 'var(--sm-status-danger)',
            }}
          />
          {hotkeyConflictCount > 0
            ? t(lang, `${hotkeyConflictCount} 项热键冲突`, `${hotkeyConflictCount} Conflict`)
            : ready
              ? t(lang, '权限已就绪', 'Ready')
              : t(lang, '待授权', 'Setup Needed')}
        </button>
      </div>

      {/* 1b. Live Active Recording Banner (r=9px) */}
      {isRecording && (
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            gap: 8,
            padding: '7px 10px',
            borderRadius: 'var(--sm-radius-control-lg)',
            background: 'var(--sm-card-surface)',
            border: '1px solid color-mix(in srgb, var(--sm-accent) 48%, transparent)',
            flexShrink: 0,
          }}
        >
          <span
            style={{
              width: 8,
              height: 8,
              borderRadius: '50%',
              background: isRecordingPaused ? 'var(--sm-status-warning)' : 'var(--sm-accent)',
              flexShrink: 0,
            }}
          />
          <div style={{ flex: 1, lineHeight: 1.2 }}>
            <div style={{ fontSize: 11.5, fontWeight: 600 }}>
              {isRecordingPaused ? t(lang, '录屏已暂停', 'Paused') : t(lang, '录屏中', 'Recording')}
            </div>
            <div className="tabular" style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-secondary)' }}>
              {formatElapsed(recordingElapsedSecs)}
            </div>
          </div>
          <button
            type="button"
            className="sm-btn-24"
            style={{ borderRadius: 'var(--sm-radius-sm)', background: 'var(--sm-control-fill)' }}
            aria-label={isRecordingPaused ? 'Resume' : 'Pause'}
            onClick={() => onTogglePauseRecording?.()}
          >
            <SfIcon name={isRecordingPaused ? 'play.fill' : 'pause.fill'} pt={11} />
          </button>
          <button
            type="button"
            onClick={() => onStopRecording?.()}
            style={{
              height: 24,
              padding: '0 9px',
              borderRadius: 'var(--sm-radius-sm)',
              border: 0,
              background: 'var(--sm-accent)',
              color: 'var(--sm-accent-fg)',
              fontSize: 11,
              fontWeight: 600,
              cursor: 'pointer',
            }}
          >
            {t(lang, '停止', 'Stop')}
          </button>
        </div>
      )}

      {/* 2. 2×2 Core Workflow Tiles (pad 9px · r=10 · 24×24 r=6.5 chip) */}
      <div style={{ display: 'grid', gridTemplateColumns: 'minmax(0, 1fr) minmax(0, 1fr)', gap: 7, flexShrink: 0 }}>
        {tiles.map((tile) => (
          <button
            key={tile.id}
            type="button"
            className="sm-popover-tile"
            onClick={() => onOpenWindow(tile.id)}
            style={{
              padding: 9,
              borderRadius: 'var(--sm-radius-control-lg)',
              textAlign: 'left',
              display: 'flex',
              flexDirection: 'column',
              gap: 5,
              minWidth: 0,
              overflow: 'hidden',
            }}
          >
            <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 4, minWidth: 0 }}>
              <span
                className="sm-tile-icon"
                style={{
                  width: 24,
                  height: 24,
                  borderRadius: 'var(--sm-radius-menu-item)',
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  flexShrink: 0,
                }}
              >
                <SfIcon name={tile.sfName} pt={12} />
              </span>
              <span
                className="tabular"
                style={{
                  fontSize: 9.2,
                  fontFamily: 'var(--font-mono)',
                  color: 'var(--sm-text-tertiary)',
                  whiteSpace: 'nowrap',
                  flexShrink: 0,
                }}
              >
                {tile.key}
              </span>
            </div>
            <div style={{ minWidth: 0 }}>
              <div style={{ fontSize: 12.2, fontWeight: 600, lineHeight: 1.22, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                {tile.title}
              </div>
              <div
                style={{
                  fontSize: 10.2,
                  color: 'var(--sm-text-secondary)',
                  marginTop: 2,
                  lineHeight: 1.22,
                  whiteSpace: 'nowrap',
                  overflow: 'hidden',
                  textOverflow: 'ellipsis',
                }}
              >
                {tile.sub}
              </div>
            </div>
          </button>
        ))}
      </div>

      {/* 3. Hero Strip: Ask AI on Active Window (pad 8×10 · 26×26 r=7 chip) */}
      <button
        type="button"
        className="sm-popover-tile"
        onClick={() => onOpenWindow('active-ai')}
        style={{
          padding: '8px 10px',
          borderRadius: 'var(--sm-radius-control-lg)',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 8,
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 9, minWidth: 0 }}>
          <span
            className="sm-tile-icon"
            style={{
              width: 26,
              height: 26,
              borderRadius: 'var(--sm-radius-menu-item)',
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              flexShrink: 0,
            }}
          >
            <SfIcon name="macwindow" pt={12.5} />
          </span>
          <div style={{ textAlign: 'left', minWidth: 0, display: 'flex', flexDirection: 'column', gap: 1.5 }}>
            <div style={{ fontSize: 12.2, fontWeight: 600, lineHeight: 1.2 }}>
              {t(lang, '抓当前窗口问 AI', 'Ask AI on Window')}
            </div>
            <div
              style={{
                fontSize: 10.5,
                color: 'var(--sm-text-secondary)',
                lineHeight: 1.2,
                whiteSpace: 'nowrap',
                overflow: 'hidden',
                textOverflow: 'ellipsis',
              }}
            >
              {activeWindowTitle || t(lang, '桌面', 'Desktop')}
            </div>
          </div>
        </div>
        <span className="tabular" style={{ fontSize: 10.2, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)', flexShrink: 0 }}>
          {customHotkeys.askActiveWindow || 'Ctrl+Alt+A'}
        </span>
      </button>

      {/* 4. Three Utility Pills (padV 5px · r=8 · 22×22 icon box) */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0, 1fr))', gap: 6, flexShrink: 0 }}>
        {(
          [
            {
              id: 'pins',
              sfName: pinCount > 0 && !pinsVisible ? 'pin.slash' : 'pin',
              label:
                pinCount > 0 && !pinsVisible
                  ? t(lang, `已隐藏 (${pinCount})`, `Hidden (${pinCount})`)
                  : t(lang, `贴图 (${pinCount})`, `Pins (${pinCount})`),
              active: pinCount > 0 && pinsVisible,
            },
            { id: 'repeat', sfName: 'arrow.counterclockwise', label: t(lang, '重复选区', 'Repeat'), active: false },
            { id: 'picker', sfName: 'eyedropper', label: t(lang, '屏幕取色', 'Color'), active: false },
          ]
        ).map((p) => (
          <button
            key={p.id}
            type="button"
            className="sm-popover-tile"
            data-active={p.active ? 'true' : 'false'}
            onClick={() => onOpenWindow(p.id)}
            style={{
              padding: '5px 4px',
              borderRadius: 'var(--sm-radius-control-lg)',
              display: 'flex',
              flexDirection: 'column',
              alignItems: 'center',
              gap: 3,
              fontSize: 10.5,
              fontWeight: p.active ? 600 : 500,
              lineHeight: 1.2,
            }}
          >
            <span style={{ width: 22, height: 22, display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}>
              <SfIcon name={p.sfName} pt={11.5} />
            </span>
            <span>{p.label}</span>
          </button>
        ))}
      </div>

      {/* 4b. Click-Through Pins Recovery Bar */}
      {clickThroughCount > 0 && (
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            justifyContent: 'space-between',
            padding: '6px 10px',
            borderRadius: 'var(--sm-radius-control-lg)',
            background: 'var(--sm-card-surface)',
            border: '1px solid var(--sm-border-card)',
            fontSize: 11.2,
            flexShrink: 0,
          }}
        >
          <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontWeight: 500 }}>
            <SfIcon name="cursorarrow.click" pt={11} />
            {t(lang, `穿透贴图 (${clickThroughCount})`, `Click-Through (${clickThroughCount})`)}
          </span>
          <button
            type="button"
            onClick={() => onExitClickThrough?.()}
            style={{
              border: 0,
              background: 'none',
              color: 'var(--sm-accent-ink)',
              fontWeight: 600,
              fontSize: 10.5,
              cursor: 'pointer',
              padding: 0,
            }}
          >
            {t(lang, '退出穿透', 'Exit')}
          </button>
        </div>
      )}

      <div className="sm-hdiv" style={{ flexShrink: 0 }} />

      {/* 5. Minimal Footer (always anchored and visible at bottom) */}
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 2px',
          fontSize: 11.8,
          fontWeight: 500,
          color: 'var(--sm-text-secondary)',
          flexShrink: 0,
        }}
      >
        <button
          type="button"
          onClick={() => onOpenSettings('appearance')}
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: 5,
            border: 0,
            background: 'none',
            color: 'inherit',
            cursor: 'pointer',
            padding: 0,
            fontSize: 11.8,
            fontWeight: 500,
          }}
        >
          <SfIcon name="gearshape" pt={11.5} />
          <span>{t(lang, '偏好设置…', 'Settings…')}</span>
          <span className="sm-kbd" style={{ color: 'var(--sm-text-tertiary)' }}>Ctrl+,</span>
        </button>
        <button
          type="button"
          onClick={() => onQuit?.()}
          style={{
            display: 'inline-flex',
            alignItems: 'center',
            gap: 4,
            border: 0,
            background: 'none',
            color: 'inherit',
            cursor: 'pointer',
            padding: 0,
            fontSize: 11.8,
            fontWeight: 500,
          }}
        >
          <span>{t(lang, '退出', 'Quit')}</span>
          <span className="sm-kbd" style={{ color: 'var(--sm-text-tertiary)' }}>Ctrl+Q</span>
        </button>
      </div>
    </div>
  );
};
