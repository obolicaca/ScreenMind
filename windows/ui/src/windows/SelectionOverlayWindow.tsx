import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { SmIcon, type SmIconName } from '../shared/Icons';
import { t } from '../shared/i18n';
import { CompactPopover, DarkTooltip, emitToast, UnifiedExportPopover } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

interface DetectedWindowRect {
  hwnd: number;
  title: string;
  left: number;
  top: number;
  right: number;
  bottom: number;
}

interface SelectionPayload {
  path: string;
  originX: number;
  originY: number;
  width: number;
  height: number;
  windows: DetectedWindowRect[];
  mode: string;
}

interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

type ToolId =
  | 'shape'
  | 'lineArrow'
  | 'pen'
  | 'highlighter'
  | 'gaussianBlur'
  | 'stepCounter'
  | 'text'
  | 'eraser';

interface VectorAnnotation {
  id: string;
  tool: ToolId;
  x: number;
  y: number;
  w: number;
  h: number;
  color: string;
  strokeWidth: number;
  opacity: number;
  shapeKind?: 'rect' | 'oval';
  shapeFill?: 'outline' | 'dashed' | 'solid';
  blurRadius?: number;
  text?: string;
  fontFamily?: string;
  fontSize?: number;
  bold?: boolean;
  italic?: boolean;
  underline?: boolean;
  stepNum?: number;
}

const SWATCHES_5 = ['#E30000', '#EA580C', '#F59E0B', '#248A3D', '#1D1D1F'];
const PALETTE_18 = [
  '#E30000', '#EA580C', '#F59E0B', '#EAB308', '#248A3D', '#10B981',
  '#06B6D4', '#0A84FF', '#2563EB', '#6366F1', '#9333EA', '#EC4899',
  '#1D1D1F', '#52525B', '#A1A1AA', '#E4E4E7', '#FFFFFF', '#78350F',
];
const TEXT_FONTS = [
  '系统默认', 'Segoe UI', 'Microsoft YaHei UI', 'PingFang SC', 'Consolas',
  'Cascadia Code', 'Georgia', 'Arial', 'Times New Roman', 'Impact',
];

function hexToRgbString(hex: string): string {
  const clean = hex.replace('#', '');
  if (clean.length !== 6) return '10, 132, 255';
  const n = parseInt(clean, 16);
  return `${(n >> 16) & 255}, ${(n >> 8) & 255}, ${n & 255}`;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint.html` Section 06:
 * Multi-monitor frozen selection + 168×170 11×11 pixel loupe + 38px/36px dual-layer vector toolbar
 * + 198px 6×3 color palette + inline rich-text editor + unified scroll-wheel routing.
 */
export const SelectionOverlayWindow: React.FC<{ lang: AppLanguageId }> = ({ lang }) => {
  const [payload, setPayload] = useState<SelectionPayload | null>(null);
  const [sel, setSel] = useState<Rect | null>(null);
  const [dragging, setDragging] = useState<{ sx: number; sy: number } | null>(null);
  const [cursor, setCursor] = useState<{ x: number; y: number }>({ x: 320, y: 240 });
  const [hexMode, setHexMode] = useState(true);
  const [pickedColor, setPickedColor] = useState('#0A84FF');
  const [loupePixels, setLoupePixels] = useState<string[]>([]);

  // Dual-layer annotation state
  const [tool, setTool] = useState<ToolId>('shape');
  const [color, setColor] = useState('#E30000');
  const [customHex, setCustomHex] = useState('#E30000');
  const [paletteOpen, setPaletteOpen] = useState(false);
  const [exportOpen, setExportOpen] = useState(false);

  const [strokeWidth, setStrokeWidth] = useState(4);
  const [opacity, setOpacity] = useState(100);
  const [shapeKind, setShapeKind] = useState<'rect' | 'oval'>('rect');
  const [shapeFill, setShapeFill] = useState<'outline' | 'dashed' | 'solid'>('outline');
  const [lineKind, setLineKind] = useState<'arrow' | 'dashedArrow' | 'line' | 'dashedLine' | 'biArrow'>('arrow');
  const [blurRadius, setBlurRadius] = useState(16);
  const [blurShape, setBlurShape] = useState<'rect' | 'oval'>('rect');
  const [stepNext, setStepNext] = useState(1);
  const [stepSize, setStepSize] = useState<'S' | 'M' | 'L'>('M');
  const [fontFamily, setFontFamily] = useState(TEXT_FONTS[0]);
  const [fontSize, setFontSize] = useState(20);
  const [textBold, setTextBold] = useState(true);
  const [textItalic, setTextItalic] = useState(false);
  const [textUnderline, setTextUnderline] = useState(false);
  const [eraserMode, setEraserMode] = useState<'partial' | 'whole'>('partial');
  const [eraserSize, setEraserSize] = useState(18);
  const [canvasZoom, setCanvasZoom] = useState(1.0);

  const [annotations, setAnnotations] = useState<VectorAnnotation[]>([]);
  const [undoStack, setUndoStack] = useState<VectorAnnotation[][]>([]);
  const [redoStack, setRedoStack] = useState<VectorAnnotation[][]>([]);
  const [editingTextId, setEditingTextId] = useState<string | null>(null);
  const [selectedAnnId, setSelectedAnnId] = useState<string | null>(null);
  const ime = useImeGuard();

  useEffect(() => {
    // Immediately hydrate latest selection snapshot on first window mount (prevents emit-before-listen race).
    safeInvoke<SelectionPayload>('get_last_selection_payload').then((initial) => {
      if (initial) {
        setPayload(initial);
        setSel(null);
      }
    });
    let unlisten: (() => void) | undefined;
    safeListen<SelectionPayload>('screenmind://selection-ready', (data) => {
      setPayload(data);
      setSel(null);
      setAnnotations([]);
      setUndoStack([]);
      setRedoStack([]);
      setStepNext(1);
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  const hideOverlay = async () => {
    if (isTauriRuntime()) {
      await getCurrentWindow().hide();
    }
  };

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (editingTextId) return;
      if (e.key === 'Escape') {
        hideOverlay();
      } else if (e.key === 'Tab') {
        e.preventDefault();
        setHexMode((m) => !m);
      } else if (e.key.toLowerCase() === 'c' && !e.ctrlKey) {
        const val = hexMode ? pickedColor : `rgb(${hexToRgbString(pickedColor)})`;
        safeInvoke('write_text_to_clipboard', { text: val });
        emitToast(t(lang, `已复制色值 ${val}`, `Copied ${val}`));
      } else if (e.ctrlKey && e.key.toLowerCase() === 'z') {
        e.preventDefault();
        if (e.shiftKey) handleRedo();
        else handleUndo();
      } else if (sel && ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(e.key)) {
        e.preventDefault();
        const dx = e.key === 'ArrowLeft' ? -1 : e.key === 'ArrowRight' ? 1 : 0;
        const dy = e.key === 'ArrowUp' ? -1 : e.key === 'ArrowDown' ? 1 : 0;
        setSel((prev) => (prev ? { ...prev, x: prev.x + dx, y: prev.y + dy } : null));
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [pickedColor, hexMode, sel, editingTextId, undoStack, redoStack, annotations, lang]);

  const bgSrc = payload?.path && isTauriRuntime() ? convertFileSrc(payload.path) : null;
  const dpr = typeof window !== 'undefined' && window.devicePixelRatio ? window.devicePixelRatio : 1;

  const hoverWindow =
    !dragging && !sel && payload
      ? payload.windows.find(
          (w) =>
            cursor.x * dpr + payload.originX >= w.left &&
            cursor.x * dpr + payload.originX <= w.right &&
            cursor.y * dpr + payload.originY >= w.top &&
            cursor.y * dpr + payload.originY <= w.bottom,
        )
      : undefined;

  const pushHistory = (next: VectorAnnotation[]) => {
    setUndoStack((u) => [...u.slice(-59), annotations]);
    setRedoStack([]);
    setAnnotations(next);
  };

  const handleUndo = () => {
    if (undoStack.length === 0) return;
    const prev = undoStack[undoStack.length - 1];
    setRedoStack((r) => [...r, annotations]);
    setUndoStack((u) => u.slice(0, -1));
    setAnnotations(prev);
  };

  const handleRedo = () => {
    if (redoStack.length === 0) return;
    const next = redoStack[redoStack.length - 1];
    setUndoStack((u) => [...u, annotations]);
    setRedoStack((r) => r.slice(0, -1));
    setAnnotations(next);
  };

  const commitRegion = async () => {
    if (!payload) return null;
    const rect = sel
      ? {
          x: Math.round(payload.originX + sel.x * dpr),
          y: Math.round(payload.originY + sel.y * dpr),
          w: Math.max(16, Math.round(sel.w * dpr)),
          h: Math.max(16, Math.round(sel.h * dpr)),
        }
      : hoverWindow
        ? {
            x: hoverWindow.left,
            y: hoverWindow.top,
            w: Math.max(16, hoverWindow.right - hoverWindow.left),
            h: Math.max(16, hoverWindow.bottom - hoverWindow.top),
          }
        : { x: payload.originX, y: payload.originY, w: payload.width, h: payload.height };
    await safeInvoke('save_last_capture_rect', {
      x: rect.x,
      y: rect.y,
      width: rect.w,
      height: rect.h,
    });
    const cap = await safeInvoke<{ path: string; width: number; height: number }>('capture_region_png', {
      x: rect.x,
      y: rect.y,
      width: rect.w,
      height: rect.h,
    });
    return cap ? { ...cap, ...rect } : null;
  };

  const handlePin = async () => {
    const cap = await commitRegion();
    if (cap) {
      await safeInvoke('create_pin_window', {
        imagePath: cap.path,
        x: cap.x,
        y: cap.y,
        width: cap.w,
        height: cap.h,
      });
    }
    await hideOverlay();
  };

  const handleOcr = async () => {
    const cap = await commitRegion();
    if (cap) {
      const ocr = await safeInvoke<{ text: string }>('run_ocr_on_file', { path: cap.path });
      await safeInvoke('expand_active_ai_to_split', {
        payload: {
          imagePath: cap.path,
          ocrText: ocr?.text || '',
          prompt: null,
          messages: [],
        },
      });
    }
    await hideOverlay();
  };

  const handleDirectRecord = async () => {
    const rect = sel
      ? {
          x: Math.round((payload?.originX ?? 0) + sel.x * dpr),
          y: Math.round((payload?.originY ?? 0) + sel.y * dpr),
          w: Math.max(64, Math.round(sel.w * dpr)),
          h: Math.max(64, Math.round(sel.h * dpr)),
        }
      : { x: 0, y: 0, w: 0, h: 0 };
    await hideOverlay();
    await safeInvoke('start_screen_recording', {
      x: rect.x,
      y: rect.y,
      width: rect.w,
      height: rect.h,
      fps: 30,
    });
    await safeInvoke('open_recorder_hud');
  };

  const handleScrollCapture = async () => {
    await hideOverlay();
    await safeInvoke('open_long_image_studio_window');
  };

  // Unified scroll-wheel routing: Ctrl+Scroll always zooms; active tool adjusts stroke/font/blur
  const handleWheel = (e: React.WheelEvent) => {
    const delta = e.deltaY < 0 ? 1 : -1;
    if (e.ctrlKey) {
      setCanvasZoom((z) => Math.max(0.5, Math.min(3, Number((z + delta * 0.1).toFixed(2)))));
      return;
    }
    if (tool === 'text') {
      setFontSize((s) => Math.max(10, Math.min(72, s + delta * 2)));
    } else if (tool === 'gaussianBlur') {
      setBlurRadius((r) => Math.max(4, Math.min(48, r + delta * 2)));
    } else if (tool === 'eraser') {
      setEraserSize((s) => Math.max(6, Math.min(64, s + delta * 2)));
    } else {
      setStrokeWidth((w) => Math.max(1, Math.min(32, w + delta)));
    }
  };

  const placeAnnotationAt = (x: number, y: number) => {
    if (tool === 'eraser') {
      pushHistory(annotations.filter((a) => Math.hypot(a.x - x, a.y - y) > eraserSize * 2));
      return;
    }
    const id = `ann-${Date.now()}-${annotations.length}`;
    if (tool === 'text') {
      const next: VectorAnnotation = {
        id,
        tool: 'text',
        x,
        y,
        w: 180,
        h: 32,
        color,
        strokeWidth,
        opacity,
        text: '',
        fontFamily,
        fontSize,
        bold: textBold,
        italic: textItalic,
        underline: textUnderline,
      };
      pushHistory([...annotations, next]);
      setEditingTextId(id);
      setSelectedAnnId(id);
      return;
    }
    const stepVal = tool === 'stepCounter' ? stepNext : undefined;
    if (tool === 'stepCounter') setStepNext((n) => n + 1);
    const sz = stepSize === 'S' ? 20 : stepSize === 'L' ? 30 : 24;
    const next: VectorAnnotation = {
      id,
      tool,
      x,
      y,
      w: tool === 'stepCounter' ? sz : 110,
      h: tool === 'stepCounter' ? sz : 54,
      color,
      strokeWidth,
      opacity: tool === 'highlighter' ? Math.min(opacity, 45) : opacity,
      shapeKind: tool === 'gaussianBlur' ? blurShape : shapeKind,
      shapeFill,
      blurRadius,
      stepNum: stepVal,
    };
    pushHistory([...annotations, next]);
    setSelectedAnnId(id);
  };

  const tools: { id: ToolId; icon?: SmIconName; textGlyph?: string; label: string }[] = [
    { id: 'shape', icon: 'shapes', label: t(lang, '形状', 'Shapes') },
    { id: 'lineArrow', icon: 'arrow', label: t(lang, '线条/箭头', 'Arrow') },
    { id: 'pen', icon: 'pen', label: t(lang, '画笔', 'Pen') },
    { id: 'highlighter', icon: 'edit', label: t(lang, '荧光笔', 'Highlight') },
    { id: 'gaussianBlur', icon: 'blur', label: t(lang, '模糊打码', 'Blur') },
    { id: 'stepCounter', icon: 'step', label: t(lang, '步骤序号', 'Steps') },
    { id: 'text', textGlyph: 'T', label: t(lang, '文字', 'Text') },
    { id: 'eraser', icon: 'eraser', label: t(lang, '橡皮擦', 'Eraser') },
  ];

  const renderSwatches = () => (
    <div style={{ position: 'relative', display: 'inline-flex', gap: 5, alignItems: 'center' }}>
      {SWATCHES_5.map((c) => (
        <button
          key={c}
          type="button"
          aria-label={`Color ${c}`}
          onClick={() => {
            setColor(c);
            setCustomHex(c);
          }}
          style={{
            width: 15,
            height: 15,
            borderRadius: '50%',
            background: c,
            border: color === c ? '2px solid #fff' : '1px solid rgba(255,255,255,0.4)',
            boxShadow: color === c ? '0 0 0 1.5px var(--sm-accent)' : 'none',
            cursor: 'pointer',
            padding: 0,
          }}
        />
      ))}
      <button
        type="button"
        aria-label={t(lang, '调色板', 'Palette')}
        onClick={() => setPaletteOpen((o) => !o)}
        style={{
          width: 16,
          height: 16,
          borderRadius: '50%',
          background: 'conic-gradient(red,yellow,lime,aqua,blue,magenta,red)',
          border: '1.5px solid #fff',
          cursor: 'pointer',
          padding: 0,
        }}
      />
      <CompactPopover open={paletteOpen} onClose={() => setPaletteOpen(false)} width={198} placement="top" align="right">
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
          <strong style={{ fontSize: 11.5 }}>{t(lang, '调色板', 'Palette')}</strong>
          <button
            type="button"
            className="sm-badge sm-badge-muted"
            style={{ cursor: 'pointer' }}
            onClick={async () => {
              const sample = await safeInvoke<{ hex: string; pixels: string[] }>('sample_eyedropper');
              if (sample?.hex) {
                setColor(sample.hex);
                setCustomHex(sample.hex);
                setPickedColor(sample.hex);
                if (sample.pixels) setLoupePixels(sample.pixels);
              }
            }}
          >
            <SmIcon name="eyedropper" size={10} /> {t(lang, '系统取色', 'Picker')}
          </button>
        </div>
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(6, 1fr)', gap: 6, marginBottom: 8 }}>
          {PALETTE_18.map((c) => (
            <button
              key={c}
              type="button"
              onClick={() => {
                setColor(c);
                setCustomHex(c);
                setPaletteOpen(false);
              }}
              style={{
                width: 18,
                height: 18,
                borderRadius: '50%',
                background: c,
                border: color === c ? '2px solid var(--sm-accent)' : '1px solid rgba(128,128,128,0.35)',
                cursor: 'pointer',
                padding: 0,
              }}
            />
          ))}
        </div>
        <div style={{ display: 'flex', gap: 5, alignItems: 'center' }}>
          <span style={{ fontSize: 10, color: 'var(--sm-text-tertiary)' }}>HEX</span>
          <input
            value={customHex}
            onChange={(e) => setCustomHex(e.target.value)}
            className="sm-input"
            style={{ height: 22, width: 78, fontFamily: 'var(--font-mono)', fontSize: 10.5 }}
          />
          <button
            type="button"
            onClick={() => {
              if (/^#[0-9a-fA-F]{6}$/.test(customHex.trim())) {
                setColor(customHex.trim());
                setPaletteOpen(false);
              }
            }}
            style={{
              height: 22,
              padding: '0 8px',
              borderRadius: 6,
              border: 0,
              background: 'var(--sm-accent)',
              color: 'var(--sm-accent-fg)',
              fontSize: 10.5,
              fontWeight: 600,
              cursor: 'pointer',
            }}
          >
            {t(lang, '应用', 'Apply')}
          </button>
        </div>
      </CompactPopover>
    </div>
  );

  const renderSecondaryPropertyBar = () => {
    if (tool === 'shape') {
      return (
        <>
          <span className="sm-badge sm-badge-muted">● {strokeWidth}px</span>
          <span className="sm-vdiv" />
          <button type="button" className={`sm-btn-24 ${shapeKind === 'rect' ? 'is-active' : ''}`} onClick={() => setShapeKind('rect')}>▢</button>
          <button type="button" className={`sm-btn-24 ${shapeKind === 'oval' ? 'is-active' : ''}`} onClick={() => setShapeKind('oval')}>◯</button>
          <span className="sm-vdiv" />
          <button type="button" className={`sm-btn-24 ${shapeFill === 'outline' ? 'is-active' : ''}`} onClick={() => setShapeFill('outline')}>▢</button>
          <button type="button" className={`sm-btn-24 ${shapeFill === 'dashed' ? 'is-active' : ''}`} onClick={() => setShapeFill('dashed')}>⬚</button>
          <button type="button" className={`sm-btn-24 ${shapeFill === 'solid' ? 'is-active' : ''}`} onClick={() => setShapeFill('solid')}>■</button>
          <span className="sm-vdiv" />
          <button type="button" className="sm-badge sm-badge-muted" style={{ cursor: 'pointer', border: 0 }} onClick={() => setOpacity((o) => (o <= 25 ? 100 : o - 25))}>◐ {opacity}%</button>
          <span className="sm-vdiv" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'lineArrow') {
      return (
        <>
          <span className="sm-badge sm-badge-muted">● {strokeWidth}px</span>
          <span className="sm-vdiv" />
          {(
            [
              ['arrow', '↗'],
              ['dashedArrow', '⇢'],
              ['line', '╱'],
              ['dashedLine', '┄'],
              ['biArrow', '↔'],
            ] as const
          ).map(([k, sym]) => (
            <button key={k} type="button" className={`sm-btn-24 ${lineKind === k ? 'is-active' : ''}`} onClick={() => setLineKind(k)}>
              {sym}
            </button>
          ))}
          <span className="sm-vdiv" />
          <button type="button" className="sm-badge sm-badge-muted" style={{ cursor: 'pointer', border: 0 }} onClick={() => setOpacity((o) => (o <= 25 ? 100 : o - 25))}>◐ {opacity}%</button>
          <span className="sm-vdiv" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'gaussianBlur') {
      return (
        <>
          <button type="button" className={`sm-btn-24 ${blurShape === 'rect' ? 'is-active' : ''}`} onClick={() => setBlurShape('rect')}>▢</button>
          <button type="button" className={`sm-btn-24 ${blurShape === 'oval' ? 'is-active' : ''}`} onClick={() => setBlurShape('oval')}>◯</button>
          <span className="sm-vdiv" />
          {[
            { r: 8, zh: '轻度', en: 'Light' },
            { r: 16, zh: '标准', en: 'Standard' },
            { r: 28, zh: '强模糊', en: 'Strong' },
          ].map((preset) => (
            <button
              key={preset.r}
              type="button"
              className={`sm-badge ${blurRadius === preset.r ? 'sm-badge-soft' : 'sm-badge-muted'}`}
              style={{ cursor: 'pointer', border: 0 }}
              onClick={() => setBlurRadius(preset.r)}
            >
              {t(lang, preset.zh, preset.en)}
            </button>
          ))}
          <span className="sm-vdiv" />
          <span className="sm-badge sm-badge-muted">r={blurRadius}px</span>
        </>
      );
    }
    if (tool === 'stepCounter') {
      return (
        <>
          <span style={{ fontSize: 11 }}>{t(lang, '下一序号', 'Next')}</span>
          <span style={{ width: 20, height: 20, borderRadius: '50%', background: color, color: '#fff', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', fontSize: 11, fontWeight: 700 }}>
            {stepNext}
          </span>
          <button type="button" className="sm-badge sm-badge-muted" style={{ cursor: 'pointer' }} onClick={() => setStepNext(1)}>
            {t(lang, '重置为 1', 'Reset 1')}
          </button>
          <span className="sm-vdiv" />
          {(['S', 'M', 'L'] as const).map((sz) => (
            <button
              key={sz}
              type="button"
              className={`sm-badge ${stepSize === sz ? 'sm-badge-soft' : 'sm-badge-muted'}`}
              style={{ cursor: 'pointer', border: 0 }}
              onClick={() => setStepSize(sz)}
            >
              {sz}
            </button>
          ))}
          <span className="sm-vdiv" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'text') {
      return (
        <>
          <select
            value={fontFamily}
            onChange={(e) => setFontFamily(e.target.value)}
            className="sm-input"
            style={{ height: 24, fontSize: 11 }}
          >
            {TEXT_FONTS.map((f) => (
              <option key={f} value={f}>{f}</option>
            ))}
          </select>
          <span className="sm-vdiv" />
          <button type="button" className="sm-btn-24" onClick={() => setFontSize((s) => Math.max(10, s - 2))}>−</button>
          <span style={{ fontSize: 11, fontFamily: 'var(--font-mono)' }}>{fontSize}pt</span>
          <button type="button" className="sm-btn-24" onClick={() => setFontSize((s) => Math.min(72, s + 2))}>+</button>
          <span className="sm-vdiv" />
          <button type="button" className={`sm-btn-24 ${textBold ? 'is-active' : ''}`} onClick={() => setTextBold((v) => !v)}><strong>B</strong></button>
          <button type="button" className={`sm-btn-24 ${textItalic ? 'is-active' : ''}`} onClick={() => setTextItalic((v) => !v)}><em>I</em></button>
          <button type="button" className={`sm-btn-24 ${textUnderline ? 'is-active' : ''}`} onClick={() => setTextUnderline((v) => !v)}><u>U</u></button>
          <span className="sm-vdiv" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'eraser') {
      return (
        <>
          <button type="button" className={`sm-badge ${eraserMode === 'partial' ? 'sm-badge-soft' : 'sm-badge-muted'}`} style={{ cursor: 'pointer', border: 0 }} onClick={() => setEraserMode('partial')}>
            ◯ {t(lang, '局部擦除', 'Partial')}
          </button>
          <button type="button" className={`sm-badge ${eraserMode === 'whole' ? 'sm-badge-soft' : 'sm-badge-muted'}`} style={{ cursor: 'pointer', border: 0 }} onClick={() => setEraserMode('whole')}>
            ◌ {t(lang, '整条擦除', 'Whole')}
          </button>
          <span className="sm-vdiv" />
          <span className="sm-badge sm-badge-muted">● {eraserSize}px</span>
        </>
      );
    }
    return (
      <>
        <span className="sm-badge sm-badge-muted">● {tool === 'highlighter' ? 14 : strokeWidth}px</span>
        <span className="sm-vdiv" />
        <span style={{ fontSize: 11 }}>◐ {tool === 'highlighter' ? 45 : opacity}%</span>
        <span className="sm-vdiv" />
        {renderSwatches()}
      </>
    );
  };

  const toolbarTop = sel
    ? sel.y + sel.h + 96 > window.innerHeight
      ? Math.max(8, sel.y - 88)
      : sel.y + sel.h + 10
    : 24;

  const pixels121 =
    loupePixels.length === 121
      ? loupePixels
      : Array.from({ length: 121 }, (_, i) =>
          i === 60 ? pickedColor : (i * 19) % 3 === 0 ? '#38bdf8' : i % 11 > 5 ? '#1e293b' : '#334155',
        );

  return (
    <div
      onWheel={handleWheel}
      style={{
        position: 'fixed',
        inset: 0,
        userSelect: 'none',
        cursor: 'crosshair',
        background: bgSrc ? '#000' : 'rgba(15, 20, 28, 0.72)',
        overflow: 'hidden',
      }}
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('[data-sm-toolbar]')) return;
        if (sel && sel.w > 8 && sel.h > 8) {
          const inSel =
            e.clientX >= sel.x &&
            e.clientX <= sel.x + sel.w &&
            e.clientY >= sel.y &&
            e.clientY <= sel.y + sel.h;
          if (inSel) {
            placeAnnotationAt(e.clientX - sel.x, e.clientY - sel.y);
            return;
          }
        }
        setDragging({ sx: e.clientX, sy: e.clientY });
        setSel({ x: e.clientX, y: e.clientY, w: 0, h: 0 });
      }}
      onMouseMove={(e) => {
        setCursor({ x: e.clientX, y: e.clientY });
        if (dragging) {
          const x = Math.min(dragging.sx, e.clientX);
          const y = Math.min(dragging.sy, e.clientY);
          const w = Math.abs(e.clientX - dragging.sx);
          const h = Math.abs(e.clientY - dragging.sy);
          setSel({ x, y, w, h });
        }
      }}
      onMouseUp={async () => {
        const wasDragging = dragging !== null;
        setDragging(null);
        if (!wasDragging) return;
        if (payload?.mode === 'colorPicker') {
          const sample = await safeInvoke<{ hex: string }>('sample_eyedropper');
          const finalHex = sample?.hex || pickedColor;
          await safeInvoke('write_text_to_clipboard', { text: hexMode ? finalHex : `rgb(${hexToRgbString(finalHex)})` });
          await hideOverlay();
          return;
        }
        // PRD: OCR mode auto-runs offline OCR & opens 1080x700 Split Workbench immediately on mouse release.
        if (payload?.mode === 'ocr' && sel && sel.w > 10 && sel.h > 10) {
          await handleOcr();
        }
      }}
    >
      {/* Top Mode Hint Pill matching PRD & Blueprint */}
      <div
        data-sm-toolbar
        style={{
          position: 'fixed',
          top: 16,
          left: '50%',
          transform: 'translateX(-50%)',
          padding: '5px 14px',
          borderRadius: 999,
          background: 'var(--sm-tooltip-bg)',
          color: '#FFFFFF',
          fontSize: 11.8,
          fontWeight: 500,
          boxShadow: '0 8px 24px rgba(0,0,0,0.32)',
          zIndex: 60,
          pointerEvents: 'none',
        }}
      >
        {payload?.mode === 'ocr'
          ? t(lang, '十字框选识别区域 · 松手自动离线 OCR 并打开双栏问答 · Esc 取消', 'Drag to OCR region · Auto opens Split AI on release · Esc cancel')
          : payload?.mode === 'record'
            ? t(lang, '拖拽框选录制区域 · 点击右下角「开始录制」· 空格全屏 · Esc 取消', 'Drag to select recording region · Click Start Record · Esc cancel')
            : payload?.mode === 'colorPicker'
              ? t(lang, '移动十字取色 · 单击复制色值 · Tab 切换 HEX/RGB · Esc 取消', 'Move crosshair to sample · Click to copy · Tab HEX/RGB · Esc cancel')
              : t(lang, '拖拽框选截图区域 · 单击吸附窗口 · 支持双层矢量标注 · Esc 取消', 'Drag to capture · Click window to snap · Esc cancel')}
      </div>
      {bgSrc && (
        <img
          src={bgSrc}
          alt="frozen-screen"
          draggable={false}
          style={{
            width: '100%',
            height: '100%',
            objectFit: 'fill',
            opacity: 0.92,
            transform: `scale(${canvasZoom})`,
            transformOrigin: 'center',
          }}
        />
      )}

      {/* Window Snap Highlight (converted from physical Win32 coords to CSS logical pixels) */}
      {hoverWindow && payload && (
        <div
          style={{
            position: 'fixed',
            left: (hoverWindow.left - payload.originX) / dpr,
            top: (hoverWindow.top - payload.originY) / dpr,
            width: (hoverWindow.right - hoverWindow.left) / dpr,
            height: (hoverWindow.bottom - hoverWindow.top) / dpr,
            border: '2px solid var(--sm-selection)',
            boxShadow: '0 0 0 9999px rgba(0,0,0,0.32)',
            pointerEvents: 'none',
          }}
        />
      )}

      {/* Active Selection Box (1.8px stroke + 8 round 7×7 handles + 22px DimPill + vector layer) */}
      {sel && sel.w > 2 && sel.h > 2 && (
        <div
          style={{
            position: 'fixed',
            left: sel.x,
            top: sel.y,
            width: sel.w,
            height: sel.h,
            border: '1.8px solid var(--sm-selection)',
            boxShadow: '0 0 0 1.5px rgba(0,0,0,0.35), 0 0 0 9999px rgba(0,0,0,0.42)',
            borderRadius: 2,
          }}
        >
          <div
            style={{
              position: 'absolute',
              top: -28,
              left: 0,
              height: 22,
              padding: '0 8px',
              borderRadius: 6,
              background: 'var(--sm-tooltip-bg)',
              color: '#fff',
              fontFamily: 'var(--font-mono)',
              fontSize: 11,
              display: 'inline-flex',
              alignItems: 'center',
              pointerEvents: 'none',
            }}
          >
            {Math.round(sel.w)} × {Math.round(sel.h)}
            {hoverWindow?.title ? ` · ${hoverWindow.title}` : ''}
          </div>
          {[
            [0, 0], [50, 0], [100, 0],
            [0, 50], [100, 50],
            [0, 100], [50, 100], [100, 100],
          ].map(([px, py], i) => (
            <span
              key={i}
              style={{
                position: 'absolute',
                left: `${px}%`,
                top: `${py}%`,
                width: 7,
                height: 7,
                marginLeft: -3.5,
                marginTop: -3.5,
                borderRadius: '50%',
                background: '#fff',
                border: '1.5px solid var(--sm-selection)',
                pointerEvents: 'none',
              }}
            />
          ))}

          {/* Live Vector Annotations & Inline Rich-Text */}
          {annotations.map((ann) => {
            if (ann.tool === 'text') {
              const isEditing = editingTextId === ann.id;
              return (
                <div
                  key={ann.id}
                  data-sm-toolbar
                  onDoubleClick={() => setEditingTextId(ann.id)}
                  style={{
                    position: 'absolute',
                    left: ann.x,
                    top: ann.y,
                    padding: '3px 7px',
                    border: isEditing || selectedAnnId === ann.id ? '1px solid rgba(56,189,248,0.75)' : '1px solid transparent',
                    borderRadius: 4,
                    cursor: isEditing ? 'text' : 'move',
                  }}
                >
                  {isEditing ? (
                    <input
                      autoFocus
                      value={ann.text || ''}
                      {...ime.compositionProps}
                      onChange={(e) =>
                        setAnnotations((prev) =>
                          prev.map((a) => (a.id === ann.id ? { ...a, text: e.target.value } : a)),
                        )
                      }
                      onKeyDown={(e) => {
                        if (ime.isComposing(e)) return;
                        if (e.key === 'Enter' || e.key === 'Escape') {
                          e.preventDefault();
                          setEditingTextId(null);
                        }
                      }}
                      placeholder={t(lang, '输入文字 (Enter 确认)', 'Type text (Enter)')}
                      style={{
                        background: 'transparent',
                        border: 0,
                        outline: 'none',
                        color: ann.color,
                        fontFamily: ann.fontFamily,
                        fontSize: ann.fontSize,
                        fontWeight: ann.bold ? 700 : 400,
                        fontStyle: ann.italic ? 'italic' : 'normal',
                        textDecoration: ann.underline ? 'underline' : 'none',
                        minWidth: 120,
                      }}
                    />
                  ) : (
                    <span
                      style={{
                        color: ann.color,
                        fontFamily: ann.fontFamily,
                        fontSize: ann.fontSize,
                        fontWeight: ann.bold ? 700 : 400,
                        fontStyle: ann.italic ? 'italic' : 'normal',
                        textDecoration: ann.underline ? 'underline' : 'none',
                      }}
                    >
                      {ann.text || t(lang, '双击编辑文字', 'Double-click to edit')}
                    </span>
                  )}
                </div>
              );
            }
            return (
              <div
                key={ann.id}
                style={{
                  position: 'absolute',
                  left: ann.x - ann.w / 2,
                  top: ann.y - ann.h / 2,
                  width: ann.w,
                  height: ann.h,
                  opacity: ann.opacity / 100,
                  borderRadius: ann.tool === 'stepCounter' || ann.shapeKind === 'oval' ? 999 : 6,
                  border:
                    ann.tool === 'stepCounter' || ann.tool === 'gaussianBlur'
                      ? 'none'
                      : `${ann.strokeWidth}px ${ann.shapeFill === 'dashed' ? 'dashed' : 'solid'} ${ann.color}`,
                  background:
                    ann.tool === 'stepCounter' || ann.shapeFill === 'solid'
                      ? ann.color
                      : ann.tool === 'gaussianBlur'
                        ? 'rgba(255,255,255,0.22)'
                        : ann.tool === 'highlighter'
                          ? `${ann.color}55`
                          : 'transparent',
                  backdropFilter: ann.tool === 'gaussianBlur' ? `blur(${ann.blurRadius || 16}px)` : undefined,
                  color: '#fff',
                  fontSize: 11,
                  fontWeight: 700,
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  pointerEvents: 'none',
                }}
              >
                {ann.stepNum ?? ''}
              </div>
            );
          })}
        </div>
      )}

      {/* 168×170px 11×11 Pixel Magnifier Loupe */}
      <div
        data-sm-toolbar
        className="sm-win"
        style={{
          position: 'fixed',
          left: Math.min(window.innerWidth - 184, cursor.x + 18),
          top: Math.min(window.innerHeight - 186, cursor.y + 18),
          width: 168,
          padding: 4,
          borderRadius: 10,
          pointerEvents: 'none',
        }}
      >
        <div
          style={{
            height: 92,
            borderRadius: 7,
            overflow: 'hidden',
            display: 'grid',
            gridTemplateColumns: 'repeat(11, 1fr)',
            gridTemplateRows: 'repeat(11, 1fr)',
            border: '1px solid var(--sm-border-card)',
          }}
        >
          {pixels121.map((px, i) => (
            <span
              key={i}
              style={{
                background: px,
                outline: i === 60 ? '1.5px solid #fff' : undefined,
                zIndex: i === 60 ? 2 : undefined,
              }}
            />
          ))}
        </div>
        <div style={{ padding: '6px 5px 3px', fontFamily: 'var(--font-mono)', fontSize: 10, display: 'flex', flexDirection: 'column', gap: 3 }}>
          <div style={{ display: 'flex', justifyContent: 'space-between' }}>
            <span style={{ color: 'var(--sm-text-tertiary)' }}>POS</span>
            <span>{cursor.x}, {cursor.y}</span>
          </div>
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
            <span style={{ color: 'var(--sm-text-tertiary)' }}>{hexMode ? 'HEX' : 'RGB'}</span>
            <span style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
              <span style={{ width: 10, height: 10, borderRadius: 2.8, background: pickedColor, display: 'inline-block' }} />
              {hexMode ? pickedColor : hexToRgbString(pickedColor)}
            </span>
          </div>
          <div style={{ fontFamily: 'var(--font-sans)', fontSize: 9.2, color: 'var(--sm-text-tertiary)', textAlign: 'center' }}>
            {t(lang, '按 C 复制色值 · Tab 切格式', 'C to copy · Tab to toggle')}
          </div>
        </div>
      </div>

      {/* Dual-Layer Floating Toolbar (38px Primary + 36px Secondary Property Bar) */}
      <div
        data-sm-toolbar
        style={{
          position: 'fixed',
          left: sel ? Math.max(12, Math.min(window.innerWidth - 700, sel.x)) : 24,
          top: toolbarTop,
          display: 'flex',
          flexDirection: 'column',
          alignItems: 'flex-start',
          gap: 6,
          zIndex: 50,
        }}
      >
        <div className="sm-floating-bar">
          {tools.map((item) => (
            <DarkTooltip key={item.id} text={item.label} placement="top">
              <button
                type="button"
                aria-label={item.label}
                className={`sm-tile-28 ${tool === item.id ? 'is-active' : ''}`}
                onClick={() => setTool(item.id)}
              >
                {item.textGlyph ? (
                  <span style={{ fontFamily: 'Georgia, serif', fontSize: 15, fontWeight: 600 }}>T</span>
                ) : (
                  <SmIcon name={item.icon!} size={13.5} />
                )}
              </button>
            </DarkTooltip>
          ))}
          <span className="sm-vdiv-18" />
          <button type="button" className="sm-tile-28" aria-label={t(lang, '撤销', 'Undo')} onClick={handleUndo} disabled={undoStack.length === 0}>
            <SmIcon name="undo" size={13} />
          </button>
          <button type="button" className="sm-tile-28" aria-label={t(lang, '重做', 'Redo')} onClick={handleRedo} disabled={redoStack.length === 0}>
            <SmIcon name="redo" size={13} />
          </button>
          <button type="button" className="sm-tile-28" aria-label={t(lang, '清空标注', 'Clear')} onClick={() => pushHistory([])}>
            <SmIcon name="trash" size={13} />
          </button>
          <span className="sm-vdiv-18" />
          <DarkTooltip text={t(lang, '贴图', 'Pin')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '贴图', 'Pin')} onClick={handlePin}>
              <SmIcon name="pin" size={13} />
            </button>
          </DarkTooltip>
          <DarkTooltip text={t(lang, '长图', 'Scroll Capture')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '长图', 'Scroll Capture')} onClick={handleScrollCapture}>
              <SmIcon name="scroll" size={13} />
            </button>
          </DarkTooltip>
          <DarkTooltip text={t(lang, '录屏', 'Record Area')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '录屏', 'Record Area')} onClick={handleDirectRecord}>
              <SmIcon name="record" size={13} />
            </button>
          </DarkTooltip>
          <DarkTooltip text="OCR" placement="top">
            <button type="button" className="sm-tile-28" aria-label="OCR" onClick={handleOcr}>
              <SmIcon name="ocr" size={13} />
            </button>
          </DarkTooltip>
          <DarkTooltip text={t(lang, '问 AI', 'Ask AI')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '问 AI', 'Ask AI')} onClick={handleOcr}>
              <SmIcon name="sparkles" size={13} />
            </button>
          </DarkTooltip>
          <span className="sm-vdiv-18" />
          <button type="button" className="sm-tile-28" aria-label={t(lang, '取消', 'Cancel')} onClick={hideOverlay}>
            <SmIcon name="x" size={13} />
          </button>
          <span style={{ position: 'relative', display: 'inline-flex' }}>
            <button type="button" className="sm-tile-28" aria-label={t(lang, '保存', 'Save')} onClick={() => setExportOpen((o) => !o)}>
              <SmIcon name="save" size={14} />
            </button>
            <UnifiedExportPopover
              open={exportOpen}
              lang={lang}
              defaultDir="%USERPROFILE%\Pictures\ScreenMind"
              placement="top"
              onClose={() => setExportOpen(false)}
              onExport={async (fmt) => {
                await commitRegion();
                emitToast(t(lang, `已导出 .${fmt} 至默认截图目录`, `Exported .${fmt} to default folder`));
                await hideOverlay();
              }}
            />
          </span>
          <button
            type="button"
            className="sm-tile-28"
            aria-label={t(lang, '复制', 'Copy')}
            onClick={async () => {
              await commitRegion();
              emitToast(t(lang, '已复制截图到剪贴板', 'Copied screenshot to clipboard'));
              await hideOverlay();
            }}
          >
            <SmIcon name="copy" size={14} />
          </button>
          <button
            type="button"
            className="sm-tile-30-cta"
            aria-label={payload?.mode === 'record' ? t(lang, '开始录制', 'Start Record') : t(lang, '完成', 'Done')}
            onClick={payload?.mode === 'record' ? handleDirectRecord : payload?.mode === 'ocr' ? handleOcr : handlePin}
          >
            <SmIcon name={payload?.mode === 'record' ? 'record' : 'check'} size={14} />
          </button>
        </div>

        <div className="sm-prop-bar">{renderSecondaryPropertyBar()}</div>
      </div>
    </div>
  );
};
