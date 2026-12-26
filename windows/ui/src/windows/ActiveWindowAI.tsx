import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { WindowBrandBadge } from '../shared/BrandLogo';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { SLASH_COMMANDS, t } from '../shared/i18n';
import { emitToast } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 04:
 * 440×370..560 Active Window Floating AI Card with 40px titlebar, accentInk `macwindow`,
 * `展开至双栏问答` + `arrow.up.right`, 72×44 capture thumbnail, single-row horizontal 4 quick prompt cards,
 * and disabled copy button in empty state.
 */
export const ActiveWindowAI: React.FC<{
  lang: AppLanguageId;
  theme?: AppThemeId;
  logo?: AppLogoStyleId;
  onExpandToSplit: () => void;
}> = ({ lang, theme = 'mist_frosted', logo = 's_flow_flame', onExpandToSplit }) => {
  const [windowTitle, setWindowTitle] = useState('Active Window');
  const [thumbPath, setThumbPath] = useState<string | null>(null);
  const [ocrText, setOcrText] = useState('');
  const [prompt, setPrompt] = useState('');
  const [reply, setReply] = useState('');
  const [status, setStatus] = useState('');
  const ime = useImeGuard();

  useEffect(() => {
    safeInvoke<{ path: string; title: string; ocrText: string }>(
      'get_last_active_window_payload',
    ).then((initial) => {
      if (!initial) return;
      setThumbPath(initial.path || null);
      setWindowTitle(initial.title || 'Active Window');
      setOcrText(initial.ocrText || '');
    });
    let unlisten: (() => void) | undefined;
    safeListen<{ path: string; title: string; ocrText: string }>(
      'screenmind://active-window-ready',
      (data) => {
        setThumbPath(data.path || null);
        setWindowTitle(data.title || 'Active Window');
        setOcrText(data.ocrText || '');
      },
    ).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  const handleCaptureAndAsk = async (override?: string) => {
    const q = (override ?? prompt).trim();
    setStatus(t(lang, '正在捕获前景窗口并执行离线 OCR…', 'Capturing active window & running offline OCR…'));
    const cap = await safeInvoke<{ path: string; title?: string | null }>('capture_frontmost_window');
    if (cap) {
      setThumbPath(cap.path);
      if (cap.title) setWindowTitle(cap.title);
      const ocr = await safeInvoke<{ text: string }>('run_ocr_on_file', { path: cap.path });
      if (ocr?.text) setOcrText(ocr.text);
      setStatus('');
      if (q) {
        setReply(t(lang, `已结合「${cap.title || windowTitle}」画面与 OCR 上下文提交：${q}`, `Submitted with "${cap.title || windowTitle}" context: ${q}`));
        setPrompt('');
      }
      return;
    }
    setStatus('');
    if (q) {
      setReply(t(lang, `已针对「${windowTitle}」发起提问：${q}`, `Asked about "${windowTitle}": ${q}`));
      setPrompt('');
    }
  };

  const thumbUrl = thumbPath && isTauriRuntime() ? convertFileSrc(thumbPath) : null;

  return (
    <div
      className="sm-win"
      style={{
        width: '100%',
        maxWidth: 440,
        height: '100%',
        borderRadius: 8,
        display: 'flex',
        flexDirection: 'column',
        overflow: 'hidden',
      }}
    >
      {/* 40px Draggable Titlebar */}
      <div
        data-tauri-drag-region
        onMouseDown={(e) => {
          if ((e.target as HTMLElement).closest('button')) return;
          if (isTauriRuntime()) getCurrentWindow().startDragging().catch(() => {});
        }}
        style={{
          height: 40,
          padding: '0 12px',
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          gap: 8,
          background: 'var(--sm-titlebar-bg)',
          borderBottom: '1px solid var(--sm-border-subtle)',
          flexShrink: 0,
          cursor: 'move',
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 7, minWidth: 0 }}>
          <WindowBrandBadge theme={theme} logo={logo} size={18} />
          <strong style={{ fontSize: 12.4, fontWeight: 600, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
            {windowTitle}
          </strong>
        </div>
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 5, flexShrink: 0 }}>
          <button
            type="button"
            onClick={() => {
              safeInvoke('expand_active_ai_to_split', {
                payload: {
                  imagePath: thumbPath,
                  ocrText,
                  prompt: prompt || null,
                  messages: reply ? [{ role: 'assistant', text: reply }] : [],
                },
              });
              onExpandToSplit();
            }}
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 3,
              padding: '4px 8px',
              borderRadius: 7,
              background: 'var(--sm-control-fill)',
              border: '1px solid var(--sm-border-card)',
              fontSize: 11.2,
              fontWeight: 500,
              color: 'var(--sm-text-primary)',
              whiteSpace: 'nowrap',
              cursor: 'pointer',
            }}
          >
            {t(lang, '展开至双栏问答', 'Expand to Split')} <SfIcon name="arrow.up.right" pt={9.5} />
          </button>
          <button
            type="button"
            className="sm-btn-24"
            aria-label={t(lang, '关闭', 'Close')}
            onClick={() => isTauriRuntime() && getCurrentWindow().hide().catch(() => {})}
          >
            <SfIcon name="xmark" pt={11.5} />
          </button>
        </div>
      </div>

      {/* Captured Context Header (72×44 Thumbnail + Single-Row Horizontal 4 Quick Prompt Cards) */}
      <div style={{ padding: '9px 12px', borderBottom: '1px solid var(--sm-border-subtle)', background: 'var(--sm-pane-bg)', display: 'flex', flexDirection: 'column', gap: 8 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <div
            className="tabular"
            style={{
              width: 72,
              height: 44,
              borderRadius: 6,
              background: 'var(--sm-control-fill)',
              border: '1px solid var(--sm-border-card)',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              overflow: 'hidden',
              fontFamily: 'var(--font-mono)',
              fontSize: 9,
              color: 'var(--sm-text-secondary)',
              flexShrink: 0,
            }}
          >
            {thumbUrl ? (
              <img src={thumbUrl} alt="window-thumb" style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
            ) : (
              'WGC'
            )}
          </div>
          <div style={{ minWidth: 0 }}>
            <div className="tabular" style={{ fontSize: 11.2, fontWeight: 500 }}>
              {t(lang, '已静默捕获当前活动窗口', 'Captured active window')}
            </div>
            <div className="tabular" style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)', marginTop: 2 }}>
              {status ||
                t(
                  lang,
                  `离线 OCR 已同步提取 ${ocrText.length} 字符辅助理解`,
                  `Offline OCR extracted ${ocrText.length} chars for context`,
                )}
            </div>
          </div>
        </div>
        {/* Single-row horizontal quick prompt cards */}
        <div style={{ display: 'flex', gap: 6, overflowX: 'auto', paddingBottom: 1 }}>
          {SLASH_COMMANDS.map((c) => (
            <button
              key={c.cmd}
              type="button"
              onClick={() => handleCaptureAndAsk(c.body)}
              style={{
                display: 'inline-flex',
                alignItems: 'center',
                gap: 4,
                padding: '5px 8px',
                borderRadius: 7,
                background: 'var(--sm-card-surface)',
                border: '1px solid var(--sm-border-card)',
                fontSize: 11.2,
                fontWeight: 500,
                whiteSpace: 'nowrap',
                cursor: 'pointer',
                flexShrink: 0,
              }}
            >
              <SfIcon name={c.sfIcon} pt={10.5} />
              <span>{t(lang, c.labelZh, c.labelEn)}</span>
            </button>
          ))}
        </div>
      </div>

      {/* Conversation Body */}
      <div style={{ flex: 1, padding: '20px 12px 12px', overflowY: 'auto', fontSize: 12, lineHeight: 1.58, color: reply ? 'var(--sm-text-primary)' : 'var(--sm-text-secondary)', whiteSpace: 'pre-wrap' }}>
        {reply ||
          t(
            lang,
            `点击上方快捷指令或在下方直接提问关于「${windowTitle}」的任何问题。`,
            `Click a quick prompt above or ask anything about "${windowTitle}" below.`,
          )}
      </div>

      {/* Bottom Composer (disabled copy in empty state) */}
      <div style={{ borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-titlebar-bg)', display: 'flex', flexDirection: 'column', gap: 5 }}>
        <textarea
          value={prompt}
          {...ime.compositionProps}
          onChange={(e) => setPrompt(e.target.value)}
          onKeyDown={(e) => {
            if (ime.isComposing(e)) return;
            if (e.key === 'Enter' && !e.shiftKey) {
              e.preventDefault();
              handleCaptureAndAsk();
            }
          }}
          rows={2}
          placeholder={t(lang, '针对当前窗口提问…（↵ 发送，⇧↵ 换行）', 'Ask about this window… (↵ Send, ⇧↵ Newline)')}
          style={{
            resize: 'none',
            border: 0,
            background: 'transparent',
            color: 'var(--sm-text-primary)',
            fontSize: 12.6,
            minHeight: 24,
            padding: '7px 10px 0',
            outline: 'none',
          }}
        />
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 6, padding: '0 10px 8px' }}>
          <button
            type="button"
            className="sm-btn-26"
            disabled={!reply}
            data-sm-tip={t(lang, '复制最新回复', 'Copy Latest Reply')} aria-label={t(lang, '复制最新回复', 'Copy Latest Reply')}
            style={{ opacity: reply ? 1 : 0.36 }}
            onClick={() => {
              if (!reply) return;
              navigator.clipboard?.writeText(reply);
              emitToast(t(lang, '已复制回复', 'Copied reply'));
            }}
          >
            <CustomIcon name="copy_squares" size={12.5} />
          </button>
          <button
            type="button"
            className="sm-btn-26"
            data-sm-tip={t(lang, '语音输入', 'Voice')} aria-label={t(lang, '语音输入', 'Voice')}
            onClick={() => safeInvoke('start_voice_input', { silenceSecs: 2.5 })}
          >
            <SfIcon name="mic" pt={13} />
          </button>
          <button
            type="button"
            aria-label={t(lang, '提问', 'Ask')}
            className="sm-btn-26"
            style={{
              background: prompt.trim() ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
              color: prompt.trim() ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
              opacity: prompt.trim() ? 1 : 0.65,
            }}
            onClick={() => handleCaptureAndAsk()}
          >
            <SfIcon name="arrow.up" pt={12.2} />
          </button>
        </div>
      </div>
    </div>
  );
};
