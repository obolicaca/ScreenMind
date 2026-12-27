import React, { useEffect, useMemo, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow, LogicalSize } from '@tauri-apps/api/window';
import { WindowBrandBadge } from '../shared/BrandLogo';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { formatMarkdownTableToTsv, SLASH_COMMANDS, t } from '../shared/i18n';
import { ImagePreviewLightbox } from '../shared/ImagePreviewLightbox';
import {
  CompactPopover,
  ContextMenu,
  DarkTooltip,
  emitExportToast,
  emitToast,
  handleTitlebarDoubleClick,
  handleTitlebarMouseDown,
  ThemedSelect,
  UnifiedExportPopover,
  useWindowMaximized,
  WindowCaptionControls,
  type ContextMenuEntry,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent, syncWindowMinSize } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';
import { SettingsWindow, type SettingsState } from './SettingsWindow';

interface ToolTraceItem {
  name: string;
  status: 'done' | 'pending_approval' | 'denied';
  latencyMs?: number;
  output?: string;
  argsJson?: string;
}

interface ChatMessage {
  id: string;
  role: 'user' | 'assistant';
  text: string;
  reasoning?: string;
  reasoningSecs?: number;
  toolTraces?: ToolTraceItem[];
  citations?: { idx: number; title: string; url: string }[];
  timestamp: string;
  modelId?: string;
  tokensIn?: number;
  tokensOut?: number;
  cachedTokens?: number;
  elapsedSecs?: number;
  tps?: number;
  isError?: boolean;
}

const TEXT_CODE_EXT_RE =
  /\.(txt|md|markdown|json|jsonc|yaml|yml|toml|ini|cfg|conf|env|xml|html|htm|css|scss|less|js|jsx|mjs|cjs|ts|tsx|py|rs|go|java|kt|kts|swift|c|h|cc|cpp|hpp|cs|rb|php|sh|bash|zsh|ps1|bat|cmd|sql|graphql|proto|dockerfile|makefile|csv|tsv|log|vue|svelte)$/i;

function stripMarkdownToPlain(md: string): string {
  return md
    .replace(/```[\w-]*\n?([\s\S]*?)```/g, '$1')
    .replace(/`([^`]+)`/g, '$1')
    .replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
    .replace(/^#{1,6}\s+/gm, '')
    .replace(/(\*\*|__)(.*?)\1/g, '$2')
    .replace(/(\*|_)(.*?)\1/g, '$2')
    .replace(/^\s*[-*+]\s+/gm, '• ')
    .replace(/^>\s?/gm, '')
    .trim();
}

function providerIdToLabel(pid: string): string {
  switch (pid) {
    case 'claude':
      return 'Anthropic';
    case 'openAI':
      return 'OpenAI';
    case 'gemini':
      return 'Gemini';
    case 'ollama':
      return 'Ollama';
    case 'lmStudio':
      return 'LM Studio';
    default:
      return 'OpenAI-Compat';
  }
}

function providerLabelToId(label: string): string {
  switch (label) {
    case 'Anthropic':
      return 'claude';
    case 'OpenAI':
      return 'openAI';
    case 'Gemini':
      return 'gemini';
    case 'Ollama':
      return 'ollama';
    case 'LM Studio':
      return 'lmStudio';
    default:
      return 'openAICompatible';
  }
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
  { id: 'google', label: 'Google', urlTemplate: 'https://www.google.com/search?q={query}' },
  { id: 'bing', label: 'Bing', urlTemplate: 'https://www.bing.com/search?q={query}' },
  { id: 'baidu', label: '百度', urlTemplate: 'https://www.baidu.com/s?wd={query}' },
  { id: 'github', label: 'GitHub', urlTemplate: 'https://github.com/search?q={query}' },
  { id: 'zhihu', label: '知乎', urlTemplate: 'https://www.zhihu.com/search?q={query}' },
  { id: 'wikipedia', label: 'Wikipedia', urlTemplate: 'https://zh.wikipedia.org/w/index.php?search={query}' },
  { id: 'stackoverflow', label: 'Stack Overflow', urlTemplate: 'https://stackoverflow.com/search?q={query}' },
  { id: 'duckduckgo', label: 'DuckDuckGo', urlTemplate: 'https://duckduckgo.com/?q={query}' },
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
                void safeInvoke('write_text_to_clipboard', { text: codeBody });
                navigator.clipboard?.writeText(codeBody).catch(() => {});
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
                  onClick={() => {
                    const tsv = formatMarkdownTableToTsv(mdTable);
                    void safeInvoke('write_text_to_clipboard', { text: tsv });
                    navigator.clipboard?.writeText(tsv).catch(() => {});
                    emitToast(t(lang, '已复制表格 (TSV)', 'Copied Table (TSV)'));
                  }}
                  style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 10.5, fontWeight: 600, cursor: 'pointer', padding: 0 }}
                >
                  {t(lang, '复制表格', 'Copy Table')}
                </button>
                <button
                  type="button"
                  onClick={() => {
                    void safeInvoke('write_text_to_clipboard', { text: mdTable });
                    navigator.clipboard?.writeText(mdTable).catch(() => {});
                    emitToast(t(lang, '已复制 Markdown 表格', 'Copied Markdown Table'));
                  }}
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
  const [ocrRedoHistory, setOcrRedoHistory] = useState<string[]>([]);
  const [findMatchIdx, setFindMatchIdx] = useState(0);
  const [speakingText, setSpeakingText] = useState(false);
  const [vlmRunning, setVlmRunning] = useState(false);
  const [ocrEngineLabel, setOcrEngineLabel] = useState('Windows.Media.Ocr');
  const [ocrDefaultDir, setOcrDefaultDir] = useState('%USERPROFILE%\\Documents\\ScreenMind');
  const [splitRatio, setSplitRatio] = useState(settingsState?.splitWindowRatio ?? 0.5);
  const [draggingSplit, setDraggingSplit] = useState(false);
  const [ocrExportOpen, setOcrExportOpen] = useState(false);
  const [ocrMenuPos, setOcrMenuPos] = useState<{ x: number; y: number } | null>(null);
  const [selectionEngines, setSelectionEngines] = useState(SELECTION_SEARCH_ENGINES);
  const ocrTextareaRef = useRef<HTMLTextAreaElement | null>(null);
  const findInputRef = useRef<HTMLInputElement | null>(null);
  const composerRef = useRef<HTMLTextAreaElement | null>(null);
  const splitBodyRef = useRef<HTMLDivElement | null>(null);
  const activeConvIdRef = useRef<string>(`conv-${Date.now()}`);
  const prevStreamingRef = useRef(false);
  const [reaskTargetMsgId, setReaskTargetMsgId] = useState<string | null>(null);
  const [modelHighlightIdx, setModelHighlightIdx] = useState(0);
  const [refreshingModels, setRefreshingModels] = useState(false);
  const selectedModelRef = useRef(settingsState?.aiModel || 'claude-sonnet-4');
  const langRef = useRef(lang);
  const voiceAutoSendRef = useRef(Boolean(settingsState?.voiceAutoSend));
  const handleSendRef = useRef<(overrideText?: string) => void>(() => {});

  // Right AI state + ALL 10 secondary popovers (+ left clipboard loader)
  const [activePopover, setActivePopover] = useState<
    'none' | 'model' | 'web' | 'mcp' | 'persona' | 'quickprompts' | 'history' | 'clipref' | 'ocrclip' | 'selsearch' | 'usage'
  >('none');
  const [activeProviderOverride, setActiveProviderOverride] = useState<string | null>(null);
  const [selectedModel, setSelectedModel] = useState(settingsState?.aiModel || 'claude-sonnet-4');
  const [modelSearch, setModelSearch] = useState('');
  const [modelProviderFilter, setModelProviderFilter] = useState('all');
  const [models, setModels] = useState([
    { id: 'claude-sonnet-4', provider: 'Anthropic', vision: true, reasoning: true },
    { id: 'claude-3.7-sonnet', provider: 'Anthropic', vision: true, reasoning: true },
    { id: 'gpt-4.1-mini', provider: 'OpenAI', vision: true, reasoning: false },
    { id: 'gpt-4.1', provider: 'OpenAI', vision: true, reasoning: true },
    { id: 'o4-mini', provider: 'OpenAI', vision: true, reasoning: true },
    { id: 'gemini-2.5-flash', provider: 'Gemini', vision: true, reasoning: true },
    { id: 'qwen3-vl-plus', provider: 'OpenAI-Compat', vision: true, reasoning: true },
    { id: 'ollama/qwen2.5', provider: 'Ollama', vision: false, reasoning: false },
  ]);
  const [webSearchOn, setWebSearchOn] = useState(settingsState?.defaultWebSearch ?? true);
  const [webEngineToggles, setWebEngineToggles] = useState<Record<string, boolean>>({
    bing: true,
    google: true,
    baidu: true,
    tavily: false,
  });
  const [mcpServers, setMcpServers] = useState(
    isTauriRuntime()
      ? ([] as { id: string; name: string; transport: string; tools: number; enabled: boolean; needsAuth: boolean; url: string }[])
      : [
          { id: 'github-mcp', name: 'github-mcp', transport: 'STREAMABLE-HTTP', tools: 14, enabled: true, needsAuth: false, url: '' },
          { id: 'filesystem', name: 'filesystem', transport: 'STDIO', tools: 9, enabled: true, needsAuth: false, url: '' },
          { id: 'notion-mcp', name: 'notion-mcp', transport: 'SSE', tools: 0, enabled: false, needsAuth: true, url: '' },
        ],
  );
  const [persona, setPersona] = useState<'default' | 'code' | 'concise' | 'translate' | 'custom'>('default');
  const [customPersonaPrompt, setCustomPersonaPrompt] = useState('');
  const [customPrompts, setCustomPrompts] = useState<QuickPromptEntry[]>(
    SLASH_COMMANDS.map((c, idx) => ({ id: `qp-${idx}`, ...c })),
  );
  const [editingPromptId, setEditingPromptId] = useState<string | null>(null);
  const [newPromptName, setNewPromptName] = useState('');
  const [newPromptBody, setNewPromptBody] = useState('');
  const [historySearch, setHistorySearch] = useState('');
  const [historySessions, setHistorySessions] = useState(
    isTauriRuntime()
      ? ([] as { id: string; title: string; model: string; pinned: boolean }[])
      : [
          { id: 'h-1', title: t(lang, '当前 OCR 会话', 'Current OCR Session'), model: 'claude-sonnet-4', pinned: true },
          { id: 'h-2', title: t(lang, '1:1 像素审计清单', '1:1 Pixel Audit'), model: 'gpt-4.1-mini', pinned: false },
        ],
  );
  const [recentClipItems, setRecentClipItems] = useState<
    { id: string; contentType: string; textContent?: string | null; ocrText?: string | null; mediaPath?: string | null; thumbPath?: string | null; sourceAppName: string; metaSummary: string }[]
  >([]);
  const [moreMsgId, setMoreMsgId] = useState<string | null>(null);
  const [composer, setComposer] = useState('');
  const [isStreaming, setIsStreaming] = useState(false);
  const [attachedChips, setAttachedChips] = useState<
    { id: string; kind: 'file' | 'image'; label: string; path?: string; textContent?: string }[]
  >([]);
  const [chipLightboxSrc, setChipLightboxSrc] = useState<string | null>(null);
  const [recordingVoice, setRecordingVoice] = useState(false);
  const [voiceRms, setVoiceRms] = useState(0);
  const [showSlash, setShowSlash] = useState(false);
  const [slashHighlightIdx, setSlashHighlightIdx] = useState(0);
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
  const [targetLang, setTargetLang] = useState(settingsState?.translateTarget || '简体中文');
  const [translatedText, setTranslatedText] = useState('');
  const [translating, setTranslating] = useState(false);

  const ime = useImeGuard();
  const ocrFontSize = OCR_FONT_CYCLE[ocrFontIdx];
  selectedModelRef.current = selectedModel;
  langRef.current = lang;
  voiceAutoSendRef.current = Boolean(settingsState?.voiceAutoSend);

  const focusComposer = () => {
    requestAnimationFrame(() => composerRef.current?.focus());
  };

  const focusFindInput = () => {
    requestAnimationFrame(() => {
      findInputRef.current?.focus();
      findInputRef.current?.select();
    });
  };

  const speakToggle = (textToSpeak: string) => {
    if (typeof window === 'undefined' || !('speechSynthesis' in window)) {
      emitToast(t(lang, '当前系统不支持语音合成', 'Speech synthesis unavailable'));
      return;
    }
    if (speakingText || window.speechSynthesis.speaking) {
      window.speechSynthesis.cancel();
      setSpeakingText(false);
      emitToast(t(lang, '已停止朗读', 'Stopped speaking'));
      return;
    }
    const trimmed = textToSpeak.trim();
    if (!trimmed) return;
    const utt = new SpeechSynthesisUtterance(trimmed.slice(0, 4000));
    utt.lang = /[\u4e00-\u9fa5]/.test(trimmed) ? 'zh-CN' : 'en-US';
    utt.onend = () => setSpeakingText(false);
    utt.onerror = () => setSpeakingText(false);
    setSpeakingText(true);
    window.speechSynthesis.speak(utt);
  };

  const persistConversationToSqlite = (nextMsgs: ChatMessage[]) => {
    if (!isTauriRuntime() || nextMsgs.length === 0) return;
    const firstUser = nextMsgs.find((m) => m.role === 'user')?.text || ocrText.slice(0, 32) || 'ScreenMind Chat';
    const title = firstUser.replace(/\s+/g, ' ').slice(0, 42);
    const nowMs = Date.now();
    const convId = activeConvIdRef.current;
    void safeInvoke('save_ai_conversation', {
      conversation: {
        id: convId,
        title,
        providerId: settingsState?.aiProvider || 'openAICompatible',
        modelName: selectedModel,
        isPinned: historySessions.find((s) => s.id === convId)?.pinned ?? false,
        createdAt: nowMs,
        updatedAt: nowMs,
      },
      messages: nextMsgs.map((m, idx) => ({
        id: m.id,
        conversationId: convId,
        role: m.role,
        content: m.text,
        attachmentsJson: m.reasoning ? JSON.stringify({ reasoning: m.reasoning, modelId: m.modelId }) : null,
        citationsJson: m.citations ? JSON.stringify(m.citations) : null,
        createdAt: nowMs + idx,
      })),
    }).then(() => refreshSqlConversations());
  };

  const refreshSqlConversations = (q = '') => {
    safeInvoke<{ id: string; title: string; modelName: string; isPinned: boolean }[]>(
      'list_ai_conversations',
      { query: q || null },
    ).then((list) => {
      if (list) {
        if (isTauriRuntime() || list.length > 0) {
          setHistorySessions(list.map((c) => ({ id: c.id, title: c.title, model: c.modelName, pinned: c.isPinned })));
        }
      }
    });
  };

  const refreshRecentClipboard = (filter = clipRefFilter) => {
    safeInvoke<typeof recentClipItems>('search_clipboard_items', {
      query: '',
      filter,
      sortByAdded: false,
      limit: 12,
    }).then((items) => {
      if (items) setRecentClipItems(items);
    });
  };

  useEffect(() => {
    if (settingsState?.aiModel) setSelectedModel(settingsState.aiModel);
  }, [settingsState?.aiModel]);

  useEffect(() => {
    if (typeof settingsState?.splitWindowRatio === 'number') {
      setSplitRatio(Math.max(0.32, Math.min(0.68, settingsState.splitWindowRatio)));
    }
  }, [settingsState?.splitWindowRatio]);

  useEffect(() => {
    if (settingsState?.unifiedSearchEngines && settingsState.unifiedSearchEngines.length > 0) {
      const map: Record<string, boolean> = {};
      for (const e of settingsState.unifiedSearchEngines) {
        map[e.id] = e.enabled;
      }
      setWebEngineToggles(map);
    }
  }, [settingsState?.unifiedSearchEngines]);

  useEffect(() => {
    safeInvoke<string>('resolve_export_directory', { category: 'ocrText' }).then((p) => {
      if (p) setOcrDefaultDir(p);
    });
    safeInvoke<{ id: string; name: string; urlTemplate: string }[]>('list_selection_search_engines').then((list) => {
      if (list && list.length > 0) {
        setSelectionEngines(list.map((e) => ({ id: e.id, label: e.name, urlTemplate: e.urlTemplate })));
      }
    });
    refreshSqlConversations();
    safeInvoke<{ id: string; name: string; icon: string; promptBody: string }[]>('list_ai_prompts').then((rows) => {
      if (rows && rows.length > 0) {
        setCustomPrompts(
          rows.map((r) => {
            const matchedBuiltin = SLASH_COMMANDS.find((c) => c.labelZh === r.name || c.cmd === `/${r.id}`);
            const slug = matchedBuiltin
              ? matchedBuiltin.cmd
              : `/${r.id.replace(/^builtin-/, '').replace(/^qp-/, '').toLowerCase()}`;
            return {
              id: r.id,
              cmd: slug,
              sfIcon: matchedBuiltin?.sfIcon || r.icon || 'bolt',
              labelZh: r.name,
              labelEn: matchedBuiltin?.labelEn || r.name,
              body: r.promptBody,
            };
          }),
        );
      }
    });
    safeInvoke<{ id: string; name: string; transport: string; endpointOrCommand: string; enabled: boolean; status: string; tools: unknown[] }[]>(
      'list_mcp_servers',
    ).then((srvs) => {
      if (srvs && (isTauriRuntime() || srvs.length > 0)) {
        setMcpServers(
          srvs.map((s) => ({
            id: s.id,
            name: s.name,
            transport: s.transport.toUpperCase(),
            tools: (s.tools || []).length,
            enabled: s.enabled,
            needsAuth: s.status === 'needs_auth',
            url: s.endpointOrCommand,
          })),
        );
      }
    });
  }, []);

  useEffect(() => {
    if (activePopover === 'clipref' || activePopover === 'ocrclip') refreshRecentClipboard(activePopover === 'ocrclip' ? 'all' : clipRefFilter);
  }, [activePopover, clipRefFilter]);

  useEffect(() => {
    if (activePopover === 'history') refreshSqlConversations(historySearch);
  }, [activePopover, historySearch]);

  // Poll live WASAPI RMS amplitude while voice input is active
  useEffect(() => {
    if (!recordingVoice) {
      setVoiceRms(0);
      return;
    }
    const timer = window.setInterval(() => {
      safeInvoke<number>('get_voice_rms').then((rms) => {
        if (typeof rms === 'number') setVoiceRms(rms);
      });
    }, 90);
    return () => window.clearInterval(timer);
  }, [recordingVoice]);

  // Smart auto-scroll to latest message when user hasn't manually scrolled up
  useEffect(() => {
    if (!showScrollToBottom && chatScrollRef.current) {
      chatScrollRef.current.scrollTop = chatScrollRef.current.scrollHeight;
    }
  }, [messages, pendingApproval, showScrollToBottom]);

  // FIFO auto-drain of queued prompts once streaming finishes
  useEffect(() => {
    const justFinished = prevStreamingRef.current && !isStreaming;
    prevStreamingRef.current = isStreaming;
    if (justFinished && queuedPrompts.length > 0) {
      const next = queuedPrompts[0];
      setQueuedPrompts((q) => q.slice(1));
      window.setTimeout(() => void handleSend(next), 30);
    }
  }, [isStreaming, queuedPrompts]);

  const isMaximized = useWindowMaximized();

  // L1: Dynamically sync OS min_inner_size across all 3 modes:
  // expanded split (920×540), collapsed single-pane (480×500), embedded settings (740×520).
  useEffect(() => {
    const [minW, minH] = embeddedSettingsTab
      ? [740, 520]
      : rightOpen
        ? [920, 540]
        : [480, 500];
    void syncWindowMinSize(minW, minH, !isMaximized);
  }, [embeddedSettingsTab, rightOpen, isMaximized]);

  // L3: Resize window width cleanly (1080px <-> 480px) when collapsing/expanding the right pane,
  // with Maximize Protection Lock: NEVER call setSize when maximized!
  const toggleRightPane = () => {
    setRightOpen((prev) => {
      const next = !prev;
      if (isTauriRuntime() && !isMaximized) {
        const win = getCurrentWindow();
        win
          .isMaximized()
          .then(async (max) => {
            if (max) return;
            const [sz, sf] = await Promise.all([win.innerSize(), win.scaleFactor()]);
            const logicalH = Math.round(sz.height / (sf || 1));
            await win.setSize(new LogicalSize(next ? 1080 : 480, Math.max(next ? 540 : 500, logicalH)));
          })
          .catch(() => {});
      }
      return next;
    });
  };

  useEffect(() => {
    const applySplitPayload = (ctx: {
      imagePath?: string | null;
      ocrText?: string;
      prompt?: string | null;
      messages?: {
        role: string;
        text: string;
        reasoning?: string | null;
        reasoningSecs?: number | null;
        modelId?: string | null;
        toolTraces?: ToolTraceItem[] | null;
        citations?: { idx: number; title: string; url: string }[] | null;
        tokensIn?: number | null;
        tokensOut?: number | null;
        cachedTokens?: number | null;
        elapsedSecs?: number | null;
        tps?: number | null;
      }[];
      focusAi?: boolean | null;
    }) => {
      if (ctx.imagePath) {
        setCapturedImagePath(ctx.imagePath);
        setShowOriginalImage(true);
      }
      if (typeof ctx.ocrText === 'string') {
        setOcrHistory([]);
        setOcrRedoHistory([]);
        setOcrText(ctx.ocrText);
      }
      if (ctx.prompt) setComposer(ctx.prompt);
      if (ctx.messages && ctx.messages.length > 0) {
        const now = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
        setMessages(
          ctx.messages.map((m, idx) => ({
            id: `ho-${Date.now()}-${idx}`,
            role: m.role === 'user' ? 'user' : 'assistant',
            text: m.text,
            reasoning: m.reasoning || undefined,
            reasoningSecs: m.reasoningSecs ?? undefined,
            toolTraces: m.toolTraces && m.toolTraces.length > 0 ? m.toolTraces : undefined,
            citations: m.citations && m.citations.length > 0 ? m.citations : undefined,
            tokensIn: m.tokensIn ?? undefined,
            tokensOut: m.tokensOut ?? undefined,
            cachedTokens: m.cachedTokens ?? undefined,
            elapsedSecs: m.elapsedSecs ?? undefined,
            tps: m.tps ?? undefined,
            timestamp: now,
            modelId: m.modelId || selectedModelRef.current,
          })),
        );
      }
      if (ctx.focusAi) {
        setRightOpen(true);
        setRightMode('chat');
        window.setTimeout(() => composerRef.current?.focus(), 60);
      }
    };

    safeInvoke<Parameters<typeof applySplitPayload>[0]>('get_last_split_payload').then((initial) => {
      if (initial) applySplitPayload(initial);
    });

    const unsubSplit = subscribeEvent<Parameters<typeof applySplitPayload>[0]>('screenmind://open-split-with-context', applySplitPayload);
    const unsubOcrImg = subscribeEvent<string>('screenmind://ocr-image-updated', (newPath) => {
      if (!newPath) return;
      setCapturedImagePath(newPath);
      void safeInvoke<{ text: string; engineUsed?: string }>('run_ocr_on_file', { path: newPath }).then((res) => {
        if (res?.text) {
          setOcrText(res.text);
          if (res.engineUsed) setOcrEngineLabel(res.engineUsed);
          emitToast(t(langRef.current, '已更新原图并重新识别 OCR', 'Updated image and re-ran OCR'));
        }
      });
    });
    const unsubVlm = subscribeEvent<string>('ai-vlm-delta', (chunk) => {
      if (!chunk) return;
      setOcrText((prev) => prev + chunk);
    });
    const unsubTrans = subscribeEvent<string>('ai-translate-delta', (chunk) => {
      if (!chunk) return;
      setTranslatedText((prev) => prev + chunk);
    });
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
      trace?: { name: string; status: string; latencyMs: number; argsJson: string; output: string };
    }>('ai-agent-event', (ev) => {
      if (ev?.streamId !== 'split') return;
      if (ev.kind === 'approval_required' && ev.approvalId) {
        setPendingApproval({
          id: ev.approvalId,
          server: ev.server || 'mcp',
          tool: ev.tool || 'tool',
          argsJson: ev.argsJson || '{}',
        });
        return;
      }
      if (ev.kind === 'replace_text' && typeof ev.text === 'string') {
        setMessages((prev) => {
          if (prev.length === 0 || prev[prev.length - 1].role !== 'assistant') return prev;
          const next = [...prev];
          next[next.length - 1] = { ...next[next.length - 1], text: ev.text! };
          return next;
        });
        return;
      }
      if (ev.kind === 'tool_trace' && ev.trace) {
        setMessages((prev) => {
          if (prev.length === 0 || prev[prev.length - 1].role !== 'assistant') return prev;
          const next = [...prev];
          const last = next[next.length - 1];
          const traceItem: ToolTraceItem = {
            name: ev.trace!.name,
            status: ev.trace!.status === 'denied' ? 'denied' : 'done',
            latencyMs: ev.trace!.latencyMs,
            output: ev.trace!.output,
            argsJson: ev.trace!.argsJson,
          };
          next[next.length - 1] = {
            ...last,
            toolTraces: [...(last.toolTraces || []), traceItem],
          };
          return next;
        });
        return;
      }
      if (ev.kind === 'delta' && (ev.textDelta || ev.reasoningDelta)) {
        setMessages((prev) => {
          const now = new Date().toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
          if (prev.length === 0 || prev[prev.length - 1].role !== 'assistant') {
            const newId = `a-${Date.now()}`;
            if (ev.reasoningDelta) setExpandedReasoningId(newId);
            return [
              ...prev,
              {
                id: newId,
                role: 'assistant',
                text: ev.textDelta || '',
                reasoning: ev.reasoningDelta || undefined,
                timestamp: now,
                modelId: selectedModelRef.current,
              },
            ];
          }
          const next = [...prev];
          const last = next[next.length - 1];
          if (ev.reasoningDelta && !last.text) {
            setExpandedReasoningId(last.id);
          } else if (ev.textDelta && !last.text && last.reasoning) {
            setExpandedReasoningId((cur) => (cur === last.id ? null : cur));
          }
          next[next.length - 1] = {
            ...last,
            text: last.text + (ev.textDelta || ''),
            reasoning: ev.reasoningDelta ? (last.reasoning || '') + ev.reasoningDelta : last.reasoning,
          };
          return next;
        });
      }
    });

    const unsubVoiceAuto = subscribeEvent<boolean>('screenmind://voice-auto-stopped', () => {
      setRecordingVoice((cur) => {
        if (!cur) return false;
        void safeInvoke<string>('stop_voice_and_transcribe').then((text) => {
          if (text) {
            if (voiceAutoSendRef.current) handleSendRef.current(text);
            else setComposer((prev) => (prev ? `${prev} ${text}` : text));
          }
        });
        return false;
      });
    });

    return () => {
      unsubSplit();
      unsubOcrImg();
      unsubVlm();
      unsubTrans();
      unsubAgent();
      unsubVoiceAuto();
    };
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (ime.isComposing(e)) return;
      if (e.key === 'Escape' && !e.defaultPrevented) {
        if (moreMsgId) { e.preventDefault(); setMoreMsgId(null); }
        else if (usageMsgId) { e.preventDefault(); setUsageMsgId(null); }
        else if (ocrMenuPos) { e.preventDefault(); setOcrMenuPos(null); }
        else if (ocrExportOpen) { e.preventDefault(); setOcrExportOpen(false); }
        else if (activePopover !== 'none') { e.preventDefault(); setActivePopover('none'); }
        else if (showSlash) { e.preventDefault(); setShowSlash(false); }
        else if (showFind) { e.preventDefault(); setShowFind(false); }
        else if (lightboxOpen || chipLightboxSrc) { e.preventDefault(); setLightboxOpen(false); setChipLightboxSrc(null); }
        return;
      }
      if (e.ctrlKey && e.key.toLowerCase() === 'f') {
        e.preventDefault();
        setShowFind(true);
        focusFindInput();
      } else if (e.ctrlKey && e.key.toLowerCase() === 'i') {
        e.preventDefault();
        toggleRightPane();
      } else if (e.ctrlKey && (e.key === ',' || e.code === 'Comma')) {
        e.preventDefault();
        openInlineOrStandaloneSettings('models');
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [moreMsgId, usageMsgId, ocrMenuPos, ocrExportOpen, activePopover, showSlash, showFind, lightboxOpen, chipLightboxSrc, ime]);

  const handleToggleVoice = async () => {
    if (!recordingVoice) {
      await safeInvoke('start_voice_input', {
        silenceSecs: settingsState?.voiceSilenceSecs ?? 2.5,
        deviceId: settingsState?.voiceMicId && settingsState.voiceMicId !== 'default' ? settingsState.voiceMicId : null,
      });
      setRecordingVoice(true);
    } else {
      setRecordingVoice(false);
      try {
        const text = await safeInvoke<string>('stop_voice_and_transcribe');
        if (text) {
          if (settingsState?.voiceAutoSend) {
            void handleSend(text);
          } else {
            setComposer((prev) => (prev ? `${prev} ${text}` : text));
          }
        }
      } catch (e) {
        emitToast(`${t(lang, '语音转写失败：', 'Voice transcription failed: ')}${String(e)}`);
      }
    }
  };

  const handleTranslate = async (forceRestart = false) => {
    if (translating) {
      await safeInvoke('cancel_ai_stream', { streamId: 'translate' });
      if (!forceRestart) {
        setTranslating(false);
        return;
      }
    }
    setTranslating(true);
    setTranslatedText('');
    const styleLabel =
      translateStyle === 'technical'
        ? 'technical'
        : translateStyle === 'natural'
          ? 'natural'
          : 'academic';
    const effPid = activeProviderOverride || settingsState?.aiProvider || null;
    const effBaseUrl = effPid
      ? settingsState?.providerBaseUrls?.[effPid] || (effPid === settingsState?.aiProvider ? settingsState?.aiBaseUrl : null) || null
      : settingsState?.aiBaseUrl || null;
    try {
      const res = await safeInvoke<string>('ai_translate_text', {
        text: ocrText,
        sourceLanguage: sourceLang,
        targetLanguage: targetLang,
        style: styleLabel,
        providerId: effPid,
        baseUrl: effBaseUrl,
        model: selectedModel || null,
      });
      setTranslating(false);
      if (res) setTranslatedText(res);
      else if (!isTauriRuntime()) setTranslatedText(`[${styleLabel} · ${targetLang}] ${ocrText}`);
    } catch (e) {
      setTranslating(false);
      setTranslatedText(`${t(lang, '翻译失败：', 'Translation failed: ')}${String(e)}`);
    }
  };

  const handleVlmEnhanceOcr = async () => {
    if (vlmRunning) {
      await safeInvoke('cancel_ai_stream', { streamId: 'vlm' });
      setVlmRunning(false);
      return;
    }
    if (!capturedImagePath) {
      emitToast(t(lang, '请先截屏获取原图再启用 VLM 增强', 'Capture an image first to run VLM enhancement'));
      return;
    }
    const priorText = ocrText;
    setOcrHistory((h) => [...h.slice(-19), priorText]);
    setOcrRedoHistory([]);
    setVlmRunning(true);
    setOcrText('');
    try {
      const enhanced = await safeInvoke<string>('ai_vlm_enhance_ocr', {
        imagePath: capturedImagePath,
        modelOverride: settingsState?.vlmModel || null,
      });
      setVlmRunning(false);
      if (enhanced && enhanced.trim()) {
        setOcrText(enhanced);
        setOcrEngineLabel(`VLM (${settingsState?.vlmModel || selectedModel})`);
        emitToast(t(lang, 'VLM 视觉模型增强识别完成', 'VLM vision enhancement completed'));
      } else {
        setOcrText(priorText);
      }
    } catch (e) {
      setVlmRunning(false);
      setOcrText(priorText);
      emitToast(`${t(lang, 'VLM 增强失败：', 'VLM failed: ')}${String(e)}`, { tone: 'error' });
    }
  };

  const personaSystemInstruction = () => {
    if (persona === 'code') return '你是资深代码与系统架构专家，直接定位根因并给出可运行代码。';
    if (persona === 'concise') return '请结论先行，使用精炼结构化要点作答。';
    if (persona === 'translate') return '请精准翻译并润色文本为自然地道表达。';
    if (persona === 'custom' && customPersonaPrompt.trim()) return customPersonaPrompt.trim();
    return '你是 ScreenMind 智能桌面助手，请结合用户截图与 OCR 上下文清晰准确作答。';
  };

  const handleSend = async (
    overrideText?: string,
    opts?: { modelOverride?: string; baseMessages?: ChatMessage[] },
  ) => {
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
    const fileTextSuffix = attachedChips
      .filter((c) => c.kind === 'file' && c.textContent)
      .map((c) => `\n\n[附件 ${c.label}]\n${c.textContent}`)
      .join('');
    const effectiveModel = opts?.modelOverride || selectedModel;
    const baseMsgs = opts?.baseMessages ?? messages;
    const userMsg: ChatMessage = { id: `u-${Date.now()}`, role: 'user', text: trimmed + fileTextSuffix, timestamp: now };
    const nextMsgs = [...baseMsgs, userMsg];
    const extraImagePaths = attachedChips.filter((c) => c.kind === 'image' && c.path).map((c) => c.path!);
    const allImagePaths = [
      ...(capturedImagePath ? [capturedImagePath] : []),
      ...extraImagePaths,
    ];
    setMessages(nextMsgs);
    if (!overrideText) {
      setComposer('');
      setAttachedChips([]);
    }
    setShowSlash(false);

    if (isTauriRuntime()) {
      setIsStreaming(true);
      const placeholderId = `a-${Date.now()}`;
      setMessages([
        ...nextMsgs,
        { id: placeholderId, role: 'assistant', text: '', timestamp: now, modelId: effectiveModel },
      ]);
      try {
        const effPid = activeProviderOverride || settingsState?.aiProvider || null;
        const effBaseUrl = effPid
          ? settingsState?.providerBaseUrls?.[effPid] ||
            (effPid === settingsState?.aiProvider ? settingsState?.aiBaseUrl : null) ||
            null
          : settingsState?.aiBaseUrl || null;
        const res = await safeInvoke<{
          text: string;
          reasoning: string;
          reasoningSecs: number;
          modelId: string;
          toolTraces: { name: string; status: string; latencyMs: number; argsJson: string; output: string }[];
          citations: { idx: number; title: string; url: string }[];
          usage: { promptTokens: number; completionTokens: number; cachedTokens: number };
          elapsedSecs: number;
          tps: number;
        }>('ai_agent_chat', {
          req: {
            streamId: 'split',
            providerId: effPid,
            baseUrl: effBaseUrl,
            model: effectiveModel || null,
            messages: nextMsgs.map((m) => ({ role: m.role, content: m.text, images: [] })),
            imagePaths: allImagePaths,
            ocrContext: ocrText || null,
            systemPrompt: personaSystemInstruction(),
            webSearchEnabled: webSearchOn,
            enabledMcpIds: mcpServers.filter((s) => s.enabled).map((s) => s.id),
          },
        });
        setIsStreaming(false);
        setPendingApproval(null);
        if (res) {
          const finalMsg: ChatMessage = {
            id: placeholderId,
            role: 'assistant',
            text: res.text,
            reasoning: res.reasoning || undefined,
            reasoningSecs: res.reasoningSecs ? Number(res.reasoningSecs.toFixed(1)) : undefined,
            toolTraces: res.toolTraces?.length
              ? res.toolTraces.map((tr) => ({
                  name: tr.name,
                  status: tr.status === 'denied' ? 'denied' : 'done',
                  latencyMs: tr.latencyMs,
                  output: tr.output,
                  argsJson: tr.argsJson,
                }))
              : undefined,
            citations: res.citations?.length ? res.citations : undefined,
            timestamp: now,
            modelId: res.modelId || effectiveModel,
            tokensIn: res.usage?.promptTokens,
            tokensOut: res.usage?.completionTokens,
            cachedTokens: res.usage?.cachedTokens,
            elapsedSecs: res.elapsedSecs,
            tps: res.tps,
          };
          const completed = [...nextMsgs, finalMsg];
          setMessages(completed);
          persistConversationToSqlite(completed);
          return;
        }
      } catch (e) {
        setIsStreaming(false);
        setPendingApproval(null);
        setMessages([
          ...nextMsgs,
          {
            id: placeholderId,
            role: 'assistant',
            text: `${t(lang, '请求失败：', 'Request failed: ')}${String(e)}`,
            timestamp: now,
            modelId: effectiveModel,
            isError: true,
          },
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
        toolTraces: webSearchOn
          ? [
              {
                name: 'web_search / bing',
                status: 'done',
                latencyMs: 148,
                output: JSON.stringify({ query: trimmed.slice(0, 40), engine: 'Bing (Zero-Key)', hits: 3 }, null, 2),
              },
            ]
          : undefined,
        text: t(
          lang,
          `已收到请求（模型：${effectiveModel} · 联网搜索：${webSearchOn ? '已开启' : '关闭'}）。请先在「偏好设置 → 大模型」配置 API Key 或本地 Ollama 地址以开启真实流式推理。`,
          `Prompt queued (${effectiveModel} · Web Search: ${webSearchOn ? 'On' : 'Off'}). Configure an API key or local Ollama endpoint in Settings → AI Models to stream live responses.`,
        ),
        citations: webSearchOn
          ? [{ idx: 1, title: 'Bing Zero-Key Search', url: 'https://www.bing.com' }]
          : undefined,
        timestamp: now,
        modelId: effectiveModel,
        tokensIn: 614,
        tokensOut: 289,
        cachedTokens: 320,
        elapsedSecs: 1.8,
        tps: 74.2,
      },
    ]);
  };

  handleSendRef.current = (overrideText?: string) => {
    void handleSend(overrideText);
  };

  const updateOcrWithHistory = (nextText: string) => {
    setOcrHistory((h) => [...h.slice(-19), ocrText]);
    setOcrRedoHistory([]);
    setOcrText(nextText);
  };

  const undoOcr = () => {
    if (ocrHistory.length === 0) return;
    const prev = ocrHistory[ocrHistory.length - 1];
    setOcrRedoHistory((r) => [...r, ocrText]);
    setOcrHistory((h) => h.slice(0, -1));
    setOcrText(prev);
  };

  const redoOcr = () => {
    if (ocrRedoHistory.length === 0) return;
    const next = ocrRedoHistory[ocrRedoHistory.length - 1];
    setOcrHistory((h) => [...h.slice(-19), ocrText]);
    setOcrRedoHistory((r) => r.slice(0, -1));
    setOcrText(next);
  };

  const jumpFindMatch = (delta: 1 | -1) => {
    if (!findQuery.trim()) return;
    const q = findQuery.toLowerCase();
    const hay = ocrText.toLowerCase();
    const indices: number[] = [];
    let pos = 0;
    while ((pos = hay.indexOf(q, pos)) !== -1) {
      indices.push(pos);
      pos += Math.max(1, q.length);
    }
    if (indices.length === 0) return;
    const nextIdx = (findMatchIdx + delta + indices.length) % indices.length;
    setFindMatchIdx(nextIdx);
    const start = indices[nextIdx];
    const el = ocrTextareaRef.current;
    if (el) {
      el.focus();
      el.setSelectionRange(start, start + findQuery.length);
    }
  };

  const mergeLineBreaks = async () => {
    const merged =
      (await safeInvoke<string>('merge_ocr_line_breaks', { text: ocrText })) ??
      ocrText.replace(/([^\n。！？.!?])\n([^\n])/g, '$1 $2');
    updateOcrWithHistory(merged);
    emitToast(t(lang, '已智能合并段落断行', 'Merged paragraph line breaks'));
  };

  const cleanWhitespace = async () => {
    const cleaned =
      (await safeInvoke<string>('clean_ocr_whitespace', { text: ocrText })) ??
      ocrText.replace(/[ \t]{2,}/g, ' ').trim();
    updateOcrWithHistory(cleaned);
    emitToast(t(lang, '已清理多余空格', 'Cleaned extra whitespace'));
  };

  const getActiveOcrSelection = () => {
    const ta = ocrTextareaRef.current;
    if (ta && ta.selectionEnd > ta.selectionStart) {
      return {
        text: ocrText.slice(ta.selectionStart, ta.selectionEnd),
        start: ta.selectionStart,
        end: ta.selectionEnd,
        hasSelection: true,
      };
    }
    return { text: ocrText, start: 0, end: ocrText.length, hasSelection: false };
  };

  const findCount = useMemo(() => {
    if (!findQuery.trim()) return 0;
    const escaped = findQuery.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
    return (ocrText.match(new RegExp(escaped, 'gi')) || []).length;
  }, [findQuery, ocrText]);

  const activeMcpCount = mcpServers.filter((s) => s.enabled).length;
  const imgUrl = capturedImagePath && isTauriRuntime() ? convertFileSrc(capturedImagePath) : null;

  // Complete 12 Actions + 3 Separators OCR Context Menu (selection-aware Cut/Copy/Paste)
  const ocrContextItems: ContextMenuEntry[] = [
    {
      id: 'cut',
      label: t(lang, '剪切', 'Cut'),
      shortcut: 'Ctrl+X',
      onSelect: () => {
        const s = getActiveOcrSelection();
        void safeInvoke('write_text_to_clipboard', { text: s.text });
        navigator.clipboard?.writeText(s.text).catch(() => {});
        updateOcrWithHistory(ocrText.slice(0, s.start) + ocrText.slice(s.end));
      },
    },
    {
      id: 'copy',
      label: t(lang, '复制', 'Copy'),
      shortcut: 'Ctrl+C',
      onSelect: () => {
        const s = getActiveOcrSelection();
        void safeInvoke('write_text_to_clipboard', { text: s.text });
        navigator.clipboard?.writeText(s.text).catch(() => {});
        emitToast(t(lang, '已复制', 'Copied'));
      },
    },
    { id: 'copy-all', label: t(lang, '复制全部文本', 'Copy All Text'), onSelect: () => { void safeInvoke('write_text_to_clipboard', { text: ocrText }); navigator.clipboard?.writeText(ocrText).catch(() => {}); emitToast(t(lang, '已复制全部 OCR 文本', 'Copied all OCR text')); } },
    {
      id: 'paste',
      label: t(lang, '粘贴', 'Paste'),
      shortcut: 'Ctrl+V',
      onSelect: async () => {
        try {
          const clip = await navigator.clipboard?.readText();
          if (clip) {
            const ta = ocrTextareaRef.current;
            const st = ta ? ta.selectionStart : ocrText.length;
            const en = ta ? ta.selectionEnd : ocrText.length;
            updateOcrWithHistory(ocrText.slice(0, st) + clip + ocrText.slice(en));
          }
        } catch {
          ocrTextareaRef.current?.focus();
        }
      },
    },
    { id: 'select-all', label: t(lang, '全选', 'Select All'), shortcut: 'Ctrl+A', onSelect: () => { ocrTextareaRef.current?.focus(); ocrTextareaRef.current?.select(); } },
    { type: 'sep' },
    { id: 'undo', label: t(lang, '撤销', 'Undo'), shortcut: 'Ctrl+Z', onSelect: undoOcr },
    { id: 'redo', label: t(lang, '重做', 'Redo'), shortcut: 'Ctrl+Shift+Z', onSelect: redoOcr },
    { type: 'sep' },
    { id: 'merge', label: t(lang, '智能合并段落断行', 'Merge Paragraph Line Breaks'), onSelect: () => void mergeLineBreaks() },
    { id: 'clean', label: t(lang, '清理多余空格', 'Clean Extra Whitespace'), onSelect: () => void cleanWhitespace() },
    { id: 'speak', label: speakingText ? t(lang, '停止系统语音朗读', 'Stop Speaking') : t(lang, '系统语音朗读', 'Speak Text'), onSelect: () => speakToggle(ocrText) },
    { type: 'sep' },
    { id: 'to-translate', label: t(lang, '送去右侧翻译对照', 'Send to Right Translation'), onSelect: () => { setRightOpen(true); setRightMode('translate'); void handleTranslate(true); } },
    { id: 'to-ai', label: t(lang, '送去右侧 AI 问答', 'Send to Right AI Chat'), onSelect: () => { setRightOpen(true); setRightMode('chat'); focusComposer(); } },
  ];

  const latestAssistantMsg = [...messages].reverse().find((m) => m.role === 'assistant');

  const preSettingsSizeRef = useRef<{ w: number; h: number } | null>(null);

  const openInlineOrStandaloneSettings = (tab: string) => {
    if (settingsState && onChangeSettings) {
      const entering = !embeddedSettingsTab;
      setEmbeddedSettingsTab(tab);
      if (entering && isTauriRuntime() && !isMaximized) {
        const win = getCurrentWindow();
        safeInvoke<boolean>('is_window_maximized_state')
          .then(async (max) => {
            if (max) return;
            const [sz, sf] = await Promise.all([win.innerSize(), win.scaleFactor()]);
            const logicalW = Math.round(sz.width / (sf || 1));
            const logicalH = Math.round(sz.height / (sf || 1));
            preSettingsSizeRef.current = { w: logicalW, h: logicalH };
            await syncWindowMinSize(740, 520, false);
            if (logicalW > 780) {
              await win.setSize(new LogicalSize(760, Math.max(540, logicalH)));
            }
          })
          .catch(() => {});
      }
    } else {
      safeInvoke('open_settings_window', { tab });
    }
  };

  const closeInlineSettings = () => {
    setEmbeddedSettingsTab(null);
    const saved = preSettingsSizeRef.current;
    preSettingsSizeRef.current = null;
    if (saved && isTauriRuntime() && !isMaximized) {
      const win = getCurrentWindow();
      safeInvoke<boolean>('is_window_maximized_state')
        .then(async (max) => {
          if (max) return;
          const targetMinW = rightOpen ? 920 : 480;
          await win.setSize(new LogicalSize(Math.max(targetMinW, saved.w), Math.max(520, saved.h)));
        })
        .catch(() => {});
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
        onBack={closeInlineSettings}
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
        borderRadius: 'var(--sm-radius-window)',
        overflow: 'hidden',
      }}
    >
      {/* 44px Unified Single-Row 3-Column Safe Grid Titlebar (Zero Overlap) */}
      <div
        data-tauri-drag-region
        data-testid="ocr-split-titlebar"
        onMouseDown={handleTitlebarMouseDown}
        onDoubleClick={handleTitlebarDoubleClick}
        style={{
          height: 44,
          display: 'grid',
          gridTemplateColumns: 'minmax(0, 1fr) auto minmax(0, 1fr)',
          alignItems: 'center',
          gap: 10,
          padding: '0 10px 0 14px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-titlebar-bg)',
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8, minWidth: 0, overflow: 'hidden' }}>
          <WindowBrandBadge theme={theme} logo={logo} size={18} />
          <strong style={{ fontSize: 13.2, fontWeight: 600, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
            {t(lang, '识别结果', 'OCR Result')}
          </strong>
        </div>

        {rightOpen ? (
          <div
            className="sm-segmented"
            style={{
              justifySelf: 'center',
              width: 196,
              height: 30,
              padding: 2,
            }}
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
        ) : (
          <div />
        )}

        <div style={{ display: 'flex', alignItems: 'center', gap: 5, justifySelf: 'end', flexShrink: 0 }}>
          <button
            type="button"
            className="sm-tile-28-r7"
            aria-label={t(lang, '偏好设置', 'Settings')}
            onClick={() => openInlineOrStandaloneSettings('models')}
          >
            <SfIcon name="gearshape" pt={13} />
          </button>
          <span className="sm-vdiv" />
          <DarkTooltip text={t(lang, '收起 / 展开右栏 (Ctrl+I)', 'Toggle Right Pane (Ctrl+I)')} align="right">
            <button
              type="button"
              aria-label="Toggle Right Pane"
              className={`sm-tile-28-r7 ${rightOpen ? 'is-soft-active' : ''}`}
              onClick={toggleRightPane}
            >
              <SfIcon name="sidebar.right" pt={13} />
            </button>
          </DarkTooltip>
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

      {/* 1:1 Split Panes with real draggable 32%-68% Split Divider */}
      <div
        ref={splitBodyRef}
        onMouseMove={(e) => {
          if (!draggingSplit || !splitBodyRef.current) return;
          const rect = splitBodyRef.current.getBoundingClientRect();
          const usable = Math.max(1, rect.width - 5);
          const dynMin = Math.min(0.48, 340 / usable);
          const minR = Math.max(0.32, dynMin);
          const maxR = Math.min(0.68, 1 - dynMin);
          const raw = (e.clientX - rect.left) / usable;
          setSplitRatio(Math.max(minR, Math.min(maxR, raw)));
        }}
        onMouseUp={() => {
          if (draggingSplit) {
            setDraggingSplit(false);
            onChangeSettings?.({ splitWindowRatio: Number(splitRatio.toFixed(3)) });
          }
        }}
        onMouseLeave={() => {
          if (draggingSplit) {
            setDraggingSplit(false);
            onChangeSettings?.({ splitWindowRatio: Number(splitRatio.toFixed(3)) });
          }
        }}
        style={{ flex: 1, display: 'flex', minHeight: 0 }}
      >
        {/* Left OCR Pane */}
        <section
          style={{
            flex: rightOpen ? `0 0 ${(splitRatio * 100).toFixed(2)}%` : 1,
            minWidth: 0,
            padding: '10px 12px 12px',
            display: 'flex',
            flexDirection: 'column',
            gap: 8,
            background: 'var(--sm-pane-bg)',
            ...(isMaximized && !rightOpen ? { maxWidth: 960, margin: '0 auto', width: '100%' } : {}),
          }}
        >
          {/* Left OCR Toolbar: ALL 16 Icon Buttons + 28×26 VLM CTA = EXACT 17 Controls */}
          <div className="sm-toolbar" data-testid="split-left-toolbar">
            <button type="button" className={`sm-btn-24 ${ocrMode === 'plain' ? 'is-active' : ''}`} data-sm-tip={t(lang, '纯文本', 'Plain')} aria-label={t(lang, '纯文本', 'Plain')} onClick={() => setOcrMode('plain')}>
              <SfIcon name="text.alignleft" pt={12.5} />
            </button>
            <button type="button" className={`sm-btn-24 ${ocrMode === 'layout' ? 'is-active' : ''}`} data-sm-tip={t(lang, '排版视图', 'Layout')} aria-label={t(lang, '排版视图', 'Layout')} onClick={() => setOcrMode('layout')}>
              <SfIcon name="doc.richtext" pt={12.5} />
            </button>
            <button type="button" className={`sm-btn-24 ${ocrMode === 'code' ? 'is-active' : ''}`} data-sm-tip={t(lang, '代码等宽', 'Code')} aria-label={t(lang, '代码等宽', 'Code')} onClick={() => setOcrMode('code')}>
              <SfIcon name="chevron.left.forwardslash.chevron.right" pt={12.5} />
            </button>
            <span className="sm-vdiv" />
            <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '合并段落断行', 'Merge Lines')} aria-label={t(lang, '合并段落断行', 'Merge Lines')} onClick={() => void mergeLineBreaks()}>
              <SfIcon name="text.line.first.and.arrowtriangle.forward" pt={12.5} />
            </button>
            <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '清理多余空格', 'Clean Spaces')} aria-label={t(lang, '清理多余空格', 'Clean Spaces')} onClick={() => void cleanWhitespace()}>
              <SfIcon name="wand.and.rays" pt={12.5} />
            </button>
            <button
              type="button"
              className="sm-btn-24"
              data-sm-tip={t(lang, `切换字号 (${ocrFontSize}pt)`, `Font Size (${ocrFontSize}pt)`)} aria-label={t(lang, `切换字号 (${ocrFontSize}pt)`, `Font Size (${ocrFontSize}pt)`)}
              onClick={() => setOcrFontIdx((i) => (i + 1) % OCR_FONT_CYCLE.length)}
            >
              <SfIcon name="textformat.size" pt={12.5} />
            </button>
            <button type="button" className={`sm-btn-24 ${speakingText ? 'is-active' : ''}`} data-sm-tip={speakingText ? t(lang, '停止朗读', 'Stop Speaking') : t(lang, '朗读文本', 'Speak')} aria-label={t(lang, '朗读文本', 'Speak')} onClick={() => speakToggle(ocrText)}>
              <SfIcon name="speaker.wave.2" pt={12.5} />
            </button>
            <button type="button" className={`sm-btn-24 ${showFind ? 'is-active' : ''}`} data-sm-tip={t(lang, '查找 (Ctrl+F)', 'Find (Ctrl+F)')} aria-label={t(lang, '查找 (Ctrl+F)', 'Find (Ctrl+F)')} onClick={() => setShowFind((v) => { const next = !v; if (next) focusFindInput(); return next; })}>
              <SfIcon name="doc.text.magnifyingglass" pt={12.5} />
            </button>
            <span className="sm-vdiv" />
            <button type="button" className={`sm-btn-24 ${showOriginalImage ? 'is-active' : ''}`} data-sm-tip={t(lang, '原图对照', 'Original Image')} aria-label={t(lang, '原图对照', 'Original Image')} onClick={() => setShowOriginalImage((v) => !v)}>
              <SfIcon name="photo" pt={12.5} />
            </button>
            <button
              type="button"
              className="sm-btn-24"
              data-sm-tip={t(lang, '重新截屏 OCR', 'Re-Capture')}
              aria-label={t(lang, '重新截屏 OCR', 'Re-Capture')}
              onClick={() => void safeInvoke('open_selection_overlay', { mode: 'ocr', hideOcrSplit: true })}
            >
              <SfIcon name="viewfinder" pt={12.5} />
            </button>
            <span className="sm-vdiv" />
            <span style={{ position: 'relative', display: 'inline-flex' }}>
              <button
                type="button"
                className={`sm-btn-24 ${activePopover === 'selsearch' ? 'is-active' : ''}`}
                data-sm-tip={t(lang, '划词检索', 'Selection Search')} aria-label={t(lang, '划词检索', 'Selection Search')}
                onClick={() => setActivePopover(activePopover === 'selsearch' ? 'none' : 'selsearch')}
              >
                <SfIcon name="magnifyingglass" pt={12.5} />
              </button>
              <CompactPopover open={activePopover === 'selsearch'} onClose={() => setActivePopover('none')} width={224} align="left">
                {(() => {
                  const previewSel = getActiveOcrSelection().text.trim().slice(0, 14) || 'ScreenMind';
                  return (
                    <>
                      <div style={{ display: 'flex', alignItems: 'center', gap: 5, fontSize: 11, color: 'var(--sm-text-secondary)', padding: '2px 6px 5px', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
                        <SfIcon name="magnifyingglass" pt={11} />
                        <span>{t(lang, `搜索：「${previewSel}」`, `Search: "${previewSel}"`)}</span>
                      </div>
                      <div className="sm-hdiv" style={{ marginBottom: 4 }} />
                      {selectionEngines.map((eng) => (
                        <button
                          key={eng.id}
                          type="button"
                          className="sm-pop-row"
                          style={{ fontSize: 11.4, padding: '4.5px 7px' }}
                          onClick={async () => {
                            const selText = getActiveOcrSelection().text.slice(0, 120).trim() || 'ScreenMind';
                            const url = eng.urlTemplate.includes('{query}')
                              ? eng.urlTemplate.replace('{query}', encodeURIComponent(selText))
                              : `${eng.urlTemplate}${encodeURIComponent(selText)}`;
                            if (isTauriRuntime()) {
                              await safeInvoke('open_external_url', { url });
                            } else {
                              window.open(url, '_blank', 'noopener,noreferrer');
                            }
                            setActivePopover('none');
                            emitToast(t(lang, `已用 ${eng.label} 检索`, `Searched with ${eng.label}`));
                          }}
                        >
                          <span>{eng.label}</span>
                          <span style={{ color: 'var(--sm-text-tertiary)' }}><SfIcon name="arrow.up.right" pt={10} /></span>
                        </button>
                      ))}
                    </>
                  );
                })()}
              </CompactPopover>
            </span>
            <button
              type="button"
              className="sm-btn-24"
              data-sm-tip={t(lang, '复制全部', 'Copy All')} aria-label={t(lang, '复制全部', 'Copy All')}
              onClick={() => {
                void safeInvoke('write_text_to_clipboard', { text: ocrText });
                navigator.clipboard?.writeText(ocrText).catch(() => {});
                emitToast(t(lang, '已复制 OCR 文本', 'Copied OCR text'));
              }}
            >
              <CustomIcon name="copy_squares" size={13} />
            </button>
            <button
              type="button"
              className="sm-btn-24"
              data-sm-tip={t(lang, '送去翻译', 'Send Translate')} aria-label={t(lang, '送去翻译', 'Send Translate')}
              onClick={() => {
                setRightOpen(true);
                setRightMode('translate');
                void handleTranslate(true);
              }}
            >
              <SfIcon name="character.book.closed" pt={12.5} />
            </button>
            <button
              type="button"
              className="sm-btn-24"
              data-sm-tip={t(lang, '送去 AI 问答', 'Send AI')} aria-label={t(lang, '送去 AI 问答', 'Send AI')}
              onClick={() => {
                setRightOpen(true);
                setRightMode('chat');
                focusComposer();
              }}
            >
              <SfIcon name="bubble.left.and.text.bubble.right" pt={12.5} />
            </button>
            <span style={{ position: 'relative', display: 'inline-flex' }}>
              <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '导出', 'Export')} aria-label={t(lang, '导出', 'Export')} onClick={() => setOcrExportOpen((o) => !o)}>
                <SfIcon name="square.and.arrow.down" pt={12.5} />
              </button>
              <UnifiedExportPopover
                open={ocrExportOpen}
                lang={lang}
                defaultDir={ocrDefaultDir}
                formats={
                  capturedImagePath
                    ? [
                        { id: 'png', label: t(lang, '原始截图', 'Original Image'), ext: '.png', icon: 'photo', sfIcon: 'photo' },
                        { id: 'md', label: 'Markdown', ext: '.md', icon: 'text', sfIcon: 'doc.text' },
                        { id: 'txt', label: t(lang, '纯文本', 'Plain Text'), ext: '.txt', icon: 'text', sfIcon: 'doc.plaintext' },
                      ]
                    : [
                        { id: 'md', label: 'Markdown', ext: '.md', icon: 'text', sfIcon: 'doc.text' },
                        { id: 'txt', label: t(lang, '纯文本', 'Plain Text'), ext: '.txt', icon: 'text', sfIcon: 'doc.plaintext' },
                      ]
                }
                onClose={() => setOcrExportOpen(false)}
                onExport={async (fmt, mode) => {
                  const isImg = fmt === 'png' && capturedImagePath;
                  const saved = await safeInvoke<string | null>('export_payload', {
                    category: isImg ? 'screenshot' : 'ocrText',
                    format: fmt,
                    mode,
                    sourcePath: isImg ? capturedImagePath : null,
                    textContent: isImg ? null : ocrText,
                    pngBase64: null,
                    suggestedName: null,
                  });
                  if (saved) {
                    emitExportToast(t(lang, '已导出识别结果', 'Exported OCR result'), saved, lang, (p) => {
                      void safeInvoke('reveal_in_explorer', { path: p });
                    });
                  }
                }}
              />
            </span>
            <span style={{ position: 'relative', display: 'inline-flex' }}>
              <button
                type="button"
                className={`sm-btn-24 ${activePopover === 'ocrclip' ? 'is-active' : ''}`}
                data-sm-tip={t(lang, '从剪贴板加载至 OCR', 'Load Clipboard into OCR')}
                aria-label={t(lang, '打开超级剪贴板', 'Open Clipboard')}
                onClick={() => setActivePopover(activePopover === 'ocrclip' ? 'none' : 'ocrclip')}
              >
                <SfIcon name="clipboard" pt={12.5} />
              </button>
              <CompactPopover open={activePopover === 'ocrclip'} onClose={() => setActivePopover('none')} width={300} align="right" style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px' }}>
                  <strong style={{ fontSize: 11.6 }}>{t(lang, '从剪贴板加载至左栏', 'Load from Clipboard')}</strong>
                  <button type="button" onClick={() => { setActivePopover('none'); void safeInvoke('toggle_clipboard_panel'); }} style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 10.6, cursor: 'pointer', padding: 0 }}>
                    {t(lang, '超级剪贴板 ↗', 'Full Panel ↗')}
                  </button>
                </div>
                <div className="sm-hdiv" />
                <div style={{ maxHeight: 190, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 3 }}>
                  {recentClipItems.length === 0 ? (
                    <div style={{ padding: '10px 4px', textAlign: 'center', fontSize: 11, color: 'var(--sm-text-tertiary)' }}>
                      {t(lang, '暂无剪贴板记录', 'No clipboard history')}
                    </div>
                  ) : (
                    recentClipItems.slice(0, 8).map((ci) => (
                      <button
                        key={ci.id}
                        type="button"
                        className="sm-pop-row"
                        onClick={async () => {
                          setActivePopover('none');
                          if (ci.contentType === 'image' && ci.mediaPath) {
                            setCapturedImagePath(ci.mediaPath);
                            setShowOriginalImage(true);
                            if (ci.ocrText) {
                              updateOcrWithHistory(ci.ocrText);
                            } else {
                              const res = await safeInvoke<{ text: string; engineUsed?: string }>('run_ocr_on_file', { path: ci.mediaPath });
                              if (res?.text) {
                                updateOcrWithHistory(res.text);
                                if (res.engineUsed) setOcrEngineLabel(res.engineUsed);
                              }
                            }
                          } else if (ci.textContent || ci.ocrText) {
                            updateOcrWithHistory(ci.textContent || ci.ocrText || '');
                          }
                        }}
                      >
                        <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap', fontSize: 11.2 }}>
                          {ci.contentType === 'image' ? `[图片] ${ci.ocrText || ci.sourceAppName}` : ci.textContent || ci.metaSummary}
                        </span>
                        <span style={{ fontSize: 10, color: 'var(--sm-text-tertiary)', flexShrink: 0 }}>{ci.sourceAppName}</span>
                      </button>
                    ))
                  )}
                </div>
              </CompactPopover>
            </span>
            <div style={{ flex: 1 }} />
            <DarkTooltip
              text={
                vlmRunning
                  ? t(lang, '停止 VLM 增强', 'Stop VLM')
                  : !capturedImagePath
                    ? t(lang, '需先截屏获取原图才能启用 VLM 增强', 'Capture an image first to enable VLM')
                    : t(lang, '视觉模型 (VLM) 增强识别', 'VLM Vision Enhance')
              }
              align="right"
            >
              <button
                type="button"
                aria-label={t(lang, 'AI 增强', 'VLM Enhance')}
                disabled={!capturedImagePath && !vlmRunning}
                onClick={() => void handleVlmEnhanceOcr()}
                style={{
                  width: 28,
                  height: 26,
                  borderRadius: 7.5,
                  border: 0,
                  background: 'var(--sm-accent)',
                  color: 'var(--sm-accent-fg)',
                  opacity: !capturedImagePath && !vlmRunning ? 0.45 : 1,
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  flexShrink: 0,
                  cursor: !capturedImagePath && !vlmRunning ? 'not-allowed' : 'pointer',
                }}
              >
                <SfIcon name={vlmRunning ? 'stop.fill' : 'sparkles'} pt={12.5} />
              </button>
            </DarkTooltip>
          </div>

          {/* Find Drawer (Ctrl+F) with real match jump */}
          {showFind && (
            <div className="sm-card" style={{ padding: '6px 10px', borderRadius: 9, display: 'flex', alignItems: 'center', gap: 8 }}>
              <SfIcon name="magnifyingglass" pt={12} />
              <input
                ref={findInputRef}
                autoComplete="off"
                autoFocus
                {...ime.compositionProps}
                value={findQuery}
                onChange={(e) => { setFindQuery(e.target.value); setFindMatchIdx(0); }}
                onKeyDown={(e) => {
                  if (ime.isComposing(e)) return;
                  if (e.key === 'Enter') {
                    e.preventDefault();
                    jumpFindMatch(e.shiftKey ? -1 : 1);
                  } else if (e.key === 'Escape') {
                    setShowFind(false);
                  }
                }}
                placeholder={t(lang, '查找 OCR 文本…', 'Find in OCR text…')}
                style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', color: 'var(--sm-text-primary)', fontSize: 12 }}
              />
              <span className="sm-kbd tabular">{findCount > 0 ? `${Math.min(findMatchIdx + 1, findCount)}/${findCount}` : '0'}</span>
              <button type="button" className="sm-btn-24" style={{ width: 22, height: 22 }} aria-label="Prev match" onClick={() => jumpFindMatch(-1)}><SfIcon name="chevron.up" pt={10.5} /></button>
              <button type="button" className="sm-btn-24" style={{ width: 22, height: 22 }} aria-label="Next match" onClick={() => jumpFindMatch(1)}><SfIcon name="chevron.down" pt={10.5} /></button>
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
                    data-sm-tip={t(lang, '放大预览与编辑', 'Preview & Edit')}
                    aria-label={t(lang, '点击放大预览', 'Zoom Preview')}
                    onClick={() => {
                      if (capturedImagePath && isTauriRuntime()) {
                        void safeInvoke('open_long_image_studio_window', {
                          context: { imagePath: capturedImagePath, sourceKind: 'ocr', sourceId: null, startScroll: false },
                        });
                      } else if (imgUrl) {
                        setLightboxOpen(true);
                      }
                    }}
                  >
                    <SfIcon name="arrow.up.left.and.arrow.down.right" pt={10.5} />
                  </button>
                  <button type="button" className="sm-btn-24" style={{ width: 20, height: 20 }} onClick={() => setShowOriginalImage(false)}>
                    <SfIcon name="chevron.up" pt={10.5} />
                  </button>
                </span>
              </div>
              <div
                className="sm-img-preview-box"
                data-sm-tip={imgUrl ? t(lang, '点击放大查看高清原图', 'Click to view & edit full image') : undefined}
                data-sm-tip-pos="bottom"
                onClick={() => {
                  if (capturedImagePath && isTauriRuntime()) {
                    void safeInvoke('open_long_image_studio_window', {
                      context: { imagePath: capturedImagePath, sourceKind: 'ocr', sourceId: null, startScroll: false },
                    });
                  } else if (imgUrl) {
                    setLightboxOpen(true);
                  }
                }}
                style={{ height: 'clamp(132px, 24vh, 300px)', borderRadius: 7, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'center', overflow: 'hidden', position: 'relative', cursor: imgUrl ? 'zoom-in' : 'default' }}
              >
                {imgUrl ? (
                  <>
                    <img src={imgUrl} alt="original-ocr" style={{ maxWidth: '100%', maxHeight: '100%', objectFit: 'contain' }} />
                    <span className="sm-img-zoom-pill">
                      <SfIcon name="plus.magnifyingglass" pt={10.5} />
                      {t(lang, '点击放大预览', 'Click to Preview')}
                    </span>
                  </>
                ) : (
                  <span style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)' }}>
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
                ref={ocrTextareaRef}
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
                fontSize: 10.6,
                color: 'var(--sm-read-text2)',
              }}
            >
              <span>
                {vlmRunning
                  ? t(lang, 'VLM 视觉增强识别中…（再次点击闪星可停止）', 'VLM vision enhancement streaming…')
                  : `${ocrEngineLabel} · ${t(lang, '离线', 'Offline')} · ${ocrText.length} ${t(lang, '字符', 'chars')} · ${ocrText.split('\n').length} ${t(lang, '行', 'lines')}`}
              </span>
              <button
                type="button"
                aria-label="Undo OCR"
                disabled={ocrHistory.length === 0}
                onClick={undoOcr}
                style={{ border: 0, background: 'none', color: 'inherit', opacity: ocrHistory.length === 0 ? 0.38 : 1, display: 'inline-flex', cursor: ocrHistory.length === 0 ? 'default' : 'pointer', padding: 0 }}
              >
                <SfIcon name="arrow.uturn.backward" pt={11} />
              </button>
            </div>
          </div>
        </section>

        {rightOpen && (
          <div
            className="sm-split-divider"
            onMouseDown={(e) => {
              e.preventDefault();
              setDraggingSplit(true);
            }}
            style={{ cursor: 'col-resize' }}
          />
        )}

        {/* Right AI / Translation Pane */}
        {rightOpen && (
          <section
            style={{
              flex: 1,
              minWidth: 0,
              padding: '10px 12px 12px',
              display: 'flex',
              flexDirection: 'column',
              gap: 8,
              background: 'var(--sm-pane-bg)',
              containerType: 'inline-size',
            }}
          >
            {rightMode === 'translate' ? (
              <>
                <div className="sm-toolbar" style={{ gap: 5 }}>
                  <ThemedSelect
                    ariaLabel={t(lang, '翻译引擎', 'Translation Engine')}
                    value={translateEngine}
                    onChange={setTranslateEngine}
                    width={102}
                    height={24}
                    options={[
                      { value: 'ai', label: t(lang, '大模型精译', 'AI Translate') },
                      { value: 'offline', label: t(lang, '离线快译', 'Fast Offline') },
                    ]}
                  />
                  <span className="sm-vdiv" />
                  <ThemedSelect
                    ariaLabel={t(lang, '源语言', 'Source Language')}
                    value={sourceLang}
                    onChange={setSourceLang}
                    width={88}
                    height={24}
                    options={[
                      { value: '自动检测', label: t(lang, '自动检测', 'Auto') },
                      { value: 'English', label: 'English' },
                      { value: '简体中文', label: '简体中文' },
                      { value: '日本語', label: '日本語' },
                    ]}
                  />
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
                  <ThemedSelect
                    ariaLabel={t(lang, '目标语言', 'Target Language')}
                    value={targetLang}
                    onChange={(v) => {
                      setTargetLang(v);
                      onChangeSettings?.({ translateTarget: v });
                    }}
                    width={88}
                    height={24}
                    options={[
                      { value: '简体中文', label: '简体中文' },
                      { value: '繁體中文', label: '繁體中文' },
                      { value: 'English', label: 'English' },
                      { value: '日本語', label: '日本語' },
                      { value: '한국어', label: '한국어' },
                    ]}
                  />
                  <span className="sm-vdiv" />
                  <ThemedSelect
                    ariaLabel={t(lang, '翻译风格', 'Translation Style')}
                    value={translateStyle}
                    onChange={(v) => setTranslateStyle(v as 'technical' | 'natural' | 'academic')}
                    width={92}
                    height={24}
                    align="right"
                    options={[
                      { value: 'technical', label: t(lang, '技术文档', 'Technical') },
                      { value: 'natural', label: t(lang, '地道润色', 'Natural') },
                      { value: 'academic', label: t(lang, '学术严谨', 'Academic') },
                    ]}
                  />
                  <div style={{ flex: 1 }} />
                  <button type="button" className={`sm-btn-24 ${speakingText ? 'is-active' : ''}`} onClick={() => speakToggle(translatedText)} data-sm-tip={t(lang, '朗读译文', 'Speak Translation')} aria-label={t(lang, '朗读译文', 'Speak Translation')}>
                    <SfIcon name="speaker.wave.2" pt={12} />
                  </button>
                  <button
                    type="button"
                    className="sm-btn-24"
                    disabled={!translatedText}
                    style={{ opacity: translatedText ? 1 : 0.4 }}
                    onClick={() => {
                      void safeInvoke('write_text_to_clipboard', { text: translatedText });
                      navigator.clipboard?.writeText(translatedText).catch(() => {});
                      emitToast(t(lang, '已复制译文', 'Copied translation'));
                    }}
                    data-sm-tip={t(lang, '复制译文', 'Copy Translation')} aria-label={t(lang, '复制译文', 'Copy Translation')}
                  >
                    <CustomIcon name="copy_squares" size={13} />
                  </button>
                  <button
                    type="button"
                    onClick={() => void handleTranslate()}
                    data-sm-tip={translating ? t(lang, '停止翻译', 'Stop Translation') : t(lang, '立即翻译', 'Translate Now')}
                    aria-label={translating ? t(lang, '停止翻译', 'Stop Translation') : t(lang, '立即翻译', 'Translate Now')}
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
                    <SfIcon name={translating ? 'stop.fill' : 'arrow.clockwise'} pt={translating ? 10 : 11.8} />
                  </button>
                </div>

                <div className="sm-read-sheet" style={{ flex: 1, display: 'flex', flexDirection: 'column', justifyContent: 'space-between', overflow: 'hidden' }}>
                  <div style={{ flex: 1, padding: 14, fontSize: 13.5, lineHeight: 1.6, overflowY: 'auto', whiteSpace: 'pre-wrap' }}>
                    {translatedText ||
                      (translating
                        ? t(lang, '正在流式翻译…', 'Translating…')
                        : t(lang, '点击右上角刷新按钮将左侧原文 1:1 精译为目标语言。', 'Click refresh above to translate left OCR text side by side.'))}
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
                        void safeInvoke('write_text_to_clipboard', { text: translatedText });
                        navigator.clipboard?.writeText(translatedText).catch(() => {});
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
                      {(() => {
                        const filtered = models.filter(
                          (m) =>
                            (modelProviderFilter === 'all' || m.provider === modelProviderFilter) &&
                            m.id.toLowerCase().includes(modelSearch.toLowerCase()),
                        );
                        const grouped = Array.from(
                          filtered.reduce((map, m) => {
                            const list = map.get(m.provider) ?? [];
                            list.push(m);
                            map.set(m.provider, list);
                            return map;
                          }, new Map<string, typeof models>()),
                        );
                        const selectModelItem = (m: (typeof models)[number]) => {
                          setSelectedModel(m.id);
                          setActiveProviderOverride(providerLabelToId(m.provider));
                          setActivePopover('none');
                          if (reaskTargetMsgId) {
                            const idx = messages.findIndex((msg) => msg.id === reaskTargetMsgId);
                            setReaskTargetMsgId(null);
                            if (idx > 0) {
                              const prevUser = [...messages.slice(0, idx)].reverse().find((x) => x.role === 'user');
                              if (prevUser) {
                                const beforeUserIdx = messages.findIndex((x) => x.id === prevUser.id);
                                void handleSend(prevUser.text, {
                                  modelOverride: m.id,
                                  baseMessages: messages.slice(0, beforeUserIdx),
                                });
                              }
                            }
                          }
                        };
                        const safeHighlight = Math.min(modelHighlightIdx, Math.max(0, filtered.length - 1));
                        return (
                          <>
                            <div style={{ padding: '8px 10px 6px', display: 'flex', flexDirection: 'column', gap: 6 }}>
                              <div className="sm-input" style={{ height: 34, display: 'flex', alignItems: 'center', gap: 6, fontSize: 12 }}>
                                <SfIcon name="magnifyingglass" pt={12} />
                                <input autoComplete="off"
                                  autoFocus
                                  value={modelSearch}
                                  onChange={(e) => {
                                    setModelSearch(e.target.value);
                                    setModelHighlightIdx(0);
                                  }}
                                  onKeyDown={(e) => {
                                    if (ime.isComposing(e)) return;
                                    if (e.key === 'ArrowDown' && filtered.length > 0) {
                                      e.preventDefault();
                                      setModelHighlightIdx((i) => (i + 1) % filtered.length);
                                    } else if (e.key === 'ArrowUp' && filtered.length > 0) {
                                      e.preventDefault();
                                      setModelHighlightIdx((i) => (i - 1 + filtered.length) % filtered.length);
                                    } else if (e.key === 'Enter' && filtered.length > 0) {
                                      e.preventDefault();
                                      selectModelItem(filtered[safeHighlight]);
                                    } else if (e.key === 'Escape') {
                                      e.preventDefault();
                                      setActivePopover('none');
                                    }
                                  }}
                                  placeholder={t(lang, '搜索模型（如 qwen、gpt、claude）…', 'Search models (e.g. qwen, gpt, claude)…')}
                                  style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', fontSize: 12 }}
                                />
                                <span className="sm-badge sm-badge-muted tabular" style={{ fontSize: 9.5, padding: '1px 5px' }}>{filtered.length}</span>
                              </div>
                              <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6 }}>
                                <ThemedSelect
                                  ariaLabel={t(lang, '筛选服务商', 'Filter Provider')}
                                  leadingSfIcon="cpu"
                                  value={modelProviderFilter}
                                  onChange={(v) => {
                                    setModelProviderFilter(v);
                                    setModelHighlightIdx(0);
                                  }}
                                  height={24}
                                  width={168}
                                  options={[
                                    { value: 'all', label: t(lang, '全部服务商', 'All Providers') },
                                    { value: 'Anthropic', label: 'Anthropic Claude' },
                                    { value: 'OpenAI', label: 'OpenAI' },
                                    { value: 'Gemini', label: 'Google Gemini' },
                                    { value: 'OpenAI-Compat', label: t(lang, 'OpenAI 兼容', 'OpenAI Compatible') },
                                    { value: 'Ollama', label: 'Ollama (Local)' },
                                  ]}
                                />
                                <button
                                  type="button"
                                  className="sm-btn-24"
                                  disabled={refreshingModels}
                                  style={{ border: '1px solid var(--sm-border-subtle)', opacity: refreshingModels ? 0.5 : 1 }}
                                  data-sm-tip={t(lang, '刷新模型列表', 'Refresh Models')} aria-label={t(lang, '刷新模型列表', 'Refresh Models')}
                                  onClick={async () => {
                                    if (refreshingModels) return;
                                    setRefreshingModels(true);
                                    try {
                                      const pid = activeProviderOverride || settingsState?.aiProvider || 'openAICompatible';
                                      const fetched = await safeInvoke<string[]>('list_ai_models', {
                                        providerId: pid,
                                        baseUrl: settingsState?.providerBaseUrls?.[pid] || settingsState?.aiBaseUrl || '',
                                      });
                                      if (fetched && fetched.length > 0) {
                                        const normalizedLabel = providerIdToLabel(pid);
                                        setModels(
                                          fetched.map((id) => ({
                                            id,
                                            provider: normalizedLabel,
                                            vision: /vl|vision|4o|4\.1|claude|gemini/i.test(id),
                                            reasoning: /r1|o1|o3|o4|reason|think|sonnet|2\.5/i.test(id),
                                          })),
                                        );
                                        emitToast(t(lang, `已刷新 ${fetched.length} 个模型`, `Loaded ${fetched.length} models`));
                                      } else {
                                        emitToast(t(lang, '未返回新模型，请检查模型端点设置', 'No models returned'));
                                      }
                                    } catch (e) {
                                      emitToast(String(e), { tone: 'error' });
                                    } finally {
                                      setRefreshingModels(false);
                                    }
                                  }}
                                >
                                  <SfIcon name="arrow.clockwise" pt={11.5} />
                                </button>
                              </div>
                            </div>
                            <div className="sm-hdiv" />
                            <div style={{ padding: '6px 8px', maxHeight: 230, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 2 }}>
                              {grouped.map(([provider, list], gIdx) => (
                                <React.Fragment key={provider}>
                                  <div
                                    style={{
                                      display: 'flex',
                                      justifyContent: 'space-between',
                                      fontSize: 10,
                                      fontWeight: 600,
                                      letterSpacing: '0.03em',
                                      color: 'var(--sm-text-tertiary)',
                                      padding: gIdx === 0 ? '2px 7px' : '6px 7px 2px',
                                    }}
                                  >
                                    <span>{provider.toUpperCase()}</span>
                                    <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 9.5 }}>{list.length}</span>
                                  </div>
                                  {list.map((m) => {
                                    const flatIdx = filtered.indexOf(m);
                                    const isHighlighted = flatIdx === safeHighlight;
                                    return (
                                    <button
                                      key={m.id}
                                      type="button"
                                      className={`sm-pop-row ${selectedModel === m.id || isHighlighted ? 'is-active' : ''}`}
                                      style={{ fontWeight: selectedModel === m.id ? 600 : 400 }}
                                      onMouseEnter={() => setModelHighlightIdx(flatIdx)}
                                      onClick={() => selectModelItem(m)}
                                    >
                                      <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                        <span>{m.id}</span>
                                        {m.vision && <span style={{ color: 'var(--sm-text-secondary)', display: 'inline-flex' }} data-sm-tip="Vision"><SfIcon name="eye" pt={9.5} /></span>}
                                        {m.reasoning && <span style={{ color: 'var(--sm-accent-ink)', display: 'inline-flex' }} data-sm-tip="Reasoning"><SfIcon name="sparkles" pt={9.5} /></span>}
                                      </span>
                                      {selectedModel === m.id && (
                                        <span style={{ color: 'var(--sm-accent-ink)', display: 'inline-flex' }}>
                                          <SfIcon name="checkmark.circle.fill" pt={12.5} />
                                        </span>
                                      )}
                                    </button>
                                  );})}
                                </React.Fragment>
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
                                <SfIcon name="slider.horizontal.3" pt={9.8} /> {t(lang, '模型设置', 'Settings')}
                              </button>
                            </div>
                          </>
                        );
                      })()}
                    </CompactPopover>
                  </span>

                  <span className="sm-vdiv" />

                  {/* 1. Web Search (Blueprint-1 exact 286px) */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${webSearchOn ? 'is-active' : ''}`}
                      data-sm-tip={t(lang, '联网搜索', 'Web Search')} aria-label={t(lang, '联网搜索', 'Web Search')}
                      onClick={() => setActivePopover(activePopover === 'web' ? 'none' : 'web')}
                    >
                      <SfIcon name="globe" pt={12.5} />
                    </button>
                    <CompactPopover open={activePopover === 'web'} onClose={() => setActivePopover('none')} width={286} align="left">
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px', gap: 8 }}>
                        <div>
                          <div style={{ fontSize: 12, fontWeight: 600 }}>{t(lang, '启用 AI 联网融合检索', 'Enable AI Web Search')}</div>
                          <div style={{ fontSize: 10.4, color: 'var(--sm-text-secondary)' }}>{t(lang, '自动检索实时资料并附带 [1][2] 引用角标', 'Ground answers with live sources & [1][2] citations')}</div>
                        </div>
                        <button type="button" className="sm-switch" data-checked={webSearchOn ? 'true' : 'false'} onClick={() => setWebSearchOn((v) => !v)}>
                          <span className="sm-switch-thumb" />
                        </button>
                      </div>
                      <div className="sm-hdiv" style={{ margin: '7px 0' }} />
                      <div style={{ display: 'flex', justifyContent: 'space-between', padding: '0 4px 4px', fontSize: 10.4, color: 'var(--sm-text-tertiary)' }}>
                        <span>{t(lang, '搜索引擎顺序（按顺序自动回退）', 'Search Engines (Fallback Order)')}</span>
                        <button type="button" onClick={() => { setActivePopover('none'); openInlineOrStandaloneSettings('search'); }} style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontWeight: 500, cursor: 'pointer', padding: 0, fontSize: 10.4 }}>
                          {t(lang, '管理引擎…', 'Manage…')}
                        </button>
                      </div>
                      {(settingsState?.unifiedSearchEngines?.length
                        ? settingsState.unifiedSearchEngines.slice(0, 6).map((e, idx) => ({
                            id: e.id,
                            label: lang === 'zh-Hans' ? e.nameZh : e.nameEn,
                            pref: idx === 0,
                            tag: e.kind === 'free' ? t(lang, '免 Key', 'No Key') : e.kind === 'selfhost' ? 'Self-Host' : e.kind === 'mcp' ? 'MCP' : 'API',
                          }))
                        : [
                            { id: 'bing', label: 'Bing', pref: true, tag: t(lang, '免 Key', 'No Key') },
                            { id: 'google', label: 'Google', pref: false, tag: t(lang, '免 Key', 'No Key') },
                            { id: 'baidu', label: t(lang, '百度', 'Baidu'), pref: false, tag: t(lang, '免 Key', 'No Key') },
                            { id: 'tavily', label: 'Tavily AI Search', pref: false, tag: 'API' },
                          ]
                      ).map((e) => {
                        const on = Boolean(webEngineToggles[e.id]);
                        return (
                          <button
                            key={e.id}
                            type="button"
                            className="sm-pop-row"
                            onClick={() => {
                              const nextOn = !on;
                              setWebEngineToggles((prev) => ({ ...prev, [e.id]: nextOn }));
                              if (settingsState?.unifiedSearchEngines && onChangeSettings) {
                                onChangeSettings({
                                  unifiedSearchEngines: settingsState.unifiedSearchEngines.map((u) =>
                                    u.id === e.id ? { ...u, enabled: nextOn } : u,
                                  ),
                                });
                              }
                            }}
                          >
                            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                              <span style={{ color: on ? 'var(--sm-accent)' : 'var(--sm-text-tertiary)', display: 'inline-flex' }}>
                                <SfIcon name={on ? 'checkmark.square.fill' : 'square'} pt={12} />
                              </span>
                              <span>{e.label}</span>
                              {e.pref && <span className="sm-badge sm-badge-soft" style={{ fontSize: 9, padding: '1px 5px' }}>{t(lang, '首选', 'Preferred')}</span>}
                            </span>
                            <span style={{ padding: '1.5px 5px', borderRadius: 3.5, background: 'var(--sm-control-fill)', fontSize: 9.5, color: 'var(--sm-text-secondary)' }}>{e.tag}</span>
                          </button>
                        );
                      })}
                    </CompactPopover>
                  </span>

                  {/* 2. MCP Tools (Blueprint-1 exact 292px: leading checkboxes, NO switch, mutually exclusive trailing badge vs Sign In) */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${activeMcpCount > 0 ? 'is-active' : ''}`}
                      style={{ position: 'relative' }}
                      data-sm-tip="MCP Tools" aria-label="MCP Tools"
                      onClick={() => setActivePopover(activePopover === 'mcp' ? 'none' : 'mcp')}
                    >
                      <SfIcon name="point.3.connected.trianglepath.dotted" pt={12.5} />
                      {activeMcpCount > 0 && (
                        <span className="tabular" style={{ position: 'absolute', top: -2, right: -3, fontSize: 8.5, fontWeight: 700, padding: '0 3.5px', borderRadius: 99, background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)', lineHeight: '13px' }}>
                          {activeMcpCount}
                        </span>
                      )}
                    </button>
                    <CompactPopover open={activePopover === 'mcp'} onClose={() => setActivePopover('none')} width={292} align="left">
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px' }}>
                        <strong style={{ fontSize: 12 }}>{t(lang, '挂载 MCP 工具服务器', 'MCP Tool Servers')}</strong>
                        <button type="button" onClick={() => { setActivePopover('none'); openInlineOrStandaloneSettings('mcp'); }} style={{ border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 11, cursor: 'pointer', padding: 0 }}>
                          {t(lang, '管理 MCP…', 'Manage MCP…')}
                        </button>
                      </div>
                      <div className="sm-hdiv" style={{ margin: '6px 0' }} />
                      {mcpServers.map((s) => (
                        <div key={s.id} className="sm-pop-row">
                          <button
                            type="button"
                            onClick={() => !s.needsAuth && setMcpServers((prev) => prev.map((x) => (x.id === s.id ? { ...x, enabled: !x.enabled } : x)))}
                            style={{ border: 0, background: 'none', color: 'inherit', padding: 0, display: 'flex', alignItems: 'center', gap: 7, minWidth: 0, flex: 1, textAlign: 'left', cursor: s.needsAuth ? 'default' : 'pointer' }}
                          >
                            <span style={{ color: s.enabled && !s.needsAuth ? 'var(--sm-accent)' : 'var(--sm-text-tertiary)', display: 'inline-flex', flexShrink: 0 }}>
                              <SfIcon name={s.enabled && !s.needsAuth ? 'checkmark.square.fill' : 'square'} pt={12.5} />
                            </span>
                            <div style={{ minWidth: 0 }}>
                              <div style={{ fontSize: 11.8, fontWeight: 600 }}>{s.name}</div>
                              <div style={{ fontSize: 10.2, color: s.needsAuth ? 'var(--sm-status-danger)' : 'var(--sm-text-secondary)' }}>
                                {s.needsAuth ? '● 401 OAuth' : `● ${t(lang, `已连接 · ${s.tools} 个工具`, `Connected · ${s.tools} tools`)}`}
                              </div>
                            </div>
                          </button>
                          {s.needsAuth ? (
                            <button
                              type="button"
                              onClick={() => safeInvoke('start_mcp_oauth_flow', { serverName: s.name, serverUrl: s.url || 'https://api.example.com/mcp' })}
                              style={{ padding: '3px 7px', borderRadius: 5, border: 0, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 10.5, fontWeight: 600, cursor: 'pointer', flexShrink: 0 }}
                            >
                              {t(lang, '身份验证', 'Sign In')}
                            </button>
                          ) : (
                            <span style={{ fontFamily: 'var(--font-mono)', fontSize: 9, padding: '2px 5px', borderRadius: 4, background: 'var(--sm-control-fill)', color: 'var(--sm-text-secondary)', flexShrink: 0 }}>
                              {s.transport}
                            </span>
                          )}
                        </div>
                      ))}
                    </CompactPopover>
                  </span>

                  {/* 3. Persona (Blueprint-1 exact 286px, 5 cases with icons + subtitles + Reset) */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${persona !== 'default' ? 'is-active' : ''}`}
                      data-sm-tip={t(lang, '会话角色', 'Persona')} aria-label={t(lang, '会话角色', 'Persona')}
                      onClick={() => setActivePopover(activePopover === 'persona' ? 'none' : 'persona')}
                    >
                      <SfIcon name="sparkles" pt={12.5} />
                    </button>
                    <CompactPopover open={activePopover === 'persona'} onClose={() => setActivePopover('none')} width={286} align="left">
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px 5px' }}>
                        <strong style={{ fontSize: 12 }}>{t(lang, '会话角色与风格', 'Session Persona')}</strong>
                        <button
                          type="button"
                          onClick={() => { setPersona('default'); setCustomPersonaPrompt(''); }}
                          style={{ border: 0, background: 'none', color: 'var(--sm-text-secondary)', fontSize: 10.8, cursor: 'pointer', padding: 0 }}
                        >
                          {t(lang, '恢复默认', 'Reset')}
                        </button>
                      </div>
                      <div className="sm-hdiv" style={{ marginBottom: 5 }} />
                      {(
                        [
                          ['default', 'sparkles', t(lang, '默认助手', 'Default'), t(lang, '通用清晰回答，自动结合上下文', 'Balanced answers grounded in context')],
                          ['code', 'chevron.left.forwardslash.chevron.right', t(lang, '代码专家', 'Code Expert'), t(lang, '直接定位根因，给出可运行代码与边界说明', 'Root-cause focused with runnable code')],
                          ['concise', 'list.bullet.rectangle', t(lang, '精炼总结', 'Concise'), t(lang, '结论先行，用结构化要点提炼关键信息', 'Bottom-line first, structured bullets')],
                          ['translate', 'character.book.closed', t(lang, '翻译润色', 'Translate & Polish'), t(lang, '准确直译并润色为自然地道表达', 'Accurate translation & natural polishing')],
                          ['custom', 'slider.horizontal.3', t(lang, '自定义指令', 'Custom'), t(lang, '为当前会话指定专属系统提示词', 'Custom system instruction for this chat')],
                        ] as const
                      ).map(([id, ic, lbl, sub]) => {
                        const act = persona === id;
                        return (
                          <button
                            key={id}
                            type="button"
                            className={`sm-pop-row ${act ? 'is-active' : ''}`}
                            onClick={() => {
                              setPersona(id);
                              if (id !== 'custom') setActivePopover('none');
                            }}
                          >
                            <div style={{ display: 'flex', alignItems: 'flex-start', gap: 7, minWidth: 0 }}>
                              <span style={{ color: act ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)', paddingTop: 1, width: 16, justifyContent: 'center', flexShrink: 0, display: 'inline-flex' }}>
                                <SfIcon name={ic} pt={11.5} />
                              </span>
                              <div style={{ minWidth: 0 }}>
                                <div style={{ fontSize: 11.6, fontWeight: act ? 600 : 500 }}>{lbl}</div>
                                <div style={{ fontSize: 10, color: 'var(--sm-text-secondary)', whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{sub}</div>
                              </div>
                            </div>
                            {act && <span style={{ color: 'var(--sm-accent-ink)', flexShrink: 0 }}><SfIcon name="checkmark" pt={10.5} /></span>}
                          </button>
                        );
                      })}
                      {persona === 'custom' && (
                        <div style={{ marginTop: 6, paddingTop: 6, borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 5 }}>
                          <textarea
                            rows={2}
                            value={customPersonaPrompt}
                            onChange={(e) => setCustomPersonaPrompt(e.target.value)}
                            placeholder={t(lang, '输入专属系统提示词…', 'Enter custom system prompt…')}
                            className="sm-input"
                            style={{ height: 52, padding: '6px 8px', resize: 'none', fontSize: 11 }}
                          />
                          <div style={{ display: 'flex', justifyContent: 'flex-end' }}>
                            <button type="button" className="sm-primary-btn" style={{ height: 24, fontSize: 11 }} onClick={() => setActivePopover('none')}>
                              {t(lang, '应用', 'Apply')}
                            </button>
                          </div>
                        </div>
                      )}
                    </CompactPopover>
                  </span>

                  <span className="sm-vdiv" />

                  {/* 4–7. Four Quick Prompt Icons + 8. plus.circle (296px Blueprint-1 QuickPromptsManagerPopover) */}
                  {customPrompts.slice(0, 4).map((cmd) => (
                    <button
                      key={cmd.id}
                      type="button"
                      className="sm-btn-24"
                      data-sm-tip={t(lang, cmd.labelZh, cmd.labelEn)} aria-label={t(lang, cmd.labelZh, cmd.labelEn)}
                      onClick={() => handleSend(cmd.body)}
                    >
                      <SfIcon name={cmd.sfIcon} pt={12.5} />
                    </button>
                  ))}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button
                      type="button"
                      className={`sm-btn-24 ${activePopover === 'quickprompts' ? 'is-active' : ''}`}
                      data-sm-tip={t(lang, '管理快捷指令', 'Manage Quick Prompts')} aria-label={t(lang, '管理快捷指令', 'Manage Quick Prompts')}
                      onClick={() => setActivePopover(activePopover === 'quickprompts' ? 'none' : 'quickprompts')}
                    >
                      <SfIcon name="plus.circle" pt={12.5} />
                    </button>
                    <CompactPopover open={activePopover === 'quickprompts'} onClose={() => setActivePopover('none')} width={296} align="left" style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                      <strong style={{ fontSize: 12, padding: '2px 4px 0' }}>{t(lang, '快捷指令管理', 'Quick Prompt Templates')}</strong>
                      <div className="sm-hdiv" />
                      <div style={{ display: 'flex', flexDirection: 'column', gap: 2, maxHeight: 160, overflowY: 'auto' }}>
                        {customPrompts.map((p, pIdx) => (
                          <div key={p.id} className="sm-pop-row" style={{ gap: 6, fontSize: 11.4 }}>
                            <button
                              type="button"
                              onClick={() => { setComposer(p.body); setActivePopover('none'); }}
                              style={{ border: 0, background: 'none', color: 'inherit', display: 'inline-flex', alignItems: 'center', gap: 6, flex: 1, textAlign: 'left', cursor: 'pointer', padding: 0, minWidth: 0 }}
                            >
                              <SfIcon name={p.sfIcon} pt={11.5} />
                              <strong style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{t(lang, p.labelZh, p.labelEn)}</strong>
                            </button>
                            <span style={{ display: 'inline-flex', gap: 4, flexShrink: 0 }}>
                              <button
                                type="button"
                                className="sm-btn-24"
                                style={{ width: 20, height: 20, color: 'var(--sm-text-secondary)' }}
                                data-sm-tip={t(lang, '编辑', 'Edit')} aria-label={t(lang, '编辑', 'Edit')}
                                onClick={() => {
                                  setEditingPromptId(p.id);
                                  setNewPromptName(t(lang, p.labelZh, p.labelEn));
                                  setNewPromptBody(p.body);
                                }}
                              >
                                <SfIcon name="pencil" pt={10.5} />
                              </button>
                              {pIdx >= 1 && (
                                <button
                                  type="button"
                                  className="sm-btn-24"
                                  style={{ width: 20, height: 20, color: 'var(--sm-status-danger)' }}
                                  data-sm-tip={t(lang, '删除', 'Delete')} aria-label={t(lang, '删除', 'Delete')}
                                  onClick={() => {
                                    setCustomPrompts((prev) => prev.filter((x) => x.id !== p.id));
                                    void safeInvoke('delete_ai_prompt', { id: p.id });
                                  }}
                                >
                                  <SfIcon name="trash" pt={10.5} />
                                </button>
                              )}
                            </span>
                          </div>
                        ))}
                      </div>
                      <div className="sm-hdiv" />
                      <div style={{ fontSize: 10.8, fontWeight: 600, color: 'var(--sm-text-secondary)', padding: '0 2px' }}>
                        {editingPromptId ? t(lang, '编辑快捷指令', 'Edit Quick Prompt') : t(lang, '新增快捷指令', 'New Quick Prompt')}
                      </div>
                      <input autoComplete="off"
                        value={newPromptName}
                        onChange={(e) => setNewPromptName(e.target.value)}
                        placeholder={t(lang, '指令名称（如：生成单元测试）', 'Prompt Name (e.g. Unit Tests)')}
                        className="sm-input"
                        style={{ height: 26, fontSize: 11 }}
                      />
                      <input autoComplete="off"
                        value={newPromptBody}
                        onChange={(e) => setNewPromptBody(e.target.value)}
                        placeholder={t(lang, '输入提示词内容…', 'Prompt instructions…')}
                        className="sm-input"
                        style={{ height: 26, fontSize: 11 }}
                      />
                      <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 6 }}>
                        {editingPromptId && (
                          <button
                            type="button"
                            className="sm-secondary-btn"
                            style={{ height: 24, fontSize: 11 }}
                            onClick={() => { setEditingPromptId(null); setNewPromptName(''); setNewPromptBody(''); }}
                          >
                            {t(lang, '取消', 'Cancel')}
                          </button>
                        )}
                        <button
                          type="button"
                          className="sm-primary-btn"
                          style={{ height: 24, fontSize: 11 }}
                          onClick={() => {
                            if (!newPromptName.trim()) return;
                            const body = newPromptBody.trim() || newPromptName.trim();
                            if (editingPromptId) {
                              const updatedName = newPromptName.trim();
                              setCustomPrompts((prev) =>
                                prev.map((x) => (x.id === editingPromptId ? { ...x, labelZh: updatedName, labelEn: updatedName, body } : x)),
                              );
                              void safeInvoke('upsert_ai_prompt', {
                                prompt: { id: editingPromptId, name: updatedName, icon: 'bolt', promptBody: body, sortOrder: 10, isBuiltin: false },
                              });
                              setEditingPromptId(null);
                              emitToast(t(lang, '已更新并持久化快捷指令', 'Updated quick prompt'));
                            } else {
                              const newId = `qp-${Date.now()}`;
                              const name = newPromptName.trim();
                              setCustomPrompts((prev) => [
                                ...prev,
                                {
                                  id: newId,
                                  cmd: `/${name.toLowerCase().replace(/\s+/g, '-')}`,
                                  sfIcon: 'bolt',
                                  labelZh: name,
                                  labelEn: name,
                                  body,
                                },
                              ]);
                              void safeInvoke('upsert_ai_prompt', {
                                prompt: { id: newId, name, icon: 'bolt', promptBody: body, sortOrder: customPrompts.length + 1, isBuiltin: false },
                              });
                              emitToast(t(lang, '已添加并持久化快捷指令', 'Added quick prompt'));
                            }
                            setNewPromptName('');
                            setNewPromptBody('');
                          }}
                        >
                          {editingPromptId ? t(lang, '保存修改', 'Save') : t(lang, '添加指令', 'Add Prompt')}
                        </button>
                      </div>
                    </CompactPopover>
                  </span>

                  <div style={{ flex: 1 }} />
                  <span className="sm-vdiv" />

                  {/* 9–12. History (304px with Search + Pin/Export/Delete), Copy Latest, Regenerate, Clear */}
                  <span style={{ position: 'relative', display: 'inline-flex' }}>
                    <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '历史对话', 'History')} aria-label={t(lang, '历史对话', 'History')} onClick={() => setActivePopover(activePopover === 'history' ? 'none' : 'history')}>
                      <SfIcon name="clock.arrow.circlepath" pt={12.5} />
                    </button>
                    <CompactPopover open={activePopover === 'history'} onClose={() => setActivePopover('none')} width={304} align="right">
                      <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', padding: '2px 4px 5px' }}>
                        <strong style={{ fontSize: 12 }}>{t(lang, '历史对话记录', 'Conversation History')}</strong>
                        <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-tertiary)' }}>{historySessions.length}</span>
                      </div>
                      <div className="sm-input" style={{ display: 'flex', alignItems: 'center', gap: 5, height: 26, fontSize: 11 }}>
                        <SfIcon name="magnifyingglass" pt={11} />
                        <input autoComplete="off"
                          autoFocus
                          value={historySearch}
                          onChange={(e) => setHistorySearch(e.target.value)}
                          placeholder={t(lang, '搜索历史标题或模型…', 'Search title or model…')}
                          style={{ flex: 1, border: 0, background: 'transparent', outline: 'none', fontSize: 11 }}
                        />
                      </div>
                      <div className="sm-hdiv" style={{ margin: '6px 0' }} />
                      {historySessions
                        .filter(
                          (s) =>
                            !historySearch.trim() ||
                            s.title.toLowerCase().includes(historySearch.toLowerCase()) ||
                            s.model.toLowerCase().includes(historySearch.toLowerCase()),
                        )
                        .map((s) => (
                          <div key={s.id} className="sm-pop-row">
                            <button
                              type="button"
                              onClick={async () => {
                                const rows = await safeInvoke<
                                  { id: string; role: string; content: string; attachmentsJson?: string | null; citationsJson?: string | null; createdAt: number }[]
                                >('load_ai_conversation', { id: s.id });
                                if (rows && rows.length > 0) {
                                  activeConvIdRef.current = s.id;
                                  setMessages(
                                    rows.map((r) => {
                                      let meta: { reasoning?: string; modelId?: string } = {};
                                      let cites: ChatMessage['citations'];
                                      try {
                                        if (r.attachmentsJson) meta = JSON.parse(r.attachmentsJson);
                                        if (r.citationsJson) cites = JSON.parse(r.citationsJson);
                                      } catch {
                                        // ignore malformed json
                                      }
                                      return {
                                        id: r.id,
                                        role: r.role === 'user' ? 'user' : 'assistant',
                                        text: r.content,
                                        reasoning: meta.reasoning,
                                        modelId: meta.modelId || s.model,
                                        citations: cites,
                                        timestamp: new Date(r.createdAt).toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' }),
                                      };
                                    }),
                                  );
                                }
                                setActivePopover('none');
                              }}
                              style={{ border: 0, background: 'none', color: 'inherit', padding: 0, minWidth: 0, flex: 1, textAlign: 'left', cursor: 'pointer' }}
                            >
                              <div style={{ fontSize: 11.6, fontWeight: 500, display: 'flex', alignItems: 'center', gap: 4 }}>
                                {s.pinned && <span style={{ color: 'var(--sm-accent-ink)', display: 'inline-flex' }}><SfIcon name="pin.fill" pt={9} /></span>}
                                <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{s.title}</span>
                              </div>
                              <div style={{ fontFamily: 'var(--font-mono)', fontSize: 10, color: 'var(--sm-text-tertiary)' }}>{s.model}</div>
                            </button>
                            <span style={{ display: 'inline-flex', gap: 3, color: 'var(--sm-text-secondary)', flexShrink: 0 }}>
                              <button
                                type="button"
                                className="sm-btn-24"
                                style={{ width: 20, height: 20, color: s.pinned ? 'var(--sm-accent-ink)' : undefined }}
                                data-sm-tip={t(lang, '置顶', 'Pin')} aria-label={t(lang, '置顶', 'Pin')}
                                onClick={() => {
                                  const nextPin = !s.pinned;
                                  setHistorySessions((prev) => prev.map((x) => (x.id === s.id ? { ...x, pinned: nextPin } : x)));
                                  void safeInvoke('set_ai_conversation_pinned', { id: s.id, isPinned: nextPin });
                                }}
                              >
                                <SfIcon name="pin.fill" pt={10.5} />
                              </button>
                              <button
                                type="button"
                                className="sm-btn-24"
                                style={{ width: 20, height: 20 }}
                                data-sm-tip={t(lang, '导出 Markdown', 'Export Markdown')} aria-label={t(lang, '导出 Markdown', 'Export Markdown')}
                                onClick={async () => {
                                  const rows = await safeInvoke<{ role: string; content: string }[]>('load_ai_conversation', { id: s.id });
                                  const md = (rows || messages.map((m) => ({ role: m.role, content: m.text })))
                                    .map((r) => `## ${r.role === 'user' ? 'User' : 'Assistant'}\n\n${r.content}`)
                                    .join('\n\n---\n\n');
                                  const saved = await safeInvoke<string | null>('export_payload', {
                                    category: 'ocrText', format: 'md', mode: 'save_as', sourcePath: null, textContent: md, pngBase64: null, suggestedName: `${s.title}.md`,
                                  });
                                  if (saved) {
                                    emitExportToast(t(lang, '已导出会话', 'Exported conversation'), saved, lang, (p) => {
                                      void safeInvoke('reveal_in_explorer', { path: p });
                                    });
                                  }
                                }}
                              >
                                <SfIcon name="arrow.down.doc" pt={10.5} />
                              </button>
                              <button
                                type="button"
                                className="sm-btn-24"
                                style={{ width: 20, height: 20 }}
                                data-sm-tip={t(lang, '删除', 'Delete')} aria-label={t(lang, '删除', 'Delete')}
                                onClick={() => {
                                  setHistorySessions((prev) => prev.filter((x) => x.id !== s.id));
                                  void safeInvoke('delete_ai_conversation', { id: s.id });
                                }}
                              >
                                <SfIcon name="trash" pt={10.5} />
                              </button>
                            </span>
                          </div>
                        ))}
                    </CompactPopover>
                  </span>

                  <button
                    type="button"
                    className="sm-btn-24"
                    disabled={!latestAssistantMsg}
                    style={{ opacity: latestAssistantMsg ? 1 : 0.4 }}
                    data-sm-tip={t(lang, '复制最新回复', 'Copy Latest')} aria-label={t(lang, '复制最新回复', 'Copy Latest')}
                    onClick={() => {
                      if (latestAssistantMsg) {
                        void safeInvoke('write_text_to_clipboard', { text: latestAssistantMsg.text });
                        navigator.clipboard?.writeText(latestAssistantMsg.text).catch(() => {});
                        emitToast(t(lang, '已复制最新回复', 'Copied latest reply'));
                      }
                    }}
                  >
                    <CustomIcon name="copy_squares" size={13} />
                  </button>
                  <button
                    type="button"
                    className="sm-btn-24"
                    disabled={messages.length === 0 || isStreaming}
                    style={{ opacity: messages.length === 0 || isStreaming ? 0.4 : 1 }}
                    data-sm-tip={t(lang, '重新生成', 'Regenerate')} aria-label={t(lang, '重新生成', 'Regenerate')}
                    onClick={() => {
                      const lastUser = [...messages].reverse().find((m) => m.role === 'user');
                      if (lastUser) {
                        const uIdx = messages.findIndex((x) => x.id === lastUser.id);
                        void handleSend(lastUser.text, { baseMessages: messages.slice(0, uIdx) });
                      }
                    }}
                  >
                    <SfIcon name="arrow.clockwise" pt={12.5} />
                  </button>
                  <button
                    type="button"
                    className="sm-btn-24"
                    disabled={messages.length === 0 && !pendingApproval}
                    style={{ opacity: messages.length === 0 && !pendingApproval ? 0.4 : 1 }}
                    data-sm-tip={t(lang, '清空对话', 'Clear')} aria-label={t(lang, '清空对话', 'Clear')}
                    onClick={() => {
                      if (isStreaming) {
                        void safeInvoke('cancel_ai_stream', { streamId: 'split' });
                        setIsStreaming(false);
                      }
                      activeConvIdRef.current = `conv-${Date.now()}`;
                      setMessages([]);
                      setPendingApproval(null);
                    }}
                  >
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
                    <div className="sm-ai-stream-inner" style={{ display: 'flex', flexDirection: 'column', gap: 12, paddingTop: 10 }}>
                      <div style={{ textAlign: 'center', display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 5 }}>
                        <span style={{ width: 34, height: 34, borderRadius: 10, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}>
                          <SfIcon name="sparkles" pt={16} />
                        </span>
                        <strong style={{ fontSize: 14 }}>{t(lang, '所捕获即所问答', 'Ask What You Capture')}</strong>
                        <span style={{ fontSize: 11.4, color: 'var(--sm-text-secondary)' }}>
                          {t(lang, '直接基于左侧 OCR 原文与截图开展多模态问答、联网检索与 MCP 工具调用', 'Multi-modal Q&A grounded in your OCR capture, web search & MCP tools')}
                        </span>
                      </div>
                      <div className="sm-quick-prompts-grid" style={{ display: 'grid', gridTemplateColumns: 'repeat(2, minmax(0, 1fr))', gap: 8 }}>
                        {customPrompts.slice(0, 4).map((c) => (
                          <button
                            key={c.id}
                            type="button"
                            onClick={() => { setComposer(c.body); focusComposer(); }}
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
                          {/* OUTSIDE 4-icon User Action Bar (25×25) + Frosted More Popover */}
                          <div style={{ display: 'flex', gap: 2 }}>
                            <button type="button" className="sm-btn-25" data-sm-tip={t(lang, '复制', 'Copy')} aria-label={t(lang, '复制', 'Copy')} onClick={() => { void safeInvoke('write_text_to_clipboard', { text: m.text }); navigator.clipboard?.writeText(m.text).catch(() => {}); emitToast(t(lang, '已复制', 'Copied')); }}><CustomIcon name="copy_squares" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" data-sm-tip={t(lang, '引用', 'Quote')} aria-label={t(lang, '引用', 'Quote')} onClick={() => { setComposer(`> ${m.text}\n`); focusComposer(); }}><CustomIcon name="quote_marks" size={13.5} /></button>
                            <button
                              type="button"
                              className="sm-btn-25"
                              data-sm-tip={t(lang, '编辑重发', 'Edit')}
                              aria-label={t(lang, '编辑重发', 'Edit')}
                              onClick={() => {
                                const idx = messages.findIndex((x) => x.id === m.id);
                                if (idx >= 0) setMessages(messages.slice(0, idx));
                                setComposer(m.text);
                                composerRef.current?.focus();
                              }}
                            >
                              <CustomIcon name="edit_pencil" size={13.5} />
                            </button>
                            <span style={{ position: 'relative', display: 'inline-flex' }}>
                              <button type="button" className="sm-btn-25" data-sm-tip={t(lang, '更多', 'More')} aria-label={t(lang, '更多', 'More')} onClick={() => setMoreMsgId(moreMsgId === m.id ? null : m.id)}><CustomIcon name="more_dots" size={13.5} /></button>
                              <CompactPopover open={moreMsgId === m.id} onClose={() => setMoreMsgId(null)} width={168} placement="top" align="right" style={{ padding: 5 }}>
                                <button
                                  type="button"
                                  className="sm-pop-row"
                                  onClick={() => {
                                    const uIdx = messages.findIndex((x) => x.id === m.id);
                                    setMoreMsgId(null);
                                    void handleSend(m.text, { baseMessages: uIdx >= 0 ? messages.slice(0, uIdx) : messages });
                                  }}
                                >
                                  <span>{t(lang, '重新发送', 'Resend')}</span>
                                  <SfIcon name="arrow.clockwise" pt={10.5} />
                                </button>
                                <div className="sm-menu-sep" />
                                <button type="button" className="sm-pop-row is-danger" onClick={() => { setMessages((prev) => prev.filter((x) => x.id !== m.id)); setMoreMsgId(null); }}>
                                  <span>{t(lang, '删除消息', 'Delete Message')}</span>
                                  <SfIcon name="trash" pt={10.5} />
                                </button>
                              </CompactPopover>
                            </span>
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
                                  <span className="tabular">
                                    {m.reasoningSecs
                                      ? t(lang, `已思考 ${m.reasoningSecs.toFixed(1)}s（${m.reasoning.length} 字）`, `Thought for ${m.reasoningSecs.toFixed(1)}s`)
                                      : t(lang, `思考过程（${m.reasoning.length} 字）`, `Reasoning (${m.reasoning.length} chars)`)}
                                  </span>
                                </button>
                                {expandedReasoningId === m.id && (
                                  <div style={{ fontSize: 11.2, color: 'var(--sm-text-secondary)', padding: '6px 9px 2px' }}>{m.reasoning}</div>
                                )}
                              </div>
                            )}
                            {m.toolTraces && m.toolTraces.length > 0 && (
                              <div style={{ display: 'flex', flexDirection: 'column', gap: 5 }}>
                                {m.toolTraces.map((tr, trIdx) => {
                                  const trKey = `${m.id}-${trIdx}`;
                                  return (
                                    <div key={trKey} style={{ borderRadius: 7.5, background: 'var(--sm-code-bg)', border: '1px solid var(--sm-border-subtle)', overflow: 'hidden' }}>
                                      <button
                                        type="button"
                                        onClick={() => setExpandedToolId(expandedToolId === trKey ? null : trKey)}
                                        style={{ width: '100%', padding: '5px 8px', border: 0, background: 'none', color: 'inherit', fontSize: 11, display: 'flex', alignItems: 'center', justifyContent: 'space-between', cursor: 'pointer' }}
                                      >
                                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}>
                                          <SfIcon name={expandedToolId === trKey ? 'chevron.down' : 'chevron.right'} pt={9} />
                                          <strong style={{ color: tr.status === 'denied' ? 'var(--sm-status-danger)' : 'var(--sm-status-success)' }}>
                                            {tr.status === 'denied' ? '✕' : '✓'}
                                          </strong>
                                          <span style={{ fontFamily: 'var(--font-mono)' }}>{tr.name}</span>
                                        </span>
                                        <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                                          {typeof tr.latencyMs === 'number' && <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 10, color: 'var(--sm-text-tertiary)' }}>{tr.latencyMs}ms</span>}
                                          <span className={`sm-badge ${tr.status === 'denied' ? 'sm-badge-err' : 'sm-badge-ok'}`}>
                                            {tr.status === 'denied' ? t(lang, '已拒绝', 'Denied') : t(lang, '已完成', 'Done')}
                                          </span>
                                        </span>
                                      </button>
                                      {expandedToolId === trKey && tr.output && (
                                        <div style={{ padding: '6px 8px', borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 5 }}>
                                          <pre style={{ margin: 0, fontFamily: 'var(--font-mono)', fontSize: 10.4, color: 'var(--sm-text-secondary)', overflowX: 'auto' }}>{tr.output}</pre>
                                          <button
                                            type="button"
                                            onClick={() => {
                                              void safeInvoke('write_text_to_clipboard', { text: tr.output || '' });
                                              navigator.clipboard?.writeText(tr.output || '').catch(() => {});
                                              emitToast(t(lang, '已复制工具输出', 'Copied tool output'));
                                            }}
                                            style={{ alignSelf: 'flex-end', border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 10.5, fontWeight: 500, cursor: 'pointer', padding: 0 }}
                                          >
                                            {t(lang, '复制结果', 'Copy Output')}
                                          </button>
                                        </div>
                                      )}
                                    </div>
                                  );
                                })}
                              </div>
                            )}
                            {m.isError ? (
                              <div style={{ display: 'flex', flexDirection: 'column', gap: 7, padding: '8px 10px', borderRadius: 8, background: 'color-mix(in srgb,var(--sm-status-danger) 10%,transparent)', border: '1px solid color-mix(in srgb,var(--sm-status-danger) 30%,transparent)' }}>
                                <div style={{ fontSize: 12.2, color: 'var(--sm-status-danger)', whiteSpace: 'pre-wrap' }}>{m.text}</div>
                                <div style={{ display: 'flex', gap: 8 }}>
                                  <button type="button" className="sm-secondary-btn" style={{ height: 24, fontSize: 11 }} onClick={() => openInlineOrStandaloneSettings('models')}>
                                    {t(lang, '打开大模型设置', 'Open Model Settings')}
                                  </button>
                                </div>
                              </div>
                            ) : (
                              <div style={{ fontSize: 13.2, lineHeight: 1.54, color: 'var(--sm-read-text)' }}>
                                {renderSimpleMarkdown(m.text, lang)}
                              </div>
                            )}
                            {m.citations && m.citations.length > 0 && (
                              <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, paddingTop: 4, borderTop: '1px solid var(--sm-border-subtle)' }}>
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
                                    style={{ textDecoration: 'none', display: 'inline-flex', alignItems: 'center', gap: 3 }}
                                  >
                                    [{c.idx}] {c.title} ↗
                                  </a>
                                ))}
                              </div>
                            )}
                          </div>

                          {/* OUTSIDE 7-icon Assistant Action Bar (25×25, Portal Usage HUD & More Popover) */}
                          <div style={{ display: 'flex', alignItems: 'center', gap: 2 }} data-testid="assistant-outside-bar">
                            <button
                              type="button"
                              className="sm-btn-25"
                              data-sm-tip={t(lang, '复制纯文本', 'Copy Plain Text')}
                              aria-label={t(lang, '复制', 'Copy')}
                              onClick={() => {
                                const plain = stripMarkdownToPlain(m.text);
                                void safeInvoke('write_text_to_clipboard', { text: plain });
                                navigator.clipboard?.writeText(plain).catch(() => {});
                                emitToast(t(lang, '已复制纯文本回复', 'Copied plain text reply'));
                              }}
                            >
                              <CustomIcon name="copy_squares" size={13.5} />
                            </button>
                            <button
                              type="button"
                              className="sm-btn-25"
                              data-sm-tip="Copy Markdown"
                              aria-label="Copy Markdown"
                              onClick={() => {
                                void safeInvoke('write_text_to_clipboard', { text: m.text });
                                navigator.clipboard?.writeText(m.text).catch(() => {});
                                emitToast(t(lang, '已复制 Markdown', 'Copied Markdown'));
                              }}
                            >
                              <CustomIcon name="copy_markdown" size={13.5} />
                            </button>
                            <button
                              type="button"
                              className="sm-btn-25"
                              data-sm-tip={t(lang, '重新生成', 'Regenerate')}
                              aria-label={t(lang, '重新生成', 'Regenerate')}
                              onClick={() => {
                                const idx = messages.findIndex((x) => x.id === m.id);
                                const prevUser = idx > 0 ? [...messages.slice(0, idx)].reverse().find((x) => x.role === 'user') : undefined;
                                if (prevUser) {
                                  const uIdx = messages.findIndex((x) => x.id === prevUser.id);
                                  void handleSend(prevUser.text, { baseMessages: messages.slice(0, uIdx) });
                                }
                              }}
                            >
                              <CustomIcon name="retry_arc" size={13.5} />
                            </button>
                            <button type="button" className="sm-btn-25" data-sm-tip={t(lang, '引用', 'Quote')} aria-label={t(lang, '引用', 'Quote')} onClick={() => { setComposer(`> ${m.text.slice(0, 80)}\n`); focusComposer(); }}><CustomIcon name="quote_marks" size={13.5} /></button>
                            <button type="button" className="sm-btn-25" data-sm-tip={t(lang, '朗读', 'Speak')} aria-label={t(lang, '朗读', 'Speak')} onClick={() => speakToggle(m.text)}><CustomIcon name="speaker_wave" size={13.5} /></button>
                            <span style={{ position: 'relative', display: 'inline-flex' }}>
                              <button type="button" className="sm-btn-25" data-sm-tip={t(lang, '用量统计', 'Usage Metrics')} aria-label={t(lang, '用量统计', 'Usage Metrics')} onClick={() => setUsageMsgId(usageMsgId === m.id ? null : m.id)}><CustomIcon name="pulse_waveform" size={14} /></button>
                              <CompactPopover
                                open={usageMsgId === m.id}
                                onClose={() => setUsageMsgId(null)}
                                width={214}
                                placement="top"
                                align="left"
                                darkOverride
                                style={{ padding: '8px 11px', fontSize: 11, display: 'flex', flexDirection: 'column', gap: 4 }}
                              >
                                <div data-testid="compact-usage-hud" style={{ display: 'flex', flexDirection: 'column', gap: 4 }}>
                                  <div className="tabular" style={{ display: 'flex', justifyContent: 'space-between', gap: 12, color: '#a1a1aa' }}>
                                    <span>{t(lang, '模型', 'Model')}</span>
                                    <span style={{ color: '#fff', fontFamily: 'var(--font-mono)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{m.modelId || selectedModel}</span>
                                  </div>
                                  <div className="tabular" style={{ display: 'flex', justifyContent: 'space-between', gap: 12, color: '#a1a1aa' }}>
                                    <span>{t(lang, '输入/输出', 'In / Out')}</span>
                                    <span style={{ color: '#fff', fontFamily: 'var(--font-mono)' }}>
                                      {typeof m.tokensIn === 'number' || typeof m.tokensOut === 'number'
                                        ? `${m.tokensIn ?? 0} / ${m.tokensOut ?? 0}`
                                        : '—'}
                                    </span>
                                  </div>
                                  <div className="tabular" style={{ display: 'flex', justifyContent: 'space-between', gap: 12, color: '#a1a1aa' }}>
                                    <span>{t(lang, '缓存', 'Cache')}</span>
                                    <span style={{ color: '#fff', fontFamily: 'var(--font-mono)' }}>
                                      {typeof m.cachedTokens === 'number'
                                        ? t(
                                            lang,
                                            `${m.cachedTokens} 命中 · ${Math.max(0, (m.tokensIn ?? 0) - m.cachedTokens)} 未中`,
                                            `${m.cachedTokens} hit · ${Math.max(0, (m.tokensIn ?? 0) - m.cachedTokens)} miss`,
                                          )
                                        : '—'}
                                    </span>
                                  </div>
                                  <div style={{ height: 1, background: 'rgba(255,255,255,0.13)', margin: '2px 0' }} />
                                  <div className="tabular" style={{ display: 'flex', justifyContent: 'space-between', gap: 12, color: '#a1a1aa' }}>
                                    <span>{t(lang, '耗时/速率', 'Time / Speed')}</span>
                                    <span style={{ color: '#fff', fontFamily: 'var(--font-mono)' }}>
                                      {typeof m.elapsedSecs === 'number'
                                        ? `${m.elapsedSecs.toFixed(1)}s · ${(m.tps ?? 0).toFixed(1)} t/s`
                                        : '—'}
                                    </span>
                                  </div>
                                </div>
                              </CompactPopover>
                            </span>
                            <span style={{ position: 'relative', display: 'inline-flex' }}>
                              <button type="button" className="sm-btn-25" data-sm-tip={t(lang, '更多', 'More')} aria-label={t(lang, '更多', 'More')} onClick={() => setMoreMsgId(moreMsgId === m.id ? null : m.id)}><CustomIcon name="more_dots" size={13.5} /></button>
                              <CompactPopover open={moreMsgId === m.id} onClose={() => setMoreMsgId(null)} width={178} placement="top" align="left" style={{ padding: 5 }}>
                                <button
                                  type="button"
                                  className="sm-pop-row"
                                  onClick={() => {
                                    setReaskTargetMsgId(m.id);
                                    setActivePopover('model');
                                    setMoreMsgId(null);
                                  }}
                                >
                                  <span>{t(lang, '切换模型重答…', 'Switch Model…')}</span>
                                  <span style={{ width: 14, display: 'inline-flex', justifyContent: 'center', flexShrink: 0 }}><SfIcon name="cpu" pt={10.5} /></span>
                                </button>
                                <button
                                  type="button"
                                  className="sm-pop-row"
                                  onClick={async () => {
                                    setMoreMsgId(null);
                                    const saved = await safeInvoke<string | null>('export_payload', {
                                      category: 'ocrText', format: 'md', mode: 'save_as', sourcePath: null, textContent: m.text, pngBase64: null, suggestedName: null,
                                    });
                                    if (saved) {
                                      emitExportToast(t(lang, '已导出回复', 'Exported reply'), saved, lang, (p) => {
                                        void safeInvoke('reveal_in_explorer', { path: p });
                                      });
                                    }
                                  }}
                                >
                                  <span>{t(lang, '导出 Markdown', 'Export Markdown')}</span>
                                  <span style={{ width: 14, display: 'inline-flex', justifyContent: 'center', flexShrink: 0 }}><SfIcon name="arrow.down.doc" pt={10.5} /></span>
                                </button>
                                <div className="sm-menu-sep" />
                                <button
                                  type="button"
                                  className="sm-pop-row is-danger"
                                  onClick={() => {
                                    const next = messages.filter((x) => x.id !== m.id);
                                    setMessages(next);
                                    persistConversationToSqlite(next);
                                    setMoreMsgId(null);
                                  }}
                                >
                                  <span>{t(lang, '删除此条回复', 'Delete Reply')}</span>
                                  <span style={{ width: 14, display: 'inline-flex', justifyContent: 'center', flexShrink: 0 }}><SfIcon name="trash" pt={10.5} /></span>
                                </button>
                              </CompactPopover>
                            </span>
                            <span className="tabular" style={{ fontSize: 10.8, color: 'var(--sm-text-tertiary)', marginLeft: 5 }}>{m.timestamp}</span>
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
                          onClick={async () => {
                            const id = pendingApproval.id;
                            setPendingApproval(null);
                            await safeInvoke('respond_mcp_approval', { approvalId: id, decision: 'reject' });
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
                          onClick={async () => {
                            const id = pendingApproval.id;
                            setPendingApproval(null);
                            await safeInvoke('respond_mcp_approval', { approvalId: id, decision: 'allow_session' });
                            emitToast(t(lang, '已本会话放行该工具', 'Allowed tool for session'));
                          }}
                        >
                          {t(lang, '本会话允许该工具', 'Allow in Session')}
                        </button>
                        <button
                          type="button"
                          className="sm-primary-btn"
                          style={{ height: 25, borderRadius: 6, fontSize: 11.2 }}
                          onClick={async () => {
                            const id = pendingApproval.id;
                            setPendingApproval(null);
                            await safeInvoke('respond_mcp_approval', { approvalId: id, decision: 'allow_once' });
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

                {/* Slash Command Popover (Blueprint-1 316px with live /prefix filtering & keyboard nav) */}
                {showSlash && (() => {
                  const slashQuery = composer.startsWith('/') ? composer.slice(1).toLowerCase() : '';
                  const filteredSlash = customPrompts.filter(
                    (c) =>
                      !slashQuery ||
                      c.cmd.toLowerCase().includes(slashQuery) ||
                      c.labelZh.toLowerCase().includes(slashQuery) ||
                      c.labelEn.toLowerCase().includes(slashQuery),
                  );
                  if (filteredSlash.length === 0) return null;
                  const safeIdx = Math.min(slashHighlightIdx, filteredSlash.length - 1);
                  return (
                    <div data-testid="slash-command-popover" className="sm-popover" style={{ padding: 6, width: 316 }}>
                      <div style={{ fontSize: 10.4, color: 'var(--sm-text-tertiary)', padding: '2px 6px 5px' }}>
                        {t(lang, '斜杠快捷指令（↑↓ 选择，↵ 填充，Esc 关闭）', 'Slash Commands (↑↓ select, ↵ fill, Esc close)')}
                      </div>
                      {filteredSlash.map((c, cIdx) => (
                        <button
                          key={c.id}
                          type="button"
                          className={`sm-pop-row ${cIdx === safeIdx ? 'is-active' : ''}`}
                          style={{ gap: 6 }}
                          onMouseEnter={() => setSlashHighlightIdx(cIdx)}
                          onClick={() => {
                            setComposer(c.body);
                            setShowSlash(false);
                            composerRef.current?.focus();
                          }}
                        >
                          <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5, whiteSpace: 'nowrap', flexShrink: 0 }}>
                            <span style={{ color: cIdx === safeIdx ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)', display: 'inline-flex' }}>
                              <SfIcon name={c.sfIcon} pt={11.2} />
                            </span>
                            <code style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-accent-ink)' }}>{c.cmd}</code>
                            <span style={{ fontSize: 11.6, fontWeight: 500 }}>{t(lang, c.labelZh, c.labelEn)}</span>
                          </span>
                          <span style={{ fontSize: 10.4, color: 'var(--sm-text-secondary)', overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                            {c.body.slice(0, 18)}…
                          </span>
                        </button>
                      ))}
                    </div>
                  );
                })()}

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
                          onClick={async () => {
                            const next = queuedPrompts[0];
                            setQueuedPrompts((q) => q.slice(1));
                            await safeInvoke('cancel_ai_stream', { streamId: 'split' });
                            setIsStreaming(false);
                            void handleSend(next);
                          }}
                          style={{ height: 21, padding: '0 7px', borderRadius: 5, border: 0, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 10.5, fontWeight: 600, cursor: 'pointer' }}
                        >
                          {t(lang, '引导', 'Steer')}
                        </button>
                        <button
                          type="button"
                          className="sm-btn-24"
                          style={{ width: 22, height: 22 }}
                          data-sm-tip={t(lang, '编辑', 'Edit')} aria-label={t(lang, '编辑', 'Edit')}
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
                          data-sm-tip={t(lang, '删除', 'Delete')} aria-label={t(lang, '删除', 'Delete')}
                          onClick={() => setQueuedPrompts((q) => q.slice(1))}
                        >
                          <SfIcon name="trash" pt={10.5} />
                        </button>
                      </span>
                    </div>
                  )}
                  <div
                    className="sm-card"
                    style={{ display: 'flex', flexDirection: 'column', gap: 6 }}
                    onDragOver={(e) => {
                      e.preventDefault();
                      e.dataTransfer.dropEffect = 'copy';
                    }}
                    onDrop={async (e) => {
                      e.preventDefault();
                      const files = Array.from(e.dataTransfer.files || []);
                      for (const f of files) {
                        if (f.type.startsWith('image/')) {
                          const reader = new FileReader();
                          reader.onload = async () => {
                            const dataUrl = String(reader.result || '');
                            const saved = await safeInvoke<string>('save_base64_png_temp', { pngBase64: dataUrl });
                            setAttachedChips((prev) => [
                              ...prev,
                              { id: `drop-${Date.now()}-${f.name}`, kind: 'image', label: f.name, path: saved || undefined },
                            ]);
                          };
                          reader.readAsDataURL(f);
                        } else if (TEXT_CODE_EXT_RE.test(f.name) && f.size <= 512 * 1024) {
                          const txt = await f.text().catch(() => '');
                          if (txt) {
                            setAttachedChips((prev) => [
                              ...prev,
                              { id: `drop-${Date.now()}-${f.name}`, kind: 'file', label: f.name, textContent: txt.slice(0, 16000) },
                            ]);
                          }
                        } else {
                          emitToast(t(lang, `不支持或超过 512KB 的文件：${f.name}`, `Unsupported or >512KB file: ${f.name}`));
                        }
                      }
                    }}
                  >
                    {attachedChips.length > 0 && (
                      <div style={{ display: 'flex', flexWrap: 'wrap', gap: 5, padding: '8px 10px 0' }}>
                        {attachedChips.map((chip) => (
                          <span
                            key={chip.id}
                            onClick={() => {
                              if (chip.kind === 'image' && chip.path && isTauriRuntime()) {
                                setChipLightboxSrc(convertFileSrc(chip.path));
                              }
                            }}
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
                              cursor: chip.kind === 'image' && chip.path ? 'zoom-in' : 'default',
                            }}
                          >
                            <SfIcon name={chip.kind === 'image' ? 'photo' : 'doc.text'} pt={10.5} />
                            <span>{chip.label}</span>
                            <button
                              type="button"
                              onClick={(ev) => {
                                ev.stopPropagation();
                                setAttachedChips((prev) => prev.filter((c) => c.id !== chip.id));
                              }}
                              style={{ border: 0, background: 'none', color: 'var(--sm-text-tertiary)', cursor: 'pointer', padding: 0, display: 'inline-flex' }}
                            >
                              <SfIcon name="xmark" pt={9} />
                            </button>
                          </span>
                        ))}
                      </div>
                    )}
                    <textarea
                      ref={composerRef}
                      value={composer}
                      {...ime.compositionProps}
                      onPaste={async (e) => {
                        const items = Array.from(e.clipboardData?.items || []);
                        const imgItem = items.find((it) => it.type.startsWith('image/'));
                        if (imgItem) {
                          e.preventDefault();
                          const blob = imgItem.getAsFile();
                          if (blob) {
                            const reader = new FileReader();
                            reader.onload = async () => {
                              const saved = await safeInvoke<string>('save_base64_png_temp', { pngBase64: String(reader.result || '') });
                              setAttachedChips((prev) => [
                                ...prev,
                                { id: `paste-${Date.now()}`, kind: 'image', label: 'PastedImage.png', path: saved || undefined },
                              ]);
                            };
                            reader.readAsDataURL(blob);
                          } else {
                            const clipPath = await safeInvoke<string | null>('read_clipboard_image_temp');
                            if (clipPath) {
                              setAttachedChips((prev) => [
                                ...prev,
                                { id: `paste-${Date.now()}`, kind: 'image', label: 'ClipboardImage.png', path: clipPath },
                              ]);
                            }
                          }
                        }
                      }}
                      onChange={(e) => {
                        const v = e.target.value;
                        setComposer(v);
                        const slashOpen = v.startsWith('/') && !v.includes('\n') && !v.includes(' ');
                        setShowSlash(slashOpen);
                        setSlashHighlightIdx(0);
                      }}
                      onKeyDown={(e) => {
                        if (ime.isComposing(e)) return;
                        if (showSlash) {
                          const q = composer.slice(1).toLowerCase();
                          const list = customPrompts.filter(
                            (c) =>
                              !q ||
                              c.cmd.toLowerCase().includes(q) ||
                              c.labelZh.toLowerCase().includes(q) ||
                              c.labelEn.toLowerCase().includes(q),
                          );
                          if (list.length > 0) {
                            if (e.key === 'ArrowDown') {
                              e.preventDefault();
                              setSlashHighlightIdx((i) => (i + 1) % list.length);
                              return;
                            }
                            if (e.key === 'ArrowUp') {
                              e.preventDefault();
                              setSlashHighlightIdx((i) => (i - 1 + list.length) % list.length);
                              return;
                            }
                            if (e.key === 'Enter' && !e.shiftKey) {
                              e.preventDefault();
                              const pick = list[Math.min(slashHighlightIdx, list.length - 1)];
                              if (pick) setComposer(pick.body);
                              setShowSlash(false);
                              return;
                            }
                          }
                        }
                        if (e.key === 'Enter' && !e.shiftKey) {
                          e.preventDefault();
                          void handleSend();
                        }
                      }}
                      placeholder={t(lang, '继续提问或输入 / 唤起指令…（↵ 发送，Shift+↵ 换行）', 'Ask follow-up or type / for commands… (↵ Send, Shift+↵ Newline)')}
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
                          data-sm-tip={t(lang, '引用剪贴板上下文', 'Attach Clipboard Item')} aria-label={t(lang, '引用剪贴板上下文', 'Attach Clipboard Item')}
                          onClick={() => setActivePopover(activePopover === 'clipref' ? 'none' : 'clipref')}
                        >
                          <SfIcon name="clipboard" pt={13.5} />
                        </button>
                        <CompactPopover open={activePopover === 'clipref'} onClose={() => setActivePopover('none')} width={332} placement="top" align="right" style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                          <div style={{ display: 'flex', alignItems: 'center', gap: 6, fontSize: 11.6, fontWeight: 600, padding: '2px 4px 0' }}>
                            <SfIcon name="clipboard" pt={11.5} />
                            <span>{t(lang, '最近剪贴板记录（点击插入提问）', 'Recent Clipboard (Click to Attach)')}</span>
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
                              const act = clipRefFilter === id;
                              return (
                                <button
                                  key={id}
                                  type="button"
                                  onClick={() => setClipRefFilter(id)}
                                  style={{
                                    padding: '2px 7px',
                                    borderRadius: 5,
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
                          <div style={{ maxHeight: 200, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 3 }}>
                            {recentClipItems.length === 0 ? (
                              <div style={{ padding: '12px 6px', textAlign: 'center', fontSize: 11, color: 'var(--sm-text-tertiary)' }}>
                                {t(lang, '暂无匹配剪贴板记录', 'No clipboard items yet')}
                              </div>
                            ) : (
                              recentClipItems.slice(0, 6).map((ci) => {
                                const isImg = ci.contentType === 'image' && ci.mediaPath;
                                const thUrl = isImg && isTauriRuntime() ? convertFileSrc(ci.thumbPath || ci.mediaPath!) : null;
                                return (
                                  <button
                                    key={ci.id}
                                    type="button"
                                    className="sm-pop-row"
                                    style={{ gap: 8 }}
                                    onClick={() => {
                                      if (isImg) {
                                        setAttachedChips((prev) => [
                                          ...prev,
                                          { id: `clip-${ci.id}`, kind: 'image', label: `${ci.sourceAppName || 'Image'}.png`, path: ci.mediaPath! },
                                        ]);
                                      } else {
                                        const txt = ci.textContent || ci.ocrText || '';
                                        if (txt) setComposer((p) => (p ? `${p}\n${txt}` : txt));
                                      }
                                      setActivePopover('none');
                                    }}
                                  >
                                    <div style={{ width: 44, height: 30, borderRadius: 5, background: 'var(--sm-code-bg)', border: '0.7px solid var(--sm-border-card)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontFamily: 'var(--font-mono)', fontSize: 8.5, flexShrink: 0, overflow: 'hidden' }}>
                                      {thUrl ? <img src={thUrl} alt="clip" style={{ width: '100%', height: '100%', objectFit: 'cover' }} /> : ci.contentType.toUpperCase()}
                                    </div>
                                    <div style={{ minWidth: 0, flex: 1 }}>
                                      <div style={{ fontSize: 10.4, color: 'var(--sm-text-secondary)', display: 'flex', alignItems: 'center', gap: 4 }}>
                                        <span>{ci.sourceAppName}</span>
                                        {ci.ocrText && <span style={{ padding: '1px 4px', borderRadius: 3.5, background: 'var(--sm-accent-soft)', color: 'var(--sm-accent-ink)', fontSize: 9, fontWeight: 600 }}>OCR</span>}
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
                            onClick={() => { setActivePopover('none'); safeInvoke('toggle_clipboard_panel'); }}
                            style={{ width: '100%', border: 0, background: 'none', color: 'var(--sm-accent-ink)', fontSize: 11, fontWeight: 500, display: 'flex', alignItems: 'center', justifyContent: 'space-between', cursor: 'pointer', padding: '2px 6px' }}
                          >
                            <span>{t(lang, '打开完整超级剪贴板 (Ctrl+Shift+V)', 'Open Super Clipboard (Ctrl+Shift+V)')}</span>
                            <SfIcon name="arrow.up.right" pt={10} />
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
                        data-sm-tip={t(lang, '语音输入 (Ctrl+Shift+M)', 'Voice Input (Ctrl+Shift+M)')} aria-label={t(lang, '语音输入 (Ctrl+Shift+M)', 'Voice Input (Ctrl+Shift+M)')}
                        onClick={handleToggleVoice}
                      >
                        {recordingVoice ? (
                          <span data-testid="voice-waveform-bars" style={{ display: 'inline-flex', alignItems: 'center', gap: 2, height: 14 }}>
                            <i style={{ width: 2.2, height: Math.max(4, Math.min(13, Math.round(5 + voiceRms * 16))), borderRadius: 2, background: 'currentColor', transition: 'height 80ms linear' }} />
                            <i style={{ width: 2.2, height: Math.max(6, Math.min(14, Math.round(7 + voiceRms * 22))), borderRadius: 2, background: 'currentColor', transition: 'height 80ms linear' }} />
                            <i style={{ width: 2.2, height: Math.max(4, Math.min(13, Math.round(5 + voiceRms * 18))), borderRadius: 2, background: 'currentColor', transition: 'height 80ms linear' }} />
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
                            void safeInvoke('cancel_ai_stream', { streamId: 'split' });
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
        open={(lightboxOpen && Boolean(imgUrl)) || Boolean(chipLightboxSrc)}
        src={chipLightboxSrc || imgUrl}
        title={t(lang, '原始截图对照', 'Original Capture Preview')}
        lang={lang}
        theme={theme}
        logo={logo}
        onCopy={async () => {
          const path = capturedImagePath;
          if (path) {
            await safeInvoke('write_image_to_clipboard', {
              path,
              alsoIngestHistory: false,
              sourceName: 'ScreenMind OCR',
            });
            emitToast(t(lang, '已复制原图至剪贴板', 'Copied original image to clipboard'));
          }
        }}
        onClose={() => {
          setLightboxOpen(false);
          setChipLightboxSrc(null);
        }}
      />
    </div>
  );
};
