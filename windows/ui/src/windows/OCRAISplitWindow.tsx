import React, { useEffect, useState } from 'react';
import { Columns2, Copy, Globe, Mic, MicOff, Send, Sparkles } from 'lucide-react';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { SLASH_COMMANDS, t } from '../shared/i18n';
import { safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

export const OCRAISplitWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [rightMode, setRightMode] = useState<'chat' | 'translate'>('chat');
  const [leftCollapsed, setLeftCollapsed] = useState(false);
  const [ocrText, setOcrText] = useState(
    t(lang, '按 Ctrl+Shift+O 框选屏幕即可离线识别文字。', 'Press Ctrl+Shift+O to capture and recognize text offline.'),
  );
  const [composer, setComposer] = useState('');
  const [webSearchOn, setWebSearchOn] = useState(false);
  const [recordingVoice, setRecordingVoice] = useState(false);
  const [showSlash, setShowSlash] = useState(false);
  const [messages, setMessages] = useState<{ role: 'user' | 'assistant'; text: string }[]>([]);
  const [translateStyle, setTranslateStyle] = useState<'technical' | 'natural' | 'academic'>('technical');

  useEffect(() => {
    let unlistenSplit: (() => void) | undefined;
    safeListen<{ ocrText?: string; prompt?: string | null }>(
      'screenmind://open-split-with-context',
      (ctx) => {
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

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<{ textDelta?: string; done?: boolean }>('ai-stream-delta', (delta) => {
      if (!delta.textDelta) return;
      setMessages((prev) => {
        if (prev.length === 0 || prev[prev.length - 1].role !== 'assistant') {
          return [...prev, { role: 'assistant', text: delta.textDelta! }];
        }
        const next = [...prev];
        next[next.length - 1] = {
          role: 'assistant',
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

  const handleSend = async () => {
    const trimmed = composer.trim();
    if (!trimmed) return;
    const nextMsgs = [...messages, { role: 'user' as const, text: trimmed }];
    setMessages(nextMsgs);
    setComposer('');
    setShowSlash(false);

    const cfg = await safeInvoke<{
      defaultAiProviderId: string;
      customAiBaseUrl: string;
      defaultAiModelName: string;
    }>('get_settings');

    if (cfg && cfg.customAiBaseUrl && cfg.defaultAiModelName) {
      try {
        await safeInvoke('ai_stream_chat', {
          providerId: cfg.defaultAiProviderId,
          baseUrl: cfg.customAiBaseUrl,
          model: cfg.defaultAiModelName,
          messages: nextMsgs.map((m) => ({ role: m.role, content: m.text })),
          systemPrompt: ocrText ? `参考左侧 OCR 文本：\n${ocrText}` : null,
        });
        return;
      } catch (e) {
        setMessages((prev) => [...prev, { role: 'assistant', text: String(e) }]);
        return;
      }
    }

    setMessages((prev) => [
      ...prev,
      {
        role: 'assistant',
        text: t(
          lang,
          `已收到请求（联网搜索：${webSearchOn ? '已开启' : '关闭'}）。请先在「偏好设置 → 大模型」配置 API Key 或本地 Ollama 地址以开启真实流式推理。`,
          `Prompt queued (Web Search: ${webSearchOn ? 'On' : 'Off'}). Configure an API key or local Ollama endpoint in Settings → AI Models to stream live responses.`,
        ),
      },
    ]);
  };

  return (
    <div style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', background: 'var(--sm-bg-window)' }}>
      {/* Pixel-locked center segmented titlebar */}
      <div
        style={{
          height: 44,
          display: 'grid',
          gridTemplateColumns: '1fr auto 1fr',
          alignItems: 'center',
          padding: '0 12px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
        }}
      >
        <div style={{ fontSize: 12.8, fontWeight: 600 }}>
          {t(lang, '识别结果 · OCR 与 AI 工作台', 'OCR & AI Split Workbench')}
        </div>
        <div
          style={{
            display: 'inline-flex',
            padding: 3,
            borderRadius: 8.5,
            background: 'var(--sm-control-fill)',
            gap: 2,
          }}
        >
          {(['chat', 'translate'] as const).map((m) => (
            <button
              key={m}
              type="button"
              onClick={() => setRightMode(m)}
              style={{
                padding: '4px 12px',
                borderRadius: 6,
                border: 0,
                background: rightMode === m ? 'var(--sm-control-active)' : 'transparent',
                color: rightMode === m ? 'var(--sm-text-primary)' : 'var(--sm-text-secondary)',
                fontSize: 12,
                fontWeight: rightMode === m ? 600 : 500,
                cursor: 'pointer',
              }}
            >
              {m === 'chat' ? t(lang, 'AI 问答', 'AI Chat') : t(lang, '翻译对照', 'Translate')}
            </button>
          ))}
        </div>
        <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 6 }}>
          <SecondaryButton active={leftCollapsed} onClick={() => setLeftCollapsed(!leftCollapsed)}>
            <Columns2 size={13} />
          </SecondaryButton>
        </div>
      </div>

      {/* 1:1 Split Panes */}
      <div style={{ flex: 1, display: 'flex', minHeight: 0 }}>
        {!leftCollapsed && (
          <section
            style={{
              flex: 1,
              minWidth: 0,
              display: 'flex',
              flexDirection: 'column',
              borderRight: '1px solid var(--sm-border-subtle)',
              padding: 12,
              gap: 8,
            }}
          >
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <span style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)' }}>
                {t(lang, 'Windows.Media.Ocr · 离线', 'Windows.Media.Ocr · Offline')}
              </span>
              <div style={{ display: 'flex', gap: 6 }}>
                <SecondaryButton onClick={() => navigator.clipboard?.writeText(ocrText)}>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                    <Copy size={12} /> {t(lang, '复制', 'Copy')}
                  </span>
                </SecondaryButton>
                <PrimaryButton onClick={() => setRightMode('chat')}>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                    <Sparkles size={12} /> {t(lang, 'AI 增强', 'VLM Enhance')}
                  </span>
                </PrimaryButton>
              </div>
            </div>
            <textarea
              value={ocrText}
              onChange={(e) => setOcrText(e.target.value)}
              style={{
                flex: 1,
                resize: 'none',
                borderRadius: 10,
                border: '1px solid var(--sm-surface-read-border)',
                background: 'var(--sm-surface-read)',
                color: 'var(--sm-text-primary)',
                padding: 12,
                fontSize: 13,
                lineHeight: 1.6,
                fontFamily: 'var(--font-sans)',
                outline: 'none',
              }}
            />
          </section>
        )}

        <section
          style={{
            flex: 1,
            minWidth: 0,
            display: 'flex',
            flexDirection: 'column',
            padding: 12,
            gap: 8,
          }}
        >
          {rightMode === 'translate' ? (
            <>
              <div style={{ display: 'flex', gap: 6, flexWrap: 'wrap' }}>
                {(['technical', 'natural', 'academic'] as const).map((s) => (
                  <SecondaryButton key={s} active={translateStyle === s} onClick={() => setTranslateStyle(s)}>
                    {s === 'technical'
                      ? t(lang, '技术文档', 'Technical')
                      : s === 'natural'
                        ? t(lang, '自然流畅', 'Natural')
                        : t(lang, '学术严谨', 'Academic')}
                  </SecondaryButton>
                ))}
              </div>
              <div
                style={{
                  flex: 1,
                  borderRadius: 10,
                  border: '1px solid var(--sm-surface-read-border)',
                  background: 'var(--sm-surface-read)',
                  padding: 12,
                  fontSize: 13,
                  color: 'var(--sm-text-secondary)',
                }}
              >
                {t(lang, '译文将与左侧原文 1:1 并排流式呈现。', 'Translated output streams here side by side with the left OCR text.')}
              </div>
            </>
          ) : (
            <>
              <div style={{ flex: 1, overflowY: 'auto', display: 'flex', flexDirection: 'column', gap: 8 }}>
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
                          background: 'var(--sm-card-surface)',
                          color: 'var(--sm-text-primary)',
                          textAlign: 'left',
                          cursor: 'pointer',
                          fontSize: 12.2,
                        }}
                      >
                        <div style={{ fontWeight: 600 }}>{t(lang, c.labelZh, c.labelEn)}</div>
                        <div style={{ fontSize: 10.5, color: 'var(--sm-text-tertiary)', marginTop: 2 }}>{c.cmd}</div>
                      </button>
                    ))}
                  </div>
                ) : (
                  messages.map((m, i) => (
                    <div
                      key={i}
                      style={{
                        alignSelf: m.role === 'user' ? 'flex-end' : 'flex-start',
                        maxWidth: '88%',
                        padding: '8px 12px',
                        borderRadius: 10,
                        background: m.role === 'user' ? 'var(--sm-accent-soft)' : 'var(--sm-surface-read)',
                        border: '1px solid var(--sm-border-card)',
                        fontSize: 12.8,
                        lineHeight: 1.55,
                      }}
                    >
                      {m.text}
                    </div>
                  ))
                )}
              </div>

              {showSlash && (
                <div
                  style={{
                    borderRadius: 10,
                    border: '1px solid var(--sm-popover-border)',
                    background: 'var(--sm-popover-surface)',
                    padding: 6,
                    display: 'flex',
                    flexDirection: 'column',
                    gap: 3,
                  }}
                >
                  {SLASH_COMMANDS.map((c) => (
                    <button
                      key={c.cmd}
                      type="button"
                      onClick={() => {
                        setComposer(c.body);
                        setShowSlash(false);
                      }}
                      style={{
                        textAlign: 'left',
                        padding: '5px 8px',
                        borderRadius: 6,
                        border: 0,
                        background: 'transparent',
                        color: 'var(--sm-text-primary)',
                        cursor: 'pointer',
                        fontSize: 12,
                      }}
                    >
                      <strong>{c.cmd}</strong> · {t(lang, c.labelZh, c.labelEn)}
                    </button>
                  ))}
                </div>
              )}

              <div
                style={{
                  borderRadius: 10,
                  border: '1px solid var(--sm-border-card)',
                  background: 'var(--sm-surface-read)',
                  padding: 8,
                  display: 'flex',
                  flexDirection: 'column',
                  gap: 6,
                }}
              >
                <textarea
                  value={composer}
                  onChange={(e) => {
                    const v = e.target.value;
                    setComposer(v);
                    setShowSlash(v === '/');
                  }}
                  onKeyDown={(e) => {
                    if (e.key === 'Enter' && !e.shiftKey && !e.nativeEvent.isComposing) {
                      e.preventDefault();
                      handleSend();
                    }
                  }}
                  placeholder={t(lang, '继续提问或输入 / 唤起指令…', 'Ask a follow-up or type / for commands…')}
                  rows={2}
                  style={{
                    resize: 'none',
                    border: 0,
                    background: 'transparent',
                    color: 'var(--sm-text-primary)',
                    outline: 'none',
                    fontSize: 12.8,
                    fontFamily: 'var(--font-sans)',
                  }}
                />
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <div style={{ display: 'flex', gap: 6 }}>
                    <SecondaryButton active={webSearchOn} onClick={() => setWebSearchOn(!webSearchOn)}>
                      <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                        <Globe size={12} /> {t(lang, '联网', 'Web')}
                      </span>
                    </SecondaryButton>
                    <SecondaryButton active={recordingVoice} onClick={handleToggleVoice}>
                      <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                        {recordingVoice ? <MicOff size={12} /> : <Mic size={12} />} {recordingVoice ? t(lang, '停止', 'Stop') : t(lang, '语音', 'Voice')}
                      </span>
                    </SecondaryButton>
                  </div>
                  <PrimaryButton onClick={handleSend}>
                    <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                      <Send size={12} /> {t(lang, '发送', 'Send')}
                    </span>
                  </PrimaryButton>
                </div>
              </div>
            </>
          )}
        </section>
      </div>
    </div>
  );
};
