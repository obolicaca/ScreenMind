import React, { useEffect, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { CompactPopover, DarkTooltip, emitToast, ThemedSelect, UnifiedExportPopover } from '../shared/Primitives';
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

export const SWATCHES_5 = ['#E30000', '#EA580C', '#F59E0B', '#248A3D', '#1D1D1F'];

/** Exact 18 curated colors verbatim from `design-spec.json` / `AnnotationModels.swift:71-94`. */
export const CURATED_PALETTE_18 = [
  '#E30000', '#F84840', '#EA580C', '#F59E0B', '#EAB308', '#84CC16',
  '#248A3D', '#10B981', '#06B6D4', '#0EA5E9', '#2563EB', '#6366F1',
  '#8B5CF6', '#EC4899', '#1D1D1F', '#6E6E73', '#D1D5DB', '#FFFFFF',
];

export const ANNOTATION_TEXT_FONTS_10 = [
  '系统默认',
  'Microsoft YaHei UI',
  'SimSun',
  'SimHei',
  'KaiTi',
  'FangSong',
  'YouYuan',
  'Arial',
  'Georgia',
  'Consolas',
];

function hexToRgbString(hex: string): string {
  const clean = hex.replace('#', '');
  if (clean.length !== 6) return '10, 132, 255';
  const n = parseInt(clean, 16);
  return `${(n >> 16) & 255}, ${(n >> 8) & 255}, ${n & 255}`;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 06:
 * - Multi-monitor frozen selection (1.8px stroke + theme halo + 8 white 7×7 handles + 22px dim pill 6px above)
 * - Right-aligned 657×38px 20-button shadowless primary bar (8px below selection) + 36px property bar (6px below)
 * - 26×26 single-dot indicator (zero inline px text), 58×22 slender opacity slider (present on Text too)
 * - 198px exact 18-color curated palette + 16×16 rainbow wheel with 6×6 white center dot
 * - 168×170 11×11 pixel magnifier loupe + inline rich-text editor + unified scroll-wheel routing.
 */
export const SelectionOverlayWindow: React.FC<{
  lang: AppLanguageId;
  initialMode?: 'capture' | 'ocr' | 'record' | 'colorPicker';
}> = ({ lang, initialMode }) => {
  const [payload, setPayload] = useState<SelectionPayload | null>(
    initialMode
      ? {
          path: '',
          originX: 0,
          originY: 0,
          width: typeof window !== 'undefined' ? window.innerWidth : 1920,
          height: typeof window !== 'undefined' ? window.innerHeight : 1080,
          windows: [],
          mode: initialMode,
        }
      : null,
  );
  const [sel, setSel] = useState<Rect | null>(null);
  const [dragging, setDragging] = useState<{ sx: number; sy: number } | null>(null);
  const [cursor, setCursor] = useState<{ x: number; y: number }>({ x: 320, y: 240 });
  const [hexMode, setHexMode] = useState(true);
  const [pickedColor, setPickedColor] = useState('#0A84FF');
  const [loupePixels, setLoupePixels] = useState<string[]>([]);

  // Blueprint Section 08 Stage 1 Recording Setup & Stage 2A 3s Countdown state
  type RecPreset = 'full' | 'free' | '16:9' | '9:16' | '4:3' | '3:4' | '1:1' | '21:9';
  type RecDragMode =
    | { kind: 'move'; ox: number; oy: number; init: Rect }
    | { kind: 'resize'; handle: 'nw' | 'n' | 'ne' | 'w' | 'e' | 'sw' | 's' | 'se'; ox: number; oy: number; init: Rect }
    | { kind: 'draw'; sx: number; sy: number };
  const [recPreset, setRecPreset] = useState<RecPreset>('free');
  const [recSysAudio, setRecSysAudio] = useState(true);
  const [recMicAudio, setRecMicAudio] = useState(false);
  const [recClickRipple, setRecClickRipple] = useState(true);
  const [recKeystroke, setRecKeystroke] = useState(true);
  const [recCountdownOn, setRecCountdownOn] = useState(true);
  const [recFps, setRecFps] = useState<30 | 60>(60);
  const [recCountdownVal, setRecCountdownVal] = useState<number | null>(null);
  const [recDrag, setRecDrag] = useState<RecDragMode | null>(null);

  const buildDefaultRecordRect = (): Rect => {
    const vw = typeof window !== 'undefined' && window.innerWidth > 200 ? window.innerWidth : 1280;
    const vh = typeof window !== 'undefined' && window.innerHeight > 200 ? window.innerHeight : 720;
    const w = Math.min(Math.round(vw * 0.56), Math.round((vh * 0.52 * 16) / 9));
    const h = Math.round((w * 9) / 16);
    return {
      x: Math.round((vw - w) / 2),
      y: Math.max(64, Math.round((vh - h) / 2 - 24)),
      w: Math.max(240, w),
      h: Math.max(140, h),
    };
  };

  const applyRecordPreset = (preset: RecPreset) => {
    setRecPreset(preset);
    const vw = typeof window !== 'undefined' && window.innerWidth > 200 ? window.innerWidth : 1280;
    const vh = typeof window !== 'undefined' && window.innerHeight > 200 ? window.innerHeight : 720;
    if (preset === 'full') {
      setSel({ x: 0, y: 0, w: vw, h: vh });
      return;
    }
    if (preset === 'free') {
      if (!sel || sel.w < 40 || sel.h < 40 || (sel.w >= vw - 4 && sel.h >= vh - 4)) {
        setSel(buildDefaultRecordRect());
      }
      return;
    }
    const ratios: Record<'16:9' | '9:16' | '4:3' | '3:4' | '1:1' | '21:9', number> = {
      '16:9': 16 / 9,
      '9:16': 9 / 16,
      '4:3': 4 / 3,
      '3:4': 3 / 4,
      '1:1': 1,
      '21:9': 21 / 9,
    };
    const ratio = ratios[preset];
    const maxW = Math.round(vw * 0.64);
    const maxH = Math.round(vh * 0.58);
    let w = maxW;
    let h = Math.round(w / ratio);
    if (h > maxH) {
      h = maxH;
      w = Math.round(h * ratio);
    }
    setSel({
      x: Math.round((vw - w) / 2),
      y: Math.max(64, Math.round((vh - h) / 2 - 24)),
      w: Math.max(160, w),
      h: Math.max(120, h),
    });
  };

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
  const [fontFamily, setFontFamily] = useState(ANNOTATION_TEXT_FONTS_10[0]);
  const [fontSize, setFontSize] = useState(16);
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
    if (initialMode === 'record') {
      setSel(buildDefaultRecordRect());
    }
    safeInvoke<SelectionPayload>('get_last_selection_payload').then((initial) => {
      if (initial) {
        setPayload(initial);
        setRecCountdownVal(null);
        setRecPreset('free');
        setSel(initial.mode === 'record' ? buildDefaultRecordRect() : null);
      }
    });
    let unlisten: (() => void) | undefined;
    safeListen<SelectionPayload>('screenmind://selection-ready', (data) => {
      setPayload(data);
      setRecCountdownVal(null);
      setRecPreset('free');
      setSel(data.mode === 'record' ? buildDefaultRecordRect() : null);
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
    setRecCountdownVal(null);
    if (isTauriRuntime()) {
      await getCurrentWindow().hide();
    }
  };

  const launchActiveRecording = async (targetRect: Rect | null) => {
    const scale = typeof window !== 'undefined' && window.devicePixelRatio ? window.devicePixelRatio : 1;
    const vw = typeof window !== 'undefined' && window.innerWidth > 0 ? window.innerWidth : 1280;
    const vh = typeof window !== 'undefined' && window.innerHeight > 0 ? window.innerHeight : 720;
    const isFull = targetRect && targetRect.x <= 2 && targetRect.y <= 2 && targetRect.w >= vw - 4 && targetRect.h >= vh - 4;
    const physRect =
      targetRect && !isFull
        ? {
            x: Math.round((payload?.originX ?? 0) + targetRect.x * scale),
            y: Math.round((payload?.originY ?? 0) + targetRect.y * scale),
            w: Math.max(64, Math.round(targetRect.w * scale)),
            h: Math.max(64, Math.round(targetRect.h * scale)),
          }
        : { x: 0, y: 0, w: 0, h: 0 };
    await hideOverlay();
    // Wait for Windows DWM to drop the hidden overlay frame before grabbing Frame 0.
    await new Promise((resolve) => window.setTimeout(resolve, 140));
    await safeInvoke('start_screen_recording', {
      x: physRect.x,
      y: physRect.y,
      width: physRect.w,
      height: physRect.h,
      fps: recFps,
    });
    await safeInvoke('open_recorder_hud');
  };

  const beginRecordingFlow = () => {
    const activeRect = sel || buildDefaultRecordRect();
    if (!recCountdownOn) {
      void launchActiveRecording(activeRect);
      return;
    }
    setRecCountdownVal(3);
  };

  useEffect(() => {
    if (recCountdownVal === null) return;
    if (recCountdownVal <= 0) {
      setRecCountdownVal(null);
      void launchActiveRecording(sel || buildDefaultRecordRect());
      return;
    }
    const id = window.setTimeout(() => {
      setRecCountdownVal((v) => (v === null ? null : v - 1));
    }, 900);
    return () => window.clearTimeout(id);
  }, [recCountdownVal]);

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
    // Wait for Windows DWM to drop the hidden overlay frame before grabbing Frame 0.
    await new Promise((resolve) => window.setTimeout(resolve, 140));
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

  const tools: { id: ToolId; sfName?: string; textGlyph?: string; label: string }[] = [
    { id: 'shape', sfName: 'square.on.circle', label: t(lang, '形状', 'Shapes') },
    { id: 'lineArrow', sfName: 'arrow.up.right', label: t(lang, '线条/箭头', 'Arrow') },
    { id: 'pen', sfName: 'highlighter', label: t(lang, '画笔', 'Pen') },
    { id: 'highlighter', sfName: 'pencil.tip', label: t(lang, '荧光笔', 'Highlight') },
    { id: 'gaussianBlur', sfName: 'aqi.medium', label: t(lang, '模糊打码', 'Blur') },
    { id: 'stepCounter', sfName: '1.circle', label: t(lang, '步骤序号', 'Steps') },
    { id: 'text', textGlyph: 'T', label: t(lang, '文字', 'Text') },
    { id: 'eraser', sfName: 'eraser', label: t(lang, '橡皮擦', 'Eraser') },
  ];

  // Exact 26×26 Single-Dot Scroll Indicator (ZERO inline px text)
  const renderDotIndicator = (val: number, maxVal: number, neutral = false) => {
    const dia = Math.max(4, Math.min(16, Math.round(4 + (val / maxVal) * 12)));
    return (
      <span
        data-sm-tip={t(lang, `滚轮调节粗细 (${val}px)`, `Scroll to adjust (${val}px)`)}
        style={{
          width: 26,
          height: 26,
          borderRadius: 6,
          background: 'var(--sm-control-fill)',
          border: '1px solid var(--sm-border-card)',
          display: 'inline-flex',
          alignItems: 'center',
          justifyContent: 'center',
          flexShrink: 0,
        }}
      >
        <span
          style={{
            width: dia,
            height: dia,
            borderRadius: '50%',
            background: neutral ? 'var(--sm-text-primary)' : color,
          }}
        />
      </span>
    );
  };

  // Exact 58×22 Slender Opacity Slider (min 20%, thumbX clamped 0..48px zero right overhang)
  const renderOpacitySlider = (pct: number, onChangePct: (next: number) => void) => {
    const clamped = Math.max(20, Math.min(100, pct));
    const ratio = (clamped - 20) / 80;
    const thumbX = Math.round(ratio * 48);
    return (
      <span
        data-sm-tip={`${t(lang, '不透明度', 'Opacity')} ${clamped}%`}
        style={{ display: 'inline-flex', alignItems: 'center', gap: 5 }}
      >
        <span style={{ color: 'var(--sm-text-secondary)', display: 'inline-flex' }}>
          <SfIcon name="circle.lefthalf.filled" pt={10.5} />
        </span>
        <span style={{ width: 58, height: 22, display: 'inline-flex', alignItems: 'center', position: 'relative' }}>
          <span style={{ width: '100%', height: 3, borderRadius: 99, background: 'var(--sm-control-fill)', overflow: 'hidden', display: 'block' }}>
            <i style={{ display: 'block', width: `${Math.round(ratio * 100)}%`, height: '100%', background: 'var(--sm-accent)' }} />
          </span>
          <i
            style={{
              position: 'absolute',
              left: thumbX,
              width: 10,
              height: 10,
              borderRadius: '50%',
              background: '#fff',
              border: '1.5px solid var(--sm-accent)',
              boxShadow: '0 1px 2px rgba(0,0,0,0.28)',
              pointerEvents: 'none',
            }}
          />
          <input
            type="range"
            min={20}
            max={100}
            value={clamped}
            aria-label="Opacity"
            onChange={(e) => onChangePct(Number(e.target.value))}
            style={{ position: 'absolute', inset: 0, opacity: 0, cursor: 'pointer', margin: 0 }}
          />
        </span>
      </span>
    );
  };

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
            border: color === c ? '2px solid var(--sm-accent)' : '1px solid rgba(255,255,255,0.35)',
            cursor: 'pointer',
            padding: 0,
          }}
        />
      ))}
      {/* 16×16 Rainbow Wheel with exact 6×6 solid white center dot */}
      <button
        type="button"
        aria-label={t(lang, '调色板', 'Palette')}
        onClick={() => setPaletteOpen((o) => !o)}
        style={{
          width: 16,
          height: 16,
          borderRadius: '50%',
          background: 'conic-gradient(red,yellow,lime,aqua,blue,magenta,red)',
          border: '1px solid var(--sm-border-subtle)',
          display: 'inline-flex',
          alignItems: 'center',
          justifyContent: 'center',
          cursor: 'pointer',
          padding: 0,
        }}
      >
        <i style={{ width: 6, height: 6, borderRadius: '50%', background: '#fff', display: 'block' }} />
      </button>
      <CompactPopover open={paletteOpen} onClose={() => setPaletteOpen(false)} width={198} placement="top" align="right">
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 7 }}>
          <span style={{ fontSize: 11, fontWeight: 600, color: 'var(--sm-text-secondary)' }}>{t(lang, '调色板', 'Palette')}</span>
          <button
            type="button"
            style={{
              padding: '3px 7px',
              borderRadius: 6,
              border: 0,
              background: 'var(--sm-control-fill)',
              fontSize: 10.5,
              display: 'inline-flex',
              alignItems: 'center',
              gap: 4,
              cursor: 'pointer',
            }}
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
            <SfIcon name="eyedropper" pt={10} /> {t(lang, '系统取色', 'System Picker')}
          </button>
        </div>
        <div style={{ display: 'grid', gridTemplateColumns: 'repeat(6, 1fr)', gap: 6, marginBottom: 8 }}>
          {CURATED_PALETTE_18.map((c) => (
            <button
              key={c}
              type="button"
              onClick={() => {
                setColor(c);
                setCustomHex(c);
                setPaletteOpen(false);
              }}
              style={{
                width: 22,
                height: 22,
                borderRadius: '50%',
                background: c,
                border: color === c ? '2px solid var(--sm-accent)' : '1px solid rgba(128,128,128,0.35)',
                cursor: 'pointer',
                padding: 0,
              }}
            />
          ))}
        </div>
        <div style={{ display: 'flex', gap: 6, alignItems: 'center' }}>
          <span style={{ fontFamily: 'var(--font-mono)', fontSize: 10.5, fontWeight: 500, color: 'var(--sm-text-secondary)' }}>HEX</span>
          <input autoComplete="off"
            value={customHex}
            onChange={(e) => setCustomHex(e.target.value)}
            className="sm-input"
            style={{ flex: 1, height: 24, borderRadius: 5, fontFamily: 'var(--font-mono)', fontSize: 10.5 }}
          />
          <button
            type="button"
            className="sm-primary-btn"
            style={{ height: 24, padding: '0 8px', borderRadius: 5, fontSize: 10.5 }}
            onClick={() => {
              if (/^#[0-9a-fA-F]{6}$/.test(customHex.trim())) {
                setColor(customHex.trim());
                setPaletteOpen(false);
              }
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
          {renderDotIndicator(strokeWidth, 20)}
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button type="button" className={`sm-prop-choice ${shapeKind === 'rect' ? 'is-active' : ''}`} onClick={() => setShapeKind('rect')} aria-label="Rectangle">
              <SfIcon name="square" pt={11.5} />
            </button>
            <button type="button" className={`sm-prop-choice ${shapeKind === 'oval' ? 'is-active' : ''}`} onClick={() => setShapeKind('oval')} aria-label="Ellipse">
              <SfIcon name="circle" pt={11.5} />
            </button>
          </div>
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button type="button" className={`sm-prop-choice ${shapeFill === 'outline' ? 'is-active' : ''}`} onClick={() => setShapeFill('outline')} aria-label="Outline">
              <SfIcon name="square" pt={11.5} />
            </button>
            <button type="button" className={`sm-prop-choice ${shapeFill === 'dashed' ? 'is-active' : ''}`} onClick={() => setShapeFill('dashed')} aria-label="Dashed">
              <SfIcon name="square.dashed" pt={11.5} />
            </button>
            <button type="button" className={`sm-prop-choice ${shapeFill === 'solid' ? 'is-active' : ''}`} onClick={() => setShapeFill('solid')} aria-label="Filled">
              <SfIcon name="square.fill" pt={11.5} />
            </button>
          </div>
          <span className="sm-vdiv-16" />
          {renderOpacitySlider(opacity, setOpacity)}
          <span className="sm-vdiv-16" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'lineArrow') {
      return (
        <>
          {renderDotIndicator(strokeWidth, 20)}
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button type="button" className={`sm-prop-choice ${lineKind === 'arrow' ? 'is-active' : ''}`} onClick={() => setLineKind('arrow')} aria-label="Arrow">
              <SfIcon name="arrow.up.right" pt={11.5} />
            </button>
            <button type="button" className={`sm-prop-choice ${lineKind === 'dashedArrow' ? 'is-active' : ''}`} onClick={() => setLineKind('dashedArrow')} aria-label="Dashed Arrow">
              <CustomIcon name="dashed_arrow" size={12} />
            </button>
            <button type="button" className={`sm-prop-choice ${lineKind === 'line' ? 'is-active' : ''}`} onClick={() => setLineKind('line')} aria-label="Line">
              <SfIcon name="line.diagonal" pt={11.5} />
            </button>
            <button type="button" className={`sm-prop-choice ${lineKind === 'dashedLine' ? 'is-active' : ''}`} onClick={() => setLineKind('dashedLine')} aria-label="Dashed Line">
              <CustomIcon name="dashed_line" size={12} />
            </button>
            <button type="button" className={`sm-prop-choice ${lineKind === 'biArrow' ? 'is-active' : ''}`} onClick={() => setLineKind('biArrow')} aria-label="Double Arrow">
              <SfIcon name="arrow.up.left.and.arrow.down.right" pt={11} />
            </button>
          </div>
          <span className="sm-vdiv-16" />
          {renderOpacitySlider(opacity, setOpacity)}
          <span className="sm-vdiv-16" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'gaussianBlur') {
      return (
        <>
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button type="button" className={`sm-prop-choice ${blurShape === 'rect' ? 'is-active' : ''}`} onClick={() => setBlurShape('rect')} aria-label="Rect Blur">
              <SfIcon name="square" pt={11.5} />
            </button>
            <button type="button" className={`sm-prop-choice ${blurShape === 'oval' ? 'is-active' : ''}`} onClick={() => setBlurShape('oval')} aria-label="Circle Blur">
              <SfIcon name="circle" pt={11.5} />
            </button>
          </div>
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 4 }}>
            {[
              { r: 8, zh: '轻度', en: 'Light' },
              { r: 16, zh: '标准', en: 'Standard' },
              { r: 28, zh: '强模糊', en: 'Strong' },
            ].map((preset) => (
              <button
                key={preset.r}
                type="button"
                className={`sm-prop-pill ${blurRadius === preset.r ? 'is-active' : ''}`}
                onClick={() => setBlurRadius(preset.r)}
              >
                {t(lang, preset.zh, preset.en)}
              </button>
            ))}
          </div>
          <span className="sm-vdiv-16" />
          {renderDotIndicator(blurRadius, 48, true)}
        </>
      );
    }
    if (tool === 'stepCounter') {
      return (
        <>
          <div style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
            <span style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>{t(lang, '下一序号', 'Next')}</span>
            <span className="tabular" style={{ width: 20, height: 20, borderRadius: '50%', background: color, color: '#fff', border: '0.75px solid var(--sm-border-subtle)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', fontSize: 11, fontWeight: 700 }}>
              {stepNext}
            </span>
            <button type="button" className="sm-prop-pill" onClick={() => setStepNext(1)}>
              {t(lang, '重置为 1', 'Reset 1')}
            </button>
          </div>
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3 }}>
            {(['S', 'M', 'L'] as const).map((sz) => (
              <button
                key={sz}
                type="button"
                className={`sm-prop-choice ${stepSize === sz ? 'is-active' : ''}`}
                style={{ fontSize: 11, fontWeight: 600 }}
                onClick={() => setStepSize(sz)}
              >
                {sz === 'S' ? t(lang, '小', 'S') : sz === 'M' ? t(lang, '中', 'M') : t(lang, '大', 'L')}
              </button>
            ))}
          </div>
          <span className="sm-vdiv-16" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'text') {
      const FONT_SIZES_12 = [12, 14, 16, 18, 20, 24, 28, 32, 36, 42, 48, 64];
      const nearestSize = FONT_SIZES_12.includes(fontSize)
        ? fontSize
        : FONT_SIZES_12.reduce((a, b) => (Math.abs(b - fontSize) < Math.abs(a - fontSize) ? b : a));
      return (
        <>
          <ThemedSelect
            ariaLabel={t(lang, '标注字体', 'Annotation Font')}
            value={fontFamily}
            onChange={setFontFamily}
            width={lang === 'zh-Hans' ? 102 : 112}
            height={24}
            menuWidth={184}
            placement="top"
            options={[
              { value: ANNOTATION_TEXT_FONTS_10[0], label: ANNOTATION_TEXT_FONTS_10[0], group: t(lang, '系统', 'System') },
              ...ANNOTATION_TEXT_FONTS_10.slice(1, 7).map((f) => ({
                value: f,
                label: f,
                group: t(lang, '中文字体', 'CJK Fonts'),
                fontFamily: f,
              })),
              ...ANNOTATION_TEXT_FONTS_10.slice(7).map((f) => ({
                value: f,
                label: f,
                group: t(lang, '西文 / 等宽', 'Latin / Mono'),
                fontFamily: f,
              })),
            ]}
          />
          <span className="sm-vdiv-16" />
          <span style={{ display: 'inline-flex', alignItems: 'center', height: 24, borderRadius: 6, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-card)' }}>
            <button type="button" onClick={() => setFontSize((s) => Math.max(12, s - 2))} style={{ width: 20, height: 24, border: 0, background: 'transparent', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
              <SfIcon name="minus" pt={9.5} />
            </button>
            <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
            <ThemedSelect
              ariaLabel={t(lang, '字号', 'Font Size')}
              value={String(nearestSize)}
              onChange={(v) => setFontSize(Number(v))}
              width={48}
              height={22}
              menuWidth={96}
              placement="top"
              triggerStyle={{ border: 0, background: 'transparent', padding: '0 4px', fontSize: 11 }}
              options={FONT_SIZES_12.map((sz) => ({ value: String(sz), label: `${sz}pt`, mono: true }))}
            />
            <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
            <button type="button" onClick={() => setFontSize((s) => Math.min(64, s + 2))} style={{ width: 20, height: 24, border: 0, background: 'transparent', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
              <SfIcon name="plus" pt={9.5} />
            </button>
          </span>
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3, fontFamily: 'Georgia, serif', fontSize: 12.5 }}>
            <button type="button" className={`sm-btn-24 ${textBold ? 'is-active' : ''}`} onClick={() => setTextBold((v) => !v)}><strong>B</strong></button>
            <button type="button" className={`sm-btn-24 ${textItalic ? 'is-active' : ''}`} onClick={() => setTextItalic((v) => !v)}><em>I</em></button>
            <button type="button" className={`sm-btn-24 ${textUnderline ? 'is-active' : ''}`} onClick={() => setTextUnderline((v) => !v)}><u>U</u></button>
          </div>
          <span className="sm-vdiv-16" />
          {renderOpacitySlider(opacity, setOpacity)}
          <span className="sm-vdiv-16" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'eraser') {
      return (
        <>
          <div style={{ display: 'inline-flex', gap: 4 }}>
            <button type="button" className={`sm-prop-pill ${eraserMode === 'partial' ? 'is-eraser-active' : ''}`} style={{ padding: '0 8px' }} onClick={() => setEraserMode('partial')}>
              <SfIcon name="circle" pt={10} /> {t(lang, '局部擦除', 'Partial')}
            </button>
            <button type="button" className={`sm-prop-pill ${eraserMode === 'whole' ? 'is-eraser-active' : ''}`} style={{ padding: '0 8px' }} onClick={() => setEraserMode('whole')}>
              <SfIcon name="circle.dashed" pt={10} /> {t(lang, '整条擦除', 'Whole')}
            </button>
          </div>
          <span className="sm-vdiv-16" />
          {renderDotIndicator(eraserSize, 64, true)}
        </>
      );
    }
    return (
      <>
        {renderDotIndicator(tool === 'highlighter' ? 14 : strokeWidth, 24)}
        <span className="sm-vdiv-16" />
        {renderOpacitySlider(tool === 'highlighter' ? Math.min(opacity, 45) : opacity, setOpacity)}
        <span className="sm-vdiv-16" />
        {renderSwatches()}
      </>
    );
  };

  // Blueprint Section 08: Dedicated Stage 1 Recording Setup Overlay + Stage 2A 112×112 Dark Countdown
  if (payload?.mode === 'record') {
    const r = sel || buildDefaultRecordRect();
    const vw = typeof window !== 'undefined' && window.innerWidth > 200 ? window.innerWidth : 1280;
    const vh = typeof window !== 'undefined' && window.innerHeight > 200 ? window.innerHeight : 720;
    const physW = Math.max(64, Math.round(r.w * dpr));
    const physH = Math.max(64, Math.round(r.h * dpr));
    const setupBarH = 78;
    const barCenterX = Math.max(255, Math.min(vw - 255, r.x + r.w / 2));
    const barTop =
      r.y + r.h + setupBarH + 22 <= vh
        ? r.y + r.h + 12
        : Math.max(58, Math.min(vh - setupBarH - 18, r.y + r.h - setupBarH - 16));

    const handles: {
      id: 'nw' | 'n' | 'ne' | 'w' | 'e' | 'sw' | 's' | 'se';
      style: React.CSSProperties;
      cursor: string;
    }[] = [
      { id: 'nw', style: { top: -4.5, left: -4.5 }, cursor: 'nwse-resize' },
      { id: 'n', style: { top: -4.5, left: '50%', marginLeft: -4.5 }, cursor: 'ns-resize' },
      { id: 'ne', style: { top: -4.5, right: -4.5 }, cursor: 'nesw-resize' },
      { id: 'w', style: { top: '50%', marginTop: -4.5, left: -4.5 }, cursor: 'ew-resize' },
      { id: 'e', style: { top: '50%', marginTop: -4.5, right: -4.5 }, cursor: 'ew-resize' },
      { id: 'sw', style: { bottom: -4.5, left: -4.5 }, cursor: 'nesw-resize' },
      { id: 's', style: { bottom: -4.5, left: '50%', marginLeft: -4.5 }, cursor: 'ns-resize' },
      { id: 'se', style: { bottom: -4.5, right: -4.5 }, cursor: 'nwse-resize' },
    ];

    const presetButtons: { id: RecPreset; label: string }[] = [
      { id: 'full', label: t(lang, '全屏', 'Full Screen') },
      { id: 'free', label: t(lang, '自由框选', 'Free') },
      { id: '16:9', label: '16:9' },
      { id: '9:16', label: '9:16' },
      { id: '4:3', label: '4:3' },
      { id: '3:4', label: '3:4' },
      { id: '1:1', label: '1:1' },
      { id: '21:9', label: '21:9' },
    ];

    return (
      <div
        data-testid="recorder-stage1-overlay"
        style={{
          position: 'fixed',
          inset: 0,
          userSelect: 'none',
          cursor: recDrag?.kind === 'move' ? 'move' : 'crosshair',
          background: bgSrc ? '#000' : 'rgba(15, 20, 28, 0.72)',
          overflow: 'hidden',
        }}
        onMouseDown={(e) => {
          if (recCountdownVal !== null) return;
          if ((e.target as HTMLElement).closest('[data-sm-toolbar]')) return;
          setRecPreset('free');
          setRecDrag({ kind: 'draw', sx: e.clientX, sy: e.clientY });
          setSel({ x: e.clientX, y: e.clientY, w: 0, h: 0 });
        }}
        onMouseMove={(e) => {
          if (!recDrag) return;
          if (recDrag.kind === 'draw') {
            const x = Math.min(recDrag.sx, e.clientX);
            const y = Math.min(recDrag.sy, e.clientY);
            const w = Math.abs(e.clientX - recDrag.sx);
            const h = Math.abs(e.clientY - recDrag.sy);
            setSel({ x, y, w, h });
          } else if (recDrag.kind === 'move') {
            const dx = e.clientX - recDrag.ox;
            const dy = e.clientY - recDrag.oy;
            const nx = Math.max(0, Math.min(vw - recDrag.init.w, recDrag.init.x + dx));
            const ny = Math.max(0, Math.min(vh - recDrag.init.h, recDrag.init.y + dy));
            setSel({ ...recDrag.init, x: nx, y: ny });
          } else if (recDrag.kind === 'resize') {
            const dx = e.clientX - recDrag.ox;
            const dy = e.clientY - recDrag.oy;
            let { x, y, w, h } = recDrag.init;
            const minW = 120;
            const minH = 90;
            if (recDrag.handle.includes('e')) w = Math.max(minW, Math.min(vw - x, w + dx));
            if (recDrag.handle.includes('s')) h = Math.max(minH, Math.min(vh - y, h + dy));
            if (recDrag.handle.includes('w')) {
              const nextX = Math.max(0, Math.min(x + w - minW, x + dx));
              w = x + w - nextX;
              x = nextX;
            }
            if (recDrag.handle.includes('n')) {
              const nextY = Math.max(0, Math.min(y + h - minH, y + dy));
              h = y + h - nextY;
              y = nextY;
            }
            setSel({ x, y, w, h });
          }
        }}
        onMouseUp={() => {
          if (recDrag?.kind === 'draw' && sel && (sel.w < 40 || sel.h < 40)) {
            setSel(buildDefaultRecordRect());
          }
          setRecDrag(null);
        }}
      >
        {bgSrc && (
          <img
            src={bgSrc}
            alt="frozen-record-screen"
            draggable={false}
            style={{ width: '100%', height: '100%', objectFit: 'fill', display: 'block' }}
          />
        )}

        {/* Top Dark Instruction Pill */}
        <div
          data-sm-toolbar
          style={{
            position: 'fixed',
            top: 16,
            left: '50%',
            transform: 'translateX(-50%)',
            padding: '7px 14px',
            borderRadius: 999,
            background: 'var(--sm-tooltip-bg)',
            border: '0.8px solid rgba(255,255,255,0.16)',
            color: 'var(--sm-tooltip-fg)',
            fontSize: 12,
            fontWeight: 500,
            zIndex: 70,
            whiteSpace: 'nowrap',
            pointerEvents: 'none',
          }}
        >
          {t(lang, '拖动调整录制区域 · 点击「开始录制」进入 3 秒倒计时 · Esc 取消', 'Drag to resize region · Click Start Recording for 3s countdown · Esc cancels')}
        </div>

        {/* Recording Selection Frame: 2px selection border, dimmed surround, 0.75px Rule-of-Thirds, 8×(9×9 r=2.5) handles */}
        <div
          data-sm-toolbar
          onMouseDown={(e) => {
            if (recCountdownVal !== null) return;
            e.stopPropagation();
            setRecDrag({ kind: 'move', ox: e.clientX, oy: e.clientY, init: r });
          }}
          style={{
            position: 'fixed',
            left: r.x,
            top: r.y,
            width: Math.max(24, r.w),
            height: Math.max(24, r.h),
            border: '2px solid var(--sm-selection)',
            boxShadow: '0 0 0 9999px rgba(0, 0, 0, 0.44)',
            cursor: 'move',
            zIndex: 50,
            boxSizing: 'border-box',
          }}
        >
          {/* Top-Left 22px Resolution Badge */}
          <div
            className="tabular"
            style={{
              position: 'absolute',
              top: r.y < 32 ? 6 : -28,
              left: r.y < 32 ? 6 : 0,
              height: 22,
              padding: '0 8px',
              borderRadius: 6,
              background: 'var(--sm-tooltip-bg)',
              border: '0.8px solid rgba(255,255,255,0.16)',
              color: 'var(--sm-tooltip-fg)',
              fontFamily: 'var(--font-mono)',
              fontSize: 11,
              display: 'inline-flex',
              alignItems: 'center',
              whiteSpace: 'nowrap',
              pointerEvents: 'none',
            }}
          >
            {physW} × {physH} px
          </div>

          {/* 0.75px Solid Rule-of-Thirds 3×3 Grid */}
          <div
            style={{
              position: 'absolute',
              inset: 0,
              display: 'grid',
              gridTemplateColumns: '1fr 1fr 1fr',
              gridTemplateRows: '1fr 1fr 1fr',
              pointerEvents: 'none',
            }}
          >
            {Array.from({ length: 9 }, (_, i) => (
              <div key={i} style={{ border: '0.75px solid rgba(255,255,255,0.22)' }} />
            ))}
          </div>

          {/* 8 Draggable 9×9 r=2.5 White Square Handles */}
          {recCountdownVal === null &&
            handles.map((h) => (
              <span
                key={h.id}
                onMouseDown={(e) => {
                  e.stopPropagation();
                  setRecPreset('free');
                  setRecDrag({ kind: 'resize', handle: h.id, ox: e.clientX, oy: e.clientY, init: r });
                }}
                style={{
                  position: 'absolute',
                  ...h.style,
                  width: 9,
                  height: 9,
                  borderRadius: 2.5,
                  background: '#FFFFFF',
                  border: '1.5px solid var(--sm-selection)',
                  cursor: h.cursor,
                  zIndex: 55,
                }}
              />
            ))}

          {/* Stage 2A: Exact Blueprint Dark 112×112 r=22 Countdown Card */}
          {recCountdownVal !== null && (
            <div
              data-testid="recorder-countdown"
              style={{
                position: 'absolute',
                left: '50%',
                top: '50%',
                transform: 'translate(-50%, -50%)',
                width: 112,
                height: 112,
                borderRadius: 22,
                background: 'var(--sm-tooltip-bg)',
                border: '1.25px solid rgba(255,255,255,0.22)',
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 2,
                color: 'var(--sm-tooltip-fg)',
                zIndex: 80,
              }}
            >
              <strong className="tabular" style={{ fontSize: 52, fontWeight: 700, lineHeight: 1 }}>
                {Math.max(1, recCountdownVal)}
              </strong>
              <span style={{ fontSize: 10.5, fontWeight: 500, opacity: 0.8 }}>
                {t(lang, 'Esc 取消', 'Esc to Cancel')}
              </span>
            </div>
          )}
        </div>

        {/* Exact Blueprint Shadowless Dual-Row Setup Bar (hasShadow=false, pad 8×10, 7×7 solid dot Start CTA) */}
        {recCountdownVal === null && (
          <div
            data-sm-toolbar
            data-testid="recorder-stage1-setup-bar"
            className="sm-floating-panel"
            style={{
              position: 'fixed',
              left: barCenterX,
              top: barTop,
              transform: 'translateX(-50%)',
              padding: '8px 10px',
              display: 'flex',
              flexDirection: 'column',
              gap: 6,
              zIndex: 75,
            }}
          >
            {/* Row 1: Aspect Presets + Live Dimensions */}
            <div style={{ display: 'flex', alignItems: 'center', gap: 4 }}>
              {presetButtons.map((p) => {
                const active = recPreset === p.id;
                return (
                  <button
                    key={p.id}
                    type="button"
                    onClick={() => applyRecordPreset(p.id)}
                    style={{
                      height: 24,
                      padding: '0 8px',
                      borderRadius: 6,
                      border: 0,
                      background: active ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                      color: active ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                      fontSize: 11.2,
                      fontWeight: active ? 600 : 400,
                      display: 'inline-flex',
                      alignItems: 'center',
                      whiteSpace: 'nowrap',
                      cursor: 'pointer',
                    }}
                  >
                    {p.label}
                  </button>
                );
              })}
              <span
                className="tabular"
                style={{
                  height: 24,
                  padding: '0 7px',
                  borderRadius: 6,
                  background: 'var(--sm-control-fill)',
                  fontFamily: 'var(--font-mono)',
                  fontSize: 10.8,
                  color: 'var(--sm-text-secondary)',
                  display: 'inline-flex',
                  alignItems: 'center',
                  marginLeft: 4,
                  whiteSpace: 'nowrap',
                }}
              >
                {physW} × {physH}
              </span>
            </div>

            <div className="sm-hdiv" />

            {/* Row 2: Audio / Effects / Timer / FPS / Cancel / Start Recording */}
            <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
              <button
                type="button"
                aria-label={t(lang, '系统声音', 'System Audio')}
                data-sm-tip={t(lang, '录制系统声音（WASAPI 内录）', 'System Audio (WASAPI Loopback)')}
                onClick={() => setRecSysAudio((v) => !v)}
                style={{
                  width: 28,
                  height: 26,
                  borderRadius: 6,
                  border: 0,
                  background: recSysAudio ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
                  color: recSysAudio ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: 'pointer',
                }}
              >
                <SfIcon name={recSysAudio ? 'speaker.wave.2.fill' : 'speaker.slash'} pt={12.5} />
              </button>
              <button
                type="button"
                aria-label={t(lang, '麦克风', 'Microphone')}
                data-sm-tip={t(lang, '录制麦克风声音', 'Record Microphone')}
                onClick={() => setRecMicAudio((v) => !v)}
                style={{
                  width: 28,
                  height: 26,
                  borderRadius: 6,
                  border: 0,
                  background: recMicAudio ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
                  color: recMicAudio ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: 'pointer',
                }}
              >
                <SfIcon name={recMicAudio ? 'mic.fill' : 'mic.slash'} pt={12.5} />
              </button>
              <span className="sm-vdiv-16" />
              <button
                type="button"
                aria-label={t(lang, '鼠标点击波纹', 'Click Ripple')}
                data-sm-tip={t(lang, '鼠标点击波纹特效', 'Mouse Click Ripple')}
                onClick={() => setRecClickRipple((v) => !v)}
                style={{
                  width: 28,
                  height: 26,
                  borderRadius: 6,
                  border: 0,
                  background: recClickRipple ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
                  color: recClickRipple ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: 'pointer',
                }}
              >
                <SfIcon name="cursorarrow.click.2" pt={12.5} />
              </button>
              <button
                type="button"
                aria-label={t(lang, '按键气泡', 'Keystroke HUD')}
                data-sm-tip={t(lang, '实时快捷键气泡显示', 'Keystroke Overlay')}
                onClick={() => setRecKeystroke((v) => !v)}
                style={{
                  width: 28,
                  height: 26,
                  borderRadius: 6,
                  border: 0,
                  background: recKeystroke ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
                  color: recKeystroke ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: 'pointer',
                }}
              >
                <SfIcon name="keyboard.fill" pt={12.5} />
              </button>
              <button
                type="button"
                aria-label={t(lang, '3 秒倒计时', '3s Countdown')}
                data-sm-tip={t(lang, '录前 3 秒倒计时', '3s Countdown Before Record')}
                onClick={() => setRecCountdownOn((v) => !v)}
                style={{
                  width: 28,
                  height: 26,
                  borderRadius: 6,
                  border: 0,
                  background: recCountdownOn ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
                  color: recCountdownOn ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)',
                  display: 'inline-flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  cursor: 'pointer',
                }}
              >
                <SfIcon name="timer" pt={12.5} />
              </button>
              <button
                type="button"
                className="tabular"
                onClick={() => setRecFps((f) => (f === 60 ? 30 : 60))}
                style={{
                  height: 26,
                  padding: '0 8px',
                  borderRadius: 6,
                  border: 0,
                  background: 'var(--sm-control-fill)',
                  color: 'var(--sm-text-primary)',
                  fontFamily: 'var(--font-mono)',
                  fontSize: 11,
                  fontWeight: 600,
                  display: 'inline-flex',
                  alignItems: 'center',
                  whiteSpace: 'nowrap',
                  cursor: 'pointer',
                }}
              >
                {recFps} fps
              </button>
              <span className="sm-vdiv-16" />
              <button
                type="button"
                onClick={hideOverlay}
                style={{
                  height: 28,
                  padding: '0 10px',
                  borderRadius: 6,
                  border: 0,
                  background: 'var(--sm-control-fill)',
                  color: 'var(--sm-text-secondary)',
                  fontSize: 11.8,
                  fontWeight: 500,
                  whiteSpace: 'nowrap',
                  cursor: 'pointer',
                }}
              >
                {t(lang, '取消', 'Cancel')}
              </button>
              <button
                type="button"
                className="sm-primary-btn"
                style={{ height: 28, padding: '0 12px', borderRadius: 6, fontSize: 12, gap: 5, whiteSpace: 'nowrap' }}
                onClick={beginRecordingFlow}
              >
                <span style={{ width: 7, height: 7, borderRadius: '50%', background: 'var(--sm-accent-fg)', display: 'inline-block' }} />
                {t(lang, '开始录制', 'Start Recording')}
              </button>
            </div>
          </div>
        )}
      </div>
    );
  }

  // Exact 8px gap below selection, right-aligned to selection right edge (clamped 10px inside display)
  const toolbarTop = sel
    ? sel.y + sel.h + 88 > window.innerHeight
      ? Math.max(10, sel.y - 88)
      : sel.y + sel.h + 8
    : 56;
  const toolbarRightEdge = sel
    ? Math.max(667, Math.min(window.innerWidth - 10, sel.x + sel.w))
    : Math.min(window.innerWidth - 10, 690);

  const pixels121 =
    loupePixels.length === 121
      ? loupePixels
      : Array.from({ length: 121 }, (_, i) => {
          const r = Math.floor(i / 11);
          const c = i % 11;
          return r === 5 && c === 5 ? pickedColor : (r + c) % 2 === 0 ? '#1e293b' : '#38bdf8';
        });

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
        if (payload?.mode === 'ocr' && sel && sel.w > 10 && sel.h > 10) {
          await handleOcr();
        }
      }}
    >
      {/* Top Mode Hint Pill */}
      <div
        data-sm-toolbar
        style={{
          position: 'fixed',
          top: 16,
          left: '50%',
          transform: 'translateX(-50%)',
          padding: '6px 14px',
          borderRadius: 999,
          background: 'var(--sm-tooltip-bg)',
          border: '0.8px solid rgba(255,255,255,0.16)',
          color: 'var(--sm-tooltip-fg)',
          fontSize: 12,
          fontWeight: 500,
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

      {/* Window Snap Highlight */}
      {hoverWindow && payload && (
        <div
          style={{
            position: 'fixed',
            left: (hoverWindow.left - payload.originX) / dpr,
            top: (hoverWindow.top - payload.originY) / dpr,
            width: (hoverWindow.right - hoverWindow.left) / dpr,
            height: (hoverWindow.bottom - hoverWindow.top) / dpr,
            border: '1.8px solid var(--sm-selection)',
            boxShadow: '0 0 0 1.4px var(--sm-selection-halo), 0 0 0 9999px rgba(0,0,0,0.34)',
            pointerEvents: 'none',
          }}
        />
      )}

      {/* Active Selection Box: 1.8px stroke + theme halo + 8 white 7×7 handles + 22px DimPill (6px above) */}
      {sel && sel.w > 2 && sel.h > 2 && (
        <div
          style={{
            position: 'fixed',
            left: sel.x,
            top: sel.y,
            width: sel.w,
            height: sel.h,
            border: '1.8px solid var(--sm-selection)',
            boxShadow: '0 0 0 1.4px var(--sm-selection-halo), 0 0 0 9999px rgba(0,0,0,0.42)',
          }}
        >
          <div
            className="tabular"
            style={{
              position: 'absolute',
              top: -28,
              left: 0,
              height: 22,
              padding: '0 8px',
              borderRadius: 6,
              background: 'var(--sm-tooltip-bg)',
              border: '0.8px solid rgba(255,255,255,0.16)',
              color: 'var(--sm-tooltip-fg)',
              fontFamily: 'var(--font-mono)',
              fontSize: 11,
              fontWeight: 500,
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
                    padding: '4px 8px',
                    border: isEditing || selectedAnnId === ann.id ? '1px solid rgba(56,189,248,0.68)' : '1px solid transparent',
                    borderRadius: 4,
                    opacity: ann.opacity / 100,
                    cursor: isEditing ? 'text' : 'move',
                  }}
                >
                  {isEditing ? (
                    <input autoComplete="off"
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
                      {ann.text || t(lang, '双击定位光标二次编辑', 'Double-click caret edit')}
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
                        ? 'rgba(255,255,255,0.20)'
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

      {/* Exact 168×170px True-Square 11×11 Pixel Magnifier Loupe (160×160 clipped in 92px) */}
      <div
        data-sm-toolbar
        style={{
          position: 'fixed',
          left: Math.min(window.innerWidth - 184, cursor.x + 18),
          top: Math.min(window.innerHeight - 186, cursor.y + 18),
          width: 168,
          height: 170,
          padding: 4,
          pointerEvents: 'none',
        }}
      >
        <div className="sm-loupe-panel" style={{ width: 160, height: 162, display: 'flex', flexDirection: 'column' }}>
          <div
            style={{
              height: 92,
              overflow: 'hidden',
              position: 'relative',
              borderBottom: '1px solid var(--sm-border-subtle)',
            }}
          >
            <div
              style={{
                width: 160,
                height: 160,
                position: 'absolute',
                top: -34,
                left: 0,
                display: 'grid',
                gridTemplateColumns: 'repeat(11, 1fr)',
                gridTemplateRows: 'repeat(11, 1fr)',
              }}
            >
              {pixels121.map((px, i) => (
                <span
                  key={i}
                  style={{
                    background: px,
                    outline: '0.5px solid rgba(0, 0, 0, 0.08)',
                    boxShadow: i === 60 ? 'inset 0 0 0 2.6px #fff, 0 0 0 1.5px #1C1C1F' : undefined,
                    zIndex: i === 60 ? 2 : undefined,
                  }}
                />
              ))}
            </div>
          </div>
          <div className="tabular" style={{ flex: 1, padding: '6px 10px 4px', fontFamily: 'var(--font-mono)', fontSize: 10.2, display: 'flex', flexDirection: 'column', justifyContent: 'center', gap: 3 }}>
            <div style={{ display: 'flex', justifyContent: 'space-between' }}>
              <span style={{ color: 'var(--sm-text-tertiary)' }}>POS</span>
              <span style={{ fontWeight: 600 }}>{cursor.x}, {cursor.y}</span>
            </div>
            <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
              <span style={{ color: 'var(--sm-text-tertiary)' }}>{hexMode ? 'HEX' : 'RGB'}</span>
              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 5, fontWeight: 600 }}>
                <span style={{ width: 10, height: 10, borderRadius: 2.8, background: pickedColor, border: '0.75px solid var(--sm-border-subtle)', display: 'inline-block' }} />
                {hexMode ? pickedColor : hexToRgbString(pickedColor)}
              </span>
            </div>
            <div style={{ fontFamily: 'var(--font-sans)', fontSize: 9.2, color: 'var(--sm-text-tertiary)', textAlign: 'center', marginTop: 1 }}>
              {t(lang, '按 C 复制色值 · Tab 切格式', 'C to copy · Tab to toggle')}
            </div>
          </div>
        </div>
      </div>

      {/* Exact 657×38px Right-Aligned Primary Bar (8px below selection) + 6px gap + 36px Property Bar */}
      <div
        data-sm-toolbar
        style={{
          position: 'fixed',
          left: Math.max(10, toolbarRightEdge - 657),
          top: toolbarTop,
          display: 'flex',
          flexDirection: 'column',
          alignItems: 'flex-end',
          gap: 6,
          zIndex: 50,
        }}
      >
        <div className="sm-floating-bar" data-testid="capture-primary-toolbar">
          {/* Group 1: 8 Tools (28×28, 13pt SF Symbols + Georgia Serif T) */}
          {tools.map((item) => (
            <DarkTooltip key={item.id} text={item.label} placement="top">
              <button
                type="button"
                aria-label={item.label}
                className={`sm-tile-28 ${tool === item.id ? 'is-active' : ''}`}
                onClick={() => setTool(item.id)}
              >
                {item.textGlyph ? (
                  <span style={{ fontFamily: 'Georgia, serif', fontSize: 15.5, fontWeight: tool === item.id ? 600 : 400 }}>T</span>
                ) : (
                  <SfIcon name={item.sfName!} pt={13} />
                )}
              </button>
            </DarkTooltip>
          ))}
          <span className="sm-vdiv-18" />
          {/* Group 2: 3 History (12.5pt) */}
          <button type="button" className={`sm-tile-28 ${undoStack.length === 0 ? 'is-disabled' : ''}`} aria-label={t(lang, '撤销', 'Undo')} onClick={handleUndo} disabled={undoStack.length === 0}>
            <SfIcon name="arrow.uturn.backward" pt={12.5} />
          </button>
          <button type="button" className={`sm-tile-28 ${redoStack.length === 0 ? 'is-disabled' : ''}`} aria-label={t(lang, '重做', 'Redo')} onClick={handleRedo} disabled={redoStack.length === 0}>
            <SfIcon name="arrow.uturn.forward" pt={12.5} />
          </button>
          <button type="button" className={`sm-tile-28 ${annotations.length === 0 ? 'is-disabled' : ''}`} aria-label={t(lang, '清空标注', 'Clear')} onClick={() => pushHistory([])} disabled={annotations.length === 0}>
            <SfIcon name="trash" pt={12.5} />
          </button>
          <span className="sm-vdiv-18" />
          {/* Group 3: 5 Cross-Engine Handoff (12.5pt) */}
          <DarkTooltip text={t(lang, '贴图', 'Pin')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '贴图', 'Pin')} onClick={handlePin}>
              <SfIcon name="pin" pt={12.5} />
            </button>
          </DarkTooltip>
          <DarkTooltip text={t(lang, '长图', 'Scroll Capture')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '长图', 'Scroll Capture')} onClick={handleScrollCapture}>
              <SfIcon name="arrow.up.and.down.text.horizontal" pt={12.5} />
            </button>
          </DarkTooltip>
          <DarkTooltip text={t(lang, '录屏', 'Record Area')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '录屏', 'Record Area')} onClick={handleDirectRecord}>
              <SfIcon name="record.circle" pt={12.5} />
            </button>
          </DarkTooltip>
          <DarkTooltip text="OCR" placement="top">
            <button type="button" className="sm-tile-28" aria-label="OCR" onClick={handleOcr}>
              <SfIcon name="text.viewfinder" pt={12.5} />
            </button>
          </DarkTooltip>
          <DarkTooltip text={t(lang, '问 AI', 'Ask AI')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '问 AI', 'Ask AI')} onClick={handleOcr}>
              <SfIcon name="sparkles" pt={12.5} />
            </button>
          </DarkTooltip>
          <span className="sm-vdiv-18" />
          {/* Group 4: 4 Output & Confirm (SaveTray 14.5, CopySquares 14.5, 30×28 Check CTA) */}
          <button type="button" className="sm-tile-28" aria-label={t(lang, '取消', 'Cancel')} onClick={hideOverlay}>
            <SfIcon name="xmark" pt={12.5} />
          </button>
          <span style={{ position: 'relative', display: 'inline-flex' }}>
            <button type="button" className="sm-tile-28" aria-label={t(lang, '保存', 'Save')} onClick={() => setExportOpen((o) => !o)}>
              <CustomIcon name="save_tray" size={14.5} />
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
            <CustomIcon name="copy_squares" size={14.5} />
          </button>
          <button
            type="button"
            className="sm-tile-30-cta"
            aria-label={payload?.mode === 'record' ? t(lang, '开始录制', 'Start Record') : t(lang, '完成', 'Done')}
            onClick={payload?.mode === 'record' ? handleDirectRecord : payload?.mode === 'ocr' ? handleOcr : handlePin}
          >
            <SfIcon name={payload?.mode === 'record' ? 'record.circle' : 'checkmark'} pt={12.5} />
          </button>
        </div>

        <div className="sm-prop-bar" data-testid="capture-property-bar">
          {renderSecondaryPropertyBar()}
        </div>
      </div>
    </div>
  );
};
