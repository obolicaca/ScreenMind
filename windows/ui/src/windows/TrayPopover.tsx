import React from 'react';
import {
  Clipboard,
  Crop,
  Monitor,
  Pin,
  Pipette,
  RotateCcw,
  ScanText,
  Settings,
  Video,
} from 'lucide-react';
import { BrandLogo } from '../shared/BrandLogo';
import { t } from '../shared/i18n';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';

/** Exact 1:1 port of macOS `MenuBarPopoverView.swift` (312pt Control Center popover). */
export const TrayPopover: React.FC<{
  theme: AppThemeId;
  logo: AppLogoStyleId;
  lang: AppLanguageId;
  syncIcon: boolean;
  ready: boolean;
  pinCount: number;
  hotkeyConflictCount: number;
  onOpenWindow: (win: string) => void;
  onOpenSettings: (tab?: string) => void;
  onQuit?: () => void;
}> = ({
  theme,
  logo,
  lang,
  syncIcon,
  ready,
  pinCount,
  hotkeyConflictCount,
  onOpenWindow,
  onOpenSettings,
  onQuit,
}) => {
  const iconTheme: AppThemeId = syncIcon ? theme : 'apple_monochrome';
  const tiles = [
    {
      id: 'capture',
      icon: Crop,
      title: t(lang, '截图与贴图', 'Capture & Pin'),
      sub: t(lang, '选区 · 窗口吸附 · Pin', 'Area · Snap · Pin'),
      key: '⌃⇧A',
    },
    {
      id: 'ocr',
      icon: ScanText,
      title: t(lang, 'OCR 与翻译', 'OCR & Translate'),
      sub: t(lang, '本地识字 · 双栏问答', 'Offline OCR · Split AI'),
      key: '⌃⇧O',
    },
    {
      id: 'recorder',
      icon: Video,
      title: t(lang, '屏幕录制', 'Screen Record'),
      sub: t(lang, '区域 / 全屏 · 剪辑导出', 'Region · Trim · GIF/MP4'),
      key: '⌃⇧R',
    },
    {
      id: 'clipboard',
      icon: Clipboard,
      title: t(lang, '超级剪贴板', 'Super Clipboard'),
      sub: t(lang, '历史记忆 · 图内 OCR', 'FTS5 · Image OCR'),
      key: '⌃⇧V',
    },
  ];

  return (
    <div
      style={{
        width: '100%',
        maxWidth: 312,
        padding: 11,
        borderRadius: 12,
        background: 'var(--sm-bg-canvas)',
        backdropFilter: 'var(--sm-backdrop)',
        border: 'var(--sm-rim-width) solid var(--sm-border-outer)',
        display: 'flex',
        flexDirection: 'column',
        gap: 9,
        textShadow: 'var(--sm-text-shadow)',
        boxSizing: 'border-box',
      }}
    >
      {/* 1. Brand header + live permission pill */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 7 }}>
          <BrandLogo theme={iconTheme} style={logo} size={20} />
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

      {/* 2. 2×2 Core Workflow Tiles */}
      <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 7 }}>
        {tiles.map((tile) => {
          const Icon = tile.icon;
          return (
            <button
              key={tile.id}
              type="button"
              className="sm-popover-tile"
              onClick={() => onOpenWindow(tile.id)}
              style={{
                padding: 9,
                borderRadius: 10,
                textAlign: 'left',
                display: 'flex',
                flexDirection: 'column',
                gap: 5,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <span
                  className="sm-tile-icon"
                  style={{
                    width: 24,
                    height: 24,
                    borderRadius: 6.5,
                    display: 'inline-flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                  }}
                >
                  <Icon size={12.5} strokeWidth={2} />
                </span>
                <span style={{ fontSize: 10, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)' }}>
                  {tile.key}
                </span>
              </div>
              <div style={{ marginTop: 1 }}>
                <div style={{ fontSize: 12.2, fontWeight: 600, lineHeight: 1.25 }}>{tile.title}</div>
                <div style={{ fontSize: 10.2, color: 'var(--sm-text-secondary)', marginTop: 2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                  {tile.sub}
                </div>
              </div>
            </button>
          );
        })}
      </div>

      {/* 3. Signature Hero Strip: Ask AI on Active Window */}
      <button
        type="button"
        className="sm-popover-tile"
        onClick={() => onOpenWindow('active-ai')}
        style={{
          padding: '8px 10px',
          borderRadius: 10,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 9,
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 9, minWidth: 0 }}>
          <span
            className="sm-tile-icon"
            style={{
              width: 26,
              height: 26,
              borderRadius: 7,
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              flexShrink: 0,
            }}
          >
            <Monitor size={13} strokeWidth={2} />
          </span>
          <div style={{ textAlign: 'left', minWidth: 0 }}>
            <div style={{ fontSize: 12.2, fontWeight: 600, lineHeight: 1.25 }}>
              {t(lang, '抓当前窗口问 AI', 'Ask AI on Window')}
            </div>
            <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)', marginTop: 1 }}>
              {t(lang, '桌面', 'Desktop')}
            </div>
          </div>
        </div>
        <span style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)', flexShrink: 0 }}>
          ⌃⌥A
        </span>
      </button>

      {/* 4. Three Atomic Utility Pills */}
      <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 6 }}>
        {[
          { id: 'pins', icon: Pin, label: t(lang, `贴图 (${pinCount})`, `Pins (${pinCount})`), active: pinCount > 0 },
          { id: 'repeat', icon: RotateCcw, label: t(lang, '重复选区', 'Repeat'), active: false },
          { id: 'picker', icon: Pipette, label: t(lang, '屏幕取色', 'Color'), active: false },
        ].map((p) => {
          const Icon = p.icon;
          return (
            <button
              key={p.id}
              type="button"
              className="sm-popover-tile"
              data-active={p.active ? 'true' : 'false'}
              onClick={() => onOpenWindow(p.id)}
              style={{
                padding: '6px 4px',
                borderRadius: 8,
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                gap: 3,
                fontSize: 10.5,
                fontWeight: 500,
              }}
            >
              <Icon size={12} strokeWidth={1.9} />
              <span>{p.label}</span>
            </button>
          );
        })}
      </div>

      <div style={{ height: 1, background: 'var(--sm-border-subtle)' }} />

      {/* 5. Minimal Footer */}
      <div
        style={{
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 2px',
          fontSize: 11.8,
          fontWeight: 500,
          color: 'var(--sm-text-secondary)',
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
          <Settings size={12} />
          <span>{t(lang, '偏好设置…', 'Settings…')}</span>
          <span style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)' }}>
            Ctrl+,
          </span>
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
          <span style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)' }}>
            Ctrl+Q
          </span>
        </button>
      </div>
    </div>
  );
};
