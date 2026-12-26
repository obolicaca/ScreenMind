import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import {
  ArrowUpRight,
  Camera,
  Eraser,
  Highlighter,
  Hash,
  Layers,
  PenTool,
  Pipette,
  Redo2,
  Scissors,
  Square,
  Type,
  Undo2,
  Sparkles,
} from 'lucide-react';
import { PrimaryButton, SecondaryButton } from '../shared/components';
import { t } from '../shared/i18n';
import { isTauriRuntime, safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';

type ToolId =
  | 'shape'
  | 'lineArrow'
  | 'pen'
  | 'highlighter'
  | 'gaussianBlur'
  | 'stepCounter'
  | 'text'
  | 'eraser';

interface CaptureResult {
  path: string;
  originX: number;
  originY: number;
  width: number;
  height: number;
  title?: string | null;
}

interface LoupeSample {
  x: number;
  y: number;
  hex: string;
  r: number;
  g: number;
  b: number;
  gridSize: number;
  pixels: string[];
}

interface AnnotationStroke {
  id: string;
  tool: ToolId;
  x: number;
  y: number;
  w: number;
  h: number;
  color: string;
  label?: string;
}

export const CaptureWorkbenchWindow: React.FC<{
  lang: AppLanguageId;
  onSendToOcr?: (imagePath: string) => void;
}> = ({ lang, onSendToOcr }) => {
  const [mode, setMode] = useState<'annotate' | 'long_split'>('annotate');
  const [tool, setTool] = useState<ToolId>('shape');
  const [color, setColor] = useState('#EA580C');
  const [capture, setCapture] = useState<CaptureResult | null>(null);
  const [loupe, setLoupe] = useState<LoupeSample | null>(null);
  const [splitPieces, setSplitPieces] = useState<number>(3);
  const [splitCuts, setSplitCuts] = useState<number[]>([333, 666]);
  const [items, setItems] = useState<AnnotationStroke[]>([]);
  const [redoStack, setRedoStack] = useState<AnnotationStroke[][]>([]);
  const [undoStack, setUndoStack] = useState<AnnotationStroke[][]>([]);
  const [statusMsg, setStatusMsg] = useState<string>('');

  const tools: { id: ToolId; zh: string; en: string; icon: React.ReactNode }[] = [
    { id: 'shape', zh: '形状', en: 'Shape', icon: <Square size={13} /> },
    { id: 'lineArrow', zh: '箭头', en: 'Arrow', icon: <ArrowUpRight size={13} /> },
    { id: 'pen', zh: '画笔', en: 'Pen', icon: <PenTool size={13} /> },
    { id: 'highlighter', zh: '荧光', en: 'Highlight', icon: <Highlighter size={13} /> },
    { id: 'gaussianBlur', zh: '马赛克', en: 'Blur', icon: <Layers size={13} /> },
    { id: 'stepCounter', zh: '序号', en: 'Step', icon: <Hash size={13} /> },
    { id: 'text', zh: '文字', en: 'Text', icon: <Type size={13} /> },
    { id: 'eraser', zh: '橡皮', en: 'Eraser', icon: <Eraser size={13} /> },
  ];

  const COLORS = ['#EA580C', '#0A84FF', '#16A34A', '#DC2626', '#F59E0B', '#1D1D1F'];

  const handleCaptureScreen = async () => {
    const res = await safeInvoke<CaptureResult>('capture_virtual_screen');
    if (res) {
      setCapture(res);
      setStatusMsg(`${res.width}×${res.height}`);
    } else {
      setStatusMsg(t(lang, '预览模式（非 Tauri 运行时）', 'Preview mode (outside Tauri runtime)'));
    }
  };

  const handleSampleColor = async () => {
    const sample = await safeInvoke<LoupeSample>('sample_eyedropper');
    if (sample) {
      setLoupe(sample);
      setColor(sample.hex);
      await safeInvoke('write_text_to_clipboard', { text: sample.hex });
      setStatusMsg(sample.hex);
    } else {
      setStatusMsg(t(lang, '取色需在 Windows 客户端运行', 'Eyedropper requires Windows runtime'));
    }
  };

  useEffect(() => {
    const total = capture?.height || 1000;
    safeInvoke<number[]>('compute_long_image_cuts', { totalPx: total, pieces: splitPieces }).then(
      (cuts) => {
        if (cuts) {
          setSplitCuts(cuts);
        } else {
          const n = Math.max(1, Math.min(32, splitPieces));
          setSplitCuts(Array.from({ length: n - 1 }, (_, i) => Math.floor((total * (i + 1)) / n)));
        }
      },
    );
  }, [splitPieces, capture?.height]);

  const addQuickAnnotation = (e: React.MouseEvent<HTMLDivElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const x = Math.round(e.clientX - rect.left);
    const y = Math.round(e.clientY - rect.top);
    setUndoStack((u) => [...u.slice(-59), items]);
    setRedoStack([]);
    if (tool === 'eraser') {
      setItems((prev) => prev.filter((it) => Math.hypot(it.x - x, it.y - y) > 40));
      return;
    }
    const stepNum = items.filter((it) => it.tool === 'stepCounter').length + 1;
    setItems((prev) => [
      ...prev,
      {
        id: `${Date.now()}-${prev.length}`,
        tool,
        x,
        y,
        w: tool === 'stepCounter' ? 24 : 90,
        h: tool === 'stepCounter' ? 24 : 44,
        color,
        label: tool === 'stepCounter' ? String(stepNum) : tool === 'text' ? 'Note' : undefined,
      },
    ]);
  };

  const handleUndo = () => {
    if (undoStack.length === 0) return;
    const prev = undoStack[undoStack.length - 1];
    setRedoStack((r) => [...r, items]);
    setUndoStack((u) => u.slice(0, -1));
    setItems(prev);
  };

  const handleRedo = () => {
    if (redoStack.length === 0) return;
    const next = redoStack[redoStack.length - 1];
    setUndoStack((u) => [...u, items]);
    setRedoStack((r) => r.slice(0, -1));
    setItems(next);
  };

  const imgUrl = capture?.path && isTauriRuntime() ? convertFileSrc(capture.path) : null;

  return (
    <div style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', background: 'var(--sm-bg-window)' }}>
      <div
        style={{
          height: 46,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 12px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
          gap: 8,
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
          <strong style={{ fontSize: 13 }}>{t(lang, '截图与长图工作台', 'Capture & Long Image Studio')}</strong>
          <SecondaryButton active={mode === 'annotate'} onClick={() => setMode('annotate')}>
            {t(lang, '8 工具标注', 'Annotate')}
          </SecondaryButton>
          <SecondaryButton active={mode === 'long_split'} onClick={() => setMode('long_split')}>
            <Scissors size={12} /> {t(lang, '长图切割', 'Split')}
          </SecondaryButton>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
          <SecondaryButton onClick={handleSampleColor}>
            <Pipette size={12} /> {loupe ? loupe.hex : t(lang, '取色', 'Pick')}
          </SecondaryButton>
          <PrimaryButton onClick={handleCaptureScreen}>
            <Camera size={12} /> {t(lang, '截取全屏', 'Capture')}
          </PrimaryButton>
          {capture && onSendToOcr && (
            <SecondaryButton onClick={() => onSendToOcr(capture.path)}>
              <Sparkles size={12} /> {t(lang, '送入 OCR/AI', 'OCR/AI')}
            </SecondaryButton>
          )}
        </div>
      </div>

      {mode === 'annotate' ? (
        <div style={{ flex: 1, display: 'flex', flexDirection: 'column', minHeight: 0, padding: 12, gap: 10 }}>
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', flexWrap: 'wrap', gap: 6 }}>
            <div style={{ display: 'flex', gap: 4, flexWrap: 'wrap' }}>
              {tools.map((item) => (
                <SecondaryButton key={item.id} active={tool === item.id} onClick={() => setTool(item.id)}>
                  {item.icon} {t(lang, item.zh, item.en)}
                </SecondaryButton>
              ))}
            </div>
            <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
              {COLORS.map((c) => (
                <button
                  key={c}
                  type="button"
                  aria-label={`Color ${c}`}
                  onClick={() => setColor(c)}
                  style={{
                    width: 18,
                    height: 18,
                    borderRadius: 999,
                    background: c,
                    border: color === c ? '2px solid var(--sm-text-primary)' : '1px solid var(--sm-border-strong)',
                    cursor: 'pointer',
                  }}
                />
              ))}
              <SecondaryButton onClick={handleUndo} disabled={undoStack.length === 0}>
                <Undo2 size={12} />
              </SecondaryButton>
              <SecondaryButton onClick={handleRedo} disabled={redoStack.length === 0}>
                <Redo2 size={12} />
              </SecondaryButton>
            </div>
          </div>

          <div
            onClick={addQuickAnnotation}
            style={{
              position: 'relative',
              flex: 1,
              minHeight: 200,
              borderRadius: 12,
              border: '1px dashed var(--sm-border-strong)',
              background: 'var(--sm-surface-read)',
              overflow: 'hidden',
              cursor: 'crosshair',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
            }}
          >
            {imgUrl ? (
              <img src={imgUrl} alt="captured" style={{ maxWidth: '100%', maxHeight: '100%', objectFit: 'contain' }} />
            ) : (
              <span style={{ fontSize: 12.5, color: 'var(--sm-text-tertiary)' }}>
                {statusMsg || t(lang, '点击「截取全屏」或在此画布点击添加标注', 'Click Capture or click canvas to place annotation')}
              </span>
            )}
            {items.map((it) => (
              <div
                key={it.id}
                style={{
                  position: 'absolute',
                  left: it.x - it.w / 2,
                  top: it.y - it.h / 2,
                  width: it.w,
                  height: it.h,
                  borderRadius: it.tool === 'stepCounter' ? 999 : 6,
                  border: it.tool === 'stepCounter' ? 'none' : `2px solid ${it.color}`,
                  background:
                    it.tool === 'stepCounter'
                      ? it.color
                      : it.tool === 'gaussianBlur'
                        ? 'rgba(128,128,128,0.45)'
                        : it.tool === 'highlighter'
                          ? `${it.color}44`
                          : 'transparent',
                  backdropFilter: it.tool === 'gaussianBlur' ? 'blur(8px)' : undefined,
                  color: '#FFFFFF',
                  fontSize: 11.5,
                  fontWeight: 700,
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  pointerEvents: 'none',
                }}
              >
                {it.label}
              </div>
            ))}
          </div>
        </div>
      ) : (
        <div style={{ flex: 1, padding: 14, display: 'flex', flexDirection: 'column', gap: 12 }}>
          <div style={{ display: 'flex', alignItems: 'center', gap: 10 }}>
            <span style={{ fontSize: 12.5 }}>{t(lang, '等分切片段数（1–32）', 'Equal split pieces (1–32)')}:</span>
            <input
              type="number"
              min={1}
              max={32}
              value={splitPieces}
              onChange={(e) => setSplitPieces(Math.max(1, Math.min(32, Number(e.target.value) || 1)))}
              style={{ width: 68, padding: '4px 8px', borderRadius: 6, border: '1px solid var(--sm-border-strong)', background: 'var(--sm-surface-read)', color: 'var(--sm-text-primary)' }}
            />
            <span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>
              {t(lang, `切割线 y = [${splitCuts.join(', ')}]`, `Cut lines y = [${splitCuts.join(', ')}]`)}
            </span>
          </div>
          <div style={{ flex: 1, borderRadius: 12, border: '1px solid var(--sm-border-card)', background: 'var(--sm-surface-read)', padding: 16, display: 'flex', flexDirection: 'column', justifyContent: 'space-around' }}>
            {splitCuts.map((y, idx) => (
              <div key={`${y}-${idx}`} style={{ borderTop: '1px dashed var(--sm-accent)', paddingTop: 4, fontSize: 11.5, color: 'var(--sm-accent-ink)' }}>
                #{idx + 1} — {y}px
              </div>
            ))}
          </div>
        </div>
      )}
    </div>
  );
};
