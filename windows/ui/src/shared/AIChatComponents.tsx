import React from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { SfIcon } from './Icons';
import { t } from './i18n';
import { CompactPopover } from './Primitives';
import { isTauriRuntime, safeInvoke } from './tauriBridge';
import type { AppLanguageId } from './types';

export interface RecentClipboardSnippetItem {
  id: string;
  contentType: string;
  textContent?: string | null;
  ocrText?: string | null;
  mediaPath?: string | null;
  thumbPath?: string | null;
  sourceAppName: string;
  metaSummary: string;
}

export interface SharedMcpApprovalRequest {
  id: string;
  server: string;
  tool: string;
  argsJson: string;
}

export interface SharedCitationItem {
  idx: number;
  title: string;
  url: string;
}

/**
 * Unified collapsible Reasoning fold shared by OCRAISplitWindow & ActiveWindowAI.
 */
export const AIReasoningFold: React.FC<{
  lang: AppLanguageId;
  reasoning: string;
  reasoningSecs?: number;
  expanded: boolean;
  onToggle: () => void;
  fullWidth?: boolean;
}> = ({ lang, reasoning, reasoningSecs, expanded, onToggle, fullWidth = true }) => (
  <div>
    <button
      type="button"
      onClick={onToggle}
      style={{
        width: fullWidth ? '100%' : undefined,
        padding: fullWidth ? '6px 9px' : '4px 8px',
        borderRadius: 'var(--sm-radius-control)',
        border: 0,
        background: 'var(--sm-code-bg)',
        fontSize: 'var(--sm-font-caption)',
        fontWeight: 500,
        color: 'var(--sm-text-secondary)',
        display: fullWidth ? 'flex' : 'inline-flex',
        alignItems: 'center',
        gap: 5,
        cursor: 'pointer',
      }}
    >
      <SfIcon name={expanded ? 'chevron.down' : 'chevron.right'} pt={9.5} />
      <SfIcon name="brain" pt={11} />
      <span className="tabular">
        {reasoningSecs
          ? t(lang, `已思考 ${reasoningSecs.toFixed(1)}s（${reasoning.length} 字）`, `Thought for ${reasoningSecs.toFixed(1)}s`)
          : t(lang, `思考过程（${reasoning.length} 字）`, `Reasoning (${reasoning.length} chars)`)}
      </span>
    </button>
    {expanded && (
      <div
        style={{
          fontSize: 'var(--sm-font-caption)',
          color: 'var(--sm-text-secondary)',
          padding: '6px 9px 2px',
          lineHeight: 1.5,
          whiteSpace: 'pre-wrap',
        }}
      >
        {reasoning}
      </div>
    )}
  </div>
);

/**
 * Unified MCP Mutating Tool Write Approval Card shared by OCRAISplitWindow & ActiveWindowAI.
 */
export const AIMcpApprovalCard: React.FC<{
  lang: AppLanguageId;
  approval: SharedMcpApprovalRequest;
  onDecision: (decision: 'reject' | 'allow_session' | 'allow_once') => void | Promise<void>;
  testId?: string;
}> = ({ lang, approval, onDecision, testId }) => (
  <div
    data-testid={testId}
    style={{
      padding: '10px 11px',
      borderRadius: 'var(--sm-radius-control-lg)',
      background: 'var(--sm-card-surface)',
      border: '1.1px solid color-mix(in srgb, var(--sm-status-warning) 48%, transparent)',
      display: 'flex',
      flexDirection: 'column',
      gap: 7,
    }}
  >
    <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 'var(--sm-font-control)', fontWeight: 600 }}>
      <span style={{ color: 'var(--sm-status-warning)', display: 'inline-flex', flexShrink: 0 }}>
        <SfIcon name="exclamationmark.shield.fill" pt={13} />
      </span>
      <span>{t(lang, '确认执行写入工具', 'Approve Mutating Tool')}</span>
      <code
        className="tabular"
        style={{
          fontFamily: 'var(--font-mono)',
          fontSize: 'var(--sm-font-micro)',
          padding: '1px 6px',
          borderRadius: 'var(--sm-radius-xs)',
          background: 'var(--sm-accent-soft)',
          color: 'var(--sm-accent-ink)',
        }}
      >
        {approval.server}/{approval.tool}
      </code>
    </div>
    <pre
      style={{
        margin: 0,
        padding: '6px 8px',
        borderRadius: 'var(--sm-radius-sm)',
        background: 'var(--sm-control-fill)',
        border: '1px solid var(--sm-border-subtle)',
        fontFamily: 'var(--font-mono)',
        fontSize: 'var(--sm-font-micro)',
        color: 'var(--sm-text-secondary)',
        overflowX: 'auto',
      }}
    >
      {approval.argsJson}
    </pre>
    <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
      <button
        type="button"
        onClick={() => void onDecision('reject')}
        style={{
          height: 24,
          padding: '0 9px',
          borderRadius: 'var(--sm-radius-sm)',
          border: 0,
          background: 'color-mix(in srgb, var(--sm-status-danger) 12%, transparent)',
          color: 'var(--sm-status-danger)',
          fontSize: 'var(--sm-font-caption)',
          fontWeight: 600,
          cursor: 'pointer',
        }}
      >
        {t(lang, '拒绝', 'Deny')}
      </button>
      <div style={{ flex: 1 }} />
      <button
        type="button"
        className="sm-secondary-btn"
        style={{ height: 24, fontSize: 'var(--sm-font-caption)' }}
        onClick={() => void onDecision('allow_session')}
      >
        {t(lang, '本会话允许该工具', 'Allow in Session')}
      </button>
      <button
        type="button"
        className="sm-primary-btn"
        style={{ height: 24, fontSize: 'var(--sm-font-caption)' }}
        onClick={() => void onDecision('allow_once')}
      >
        {t(lang, '允许一次', 'Allow Once')}
      </button>
    </div>
  </div>
);

/**
 * Unified Web Citation Badges shared by OCRAISplitWindow & ActiveWindowAI.
 */
export const AICitationList: React.FC<{
  citations: SharedCitationItem[];
}> = ({ citations }) => {
  if (!citations.length) return null;
  return (
    <div
      style={{
        display: 'flex',
        flexWrap: 'wrap',
        gap: 5,
        marginTop: 6,
        paddingTop: 5,
        borderTop: '1px solid var(--sm-border-subtle)',
      }}
    >
      {citations.map((c) => (
        <a
          key={c.idx}
          href={c.url}
          target="_blank"
          rel="noopener noreferrer"
          onClick={(e) => {
            if (isTauriRuntime()) {
              e.preventDefault();
              void safeInvoke('open_external_url', { url: c.url });
            }
          }}
          className="sm-badge sm-badge-muted"
          style={{ textDecoration: 'none', display: 'inline-flex', alignItems: 'center', gap: 3 }}
        >
          [{c.idx}] {c.title} ↗
        </a>
      ))}
    </div>
  );
};

/**
 * Unified Message Bubble Shell shared by OCRAISplitWindow & ActiveWindowAI.
 */
export const AIMessageBubble: React.FC<{
  role: 'user' | 'assistant';
  children: React.ReactNode;
  style?: React.CSSProperties;
}> = ({ role, children, style }) => (
  <div
    style={
      role === 'user'
        ? {
            maxWidth: '86%',
            padding: '8.5px 12px',
            borderRadius: 'var(--sm-radius-control-lg)',
            background: 'var(--sm-bubble-user)',
            color: 'var(--sm-bubble-user-text)',
            border: '1px solid var(--sm-bubble-user-border)',
            fontSize: 'var(--sm-font-title)',
            lineHeight: 1.48,
            whiteSpace: 'pre-wrap',
            ...style,
          }
        : {
            padding: 11,
            borderRadius: 'var(--sm-radius-control-lg)',
            background: 'var(--sm-bubble-ai)',
            color: 'var(--sm-bubble-ai-text)',
            border: '1px solid var(--sm-read-border)',
            display: 'flex',
            flexDirection: 'column',
            gap: 8,
            ...style,
          }
    }
  >
    {children}
  </div>
);

/**
 * Unified 332px Recent Clipboard Popover shared identically across:
 * 1. OCRAISplitWindow top-left OCR toolbar ("Load into OCR", placement="bottom")
 * 2. OCRAISplitWindow bottom-right AI composer ("Attach to AI", placement="top")
 * Matches macOS `RightAIChatClipboardPopover` 1:1.
 */
export const RecentClipboardPopover: React.FC<{
  open: boolean;
  onClose: () => void;
  lang: AppLanguageId;
  headerTitle: string;
  items: RecentClipboardSnippetItem[];
  loading?: boolean;
  filter: string;
  onChangeFilter: (next: string) => void;
  onSelectItem: (item: RecentClipboardSnippetItem) => void | Promise<void>;
  onOpenFullClipboard: () => void;
  placement?: 'top' | 'bottom';
  align?: 'left' | 'right';
  testId?: string;
}> = ({
  open,
  onClose,
  lang,
  headerTitle,
  items,
  loading = false,
  filter,
  onChangeFilter,
  onSelectItem,
  onOpenFullClipboard,
  placement = 'top',
  align = 'right',
  testId,
}) => (
  <CompactPopover
    open={open}
    onClose={onClose}
    width={332}
    placement={placement}
    align={align}
    style={{ display: 'flex', flexDirection: 'column', gap: 6 }}
  >
    <div data-testid={testId} style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
      <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 11.6, fontWeight: 600, padding: '2px 4px 0' }}>
        <SfIcon name="clipboard" pt={11.5} />
        <span>{headerTitle}</span>
      </div>
      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4, padding: '0 2px' }}>
        {[
          ['all', t(lang, '全部', 'All')],
          ['image', t(lang, '图片', 'Images')],
          ['text', t(lang, '文本', 'Text')],
          ['code', t(lang, '代码', 'Code')],
          ['link', t(lang, '链接', 'Links')],
          ['file', t(lang, '文件', 'Files')],
        ].map(([id, lbl]) => {
          const act = filter === id;
          return (
            <button
              key={id}
              type="button"
              onClick={() => onChangeFilter(id)}
              style={{
                padding: '2px 7px',
                borderRadius: 'var(--sm-radius-sm)',
                border: 0,
                fontSize: 10.2,
                fontWeight: act ? 600 : 500,
                background: act ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                color: act ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                cursor: 'pointer',
              }}
            >
              {lbl}
            </button>
          );
        })}
      </div>
      <div style={{ maxHeight: 220, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 3 }}>
        {items.length === 0 ? (
          <div style={{ padding: '12px 6px', textAlign: 'center', fontSize: 11, color: 'var(--sm-text-tertiary)' }}>
            {loading
              ? t(lang, '正在加载剪贴板记录…', 'Loading clipboard items…')
              : t(lang, '暂无匹配剪贴板记录', 'No clipboard items yet')}
          </div>
        ) : (
          items.slice(0, 8).map((ci) => {
            const isImg = ci.contentType === 'image' && ci.mediaPath;
            const thUrl = isImg && isTauriRuntime() ? convertFileSrc(ci.thumbPath || ci.mediaPath!) : null;
            return (
              <button
                key={ci.id}
                type="button"
                className="sm-pop-row"
                style={{ gap: 8 }}
                onClick={() => void onSelectItem(ci)}
              >
                <div
                  style={{
                    width: 44,
                    height: 30,
                    borderRadius: 'var(--sm-radius-sm)',
                    background: 'var(--sm-code-bg)',
                    border: '0.7px solid var(--sm-border-card)',
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'center',
                    fontFamily: 'var(--font-mono)',
                    fontSize: 8.5,
                    flexShrink: 0,
                    overflow: 'hidden',
                  }}
                >
                  {thUrl ? (
                    <img src={thUrl} alt="clip" style={{ width: '100%', height: '100%', objectFit: 'cover' }} />
                  ) : (
                    ci.contentType.toUpperCase()
                  )}
                </div>
                <div style={{ minWidth: 0, flex: 1 }}>
                  <div style={{ fontSize: 10.4, color: 'var(--sm-text-secondary)', display: 'flex', alignItems: 'center', gap: 4 }}>
                    <span>{ci.sourceAppName}</span>
                    {ci.ocrText && (
                      <span
                        style={{
                          padding: '1px 4px',
                          borderRadius: 'var(--sm-radius-xs)',
                          background: 'var(--sm-accent-soft)',
                          color: 'var(--sm-accent-ink)',
                          fontSize: 9,
                          fontWeight: 600,
                        }}
                      >
                        OCR
                      </span>
                    )}
                    <span className="tabular">{ci.metaSummary}</span>
                  </div>
                  <div style={{ fontSize: 11.2, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                    {ci.textContent || ci.ocrText || ci.metaSummary || 'Image'}
                  </div>
                </div>
              </button>
            );
          })
        )}
      </div>
      <div className="sm-hdiv" />
      <button
        type="button"
        onClick={onOpenFullClipboard}
        style={{
          width: '100%',
          border: 0,
          background: 'none',
          color: 'var(--sm-accent-ink)',
          fontSize: 11,
          fontWeight: 500,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          cursor: 'pointer',
          padding: '2px 6px',
        }}
      >
        <span>{t(lang, '打开完整超级剪贴板 (Ctrl+Shift+V)', 'Open Super Clipboard (Ctrl+Shift+V)')}</span>
        <SfIcon name="arrow.up.right" pt={10} />
      </button>
    </div>
  </CompactPopover>
);
