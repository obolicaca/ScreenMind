import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { WindowBrandBadge } from '../shared/BrandLogo';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import {
  emitToast,
  handleTitlebarDoubleClick,
  handleTitlebarMouseDown,
  ThemedNumberInput,
  UnifiedExportPopover,
  WindowCaptionControls,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';

type ToolId =
  | 'shape'
  | 'lineArrow'
  | 'pen'
  | 'highlighter'
  | 'gaussianBlur'
  | 'stepCounter'
  | 'text'
  | 'eraser';

type StudioStage = 'capturing' | 'studio_edit' | 'studio_split';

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
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 07:
 * - Click-through scrolling capture with 4×12px L-corner brackets, shadowless 178px side live preview,
 *   38px Capturing HUD + Completed HUD (22×22 thumb & `arrow.down.to.line` save)
 * - 920×620 `LongImageStudio`:
 *   - Edit tab: bottom 36px transform/zoom capsule, optional crop confirm bar, full 18-button AnnotationToolbarView
 *   - Split tab: 28px top & left pixel rulers, dark 22×22 slice index badges, 4-button bottom capsule,
 *     280px split inspector (`pad 18`), and 30px height footer CTAs (`doc.text` PDF + `square.and.arrow.down` Save All).
 */
export const CaptureWorkbenchWindow: React.FC<{
  lang: AppLanguageId;
  theme?: AppThemeId;
  logo?: AppLogoStyleId;
  onSendToOcr?: (imagePath: string) => void;
}> = ({ lang, theme = 'mist_frosted', logo = 's_flow_flame', onSendToOcr }) => {
  const [stage, setStage] = useState<StudioStage>('studio_edit');
  const [windowPinned, setWindowPinned] = useState(false);
  const [scrollDirection, setScrollDirection] = useState<'vertical' | 'horizontal'>('vertical');
  const [autoScrolling, setAutoScrolling] = useState(true);
  const [captureEnabled, setCaptureEnabled] = useState(true);
  const [previewOpen, setPreviewOpen] = useState(true);
  const [scrollCompleted, setScrollCompleted] = useState(false);

  // Edit studio state
  const [tool, setTool] = useState<ToolId>('shape');
  const [color] = useState('#E30000');
  const [zoom, setZoom] = useState<number | 'fit'>('fit');
  const [rotation, setRotation] = useState(0);
  const [flipH, setFlipH] = useState(false);
  const [cropMode, setCropMode] = useState(false);
  const [capture, setCapture] = useState<CaptureResult | null>(null);
  const [items, setItems] = useState<AnnotationStroke[]>([]);
  const [undoStack, setUndoStack] = useState<AnnotationStroke[][]>([]);
  const [redoStack, setRedoStack] = useState<AnnotationStroke[][]>([]);
  const [exportOpen, setExportOpen] = useState(false);

  // Split inspector state (280px right pane — supports vertical / horizontal / grid & exact px/%)
  const [splitDir, setSplitDir] = useState<'vertical' | 'horizontal' | 'grid'>('vertical');
  const [splitMode, setSplitMode] = useState<'smart' | 'equal' | 'exact'>('smart');
  const [exactUnit, setExactUnit] = useState<'px' | 'percent'>('px');
  const [exactStep, setExactStep] = useState(1080);
  const [gridRows, setGridRows] = useState(2);
  const [gridCols, setGridCols] = useState(2);
  const [overlapPx, setOverlapPx] = useState(0);
  const [splitPieces, setSplitPieces] = useState<number>(3);
  const [splitCuts, setSplitCuts] = useState<number[]>([333, 666]);

  const tools: { id: ToolId; zh: string; en: string; sfName?: string; glyph?: string }[] = [
    { id: 'shape', zh: '形状', en: 'Shape', sfName: 'square.on.circle' },
    { id: 'lineArrow', zh: '箭头', en: 'Arrow', sfName: 'arrow.up.right' },
    { id: 'pen', zh: '画笔', en: 'Pen', sfName: 'highlighter' },
    { id: 'highlighter', zh: '荧光笔', en: 'Highlight', sfName: 'pencil.tip' },
    { id: 'gaussianBlur', zh: '打码', en: 'Blur', sfName: 'aqi.medium' },
    { id: 'stepCounter', zh: '序号', en: 'Step', sfName: '1.circle' },
    { id: 'text', zh: '文字', en: 'Text', glyph: 'T' },
    { id: 'eraser', zh: '橡皮', en: 'Eraser', sfName: 'eraser' },
  ];

  const totalW = capture?.width || 1080;
  const totalH = capture?.height || 5420;
  const numericZoom = zoom === 'fit' ? 1.0 : zoom;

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
      {/* 44px Unified Single-Row Titlebar with Theme-Adapted Caption Controls */}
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
          <strong style={{ fontSize: 13, fontWeight: 600 }}>
            {stage === 'capturing'
              ? t(lang, '滚动长截图', 'Scrolling Capture')
              : t(lang, '图像编辑与分割', 'Image Edit & Split')}
          </strong>
        </div>

        <div
          style={{
            position: 'absolute',
            left: '50%',
            transform: 'translateX(-50%)',
            display: 'inline-flex',
            gap: 3,
            padding: 2,
            borderRadius: 8,
            background: 'var(--sm-control-fill)',
            border: '1px solid var(--sm-border-card)',
          }}
        >
          <button
            type="button"
            onClick={() => setStage('capturing')}
            style={{
              height: 26,
              padding: '0 10px',
              borderRadius: 6,
              border: 0,
              fontSize: 11.8,
              fontWeight: 600,
              display: 'inline-flex',
              alignItems: 'center',
              gap: 5,
              background: stage === 'capturing' ? 'var(--sm-accent)' : 'transparent',
              color: stage === 'capturing' ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
              cursor: 'pointer',
            }}
          >
            <SfIcon name="arrow.up.and.down.text.horizontal" pt={11.5} /> {t(lang, '滚动捕获', 'Scroll')}
          </button>
          <button
            type="button"
            onClick={() => setStage('studio_edit')}
            style={{
              height: 26,
              padding: '0 12px',
              borderRadius: 6,
              border: 0,
              fontSize: 11.8,
              fontWeight: 600,
              display: 'inline-flex',
              alignItems: 'center',
              gap: 5,
              background: stage === 'studio_edit' ? 'var(--sm-accent)' : 'transparent',
              color: stage === 'studio_edit' ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
              cursor: 'pointer',
            }}
          >
            <SfIcon name="slider.horizontal.below.rectangle" pt={11.5} /> {t(lang, '图像编辑', 'Edit')}
          </button>
          <button
            type="button"
            onClick={() => setStage('studio_split')}
            style={{
              height: 26,
              padding: '0 12px',
              borderRadius: 6,
              border: 0,
              fontSize: 11.8,
              fontWeight: 600,
              display: 'inline-flex',
              alignItems: 'center',
              gap: 5,
              background: stage === 'studio_split' ? 'var(--sm-accent)' : 'transparent',
              color: stage === 'studio_split' ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
              cursor: 'pointer',
            }}
          >
            <SfIcon name="rectangle.split.2x1" pt={11.5} /> {t(lang, '图像分割', 'Split')}
          </button>
        </div>

        <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
          <span className="tabular" style={{ padding: '3px 7px', borderRadius: 6, background: 'var(--sm-control-fill)', fontFamily: 'var(--font-mono)', fontSize: 10.8, color: 'var(--sm-text-secondary)' }}>
            {totalW} × {totalH}
          </span>
          <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
          <button type="button" className="sm-tile-28-r7" data-sm-tip={t(lang, '重新选框滚动截图', 'Re-Scroll Capture')} aria-label={t(lang, '重新选框滚动截图', 'Re-Scroll Capture')} onClick={handleCaptureScreen}>
            <SfIcon name="arrow.up.and.down.text.horizontal" pt={12.5} />
          </button>
          <button type="button" className="sm-tile-28-r7" data-sm-tip={t(lang, '偏好设置', 'Settings')} aria-label={t(lang, '偏好设置', 'Settings')} onClick={() => safeInvoke('open_settings_window', { tab: 'capture' })}>
            <SfIcon name="gearshape" pt={12.5} />
          </button>
          <button
            type="button"
            className={`sm-tile-28-r7 ${windowPinned ? 'is-soft-active' : ''}`}
            data-sm-tip={t(lang, '置顶', 'Pin')} aria-label={t(lang, '置顶', 'Pin')}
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

      {/* Stage 1: Scroll Capturing + Completed HUD + Shadowless 178px Side Live Preview */}
      {stage === 'capturing' && (
        <div style={{ flex: 1, padding: 20, display: 'flex', gap: 16, alignItems: 'flex-start', justifyContent: 'center', overflow: 'auto', background: 'rgba(0,0,0,0.28)' }}>
          <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 8 }}>
            {/* Click-Through Selection Border (2.5px, r=3) + 4×12px L-Shaped Corner Brackets (3.5px) */}
            <div
              style={{
                position: 'relative',
                width: 460,
                height: 212,
                border: '2.5px solid var(--sm-selection)',
                borderRadius: 3,
                background: 'rgba(255,255,255,0.04)',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                color: 'var(--sm-text-primary)',
                fontSize: 12.5,
                padding: 16,
                textAlign: 'center',
              }}
            >
              <span style={{ position: 'absolute', top: -2.5, left: -2.5, width: 12, height: 12, borderTop: '3.5px solid var(--sm-selection)', borderLeft: '3.5px solid var(--sm-selection)', borderTopLeftRadius: 3 }} />
              <span style={{ position: 'absolute', top: -2.5, right: -2.5, width: 12, height: 12, borderTop: '3.5px solid var(--sm-selection)', borderRight: '3.5px solid var(--sm-selection)', borderTopRightRadius: 3 }} />
              <span style={{ position: 'absolute', bottom: -2.5, left: -2.5, width: 12, height: 12, borderBottom: '3.5px solid var(--sm-selection)', borderLeft: '3.5px solid var(--sm-selection)', borderBottomLeftRadius: 3 }} />
              <span style={{ position: 'absolute', bottom: -2.5, right: -2.5, width: 12, height: 12, borderBottom: '3.5px solid var(--sm-selection)', borderRight: '3.5px solid var(--sm-selection)', borderBottomRightRadius: 3 }} />
              {t(lang, '透明鼠标穿透选区（直接滚轮 / 触控板滚动下方窗口）', 'Click-Through Region (Scroll target window directly)')}
            </div>

            {/* Live Capturing HUD (38px, 14×24 grip, exact Group 3 order: Reset, Split, Edit) */}
            {!scrollCompleted ? (
              <div className="sm-floating-bar">
                <span style={{ width: 14, height: 24, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-text-tertiary)', opacity: 0.75, cursor: 'grab' }}>
                  <SfIcon name="line.3.horizontal" pt={9.5} />
                </span>
                <button type="button" className={`sm-tile-28 ${autoScrolling ? 'is-soft-active' : ''}`} data-sm-tip="Auto Scroll" aria-label="Auto Scroll" onClick={() => setAutoScrolling((v) => !v)}>
                  <SfIcon name={autoScrolling ? 'pause.circle' : 'play.circle'} pt={12.5} />
                </button>
                <button type="button" className={`sm-tile-28 ${captureEnabled ? 'is-soft-active' : ''}`} data-sm-tip="Capture Enabled" aria-label="Capture Enabled" onClick={() => setCaptureEnabled((v) => !v)}>
                  <SfIcon name="camera.viewfinder" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className={`sm-tile-28 ${scrollDirection === 'vertical' ? 'is-soft-active' : ''}`} data-sm-tip="Vertical" aria-label="Vertical" onClick={() => setScrollDirection('vertical')}>
                  <SfIcon name="arrow.up.and.down" pt={12.5} />
                </button>
                <button type="button" className={`sm-tile-28 ${scrollDirection === 'horizontal' ? 'is-soft-active' : ''}`} data-sm-tip="Horizontal" aria-label="Horizontal" onClick={() => setScrollDirection('horizontal')}>
                  <SfIcon name="arrow.left.and.right" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip={t(lang, '重置', 'Reset')} aria-label={t(lang, '重置', 'Reset')} onClick={() => emitToast(t(lang, '已重置滚动拼接缓存', 'Reset scroll buffer'))}>
                  <SfIcon name="arrow.counterclockwise" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip={t(lang, '完成并分割', 'Finish & Split')} aria-label={t(lang, '完成并分割', 'Finish & Split')} onClick={() => setStage('studio_split')}>
                  <SfIcon name="rectangle.split.2x1" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip={t(lang, '完成并编辑', 'Finish & Edit')} aria-label={t(lang, '完成并编辑', 'Finish & Edit')} onClick={() => setStage('studio_edit')}>
                  <SfIcon name="slider.horizontal.below.rectangle" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip="Cancel" aria-label="Cancel" onClick={() => setStage('studio_edit')}>
                  <SfIcon name="xmark" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-30-cta" data-sm-tip="Finish" aria-label="Finish" onClick={() => setScrollCompleted(true)}>
                  <SfIcon name="checkmark" pt={12.5} />
                </button>
              </div>
            ) : (
              /* Completed HUD: exact Blueprint-1 right order (thumb pill | Split | Pin/OCR/AI | Save, Copy CTA, Close) */
              <div className="sm-floating-bar">
                <span style={{ width: 14, height: 24, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-text-tertiary)', opacity: 0.75 }}>
                  <SfIcon name="line.3.horizontal" pt={9.5} />
                </span>
                <button
                  type="button"
                  onClick={() => setStage('studio_edit')}
                  className="tabular"
                  style={{ height: 28, display: 'inline-flex', alignItems: 'center', gap: 6, padding: '2px 8px 2px 3px', borderRadius: 7, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-card)', fontFamily: 'var(--font-mono)', fontSize: 10.8, color: 'inherit', cursor: 'pointer' }}
                >
                  <span style={{ width: 22, height: 22, borderRadius: 4, background: 'linear-gradient(180deg,#38bdf8,#1e293b)', display: 'inline-block' }} />
                  {totalW} × {totalH}
                  <SfIcon name="arrow.up.left.and.arrow.down.right" pt={9.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip={t(lang, '长图分割', 'Split Long Image')} aria-label={t(lang, '长图分割', 'Split Long Image')} onClick={() => setStage('studio_split')}>
                  <SfIcon name="rectangle.split.2x1" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip="Pin" aria-label="Pin" onClick={() => emitToast(t(lang, '已置顶为桌面贴图', 'Pinned long image'))}>
                  <SfIcon name="pin" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip="OCR" aria-label="OCR" onClick={() => onSendToOcr?.(capture?.path || '')}>
                  <SfIcon name="text.viewfinder" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip="Ask AI" aria-label="Ask AI" onClick={() => onSendToOcr?.(capture?.path || '')}>
                  <SfIcon name="sparkles" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip="Save" aria-label="Save" onClick={() => emitToast(t(lang, '已保存滚动长图', 'Saved stitched long image'))}>
                  <SfIcon name="arrow.down.to.line" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-30-cta" data-sm-tip="Copy" aria-label="Copy" onClick={() => emitToast(t(lang, '已复制滚动长图', 'Copied stitched long image'))}>
                  <CustomIcon name="copy_squares" size={14} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip="Close" aria-label="Close" onClick={() => setScrollCompleted(false)}>
                  <SfIcon name="xmark" pt={12.5} />
                </button>
              </div>
            )}
          </div>

          {/* 178px Shadowless Side Live Preview */}
          {previewOpen && (
            <div className="sm-floating-panel" style={{ width: 178, flexShrink: 0 }}>
              <div style={{ padding: '8px 10px', borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', gap: 3 }}>
                <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 5 }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 5 }}>
                    <span style={{ width: 6.5, height: 6.5, borderRadius: '50%', background: scrollCompleted ? 'var(--sm-status-success)' : 'var(--sm-accent)', flexShrink: 0 }} />
                    <span style={{ fontSize: 11, fontWeight: 600 }}>{t(lang, '滚动截图预览', 'Scroll Preview')}</span>
                  </div>
                  <button type="button" onClick={() => setPreviewOpen(false)} style={{ border: 0, background: 'none', color: 'var(--sm-text-tertiary)', cursor: 'pointer', padding: 0, display: 'inline-flex' }}>
                    <SfIcon name="xmark" pt={9.5} />
                  </button>
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <span style={{ fontSize: 10, fontWeight: 500, color: 'var(--sm-text-secondary)' }}>
                    {scrollCompleted ? t(lang, '已完成', 'Completed') : t(lang, '拼接中…', 'Stitching…')}
                  </span>
                  <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 9.8, color: 'var(--sm-text-tertiary)' }}>
                    {totalW} × {totalH}
                  </span>
                </div>
              </div>
              <div style={{ padding: 8 }}>
                <div style={{ height: 178, borderRadius: 4, background: 'linear-gradient(180deg,rgba(56,189,248,0.22) 0%,rgba(255,255,255,0.08) 45%,rgba(56,189,248,0.16) 100%)', border: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 10, color: 'var(--sm-text-secondary)', textAlign: 'center', padding: 8 }}>
                  {t(lang, '连续实时拼接长图流', 'Continuous Live Stitched Strip')}
                </div>
              </div>
            </div>
          )}
        </div>
      )}

      {/* Stage 2: 920×620 Long Image Edit Studio (BOTTOM 36px Transform Capsule + Full 18-Btn Bar) */}
      {stage === 'studio_edit' && (
        <div style={{ flex: 1, minHeight: 0, display: 'flex', flexDirection: 'column' }}>
          <div
            className="sm-checker"
            onWheel={(e) => {
              if (e.ctrlKey) {
                setZoom((z) => {
                  const cur = z === 'fit' ? 1.0 : z;
                  return Math.max(0.25, Math.min(3, Number((cur + (e.deltaY < 0 ? 0.1 : -0.1)).toFixed(2))));
                });
              }
            }}
            style={{ flex: 1, minHeight: 0, padding: '16px 14px 12px', display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'space-between', gap: 10 }}
          >
            <div style={{ flex: 1, width: '100%', display: 'flex', alignItems: 'center', justifyContent: 'center', minHeight: 0 }}>
              <div
                onClick={addQuickAnnotation}
                style={{
                  position: 'relative',
                  width: 420,
                  maxWidth: '100%',
                  height: 300,
                  borderRadius: 6,
                  border: cropMode ? '2px dashed var(--sm-accent)' : '1px solid var(--sm-border-strong)',
                  background: 'var(--sm-bg-window)',
                  overflow: 'hidden',
                  cursor: 'crosshair',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  padding: 16,
                  textAlign: 'center',
                }}
              >
                {cropMode && (
                  <>
                    <span style={{ position: 'absolute', top: -6, left: -6, width: 12, height: 12, borderRadius: '50%', background: '#fff', border: '2px solid var(--sm-accent)' }} />
                    <span style={{ position: 'absolute', top: -6, right: -6, width: 12, height: 12, borderRadius: '50%', background: '#fff', border: '2px solid var(--sm-accent)' }} />
                    <span style={{ position: 'absolute', bottom: -6, left: -6, width: 12, height: 12, borderRadius: '50%', background: '#fff', border: '2px solid var(--sm-accent)' }} />
                    <span style={{ position: 'absolute', bottom: -6, right: -6, width: 12, height: 12, borderRadius: '50%', background: '#fff', border: '2px solid var(--sm-accent)' }} />
                  </>
                )}
                {imgUrl ? (
                  <img
                    src={imgUrl}
                    alt="long-image"
                    style={{
                      maxWidth: '100%',
                      maxHeight: '100%',
                      objectFit: 'contain',
                      transform: `scale(${numericZoom}) rotate(${rotation}deg) scaleX(${flipH ? -1 : 1})`,
                    }}
                  />
                ) : (
                  <span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>
                    {t(lang, '画布支持左键拖拽平移与滚轮智能分流：浏览=缩放 / 标注=调粗细 / Ctrl+滚轮=强制缩放', 'Left-drag pan + smart wheel: Browse=Zoom / Markup=Size / Ctrl+Scroll=Force Zoom')}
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
            </div>

            {/* BOTTOM Floating 36px Transform & Zoom Capsule (exact 6 icon buttons + clickable 适配/100%) */}
            <div className="sm-floating-bar" style={{ height: 36, padding: '5px 8px', borderRadius: 10, gap: 4 }}>
              <button type="button" className={`sm-btn-26 ${cropMode ? 'is-active' : ''}`} data-sm-tip="Crop" aria-label="Crop" onClick={() => setCropMode((v) => !v)}>
                <SfIcon name="crop" pt={12} />
              </button>
              <button type="button" className="sm-btn-26" data-sm-tip="Rotate Left" aria-label="Rotate Left" onClick={() => setRotation((r) => (r - 90 + 360) % 360)}>
                <SfIcon name="rotate.left" pt={12} />
              </button>
              <button type="button" className="sm-btn-26" data-sm-tip="Rotate Right" aria-label="Rotate Right" onClick={() => setRotation((r) => (r + 90) % 360)}>
                <SfIcon name="rotate.right" pt={12} />
              </button>
              <button type="button" className={`sm-btn-26 ${flipH ? 'is-active' : ''}`} data-sm-tip="Flip Horizontal" aria-label="Flip Horizontal" onClick={() => setFlipH((f) => !f)}>
                <SfIcon name="arrow.left.and.right.righttriangle.left.righttriangle.right" pt={12} />
              </button>
              <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)', margin: '0 2px' }} />
              <button type="button" className="sm-btn-26" data-sm-tip="Zoom Out" aria-label="Zoom Out" onClick={() => setZoom(Math.max(0.25, Number((numericZoom - 0.1).toFixed(2))))}>
                <SfIcon name="minus.magnifyingglass" pt={12} />
              </button>
              <button
                type="button"
                data-sm-tip={t(lang, '切换适配 / 100%', 'Toggle Fit / 100%')} aria-label={t(lang, '切换适配 / 100%', 'Toggle Fit / 100%')}
                onClick={() => setZoom(zoom === 'fit' ? 1.0 : 'fit')}
                className="tabular"
                style={{ minWidth: 44, height: 24, borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', textAlign: 'center', fontFamily: 'var(--font-mono)', fontSize: 11, fontWeight: 500, cursor: 'pointer' }}
              >
                {zoom === 'fit' ? t(lang, '适配', 'Fit') : `${Math.round(zoom * 100)}%`}
              </button>
              <button type="button" className="sm-btn-26" data-sm-tip="Zoom In" aria-label="Zoom In" onClick={() => setZoom(Math.min(3, Number((numericZoom + 0.1).toFixed(2))))}>
                <SfIcon name="plus.magnifyingglass" pt={12} />
              </button>
            </div>
          </div>

          {cropMode && (
            <div style={{ padding: '8px 14px', borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-chrome-tint)', display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
              <span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>{t(lang, '拖动边框调整裁剪范围', 'Drag edges to adjust crop frame')}</span>
              <div style={{ display: 'flex', gap: 8 }}>
                <button type="button" className="sm-secondary-btn" onClick={() => setCropMode(false)}>{t(lang, '取消裁剪', 'Cancel Crop')}</button>
                <button type="button" className="sm-primary-btn" onClick={() => { setCropMode(false); emitToast(t(lang, '已应用裁剪区域', 'Applied crop region')); }}>{t(lang, '应用裁剪', 'Apply Crop')}</button>
              </div>
            </div>
          )}

          {/* Bottom Chrome Bar: FULL 18-Button AnnotationToolbarView */}
          <div style={{ padding: '10px 14px', borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-chrome-tint)', display: 'flex', justifyContent: 'center' }}>
            <div className="sm-floating-bar">
              {tools.map((item) => (
                <button
                  key={item.id}
                  type="button"
                  aria-label={t(lang, item.zh, item.en)}
                  className={`sm-tile-28 ${tool === item.id ? 'is-active' : ''}`}
                  onClick={() => setTool(item.id)}
                  data-sm-tip={t(lang, item.zh, item.en)}
                >
                  {item.glyph ? (
                    <span style={{ fontFamily: 'Georgia, serif', fontSize: 15.5, fontWeight: tool === item.id ? 600 : 400 }}>{item.glyph}</span>
                  ) : (
                    <SfIcon name={item.sfName!} pt={13} />
                  )}
                </button>
              ))}
              <span className="sm-vdiv-18" />
              <button type="button" className={`sm-tile-28 ${undoStack.length === 0 ? 'is-disabled' : ''}`} onClick={handleUndo} disabled={undoStack.length === 0}>
                <SfIcon name="arrow.uturn.backward" pt={12.5} />
              </button>
              <button type="button" className={`sm-tile-28 ${redoStack.length === 0 ? 'is-disabled' : ''}`} onClick={handleRedo} disabled={redoStack.length === 0}>
                <SfIcon name="arrow.uturn.forward" pt={12.5} />
              </button>
              <button type="button" className={`sm-tile-28 ${items.length === 0 ? 'is-disabled' : ''}`} onClick={() => setItems([])} disabled={items.length === 0}>
                <SfIcon name="trash" pt={12.5} />
              </button>
              <span className="sm-vdiv-18" />
              <button type="button" className="sm-tile-28" onClick={() => emitToast(t(lang, '已置顶贴图', 'Pinned'))} data-sm-tip="Pin" aria-label="Pin">
                <SfIcon name="pin" pt={12.5} />
              </button>
              <button type="button" className="sm-tile-28" onClick={() => onSendToOcr?.(capture?.path || '')} data-sm-tip="OCR" aria-label="OCR">
                <SfIcon name="text.viewfinder" pt={12.5} />
              </button>
              <button type="button" className="sm-tile-28" onClick={() => onSendToOcr?.(capture?.path || '')} data-sm-tip="Ask AI" aria-label="Ask AI">
                <SfIcon name="sparkles" pt={12.5} />
              </button>
              <span className="sm-vdiv-18" />
              <button type="button" className="sm-tile-28" onClick={() => setItems([])} data-sm-tip="Cancel" aria-label="Cancel">
                <SfIcon name="xmark" pt={12.5} />
              </button>
              <span style={{ position: 'relative', display: 'inline-flex' }}>
                <button type="button" className="sm-tile-28" onClick={() => setExportOpen((o) => !o)} data-sm-tip={t(lang, '保存', 'Save')} aria-label={t(lang, '保存', 'Save')}>
                  <CustomIcon name="save_tray" size={14.5} />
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
              <button type="button" className="sm-tile-28" onClick={() => emitToast(t(lang, '已复制编辑后的长图', 'Copied annotated long image'))} data-sm-tip="Copy" aria-label="Copy">
                <CustomIcon name="copy_squares" size={14.5} />
              </button>
              <button type="button" className="sm-tile-30-cta" onClick={() => emitToast(t(lang, '已完成编辑并复制', 'Completed edit'))} data-sm-tip="Complete" aria-label="Complete">
                <SfIcon name="checkmark" pt={12.5} />
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Stage 3: 920×620 Split Studio (Tick-Marked 28px Top/Left Rulers + 3 Directions incl. Grid + Exact px/% + 50px Text-Only Footer) */}
      {stage === 'studio_split' && (() => {
        const effectiveTiles = splitDir === 'grid' ? gridRows * gridCols : splitPieces;
        return (
        <div style={{ flex: 1, minHeight: 0, display: 'flex', flexDirection: 'column' }}>
          <div style={{ flex: 1, minHeight: 0, display: 'flex' }}>
            <div style={{ flex: 1, display: 'flex', flexDirection: 'column', position: 'relative', background: 'var(--sm-bg-pane-alt)' }}>
              {/* Tick-Marked 28px Top Pixel Ruler */}
              <div className="tabular" style={{ height: 28, paddingLeft: 28, borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'flex-end', justifyContent: 'space-around', fontFamily: 'var(--font-mono)', fontSize: 9, color: 'var(--sm-text-tertiary)', position: 'relative' }}>
                {[0, 0.25, 0.5, 0.75, 1].map((f) => (
                  <span key={f} style={{ display: 'inline-flex', flexDirection: 'column', alignItems: 'center', gap: 2 }}>
                    <span>{Math.round(totalW * f)}</span>
                    <i style={{ width: 1, height: 6, background: 'var(--sm-border-strong)' }} />
                  </span>
                ))}
              </div>
              <div style={{ flex: 1, display: 'flex', minHeight: 0, position: 'relative' }}>
                {/* Tick-Marked 28px Left Pixel Ruler */}
                <div className="tabular" style={{ width: 28, borderRight: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', alignItems: 'flex-end', justifyContent: 'space-around', fontFamily: 'var(--font-mono)', fontSize: 8.5, color: 'var(--sm-text-tertiary)' }}>
                  {[0, 1 / 3, 2 / 3, 1].map((f, i) => (
                    <span key={i} style={{ display: 'inline-flex', alignItems: 'center', gap: 2 }}>
                      <span>{Math.round(totalH * f)}</span>
                      <i style={{ width: 5, height: 1, background: 'var(--sm-border-strong)' }} />
                    </span>
                  ))}
                </div>
                <div style={{ flex: 1, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', padding: '14px 16px 52px', overflowY: 'auto' }}>
                  {splitDir === 'grid' ? (
                    <div
                      data-testid="split-grid-preview"
                      style={{
                        width: 260,
                        height: 340,
                        borderRadius: 6,
                        background: 'var(--sm-card-surface)',
                        border: '1px solid var(--sm-border-card)',
                        overflow: 'hidden',
                        display: 'grid',
                        gridTemplateRows: `repeat(${gridRows}, 1fr)`,
                        gridTemplateColumns: `repeat(${gridCols}, 1fr)`,
                      }}
                    >
                      {Array.from({ length: gridRows * gridCols }, (_, idx) => (
                        <div
                          key={idx}
                          style={{
                            borderRight: (idx + 1) % gridCols !== 0 ? '1.5px dashed var(--sm-accent)' : 'none',
                            borderBottom: idx < (gridRows - 1) * gridCols ? '1.5px dashed var(--sm-accent)' : 'none',
                            padding: 7,
                          }}
                        >
                          <span className="tabular" style={{ width: 22, height: 22, borderRadius: 5, background: 'rgba(0,0,0,0.62)', color: '#fff', fontFamily: 'var(--font-mono)', fontSize: 11.5, fontWeight: 600, display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}>
                            {idx + 1}
                          </span>
                        </div>
                      ))}
                    </div>
                  ) : (
                    <div style={{ width: 260, height: 340, borderRadius: 6, background: 'var(--sm-card-surface)', border: '1px solid var(--sm-border-card)', overflow: 'hidden', display: 'flex', flexDirection: splitDir === 'vertical' ? 'column' : 'row' }}>
                      {Array.from({ length: Math.max(1, splitPieces) }, (_, idx) => (
                        <div
                          key={idx}
                          style={{
                            flex: 1,
                            position: 'relative',
                            borderBottom: splitDir === 'vertical' && idx < splitPieces - 1 ? '1.5px dashed var(--sm-accent)' : 'none',
                            borderRight: splitDir === 'horizontal' && idx < splitPieces - 1 ? '1.5px dashed var(--sm-accent)' : 'none',
                            display: 'flex',
                            alignItems: 'flex-start',
                            padding: 7,
                          }}
                        >
                          <span className="tabular" style={{ width: 22, height: 22, borderRadius: 5, background: 'rgba(0,0,0,0.62)', color: '#fff', fontFamily: 'var(--font-mono)', fontSize: 11.5, fontWeight: 600, display: 'inline-flex', alignItems: 'center', justifyContent: 'center' }}>
                            {idx + 1}
                          </span>
                        </div>
                      ))}
                    </div>
                  )}
                  <div className="tabular" style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-secondary)', marginTop: 8 }}>
                    {splitDir === 'grid'
                      ? t(lang, `网格切割：${gridRows} 行 × ${gridCols} 列`, `Grid Split: ${gridRows} × ${gridCols}`)
                      : t(lang, `切割线 y = [${splitCuts.join(', ')}]`, `Cut lines y = [${splitCuts.join(', ')}]`)}
                  </div>
                </div>
                {/* 4-Button Floating Bottom Split Capsule */}
                <div className="sm-floating-bar" style={{ position: 'absolute', bottom: 14, left: '50%', transform: 'translateX(-50%)', height: 36, padding: '5px 8px', borderRadius: 10, gap: 4 }}>
                  <button type="button" className="sm-btn-26" onClick={() => setSplitPieces((p) => Math.max(1, p - 1))}><SfIcon name="arrow.uturn.backward" pt={12} /></button>
                  <button type="button" className="sm-btn-26" onClick={() => setSplitPieces((p) => Math.min(32, p + 1))}><SfIcon name="arrow.uturn.forward" pt={12} /></button>
                  <button type="button" className="sm-btn-26" onClick={() => setZoom('fit')}><SfIcon name="arrow.up.left.and.arrow.down.right" pt={12} /></button>
                  <button type="button" className="sm-btn-26" onClick={() => { setSplitPieces(3); setGridRows(2); setGridCols(2); setOverlapPx(0); }}><SfIcon name="arrow.clockwise" pt={12} /></button>
                </div>
              </div>
            </div>

            {/* 280px Split Inspector (3 Directions incl. Grid + 3 Modes incl. Exact px/%) */}
            <div style={{ width: 280, borderLeft: '1px solid var(--sm-border-subtle)', padding: 18, display: 'flex', flexDirection: 'column', gap: 14, flexShrink: 0, overflowY: 'auto' }}>
              <div>
                <div style={{ fontSize: 12.2, fontWeight: 600, marginBottom: 7 }}>{t(lang, '分割方向', 'Split Direction')}</div>
                <div className="sm-seg-clean" style={{ width: '100%', borderRadius: 8 }}>
                  <button type="button" className={`sm-seg-clean-btn ${splitDir === 'vertical' ? 'is-active' : ''}`} style={{ flex: 1, height: 28, borderRadius: 6, padding: '0 4px' }} onClick={() => setSplitDir('vertical')}>
                    {t(lang, '垂直', 'Vertical')}
                  </button>
                  <button type="button" className={`sm-seg-clean-btn ${splitDir === 'horizontal' ? 'is-active' : ''}`} style={{ flex: 1, height: 28, borderRadius: 6, padding: '0 4px' }} onClick={() => setSplitDir('horizontal')}>
                    {t(lang, '水平', 'Horizontal')}
                  </button>
                  <button type="button" className={`sm-seg-clean-btn ${splitDir === 'grid' ? 'is-active' : ''}`} style={{ flex: 1, height: 28, borderRadius: 6, padding: '0 4px' }} onClick={() => setSplitDir('grid')}>
                    {t(lang, '网格', 'Grid')}
                  </button>
                </div>
              </div>

              {splitDir === 'grid' ? (
                <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 10 }}>
                  <div>
                    <div style={{ fontSize: 12, fontWeight: 600, marginBottom: 6 }}>{t(lang, '行数', 'Rows')}</div>
                    <ThemedNumberInput
                      min={1}
                      max={8}
                      ariaLabel="grid-rows"
                      value={gridRows}
                      onChange={setGridRows}
                    />
                  </div>
                  <div>
                    <div style={{ fontSize: 12, fontWeight: 600, marginBottom: 6 }}>{t(lang, '列数', 'Columns')}</div>
                    <ThemedNumberInput
                      min={1}
                      max={8}
                      ariaLabel="grid-cols"
                      value={gridCols}
                      onChange={setGridCols}
                    />
                  </div>
                </div>
              ) : (
                <>
                  <div>
                    <div style={{ fontSize: 12.2, fontWeight: 600, marginBottom: 7 }}>{t(lang, '分割模式', 'Split Mode')}</div>
                    <div className="sm-seg-clean" style={{ width: '100%', borderRadius: 8 }}>
                      <button type="button" className={`sm-seg-clean-btn ${splitMode === 'smart' ? 'is-active' : ''}`} style={{ flex: 1, height: 28, borderRadius: 6, padding: '0 4px' }} onClick={() => setSplitMode('smart')}>
                        {t(lang, '智能分割', 'Smart')}
                      </button>
                      <button type="button" className={`sm-seg-clean-btn ${splitMode === 'equal' ? 'is-active' : ''}`} style={{ flex: 1, height: 28, borderRadius: 6, padding: '0 4px' }} onClick={() => setSplitMode('equal')}>
                        {t(lang, '均等分割', 'Equal')}
                      </button>
                      <button type="button" className={`sm-seg-clean-btn ${splitMode === 'exact' ? 'is-active' : ''}`} style={{ flex: 1, height: 28, borderRadius: 6, padding: '0 4px' }} onClick={() => setSplitMode('exact')}>
                        {t(lang, '精确分割', 'Exact')}
                      </button>
                    </div>
                  </div>
                  {splitMode === 'exact' && (
                    <div style={{ display: 'flex', flexDirection: 'column', gap: 8 }}>
                      <div className="sm-seg-clean" style={{ width: '100%', borderRadius: 8 }}>
                        <button type="button" className={`sm-seg-clean-btn ${exactUnit === 'px' ? 'is-active' : ''}`} style={{ flex: 1, height: 26, borderRadius: 6 }} onClick={() => setExactUnit('px')}>
                          {t(lang, '像素 (px)', 'Pixels (px)')}
                        </button>
                        <button type="button" className={`sm-seg-clean-btn ${exactUnit === 'percent' ? 'is-active' : ''}`} style={{ flex: 1, height: 26, borderRadius: 6 }} onClick={() => setExactUnit('percent')}>
                          {t(lang, '百分比 (%)', 'Percent (%)')}
                        </button>
                      </div>
                      <ThemedNumberInput
                        min={exactUnit === 'px' ? 100 : 5}
                        max={exactUnit === 'px' ? 10000 : 100}
                        step={exactUnit === 'px' ? 50 : 5}
                        ariaLabel="exact-step"
                        value={exactStep}
                        onChange={setExactStep}
                      />
                    </div>
                  )}
                  <div>
                    <div style={{ fontSize: 12.2, fontWeight: 600, marginBottom: 6 }}>{t(lang, '分割张数', 'Split Count')}</div>
                    <ThemedNumberInput
                      min={1}
                      max={32}
                      height={32}
                      ariaLabel="split-pieces"
                      value={splitPieces}
                      onChange={setSplitPieces}
                    />
                  </div>
                </>
              )}

              <div>
                <div style={{ fontSize: 12.2, fontWeight: 600, marginBottom: 6 }}>{t(lang, '重叠边距（像素）', 'Overlap (px)')}</div>
                <ThemedNumberInput
                  min={0}
                  max={500}
                  step={10}
                  height={32}
                  ariaLabel="overlap-px"
                  value={overlapPx}
                  onChange={setOverlapPx}
                />
              </div>
              <div style={{ marginTop: 'auto', fontSize: 11, color: 'var(--sm-text-secondary)', lineHeight: 1.45 }}>
                {t(lang, '提示：可直接拖动左侧画布中的虚线微调每处分割位置。', 'Tip: Drag dashed cut lines on the canvas to fine-tune splits.')}
              </div>
            </div>
          </div>

          {/* 50px Pure Text-Only Footer Bar (Blueprint-1 exact: zero phantom icons) */}
          <div style={{ height: 50, padding: '0 16px', borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-chrome-tint)', display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
            <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 12, color: 'var(--sm-text-secondary)' }}>
              {totalW} × {totalH} {t(lang, `像素 · 共 ${effectiveTiles} 张图像`, `px · ${effectiveTiles} tiles`)}
            </span>
            <div style={{ display: 'flex', gap: 10 }}>
              <button type="button" className="sm-secondary-btn" style={{ height: 30, fontSize: 12.2 }} onClick={() => setStage('studio_edit')}>
                {t(lang, '取消', 'Cancel')}
              </button>
              <button type="button" className="sm-secondary-btn" style={{ height: 30, fontSize: 12.2 }} onClick={() => emitToast(t(lang, `已拼接导出 ${effectiveTiles} 页 PDF`, `Exported ${effectiveTiles}-page PDF`))}>
                {t(lang, '拼接为 PDF', 'Export PDF')}
              </button>
              <button type="button" className="sm-primary-btn" style={{ height: 30, fontSize: 12.2 }} onClick={() => emitToast(t(lang, `已批量保存 ${effectiveTiles} 张切片`, `Saved ${effectiveTiles} split images`))}>
                {t(lang, '全部保存', 'Save All')}
              </button>
            </div>
          </div>
        </div>
        );
      })()}
    </div>
  );
};
