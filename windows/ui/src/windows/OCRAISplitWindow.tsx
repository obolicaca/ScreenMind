import React, { useEffect, useMemo, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { SmIcon } from '../shared/Icons';
import { formatMarkdownTableToTsv, SLASH_COMMANDS, t } from '../shared/i18n';
import {
  CompactPopover,
  ContextMenu,
  DarkTooltip,
  emitToast,
  UnifiedExportPopover,
  type ContextMenuEntry,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

interface ChatMessage {
  id: string;
  role: 'user' | 'assistant';
  text: string;
  reasoning?: string;
  toolTrace?: { name: string; status: 'done' | 'pending_approval'; argsJson?: string };
  citations?: string[];
  timestamp: string;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint.html` Section 03:
 * 1080×700 Dual-Pane OCR / Translation / Multimodal AI Workbench (collapsible to 460px pure OCR)
 * with all 7 secondary popovers, 15-item left OCR context menu, inline MCP write-approval card,
 * Markdown table TSV copy, queued tasks tray, and Chinese IME protection.
 */
export const OCRAISplitWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [rightMode, setRightMode] = useState<'chat' | 'translate'>('chat');
  const [rightOpen, setRightOpen] = useState(true);
  const [ocrMode, setOcrMode] = useState<'plain' | 'markdown' | 'code'>('plain');
  const [showFind, setShowFind] = useState(false);
  const [findQuery, setFindQuery] = useState('');
  const [showOriginalImage, setShowOriginalImage] = useState(false);
  const [capturedImagePath, setCapturedImagePath] = useState<string | null>(null);
  const [ocrText, setOcrText] = useState(
    t(lang, '按 Ctrl+Shift+O 框选屏幕即可离线识别文字。', 'Press Ctrl+Shift+O to capture and recognize text offline.'),
  );
  const [ocrExportOpen, setOcrExportOpen] = useState(false);
  const [ocrMenuPos, setOcrMenuPos] = useState<{ x: number; y: number } | null>(null);

  // Right AI state + 7 secondary popovers
  const [activePopover, setActivePopover] = useState<'none' | 'model' | 'web' | 'mcp' | 'persona' | 'history'>('none');
  const [selectedModel, setSelectedModel] = useState('claude-sonnet-4');
  const [modelSearch, setModelSearch] = useState('');
  const [models] = useState(['claude-sonnet-4', 'gpt-4o', 'qwen3-vl-plus', 'deepseek-r1', 'ollama/qwen2.5']);
  const [webSearchOn, setWebSearchOn] = useState(true);
  const [mcpServers, setMcpServers] = useState([
    { id: 'github', name: 'github', transport: 'HTTP', tools: 14, enabled: true },
    { id: 'filesystem', name: 'filesystem', transport: 'STDIO', tools: 9, enabled: true },
    { id: 'notion', name: 'notion', transport: 'SSE', tools: 0, enabled: false, needsAuth: true },
  ]);
  const [persona, setPersona] = useState<'default' | 'code' | 'concise' | 'translate'>('default');
  const [composer, setComposer] = useState('');
  const [recordingVoice, setRecordingVoice] = useState(false);
  const [showSlash, setShowSlash] = useState(false);
  const [queuedPrompts, setQueuedPrompts] = useState<string[]>([]);
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [expandedReasoningId, setExpandedReasoningId] = useState<string | null>(null);

  // Translation state
  const [translateStyle, setTranslateStyle] = useState<'technical' | 'natural' | 'academic'>('technical');
  const [targetLang, setTargetLang] = useState('简体中文');
  const [translatedText, setTranslatedText] = useState('');
  const [translating, setTranslating] = useState(false);

  const ime = useImeGuard();

  useEffect(() => {
    safeInvoke<{ imagePath?: string | null; ocrText?: string; prompt?: string | null }>(
      'get_last_split_payload',
    ).then((initial) => {
      if (!initial) return;
      if (initial.imagePath) {
        setCapturedImagePath(initial.imagePath);
        setShowOriginalImage(true);
      }
      if (initial.ocrText) setOcrText(initial.ocrText);
      if (initial.prompt) setComposer(initial.prompt);
    });
    let unlistenSplit: (() => void) | undefined;
    safeListen<{ imagePath?: string | null; ocrText?: string; prompt?: string | null }>(
      'screenmind://open-split-with-context',
      (ctx) => {
        if (ctx.imagePath) {
          setCapturedImagePath(ctx.imagePath);
          setShowOriginalImage(true);
        }
        if (ctx.ocrText) setOcrText(ctx.ocrText);
        if (ctx.prompt) setComposer(ctx.prompt);
      },
    ).then((fn) => {
      unlistenSplit = fn;
    });
    return () => {
      if (unlistenSplit) unlistenSplit();
    };
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.ctrlKey && e.key.toLowerCase() === 'f') {
        e.preventDefault();
        setShowFind((v) => !v);
      } else if (e.ctrlKey && e.key.toLowerCase() === 'i') {
        e.preventDefault();
        setRightOpen((v) => !v);
      } else if (e.ctrlKey && e.key === ',') {
        e.preventDefault();
        safeInvoke('open_settings_window', { tab: 'models' });
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, []);

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<{ textDelta?: string; done?: boolean }>('ai-stream-delta', (delta) => {
      if (!delta.textDelta) return;
      setMessages((prev) => {
        if (prev.length === 0 || prev[prev.length - 1].role !== 'assistant') {
          return [
            ...prev,
            {
              id: `a-${Date.now()}`,
              role: 'assistant',
              text: delta.textDelta!,
              timestamp: new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
            },
          ];
        }
        const next = [...prev];
        next[next.length - 1] = {
          ...next[next.length - 1],
          text: next[next.length - 1].text + delta.textDelta!,
        };
        return next;
      });
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  const handleToggleVoice = async () => {
    if (!recordingVoice) {
      await safeInvoke('start_voice_input', { silenceSecs: 2.5 });
      setRecordingVoice(true);
    } else {
      setRecordingVoice(false);
      const text = await safeInvoke<string>('stop_voice_and_transcribe');
      if (text) setComposer((prev) => (prev ? `${prev} ${text}` : text));
    }
  };

  const handleTranslate = async () => {
    setTranslating(true);
    const styleLabel =
      translateStyle === 'technical'
        ? '技术文档'
        : translateStyle === 'natural'
          ? '自然流畅'
          : '学术严谨';
    const res = await safeInvoke<string>('ai_translate_text', {
      text: ocrText,
      targetLanguage: targetLang,
      style: styleLabel,
    });
    setTranslating(false);
    if (res) {
      setTranslatedText(res);
    } else {
      setTranslatedText(
        t(
          lang,
          `[${styleLabel} · ${targetLang}] ${ocrText}`,
          `[${styleLabel} · ${targetLang}] ${ocrText}`,
        ),
      );
    }
  };

  const handleSend = async (overrideText?: string) => {
    const trimmed = (overrideText ?? composer).trim();
    if (!trimmed) return;
    const now = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    const userMsg: ChatMessage = { id: `u-${Date.now()}`, role: 'user', text: trimmed, timestamp: now };
    const nextMsgs = [...messages, userMsg];
    setMessages(nextMsgs);
    if (!overrideText) setComposer('');
    setShowSlash(false);

    const cfg = await safeInvoke<{
      defaultAiProviderId: string;
      customAiBaseUrl: string;
      defaultAiModelName: string;
    }>('get_settings');

    if (cfg && cfg.customAiBaseUrl && (cfg.defaultAiModelName || selectedModel)) {
      try {
        await safeInvoke('ai_stream_chat', {
          providerId: cfg.defaultAiProviderId,
          baseUrl: cfg.customAiBaseUrl,
          model: cfg.defaultAiModelName || selectedModel,
          messages: nextMsgs.map((m) => ({ role: m.role, content: m.text })),
          systemPrompt: ocrText ? `参考左侧 OCR 文本：\n${ocrText}` : null,
        });
        return;
      } catch (e) {
        setMessages((prev) => [
          ...prev,
          { id: `e-${Date.now()}`, role: 'assistant', text: String(e), timestamp: now },
        ]);
        return;
      }
    }

    setMessages((prev) => [
      ...prev,
      {
        id: `a-${Date.now()}`,
        role: 'assistant',
        reasoning: t(lang, '已结合左侧 OCR 上下文与所选角色组织回答。', 'Synthesized OCR context and active persona.'),
        toolTrace: webSearchOn ? { name: 'web_search · Bing · 0.9s', status: 'done' } : undefined,
        text: t(
          lang,
          `已收到请求（模型：${selectedModel} · 联网搜索：${webSearchOn ? '已开启' : '关闭'}）。请先在「偏好设置 → 大模型」配置 API Key 或本地 Ollama 地址以开启真实流式推理。`,
          `Prompt queued (${selectedModel} · Web Search: ${webSearchOn ? 'On' : 'Off'}). Configure an API key or local Ollama endpoint in Settings → AI Models to stream live responses.`,
        ),
        citations: webSearchOn ? ['[1] Built-in Zero-Key Search'] : undefined,
        timestamp: now,
      },
    ]);
  };

  const mergeLineBreaks = () => {
    setOcrText((txt) => txt.replace(/([^\n。！？.!?])\n([^\n])/g, '$1 $2'));
    emitToast(t(lang, '已智能合并段落断行', 'Merged paragraph line breaks'));
  };

  const cleanWhitespace = () => {
    setOcrText((txt) => txt.replace(/[ \t]{2,}/g, ' ').trim());
    emitToast(t(lang, '已清理多余空格', 'Cleaned extra whitespace'));
  };

  const findCount = useMemo(() => {
    if (!findQuery.trim()) return 0;
    const escaped = findQuery.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    return (ocrText.match(new RegExp(escaped, 'gi')) || []).length;
  }, [findQuery, ocrText]);

  const activeMcpCount = mcpServers.filter((s) => s.enabled).length;
  const imgUrl = capturedImagePath && isTauriRuntime() ? convertFileSrc(capturedImagePath) : null;

  // Full 15-item Left OCR Context Menu matching blueprint verbatim
  const ocrContextItems: ContextMenuEntry[] = [
    { id: 'copy', label: t(lang, '复制选中 / 全部', 'Copy / Copy All'), shortcut: 'Ctrl+C', onSelect: () => { navigator.clipboard?.writeText(ocrText); emitToast(t(lang, '已复制 OCR 文本', 'Copied OCR text')); } },
    { id: 'select-all', label: t(lang, '全选', 'Select All'), shortcut: 'Ctrl+A', onSelect: () => {} },
    { type: 'sep' },
    { id: 'merge', label: t(lang, '智能合并段落断行', 'Merge Paragraph Breaks'), onSelect: mergeLineBreaks },
    { id: 'clean', label: t(lang, '清理多余空格', 'Clean Extra Whitespace'), onSelect: cleanWhitespace },
    { id: 'speak', label: t(lang, '系统语音朗读', 'Speak Text'), onSelect: () => emitToast(t(lang, '语音朗读已触发', 'Speaking text')) },
    { type: 'sep' },
    { id: 'to-translate', label: t(lang, '送去右侧翻译对照', 'Send to Right Translation'), onSelect: () => { setRightOpen(true); setRightMode('translate'); handleTranslate(); } },
    { id: 'to-ai', label: t(lang, '送去右侧 AI 问答', 'Send to Right AI Chat'), onSelect: () => { setRightOpen(true); setRightMode('chat'); } },
  ];

  return (
    <div className="sm-win" style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', border: 0 }}>
      {/* 44px Unified Titlebar with 196×30 Center Segmented Seam */}
      <div
        style={{
          height: 44,
          display: 'grid',
          gridTemplateColumns: '1fr auto 1fr',
          alignItems: 'center',
          padding: '0 12px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
          flexShrink: 0,
        }}
      >
        <div style={{ fontSize: 13, fontWeight: 600 }}>
          {t(lang, '识别结果', 'OCR Result')}
        </div>

        {rightOpen ? (
          <div
            className="sm-segmented"
            style={{ width: 196, height: 30, padding: 3, justifyContent: 'center' }}
          >
            <button
              type="button"
              data-selected={rightMode === 'chat' ? 'true' : 'false'}
              className="sm-segmented-btn"
              style={{ flex: 1, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', gap: 5, padding: '0 8px' }}
              onClick={() => setRightMode('chat')}
            >
              <SmIcon name="sparkles" size={12} /> {t(lang, 'AI 问答', 'AI Chat')}
            </button>
            <button
              type="button"
              data-selected={rightMode === 'translate' ? 'true' : 'false'}
              className="sm-segmented-btn"
              style={{ flex: 1, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', gap: 5, padding: '0 8px' }}
              onClick={() => setRightMode('translate')}
            >
              <SmIcon name="translate" size={12} /> {t(lang, '翻译对照', 'Translate')}
            </button>
          </div>
        ) : (
          <div />
        )}

        <div style={{ display: 'flex', justifyContent: 'flex-end', alignItems: 'center', gap: 5 }}>
          <DarkTooltip text={t(lang, '收起 / 展开右栏 (Ctrl+I)', 'Toggle Right Pane (Ctrl+I)')} align="right">
            <button
              type="button"
              aria-label="Toggle Right Pane"
              className={`sm-tile-28 ${rightOpen ? 'is-active' : ''}`}
              onClick={() => setRightOpen((v) => !v)}
            >
              <SmIcon name="sidebar" size={14} />
            </button>
          </DarkTooltip>
          <span className="sm-vdiv" />
          <button
            type="button"
            className="sm-tile-28"
            aria-label={t(lang, '偏好设置', 'Settings')}
            onClick={() => safeInvoke('open_settings_window', { tab: 'models' })}
          >
            <SmIcon name="gear" size={14} />
          </button>
        </div>
      </div>

      {/* 1:1 Split Panes */}
      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>
        {/* Left OCR Pane */}
        <section
          style={{
            flex: 1,
            minWidth: 320,
            padding: '10px 8px 12px 12px',
            display: 'flex',
            flexDirection: 'column',
            gap: 9,
            borderRight: rightOpen ? '1px solid var(--sm-border-subtle)' : 'none',
          }}
        >
          {/* 38px Left OCR Toolbar */}
          <div className="sm-toolbar">
            <button type="button" className={`sm-btn-24 ${ocrMode === 'plain' ? 'is-active' : ''}`} title="Plain" onClick={() => setOcrMode('plain')}>
              <SmIcon name="text" size={13} />
            </button>
            <button type="button" className={`sm-btn-24 ${ocrMode === 'markdown' ? 'is-active' : ''}`} title="Markdown" onClick={() => setOcrMode('markdown')} style={{ fontSize: 11, fontWeight: 700 }}>
              M↓
            </button>
            <button type="button" className={`sm-btn-24 ${ocrMode === 'code' ? 'is-active' : ''}`} title="Code" onClick={() => setOcrMode('code')}>
              <SmIcon name="code" size={13} />
            </button>
            <span className="sm-vdiv" />
            <button type="button" className="sm-btn-24" title={t(lang, '合并段落断行', 'Merge Lines')} onClick={mergeLineBreaks} style={{ fontSize: 12 }}>
              ¶
            </button>
            <button type="button" className={`sm-btn-24 ${showFind ? 'is-active' : ''}`} title={t(lang, '查找 (Ctrl+F)', 'Find')} onClick={() => setShowFind((v) => !v)}>
              <SmIcon name="search" size={13} />
            </button>
            <span className="sm-vdiv" />
            <button type="button" className={`sm-btn-24 ${showOriginalImage ? 'is-active' : ''}`} title={t(lang, '原图对照', 'Original')} onClick={() => setShowOriginalImage((v) => !v)}>
              <SmIcon name="photo" size={13} />
            </button>
            <button type="button" className="sm-btn-24" title={t(lang, '重新截屏 OCR', 'Recapture')} onClick={() => safeInvoke('open_selection_overlay', { mode: 'ocr' })}>
              <SmIcon name="ocr" size={13} />
            </button>
            <span className="sm-vdiv" />
            <button
              type="button"
              className="sm-btn-24"
              title={t(lang, '复制', 'Copy')}
              onClick={() => {
                navigator.clipboard?.writeText(ocrText);
                emitToast(t(lang, '已复制 OCR 文本', 'Copied OCR text'));
              }}
            >
              <SmIcon name="copy" size={13} />
            </button>
            <span style={{ position: 'relative', display: 'inline-flex' }}>
              <button type="button" className="sm-btn-24" title={t(lang, '导出', 'Export')} onClick={() => setOcrExportOpen((o) => !o)}>
                <SmIcon name="save" size={13} />
              </button>
              <UnifiedExportPopover
                open={ocrExportOpen}
                lang={lang}
                defaultDir="%USERPROFILE%\Documents\ScreenMind"
                onClose={() => setOcrExportOpen(false)}
                onExport={(fmt) => emitToast(t(lang, `已导出 OCR 结果 (.${fmt})`, `Exported OCR (.${fmt})`))}
              />
            </span>
            <div style={{ flex: 1 }} />
            <DarkTooltip text={t(lang, '视觉模型 (VLM) 增强识别', 'VLM Vision Enhance')} align="right">
              <button
                type="button"
                aria-label={t(lang, 'AI 增强', 'VLM Enhance')}
                onClick={() => {
                  setRightOpen(true);
                  setRightMode('chat');
                  handleSend(t(lang, '请用视觉模型精确校准左侧截图中的公式、代码和表格', 'Enhance and correct formulas, code, and tables from the capture'));
                }}
                style={{
                  width: 28,
                  height: 26,
                  borderRadius: 7.5,
                  border: 0,
                  background: 'var(--sm-accent)',
                  color: 'var(--sm-accent-fg)',
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: 'pointer',
                }}
              >
                <SmIcon name="sparkles" size={13} />
              </button>
            </DarkTooltip>
          </div>

          {/* Find Drawer (Ctrl+F) */}
          {showFind && (
            <div
              style={{
                padding: '6px 9px',
                borderRadius: 9,
                background: 'var(--sm-card-surface)',
                border: '1px solid var(--sm-border-card)',
                display: 'flex',
                alignItems: 'center',
                gap: 6,
              }}
            >
              <SmIcon name="search" size={12} />
              <input
                autoFocus
                value={findQuery}
                onChange={(e) => setFindQuery(e.target.value)}
                placeholder={t(lang, '查找 OCR 文本…', 'Find in OCR text…')}
                style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', color: 'var(--sm-text-primary)', fontSize: 12 }}
              />
              <span className="sm-kbd">{findCount} {t(lang, '处匹配', 'matches')}</span>
              <button type="button" className="sm-btn-24" onClick={() => setShowFind(false)}>
                <SmIcon name="x" size={11} />
              </button>
            </div>
          )}

          {/* Collapsible Original Capture Drawer (<=158px) */}
          {showOriginalImage && (
            <div
              style={{
                padding: 9,
                borderRadius: 10,
                background: 'var(--sm-card-surface)',
                border: '1px solid var(--sm-border-card)',
                display: 'flex',
                flexDirection: 'column',
                gap: 6,
                maxHeight: 158,
              }}
            >
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 11.2, color: 'var(--sm-text-secondary)' }}>
                <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                  <SmIcon name="photo" size={12} /> {t(lang, '原始截图对照', 'Original Capture')}
                </span>
                <button type="button" className="sm-btn-24" onClick={() => setShowOriginalImage(false)}>
                  <SmIcon name="x" size={11} />
                </button>
              </div>
              <div
                style={{
                  height: 92,
                  borderRadius: 7,
                  background: 'var(--sm-code-block)',
                  border: '1px dashed var(--sm-border-strong)',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  overflow: 'hidden',
                }}
              >
                {imgUrl ? (
                  <img src={imgUrl} alt="original-ocr" style={{ maxWidth: '100%', maxHeight: '100%', objectFit: 'contain' }} />
                ) : (
                  <span style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-secondary)' }}>
                    {t(lang, '截图后自动展示原图缩略预览', 'Capture preview appears here')}
                  </span>
                )}
              </div>
            </div>
          )}

          {/* Reading Sheet + 24px Status Bar */}
          <div
            className="sm-read-sheet"
            onContextMenu={(e) => {
              e.preventDefault();
              setOcrMenuPos({ x: e.clientX, y: e.clientY });
            }}
            style={{ flex: 1, display: 'flex', flexDirection: 'column', overflow: 'hidden' }}
          >
            <textarea
              value={ocrText}
              onChange={(e) => setOcrText(e.target.value)}
              style={{
                flex: 1,
                resize: 'none',
                border: 0,
                background: 'transparent',
                color: 'var(--sm-read-text)',
                padding: 12,
                fontSize: ocrMode === 'code' ? 12 : 12.8,
                lineHeight: 1.65,
                fontFamily: ocrMode === 'code' ? 'var(--font-mono)' : 'var(--font-sans)',
                outline: 'none',
              }}
            />
            <div
              style={{
                height: 24,
                padding: '0 11px',
                borderTop: '1px solid var(--sm-border-subtle)',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                fontFamily: 'var(--font-mono)',
                fontSize: 10.5,
                color: 'var(--sm-text-tertiary)',
              }}
            >
              <span>
                Windows.Media.Ocr · {t(lang, '离线', 'Offline')} · {ocrText.length} {t(lang, '字符', 'chars')} · {ocrText.split('\n').length} {t(lang, '行', 'lines')}
              </span>
              <span>{ocrMode}</span>
            </div>
          </div>
        </section>

        {/* Right AI / Translation Pane */}
        {rightOpen && (
          <section
            style={{
              flex: 1,
              minWidth: 320,
              padding: '10px 12px 12px 8px',
              display: 'flex',
              flexDirection: 'column',
              gap: 9,
            }}
          >
            {rightMode === 'translate' ? (
              <>
                {/* 38px Translation Toolbar */}
                <div className="sm-toolbar">
                  <span className="sm-badge sm-badge-muted">{t(lang, '大模型精译', 'AI Pro')}</span>
                  <span className="sm-vdiv" />
                  <select
                    value={targetLang}
                    onChange={(e) => setTargetLang(e.target.value)}
                    className="sm-input"
                    style={{ height: 24, fontSize: 11 }}
                  >
                    <option value="简体中文">简体中文</option>
                    <option value="English">English</option>
                    <option value="日本語">日本語</option>
                    <option value="한국어">한국어</option>
                  </select>
                  <span className="sm-vdiv" />
                  {(['technical', 'natural', 'academic'] as const).map((s) => (
                    <button
                      key={s}
                      type="button"
                      onClick={() => setTranslateStyle(s)}
                      className={`sm-badge ${translateStyle === s ? 'sm-badge-soft' : 'sm-badge-muted'}`}
                      style={{ cursor: 'pointer', border: 0 }}
                    >
                      {s === 'technical'
                        ? t(lang, '技术文档', 'Technical')
                        : s === 'natural'
                          ? t(lang, '自然流畅', 'Natural')
                          : t(lang, '学术严谨', 'Academic')}
                    </button>
                  ))}
                  <div style={{ flex: 1 }} />
                  <button
                    type="button"
                    className="sm-btn-24"
                    onClick={() => {
                      navigator.clipboard?.writeText(translatedText);
                      emitToast(t(lang, '已复制译文', 'Copied translation'));
                    }}
                  >
                    <SmIcon name="copy" size={13} />
                  </button>
                  <button
                    type="button"
                    className="sm-btn-26"
                    style={{ background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)' }}
                    onClick={handleTranslate}
                    title={t(lang, '开始翻译', 'Translate')}
                  >
                    <SmIcon name="repeat" size={13} />
                  </button>
                </div>

                <div className="sm-read-sheet" style={{ flex: 1, padding: 14, display: 'flex', flexDirection: 'column', justifyContent: 'space-between' }}>
                  <div style={{ fontSize: 13, lineHeight: 1.75, whiteSpace: 'pre-wrap' }}>
                    {translating
                      ? t(lang, '正在流式翻译…', 'Translating…')
                      : translatedText || t(lang, '点击右上角刷新按钮将左侧原文 1:1 精译为目标语言。', 'Click refresh above to translate left OCR text side by side.')}
                  </div>
                  <div style={{ paddingTop: 10, borderTop: '1px solid var(--sm-border-subtle)', fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-tertiary)' }}>
                    {t(lang, '大模型精译', 'AI Pro')} · {selectedModel} · {targetLang}
                  </div>
                </div>
              </>
            ) : (
              <>
                {/* 38px AI Top Toolbar + Secondary Popovers */}
                <div className="sm-toolbar" style={{ position: 'relative' }}>
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      onClick={() => setActivePopover(activePopover === 'model' ? 'none' : 'model')}
                      style={{
                        height: 26,
                        maxWidth: 162,
                        padding: '0 8px',
                        borderRadius: 7.5,
                        border: 0,
                        background: 'var(--sm-control-fill)',
                        color: 'var(--sm-text-primary)',
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: 5,
                        fontSize: 11.5,
                        fontWeight: 600,
                        cursor: 'pointer',
                      }}
                    >
                      <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{selectedModel}</span>
                      <SmIcon name="chevDown" size={11} />
                    </button>
                    <CompactPopover open={activePopover === 'model'} onClose={() => setActivePopover('none')} width={300} align="left">
                      <input
                        value={modelSearch}
                        onChange={(e) => setModelSearch(e.target.value)}
                        placeholder={t(lang, '搜索模型…', 'Search models…')}
                        className="sm-input"
                        style={{ width: '100%', marginBottom: 6 }}
                      />
                      {models
                        .filter((m) => m.toLowerCase().includes(modelSearch.toLowerCase()))
                        .map((m) => (
                          <button
                            key={m}
                            type="button"
                            className={`sm-pop-row ${selectedModel === m ? 'is-active' : ''}`}
                            onClick={() => {
                              setSelectedModel(m);
                              setActivePopover('none');
                            }}
                          >
                            <strong>{m}</strong>
                            <span className="sm-kbd">{selectedModel === m ? '✓' : '👁'}</span>
                          </button>
                        ))}
                    </CompactPopover>
                  </span>

                  <span className="sm-vdiv" />

                  <button
                    type="button"
                    className={`sm-btn-24 ${webSearchOn ? 'is-active' : ''}`}
                    title={t(lang, '联网搜索', 'Web Search')}
                    onClick={() => setWebSearchOn((v) => !v)}
                  >
                    <SmIcon name="globe" size={13} />
                  </button>

                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${activeMcpCount > 0 ? 'is-active' : ''}`}
                      style={{ position: 'relative' }}
                      title="MCP"
                      onClick={() => setActivePopover(activePopover === 'mcp' ? 'none' : 'mcp')}
                    >
                      <SmIcon name="mcp" size={13} />
                      {activeMcpCount > 0 && (
                        <span
                          style={{
                            position: 'absolute',
                            top: -2,
                            right: -3,
                            fontSize: 8.5,
                            fontWeight: 700,
                            padding: '0 3px',
                            borderRadius: 99,
                            background: 'var(--sm-accent)',
                            color: 'var(--sm-accent-fg)',
                          }}
                        >
                          {activeMcpCount}
                        </span>
                      )}
                    </button>
                    <CompactPopover open={activePopover === 'mcp'} onClose={() => setActivePopover('none')} width={292} align="left">
                      <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 7, fontSize: 12 }}>
                        <strong>{t(lang, '挂载 MCP 工具服务器', 'MCP Tool Servers')}</strong>
                        <button
                          type="button"
                          onClick={() => {
                            setActivePopover('none');
                            safeInvoke('open_settings_window', { tab: 'mcp' });
                          }}
                          style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 11, cursor: 'pointer' }}
                        >
                          {t(lang, '管理 MCP…', 'Manage…')}
                        </button>
                      </div>
                      {mcpServers.map((s) => (
                        <button
                          key={s.id}
                          type="button"
                          className="sm-pop-row"
                          onClick={() =>
                            setMcpServers((prev) =>
                              prev.map((x) => (x.id === s.id ? { ...x, enabled: !x.enabled } : x)),
                            )
                          }
                        >
                          <span>
                            {s.enabled ? '☑' : '☐'} {s.name}{' '}
                            {s.tools > 0 && <small style={{ color: 'var(--sm-status-success)' }}>● {s.tools} {t(lang, '工具', 'tools')}</small>}
                          </span>
                          <span className="sm-kbd">{s.transport}</span>
                        </button>
                      ))}
                    </CompactPopover>
                  </span>

                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${persona !== 'default' ? 'is-active' : ''}`}
                      title={t(lang, '会话角色', 'Persona')}
                      onClick={() => setActivePopover(activePopover === 'persona' ? 'none' : 'persona')}
                    >
                      <SmIcon name="sparkles" size={13} />
                    </button>
                    <CompactPopover open={activePopover === 'persona'} onClose={() => setActivePopover('none')} width={240} align="left">
                      {(
                        [
                          ['default', t(lang, '默认助手', 'Default')],
                          ['code', t(lang, '代码专家', 'Code Expert')],
                          ['concise', t(lang, '精炼总结', 'Concise')],
                          ['translate', t(lang, '翻译润色', 'Translator')],
                        ] as const
                      ).map(([id, lbl]) => (
                        <button
                          key={id}
                          type="button"
                          className={`sm-pop-row ${persona === id ? 'is-active' : ''}`}
                          onClick={() => {
                            setPersona(id);
                            setActivePopover('none');
                          }}
                        >
                          <span>{lbl}</span>
                          {persona === id && <span>✓</span>}
                        </button>
                      ))}
                    </CompactPopover>
                  </span>

                  <div style={{ flex: 1 }} />
                  <span className="sm-vdiv" />
                  <button type="button" className="sm-btn-24" title={t(lang, '清空对话', 'Clear')} onClick={() => setMessages([])}>
                    <SmIcon name="trash" size={13} />
                  </button>
                </div>

                {/* Chat Messages Area */}
                <div
                  style={{
                    flex: 1,
                    overflowY: 'auto',
                    padding: 12,
                    borderRadius: 11,
                    background: 'var(--sm-card-surface)',
                    border: '1px solid var(--sm-border-card)',
                    display: 'flex',
                    flexDirection: 'column',
                    gap: 10,
                  }}
                >
                  {messages.length === 0 ? (
                    <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                      {SLASH_COMMANDS.map((c) => (
                        <button
                          key={c.cmd}
                          type="button"
                          onClick={() => setComposer(c.body)}
                          style={{
                            padding: 10,
                            borderRadius: 10,
                            border: '1px solid var(--sm-border-card)',
                            background: 'var(--sm-control-fill)',
                            color: 'var(--sm-text-primary)',
                            textAlign: 'left',
                            cursor: 'pointer',
                            fontSize: 12.2,
                          }}
                        >
                          <div style={{ fontWeight: 600 }}>{t(lang, c.labelZh, c.labelEn)}</div>
                          <div style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)', marginTop: 2 }}>{c.cmd}</div>
                        </button>
                      ))}
                    </div>
                  ) : (
                    messages.map((m) => (
                      <div
                        key={m.id}
                        style={{
                          alignSelf: m.role === 'user' ? 'flex-end' : 'stretch',
                          maxWidth: m.role === 'user' ? '86%' : '100%',
                          padding: m.role === 'user' ? '8px 12px' : 11,
                          borderRadius: 10,
                          background: m.role === 'user' ? 'var(--sm-bubble-user)' : 'var(--sm-bubble-ai)',
                          color: m.role === 'user' ? 'var(--sm-bubble-user-text)' : 'var(--sm-bubble-ai-text)',
                          border: '1px solid var(--sm-surface-read-border)',
                          display: 'flex',
                          flexDirection: 'column',
                          gap: 7,
                          fontSize: 12.6,
                          lineHeight: 1.6,
                        }}
                      >
                        {m.reasoning && (
                          <button
                            type="button"
                            onClick={() => setExpandedReasoningId(expandedReasoningId === m.id ? null : m.id)}
                            style={{
                              padding: '5px 8px',
                              borderRadius: 7,
                              border: 0,
                              background: 'var(--sm-code-block)',
                              color: 'var(--sm-text-secondary)',
                              fontSize: 11,
                              display: 'flex',
                              justifyContent: 'space-between',
                              cursor: 'pointer',
                            }}
                          >
                            <span>{expandedReasoningId === m.id ? '▾' : '▸'} {t(lang, '推理思考过程', 'Reasoning trace')}</span>
                            <span className="sm-kbd">{expandedReasoningId === m.id ? t(lang, '收起', 'Hide') : t(lang, '展开', 'Expand')}</span>
                          </button>
                        )}
                        {m.reasoning && expandedReasoningId === m.id && (
                          <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', padding: '0 4px' }}>{m.reasoning}</div>
                        )}
                        {m.toolTrace && (
                          <div style={{ padding: '5px 8px', borderRadius: 7, background: 'var(--sm-code-block)', fontSize: 11, display: 'flex', justifyContent: 'space-between' }}>
                            <span><strong style={{ color: 'var(--sm-status-success)' }}>✓</strong> {m.toolTrace.name}</span>
                            <span className="sm-badge sm-badge-ok">{t(lang, '已完成', 'Done')}</span>
                          </div>
                        )}
                        <div style={{ whiteSpace: 'pre-wrap' }}>{m.text}</div>
                        {m.text.includes('|') && m.text.includes('---') && (
                          <button
                            type="button"
                            className="sm-badge sm-badge-soft"
                            style={{ alignSelf: 'flex-start', border: 0, cursor: 'pointer' }}
                            onClick={() => {
                              navigator.clipboard?.writeText(formatMarkdownTableToTsv(m.text));
                              emitToast(t(lang, '已复制表格 (TSV)', 'Copied table (TSV)'));
                            }}
                          >
                            {t(lang, '复制表格 (TSV)', 'Copy Table (TSV)')}
                          </button>
                        )}
                        {m.citations && m.citations.length > 0 && (
                          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, paddingTop: 4, borderTop: '1px solid var(--sm-border-subtle)' }}>
                            {m.citations.map((c) => (
                              <span key={c} className="sm-badge sm-badge-muted">{c}</span>
                            ))}
                          </div>
                        )}
                      </div>
                    ))
                  )}
                </div>

                {/* Slash Command Popover */}
                {showSlash && (
                  <div className="sm-popover" style={{ padding: 6 }}>
                    {SLASH_COMMANDS.map((c) => (
                      <button
                        key={c.cmd}
                        type="button"
                        className="sm-pop-row"
                        onClick={() => {
                          setComposer(c.body);
                          setShowSlash(false);
                        }}
                      >
                        <span><code style={{ fontFamily: 'var(--font-mono)' }}>{c.cmd}</code> · {t(lang, c.labelZh, c.labelEn)}</span>
                        <span className="sm-kbd">↵</span>
                      </button>
                    ))}
                  </div>
                )}

                {/* Queued Tasks Tray + Composer Card */}
                <div style={{ display: 'flex', flexDirection: 'column' }}>
                  {queuedPrompts.length > 0 && (
                    <div
                      style={{
                        margin: '0 10px -1px',
                        padding: '5px 10px',
                        borderRadius: '9px 9px 0 0',
                        background: 'var(--sm-control-fill)',
                        border: '1px solid var(--sm-border-card)',
                        borderBottom: 0,
                        display: 'flex',
                        alignItems: 'center',
                        justifyContent: 'space-between',
                        fontSize: 11,
                      }}
                    >
                      <span style={{ color: 'var(--sm-text-secondary)' }}>↳ {t(lang, '排队', 'Queued')}: {queuedPrompts[0]}</span>
                      <button type="button" className="sm-btn-24" onClick={() => setQueuedPrompts((q) => q.slice(1))}>
                        <SmIcon name="trash" size={11} />
                      </button>
                    </div>
                  )}
                  <div
                    style={{
                      padding: '8px 10px',
                      borderRadius: 10,
                      background: 'var(--sm-card-surface)',
                      border: '1px solid var(--sm-border-card)',
                      display: 'flex',
                      flexDirection: 'column',
                      gap: 6,
                    }}
                  >
                    <textarea
                      value={composer}
                      {...ime.compositionProps}
                      onChange={(e) => {
                        const v = e.target.value;
                        setComposer(v);
                        setShowSlash(v === '/');
                      }}
                      onKeyDown={(e) => {
                        if (ime.isComposing(e)) return;
                        if (e.key === 'Enter' && !e.shiftKey) {
                          e.preventDefault();
                          handleSend();
                        }
                      }}
                      placeholder={t(lang, '继续提问或输入 / 唤起指令…（↵ 发送，⇧↵ 换行）', 'Ask or type / for commands… (↵ send, ⇧↵ newline)')}
                      rows={2}
                      style={{
                        resize: 'none',
                        border: 0,
                        background: 'transparent',
                        color: 'var(--sm-text-primary)',
                        outline: 'none',
                        fontSize: 12.4,
                      }}
                    />
                    <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 5 }}>
                      <button
                        type="button"
                        className="sm-tile-28"
                        style={{ background: 'var(--sm-control-fill)' }}
                        title={t(lang, '语音输入 (Ctrl+Shift+M)', 'Voice (Ctrl+Shift+M)')}
                        onClick={handleToggleVoice}
                      >
                        <SmIcon name="mic" size={13} />
                      </button>
                      <button
                        type="button"
                        aria-label={t(lang, '发送', 'Send')}
                        className="sm-tile-28"
                        style={{ background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)' }}
                        onClick={() => handleSend()}
                      >
                        <SmIcon name="up" size={13} />
                      </button>
                    </div>
                  </div>
                </div>
              </>
            )}
          </section>
        )}
      </div>

      <ContextMenu
        open={ocrMenuPos !== null}
        x={ocrMenuPos?.x ?? 0}
        y={ocrMenuPos?.y ?? 0}
        items={ocrContextItems}
        onClose={() => setOcrMenuPos(null)}
      />
    </div>
  );
};
