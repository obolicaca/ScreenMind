import React, { useEffect, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow, LogicalSize } from '@tauri-apps/api/window';
import { WindowBrandBadge } from '../shared/BrandLogo';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { SLASH_COMMANDS, t } from '../shared/i18n';
import {
  emitToast,
  handleTitlebarDoubleClick,
  handleTitlebarMouseDown,
  useWindowMaximized,
  WindowCaptionControls,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent, syncWindowMinSize } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

interface ActiveToolTrace {
  name: string;
  status?: string;
  latencyMs: number;
  argsJson?: string;
  output: string;
}

interface ActiveCitation {
  idx: number;
  title: string;
  url: string;
}

interface ActiveMsg {
  role: 'user' | 'assistant';
  text: string;
  reasoning?: string;
  reasoningSecs?: number;
  modelId?: string;
  toolTraces?: ActiveToolTrace[];
  citations?: ActiveCitation[];
  tokensIn?: number;
  tokensOut?: number;
  cachedTokens?: number;
  elapsedSecs?: number;
  tps?: number;
}

interface PendingApproval {
  id: string;
  server: string;
  tool: string;
  argsJson: string;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 04:
 * 440×370..560 Active Window Floating AI Card with real multimodal streaming AgentLoop,
 * inline MCP write approval card, reasoning/citations/traces, WASAPI voice input,
 * Z-order-safe recapture, auto-height growth, and lossless rich handoff to Split AI.
 */
export const ActiveWindowAI: React.FC<{
  lang: AppLanguageId;
  theme?: AppThemeId;
  logo?: AppLogoStyleId;
  defaultWebSearch?: boolean;
  voiceSilenceSecs?: number;
  voiceMicId?: string;
  voiceAutoSend?: boolean;
  onExpandToSplit: () => void;
}> = ({
  lang,
  theme = 'mist_frosted',
  logo = 's_flow_flame',
  defaultWebSearch = true,
  voiceSilenceSecs = 2.5,
  voiceMicId = 'default',
  voiceAutoSend = false,
  onExpandToSplit,
}) => {
  const [windowTitle, setWindowTitle] = useState('Active Window');
  const [thumbPath, setThumbPath] = useState<string | null>(null);
  const [ocrText, setOcrText] = useState('');
  const [prompt, setPrompt] = useState('');
  const [messages, setMessages] = useState<ActiveMsg[]>([]);
  const [streamingText, setStreamingText] = useState('');
  const [streamingReasoning, setStreamingReasoning] = useState('');
  const [liveTraces, setLiveTraces] = useState<ActiveToolTrace[]>([]);
  const [pendingApproval, setPendingApproval] = useState<PendingApproval | null>(null);
  const [expandedReasoningIdx, setExpandedReasoningIdx] = useState<number | null>(null);
  const [isStreaming, setIsStreaming] = useState(false);
  const [recordingVoice, setRecordingVoice] = useState(false);
  const [status, setStatus] = useState('');
  const [quickPrompts, setQuickPrompts] = useState<
    { cmd: string; sfIcon: string; labelZh: string; labelEn: string; body: string }[]
  >([...SLASH_COMMANDS]);
  const scrollRef = useRef<HTMLDivElement | null>(null);
  const promptRef = useRef<HTMLTextAreaElement | null>(null);
  const handleAskRef = useRef<(override?: string) => void>(() => {});
  const userResizedRef = useRef(false);
  const lastAutoSizeRef = useRef<{ w: number; h: number }>({ w: 440, h: 370 });
  const isMaximized = useWindowMaximized();
  const ime = useImeGuard();

  // Enforce OS-level min size 400×340 and track manual user resize so auto-height never overrides it
  useEffect(() => {
    void syncWindowMinSize(400, 340, false);
    const onResize = () => {
      if (isMaximized) return;
      const w = window.innerWidth;
      const h = window.innerHeight;
      if (Math.abs(w - lastAutoSizeRef.current.w) > 28 || Math.abs(h - lastAutoSizeRef.current.h) > 64) {
        userResizedRef.current = true;
      }
    };
    const onHandleDown = (e: MouseEvent) => {
      if ((e.target as HTMLElement | null)?.classList?.contains('sm-resize-handle')) {
        userResizedRef.current = true;
      }
    };
    window.addEventListener('resize', onResize);
    window.addEventListener('mousedown', onHandleDown, true);
    return () => {
      window.removeEventListener('resize', onResize);
      window.removeEventListener('mousedown', onHandleDown, true);
    };
  }, [isMaximized]);

  useEffect(() => {
    safeInvoke<{ id: string; name: string; icon: string; promptBody: string }[]>('list_ai_prompts').then((rows) => {
      if (rows && rows.length > 0) {
        setQuickPrompts(
          rows.slice(0, 6).map((r) => ({
            cmd: `/${r.id}`,
            sfIcon: r.icon || 'bolt',
            labelZh: r.name,
            labelEn: r.name,
            body: r.promptBody,
          })),
        );
      }
    });
  }, []);

  useEffect(() => {
    const focusPrompt = () => {
      requestAnimationFrame(() => promptRef.current?.focus());
    };
    focusPrompt();
    const onWinFocus = () => focusPrompt();
    window.addEventListener('focus', onWinFocus);

    safeInvoke<{ path: string; title: string; ocrText: string }>(
      'get_last_active_window_payload',
    ).then((initial) => {
      if (!initial) return;
      setThumbPath(initial.path || null);
      setWindowTitle(initial.title || 'Active Window');
      setOcrText(initial.ocrText || '');
      setMessages([]);
      setStreamingText('');
      setStreamingReasoning('');
      setLiveTraces([]);
      setPendingApproval(null);
    });

    const unsubReady = subscribeEvent<{ path: string; title: string; ocrText: string }>(
      'screenmind://active-window-ready',
      (data) => {
        setThumbPath(data.path || null);
        setWindowTitle(data.title || 'Active Window');
        setOcrText(data.ocrText || '');
        setMessages([]);
        setStreamingText('');
        setStreamingReasoning('');
        setLiveTraces([]);
        setPendingApproval(null);
        focusPrompt();
      },
    );

    const unsubAgent = subscribeEvent<{
      streamId?: string;
      kind?: string;
      text?: string;
      textDelta?: string;
      reasoningDelta?: string;
      approvalId?: string;
      server?: string;
      tool?: string;
      argsJson?: string;
      trace?: ActiveToolTrace;
    }>('ai-agent-event', (ev) => {
      if (ev?.streamId !== 'active-ai') return;
      if (ev.kind === 'approval_required' && ev.approvalId) {
        setPendingApproval({
          id: ev.approvalId,
          server: ev.server || 'mcp',
          tool: ev.tool || 'tool',
          argsJson: ev.argsJson || '{}',
        });
      } else if (ev.kind === 'replace_text' && typeof ev.text === 'string') {
        setStreamingText(ev.text);
      } else if (ev.kind === 'delta') {
        if (ev.textDelta) setStreamingText((prev) => prev + ev.textDelta!);
        if (ev.reasoningDelta) setStreamingReasoning((prev) => prev + ev.reasoningDelta!);
      } else if (ev.kind === 'tool_trace' && ev.trace) {
        setLiveTraces((prev) => [...prev, ev.trace!]);
      }
    });

    const unsubVoiceAuto = subscribeEvent<boolean>('screenmind://voice-auto-stopped', () => {
      setRecordingVoice((cur) => {
        if (!cur) return false;
        void safeInvoke<string>('stop_voice_and_transcribe').then((text) => {
          if (text) {
            if (voiceAutoSend) handleAskRef.current(text);
            else setPrompt((p) => (p ? `${p} ${text}` : text));
          }
        });
        return false;
      });
    });

    return () => {
      window.removeEventListener('focus', onWinFocus);
      unsubReady();
      unsubAgent();
      unsubVoiceAuto();
    };
  }, [voiceAutoSend]);

  // Auto-grow window height between 370px and 560px as conversation populates,
  // strictly skipped whenever the window is maximized or manually resized by the user.
  useEffect(() => {
    if (!isTauriRuntime() || isMaximized || userResizedRef.current) return;
    const hasContent = messages.length > 0 || Boolean(streamingText) || Boolean(pendingApproval);
    const targetH = hasContent ? Math.min(560, 390 + messages.length * 48 + (pendingApproval ? 90 : 0)) : 370;
    lastAutoSizeRef.current = { w: 440, h: targetH };
    getCurrentWindow().setSize(new LogicalSize(440, targetH)).catch(() => {});
  }, [messages.length, Boolean(streamingText), Boolean(pendingApproval), isMaximized]);

  // Auto-scroll to bottom on new messages / deltas
  useEffect(() => {
    if (scrollRef.current) {
      scrollRef.current.scrollTop = scrollRef.current.scrollHeight;
    }
  }, [messages, streamingText, pendingApproval]);

  // Escape priority: stop stream or hide card
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key !== 'Escape' || e.defaultPrevented || ime.isComposing(e)) return;
      if (isStreaming) {
        e.preventDefault();
        void safeInvoke('cancel_ai_stream', { streamId: 'active-ai' });
        setIsStreaming(false);
        setPendingApproval(null);
      } else if (isTauriRuntime()) {
        e.preventDefault();
        getCurrentWindow().hide().catch(() => {});
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [isStreaming, ime]);

  const handleRecapture = async () => {
    setStatus(t(lang, '正在重新捕获前景窗口并执行离线 OCR…', 'Recapturing active window & running OCR…'));
    const cap = await safeInvoke<{ path: string; title?: string | null }>('capture_frontmost_window');
    if (cap) {
      setThumbPath(cap.path);
      if (cap.title) setWindowTitle(cap.title);
      const ocr = await safeInvoke<{ text: string }>('run_ocr_on_file', { path: cap.path });
      setOcrText(ocr?.text || '');
      emitToast(t(lang, '已重新捕获前景窗口', 'Recaptured active window'));
    }
    setStatus('');
  };

  const handleAsk = async (override?: string) => {
    const q = (override ?? prompt).trim();
    if (!q || isStreaming) return;
    const nextHistory: ActiveMsg[] = [...messages, { role: 'user', text: q }];
    setMessages(nextHistory);
    if (!override) setPrompt('');
    setStreamingText('');
    setStreamingReasoning('');
    setLiveTraces([]);
    setPendingApproval(null);

    if (!isTauriRuntime()) {
      setMessages([
        ...nextHistory,
        {
          role: 'assistant',
          text: t(lang, `已针对「${windowTitle}」提交多模态问答：${q}`, `Submitted multimodal prompt for "${windowTitle}": ${q}`),
        },
      ]);
      return;
    }

    setIsStreaming(true);
    try {
      const res = await safeInvoke<{
        text: string;
        reasoning: string;
        reasoningSecs: number;
        modelId: string;
        toolTraces: ActiveToolTrace[];
        citations: ActiveCitation[];
        usage: { promptTokens: number; completionTokens: number; cachedTokens: number };
        elapsedSecs: number;
        tps: number;
      }>('ai_agent_chat', {
        req: {
          streamId: 'active-ai',
          providerId: null,
          baseUrl: null,
          model: null,
          messages: nextHistory.map((m) => ({ role: m.role, content: m.text, images: [] })),
          imagePaths: thumbPath ? [thumbPath] : [],
          ocrContext: ocrText || null,
          systemPrompt: `当前活动窗口标题：${windowTitle}。请结合画面截图与 OCR 文本简洁准确回答。`,
          webSearchEnabled: defaultWebSearch,
          enabledMcpIds: null,
        },
      });
      setIsStreaming(false);
      setStreamingText('');
      setStreamingReasoning('');
      setPendingApproval(null);
      if (res) {
        setMessages((prev) => [
          ...prev,
          {
            role: 'assistant',
            text: res.text || t(lang, '（模型未返回正文）', '(Empty response)'),
            reasoning: res.reasoning || undefined,
            reasoningSecs: res.reasoningSecs || undefined,
            modelId: res.modelId || undefined,
            toolTraces: res.toolTraces,
            citations: res.citations,
            tokensIn: res.usage?.promptTokens,
            tokensOut: res.usage?.completionTokens,
            cachedTokens: res.usage?.cachedTokens,
            elapsedSecs: res.elapsedSecs,
            tps: res.tps,
          },
        ]);
      }
    } catch (e) {
      setIsStreaming(false);
      setStreamingText('');
      setStreamingReasoning('');
      setPendingApproval(null);
      setMessages((prev) => [
        ...prev,
        {
          role: 'assistant',
          text: `${t(lang, '请求失败：', 'Request failed: ')}${String(e)}`,
        },
      ]);
    }
  };

  handleAskRef.current = (override?: string) => {
    void handleAsk(override);
  };

  const handleToggleVoice = async () => {
    if (!recordingVoice) {
      await safeInvoke('start_voice_input', {
        silenceSecs: voiceSilenceSecs,
        deviceId: voiceMicId && voiceMicId !== 'default' ? voiceMicId : null,
      });
      setRecordingVoice(true);
    } else {
      setRecordingVoice(false);
      try {
        const text = await safeInvoke<string>('stop_voice_and_transcribe');
        if (text) {
          if (voiceAutoSend) void handleAsk(text);
          else setPrompt((p) => (p ? `${p} ${text}` : text));
        }
      } catch (e) {
        emitToast(`${t(lang, '语音转写失败：', 'Voice failed: ')}${String(e)}`);
      }
    }
  };

  const handleExpand = async () => {
    if (isStreaming) {
      await safeInvoke('cancel_ai_stream', { streamId: 'active-ai' });
      setIsStreaming(false);
      setPendingApproval(null);
    }
    const allMsgs: ActiveMsg[] = streamingText
      ? [
          ...messages,
          {
            role: 'assistant',
            text: streamingText,
            reasoning: streamingReasoning || undefined,
            toolTraces: liveTraces.length > 0 ? liveTraces : undefined,
          },
        ]
      : messages;
    await safeInvoke('expand_active_ai_to_split', {
      payload: {
        imagePath: thumbPath,
        ocrText,
        prompt: prompt || null,
        messages: allMsgs.map((m) => ({
          role: m.role,
          text: m.text,
          reasoning: m.reasoning ?? null,
          reasoningSecs: m.reasoningSecs ?? null,
          modelId: m.modelId ?? null,
          toolTraces: m.toolTraces ?? null,
          citations: m.citations ?? null,
          tokensIn: m.tokensIn ?? null,
          tokensOut: m.tokensOut ?? null,
          cachedTokens: m.cachedTokens ?? null,
          elapsedSecs: m.elapsedSecs ?? null,
          tps: m.tps ?? null,
        })),
        focusAi: true,
      },
    });
    onExpandToSplit();
  };

  const latestReply =
    streamingText ||
    [...messages].reverse().find((m) => m.role === 'assistant')?.text ||
    '';

  const thumbUrl = thumbPath && isTauriRuntime() ? convertFileSrc(thumbPath) : null;

  return (
    <div
      className="sm-win"
      style={{
        width: '100%',
        height: '100%',
        borderRadius: 'var(--sm-radius-window)',
        display: 'flex',
        flexDirection: 'column',
        overflow: 'hidden',
      }}
    >
      {/* 40px Draggable Titlebar */}
      <div
        data-tauri-drag-region
        onMouseDown={handleTitlebarMouseDown}
        onDoubleClick={handleTitlebarDoubleClick}
        style={{
          height: 40,
          padding: '0 8px 0 12px',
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
            className="sm-btn-24"
            data-sm-tip={t(lang, '重新捕获窗口', 'Recapture Window')}
            aria-label={t(lang, '重新捕获窗口', 'Recapture Window')}
            onClick={() => void handleRecapture()}
          >
            <SfIcon name="arrow.clockwise" pt={11} />
          </button>
          <button
            type="button"
            onClick={() => void handleExpand()}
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
          <WindowCaptionControls lang={lang} />
        </div>
      </div>

      {/* Captured Context Header */}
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
        <div style={{ display: 'flex', gap: 6, overflowX: 'auto', paddingBottom: 1 }}>
          {quickPrompts.map((c) => (
            <button
              key={c.cmd}
              type="button"
              disabled={isStreaming}
              onClick={() => void handleAsk(c.body)}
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
                cursor: isStreaming ? 'default' : 'pointer',
                opacity: isStreaming ? 0.55 : 1,
                flexShrink: 0,
              }}
            >
              <SfIcon name={c.sfIcon} pt={10.5} />
              <span>{t(lang, c.labelZh, c.labelEn)}</span>
            </button>
          ))}
        </div>
      </div>

      {/* Conversation Body with Real Streaming, Reasoning, Citations, Tool Traces & MCP Write Approval */}
      <div
        ref={scrollRef}
        style={{ flex: 1, padding: '12px', overflowY: 'auto', fontSize: 12, lineHeight: 1.56 }}
      >
        <div
          data-testid="active-ai-stream-container"
          style={{
            width: '100%',
            maxWidth: isMaximized ? 820 : undefined,
            margin: isMaximized ? '0 auto' : undefined,
            display: 'flex',
            flexDirection: 'column',
            gap: 8,
          }}
        >
        {messages.length === 0 && !streamingText && !pendingApproval ? (
          <div style={{ color: 'var(--sm-text-secondary)', paddingTop: 8 }}>
            {t(
              lang,
              `点击上方快捷指令或在下方直接提问关于「${windowTitle}」的任何问题。`,
              `Click a quick prompt above or ask anything about "${windowTitle}" below.`,
            )}
          </div>
        ) : (
          <>
            {messages.map((m, idx) => (
              <div
                key={idx}
                style={{
                  alignSelf: m.role === 'user' ? 'flex-end' : 'stretch',
                  maxWidth: m.role === 'user' ? '85%' : '100%',
                  padding: '8px 10px',
                  borderRadius: 9,
                  background: m.role === 'user' ? 'var(--sm-bubble-user)' : 'var(--sm-bubble-ai)',
                  color: m.role === 'user' ? 'var(--sm-bubble-user-text)' : 'var(--sm-read-text)',
                  border: '1px solid var(--sm-border-subtle)',
                  whiteSpace: 'pre-wrap',
                }}
              >
                {m.reasoning && (
                  <div style={{ marginBottom: 6 }}>
                    <button
                      type="button"
                      onClick={() => setExpandedReasoningIdx(expandedReasoningIdx === idx ? null : idx)}
                      style={{
                        border: 0,
                        background: 'var(--sm-code-bg)',
                        borderRadius: 6,
                        padding: '3px 7px',
                        fontSize: 10.5,
                        color: 'var(--sm-text-secondary)',
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: 4,
                        cursor: 'pointer',
                      }}
                    >
                      <SfIcon name={expandedReasoningIdx === idx ? 'chevron.down' : 'chevron.right'} pt={8.5} />
                      <SfIcon name="brain" pt={10} />
                      <span>
                        {m.reasoningSecs
                          ? t(lang, `已思考 ${m.reasoningSecs.toFixed(1)}s`, `Thought ${m.reasoningSecs.toFixed(1)}s`)
                          : t(lang, '查看思考过程', 'View Reasoning')}
                      </span>
                    </button>
                    {expandedReasoningIdx === idx && (
                      <div style={{ marginTop: 4, fontSize: 10.8, color: 'var(--sm-text-secondary)' }}>{m.reasoning}</div>
                    )}
                  </div>
                )}
                {m.toolTraces && m.toolTraces.length > 0 && (
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4, marginBottom: 6 }}>
                    {m.toolTraces.map((tr, ti) => (
                      <span key={ti} className="sm-badge sm-badge-ok tabular" style={{ fontSize: 10 }}>
                        ✓ {tr.name} ({tr.latencyMs}ms)
                      </span>
                    ))}
                  </div>
                )}
                {m.text}
                {m.citations && m.citations.length > 0 && (
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4, marginTop: 6, paddingTop: 5, borderTop: '1px solid var(--sm-border-subtle)' }}>
                    {m.citations.map((c) => (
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
                        style={{ fontSize: 10, textDecoration: 'none' }}
                      >
                        [{c.idx}] {c.title} ↗
                      </a>
                    ))}
                  </div>
                )}
              </div>
            ))}
            {(isStreaming || streamingText || streamingReasoning) && (
              <div
                style={{
                  padding: '8px 10px',
                  borderRadius: 9,
                  background: 'var(--sm-bubble-ai)',
                  color: 'var(--sm-read-text)',
                  border: '1px solid var(--sm-border-subtle)',
                  whiteSpace: 'pre-wrap',
                }}
              >
                {streamingReasoning && (
                  <div style={{ fontSize: 10.6, color: 'var(--sm-text-secondary)', marginBottom: 6, padding: '4px 6px', borderRadius: 6, background: 'var(--sm-code-bg)' }}>
                    {streamingReasoning}
                  </div>
                )}
                {liveTraces.length > 0 && (
                  <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4, marginBottom: 6 }}>
                    {liveTraces.map((tr, ti) => (
                      <span key={ti} className="sm-badge sm-badge-ok" style={{ fontSize: 10 }}>
                        ✓ {tr.name} ({tr.latencyMs}ms)
                      </span>
                    ))}
                  </div>
                )}
                {streamingText || t(lang, '正在结合窗口画面推理…', 'Analyzing active window…')}
              </div>
            )}
            {pendingApproval && (
              <div
                data-testid="active-ai-mcp-approval-card"
                style={{
                  padding: '9px 10px',
                  borderRadius: 9,
                  background: 'var(--sm-card-surface)',
                  border: '1.1px solid color-mix(in srgb,var(--sm-status-warning) 48%,transparent)',
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 6,
                }}
              >
                <div style={{ display: 'flex', alignItems: 'center', gap: 5, fontSize: 11.5, fontWeight: 600 }}>
                  <span style={{ color: 'var(--sm-status-warning)', display: 'inline-flex' }}>
                    <SfIcon name="exclamationmark.shield.fill" pt={12.5} />
                  </span>
                  <span>{t(lang, '确认执行写入工具', 'Approve Mutating Tool')}</span>
                  <code style={{ fontFamily: 'var(--font-mono)', fontSize: 10.5, padding: '1px 5px', borderRadius: 4, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)' }}>
                    {pendingApproval.server}/{pendingApproval.tool}
                  </code>
                </div>
                <pre style={{ margin: 0, padding: 6, borderRadius: 5, background: 'var(--sm-control-fill)', fontFamily: 'var(--font-mono)', fontSize: 10, overflowX: 'auto' }}>
                  {pendingApproval.argsJson}
                </pre>
                <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                  <button
                    type="button"
                    onClick={async () => {
                      const id = pendingApproval.id;
                      setPendingApproval(null);
                      await safeInvoke('respond_mcp_approval', { approvalId: id, decision: 'reject' });
                    }}
                    style={{ height: 24, padding: '0 8px', borderRadius: 6, border: 0, background: 'color-mix(in srgb,var(--sm-status-danger) 12%,transparent)', color: 'var(--sm-status-danger)', fontSize: 10.8, fontWeight: 600, cursor: 'pointer' }}
                  >
                    {t(lang, '拒绝', 'Deny')}
                  </button>
                  <div style={{ flex: 1 }} />
                  <button
                    type="button"
                    className="sm-secondary-btn"
                    style={{ height: 24, fontSize: 10.8 }}
                    onClick={async () => {
                      const id = pendingApproval.id;
                      setPendingApproval(null);
                      await safeInvoke('respond_mcp_approval', { approvalId: id, decision: 'allow_session' });
                    }}
                  >
                    {t(lang, '本会话允许', 'Allow Session')}
                  </button>
                  <button
                    type="button"
                    className="sm-primary-btn"
                    style={{ height: 24, fontSize: 10.8 }}
                    onClick={async () => {
                      const id = pendingApproval.id;
                      setPendingApproval(null);
                      await safeInvoke('respond_mcp_approval', { approvalId: id, decision: 'allow_once' });
                    }}
                  >
                    {t(lang, '允许一次', 'Allow Once')}
                  </button>
                </div>
              </div>
            )}
          </>
        )}
        </div>
      </div>

      {/* Bottom Composer */}
      <div style={{ borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-titlebar-bg)', padding: isMaximized ? '0 12px' : 0 }}>
        <div style={{ display: 'flex', flexDirection: 'column', gap: 5, maxWidth: isMaximized ? 820 : undefined, margin: isMaximized ? '0 auto' : undefined, width: '100%' }}>
        <textarea
          ref={promptRef}
          value={prompt}
          {...ime.compositionProps}
          onChange={(e) => setPrompt(e.target.value)}
          onKeyDown={(e) => {
            if (ime.isComposing(e)) return;
            if (e.key === 'Enter' && !e.shiftKey) {
              e.preventDefault();
              void handleAsk();
            }
          }}
          rows={2}
          placeholder={t(lang, '针对当前窗口提问…（↵ 发送，Shift+↵ 换行）', 'Ask about this window… (↵ Send, Shift+↵ Newline)')}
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
            disabled={!latestReply}
            data-sm-tip={t(lang, '复制最新回复', 'Copy Latest Reply')} aria-label={t(lang, '复制最新回复', 'Copy Latest Reply')}
            style={{ opacity: latestReply ? 1 : 0.36 }}
            onClick={async () => {
              if (!latestReply) return;
              await safeInvoke('write_text_to_clipboard', { text: latestReply });
              navigator.clipboard?.writeText(latestReply).catch(() => {});
              emitToast(t(lang, '已复制回复', 'Copied reply'));
            }}
          >
            <CustomIcon name="copy_squares" size={12.5} />
          </button>
          <button
            type="button"
            className="sm-btn-26"
            style={{
              background: recordingVoice ? 'var(--sm-accent)' : undefined,
              color: recordingVoice ? 'var(--sm-accent-fg)' : undefined,
            }}
            data-sm-tip={t(lang, '语音输入', 'Voice')} aria-label={t(lang, '语音输入', 'Voice')}
            onClick={() => void handleToggleVoice()}
          >
            <SfIcon name="mic" pt={13} />
          </button>
          {isStreaming ? (
            <button
              type="button"
              aria-label={t(lang, '停止生成', 'Stop')}
              className="sm-btn-26"
              style={{ background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)' }}
              onClick={() => {
                void safeInvoke('cancel_ai_stream', { streamId: 'active-ai' });
                setIsStreaming(false);
                setPendingApproval(null);
              }}
            >
              <SfIcon name="stop.fill" pt={10} />
            </button>
          ) : (
            <button
              type="button"
              aria-label={t(lang, '提问', 'Ask')}
              className="sm-btn-26"
              style={{
                background: prompt.trim() ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                color: prompt.trim() ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                opacity: prompt.trim() ? 1 : 0.65,
              }}
              onClick={() => void handleAsk()}
            >
              <SfIcon name="arrow.up" pt={12.2} />
            </button>
          )}
        </div>
        </div>
      </div>
    </div>
  );
};
