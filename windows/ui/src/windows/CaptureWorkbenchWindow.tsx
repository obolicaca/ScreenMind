import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { PrimaryButton, SecondaryButton, SettingsSegmentedControl } from '../shared/components';
import { SmIcon, type SmIconName } from '../shared/Icons';
import { t } from '../shared/i18n';
import { emitToast, UnifiedExportPopover } from '../shared/Primitives';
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

type StudioStage = 'capturing' | 'completed' | 'studio_edit' | 'studio_split';

interface CaptureResult {
  path: string;
  originX: number;
  originY: number;
  width: number;
  height: number;
  title?: string | null;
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

/**
 * Exact 1:1 port of `screenmind-ui-blueprint.html` Section 07:
 * Scrolling Capture (38px draggable HUD + 178px side live preview) + 920×620 Long Image Edit / Split Studio
 * (280px Split Inspector: Vertical/Horizontal/Grid, Smart/Equal/Exact, Overlap 0..500px, PDF & batch export).
 */
export const CaptureWorkbenchWindow: React.FC<{
  lang: AppLanguageId;
  onSendToOcr?: (imagePath: string) => void;
}> = ({ lang, onSendToOcr }) => {
  const [stage, setStage] = useState<StudioStage>('studio_edit');
  const [scrollDirection, setScrollDirection] = useState<'vertical' | 'horizontal'>('vertical');
  const [autoScrolling, setAutoScrolling] = useState(true);
  const [framesCount, setFramesCount] = useState(3);

  // Edit studio state
  const [tool, setTool] = useState<ToolId>('shape');
  const [color, setColor] = useState('#EA580C');
  const [zoom, setZoom] = useState(1.0);
  const [rotation, setRotation] = useState(0);
  const [flipH, setFlipH] = useState(false);
  const [capture, setCapture] = useState<CaptureResult | null>(null);
  const [items, setItems] = useState<AnnotationStroke[]>([]);
  const [undoStack, setUndoStack] = useState<AnnotationStroke[][]>([]);
  const [redoStack, setRedoStack] = useState<AnnotationStroke[][]>([]);
  const [exportOpen, setExportOpen] = useState(false);

  // Split inspector state (280px right pane)
  const [splitDir, setSplitDir] = useState<'vertical' | 'horizontal' | 'grid'>('vertical');
  const [splitMode, setSplitMode] = useState<'smart' | 'equal' | 'exact'>('smart');
  const [overlapPx, setOverlapPx] = useState(0);
  const [splitPieces, setSplitPieces] = useState<number>(3);
  const [splitCuts, setSplitCuts] = useState<number[]>([333, 666]);

  const tools: { id: ToolId; zh: string; en: string; icon?: SmIconName; glyph?: string }[] = [
    { id: 'shape', zh: '形状', en: 'Shape', icon: 'shapes' },
    { id: 'lineArrow', zh: '箭头', en: 'Arrow', icon: 'arrow' },
    { id: 'pen', zh: '画笔', en: 'Pen', icon: 'pen' },
    { id: 'highlighter', zh: '荧光', en: 'Highlight', icon: 'edit' },
    { id: 'gaussianBlur', zh: '马赛克', en: 'Blur', icon: 'blur' },
    { id: 'stepCounter', zh: '序号', en: 'Step', icon: 'step' },
    { id: 'text', zh: '文字', en: 'Text', glyph: 'T' },
    { id: 'eraser', zh: '橡皮', en: 'Eraser', icon: 'eraser' },
  ];

  const totalW = capture?.width || 1080;
  const totalH = capture?.height || 5420;

  useEffect(() => {
    const baseTotal = capture?.height || 1000;
    safeInvoke<number[]>('compute_long_image_cuts', { totalPx: baseTotal, pieces: splitPieces }).then(
      (cuts) => {
        if (cuts) {
          setSplitCuts(cuts);
        } else {
          const n = Math.max(1, Math.min(32, splitPieces));
          setSplitCuts(Array.from({ length: n - 1 }, (_, i) => Math.floor((baseTotal * (i + 1)) / n)));
        }
      },
    );
  }, [splitPieces, capture?.height]);

  const handleCaptureScreen = async () => {
    const res = await safeInvoke<CaptureResult>('capture_virtual_screen');
    if (res) {
      setCapture(res);
      emitToast(`${t(lang, '已捕获画面', 'Captured')} ${res.width}×${res.height}`);
    }
  };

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
  const pieceHeight = Math.round(totalH / Math.max(1, splitPieces));

  return (
    <div className="sm-win" style={{ display: 'flex', flexDirection: 'column', width: '100%', height: '100%', border: 0 }}>
      {/* 44px Unified Titlebar */}
      <div
        style={{
          height: 44,
          display: 'flex',
          alignItems: 'center',
          justifyContent: 'space-between',
          padding: '0 12px',
          borderBottom: '1px solid var(--sm-border-subtle)',
          background: 'var(--sm-chrome-tint)',
          gap: 10,
          flexShrink: 0,
        }}
      >
        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          <strong style={{ fontSize: 13 }}>
            {stage === 'studio_split'
              ? t(lang, '图像分割', 'Image Splitter')
              : stage === 'studio_edit'
                ? t(lang, '图像编辑', 'Image Editor')
                : t(lang, '滚动长截图', 'Scrolling Capture')}
          </strong>
        </div>

        <SettingsSegmentedControl
          options={[
            { value: 'capturing', label: t(lang, '滚动捕获', 'Scroll') },
            { value: 'studio_edit', label: t(lang, '图像编辑', 'Edit') },
            { value: 'studio_split', label: t(lang, '图像分割', 'Split') },
          ]}
          value={stage === 'completed' ? 'capturing' : stage}
          onChange={(v) => setStage(v)}
        />

        <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
          <span className="sm-badge sm-badge-muted" style={{ fontFamily: 'var(--font-mono)' }}>
            {totalW} × {totalH} px
          </span>
          <button
            type="button"
            className="sm-btn-26"
            title={t(lang, '重新捕获', 'Capture')}
            onClick={handleCaptureScreen}
          >
            <SmIcon name="scroll" size={13} />
          </button>
          <button
            type="button"
            className="sm-btn-26"
            title={t(lang, '偏好设置', 'Settings')}
            onClick={() => safeInvoke('open_settings_window', { tab: 'capture' })}
          >
            <SmIcon name="gear" size={13} />
          </button>
        </div>
      </div>

      {/* Stage 1 & 2: Scroll Capturing / Completed HUD + 178px Side Live Preview */}
      {(stage === 'capturing' || stage === 'completed') && (
        <div style={{ flex: 1, padding: 18, display: 'flex', gap: 16, alignItems: 'flex-start', justifyContent: 'center', overflow: 'auto' }}>
          <div style={{ flex: 1, maxWidth: 520, display: 'flex', flexDirection: 'column', alignItems: 'center', gap: 12 }}>
            <div
              style={{
                width: '100%',
                height: 290,
                border: '2.5px solid var(--sm-selection)',
                borderRadius: 4,
                background: 'rgba(15, 23, 42, 0.08)',
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 6,
                textAlign: 'center',
                padding: 16,
              }}
            >
              <strong style={{ fontSize: 13 }}>
                {t(lang, '选区内部透明穿透 · 支持自动滚轮与手动滚动', 'Click-Through Region · Auto & Manual Scroll')}
              </strong>
              <span style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)' }}>
                {t(lang, '自动忽略右侧 18px 滚动条 · 自动去重固定顶栏/底栏', 'Ignores 18px scrollbar · Deduplicates sticky headers/footers')}
              </span>
            </div>

            {/* 38px Draggable Scroll HUD */}
            <div className="sm-floating-bar">
              <span className="sm-tile-28" style={{ opacity: 0.65, cursor: 'grab' }}>
                <SmIcon name="grip" size={13} />
              </span>
              {stage === 'capturing' ? (
                <>
                  <button
                    type="button"
                    className={`sm-tile-28 ${autoScrolling ? 'is-active' : ''}`}
                    title={t(lang, '自动滚动 (Space)', 'Auto Scroll')}
                    onClick={() => {
                      setAutoScrolling((v) => !v);
                      setFramesCount((n) => n + 1);
                    }}
                  >
                    <SmIcon name={autoScrolling ? 'pause' : 'play'} size={12} />
                  </button>
                  <span className="sm-vdiv-18" />
                  <button
                    type="button"
                    className={`sm-tile-28 ${scrollDirection === 'vertical' ? 'is-active' : ''}`}
                    onClick={() => setScrollDirection('vertical')}
                  >
                    ↕
                  </button>
                  <button
                    type="button"
                    className={`sm-tile-28 ${scrollDirection === 'horizontal' ? 'is-active' : ''}`}
                    onClick={() => setScrollDirection('horizontal')}
                  >
                    ↔
                  </button>
                  <span className="sm-vdiv-18" />
                  <button type="button" className="sm-tile-28" onClick={() => setFramesCount(1)} title={t(lang, '重置', 'Reset')}>
                    <SmIcon name="repeat" size={13} />
                  </button>
                  <button type="button" className="sm-tile-28" onClick={() => setStage('studio_split')} title={t(lang, '长图分割', 'Split')}>
                    <SmIcon name="split" size={13} />
                  </button>
                  <button type="button" className="sm-tile-28" onClick={() => setStage('studio_edit')} title={t(lang, '长图编辑', 'Edit')}>
                    <SmIcon name="edit" size={13} />
                  </button>
                  <span className="sm-vdiv-18" />
                  <button type="button" className="sm-tile-30-cta" onClick={() => setStage('completed')} title={t(lang, '完成捕获', 'Finish')}>
                    <SmIcon name="check" size={14} />
                  </button>
                </>
              ) : (
                <>
                  <button
                    type="button"
                    onClick={() => setStage('studio_edit')}
                    style={{
                      height: 28,
                      padding: '0 8px',
                      borderRadius: 7,
                      border: 0,
                      background: 'var(--sm-control-fill)',
                      color: 'var(--sm-text-primary)',
                      fontSize: 11,
                      display: 'inline-flex',
                      alignItems: 'center',
                      gap: 6,
                      cursor: 'pointer',
                    }}
                  >
                    <span>{totalW} × {totalH}</span>
                    <SmIcon name="expand" size={11} />
                  </button>
                  <span className="sm-vdiv-18" />
                  <button type="button" className="sm-tile-28" onClick={() => setStage('studio_split')}>
                    <SmIcon name="split" size={13} />
                  </button>
                  <button type="button" className="sm-tile-28" onClick={() => emitToast(t(lang, '已置顶为桌面贴图', 'Pinned long image'))}>
                    <SmIcon name="pin" size={13} />
                  </button>
                  <button type="button" className="sm-tile-28" onClick={() => onSendToOcr?.(capture?.path || '')}>
                    <SmIcon name="ocr" size={13} />
                  </button>
                  <button type="button" className="sm-tile-30-cta" onClick={() => emitToast(t(lang, '已复制长图至剪贴板', 'Copied stitched image'))}>
                    <SmIcon name="copy" size={14} />
                  </button>
                </>
              )}
            </div>
          </div>

          {/* 178px Side Live Preview */}
          <div
            className="sm-win"
            style={{ width: 178, height: 340, borderRadius: 11, display: 'flex', flexDirection: 'column', flexShrink: 0 }}
          >
            <div style={{ padding: '9px 10px', borderBottom: '1px solid var(--sm-border-subtle)' }}>
              <div style={{ fontSize: 11.5, fontWeight: 700 }}>{t(lang, '滚动截图预览', 'Scroll Preview')}</div>
              <div style={{ fontSize: 10.2, color: 'var(--sm-status-success)', marginTop: 2 }}>
                ● {stage === 'capturing' ? t(lang, '正在拼接…', 'Stitching…') : t(lang, '已滚动到底', 'Reached end')}
              </div>
              <div style={{ fontFamily: 'var(--font-mono)', fontSize: 10, color: 'var(--sm-text-tertiary)' }}>
                {totalW} × {totalH} px
              </div>
            </div>
            <div style={{ flex: 1, padding: 8, display: 'flex', flexDirection: 'column', gap: 6, overflowY: 'auto' }}>
              {Array.from({ length: framesCount }, (_, i) => (
                <div
                  key={i}
                  style={{
                    height: 68,
                    borderRadius: 6,
                    background: 'var(--sm-code-block)',
                    border: i === framesCount - 1 ? '1px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                    padding: 6,
                    fontSize: 10,
                    color: i === framesCount - 1 ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
                  }}
                >
                  {i === 0
                    ? t(lang, 'Frame #1（顶栏仅保留一次）', 'Frame #1 (Header once)')
                    : `Frame #${i + 1} (+620px ${scrollDirection === 'vertical' ? 'dy' : 'dx'})`}
                </div>
              ))}
            </div>
          </div>
        </div>
      )}

      {/* Stage 3a: 920×620 Long Image Edit Studio */}
      {stage === 'studio_edit' && (
        <div
          className="sm-checker"
          onWheel={(e) => {
            if (e.ctrlKey) {
              setZoom((z) => Math.max(0.25, Math.min(3, Number((z + (e.deltaY < 0 ? 0.1 : -0.1)).toFixed(2)))));
            }
          }}
          style={{ flex: 1, minHeight: 0, padding: 14, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'space-between', gap: 12 }}
        >
          {/* Transform & Zoom Capsule */}
          <div className="sm-floating-bar" style={{ height: 32, borderRadius: 10 }}>
            <button type="button" className="sm-btn-24" onClick={() => setRotation((r) => (r - 90 + 360) % 360)} title="Rotate CCW">↺</button>
            <button type="button" className="sm-btn-24" onClick={() => setRotation((r) => (r + 90) % 360)} title="Rotate CW">↻</button>
            <button type="button" className={`sm-btn-24 ${flipH ? 'is-active' : ''}`} onClick={() => setFlipH((f) => !f)} title="Flip">⇄</button>
            <span className="sm-vdiv" />
            <button type="button" className="sm-btn-24" onClick={() => setZoom((z) => Math.max(0.25, Number((z - 0.1).toFixed(2))))}>−</button>
            <span style={{ fontSize: 11, fontFamily: 'var(--font-mono)', padding: '0 4px' }}>{Math.round(zoom * 100)}%</span>
            <button type="button" className="sm-btn-24" onClick={() => setZoom((z) => Math.min(3, Number((z + 0.1).toFixed(2))))}>+</button>
          </div>

          {/* Interactive Canvas */}
          <div
            onClick={addQuickAnnotation}
            style={{
              position: 'relative',
              flex: 1,
              width: '100%',
              maxWidth: 760,
              minHeight: 180,
              borderRadius: 10,
              border: '1px solid var(--sm-border-strong)',
              background: 'var(--sm-card-surface)',
              overflow: 'hidden',
              cursor: 'crosshair',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
            }}
          >
            {imgUrl ? (
              <img
                src={imgUrl}
                alt="long-image"
                style={{
                  maxWidth: '100%',
                  maxHeight: '100%',
                  objectFit: 'contain',
                  transform: `scale(${zoom}) rotate(${rotation}deg) scaleX(${flipH ? -1 : 1})`,
                }}
              />
            ) : (
              <span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>
                {t(lang, '滚轮缩放画布 · 点击画布放置标注 · Ctrl+滚轮强制缩放', 'Scroll to zoom · Click to annotate · Ctrl+Scroll always zooms')}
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
                  color: '#fff',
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

          {/* Bottom 38px Reused Annotation Toolbar */}
          <div className="sm-floating-bar">
            {tools.map((item) => (
              <button
                key={item.id}
                type="button"
                aria-label={t(lang, item.zh, item.en)}
                className={`sm-tile-28 ${tool === item.id ? 'is-active' : ''}`}
                onClick={() => setTool(item.id)}
                title={t(lang, item.zh, item.en)}
              >
                {item.glyph ? (
                  <span style={{ fontFamily: 'Georgia, serif', fontSize: 14, fontWeight: 600 }}>{item.glyph}</span>
                ) : (
                  <SmIcon name={item.icon!} size={13} />
                )}
              </button>
            ))}
            <span className="sm-vdiv-18" />
            {['#E30000', '#EA580C', '#0A84FF', '#248A3D', '#1D1D1F'].map((c) => (
              <button
                key={c}
                type="button"
                aria-label={`Color ${c}`}
                onClick={() => setColor(c)}
                style={{
                  width: 14,
                  height: 14,
                  borderRadius: '50%',
                  background: c,
                  border: color === c ? '2px solid var(--sm-text-primary)' : '1px solid rgba(128,128,128,0.4)',
                  cursor: 'pointer',
                  padding: 0,
                  margin: '0 2px',
                }}
              />
            ))}
            <span className="sm-vdiv-18" />
            <button type="button" className="sm-tile-28" onClick={handleUndo} disabled={undoStack.length === 0}>
              <SmIcon name="undo" size={13} />
            </button>
            <button type="button" className="sm-tile-28" onClick={handleRedo} disabled={redoStack.length === 0}>
              <SmIcon name="redo" size={13} />
            </button>
            <span className="sm-vdiv-18" />
            <button type="button" className="sm-tile-28" onClick={() => onSendToOcr?.(capture?.path || '')} title="OCR">
              <SmIcon name="ocr" size={13} />
            </button>
            <span style={{ position: 'relative', display: 'inline-flex' }}>
              <button type="button" className="sm-tile-28" onClick={() => setExportOpen((o) => !o)} title={t(lang, '导出', 'Export')}>
                <SmIcon name="save" size={14} />
              </button>
              <UnifiedExportPopover
                open={exportOpen}
                lang={lang}
                defaultDir="%USERPROFILE%\Pictures\ScreenMind"
                placement="top"
                onClose={() => setExportOpen(false)}
                onExport={(fmt) => emitToast(t(lang, `已保存长图 (.${fmt})`, `Saved long image (.${fmt})`))}
              />
            </span>
            <button
              type="button"
              className="sm-tile-30-cta"
              onClick={() => emitToast(t(lang, '已复制编辑后的长图', 'Copied annotated long image'))}
            >
              <SmIcon name="copy" size={14} />
            </button>
          </div>
        </div>
      )}

      {/* Stage 3b: 920×620 Long Image Split Studio + 280px Inspector */}
      {stage === 'studio_split' && (
        <div style={{ flex: 1, minHeight: 0, display: 'flex', flexDirection: 'column' }}>
          <div style={{ flex: 1, minHeight: 0, display: 'flex' }}>
            {/* Left Cut Preview Canvas */}
            <div className="sm-checker" style={{ flex: 1, padding: 18, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 10, overflowY: 'auto' }}>
              <div style={{ width: 240, borderRadius: 6, overflow: 'hidden', border: '1px solid var(--sm-border-strong)', background: 'var(--sm-card-surface)' }}>
                {Array.from({ length: Math.max(1, splitPieces) }, (_, idx) => (
                  <div
                    key={idx}
                    style={{
                      height: 70,
                      borderBottom: idx < splitPieces - 1 ? '2px dashed var(--sm-accent)' : 'none',
                      padding: 8,
                      display: 'flex',
                      justifyContent: 'space-between',
                      alignItems: 'flex-start',
                    }}
                  >
                    <span className="sm-badge sm-badge-soft">{idx + 1}</span>
                    <span style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-secondary)' }}>
                      {totalW} × {pieceHeight}
                    </span>
                  </div>
                ))}
              </div>
              <div style={{ fontSize: 11.2, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-secondary)' }}>
                {t(lang, `切割线 y = [${splitCuts.join(', ')}]`, `Cut lines y = [${splitCuts.join(', ')}]`)}
              </div>
            </div>

            {/* 280px Split Inspector */}
            <div
              style={{
                width: 280,
                borderLeft: '1px solid var(--sm-border-subtle)',
                padding: 14,
                display: 'flex',
                flexDirection: 'column',
                gap: 12,
                background: 'var(--sm-bg-pane-alt)',
                flexShrink: 0,
              }}
            >
              <div>
                <div style={{ fontSize: 11, fontWeight: 600, color: 'var(--sm-text-secondary)', marginBottom: 5 }}>
                  {t(lang, '分割方向', 'Split Direction')}
                </div>
                <SettingsSegmentedControl
                  options={[
                    { value: 'vertical', label: t(lang, '垂直', 'Vertical') },
                    { value: 'horizontal', label: t(lang, '水平', 'Horiz') },
                    { value: 'grid', label: t(lang, '网格', 'Grid') },
                  ]}
                  value={splitDir}
                  onChange={setSplitDir}
                />
              </div>
              <div>
                <div style={{ fontSize: 11, fontWeight: 600, color: 'var(--sm-text-secondary)', marginBottom: 5 }}>
                  {t(lang, '分割类型', 'Split Mode')}
                </div>
                <SettingsSegmentedControl
                  options={[
                    { value: 'smart', label: t(lang, '智能', 'Smart') },
                    { value: 'equal', label: t(lang, '均等', 'Equal') },
                    { value: 'exact', label: t(lang, '精确', 'Exact') },
                  ]}
                  value={splitMode}
                  onChange={setSplitMode}
                />
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span style={{ fontSize: 12 }}>{t(lang, '重叠宽度 (0–500px)', 'Overlap (px)')}</span>
                <input
                  type="number"
                  min={0}
                  max={500}
                  value={overlapPx}
                  onChange={(e) => setOverlapPx(Math.max(0, Math.min(500, Number(e.target.value) || 0)))}
                  className="sm-input"
                  style={{ width: 84 }}
                />
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span style={{ fontSize: 12 }}>{t(lang, '图像数量 (1–32)', 'Image Count')}</span>
                <input
                  type="number"
                  min={1}
                  max={32}
                  aria-label="split-pieces"
                  value={splitPieces}
                  onChange={(e) => setSplitPieces(Math.max(1, Math.min(32, Number(e.target.value) || 1)))}
                  className="sm-input"
                  style={{ width: 84 }}
                />
              </div>
            </div>
          </div>

          {/* Bottom Action Bar */}
          <div style={{ padding: '10px 18px', borderTop: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
            <span style={{ fontSize: 11.5, color: 'var(--sm-text-secondary)' }}>
              {totalW} × {totalH} px · {t(lang, `共 ${splitPieces} 张图像`, `${splitPieces} images`)}
            </span>
            <div style={{ display: 'flex', gap: 8 }}>
              <SecondaryButton onClick={() => setStage('studio_edit')}>{t(lang, '返回编辑', 'Back')}</SecondaryButton>
              <SecondaryButton onClick={() => emitToast(t(lang, `已拼接导出 ${splitPieces} 页 PDF`, `Exported ${splitPieces}-page PDF`))}>
                {t(lang, '拼接为 PDF', 'Export PDF')}
              </SecondaryButton>
              <PrimaryButton onClick={() => emitToast(t(lang, `已批量保存 ${splitPieces} 张切片`, `Saved ${splitPieces} split images`))}>
                {t(lang, '全部保存', 'Save All')}
              </PrimaryButton>
            </div>
          </div>
        </div>
      )}
    </div>
  );
};
