import React, { useEffect, useMemo, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { WindowBrandBadge } from '../shared/BrandLogo';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { formatMarkdownTableToTsv, SLASH_COMMANDS, t } from '../shared/i18n';
import { ImagePreviewLightbox } from '../shared/ImagePreviewLightbox';
import {
  CompactPopover,
  ContextMenu,
  DarkTooltip,
  emitToast,
  handleTitlebarDoubleClick,
  handleTitlebarMouseDown,
  UnifiedExportPopover,
  WindowCaptionControls,
  type ContextMenuEntry,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';
import { SettingsWindow, type SettingsState } from './SettingsWindow';

interface ChatMessage {
  id: string;
  role: 'user' | 'assistant';
  text: string;
  reasoning?: string;
  reasoningSecs?: number;
  toolTrace?: { name: string; status: 'done' | 'pending_approval'; latencyMs?: number; output?: string; argsJson?: string };
  citations?: { idx: number; title: string; url: string }[];
  timestamp: string;
  modelId?: string;
  tokensIn?: number;
  tokensOut?: number;
  cachedTokens?: number;
  elapsedSecs?: number;
  tps?: number;
}

interface QuickPromptEntry {
  id: string;
  cmd: string;
  sfIcon: string;
  labelZh: string;
  labelEn: string;
  body: string;
}

const SELECTION_SEARCH_ENGINES = [
  { id: 'google', label: 'Google', url: 'https://www.google.com/search?q=' },
  { id: 'bing', label: 'Bing', url: 'https://www.bing.com/search?q=' },
  { id: 'baidu', label: '百度', url: 'https://www.baidu.com/s?wd=' },
  { id: 'github', label: 'GitHub', url: 'https://github.com/search?q=' },
  { id: 'zhihu', label: '知乎', url: 'https://www.zhihu.com/search?q=' },
  { id: 'stackoverflow', label: 'Stack Overflow', url: 'https://stackoverflow.com/search?q=' },
  { id: 'duckduckgo', label: 'DuckDuckGo', url: 'https://duckduckgo.com/?q=' },
];

function renderSimpleMarkdown(md: string, lang: AppLanguageId): React.ReactNode {
  const blocks = md.split(/(```[\s\S]*?```)/g);
  return blocks.map((block, bIdx) => {
    if (block.startsWith('```') && block.endsWith('```')) {
      const inner = block.slice(3, -3);
      const firstNl = inner.indexOf('\n');
      const codeLang = firstNl > -1 ? inner.slice(0, firstNl).trim() || 'code' : 'code';
      const codeBody = firstNl > -1 ? inner.slice(firstNl + 1) : inner;
      return (
        <div
          key={bIdx}
          style={{
            margin: '6px 0',
            borderRadius: 9,
            border: '1px solid var(--sm-border-subtle)',
            background: 'var(--sm-code-bg)',
            overflow: 'hidden',
          }}
        >
          <div
            style={{
              height: 26,
              padding: '0 9px',
              borderBottom: '1px solid var(--sm-border-subtle)',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'space-between',
              fontSize: 10.6,
              color: 'var(--sm-text-secondary)',
            }}
          >
            <span style={{ fontFamily: 'var(--font-mono)', fontWeight: 500 }}>{codeLang}</span>
            <button
              type="button"
              onClick={() => {
                navigator.clipboard?.writeText(codeBody);
                emitToast(t(lang, '已复制代码块', 'Copied code block'));
              }}
              style={{ border: 0, background: 'none', color: 'inherit', display: 'inline-flex', alignItems: 'center', gap: 4, fontSize: 10.5, cursor: 'pointer', padding: 0 }}
            >
              <CustomIcon name="copy_squares" size={11.5} /> {t(lang, '复制代码', 'Copy Code')}
            </button>
          </div>
          <pre style={{ margin: 0, padding: '8px 10px', fontFamily: 'var(--font-mono)', fontSize: 11.6, lineHeight: 1.5, overflowX: 'auto' }}>
            {codeBody}
          </pre>
        </div>
      );
    }

    // Detect Markdown table block
    const lines = block.split('\n');
    const tableStart = lines.findIndex((l, i) => l.trim().startsWith('|') && lines[i + 1]?.trim().match(/^\|[\s:|-]+\|$/));
    if (tableStart !== -1) {
      const tableLines = lines.slice(tableStart).filter((l) => l.trim().startsWith('|'));
      const headers = tableLines[0].slice(1, -1).split('|').map((c) => c.trim());
      const rows = tableLines.slice(2).map((r) => r.slice(1, -1).split('|').map((c) => c.trim()));
      const mdTable = tableLines.join('\n');
      const before = lines.slice(0, tableStart).join('\n').trim();
      return (
        <div key={bIdx} style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
          {before && <div style={{ whiteSpace: 'pre-wrap' }}>{before}</div>}
          <div style={{ borderRadius: 8, border: '1px solid var(--sm-border-subtle)', overflow: 'hidden', background: 'var(--sm-card-surface)' }}>
            <div style={{ height: 26, padding: '0 9px', background: 'var(--sm-code-bg)', borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 10.5, color: 'var(--sm-text-secondary)' }}>
              <span className="tabular">{t(lang, `表格 · ${rows.length} 行`, `Table · ${rows.length} rows`)}</span>
              <span style={{ display: 'inline-flex', gap: 8 }}>
                <button
                  type="button"
                  onClick={() => { navigator.clipboard?.writeText(formatMarkdownTableToTsv(mdTable)); emitToast(t(lang, '已复制表格 (TSV)', 'Copied Table (TSV)')); }}
                  style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 10.5, fontWeight: 600, cursor: 'pointer', padding: 0 }}
                >
                  {t(lang, '复制表格', 'Copy Table')}
                </button>
                <button
                  type="button"
                  onClick={() => { navigator.clipboard?.writeText(mdTable); emitToast(t(lang, '已复制 Markdown 表格', 'Copied Markdown Table')); }}
                  style={{ border: 0, background: 'none', color: 'var(--sm-text-secondary)', fontSize: 10.5, cursor: 'pointer', padding: 0 }}
                >
                  Markdown
                </button>
              </span>
            </div>
            <div style={{ overflowX: 'auto' }}>
              <table style={{ width: '100%', borderCollapse: 'collapse', fontSize: 11.6 }}>
                <thead>
                  <tr style={{ borderBottom: '1px solid var(--sm-border-subtle)', background: 'var(--sm-control-fill)' }}>
                    {headers.map((h, i) => (
                      <th key={i} style={{ padding: '5px 8px', textAlign: 'left', fontWeight: 600 }}>{h}</th>
                    ))}
                  </tr>
                </thead>
                <tbody>
                  {rows.map((r, ri) => (
                    <tr key={ri} style={{ borderTop: ri > 0 ? '1px solid var(--sm-border-subtle)' : undefined }}>
                      {r.map((cell, ci) => (
                        <td key={ci} style={{ padding: '5px 8px' }}>{cell}</td>
                      ))}
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
          </div>
        </div>
      );
    }

    return (
      <div key={bIdx} style={{ whiteSpace: 'pre-wrap' }}>
        {lines.map((line, lIdx) => {
          if (line.startsWith('### ')) return <div key={lIdx} style={{ fontSize: 13.5, fontWeight: 700, margin: '6px 0 2px' }}>{line.slice(4)}</div>;
          if (line.startsWith('## ')) return <div key={lIdx} style={{ fontSize: 14.5, fontWeight: 700, margin: '8px 0 3px' }}>{line.slice(3)}</div>;
          if (line.startsWith('# ')) return <div key={lIdx} style={{ fontSize: 15.5, fontWeight: 700, margin: '8px 0 4px' }}>{line.slice(2)}</div>;
          if (line.startsWith('- ') || line.startsWith('• ')) {
            return <div key={lIdx} style={{ paddingLeft: 10 }}>• {line.slice(2)}</div>;
          }
          return <React.Fragment key={lIdx}>{line}{lIdx < lines.length - 1 ? '\n' : ''}</React.Fragment>;
        })}
      </div>
    );
  });
}

interface PendingMcpApproval {
  id: string;
  server: string;
  tool: string;
  argsJson: string;
}

const OCR_FONT_CYCLE = [13.5, 15.0, 17.0] as const;

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 03:
 * - 1080×700 Split Workbench (460px collapsed) with 5px draggable divider
 * - Left OCR Toolbar: ALL 16 Icon Buttons + 28×26 VLM CTA = 17 controls (export = `square.and.arrow.down`)
 * - Left Sheet: 13.5pt default OCR body (13.5/15/17 cycle), 23px status bar, 12-action + 3-sep context menu
 * - Right AI Toolbar: ModelPill (<=162px) + ALL 12 Icon Buttons (incl. `plus.circle`) = 13 controls
 * - OUTSIDE-BUBBLE 25×25 4-icon User bar & 7-icon Assistant bar (left-aligned timestamp right after `...`)
 * - OUTSIDE-BUBBLE Inline Mutating MCP Approval Card (red `拒绝` left / `本会话允许该工具` + `允许一次` right)
 * - Clean Composer (zero stale chips, `/summarize` `/explain-code` `/diagnose-error` `/extract-table`, clipboard ref & voice)
 * - Full secondary popovers (Model, Web Search, MCP Mount, Persona 5 presets, History, Clipboard Ref, Usage HUD).
 */
export const OCRAISplitWindow: React.FC<{
  lang: AppLanguageId;
  theme?: AppThemeId;
  logo?: AppLogoStyleId;
  settingsState?: SettingsState;
  onChangeSettings?: (patch: Partial<SettingsState>) => void;
  hotkeyConflicts?: Record<string, string>;
}> = ({ lang, theme = 'mist_frosted', logo = 's_flow_flame', settingsState, onChangeSettings, hotkeyConflicts }) => {
  const [embeddedSettingsTab, setEmbeddedSettingsTab] = useState<string | null>(null);
  const [rightMode, setRightMode] = useState<'chat' | 'translate'>('chat');
  const [rightOpen, setRightOpen] = useState(true);
  const [windowPinned, setWindowPinned] = useState(false);
  const [ocrMode, setOcrMode] = useState<'plain' | 'layout' | 'code'>('plain');
  const [ocrFontIdx, setOcrFontIdx] = useState(0);
  const [showFind, setShowFind] = useState(false);
  const [findQuery, setFindQuery] = useState('');
  const [showOriginalImage, setShowOriginalImage] = useState(false);
  const [lightboxOpen, setLightboxOpen] = useState(false);
  const [capturedImagePath, setCapturedImagePath] = useState<string | null>(null);
  const [ocrText, setOcrText] = useState(
    t(lang, '按 Ctrl+Shift+O 框选屏幕即可离线识别文字。', 'Press Ctrl+Shift+O to capture and recognize text offline.'),
  );
  const [ocrHistory, setOcrHistory] = useState<string[]>([]);
  const [ocrExportOpen, setOcrExportOpen] = useState(false);
  const [ocrMenuPos, setOcrMenuPos] = useState<{ x: number; y: number } | null>(null);

  // Right AI state + ALL 10 secondary popovers
  const [activePopover, setActivePopover] = useState<
    'none' | 'model' | 'web' | 'mcp' | 'persona' | 'quickprompts' | 'history' | 'clipref' | 'selsearch' | 'usage'
  >('none');
  const [selectedModel, setSelectedModel] = useState('claude-sonnet-4');
  const [modelSearch, setModelSearch] = useState('');
  const [models] = useState([
    { id: 'claude-sonnet-4', provider: 'Anthropic', vision: true, reasoning: true },
    { id: 'gpt-4.1-mini', provider: 'OpenAI', vision: true, reasoning: false },
    { id: 'gemini-2.5-flash', provider: 'Gemini', vision: true, reasoning: true },
    { id: 'qwen3-vl-plus', provider: 'OpenAI-Compat', vision: true, reasoning: true },
    { id: 'ollama/qwen2.5', provider: 'Ollama', vision: false, reasoning: false },
  ]);
  const [webSearchOn, setWebSearchOn] = useState(true);
  const [webEngineToggles, setWebEngineToggles] = useState<Record<string, boolean>>({
    bing: true,
    google: true,
    baidu: true,
    tavily: false,
  });
  const [mcpServers, setMcpServers] = useState([
    { id: 'github-mcp', name: 'github-mcp', transport: 'STREAMABLE-HTTP', tools: 14, enabled: true, needsAuth: false },
    { id: 'filesystem', name: 'filesystem', transport: 'STDIO', tools: 9, enabled: true, needsAuth: false },
    { id: 'notion-mcp', name: 'notion-mcp', transport: 'SSE', tools: 0, enabled: false, needsAuth: true },
  ]);
  const [persona, setPersona] = useState<'default' | 'code' | 'concise' | 'translate' | 'writer'>('default');
  const [customPrompts, setCustomPrompts] = useState<QuickPromptEntry[]>(
    SLASH_COMMANDS.map((c, idx) => ({ id: `qp-${idx}`, ...c })),
  );
  const [newPromptName, setNewPromptName] = useState('');
  const [newPromptBody, setNewPromptBody] = useState('');
  const [composer, setComposer] = useState('');
  const [isStreaming, setIsStreaming] = useState(false);
  const [attachedChips, setAttachedChips] = useState<{ id: string; kind: 'file' | 'image'; label: string }[]>([]);
  const [recordingVoice, setRecordingVoice] = useState(false);
  const [showSlash, setShowSlash] = useState(false);
  const [queuedPrompts, setQueuedPrompts] = useState<string[]>([]);
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const [expandedReasoningId, setExpandedReasoningId] = useState<string | null>(null);
  const [expandedToolId, setExpandedToolId] = useState<string | null>(null);
  const [pendingApproval, setPendingApproval] = useState<PendingMcpApproval | null>(null);
  const [usageMsgId, setUsageMsgId] = useState<string | null>(null);
  const [clipRefFilter, setClipRefFilter] = useState('all');
  const [showScrollToBottom, setShowScrollToBottom] = useState(false);
  const chatScrollRef = useRef<HTMLDivElement | null>(null);

  // Translation state
  const [translateEngine, setTranslateEngine] = useState('ai');
  const [sourceLang, setSourceLang] = useState('自动检测');
  const [translateStyle, setTranslateStyle] = useState<'technical' | 'natural' | 'academic'>('technical');
  const [targetLang, setTargetLang] = useState('简体中文');
  const [translatedText, setTranslatedText] = useState('');
  const [translating, setTranslating] = useState(false);

  const ime = useImeGuard();
  const ocrFontSize = OCR_FONT_CYCLE[ocrFontIdx];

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
    setTranslatedText(res || `[${styleLabel} · ${targetLang}] ${ocrText}`);
  };

  const handleSend = async (overrideText?: string) => {
    const trimmed = (overrideText ?? composer).trim();
    if (!trimmed) return;
    if (isStreaming && !overrideText) {
      setQueuedPrompts((q) => [...q, trimmed]);
      setComposer('');
      setShowSlash(false);
      emitToast(t(lang, '已加入发送队列，可点击「引导」插队', 'Queued prompt while streaming'));
      return;
    }
    const now = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    const userMsg: ChatMessage = { id: `u-${Date.now()}`, role: 'user', text: trimmed, timestamp: now };
    const nextMsgs = [...messages, userMsg];
    setMessages(nextMsgs);
    if (!overrideText) {
      setComposer('');
      setAttachedChips([]);
    }
    setShowSlash(false);

    const cfg = await safeInvoke<{
      defaultAiProviderId: string;
      customAiBaseUrl: string;
      defaultAiModelName: string;
    }>('get_settings');

    if (cfg && cfg.customAiBaseUrl && (cfg.defaultAiModelName || selectedModel)) {
      setIsStreaming(true);
      try {
        await safeInvoke('ai_stream_chat', {
          providerId: cfg.defaultAiProviderId,
          baseUrl: cfg.customAiBaseUrl,
          model: cfg.defaultAiModelName || selectedModel,
          messages: nextMsgs.map((m) => ({ role: m.role, content: m.text })),
          systemPrompt: ocrText ? `参考左侧 OCR 文本：\n${ocrText}` : null,
        });
        setIsStreaming(false);
        return;
      } catch (e) {
        setIsStreaming(false);
        setMessages((prev) => [
          ...prev,
          { id: `e-${Date.now()}`, role: 'assistant', text: String(e), timestamp: now },
        ]);
        return;
      }
    }

    if (/create_issue|写入|issue/i.test(trimmed)) {
      setPendingApproval({
        id: `mcp-${Date.now()}`,
        server: 'github',
        tool: 'create_issue',
        argsJson: JSON.stringify({ title: trimmed.slice(0, 48), labels: ['windows'] }),
      });
    }

    setMessages((prev) => [
      ...prev,
      {
        id: `a-${Date.now()}`,
        role: 'assistant',
        reasoning: t(lang, '已结合左侧 OCR 上下文与当前角色组织回答。', 'Synthesized OCR context and active persona.'),
        reasoningSecs: 1.4,
        toolTrace: webSearchOn
          ? {
              name: 'web_search / bing',
              status: 'done',
              latencyMs: 148,
              output: JSON.stringify({ query: trimmed.slice(0, 40), engine: 'Bing (Zero-Key)', hits: 3 }, null, 2),
            }
          : undefined,
        text: t(
          lang,
          `已收到请求（模型：${selectedModel} · 联网搜索：${webSearchOn ? '已开启' : '关闭'}）。请先在「偏好设置 → 大模型」配置 API Key 或本地 Ollama 地址以开启真实流式推理。`,
          `Prompt queued (${selectedModel} · Web Search: ${webSearchOn ? 'On' : 'Off'}). Configure an API key or local Ollama endpoint in Settings → AI Models to stream live responses.`,
        ),
        citations: webSearchOn
          ? [{ idx: 1, title: 'Bing Zero-Key Search', url: 'https://www.bing.com' }]
          : undefined,
        timestamp: now,
        modelId: selectedModel,
        tokensIn: 614,
        tokensOut: 289,
        cachedTokens: 320,
        elapsedSecs: 1.8,
        tps: 74.2,
      },
    ]);
  };

  const updateOcrWithHistory = (nextText: string) => {
    setOcrHistory((h) => [...h.slice(-19), ocrText]);
    setOcrText(nextText);
  };

  const mergeLineBreaks = () => {
    updateOcrWithHistory(ocrText.replace(/([^\n。！？.!?])\n([^\n])/g, '$1 $2'));
    emitToast(t(lang, '已智能合并段落断行', 'Merged paragraph line breaks'));
  };

  const cleanWhitespace = () => {
    updateOcrWithHistory(ocrText.replace(/[ \t]{2,}/g, ' ').trim());
    emitToast(t(lang, '已清理多余空格', 'Cleaned extra whitespace'));
  };

  const findCount = useMemo(() => {
    if (!findQuery.trim()) return 0;
    const escaped = findQuery.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    return (ocrText.match(new RegExp(escaped, 'gi')) || []).length;
  }, [findQuery, ocrText]);

  const activeMcpCount = mcpServers.filter((s) => s.enabled).length;
  const imgUrl = capturedImagePath && isTauriRuntime() ? convertFileSrc(capturedImagePath) : null;

  // Complete 12 Actions + 3 Separators OCR Context Menu (verbatim blueprint)
  const ocrContextItems: ContextMenuEntry[] = [
    { id: 'cut', label: t(lang, '剪切', 'Cut'), shortcut: 'Ctrl+X', onSelect: () => { navigator.clipboard?.writeText(ocrText); updateOcrWithHistory(''); } },
    { id: 'copy', label: t(lang, '复制', 'Copy'), shortcut: 'Ctrl+C', onSelect: () => { navigator.clipboard?.writeText(ocrText); emitToast(t(lang, '已复制', 'Copied')); } },
    { id: 'copy-all', label: t(lang, '复制全部文本', 'Copy All Text'), onSelect: () => { navigator.clipboard?.writeText(ocrText); emitToast(t(lang, '已复制全部 OCR 文本', 'Copied all OCR text')); } },
    { id: 'paste', label: t(lang, '粘贴', 'Paste'), shortcut: 'Ctrl+V', onSelect: () => emitToast(t(lang, '请使用 Ctrl+V 粘贴', 'Use Ctrl+V to paste')) },
    { id: 'select-all', label: t(lang, '全选', 'Select All'), shortcut: 'Ctrl+A', onSelect: () => {} },
    { type: 'sep' },
    { id: 'undo', label: t(lang, '撤销', 'Undo'), shortcut: 'Ctrl+Z', onSelect: () => { if (ocrHistory.length) { setOcrText(ocrHistory[ocrHistory.length - 1]); setOcrHistory((h) => h.slice(0, -1)); } } },
    { id: 'redo', label: t(lang, '重做', 'Redo'), shortcut: 'Ctrl+Shift+Z', onSelect: () => {} },
    { type: 'sep' },
    { id: 'merge', label: t(lang, '智能合并段落断行', 'Merge Paragraph Line Breaks'), onSelect: mergeLineBreaks },
    { id: 'clean', label: t(lang, '清理多余空格', 'Clean Extra Whitespace'), onSelect: cleanWhitespace },
    { id: 'speak', label: t(lang, '系统语音朗读', 'Speak Text'), onSelect: () => emitToast(t(lang, '已触发系统朗读', 'Speaking text')) },
    { type: 'sep' },
    { id: 'to-translate', label: t(lang, '送去右侧翻译对照', 'Send to Right Translation'), onSelect: () => { setRightOpen(true); setRightMode('translate'); handleTranslate(); } },
    { id: 'to-ai', label: t(lang, '送去右侧 AI 问答', 'Send to Right AI Chat'), onSelect: () => { setRightOpen(true); setRightMode('chat'); } },
  ];

  const latestAssistantMsg = [...messages].reverse().find((m) => m.role === 'assistant');

  const openInlineOrStandaloneSettings = (tab: string) => {
    if (settingsState && onChangeSettings) {
      setEmbeddedSettingsTab(tab);
    } else {
      safeInvoke('open_settings_window', { tab });
    }
  };

  if (embeddedSettingsTab && settingsState && onChangeSettings) {
    return (
      <SettingsWindow
        initialTab={embeddedSettingsTab}
        state={settingsState}
        onChange={onChangeSettings}
        hotkeyConflicts={hotkeyConflicts}
        embedded
        onBack={() => setEmbeddedSettingsTab(null)}
        pinned={windowPinned}
        onTogglePin={() => {
          const next = !windowPinned;
          setWindowPinned(next);
          if (isTauriRuntime()) getCurrentWindow().setAlwaysOnTop(next).catch(() => {});
          emitToast(next ? t(lang, '已置顶窗口', 'Window pinned') : t(lang, '已取消置顶', 'Window unpinned'));
        }}
      />
    );
  }

  return (
    <div
      className="sm-win"
      style={{
        display: 'flex',
        flexDirection: 'column',
        width: '100%',
        height: '100%',
        borderRadius: 8,
        overflow: 'hidden',
      }}
    >
      {/* 44px Unified Single-Row Titlebar with 196×30 Center Switch & Theme-Adapted Caption Controls */}
      <div
        data-tauri-drag-region
        onMouseDown={handleTitlebarMouseDown}
        onDoubleClick={handleTitlebarDoubleClick}
        style={{
          height: 44,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 10px 0 14px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-titlebar-bg)',
          position: 'relative',
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
          <WindowBrandBadge theme={theme} logo={logo} size={18} />
          <strong style={{ fontSize: 13.2, fontWeight: 600 }}>
            {t(lang, '识别结果', 'OCR Result')}
          </strong>
        </div>

        {rightOpen && (
          <div
            className="sm-segmented"
            style={{ position: 'absolute', left: '50%', transform: 'translateX(-50%)', width: 196, height: 30, padding: 2 }}
          >
            <button
              type="button"
              data-selected={rightMode === 'chat' ? 'true' : 'false'}
              className="sm-segmented-btn"
              style={{ flex: 1, height: 24, borderRadius: 6, fontSize: 12.2, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', gap: 5, padding: '0 8px' }}
              onClick={() => setRightMode('chat')}
            >
              <SfIcon name="sparkles" pt={11.5} /> {t(lang, 'AI 问答', 'AI Chat')}
            </button>
            <button
              type="button"
              data-selected={rightMode === 'translate' ? 'true' : 'false'}
              className="sm-segmented-btn"
              style={{ flex: 1, height: 24, borderRadius: 6, fontSize: 12.2, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', gap: 5, padding: '0 8px' }}
              onClick={() => setRightMode('translate')}
            >
              <SfIcon name="character.book.closed" pt={11.5} /> {t(lang, '翻译对照', 'Translate')}
            </button>
          </div>
        )}

        <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
          <DarkTooltip text={t(lang, '收起 / 展开右栏 (Ctrl+I)', 'Toggle Right Pane (Ctrl+I)')} align="right">
            <button
              type="button"
              aria-label="Toggle Right Pane"
              className={`sm-tile-28-r7 ${rightOpen ? 'is-soft-active' : ''}`}
              onClick={() => setRightOpen((v) => !v)}
            >
              <SfIcon name="sidebar.right" pt={13} />
            </button>
          </DarkTooltip>
          <span className="sm-vdiv" />
          <button
            type="button"
            className="sm-tile-28-r7"
            aria-label={t(lang, '偏好设置', 'Settings')}
            onClick={() => openInlineOrStandaloneSettings('models')}
          >
            <SfIcon name="gearshape" pt={13} />
          </button>
          <button
            type="button"
            className={`sm-tile-28-r7 ${windowPinned ? 'is-soft-active' : ''}`}
            aria-label={t(lang, '置顶', 'Pin')}
            onClick={() => {
              const next = !windowPinned;
              setWindowPinned(next);
              if (isTauriRuntime()) getCurrentWindow().setAlwaysOnTop(next).catch(() => {});
              emitToast(next ? t(lang, '已置顶窗口', 'Window pinned') : t(lang, '已取消置顶', 'Window unpinned'));
            }}
          >
            <SfIcon name={windowPinned ? 'pin.fill' : 'pin'} pt={12.5} />
          </button>
          <span className="sm-vdiv" />
          <WindowCaptionControls lang={lang} />
        </div>
      </div>

      {/* 1:1 Split Panes with exact 5px Split Divider */}
      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>
        {/* Left OCR Pane */}
        <section
          style={{
            flex: 1,
            minWidth: 320,
            padding: '10px 12px 12px',
            display: 'flex',
            flexDirection: 'column',
            gap: 8,
            background: 'var(--sm-pane-bg)',
          }}
        >
          {/* Left OCR Toolbar: ALL 16 Icon Buttons + 28×26 VLM CTA = EXACT 17 Controls */}
          <div className="sm-toolbar" data-testid="split-left-toolbar">
            <button type="button" className={`sm-btn-24 ${ocrMode === 'plain' ? 'is-active' : ''}`} title={t(lang, '纯文本', 'Plain')} onClick={() => setOcrMode('plain')}>
              <SfIcon name="text.alignleft" pt={12.5} />
            </button>
            <button type="button" className={`sm-btn-24 ${ocrMode === 'layout' ? 'is-active' : ''}`} title={t(lang, '排版视图', 'Layout')} onClick={() => setOcrMode('layout')}>
              <SfIcon name="doc.richtext" pt={12.5} />
            </button>
            <button type="button" className={`sm-btn-24 ${ocrMode === 'code' ? 'is-active' : ''}`} title={t(lang, '代码等宽', 'Code')} onClick={() => setOcrMode('code')}>
              <SfIcon name="chevron.left.forwardslash.chevron.right" pt={12.5} />
            </button>
            <span className="sm-vdiv" />
            <button type="button" className="sm-btn-24" title={t(lang, '合并段落断行', 'Merge Lines')} onClick={mergeLineBreaks}>
              <SfIcon name="text.line.first.and.arrowtriangle.forward" pt={12.5} />
            </button>
            <button type="button" className="sm-btn-24" title={t(lang, '清理多余空格', 'Clean Spaces')} onClick={cleanWhitespace}>
              <SfIcon name="wand.and.rays" pt={12.5} />
            </button>
            <button
              type="button"
              className="sm-btn-24"
              title={t(lang, `切换字号 (${ocrFontSize}pt)`, `Font Size (${ocrFontSize}pt)`)}
              onClick={() => setOcrFontIdx((i) => (i + 1) % OCR_FONT_CYCLE.length)}
            >
              <SfIcon name="textformat.size" pt={12.5} />
            </button>
            <button type="button" className="sm-btn-24" title={t(lang, '朗读文本', 'Speak')} onClick={() => emitToast(t(lang, '已触发系统朗读', 'Speaking text'))}>
              <SfIcon name="speaker.wave.2" pt={12.5} />
            </button>
            <button type="button" className={`sm-btn-24 ${showFind ? 'is-active' : ''}`} title={t(lang, '查找 (Ctrl+F)', 'Find (Ctrl+F)')} onClick={() => setShowFind((v) => !v)}>
              <SfIcon name="doc.text.magnifyingglass" pt={12.5} />
            </button>
            <span className="sm-vdiv" />
            <button type="button" className={`sm-btn-24 ${showOriginalImage ? 'is-active' : ''}`} title={t(lang, '原图对照', 'Original Image')} onClick={() => setShowOriginalImage((v) => !v)}>
              <SfIcon name="photo" pt={12.5} />
            </button>
            <button type="button" className="sm-btn-24" title={t(lang, '重新截屏 OCR', 'Re-Capture')} onClick={() => safeInvoke('open_selection_overlay', { mode: 'ocr' })}>
              <SfIcon name="viewfinder" pt={12.5} />
            </button>
            <span className="sm-vdiv" />
            <span style={{ position: 'relative', display: 'inline-flex' }}>
              <button
                type="button"
                className={`sm-btn-24 ${activePopover === 'selsearch' ? 'is-active' : ''}`}
                title={t(lang, '划词检索', 'Selection Search')}
                onClick={() => setActivePopover(activePopover === 'selsearch' ? 'none' : 'selsearch')}
              >
                <SfIcon name="magnifyingglass" pt={12.5} />
              </button>
              <CompactPopover open={activePopover === 'selsearch'} onClose={() => setActivePopover('none')} width={224} align="left">
                <div style={{ fontSize: 11.2, fontWeight: 600, color: 'var(--sm-text-secondary)', padding: '2px 6px 5px' }}>
                  {t(lang, '7 引擎划词检索', 'Selection Web Lookup')}
                </div>
                {SELECTION_SEARCH_ENGINES.map((eng) => (
                  <button
                    key={eng.id}
                    type="button"
                    className="sm-pop-row"
                    onClick={() => {
                      const q = encodeURIComponent(ocrText.slice(0, 120));
                      window.open(`${eng.url}${q}`, '_blank', 'noopener,noreferrer');
                      setActivePopover('none');
                      emitToast(t(lang, `已用 ${eng.label} 检索`, `Searched with ${eng.label}`));
                    }}
                  >
                    <span>{eng.label}</span>
                    <SfIcon name="arrow.up.right" pt={10} />
                  </button>
                ))}
              </CompactPopover>
            </span>
            <button
              type="button"
              className="sm-btn-24"
              title={t(lang, '复制全部', 'Copy All')}
              onClick={() => {
                navigator.clipboard?.writeText(ocrText);
                emitToast(t(lang, '已复制 OCR 文本', 'Copied OCR text'));
              }}
            >
              <CustomIcon name="copy_squares" size={13} />
            </button>
            <button
              type="button"
              className="sm-btn-24"
              title={t(lang, '送去翻译', 'Send Translate')}
              onClick={() => {
                setRightOpen(true);
                setRightMode('translate');
                handleTranslate();
              }}
            >
              <SfIcon name="character.book.closed" pt={12.5} />
            </button>
            <button
              type="button"
              className="sm-btn-24"
              title={t(lang, '送去 AI 问答', 'Send AI')}
              onClick={() => {
                setRightOpen(true);
                setRightMode('chat');
              }}
            >
              <SfIcon name="bubble.left.and.text.bubble.right" pt={12.5} />
            </button>
            <span style={{ position: 'relative', display: 'inline-flex' }}>
              <button type="button" className="sm-btn-24" title={t(lang, '导出', 'Export')} onClick={() => setOcrExportOpen((o) => !o)}>
                <SfIcon name="square.and.arrow.down" pt={12.5} />
              </button>
              <UnifiedExportPopover
                open={ocrExportOpen}
                lang={lang}
                defaultDir="%USERPROFILE%\Documents\ScreenMind"
                onClose={() => setOcrExportOpen(false)}
                onExport={(fmt) => emitToast(t(lang, `已导出 OCR 结果 (.${fmt})`, `Exported OCR (.${fmt})`))}
              />
            </span>
            <button
              type="button"
              className="sm-btn-24"
              title={t(lang, '打开超级剪贴板', 'Open Clipboard')}
              onClick={() => safeInvoke('toggle_clipboard_panel')}
            >
              <SfIcon name="clipboard" pt={12.5} />
            </button>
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
                  flexShrink: 0,
                  cursor: 'pointer',
                }}
              >
                <SfIcon name="sparkles" pt={12.5} />
              </button>
            </DarkTooltip>
          </div>

          {/* Find Drawer (Ctrl+F) */}
          {showFind && (
            <div className="sm-card" style={{ padding: '6px 10px', borderRadius: 9, display: 'flex', alignItems: 'center', gap: 8 }}>
              <SfIcon name="magnifyingglass" pt={12} />
              <input
                autoFocus
                value={findQuery}
                onChange={(e) => setFindQuery(e.target.value)}
                placeholder={t(lang, '查找 OCR 文本…', 'Find in OCR text…')}
                style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', color: 'var(--sm-text-primary)', fontSize: 12 }}
              />
              <span className="sm-kbd">{findCount}</span>
              <button type="button" className="sm-btn-24" style={{ width: 22, height: 22 }}><SfIcon name="chevron.up" pt={10.5} /></button>
              <button type="button" className="sm-btn-24" style={{ width: 22, height: 22 }}><SfIcon name="chevron.down" pt={10.5} /></button>
              <button type="button" className="sm-btn-24" style={{ width: 22, height: 22 }} onClick={() => setShowFind(false)}><SfIcon name="xmark" pt={10.5} /></button>
            </div>
          )}

          {/* Collapsible Original Capture Drawer */}
          {showOriginalImage && (
            <div className="sm-card" style={{ padding: 9, borderRadius: 10, display: 'flex', flexDirection: 'column', gap: 6 }}>
              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 11, fontWeight: 500, color: 'var(--sm-text-secondary)' }}>
                <span className="tabular" style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                  <SfIcon name="photo" pt={11.5} /> {t(lang, '原始截图对照', 'Original Capture')}
                </span>
                <span style={{ display: 'inline-flex', gap: 4 }}>
                  <button
                    type="button"
                    className="sm-btn-24"
                    style={{ width: 20, height: 20 }}
                    title={t(lang, '点击放大预览', 'Zoom Preview')}
                    onClick={() => setLightboxOpen(true)}
                  >
                    <SfIcon name="arrow.up.left.and.arrow.down.right" pt={10.5} />
                  </button>
                  <button type="button" className="sm-btn-24" style={{ width: 20, height: 20 }} onClick={() => setShowOriginalImage(false)}>
                    <SfIcon name="chevron.up" pt={10.5} />
                  </button>
                </span>
              </div>
              <div
                onClick={() => imgUrl && setLightboxOpen(true)}
                style={{ height: 132, borderRadius: 7, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'center', overflow: 'hidden', position: 'relative', cursor: imgUrl ? 'zoom-in' : 'default' }}
              >
                {imgUrl ? (
                  <>
                    <img src={imgUrl} alt="original-ocr" style={{ maxWidth: '100%', maxHeight: '100%', objectFit: 'contain' }} />
                    <span style={{ position: 'absolute', right: 7, bottom: 7, padding: '2px 7px', borderRadius: 999, background: 'color-mix(in srgb,var(--sm-accent) 90%,transparent)', color: 'var(--sm-accent-fg)', fontSize: 10, fontWeight: 500 }}>
                      {t(lang, '点击放大预览', 'Click to Zoom')}
                    </span>
                  </>
                ) : (
                  <span style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-secondary)' }}>
                    {t(lang, '截图后自动展示原图缩略预览', 'Captured Region Preview')}
                  </span>
                )}
              </div>
            </div>
          )}

          {/* Reading Sheet (13.5pt default + exact 23px Status Bar) */}
          <div
            className="sm-read-sheet"
            onContextMenu={(e) => {
              e.preventDefault();
              setOcrMenuPos({ x: e.clientX, y: e.clientY });
            }}
            style={{ flex: 1, display: 'flex', flexDirection: 'column', overflow: 'hidden' }}
          >
            {ocrMode === 'layout' ? (
              <div
                data-testid="ocr-markdown-rendered"
                style={{
                  flex: 1,
                  padding: '12px 14px',
                  fontSize: ocrFontSize,
                  lineHeight: 1.56,
                  color: 'var(--sm-read-text)',
                  overflowY: 'auto',
                  userSelect: 'text',
                }}
              >
                {renderSimpleMarkdown(ocrText, lang)}
              </div>
            ) : (
              <textarea
                value={ocrText}
                onChange={(e) => setOcrText(e.target.value)}
                style={{
                  flex: 1,
                  resize: 'none',
                  border: 0,
                  background: 'transparent',
                  color: 'var(--sm-read-text)',
                  padding: '12px 14px',
                  fontSize: ocrMode === 'code' ? 12.7 : ocrFontSize,
                  lineHeight: 1.56,
                  fontFamily: ocrMode === 'code' ? 'var(--font-mono)' : 'var(--font-sans)',
                  outline: 'none',
                }}
              />
            )}
            <div
              className="tabular"
              style={{
                height: 23,
                padding: '0 11px',
                borderTop: '1px solid var(--sm-border-subtle)',
                background: 'var(--sm-read-footer-bg)',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                fontFamily: 'var(--font-mono)',
                fontSize: 10.5,
                color: 'var(--sm-read-text2)',
              }}
            >
              <span>
                Windows.Media.Ocr · {t(lang, '离线', 'Offline')} · {ocrText.length} {t(lang, '字符', 'chars')} · {ocrText.split('\n').length} {t(lang, '行', 'lines')}
              </span>
              <button
                type="button"
                aria-label="Undo OCR"
                onClick={() => {
                  if (ocrHistory.length) {
                    setOcrText(ocrHistory[ocrHistory.length - 1]);
                    setOcrHistory((h) => h.slice(0, -1));
                  }
                }}
                style={{ border: 0, background: 'none', color: 'inherit', display: 'inline-flex', cursor: 'pointer', padding: 0 }}
              >
                <SfIcon name="arrow.uturn.backward" pt={11} />
              </button>
            </div>
          </div>
        </section>

        {rightOpen && <div className="sm-split-divider" />}

        {/* Right AI / Translation Pane */}
        {rightOpen && (
          <section
            style={{
              flex: 1,
              minWidth: 320,
              padding: '10px 12px 12px',
              display: 'flex',
              flexDirection: 'column',
              gap: 8,
              background: 'var(--sm-pane-bg)',
            }}
          >
            {rightMode === 'translate' ? (
              <>
                <div className="sm-toolbar" style={{ gap: 5 }}>
                  <select value={translateEngine} onChange={(e) => setTranslateEngine(e.target.value)} className="sm-picker" style={{ width: 92 }}>
                    <option value="ai">{t(lang, '大模型精译', 'AI Translate')}</option>
                    <option value="offline">{t(lang, '离线快译', 'Fast Offline')}</option>
                  </select>
                  <span className="sm-vdiv" />
                  <select value={sourceLang} onChange={(e) => setSourceLang(e.target.value)} className="sm-picker" style={{ width: 84 }}>
                    <option value="自动检测">{t(lang, '自动检测', 'Auto')}</option>
                    <option value="English">English</option>
                    <option value="简体中文">简体中文</option>
                    <option value="日本語">日本語</option>
                  </select>
                  <button
                    type="button"
                    className="sm-btn-24"
                    onClick={() => {
                      if (sourceLang !== '自动检测') {
                        const prev = sourceLang;
                        setSourceLang(targetLang);
                        setTargetLang(prev);
                      }
                    }}
                  >
                    <SfIcon name="arrow.left.arrow.right" pt={11} />
                  </button>
                  <select value={targetLang} onChange={(e) => setTargetLang(e.target.value)} className="sm-picker" style={{ width: 84 }}>
                    <option value="简体中文">简体中文</option>
                    <option value="English">English</option>
                    <option value="日本語">日本語</option>
                    <option value="한국어">한국어</option>
                  </select>
                  <span className="sm-vdiv" />
                  <select value={translateStyle} onChange={(e) => setTranslateStyle(e.target.value as 'technical' | 'natural' | 'academic')} className="sm-picker" style={{ width: 88 }}>
                    <option value="technical">{t(lang, '技术文档', 'Technical')}</option>
                    <option value="natural">{t(lang, '地道润色', 'Natural')}</option>
                    <option value="academic">{t(lang, '学术严谨', 'Academic')}</option>
                  </select>
                  <div style={{ flex: 1 }} />
                  <button type="button" className="sm-btn-24" onClick={() => emitToast(t(lang, '已触发译文语音朗读', 'Speaking translation'))} title={t(lang, '朗读译文', 'Speak Translation')}>
                    <SfIcon name="speaker.wave.2" pt={12} />
                  </button>
                  <button
                    type="button"
                    className="sm-btn-24"
                    onClick={() => { navigator.clipboard?.writeText(translatedText); emitToast(t(lang, '已复制译文', 'Copied translation')); }}
                    title={t(lang, '复制译文', 'Copy Translation')}
                  >
                    <CustomIcon name="copy_squares" size={13} />
                  </button>
                  <button
                    type="button"
                    onClick={handleTranslate}
                    title={t(lang, '立即翻译', 'Translate Now')}
                    style={{
                      width: 26,
                      height: 26,
                      borderRadius: 7,
                      border: 0,
                      background: 'var(--sm-accent)',
                      color: 'var(--sm-accent-fg)',
                      display: 'inline-flex',
                      alignItems: 'center',
                      justifyContent: 'center',
                      cursor: 'pointer',
                    }}
                  >
                    <SfIcon name="arrow.clockwise" pt={11.8} />
                  </button>
                </div>

                <div className="sm-read-sheet" style={{ flex: 1, display: 'flex', flexDirection: 'column', justifyContent: 'space-between', overflow: 'hidden' }}>
                  <div style={{ flex: 1, padding: 14, fontSize: 13.5, lineHeight: 1.6, overflowY: 'auto', whiteSpace: 'pre-wrap' }}>
                    {translating
                      ? t(lang, '正在流式翻译…', 'Translating…')
                      : translatedText || t(lang, '点击右上角刷新按钮将左侧原文 1:1 精译为目标语言。', 'Click refresh above to translate left OCR text side by side.')}
                  </div>
                  <div
                    className="tabular"
                    style={{
                      height: 30,
                      padding: '0 12px',
                      borderTop: '1px solid var(--sm-border-subtle)',
                      background: 'var(--sm-read-footer-bg)',
                      display: 'flex',
                      alignItems: 'center',
                      justifyContent: 'space-between',
                      fontFamily: 'var(--font-mono)',
                      fontSize: 11,
                      color: 'var(--sm-read-text2)',
                    }}
                  >
                    <span>{t(lang, '大模型精译', 'AI Translate')} · {selectedModel} · {targetLang}</span>
                    <button
                      type="button"
                      onClick={() => {
                        navigator.clipboard?.writeText(translatedText);
                        emitToast(t(lang, '已复制译文', 'Copied translation'));
                      }}
                      style={{ border: 0, background: 'none', color: 'inherit', display: 'inline-flex', cursor: 'pointer', padding: 0 }}
                    >
                      <CustomIcon name="copy_squares" size={13} />
                    </button>
                  </div>
                </div>
              </>
            ) : (
              <>
                {/* Right AI Toolbar: ModelPill (<=162px) + ALL 12 Icon Buttons (incl. plus.circle) */}
                <div className="sm-toolbar" style={{ gap: 3, position: 'relative' }} data-testid="split-right-toolbar">
                  {/* Model Pill */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      onClick={() => setActivePopover(activePopover === 'model' ? 'none' : 'model')}
                      style={{
                        height: 26,
                        maxWidth: 162,
                        padding: '0 9px',
                        borderRadius: 7,
                        background: 'var(--sm-control-fill)',
                        border: '1px solid var(--sm-border-card)',
                        display: 'inline-flex',
                        alignItems: 'center',
                        gap: 5,
                        fontSize: 11.8,
                        fontWeight: 500,
                        whiteSpace: 'nowrap',
                        overflow: 'hidden',
                        cursor: 'pointer',
                      }}
                    >
                      <span style={{ overflow: 'hidden', textOverflow: 'ellipsis' }}>{selectedModel}</span>
                      <SfIcon name="chevron.down" pt={8.5} />
                    </button>
                    <CompactPopover open={activePopover === 'model'} onClose={() => setActivePopover('none')} width={356} align="left" style={{ padding: 0, overflow: 'hidden' }}>
                      <div style={{ padding: '8px 10px 6px', display: 'flex', flexDirection: 'column', gap: 6 }}>
                        <div className="sm-input" style={{ height: 34, display: 'flex', alignItems: 'center', gap: 6, fontSize: 11.5 }}>
                          <SfIcon name="magnifyingglass" pt={11.5} />
                          <input
                            value={modelSearch}
                            onChange={(e) => setModelSearch(e.target.value)}
                            placeholder={t(lang, '搜索模型（如 qwen、gpt、claude）…', 'Search models…')}
                            style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', fontSize: 11.5 }}
                          />
                          <span className="sm-badge sm-badge-muted tabular" style={{ fontSize: 9.5, padding: '1px 5px' }}>{models.length}</span>
                        </div>
                      </div>
                      <div className="sm-hdiv" />
                      <div style={{ padding: '6px 8px' }}>
                        {models
                          .filter((m) => m.id.toLowerCase().includes(modelSearch.toLowerCase()))
                          .map((m) => (
                            <button
                              key={m.id}
                              type="button"
                              className={`sm-pop-row ${selectedModel === m.id ? 'is-active' : ''}`}
                              style={{ fontWeight: selectedModel === m.id ? 600 : 400 }}
                              onClick={() => {
                                setSelectedModel(m.id);
                                setActivePopover('none');
                              }}
                            >
                              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                <span>{m.id}</span>
                                {m.vision && <span style={{ color: 'var(--sm-text-tertiary)', display: 'inline-flex' }} title="Vision"><SfIcon name="eye" pt={10} /></span>}
                                {m.reasoning && <span style={{ color: 'var(--sm-accent-ink)', display: 'inline-flex' }} title="Reasoning"><SfIcon name="sparkles" pt={10} /></span>}
                              </span>
                              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                <span style={{ fontSize: 10, color: 'var(--sm-text-tertiary)' }}>{m.provider}</span>
                                {selectedModel === m.id && <span style={{ color: 'var(--sm-accent)' }}><SfIcon name="checkmark.circle.fill" pt={12.5} /></span>}
                              </span>
                            </button>
                          ))}
                      </div>
                      <div style={{ height: 30, padding: '0 10px', borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-bg-pane-alt)', display: 'flex', alignItems: 'center', justifyContent: 'space-between', fontSize: 10.4, color: 'var(--sm-text-tertiary)' }}>
                        <span>{t(lang, '↑↓ 切换 · ↵ 选用 · Esc 关闭', '↑↓ Move · ↵ Select · Esc Close')}</span>
                        <button
                          type="button"
                          onClick={() => {
                            setActivePopover('none');
                            openInlineOrStandaloneSettings('models');
                          }}
                          style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', display: 'inline-flex', alignItems: 'center', gap: 4, fontWeight: 500, fontSize: 10.4, cursor: 'pointer', padding: 0 }}
                        >
                          <SfIcon name="slider.horizontal.3" pt={10.5} /> {t(lang, '模型设置', 'Model Settings')}
                        </button>
                      </div>
                    </CompactPopover>
                  </span>

                  <span className="sm-vdiv" />

                  {/* 1. Web Search */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${webSearchOn ? 'is-active' : ''}`}
                      title={t(lang, '联网搜索', 'Web Search')}
                      onClick={() => setActivePopover(activePopover === 'web' ? 'none' : 'web')}
                    >
                      <SfIcon name="globe" pt={12.5} />
                    </button>
                    <CompactPopover open={activePopover === 'web'} onClose={() => setActivePopover('none')} width={286} align="left">
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px' }}>
                        <div>
                          <div style={{ fontSize: 12, fontWeight: 600 }}>{t(lang, 'AI 联网搜索', 'Web Search')}</div>
                          <div style={{ fontSize: 10.4, color: 'var(--sm-text-secondary)' }}>{t(lang, '自动检索实时资料并附带 [1][2] 引用', 'Auto-search with [1][2] citations')}</div>
                        </div>
                        <button type="button" className="sm-switch" data-checked={webSearchOn ? 'true' : 'false'} onClick={() => setWebSearchOn((v) => !v)}>
                          <span className="sm-switch-thumb" />
                        </button>
                      </div>
                      <div className="sm-hdiv" style={{ margin: '7px 0' }} />
                      <div style={{ display: 'flex', justifyContent: 'space-between', padding: '0 4px 4px', fontSize: 10.4, color: 'var(--sm-text-tertiary)' }}>
                        <span>{t(lang, '搜索引擎顺序（自动回退）', 'Engine fallback order')}</span>
                        <button type="button" onClick={() => { setActivePopover('none'); openInlineOrStandaloneSettings('search'); }} style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontWeight: 500, cursor: 'pointer', padding: 0, fontSize: 10.4 }}>
                          {t(lang, '管理引擎…', 'Manage…')}
                        </button>
                      </div>
                      {[
                        { id: 'bing', label: 'Bing', pref: true, tag: t(lang, '免 Key', 'No Key') },
                        { id: 'google', label: 'Google', pref: false, tag: t(lang, '免 Key', 'No Key') },
                        { id: 'baidu', label: t(lang, '百度', 'Baidu'), pref: false, tag: t(lang, '免 Key', 'No Key') },
                        { id: 'tavily', label: 'Tavily AI Search', pref: false, tag: 'API' },
                      ].map((e) => {
                        const on = Boolean(webEngineToggles[e.id]);
                        return (
                          <button
                            key={e.id}
                            type="button"
                            className="sm-pop-row"
                            onClick={() => setWebEngineToggles((prev) => ({ ...prev, [e.id]: !prev[e.id] }))}
                          >
                            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                              <span style={{ color: on ? 'var(--sm-accent)' : 'var(--sm-text-tertiary)', display: 'inline-flex' }}>
                                <SfIcon name={on ? 'checkmark.square.fill' : 'square'} pt={12} />
                              </span>
                              <span>{e.label}</span>
                              {e.pref && <span className="sm-badge sm-badge-soft" style={{ fontSize: 9.2 }}>{t(lang, '首选', 'Preferred')}</span>}
                            </span>
                            <span className="sm-badge sm-badge-muted" style={{ fontSize: 9.5 }}>{e.tag}</span>
                          </button>
                        );
                      })}
                    </CompactPopover>
                  </span>

                  {/* 2. MCP Tools */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${activeMcpCount > 0 ? 'is-active' : ''}`}
                      style={{ position: 'relative' }}
                      title="MCP Tools"
                      onClick={() => setActivePopover(activePopover === 'mcp' ? 'none' : 'mcp')}
                    >
                      <SfIcon name="point.3.connected.trianglepath.dotted" pt={12.5} />
                      {activeMcpCount > 0 && (
                        <span className="tabular" style={{ position: 'absolute', top: -2, right: -3, fontSize: 8.5, fontWeight: 700, padding: '0 3.5px', borderRadius: 99, background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)', lineHeight: '13px' }}>
                          {activeMcpCount}
                        </span>
                      )}
                    </button>
                    <CompactPopover open={activePopover === 'mcp'} onClose={() => setActivePopover('none')} width={286} align="left">
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px' }}>
                        <strong style={{ fontSize: 12 }}>{t(lang, '挂载 MCP 工具服务器', 'MCP Tool Servers')}</strong>
                        <button type="button" onClick={() => { setActivePopover('none'); safeInvoke('open_settings_window', { tab: 'mcp' }); }} style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 11, cursor: 'pointer', padding: 0 }}>
                          {t(lang, '管理 MCP…', 'Manage MCP…')}
                        </button>
                      </div>
                      <div className="sm-hdiv" style={{ margin: '6px 0' }} />
                      {mcpServers.map((s) => (
                        <div key={s.id} className="sm-pop-row">
                          <div>
                            <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                              <strong style={{ fontSize: 11.8 }}>{s.name}</strong>
                              <span style={{ fontFamily: 'var(--font-mono)', fontSize: 9, padding: '1px 4px', borderRadius: 4, background: 'var(--sm-control-fill)', color: 'var(--sm-text-secondary)' }}>{s.transport}</span>
                            </div>
                            <div style={{ fontSize: 10.4, color: s.needsAuth ? 'var(--sm-status-danger)' : 'var(--sm-text-secondary)' }}>
                              {s.needsAuth ? '● 401 OAuth' : <><span style={{ color: 'var(--sm-status-success)' }}>●</span> {t(lang, `已连接 · ${s.tools} 个工具`, `Connected · ${s.tools} tools`)}</>}
                            </div>
                          </div>
                          {s.needsAuth ? (
                            <button type="button" onClick={() => safeInvoke('create_oauth_pkce')} style={{ padding: '3px 7px', borderRadius: 5, border: 0, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 10.5, fontWeight: 600, cursor: 'pointer' }}>
                              {t(lang, '身份验证', 'Sign In')}
                            </button>
                          ) : (
                            <button
                              type="button"
                              className="sm-switch"
                              data-checked={s.enabled ? 'true' : 'false'}
                              onClick={() => setMcpServers((prev) => prev.map((x) => (x.id === s.id ? { ...x, enabled: !x.enabled } : x)))}
                            >
                              <span className="sm-switch-thumb" />
                            </button>
                          )}
                        </div>
                      ))}
                    </CompactPopover>
                  </span>

                  {/* 3. Persona (5 presets) */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${persona !== 'default' ? 'is-active' : ''}`}
                      title={t(lang, '会话角色', 'Persona')}
                      onClick={() => setActivePopover(activePopover === 'persona' ? 'none' : 'persona')}
                    >
                      <SfIcon name="sparkles" pt={12.5} />
                    </button>
                    <CompactPopover open={activePopover === 'persona'} onClose={() => setActivePopover('none')} width={250} align="left">
                      <div style={{ fontSize: 10.4, fontWeight: 600, color: 'var(--sm-text-tertiary)', padding: '2px 6px 5px' }}>
                        {t(lang, '角色风格（5 预设 + 自定义）', 'Persona (5 Presets + Custom)')}
                      </div>
                      {(
                        [
                          ['default', t(lang, '默认助手', 'Default')],
                          ['code', t(lang, '代码专家', 'Coder')],
                          ['concise', t(lang, '精炼总结', 'Concise')],
                          ['translate', t(lang, '翻译润色', 'Translator')],
                          ['writer', t(lang, '文档写手', 'Writer')],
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
                          {persona === id && <SfIcon name="checkmark" pt={11} />}
                        </button>
                      ))}
                    </CompactPopover>
                  </span>

                  <span className="sm-vdiv" />

                  {/* 4–7. Four Quick Prompt Icons + 8. plus.circle (296px QuickPromptsManagerPopover) */}
                  {customPrompts.slice(0, 4).map((cmd) => (
                    <button
                      key={cmd.id}
                      type="button"
                      className="sm-btn-24"
                      title={t(lang, cmd.labelZh, cmd.labelEn)}
                      onClick={() => handleSend(cmd.body)}
                    >
                      <SfIcon name={cmd.sfIcon} pt={12.5} />
                    </button>
                  ))}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${activePopover === 'quickprompts' ? 'is-active' : ''}`}
                      title={t(lang, '管理快捷指令', 'Manage Quick Prompts')}
                      onClick={() => setActivePopover(activePopover === 'quickprompts' ? 'none' : 'quickprompts')}
                    >
                      <SfIcon name="plus.circle" pt={12.5} />
                    </button>
                    <CompactPopover open={activePopover === 'quickprompts'} onClose={() => setActivePopover('none')} width={296} align="left">
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px 6px' }}>
                        <strong style={{ fontSize: 12 }}>{t(lang, '管理快捷指令', 'Manage Quick Prompts')}</strong>
                        <span className="tabular" style={{ fontSize: 10.4, color: 'var(--sm-text-tertiary)' }}>{customPrompts.length}</span>
                      </div>
                      <div className="sm-hdiv" style={{ marginBottom: 6 }} />
                      <div style={{ display: 'flex', flexDirection: 'column', gap: 4, maxHeight: 160, overflowY: 'auto' }}>
                        {customPrompts.map((p) => (
                          <div key={p.id} className="sm-pop-row" style={{ gap: 6 }}>
                            <button
                              type="button"
                              onClick={() => { setComposer(p.body); setActivePopover('none'); }}
                              style={{ border: 0, background: 'none', color: 'inherit', display: 'inline-flex', alignItems: 'center', gap: 6, flex: 1, textAlign: 'left', cursor: 'pointer', padding: 0, minWidth: 0 }}
                            >
                              <SfIcon name="bolt" pt={11} />
                              <span style={{ fontSize: 11.6, fontWeight: 500, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{t(lang, p.labelZh, p.labelEn)}</span>
                            </button>
                            <button
                              type="button"
                              className="sm-btn-24"
                              style={{ width: 20, height: 20, color: 'var(--sm-status-danger)' }}
                              onClick={() => setCustomPrompts((prev) => prev.filter((x) => x.id !== p.id))}
                            >
                              <SfIcon name="trash" pt={10.5} />
                            </button>
                          </div>
                        ))}
                      </div>
                      <div className="sm-hdiv" style={{ margin: '7px 0' }} />
                      <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                        <input
                          value={newPromptName}
                          onChange={(e) => setNewPromptName(e.target.value)}
                          placeholder={t(lang, '新快捷指令名称…', 'New prompt title…')}
                          className="sm-input"
                          style={{ height: 26, fontSize: 11.2 }}
                        />
                        <input
                          value={newPromptBody}
                          onChange={(e) => setNewPromptBody(e.target.value)}
                          placeholder={t(lang, '输入提示词内容…', 'Prompt instructions…')}
                          className="sm-input"
                          style={{ height: 26, fontSize: 11.2 }}
                        />
                        <button
                          type="button"
                          className="sm-primary-btn"
                          style={{ height: 25, fontSize: 11 }}
                          onClick={() => {
                            if (!newPromptName.trim() || !newPromptBody.trim()) return;
                            setCustomPrompts((prev) => [
                              ...prev,
                              {
                                id: `qp-${Date.now()}`,
                                cmd: `/${newPromptName.trim().toLowerCase().replace(/\s+/g, '-')}`,
                                sfIcon: 'bolt',
                                labelZh: newPromptName.trim(),
                                labelEn: newPromptName.trim(),
                                body: newPromptBody.trim(),
                              },
                            ]);
                            setNewPromptName('');
                            setNewPromptBody('');
                            emitToast(t(lang, '已新增快捷指令', 'Added quick prompt'));
                          }}
                        >
                          {t(lang, '新增快捷指令', 'Add Quick Prompt')}
                        </button>
                      </div>
                    </CompactPopover>
                  </span>

                  <div style={{ flex: 1 }} />
                  <span className="sm-vdiv" />

                  {/* 9–12. History, Copy Latest, Regenerate, Clear */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button type="button" className="sm-btn-24" title={t(lang, '历史对话', 'History')} onClick={() => setActivePopover(activePopover === 'history' ? 'none' : 'history')}>
                      <SfIcon name="clock.arrow.circlepath" pt={12.5} />
                    </button>
                    <CompactPopover open={activePopover === 'history'} onClose={() => setActivePopover('none')} width={280} align="right">
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px 5px' }}>
                        <strong style={{ fontSize: 12 }}>{t(lang, '历史对话记录', 'Chat History')}</strong>
                        <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-tertiary)' }}>{Math.max(1, messages.length)}</span>
                      </div>
                      <div className="sm-hdiv" style={{ margin: '5px 0' }} />
                      <div className="sm-pop-row">
                        <div style={{ minWidth: 0 }}>
                          <div style={{ fontSize: 11.6, fontWeight: 500 }}>{t(lang, '当前 OCR 会话', 'Current OCR Session')}</div>
                          <div style={{ fontFamily: 'var(--font-mono)', fontSize: 10, color: 'var(--sm-text-tertiary)' }}>{selectedModel}</div>
                        </div>
                        <span style={{ display: 'inline-flex', gap: 3, color: 'var(--sm-text-secondary)' }}>
                          <span style={{ width: 20, height: 20, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-accent-ink)' }}><SfIcon name="pin.fill" pt={10.5} /></span>
                          <span style={{ width: 20, height: 20, display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}><SfIcon name="arrow.down.doc" pt={10.5} /></span>
                          <span style={{ width: 20, height: 20, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-status-danger)' }}><SfIcon name="trash" pt={10.5} /></span>
                        </span>
                      </div>
                    </CompactPopover>
                  </span>

                  <button
                    type="button"
                    className="sm-btn-24"
                    title={t(lang, '复制最新回复', 'Copy Latest')}
                    onClick={() => {
                      if (latestAssistantMsg) {
                        navigator.clipboard?.writeText(latestAssistantMsg.text);
                        emitToast(t(lang, '已复制最新回复', 'Copied latest reply'));
                      }
                    }}
                  >
                    <CustomIcon name="copy_squares" size={13} />
                  </button>
                  <button
                    type="button"
                    className="sm-btn-24"
                    title={t(lang, '重新生成', 'Regenerate')}
                    onClick={() => {
                      const lastUser = [...messages].reverse().find((m) => m.role === 'user');
                      if (lastUser) handleSend(lastUser.text);
                    }}
                  >
                    <SfIcon name="arrow.clockwise" pt={12.5} />
                  </button>
                  <button type="button" className="sm-btn-24" title={t(lang, '清空对话', 'Clear')} onClick={() => { setMessages([]); setPendingApproval(null); }}>
                    <SfIcon name="trash" pt={12.5} />
                  </button>
                </div>

                {/* Chat Stream (spacing 12px, Welcome State, Rich Markdown, Smart Auto-Scroll) */}
                <div style={{ flex: 1, position: 'relative', minHeight: 0, display: 'flex', flexDirection: 'column' }}>
                <div
                  ref={chatScrollRef}
                  onScroll={() => {
                    const el = chatScrollRef.current;
                    if (!el) return;
                    setShowScrollToBottom(el.scrollHeight - el.scrollTop - el.clientHeight > 60);
                  }}
                  className="sm-card"
                  style={{ flex: 1, overflowY: 'auto', padding: 12, display: 'flex', flexDirection: 'column', gap: 12 }}
                >
                  {messages.length === 0 ? (
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 12, paddingTop: 10 }}>
                      <div style={{ textAlign: 'center', display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 5 }}>
                        <span style={{ width: 34, height: 34, borderRadius: 10, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}>
                          <SfIcon name="sparkles" pt={16} />
                        </span>
                        <strong style={{ fontSize: 14 }}>{t(lang, '所捕获即所问答', 'Ask What You Capture')}</strong>
                        <span style={{ fontSize: 11.4, color: 'var(--sm-text-secondary)' }}>
                          {t(lang, '直接基于左侧 OCR 原文与截图开展多模态问答、联网检索与 MCP 工具调用', 'Multi-modal Q&A grounded in your OCR capture, web search & MCP tools')}
                        </span>
                      </div>
                      <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                        {customPrompts.slice(0, 4).map((c) => (
                          <button
                            key={c.id}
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
                            <div style={{ fontWeight: 600, display: 'flex', alignItems: 'center', gap: 6 }}>
                              <SfIcon name={c.sfIcon} pt={11.5} />
                              <span>{t(lang, c.labelZh, c.labelEn)}</span>
                            </div>
                            <div style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-tertiary)', marginTop: 3 }}>{c.cmd}</div>
                          </button>
                        ))}
                      </div>
                    </div>
                  ) : (
                    messages.map((m) =>
                      m.role === 'user' ? (
                        <div key={m.id} style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 4 }}>
                          <div
                            style={{
                              maxWidth: '86%',
                              padding: '8.5px 12px',
                              borderRadius: 10,
                              background: 'var(--sm-bubble-user)',
                              color: 'var(--sm-bubble-user-text)',
                              border: '1px solid var(--sm-bubble-user-border)',
                              fontSize: 13,
                              lineHeight: 1.48,
                              whiteSpace: 'pre-wrap',
                            }}
                          >
                            {m.text}
                          </div>
                          {/* OUTSIDE 4-icon User Action Bar (25×25) */}
                          <div style={{ display: 'flex', gap: 2 }}>
                            <button type="button" className="sm-btn-25" title="Copy" onClick={() => { navigator.clipboard?.writeText(m.text); emitToast(t(lang, '已复制', 'Copied')); }}><CustomIcon name="copy_squares" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" title="Quote" onClick={() => setComposer(`> ${m.text}\n`)}><CustomIcon name="quote_marks" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" title="Edit" onClick={() => setComposer(m.text)}><CustomIcon name="edit_pencil" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" title="More"><CustomIcon name="more_dots" size={13.5} /></button>
                          </div>
                        </div>
                      ) : (
                        <div key={m.id} style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                          <div
                            style={{
                              padding: 11,
                              borderRadius: 10,
                              background: 'var(--sm-bubble-ai)',
                              color: 'var(--sm-bubble-ai-text)',
                              border: '1px solid var(--sm-read-border)',
                              display: 'flex',
                              flexDirection: 'column',
                              gap: 8,
                            }}
                          >
                            {m.reasoning && (
                              <div>
                                <button
                                  type="button"
                                  onClick={() => setExpandedReasoningId(expandedReasoningId === m.id ? null : m.id)}
                                  style={{
                                    width: '100%',
                                    padding: '6px 9px',
                                    borderRadius: 8,
                                    border: 0,
                                    background: 'var(--sm-code-bg)',
                                    fontSize: 11.2,
                                    fontWeight: 500,
                                    color: 'var(--sm-text-secondary)',
                                    display: 'flex',
                                    alignItems: 'center',
                                    gap: 5,
                                    cursor: 'pointer',
                                  }}
                                >
                                  <SfIcon name={expandedReasoningId === m.id ? 'chevron.down' : 'chevron.right'} pt={9.5} />
                                  <SfIcon name="brain" pt={11} />
                                  <span className="tabular">{t(lang, `已思考 ${m.reasoningSecs ?? 1.4}s（${m.reasoning.length} 字）`, `Thought for ${m.reasoningSecs ?? 1.4}s`)}</span>
                                </button>
                                {expandedReasoningId === m.id && (
                                  <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', padding: '6px 9px 2px' }}>{m.reasoning}</div>
                                )}
                              </div>
                            )}
                            {m.toolTrace && (
                              <div style={{ borderRadius: 7.5, background: 'var(--sm-code-bg)', border: '1px solid var(--sm-border-subtle)', overflow: 'hidden' }}>
                                <button
                                  type="button"
                                  onClick={() => setExpandedToolId(expandedToolId === m.id ? null : m.id)}
                                  style={{ width: '100%', padding: '5px 8px', border: 0, background: 'none', color: 'inherit', fontSize: 11, display: 'flex', alignItems: 'center', justifyContent: 'space-between', cursor: 'pointer' }}
                                >
                                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                                    <SfIcon name={expandedToolId === m.id ? 'chevron.down' : 'chevron.right'} pt={9} />
                                    <strong style={{ color: 'var(--sm-status-success)' }}>✓</strong>
                                    <span style={{ fontFamily: 'var(--font-mono)' }}>{m.toolTrace.name}</span>
                                  </span>
                                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                    {m.toolTrace.latencyMs && <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 10, color: 'var(--sm-text-tertiary)' }}>{m.toolTrace.latencyMs}ms</span>}
                                    <span className="sm-badge sm-badge-ok">{t(lang, '已完成', 'Done')}</span>
                                  </span>
                                </button>
                                {expandedToolId === m.id && m.toolTrace.output && (
                                  <div style={{ padding: '6px 8px', borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 5 }}>
                                    <pre style={{ margin: 0, fontFamily: 'var(--font-mono)', fontSize: 10.4, color: 'var(--sm-text-secondary)', overflowX: 'auto' }}>{m.toolTrace.output}</pre>
                                    <button
                                      type="button"
                                      onClick={() => { navigator.clipboard?.writeText(m.toolTrace?.output || ''); emitToast(t(lang, '已复制工具输出', 'Copied tool output')); }}
                                      style={{ alignSelf: 'flex-end', border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 10.5, fontWeight: 500, cursor: 'pointer', padding: 0 }}
                                    >
                                      {t(lang, '复制结果', 'Copy Output')}
                                    </button>
                                  </div>
                                )}
                              </div>
                            )}
                            <div style={{ fontSize: 13.2, lineHeight: 1.54, color: 'var(--sm-read-text)' }}>
                              {renderSimpleMarkdown(m.text, lang)}
                            </div>
                            {m.citations && m.citations.length > 0 && (
                              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, paddingTop: 4, borderTop: '1px solid var(--sm-border-subtle)' }}>
                                {m.citations.map((c) => (
                                  <a
                                    key={c.idx}
                                    href={c.url}
                                    target="_blank"
                                    rel="noopener noreferrer"
                                    className="sm-badge sm-badge-muted"
                                    style={{ textDecoration: 'none', display: 'inline-flex', alignItems: 'center', gap: 3 }}
                                  >
                                    [{c.idx}] {c.title} ↗
                                  </a>
                                ))}
                              </div>
                            )}
                          </div>

                          {/* OUTSIDE 7-icon Assistant Action Bar (25×25, LEFT-ALIGNED timestamp right after ...) */}
                          <div style={{ display: 'flex', alignItems: 'center', gap: 2, position: 'relative' }} data-testid="assistant-outside-bar">
                            <button type="button" className="sm-btn-25" title="Copy" onClick={() => { navigator.clipboard?.writeText(m.text); emitToast(t(lang, '已复制回复', 'Copied reply')); }}><CustomIcon name="copy_squares" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" title="Copy Markdown" onClick={() => { navigator.clipboard?.writeText(m.text); emitToast(t(lang, '已复制 Markdown', 'Copied Markdown')); }}><CustomIcon name="copy_markdown" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" title="Regenerate" onClick={() => handleSend(m.text)}><CustomIcon name="retry_arc" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" title="Quote" onClick={() => setComposer(`> ${m.text.slice(0, 80)}\n`)}><CustomIcon name="quote_marks" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" title="Speak" onClick={() => emitToast(t(lang, '语音朗读已触发', 'Speaking'))}><CustomIcon name="speaker_wave" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" title="Usage Metrics" onClick={() => setUsageMsgId(usageMsgId === m.id ? null : m.id)}><CustomIcon name="pulse_waveform" size={14} /></button>
                            <button type="button" className="sm-btn-25" title="More"><CustomIcon name="more_dots" size={13.5} /></button>
                            <span className="tabular" style={{ fontSize: 10.8, color: 'var(--sm-text-tertiary)', marginLeft: 5 }}>{m.timestamp}</span>
                            {usageMsgId === m.id && (
                              <div data-testid="compact-usage-hud" style={{ position: 'absolute', bottom: 'calc(100% + 6px)', left: 110, width: 204, padding: '10px 12px', borderRadius: 10, background: '#1B1B1D', color: '#F5F5F7', border: '1px solid rgba(255,255,255,0.14)', fontSize: 11, display: 'flex', flexDirection: 'column', gap: 5, zIndex: 40 }}>
                                <div className="tabular" style={{ display: 'flex', justifyContent: 'space-between', gap: 8 }}>
                                  <span style={{ color: '#a1a1aa' }}>{t(lang, '模型', 'Model')}</span>
                                  <span style={{ color: '#fff', fontFamily: 'var(--font-mono)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{m.modelId || selectedModel}</span>
                                </div>
                                <div className="tabular" style={{ display: 'flex', justifyContent: 'space-between' }}>
                                  <span style={{ color: '#a1a1aa' }}>{t(lang, '输入 / 输出', 'In / Out')}</span>
                                  <span style={{ color: '#fff', fontFamily: 'var(--font-mono)' }}>{m.tokensIn ?? 614} / {m.tokensOut ?? 289}</span>
                                </div>
                                <div className="tabular" style={{ display: 'flex', justifyContent: 'space-between' }}>
                                  <span style={{ color: '#a1a1aa' }}>{t(lang, '缓存命中', 'Cached')}</span>
                                  <span style={{ color: '#86EFAC', fontFamily: 'var(--font-mono)' }}>{m.cachedTokens ?? 320} tok</span>
                                </div>
                                <div style={{ height: 1, background: 'rgba(255,255,255,0.12)', margin: '1px 0' }} />
                                <div className="tabular" style={{ display: 'flex', justifyContent: 'space-between' }}>
                                  <span style={{ color: '#a1a1aa' }}>{t(lang, '耗时 / 速率', 'Elapsed / Rate')}</span>
                                  <span style={{ color: '#fff', fontFamily: 'var(--font-mono)' }}>{(m.elapsedSecs ?? 1.8).toFixed(1)}s · {(m.tps ?? 74.2).toFixed(1)} t/s</span>
                                </div>
                              </div>
                            )}
                          </div>
                        </div>
                      ),
                    )
                  )}

                  {/* OUTSIDE Sibling: Inline Mutating MCP Approval Card (Red Deny Left / Allow Session + Allow Once Right) */}
                  {pendingApproval && (
                    <div
                      data-testid="outside-mcp-approval-card"
                      style={{
                        padding: '10px 11px',
                        borderRadius: 9.5,
                        background: 'var(--sm-card-surface)',
                        border: '1.1px solid color-mix(in srgb,var(--sm-status-warning) 45%,transparent)',
                        display: 'flex',
                        flexDirection: 'column',
                        gap: 8,
                      }}
                    >
                      <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                        <span style={{ color: 'var(--sm-status-warning)', display: 'inline-flex' }}>
                          <SfIcon name="exclamationmark.shield.fill" pt={13.5} />
                        </span>
                        <span style={{ fontSize: 12.2, fontWeight: 600 }}>{t(lang, '确认执行写入工具', 'Approve Mutating Tool')}</span>
                        <span style={{ padding: '2px 6px', borderRadius: 4.5, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontFamily: 'var(--font-mono)', fontSize: 11, fontWeight: 500 }}>
                          {pendingApproval.server} / {pendingApproval.tool}
                        </span>
                      </div>
                      <pre style={{ margin: 0, padding: 7, borderRadius: 6.5, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-subtle)', fontFamily: 'var(--font-mono)', fontSize: 10.8, overflowX: 'auto' }}>
                        {pendingApproval.argsJson}
                      </pre>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                        <button
                          type="button"
                          onClick={() => {
                            setPendingApproval(null);
                            emitToast(t(lang, '已拒绝本次写入调用', 'Denied tool execution'));
                          }}
                          style={{ height: 25, padding: '0 10px', borderRadius: 6, border: 0, background: 'color-mix(in srgb,var(--sm-status-danger) 10%,transparent)', color: 'var(--sm-status-danger)', fontSize: 11.2, fontWeight: 600, cursor: 'pointer' }}
                        >
                          {t(lang, '拒绝', 'Deny')}
                        </button>
                        <div style={{ flex: 1 }} />
                        <button
                          type="button"
                          className="sm-secondary-btn"
                          style={{ height: 25, borderRadius: 6, fontSize: 11.2 }}
                          onClick={() => {
                            setPendingApproval(null);
                            emitToast(t(lang, '已本会话放行该工具', 'Allowed tool for session'));
                          }}
                        >
                          {t(lang, '本会话允许该工具', 'Allow in Session')}
                        </button>
                        <button
                          type="button"
                          className="sm-primary-btn"
                          style={{ height: 25, borderRadius: 6, fontSize: 11.2 }}
                          onClick={() => {
                            setPendingApproval(null);
                            emitToast(t(lang, '已允许执行一次', 'Allowed once'));
                          }}
                        >
                          {t(lang, '允许一次', 'Allow Once')}
                        </button>
                      </div>
                    </div>
                  )}
                </div>
                {showScrollToBottom && (
                  <button
                    type="button"
                    onClick={() => {
                      chatScrollRef.current?.scrollTo({ top: chatScrollRef.current.scrollHeight, behavior: 'smooth' });
                      setShowScrollToBottom(false);
                    }}
                    style={{
                      position: 'absolute',
                      right: 12,
                      bottom: 10,
                      padding: '4px 10px',
                      borderRadius: 999,
                      border: '1px solid var(--sm-border-card)',
                      background: 'var(--sm-popover-bg)',
                      color: 'var(--sm-text-primary)',
                      fontSize: 11,
                      fontWeight: 500,
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 4,
                      cursor: 'pointer',
                      zIndex: 20,
                    }}
                  >
                    <SfIcon name="arrow.down" pt={10} /> {t(lang, '回到最新', 'Jump to Latest')}
                  </button>
                )}
                </div>

                {/* Slash Command Popover (/summarize, /explain-code, /diagnose-error, /extract-table) */}
                {showSlash && (
                  <div className="sm-popover" style={{ padding: 6, width: 316 }}>
                    <div style={{ fontSize: 10.4, color: 'var(--sm-text-tertiary)', padding: '2px 6px 5px' }}>
                      {t(lang, '斜杠快捷指令（↑↓ 选择，↵ 填充，Esc 关闭）', 'Slash Commands (↑↓ Move, ↵ Fill, Esc Close)')}
                    </div>
                    {customPrompts.map((c) => (
                      <button
                        key={c.id}
                        type="button"
                        className="sm-pop-row"
                        onClick={() => {
                          setComposer(c.body);
                          setShowSlash(false);
                        }}
                      >
                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                          <SfIcon name={c.sfIcon} pt={11.5} />
                          <code style={{ fontFamily: 'var(--font-mono)' }}>{c.cmd}</code>
                        </span>
                        <span>{t(lang, c.labelZh, c.labelEn)}</span>
                      </button>
                    ))}
                  </div>
                )}

                {/* Recessed QueuedTasksTrayView + Clean Composer (Active Voice 3-Bar Waveform + Stop CTA) */}
                <div style={{ display: 'flex', flexDirection: 'column', position: 'relative' }}>
                  {queuedPrompts.length > 0 && (
                    <div
                      data-testid="queued-tasks-tray"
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
                        gap: 6,
                        fontSize: 11,
                      }}
                    >
                      <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5, color: 'var(--sm-text-secondary)', minWidth: 0, overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                        <SfIcon name="arrow.turn.down.right" pt={10} />
                        <span>{queuedPrompts[0]}</span>
                      </span>
                      <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4, flexShrink: 0 }}>
                        <button
                          type="button"
                          onClick={() => {
                            const next = queuedPrompts[0];
                            setQueuedPrompts((q) => q.slice(1));
                            setIsStreaming(false);
                            handleSend(next);
                          }}
                          style={{ height: 21, padding: '0 7px', borderRadius: 5, border: 0, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 10.5, fontWeight: 600, cursor: 'pointer' }}
                        >
                          {t(lang, '引导', 'Steer')}
                        </button>
                        <button
                          type="button"
                          className="sm-btn-24"
                          style={{ width: 22, height: 22 }}
                          title={t(lang, '编辑', 'Edit')}
                          onClick={() => {
                            setComposer(queuedPrompts[0]);
                            setQueuedPrompts((q) => q.slice(1));
                          }}
                        >
                          <SfIcon name="pencil" pt={10.5} />
                        </button>
                        <button
                          type="button"
                          className="sm-btn-24"
                          style={{ width: 22, height: 22, color: 'var(--sm-status-danger)' }}
                          title={t(lang, '删除', 'Delete')}
                          onClick={() => setQueuedPrompts((q) => q.slice(1))}
                        >
                          <SfIcon name="trash" pt={10.5} />
                        </button>
                      </span>
                    </div>
                  )}
                  <div className="sm-card" style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                    {attachedChips.length > 0 && (
                      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, padding: '8px 10px 0' }}>
                        {attachedChips.map((chip) => (
                          <span
                            key={chip.id}
                            style={{
                              display: 'inline-flex',
                              alignItems: 'center',
                              gap: 4,
                              padding: '2.5px 7px',
                              borderRadius: 6,
                              background: chip.kind === 'image' ? 'rgba(52, 211, 153, 0.20)' : 'var(--sm-control-fill)',
                              color: 'var(--sm-text-primary)',
                              fontSize: 10.8,
                              fontWeight: 500,
                            }}
                          >
                            <SfIcon name={chip.kind === 'image' ? 'photo' : 'doc.text'} pt={10.5} />
                            <span>{chip.label}</span>
                            <button
                              type="button"
                              onClick={() => setAttachedChips((prev) => prev.filter((c) => c.id !== chip.id))}
                              style={{ border: 0, background: 'none', color: 'var(--sm-text-tertiary)', cursor: 'pointer', padding: 0, display: 'inline-flex' }}
                            >
                              <SfIcon name="xmark" pt={9} />
                            </button>
                          </span>
                        ))}
                      </div>
                    )}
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
                      placeholder={t(lang, '继续提问或输入 / 唤起指令…（↵ 发送，⇧↵ 换行）', 'Ask follow-up or type / for commands… (↵ Send, ⇧↵ Newline)')}
                      rows={2}
                      style={{
                        resize: 'none',
                        border: 0,
                        background: 'transparent',
                        color: 'var(--sm-text-primary)',
                        outline: 'none',
                        fontSize: 12.8,
                        padding: '9px 12px 0',
                      }}
                    />
                    <div style={{ display: 'flex', justifyContent: 'flex-end', alignItems: 'center', gap: 6, padding: '0 10px 8px' }}>
                      <span style={{ position: 'relative', display: 'inline-flex' }}>
                        <button
                          type="button"
                          style={{ width: 28, height: 28, borderRadius: 6, border: 0, background: 'transparent', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-text-secondary)', cursor: 'pointer' }}
                          title={t(lang, '引用剪贴板上下文', 'Attach Clipboard Item')}
                          onClick={() => setActivePopover(activePopover === 'clipref' ? 'none' : 'clipref')}
                        >
                          <SfIcon name="clipboard" pt={13.5} />
                        </button>
                        <CompactPopover open={activePopover === 'clipref'} onClose={() => setActivePopover('none')} width={332} placement="top" align="right">
                          <div style={{ fontSize: 11.6, fontWeight: 600, padding: '2px 4px 6px' }}>{t(lang, '引用剪贴板上下文', 'Attach Clipboard Item')}</div>
                          <div style={{ display: 'flex', flexWrap: 'wrap', gap: 4, marginBottom: 6 }}>
                            {[
                              ['all', t(lang, '全部', 'All')],
                              ['image', t(lang, '图片', 'Image')],
                              ['text', t(lang, '文本', 'Text')],
                              ['code', t(lang, '代码', 'Code')],
                              ['link', t(lang, '链接', 'Link')],
                              ['file', t(lang, '文件', 'File')],
                            ].map(([id, lbl]) => (
                              <button
                                key={id}
                                type="button"
                                onClick={() => setClipRefFilter(id)}
                                className={`sm-badge ${clipRefFilter === id ? 'sm-badge-soft' : 'sm-badge-muted'}`}
                                style={{ fontSize: 9.8, border: 0, cursor: 'pointer' }}
                              >
                                {lbl}
                              </button>
                            ))}
                          </div>
                          <button
                            type="button"
                            className="sm-pop-row"
                            style={{ fontSize: 11 }}
                            onClick={() => {
                              setAttachedChips((prev) => [...prev, { id: `clip-${Date.now()}`, kind: 'image', label: 'Screenshot.png' }]);
                              setActivePopover('none');
                            }}
                          >
                            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 7 }}>
                              <span style={{ width: 44, height: 30, borderRadius: 5, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-subtle)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}>
                                <SfIcon name="photo" pt={12} />
                              </span>
                              <span>
                                <div style={{ fontWeight: 500 }}>Screenshot 1440×820</div>
                                <span className="sm-badge sm-badge-soft" style={{ fontSize: 9 }}>OCR</span>
                              </span>
                            </span>
                            <span className="sm-kbd">+</span>
                          </button>
                          <div className="sm-hdiv" style={{ margin: '6px 0' }} />
                          <button
                            type="button"
                            onClick={() => { setActivePopover('none'); safeInvoke('toggle_clipboard_panel'); }}
                            style={{ width: '100%', border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 10.8, fontWeight: 500, textAlign: 'center', cursor: 'pointer', padding: '3px 0' }}
                          >
                            {t(lang, '打开完整超级剪贴板 (Ctrl+Shift+V) ↗', 'Open Super Clipboard (Ctrl+Shift+V) ↗')}
                          </button>
                        </CompactPopover>
                      </span>
                      <button
                        type="button"
                        style={{
                          width: 28,
                          height: 28,
                          borderRadius: 6,
                          border: 0,
                          background: recordingVoice ? 'var(--sm-accent)' : 'transparent',
                          display: 'inline-flex',
                          alignItems: 'center',
                          justifyContent: 'center',
                          gap: 2,
                          color: recordingVoice ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                          cursor: 'pointer',
                        }}
                        title={t(lang, '语音输入 (Ctrl+Shift+M)', 'Voice Input (Ctrl+Shift+M)')}
                        onClick={handleToggleVoice}
                      >
                        {recordingVoice ? (
                          <span data-testid="voice-waveform-bars" style={{ display: 'inline-flex', alignItems: 'center', gap: 2, height: 14 }}>
                            <i style={{ width: 2.2, height: 7, borderRadius: 2, background: 'currentColor' }} />
                            <i style={{ width: 2.2, height: 13, borderRadius: 2, background: 'currentColor' }} />
                            <i style={{ width: 2.2, height: 9, borderRadius: 2, background: 'currentColor' }} />
                          </span>
                        ) : (
                          <SfIcon name="mic" pt={13} />
                        )}
                      </button>
                      {isStreaming ? (
                        <button
                          type="button"
                          aria-label={t(lang, '停止生成', 'Stop')}
                          style={{
                            width: 28,
                            height: 28,
                            borderRadius: 6,
                            border: 0,
                            background: 'var(--sm-accent)',
                            color: 'var(--sm-accent-fg)',
                            display: 'inline-flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            cursor: 'pointer',
                          }}
                          onClick={() => {
                            setIsStreaming(false);
                            emitToast(t(lang, '已停止生成', 'Stopped generation'));
                          }}
                        >
                          <SfIcon name="stop.fill" pt={10} />
                        </button>
                      ) : (
                        <button
                          type="button"
                          aria-label={t(lang, '发送', 'Send')}
                          style={{
                            width: 28,
                            height: 28,
                            borderRadius: 6,
                            border: 0,
                            background: composer.trim() ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                            color: composer.trim() ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                            opacity: composer.trim() ? 1 : 0.65,
                            display: 'inline-flex',
                            alignItems: 'center',
                            justifyContent: 'center',
                            cursor: 'pointer',
                          }}
                          onClick={() => handleSend()}
                        >
                          <SfIcon name="arrow.up" pt={12.2} />
                        </button>
                      )}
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

      <ImagePreviewLightbox
        open={lightboxOpen && Boolean(imgUrl)}
        src={imgUrl}
        title={t(lang, '原始截图对照', 'Original Capture Preview')}
        lang={lang}
        theme={theme}
        logo={logo}
        onClose={() => setLightboxOpen(false)}
      />
    </div>
  );
};
