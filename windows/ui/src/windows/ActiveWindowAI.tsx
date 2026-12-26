import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { SmIcon } from '../shared/Icons';
import { SLASH_COMMANDS, t } from '../shared/i18n';
import { emitToast } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

/**
 * Exact 1:1 port of `screenmind-ui-blueprint.html` Section 04:
 * 440×370..560 Active Window Floating AI Card with 40px titlebar, 78×48 capture thumbnail,
 * offline OCR char counter, 4 quick prompt pills, IME-safe composer, and lossless expansion to Split View.
 */
export const ActiveWindowAI: React.FC<{
  lang: AppLanguageId;
  onExpandToSplit: () => void;
}> = ({ lang, onExpandToSplit }) => {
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
        borderRadius: 12,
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
          background: 'var(--sm-chrome-tint)',
          borderBottom: '1px solid var(--sm-border-subtle)',
          flexShrink: 0,
          cursor: 'move',
        }}
      >
        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: 12.5, fontWeight: 600, minWidth: 0, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
          <SmIcon name="window" size={13} />
          <span>{windowTitle}</span>
        </span>
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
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
              padding: '4px 8px',
              borderRadius: 6.5,
              border: 0,
              background: 'var(--sm-control-fill)',
              color: 'var(--sm-text-primary)',
              fontSize: 11.2,
              fontWeight: 500,
              whiteSpace: 'nowrap',
              cursor: 'pointer',
            }}
          >
            {t(lang, '展开至双栏问答', 'Split View')} ↗
          </button>
          <button
            type="button"
            className="sm-btn-24"
            aria-label={t(lang, '关闭', 'Close')}
            onClick={() => isTauriRuntime() && getCurrentWindow().hide().catch(() => {})}
          >
            <SmIcon name="x" size={12} />
          </button>
        </div>
      </div>

      {/* Captured Context Header (78×48 Thumbnail + 4 Quick Prompt Pills) */}
      <div style={{ padding: '10px 12px', borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 8 }}>
        <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
          <div
            style={{
              width: 78,
              height: 48,
              borderRadius: 6,
              background: 'var(--sm-code-block)',
              border: '1px solid var(--sm-border-card)',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              overflow: 'hidden',
              fontFamily: 'var(--font-mono)',
              fontSize: 9.5,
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
            <div style={{ fontSize: 12, fontWeight: 600 }}>
              {t(lang, '已静默捕获当前活动窗口', 'Captured active window silently')}
            </div>
            <div style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>
              {status ||
                t(
                  lang,
                  `离线 OCR 已同步提取 ${ocrText.length} 字符辅助理解`,
                  `Offline OCR extracted ${ocrText.length} chars for context`,
                )}
            </div>
          </div>
        </div>
        <div style={{ display: 'flex', flexWrap: 'wrap', gap: 6 }}>
          {SLASH_COMMANDS.map((c) => (
            <button
              key={c.cmd}
              type="button"
              className="sm-badge sm-badge-muted"
              style={{ cursor: 'pointer' }}
              onClick={() => handleCaptureAndAsk(c.body)}
            >
              {t(lang, c.labelZh, c.labelEn)}
            </button>
          ))}
        </div>
      </div>

      {/* Conversation Body */}
      <div style={{ flex: 1, padding: 12, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 8 }}>
        <div style={{ fontSize: 12.2, color: reply ? 'var(--sm-text-primary)' : 'var(--sm-text-secondary)', lineHeight: 1.6, whiteSpace: 'pre-wrap' }}>
          {reply ||
            t(
              lang,
              `点击上方快捷指令或在下方直接提问关于「${windowTitle}」的任何问题。`,
              `Pick a quick prompt above or ask anything about "${windowTitle}" below.`,
            )}
        </div>
      </div>

      {/* Bottom Composer */}
      <div
        style={{
          padding: '10px 12px',
          borderTop: '1px solid var(--sm-border-subtle)',
          display: 'flex',
          flexDirection: 'column',
          gap: 7,
          background: 'var(--sm-bg-pane-alt)',
        }}
      >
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
          placeholder={t(lang, '针对当前窗口提问…（↵ 发送，⇧↵ 换行）', 'Ask about this window… (↵ send, ⇧↵ newline)')}
          style={{
            resize: 'none',
            border: 0,
            background: 'transparent',
            color: 'var(--sm-text-primary)',
            fontSize: 12.2,
            outline: 'none',
          }}
        />
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 6 }}>
          <button
            type="button"
            className="sm-btn-26"
            style={{ background: 'var(--sm-control-fill)' }}
            onClick={() => {
              navigator.clipboard?.writeText(reply || ocrText);
              emitToast(t(lang, '已复制内容', 'Copied'));
            }}
          >
            <SmIcon name="copy" size={12} />
          </button>
          <button
            type="button"
            className="sm-btn-26"
            style={{ background: 'var(--sm-control-fill)' }}
            onClick={() => safeInvoke('start_voice_input', { silenceSecs: 2.5 })}
          >
            <SmIcon name="mic" size={12} />
          </button>
          <button
            type="button"
            aria-label={t(lang, '提问', 'Ask')}
            className="sm-btn-26"
            style={{ background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)' }}
            onClick={() => handleCaptureAndAsk()}
          >
            <SmIcon name="up" size={12} />
          </button>
        </div>
      </div>
    </div>
  );
};
