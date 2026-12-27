import React from 'react';
import { SfIcon } from './Icons';
import { t } from './i18n';
import { isTauriRuntime, safeInvoke } from './tauriBridge';
import type { AppLanguageId } from './types';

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
