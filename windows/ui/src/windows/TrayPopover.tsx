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
}) => {
  const iconTheme: AppThemeId = syncIcon ? theme : 'apple_monochrome';
  const tiles = [
    { id: 'capture', icon: Crop, title: t(lang, '截图与贴图', 'Capture & Pin'), sub: t(lang, '选区 · 吸附 · Pin', 'Area · Snap · Pin'), key: 'Ctrl+Shift+A' },
    { id: 'ocr', icon: ScanText, title: t(lang, 'OCR 与翻译', 'OCR & Translate'), sub: t(lang, '本地识字 · 双栏问答', 'Offline OCR · Split AI'), key: 'Ctrl+Shift+O' },
    { id: 'recorder', icon: Video, title: t(lang, '屏幕录制', 'Screen Record'), sub: t(lang, '区域/全屏 · 剪辑', 'Region · Trim · GIF'), key: 'Ctrl+Shift+R' },
    { id: 'clipboard', icon: Clipboard, title: t(lang, '超级剪贴板', 'Super Clipboard'), sub: t(lang, 'FTS5 · 图内 OCR', 'FTS5 · Image OCR'), key: 'Ctrl+Shift+V' },
  ];

  return (
    <div
      style={{
        width: 312,
        padding: 11,
        borderRadius: 12,
        background: 'var(--sm-bg-window)',
        backdropFilter: 'var(--sm-backdrop)',
        border: 'var(--sm-rim-width) solid var(--sm-border-outer)',
        display: 'flex',
        flexDirection: 'column',
        gap: 9,
        textShadow: 'var(--sm-text-shadow)',
      }}
    >
      {/* Header */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 7 }}>
          <BrandLogo theme={iconTheme} style={logo} size={20} />
          <span style={{ fontSize: 13, fontWeight: 700 }}>ScreenMind</span>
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
              ? t(lang, '系统就绪', 'Ready')
              : t(lang, '待配置', 'Setup Needed')}
        </button>
      </div>

      {/* 2x2 Core Tiles */}
      <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 7 }}>
        {tiles.map((tile) => {
          const Icon = tile.icon;
          return (
            <button
              key={tile.id}
              type="button"
              onClick={() => onOpenWindow(tile.id)}
              style={{
                padding: 10,
                borderRadius: 10,
                border: '1px solid var(--sm-border-card)',
                background: 'var(--sm-card-surface)',
                textAlign: 'left',
                cursor: 'pointer',
                display: 'flex',
                flexDirection: 'column',
                gap: 6,
                color: 'var(--sm-text-primary)',
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
                <span
                  style={{
                    width: 24,
                    height: 24,
                    borderRadius: 6,
                    display: 'inline-flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    background: 'var(--sm-control-fill)',
                  }}
                >
                  <Icon size={13} />
                </span>
                <span style={{ fontSize: 9.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)' }}>
                  {tile.key.replace('Ctrl+Shift+', '⌃⇧')}
                </span>
              </div>
              <div>
                <div style={{ fontSize: 12.2, fontWeight: 600 }}>{tile.title}</div>
                <div style={{ fontSize: 10.2, color: 'var(--sm-text-secondary)', marginTop: 1 }}>{tile.sub}</div>
              </div>
            </button>
          );
        })}
      </div>

      {/* Hero Strip */}
      <button
        type="button"
        onClick={() => onOpenWindow('active-ai')}
        style={{
          padding: '9px 11px',
          borderRadius: 10,
          border: '1px solid var(--sm-border-card)',
          background: 'var(--sm-card-surface)',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          cursor: 'pointer',
          color: 'var(--sm-text-primary)',
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 9 }}>
          <Monitor size={15} />
          <div style={{ textAlign: 'left' }}>
            <div style={{ fontSize: 12.5, fontWeight: 600 }}>{t(lang, '抓当前窗口问 AI', 'Ask AI on Window')}</div>
            <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)' }}>{t(lang, '桌面', 'Desktop')}</div>
          </div>
        </div>
        <span style={{ fontSize: 10, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)' }}>
          Ctrl+Alt+A
        </span>
      </button>

      {/* 3 Atomic Pills */}
      <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gap: 6 }}>
        {[
          { id: 'pins', icon: Pin, label: t(lang, `贴图 (${pinCount})`, `Pins (${pinCount})`) },
          { id: 'repeat', icon: RotateCcw, label: t(lang, '重复选区', 'Repeat') },
          { id: 'picker', icon: Pipette, label: t(lang, '屏幕取色', 'Color') },
        ].map((p) => {
          const Icon = p.icon;
          return (
            <button
              key={p.id}
              type="button"
              onClick={() => onOpenWindow(p.id)}
              style={{
                padding: '7px 4px',
                borderRadius: 8,
                border: '1px solid var(--sm-border-card)',
                background: 'var(--sm-card-surface)',
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                gap: 4,
                fontSize: 10.5,
                cursor: 'pointer',
                color: 'var(--sm-text-primary)',
              }}
            >
              <Icon size={12.5} />
              <span>{p.label}</span>
            </button>
          );
        })}
      </div>

      <div style={{ height: 1, background: 'var(--sm-border-subtle)' }} />

      {/* Footer */}
      <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 11.5, color: 'var(--sm-text-secondary)' }}>
        <button
          type="button"
          onClick={() => onOpenSettings('appearance')}
          style={{ display: 'inline-flex', alignItems: 'center', gap: 5, border: 0, background: 'none', color: 'inherit', cursor: 'pointer' }}
        >
          <Settings size={12} />
          <span>{t(lang, '偏好设置…', 'Settings…')}</span>
          <span style={{ fontSize: 10, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)' }}>Ctrl+,</span>
        </button>
        <span style={{ fontSize: 11 }}>{t(lang, '退出 Ctrl+Q', 'Quit Ctrl+Q')}</span>
      </div>
    </div>
  );
};
