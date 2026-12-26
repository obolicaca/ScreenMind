import React from 'react';
import { BrandLogo } from '../shared/BrandLogo';
import { SmIcon, type SmIconName } from '../shared/Icons';
import { t } from '../shared/i18n';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';

function formatElapsed(secs: number): string {
  const m = Math.floor(secs / 60);
  const s = secs % 60;
  return `${String(m).padStart(2, '0')}:${String(s).padStart(2, '0')}`;
}

/** Exact 1:1 port of `screenmind-ui-blueprint.html` Section 02 / macOS `MenuBarPopoverView.swift` (312px Control Center). */
export const TrayPopover: React.FC<{
  theme: AppThemeId;
  logo: AppLogoStyleId;
  lang: AppLanguageId;
  syncIcon: boolean;
  ready: boolean;
  pinCount: number;
  clickThroughCount?: number;
  isRecording?: boolean;
  isRecordingPaused?: boolean;
  recordingElapsedSecs?: number;
  activeWindowTitle?: string;
  hotkeyConflictCount: number;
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
  clickThroughCount = 0,
  isRecording = false,
  isRecordingPaused = false,
  recordingElapsedSecs = 0,
  activeWindowTitle,
  hotkeyConflictCount,
  onOpenWindow,
  onOpenSettings,
  onTogglePauseRecording,
  onStopRecording,
  onExitClickThrough,
  onQuit,
}) => {
  const iconTheme: AppThemeId = syncIcon ? theme : 'apple_monochrome';
  const tiles: { id: string; icon: SmIconName; title: string; sub: string; key: string }[] = [
    {
      id: 'capture',
      icon: 'crop',
      title: t(lang, '截图与贴图', 'Capture & Pin'),
      sub: t(lang, '选区 · 窗口吸附 · Pin', 'Area · Snap · Pin'),
      key: 'Ctrl+Shift+A',
    },
    {
      id: 'ocr',
      icon: 'ocr',
      title: t(lang, 'OCR 与翻译', 'OCR & Translate'),
      sub: t(lang, '本地识字 · 双栏问答', 'Offline OCR · Split AI'),
      key: 'Ctrl+Shift+O',
    },
    {
      id: 'recorder',
      icon: 'record',
      title: t(lang, '屏幕录制', 'Screen Record'),
      sub: t(lang, '区域 / 全屏 · 剪辑导出', 'Region · Trim · GIF/MP4'),
      key: 'Ctrl+Shift+R',
    },
    {
      id: 'clipboard',
      icon: 'clipboard',
      title: t(lang, '超级剪贴板', 'Super Clipboard'),
      sub: t(lang, '历史记忆 · 图内 OCR', 'FTS5 · Image OCR'),
      key: 'Ctrl+Shift+V',
    },
  ];

  return (
    <div
      className="sm-win"
      style={{
        width: '100%',
        height: '100%',
        padding: '10px 11px',
        borderRadius: 12,
        display: 'flex',
        flexDirection: 'column',
        gap: 7,
        boxSizing: 'border-box',
        overflow: 'hidden',
      }}
    >
      {/* 1. Brand header + 22px status pill */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 7 }}>
          <div style={{ width: 20, height: 20, borderRadius: 5.5, overflow: 'hidden', lineHeight: 0 }}>
            <BrandLogo theme={iconTheme} style={logo} size={20} />
          </div>
          <span style={{ fontSize: 13, fontWeight: 700, color: 'var(--sm-text-primary)' }}>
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
            borderRadius: 999,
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
              width: 6.5,
              height: 6.5,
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
            borderRadius: 9,
            background: 'var(--sm-card-surface)',
            border: '1px solid color-mix(in srgb, var(--sm-accent) 48%, transparent)',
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
          <div style={{ flex: 1, lineHeight: 1.25 }}>
            <div style={{ fontSize: 11.5, fontWeight: 600 }}>
              {isRecordingPaused ? t(lang, '录屏已暂停', 'Paused') : t(lang, '录屏中', 'Recording')}
            </div>
            <div style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-secondary)' }}>
              {formatElapsed(recordingElapsedSecs)}
            </div>
          </div>
          <button
            type="button"
            className="sm-btn-24"
            style={{ background: 'var(--sm-control-fill)' }}
            aria-label={isRecordingPaused ? 'Resume' : 'Pause'}
            onClick={() => onTogglePauseRecording?.()}
          >
            <SmIcon name={isRecordingPaused ? 'play' : 'pause'} size={11} />
          </button>
          <button
            type="button"
            onClick={() => onStopRecording?.()}
            style={{
              height: 24,
              padding: '0 9px',
              borderRadius: 6,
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

      {/* 2. 2×2 Core Workflow Tiles (minmax(0,1fr) prevents right-edge clipping) */}
      <div style={{ display: 'grid', gridTemplateColumns: 'minmax(0, 1fr) minmax(0, 1fr)', gap: 7, flexShrink: 0 }}>
        {tiles.map((tile) => (
          <button
            key={tile.id}
            type="button"
            className="sm-popover-tile"
            onClick={() => onOpenWindow(tile.id)}
            style={{
              padding: '7px 9px',
              borderRadius: 10,
              textAlign: 'left',
              display: 'flex',
              flexDirection: 'column',
              gap: 4,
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
                  borderRadius: 7,
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  flexShrink: 0,
                }}
              >
                <SmIcon name={tile.icon} size={13.5} />
              </span>
              <span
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
              <div style={{ fontSize: 12, fontWeight: 600, lineHeight: 1.2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                {tile.title}
              </div>
              <div
                style={{
                  fontSize: 9.8,
                  color: 'var(--sm-text-secondary)',
                  marginTop: 2,
                  lineHeight: 1.2,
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

      {/* 3. Hero Strip: Ask AI on Active Window */}
      <button
        type="button"
        className="sm-popover-tile"
        onClick={() => onOpenWindow('active-ai')}
        style={{
          padding: '7px 10px',
          borderRadius: 10,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 8,
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 8, minWidth: 0 }}>
          <span
            className="sm-tile-icon"
            style={{
              width: 24,
              height: 24,
              borderRadius: 7,
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              flexShrink: 0,
            }}
          >
            <SmIcon name="window" size={13.5} />
          </span>
          <div style={{ textAlign: 'left', minWidth: 0 }}>
            <div style={{ fontSize: 12, fontWeight: 600, lineHeight: 1.2 }}>
              {t(lang, '抓当前窗口问 AI', 'Ask AI on Window')}
            </div>
            <div
              style={{
                fontSize: 10,
                color: 'var(--sm-text-secondary)',
                marginTop: 1.5,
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
        <span style={{ fontSize: 10, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)', flexShrink: 0 }}>
          Alt+Ctrl+A
        </span>
      </button>

      {/* 4. Three Utility Pills (gap=6px) */}
      <div style={{ display: 'grid', gridTemplateColumns: 'repeat(3, minmax(0, 1fr))', gap: 6, flexShrink: 0 }}>
        {(
          [
            { id: 'pins', icon: 'pin' as SmIconName, label: t(lang, `贴图 (${pinCount})`, `Pins (${pinCount})`), active: pinCount > 0 },
            { id: 'repeat', icon: 'repeat' as SmIconName, label: t(lang, '重复选区', 'Repeat'), active: false },
            { id: 'picker', icon: 'eyedropper' as SmIconName, label: t(lang, '屏幕取色', 'Color'), active: false },
          ]
        ).map((p) => (
          <button
            key={p.id}
            type="button"
            className="sm-popover-tile"
            data-active={p.active ? 'true' : 'false'}
            onClick={() => onOpenWindow(p.id)}
            style={{
              padding: '6px 4px',
              borderRadius: 9,
              display: 'flex',
              flexDirection: 'column',
              alignItems: 'center',
              gap: 2.5,
              fontSize: 10.5,
              fontWeight: p.active ? 600 : 500,
              lineHeight: 1.2,
            }}
          >
            <SmIcon name={p.icon} size={13} />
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
            borderRadius: 8,
            background: 'var(--sm-card-surface)',
            border: '1px solid var(--sm-border-card)',
            fontSize: 11,
          }}
        >
          <span>{t(lang, `穿透贴图 (${clickThroughCount})`, `Click-Through (${clickThroughCount})`)}</span>
          <button
            type="button"
            onClick={() => onExitClickThrough?.()}
            style={{
              border: 0,
              background: 'none',
              color: 'var(--sm-accent-ink)',
              fontWeight: 600,
              fontSize: 11,
              cursor: 'pointer',
              padding: 0,
            }}
          >
            {t(lang, '退出穿透', 'Exit')}
          </button>
        </div>
      )}

      <div className="sm-hdiv" style={{ marginTop: 'auto', flexShrink: 0 }} />

      {/* 5. Minimal Footer (always anchored and visible at bottom) */}
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '2px 2px 0',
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
          <SmIcon name="gear" size={12} />
          <span>{t(lang, '偏好设置…', 'Settings…')}</span>
          <span className="sm-kbd">Ctrl+,</span>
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
          <span className="sm-kbd">Ctrl+Q</span>
        </button>
      </div>
    </div>
  );
};
