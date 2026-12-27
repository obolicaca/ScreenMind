import React, { useEffect, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import {
  compositeImageWithAnnotationsToDataUrl,
  constrainShapeBox,
  hitTestAnnotation,
  isEventOverWheelPassthrough,
  nextStepNumber,
  pushAnnotationHistory,
  renderAnnotationsOntoCanvas,
  resolveAnnotationFontFamily,
  sample11x11FromCanvas,
  scaleSelectedAnnotationBySteps,
  ScrollWheelRouter,
  snapLineEndpoint,
  WheelStepperFilter,
  type AnnotationToolId,
  type BlurMaskStyle,
  type LineKind,
  type ShapeFill,
  type ShapeKind,
  type VectorAnnotation,
} from '../shared/AnnotationEngine';
import { AnnotationSelectionOverlay, EraserRingCursor } from '../shared/AnnotationSelectionOverlay';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { CompactPopover, DarkTooltip, emitToast, ThemedSelect, UnifiedExportPopover } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent } from '../shared/tauriBridge';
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

type HandleId = 'nw' | 'n' | 'ne' | 'w' | 'e' | 'sw' | 's' | 'se';

export interface SelectionOverlaySettings {
  completePinAndCopy?: boolean;
  maskStyle?: BlurMaskStyle;
  exportSaveMode?: 'default_directory' | 'ask_every_time';
  autoCopyAfterOcr?: boolean;
  mergeOcrLineBreaks?: boolean;
  recordingFps?: 30 | 60;
  captureSystemAudio?: boolean;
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
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 06 & Section 08 Stage 1:
 * - Multi-monitor frozen selection + DWM window snap + 8 resize handles + move + nudge
 * - Local zero-IPC 168×170 11×11 pixel magnifier loupe
 * - Full 8-tool real drag vector drawing (with true Gaussian blur / mosaic, inline rich text, dual-mode eraser, 60-step Undo/Redo)
 * - Lossless physical-resolution composite PNG pipeline for Pin / OCR / Ask AI / Export / Copy / Done
 */
export const SelectionOverlayWindow: React.FC<{
  lang: AppLanguageId;
  initialMode?: 'capture' | 'ocr' | 'record' | 'colorPicker';
  settings?: SelectionOverlaySettings;
}> = ({ lang, initialMode, settings }) => {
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
  const [selAction, setSelAction] = useState<
    | null
    | { kind: 'draw'; sx: number; sy: number; moved: boolean }
    | { kind: 'move'; ox: number; oy: number; init: Rect }
    | { kind: 'resize'; handle: HandleId; ox: number; oy: number; init: Rect }
  >(null);
  const [cursor, setCursor] = useState<{ x: number; y: number }>({ x: 320, y: 240 });
  const [hexMode, setHexMode] = useState(true);
  const [pickedColor, setPickedColor] = useState('#0A84FF');
  const [loupePixels, setLoupePixels] = useState<string[]>([]);
  const [defaultScreenshotDir, setDefaultScreenshotDir] = useState('%USERPROFILE%\\Pictures\\ScreenMind');

  // Offscreen frozen desktop canvas (zero-IPC 60fps loupe + true blur/mosaic + lossless composite)
  const frozenCanvasRef = useRef<HTMLCanvasElement | null>(null);
  const liveCanvasRef = useRef<HTMLCanvasElement | null>(null);
  const wheelFilterRef = useRef(new WheelStepperFilter());

  // Blueprint Section 08 Stage 1 Recording Setup & Stage 2A 3s Countdown state
  type RecPreset = 'full' | 'free' | '16:9' | '9:16' | '4:3' | '3:4' | '1:1' | '21:9';
  type RecDragMode =
    | { kind: 'move'; ox: number; oy: number; init: Rect }
    | { kind: 'resize'; handle: HandleId; ox: number; oy: number; init: Rect }
    | { kind: 'draw'; sx: number; sy: number };
  const [recPreset, setRecPreset] = useState<RecPreset>('full');
  const [recSysAudio, setRecSysAudio] = useState(settings?.captureSystemAudio ?? true);
  const [recMicAudio, setRecMicAudio] = useState(false);
  const [recClickRipple, setRecClickRipple] = useState(true);
  const [recKeystroke, setRecKeystroke] = useState(true);
  const [recCountdownOn, setRecCountdownOn] = useState(true);
  const [recFps, setRecFps] = useState<30 | 60>(settings?.recordingFps ?? 60);
  const [recCountdownVal, setRecCountdownVal] = useState<number | null>(null);
  const [recDrag, setRecDrag] = useState<RecDragMode | null>(null);

  const buildFullScreenRecordRect = (): Rect => {
    const vw = typeof window !== 'undefined' && window.innerWidth > 200 ? window.innerWidth : 1280;
    const vh = typeof window !== 'undefined' && window.innerHeight > 200 ? window.innerHeight : 720;
    return { x: 0, y: 0, w: vw, h: vh };
  };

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

  // Dual-layer annotation state (starts with null tool in Tauri so dragging inside selection moves it;
  // in non-Tauri jsdom preview/tests starts with 'shape' so toolbar & property bar are immediately inspectable)
  const [tool, setTool] = useState<AnnotationToolId | null>(() => (isTauriRuntime() ? null : 'shape'));
  const [color, setColor] = useState('#E30000');
  const [customHex, setCustomHex] = useState('#E30000');
  const [paletteOpen, setPaletteOpen] = useState(false);
  const [pickingPaletteColor, setPickingPaletteColor] = useState(false);
  const [exportOpen, setExportOpen] = useState(false);
  // Part 1: Floating toolbar drag memory (top-right anchored so expanding/collapsing property bar never bounces back)
  const [userCaptureBarPos, setUserCaptureBarPos] = useState<{ right: number; top: number } | null>(null);
  const [captureBarDrag, setCaptureBarDrag] = useState<{ ox: number; oy: number; initRight: number; initTop: number } | null>(null);
  const [userRecBarPos, setUserRecBarPos] = useState<{ right: number; top: number } | null>(null);
  const [recBarDrag, setRecBarDrag] = useState<{ ox: number; oy: number; initRight: number; initTop: number } | null>(null);

  const isToolbarEdgeOrBlank = (e: React.MouseEvent<HTMLElement>) => {
    const rect = e.currentTarget.getBoundingClientRect();
    const edgePad = 6.5;
    const onEdge =
      e.clientX - rect.left <= edgePad ||
      rect.right - e.clientX <= edgePad ||
      e.clientY - rect.top <= edgePad ||
      rect.bottom - e.clientY <= edgePad;
    if (onEdge) return true;
    const target = e.target as HTMLElement;
    return !target.closest('button, input, textarea, select, [role="button"]');
  };

  useEffect(() => {
    if (!captureBarDrag && !recBarDrag) return;
    const onMove = (e: MouseEvent) => {
      const vw = window.innerWidth || 1440;
      const vh = window.innerHeight || 900;
      if (captureBarDrag) {
        const dx = e.clientX - captureBarDrag.ox;
        const dy = e.clientY - captureBarDrag.oy;
        const nextRight = Math.max(10, Math.min(vw - 260, captureBarDrag.initRight - dx));
        const nextTop = Math.max(10, Math.min(vh - 48, captureBarDrag.initTop + dy));
        setUserCaptureBarPos({ right: nextRight, top: nextTop });
      }
      if (recBarDrag) {
        const dx = e.clientX - recBarDrag.ox;
        const dy = e.clientY - recBarDrag.oy;
        const nextRight = Math.max(10, Math.min(vw - 260, recBarDrag.initRight - dx));
        const nextTop = Math.max(10, Math.min(vh - 96, recBarDrag.initTop + dy));
        setUserRecBarPos({ right: nextRight, top: nextTop });
      }
    };
    const onUp = () => {
      setCaptureBarDrag(null);
      setRecBarDrag(null);
    };
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [captureBarDrag, recBarDrag]);

  const [strokeWidth, setStrokeWidth] = useState(4);
  const [opacity, setOpacity] = useState(100);
  const [shapeKind, setShapeKind] = useState<ShapeKind>('rect');
  const [shapeFill, setShapeFill] = useState<ShapeFill>('outline');
  const [lineKind, setLineKind] = useState<LineKind>('arrow');
  const [blurRadius, setBlurRadius] = useState(16);
  const [blurShape, setBlurShape] = useState<'rect' | 'oval'>('rect');
  const [maskStyle, setMaskStyle] = useState<BlurMaskStyle>(settings?.maskStyle ?? 'frosted_gaussian');
  const [stepNext, setStepNext] = useState(1);
  const [stepSize, setStepSize] = useState<'S' | 'M' | 'L'>('M');
  const [fontFamily, setFontFamily] = useState(ANNOTATION_TEXT_FONTS_10[0]);
  const [fontSize, setFontSize] = useState(16);
  const [textBold, setTextBold] = useState(true);
  const [textItalic, setTextItalic] = useState(false);
  const [textUnderline, setTextUnderline] = useState(false);
  const [eraserMode, setEraserMode] = useState<'partial' | 'whole'>('partial');
  const [eraserSize, setEraserSize] = useState(18);
  const [eraserCursorPos, setEraserCursorPos] = useState<{ x: number; y: number } | null>(null);

  const [annotations, setAnnotations] = useState<VectorAnnotation[]>([]);
  const [draftAnn, setDraftAnn] = useState<VectorAnnotation | null>(null);
  const [dragOrigin, setDragOrigin] = useState<{ x: number; y: number } | null>(null);
  const [movingText, setMovingText] = useState<{ id: string; ox: number; oy: number; initX: number; initY: number } | null>(null);
  const preMoveSnapshotRef = useRef<VectorAnnotation[] | null>(null);
  const hoveredWindowRef = useRef<DetectedWindowRect | undefined>(undefined);
  const [undoStack, setUndoStack] = useState<VectorAnnotation[][]>([]);
  const [redoStack, setRedoStack] = useState<VectorAnnotation[][]>([]);
  const [editingTextId, setEditingTextId] = useState<string | null>(null);
  const [selectedAnnId, setSelectedAnnId] = useState<string | null>(null);
  const ime = useImeGuard();

  useEffect(() => {
    if (settings?.maskStyle) setMaskStyle(settings.maskStyle);
    if (typeof settings?.captureSystemAudio === 'boolean') setRecSysAudio(settings.captureSystemAudio);
    if (settings?.recordingFps === 30 || settings?.recordingFps === 60) setRecFps(settings.recordingFps);
  }, [settings?.maskStyle, settings?.captureSystemAudio, settings?.recordingFps]);

  useEffect(() => {
    safeInvoke<string>('resolve_export_directory', { category: 'screenshot' }).then((p) => {
      if (p) setDefaultScreenshotDir(p);
    });
  }, []);

  useEffect(() => {
    if (initialMode === 'record') {
      setRecPreset('full');
      setSel(buildFullScreenRecordRect());
    }
    safeInvoke<SelectionPayload>('get_last_selection_payload').then((initial) => {
      if (initial) {
        setPayload(initial);
        setRecCountdownVal(null);
        setRecPreset('full');
        setSel(initial.mode === 'record' ? buildFullScreenRecordRect() : null);
      }
    });
    return subscribeEvent<SelectionPayload>('screenmind://selection-ready', (data) => {
      frozenCanvasRef.current = null;
      setPayload(data);
      setRecCountdownVal(null);
      setRecPreset('full');
      setSel(data.mode === 'record' ? buildFullScreenRecordRect() : null);
      setTool(null);
      setAnnotations([]);
      setDraftAnn(null);
      setUndoStack([]);
      setRedoStack([]);
      setEditingTextId(null);
      setSelectedAnnId(null);
      setEraserCursorPos(null);
      setStepNext(1);
      setPaletteOpen(false);
      setPickingPaletteColor(false);
      setExportOpen(false);
      if (typeof window !== 'undefined') window.focus();
    });
  }, []);

  const bgSrc = payload?.path && isTauriRuntime() ? convertFileSrc(payload.path) : null;
  const dpr = typeof window !== 'undefined' && window.devicePixelRatio ? window.devicePixelRatio : 1;

  // Hydrate offscreen frozen snapshot canvas for zero-IPC loupe + true blur/mosaic + lossless composite
  useEffect(() => {
    if (!bgSrc) {
      frozenCanvasRef.current = null;
      return;
    }
    let cancelled = false;
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => {
      if (cancelled) return;
      const c = document.createElement('canvas');
      c.width = img.naturalWidth || payload?.width || window.innerWidth;
      c.height = img.naturalHeight || payload?.height || window.innerHeight;
      const ctx = c.getContext('2d', { willReadFrequently: true });
      if (ctx) {
        ctx.drawImage(img, 0, 0, c.width, c.height);
        frozenCanvasRef.current = c;
      }
    };
    img.src = bgSrc;
    return () => {
      cancelled = true;
    };
  }, [bgSrc, payload?.width, payload?.height]);

  // Keep live WYSIWYG annotation canvas synchronized inside selection box
  useEffect(() => {
    const canvas = liveCanvasRef.current;
    if (!canvas || !sel || sel.w <= 2 || sel.h <= 2) return;
    const cw = Math.max(1, Math.round(sel.w * dpr));
    const ch = Math.max(1, Math.round(sel.h * dpr));
    if (canvas.width !== cw || canvas.height !== ch) {
      canvas.width = cw;
      canvas.height = ch;
    }
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.clearRect(0, 0, cw, ch);

    const allAnns = draftAnn ? [...annotations, draftAnn] : annotations;
    if (allAnns.length === 0) return;

    // Prepare cropped backdrop canvas ONLY when any blur/mosaic exists (for true real-time blur/mosaic preview)
    let cropBackdrop: HTMLCanvasElement | null = null;
    if (frozenCanvasRef.current && allAnns.some((a) => a.tool === 'gaussianBlur')) {
      const fc = frozenCanvasRef.current;
      const vw = Math.max(1, window.innerWidth);
      const vh = Math.max(1, window.innerHeight);
      const sx = (sel.x / vw) * fc.width;
      const sy = (sel.y / vh) * fc.height;
      const sw = Math.max(1, (sel.w / vw) * fc.width);
      const sh = Math.max(1, (sel.h / vh) * fc.height);
      const tmp = document.createElement('canvas');
      tmp.width = cw;
      tmp.height = ch;
      const tctx = tmp.getContext('2d');
      if (tctx) {
        tctx.drawImage(fc, sx, sy, sw, sh, 0, 0, cw, ch);
        cropBackdrop = tmp;
      }
    }

    renderAnnotationsOntoCanvas(ctx, cw, ch, allAnns, dpr, dpr, cropBackdrop, editingTextId);
  }, [sel, annotations, draftAnn, editingTextId, dpr]);

  const hideOverlay = async (cancelled = false) => {
    setRecCountdownVal(null);
    setPaletteOpen(false);
    setExportOpen(false);
    setEditingTextId(null);
    if (isTauriRuntime()) {
      await getCurrentWindow().hide();
      if (cancelled) {
        await safeInvoke('notify_selection_cancelled');
      }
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
      includeSystemAudio: recSysAudio,
      includeMicAudio: recMicAudio,
      clickRipple: recClickRipple,
      keystrokeHud: recKeystroke,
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
    }, 1000);
    return () => window.clearTimeout(id);
  }, [recCountdownVal]);

  const finishEditingText = (pruneEmpty = true) => {
    if (!editingTextId) return;
    const finishedId = editingTextId;
    if (pruneEmpty) {
      const target = annotations.find((a) => a.id === finishedId);
      if (target && target.tool === 'text' && !(target.text || '').trim()) {
        setAnnotations((prev) => prev.filter((a) => a.id !== finishedId));
        if (selectedAnnId === finishedId) setSelectedAnnId(null);
      }
    }
    setEditingTextId(null);
  };

  const liveStyleRef = useRef({ strokeWidth, fontSize, blurRadius, eraserSize, stepSize });
  liveStyleRef.current = { strokeWidth, fontSize, blurRadius, eraserSize, stepSize };

  const applyStyleToActiveAnnotation = (
    patch: Partial<VectorAnnotation>,
    allowedTools?: AnnotationToolId[],
  ) => {
    const activeId = editingTextId ?? selectedAnnId;
    if (!activeId) return;
    setAnnotations((prev) =>
      prev.map((a) => {
        if (a.id !== activeId) return a;
        if (allowedTools && !allowedTools.includes(a.tool as AnnotationToolId)) return a;
        return { ...a, ...patch };
      }),
    );
  };

  const pushHistory = (next: VectorAnnotation[], customNextStep?: number) => {
    setUndoStack((u) => pushAnnotationHistory(u, annotations));
    setRedoStack([]);
    setAnnotations(next);
    setStepNext(customNextStep !== undefined ? customNextStep : nextStepNumber(next));
  };

  const handleUndo = () => {
    if (undoStack.length === 0) return;
    const prev = undoStack[undoStack.length - 1];
    setRedoStack((r) => [...r, annotations]);
    setUndoStack((u) => u.slice(0, -1));
    setAnnotations(prev);
    setStepNext(nextStepNumber(prev));
    if (selectedAnnId && !prev.some((a) => a.id === selectedAnnId)) setSelectedAnnId(null);
    if (editingTextId && !prev.some((a) => a.id === editingTextId)) setEditingTextId(null);
  };

  const handleRedo = () => {
    if (redoStack.length === 0) return;
    const next = redoStack[redoStack.length - 1];
    setUndoStack((u) => pushAnnotationHistory(u, annotations));
    setRedoStack((r) => r.slice(0, -1));
    setAnnotations(next);
    setStepNext(nextStepNumber(next));
    if (selectedAnnId && !next.some((a) => a.id === selectedAnnId)) setSelectedAnnId(null);
    if (editingTextId && !next.some((a) => a.id === editingTextId)) setEditingTextId(null);
  };

  const hoverWindow =
    !selAction && !sel && payload
      ? payload.windows.find(
          (w) =>
            cursor.x * dpr + payload.originX >= w.left &&
            cursor.x * dpr + payload.originX <= w.right &&
            cursor.y * dpr + payload.originY >= w.top &&
            cursor.y * dpr + payload.originY <= w.bottom,
        )
      : undefined;

  /**
   * Computes physical crop rect and losslessly composites frozen snapshot + ALL vector annotations
   * into a full-resolution PNG data URL + persisted temp file path.
   */
  const commitCompositeRegion = async (overrideRect?: Rect): Promise<{
    path: string;
    pngDataUrl: string | null;
    x: number;
    y: number;
    w: number;
    h: number;
  } | null> => {
    if (!payload) return null;
    const activeRect = overrideRect ?? (sel
      ? sel
      : hoverWindow
        ? {
            x: (hoverWindow.left - payload.originX) / dpr,
            y: (hoverWindow.top - payload.originY) / dpr,
            w: (hoverWindow.right - hoverWindow.left) / dpr,
            h: (hoverWindow.bottom - hoverWindow.top) / dpr,
          }
        : { x: 0, y: 0, w: window.innerWidth, h: window.innerHeight });

    const phys = {
      x: Math.round(payload.originX + activeRect.x * dpr),
      y: Math.round(payload.originY + activeRect.y * dpr),
      w: Math.max(16, Math.round(activeRect.w * dpr)),
      h: Math.max(16, Math.round(activeRect.h * dpr)),
    };
    await safeInvoke('save_last_capture_rect', {
      x: phys.x,
      y: phys.y,
      width: phys.w,
      height: phys.h,
    });

    // Lossless composite path when frozen snapshot canvas is loaded
    if (frozenCanvasRef.current && activeRect.w > 2 && activeRect.h > 2) {
      const fc = frozenCanvasRef.current;
      const vw = Math.max(1, window.innerWidth);
      const vh = Math.max(1, window.innerHeight);
      const crop = {
        sx: Math.max(0, Math.round((activeRect.x / vw) * fc.width)),
        sy: Math.max(0, Math.round((activeRect.y / vh) * fc.height)),
        sw: Math.max(16, Math.round((activeRect.w / vw) * fc.width)),
        sh: Math.max(16, Math.round((activeRect.h / vh) * fc.height)),
      };
      const dataUrl = compositeImageWithAnnotationsToDataUrl(
        fc,
        crop,
        activeRect.w,
        activeRect.h,
        annotations,
      );
      if (dataUrl) {
        const savedPath = await safeInvoke<string>('save_base64_png_temp', { pngBase64: dataUrl });
        if (savedPath) {
          return { path: savedPath, pngDataUrl: dataUrl, ...phys };
        }
      }
    }

    // Fallback when running without loaded canvas (e.g. unit test / non-frozen fallback)
    const cap = await safeInvoke<{ path: string; width: number; height: number }>('capture_region_png', {
      x: phys.x,
      y: phys.y,
      width: phys.w,
      height: phys.h,
    });
    return cap ? { path: cap.path, pngDataUrl: null, ...phys } : null;
  };

  const handlePin = async () => {
    setEditingTextId(null);
    const cap = await commitCompositeRegion();
    if (cap) {
      await safeInvoke('create_pin_window', {
        imagePath: cap.path,
        x: cap.x,
        y: cap.y,
        width: Math.round(cap.w / dpr),
        height: Math.round(cap.h / dpr),
      });
    }
    await hideOverlay();
  };

  const handleCopy = async () => {
    setEditingTextId(null);
    const cap = await commitCompositeRegion();
    if (cap) {
      await safeInvoke('ingest_capture_to_clipboard', {
        imagePath: cap.path,
        ocrText: null,
        copyImageToSystem: true,
      });
      emitToast(t(lang, '已复制截图（含标注）至剪贴板', 'Copied annotated screenshot to clipboard'));
    }
    await hideOverlay();
  };

  const handleCompleteDone = async () => {
    setEditingTextId(null);
    const cap = await commitCompositeRegion();
    if (cap) {
      const pinAndCopy = settings?.completePinAndCopy ?? true;
      await safeInvoke('ingest_capture_to_clipboard', {
        imagePath: cap.path,
        ocrText: null,
        copyImageToSystem: true,
      });
      if (pinAndCopy) {
        await safeInvoke('create_pin_window', {
          imagePath: cap.path,
          x: cap.x,
          y: cap.y,
          width: Math.round(cap.w / dpr),
          height: Math.round(cap.h / dpr),
        });
        emitToast(t(lang, '已完成：贴图置顶并复制至剪贴板', 'Pinned & copied to clipboard'));
      } else {
        emitToast(t(lang, '已复制截图至剪贴板', 'Copied to clipboard'));
      }
    }
    await hideOverlay();
  };

  const handleOcrOrAskAi = async (focusAi: boolean, overrideRect?: Rect) => {
    finishEditingText(true);
    const cap = await commitCompositeRegion(overrideRect);
    if (cap) {
      if (isTauriRuntime()) {
        // Run overlay hide + Windows.Media.Ocr + clipboard ingest + OCR Split foreground restore
        // atomically in Rust so hidden-WebView2 throttling can never stall re-capture handoff.
        await safeInvoke<string>('complete_ocr_selection', {
          imagePath: cap.path,
          focusAi,
        });
        setRecCountdownVal(null);
        setPaletteOpen(false);
        setExportOpen(false);
        setEditingTextId(null);
        return;
      }
      const ocr = await safeInvoke<{ text: string }>('run_ocr_on_file', { path: cap.path });
      const text = ocr?.text || '';
      await safeInvoke('expand_active_ai_to_split', {
        payload: {
          imagePath: cap.path,
          ocrText: text,
          prompt: null,
          messages: [],
          focusAi,
        },
      });
    }
    await hideOverlay(false);
  };

  const handleExportFormat = async (fmt: string, explicitMode?: 'quick' | 'save_as') => {
    setEditingTextId(null);
    setExportOpen(false);
    const cap = await commitCompositeRegion();
    if (!cap) {
      await hideOverlay();
      return;
    }
    const mode = explicitMode ?? (settings?.exportSaveMode === 'ask_every_time' ? 'save_as' : 'quick');
    const saved = await safeInvoke<string | null>('export_payload', {
      category: 'screenshot',
      format: fmt === 'jpg' ? 'jpg' : 'png',
      mode,
      sourcePath: cap.pngDataUrl ? null : cap.path,
      textContent: null,
      pngBase64: cap.pngDataUrl,
      suggestedName: null,
    });
    if (saved) {
      emitToast(t(lang, `已导出至 ${saved}`, `Exported to ${saved}`));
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
    await new Promise((resolve) => window.setTimeout(resolve, 140));
    await safeInvoke('start_screen_recording', {
      x: rect.x,
      y: rect.y,
      width: rect.w,
      height: rect.h,
      fps: settings?.recordingFps ?? 60,
      includeSystemAudio: settings?.captureSystemAudio ?? true,
      includeMicAudio: false,
      clickRipple: true,
      keystrokeHud: true,
    });
    await safeInvoke('open_recorder_hud');
  };

  const handleScrollCapture = async () => {
    const rect = sel && payload
      ? {
          x: Math.round(payload.originX + sel.x * dpr),
          y: Math.round(payload.originY + sel.y * dpr),
          width: Math.max(64, Math.round(sel.w * dpr)),
          height: Math.max(64, Math.round(sel.h * dpr)),
        }
      : null;
    if (rect) {
      await safeInvoke('save_last_capture_rect', rect);
    }
    await hideOverlay();
    await new Promise((resolve) => window.setTimeout(resolve, 120));
    await safeInvoke('start_scroll_capture', {
      x: rect?.x ?? 0,
      y: rect?.y ?? 0,
      width: rect?.width ?? 0,
      height: rect?.height ?? 0,
      direction: 'vertical',
      autoScroll: false,
    });
    await safeInvoke('open_scroll_overlay_windows', {
      x: rect?.x ?? 120,
      y: rect?.y ?? 120,
      width: rect?.width ?? 640,
      height: rect?.height ?? 480,
    });
  };

  // Escape priority unwind (macOS 0a55747) + keyboard shortcuts
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (ime.isComposing(e)) return;
      if (editingTextId) {
        if (e.key === 'Escape') {
          e.preventDefault();
          finishEditingText(true);
        }
        return;
      }
      if (e.key === 'Escape') {
        e.preventDefault();
        if (pickingPaletteColor) {
          setPickingPaletteColor(false);
        } else if (paletteOpen) {
          setPaletteOpen(false);
        } else if (exportOpen) {
          setExportOpen(false);
        } else if (recCountdownVal !== null) {
          setRecCountdownVal(null);
        } else if (selectedAnnId !== null) {
          setSelectedAnnId(null);
        } else if (tool !== null && payload?.mode !== 'record' && isTauriRuntime()) {
          setTool(null);
        } else if (sel && payload?.mode !== 'record') {
          setSel(null);
          setAnnotations([]);
          setDraftAnn(null);
          setUndoStack([]);
          setRedoStack([]);
          setStepNext(1);
        } else {
          void hideOverlay(true);
        }
      } else if ((e.key === 'Delete' || e.key === 'Backspace') && selectedAnnId && !editingTextId && payload?.mode !== 'record') {
        e.preventDefault();
        pushHistory(annotations.filter((a) => a.id !== selectedAnnId));
        setSelectedAnnId(null);
      } else if (e.code === 'Space' && payload?.mode === 'record' && recCountdownVal === null) {
        e.preventDefault();
        applyRecordPreset('full');
      } else if (e.key === 'Tab') {
        e.preventDefault();
        setHexMode((m) => !m);
      } else if (e.ctrlKey && e.key.toLowerCase() === 'c' && sel) {
        e.preventDefault();
        void handleCopy();
      } else if (e.ctrlKey && e.key.toLowerCase() === 's' && sel) {
        e.preventDefault();
        void handleExportFormat('png', e.shiftKey ? 'save_as' : 'quick');
      } else if (e.key === 'Enter' && payload?.mode === 'record' && recCountdownVal === null) {
        e.preventDefault();
        beginRecordingFlow();
      } else if (e.key === 'Enter' && sel && payload?.mode !== 'record') {
        e.preventDefault();
        if (payload?.mode === 'ocr') void handleOcrOrAskAi(false);
        else void handleCompleteDone();
      } else if (e.key.toLowerCase() === 'c' && !e.ctrlKey) {
        const val = hexMode ? pickedColor : `rgb(${hexToRgbString(pickedColor)})`;
        void safeInvoke('write_text_to_clipboard', { text: val });
        emitToast(t(lang, `已复制色值 ${val}`, `Copied ${val}`));
        if (payload?.mode === 'colorPicker') {
          void hideOverlay();
        }
      } else if (e.ctrlKey && e.key.toLowerCase() === 'z') {
        e.preventDefault();
        if (e.shiftKey) handleRedo();
        else handleUndo();
      } else if (sel && ['ArrowLeft', 'ArrowRight', 'ArrowUp', 'ArrowDown'].includes(e.key)) {
        e.preventDefault();
        const step = e.shiftKey ? 10 : 1;
        const dx = e.key === 'ArrowLeft' ? -step : e.key === 'ArrowRight' ? step : 0;
        const dy = e.key === 'ArrowUp' ? -step : e.key === 'ArrowDown' ? step : 0;
        setSel((prev) =>
          prev
            ? {
                ...prev,
                x: Math.max(0, Math.min(window.innerWidth - prev.w, prev.x + dx)),
                y: Math.max(0, Math.min(window.innerHeight - prev.h, prev.y + dy)),
              }
            : null,
        );
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [pickedColor, hexMode, sel, tool, editingTextId, selectedAnnId, paletteOpen, pickingPaletteColor, exportOpen, recCountdownVal, undoStack, redoStack, annotations, lang, payload, ime]);

  // Unified scroll-wheel routing (ScrollWheelRouter + WheelStepperFilter):
  // supportsCanvasZoom = false -> only adjusts active tool / selected annotation, never zooms.
  const handleWheel = (e: React.WheelEvent) => {
    const action = ScrollWheelRouter.route({
      isOverPassthroughRegion: isEventOverWheelPassthrough(e.target),
      ctrlPressed: e.ctrlKey,
      hasActiveAnnotationTool: Boolean(tool),
      hasSelectedAnnotation: Boolean(selectedAnnId || editingTextId),
      supportsCanvasZoom: false,
    });
    if (action !== 'adjustAnnotation') return;
    const steps = wheelFilterRef.current.feed(e.deltaY, { deltaMode: e.deltaMode });
    if (steps === 0) return;
    e.preventDefault();
    if (!tool) {
      const targetId = editingTextId ?? selectedAnnId;
      if (!targetId) return;
      setAnnotations((prev) =>
        prev.map((a) => {
          if (a.id !== targetId) return a;
          const patch = scaleSelectedAnnotationBySteps(a, steps);
          return patch ? { ...a, ...patch } : a;
        }),
      );
      return;
    }
    if (tool === 'text') {
      const next = Math.max(10, Math.min(72, Math.round(liveStyleRef.current.fontSize + steps)));
      liveStyleRef.current.fontSize = next;
      setFontSize(next);
      applyStyleToActiveAnnotation({ fontSize: next }, ['text']);
    } else if (tool === 'gaussianBlur') {
      const next = Math.max(4, Math.min(42, Math.round(liveStyleRef.current.blurRadius + steps * 2)));
      liveStyleRef.current.blurRadius = next;
      setBlurRadius(next);
      applyStyleToActiveAnnotation({ blurRadius: next }, ['gaussianBlur']);
      if (draftAnn?.tool === 'gaussianBlur') setDraftAnn((d) => (d ? { ...d, blurRadius: next } : null));
    } else if (tool === 'eraser') {
      const next = Math.max(3, Math.min(48, Math.round(liveStyleRef.current.eraserSize + steps * 2)));
      liveStyleRef.current.eraserSize = next;
      setEraserSize(next);
    } else if (tool === 'stepCounter') {
      const order: ('S' | 'M' | 'L')[] = ['S', 'M', 'L'];
      const curIdx = order.indexOf(liveStyleRef.current.stepSize);
      const next = order[Math.max(0, Math.min(2, curIdx + (steps > 0 ? 1 : -1)))];
      liveStyleRef.current.stepSize = next;
      setStepSize(next);
      applyStyleToActiveAnnotation({ stepSize: next }, ['stepCounter']);
    } else {
      const next = Math.max(1, Math.min(18, Math.round(liveStyleRef.current.strokeWidth + steps)));
      liveStyleRef.current.strokeWidth = next;
      setStrokeWidth(next);
      applyStyleToActiveAnnotation({ strokeWidth: next }, ['shape', 'lineArrow', 'pen', 'highlighter']);
      if (draftAnn && ['shape', 'lineArrow', 'pen', 'highlighter'].includes(draftAnn.tool)) {
        setDraftAnn((d) => (d ? { ...d, strokeWidth: next } : null));
      }
    }
  };

  // Start real drag annotation inside selection
  const beginAnnotationDrag = (lx: number, ly: number) => {
    if (tool === 'eraser') {
      setSelectedAnnId(null);
      if (eraserMode === 'whole') {
        const hitIdx = [...annotations].reverse().findIndex((a) => hitTestAnnotation(a, lx, ly, Math.max(8, eraserSize / 2)));
        if (hitIdx >= 0) {
          const targetIdx = annotations.length - 1 - hitIdx;
          pushHistory(annotations.filter((_, i) => i !== targetIdx));
        }
        setDragOrigin({ x: lx, y: ly });
        return;
      }
      const id = `erase-${Date.now()}`;
      setDragOrigin({ x: lx, y: ly });
      setDraftAnn({
        id,
        tool: 'eraserStroke',
        x: lx,
        y: ly,
        w: 0,
        h: 0,
        points: [{ x: lx, y: ly }],
        color: '#000000',
        strokeWidth: eraserSize,
        eraserSize,
        opacity: 100,
      });
      return;
    }

    if (tool === 'text') {
      // Check if clicking an existing text annotation to drag-move it
      const existing = [...annotations].reverse().find((a) => a.tool === 'text' && hitTestAnnotation(a, lx, ly, 4));
      if (existing) {
        setSelectedAnnId(existing.id);
        setMovingText({ id: existing.id, ox: lx, oy: ly, initX: existing.x, initY: existing.y });
        return;
      }
      // Finalize/prune previous inline text before placing the next text annotation (locking the previous one)
      const baseList =
        editingTextId
          ? annotations.filter((a) => !(a.id === editingTextId && a.tool === 'text' && !(a.text || '').trim()))
          : annotations;
      const id = `ann-${Date.now()}-${baseList.length}`;
      const next: VectorAnnotation = {
        id,
        tool: 'text',
        x: lx,
        y: ly,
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
      pushHistory([...baseList, next]);
      setEditingTextId(id);
      setSelectedAnnId(id);
      return;
    }

    // Starting a new annotation locks any previously selected annotation so wheel adjustments only target the new one
    finishEditingText(true);
    setSelectedAnnId(null);

    if (tool === 'stepCounter') {
      const id = `ann-${Date.now()}-${annotations.length}`;
      const next: VectorAnnotation = {
        id,
        tool: 'stepCounter',
        x: lx,
        y: ly,
        w: 26,
        h: 26,
        color,
        strokeWidth,
        opacity,
        stepNum: stepNext,
        stepSize,
      };
      pushHistory([...annotations, next], stepNext + 1);
      setSelectedAnnId(id);
      return;
    }

    const id = `ann-${Date.now()}-${annotations.length}`;
    setDragOrigin({ x: lx, y: ly });
    if (tool === 'pen' || tool === 'highlighter') {
      setDraftAnn({
        id,
        tool,
        x: lx,
        y: ly,
        w: 0,
        h: 0,
        points: [{ x: lx, y: ly }],
        color,
        strokeWidth,
        opacity: tool === 'highlighter' ? Math.min(opacity, 42) : opacity,
      });
    } else if (tool === 'lineArrow') {
      setDraftAnn({
        id,
        tool: 'lineArrow',
        x: lx,
        y: ly,
        x2: lx,
        y2: ly,
        w: 0,
        h: 0,
        color,
        strokeWidth,
        opacity,
        lineKind,
      });
    } else if (tool === 'gaussianBlur') {
      setDraftAnn({
        id,
        tool: 'gaussianBlur',
        x: lx,
        y: ly,
        w: 0,
        h: 0,
        color,
        strokeWidth,
        opacity: 100,
        blurRadius,
        blurShape,
        maskStyle,
      });
    } else {
      setDraftAnn({
        id,
        tool: 'shape',
        x: lx,
        y: ly,
        w: 0,
        h: 0,
        color,
        strokeWidth,
        opacity,
        shapeKind,
        shapeFill,
      });
    }
  };

  const updateAnnotationDrag = (lx: number, ly: number, shiftKey: boolean) => {
    if (movingText) {
      const dx = lx - movingText.ox;
      const dy = ly - movingText.oy;
      setAnnotations((prev) =>
        prev.map((a) => (a.id === movingText.id ? { ...a, x: movingText.initX + dx, y: movingText.initY + dy } : a)),
      );
      return;
    }
    if (!dragOrigin) return;
    if (tool === 'eraser' && eraserMode === 'whole') {
      const hitIdx = [...annotations].reverse().findIndex((a) => hitTestAnnotation(a, lx, ly, Math.max(8, eraserSize / 2)));
      if (hitIdx >= 0) {
        const targetIdx = annotations.length - 1 - hitIdx;
        pushHistory(annotations.filter((_, i) => i !== targetIdx));
      }
      return;
    }
    if (!draftAnn) return;

    if (draftAnn.tool === 'pen' || draftAnn.tool === 'highlighter' || draftAnn.tool === 'eraserStroke') {
      const pts = draftAnn.points || [];
      const last = pts[pts.length - 1];
      if (!last || Math.hypot(lx - last.x, ly - last.y) >= 2) {
        setDraftAnn({ ...draftAnn, points: [...pts, { x: lx, y: ly }] });
      }
    } else if (draftAnn.tool === 'lineArrow') {
      const end = snapLineEndpoint(dragOrigin.x, dragOrigin.y, lx, ly, shiftKey);
      setDraftAnn({ ...draftAnn, x2: end.x, y2: end.y, w: end.x - dragOrigin.x, h: end.y - dragOrigin.y });
    } else if (draftAnn.tool === 'shape' || draftAnn.tool === 'gaussianBlur') {
      const box = constrainShapeBox(dragOrigin.x, dragOrigin.y, lx, ly, shiftKey);
      setDraftAnn({ ...draftAnn, ...box });
    }
  };

  const finishAnnotationDrag = () => {
    if (movingText) {
      if (preMoveSnapshotRef.current) {
        const snap = preMoveSnapshotRef.current;
        preMoveSnapshotRef.current = null;
        setUndoStack((u) => pushAnnotationHistory(u, snap));
        setRedoStack([]);
      }
      setMovingText(null);
      return;
    }
    if (draftAnn) {
      const isTinyBox =
        (draftAnn.tool === 'shape' || draftAnn.tool === 'gaussianBlur') &&
        draftAnn.w < 4 &&
        draftAnn.h < 4;
      const isTinyLine =
        draftAnn.tool === 'lineArrow' &&
        Math.hypot((draftAnn.x2 ?? draftAnn.x) - draftAnn.x, (draftAnn.y2 ?? draftAnn.y) - draftAnn.y) < 4;
      if (!isTinyBox && !isTinyLine) {
        pushHistory([...annotations, draftAnn]);
        setSelectedAnnId(draftAnn.tool === 'eraserStroke' ? null : draftAnn.id);
      }
      setDraftAnn(null);
    }
    setDragOrigin(null);
  };

  const sampleLoupeLocally = (clientX: number, clientY: number) => {
    const fc = frozenCanvasRef.current;
    if (!fc) return;
    const ctx = fc.getContext('2d', { willReadFrequently: true });
    if (!ctx) return;
    const vw = Math.max(1, window.innerWidth);
    const vh = Math.max(1, window.innerHeight);
    const ix = (clientX / vw) * fc.width;
    const iy = (clientY / vh) * fc.height;
    const res = sample11x11FromCanvas(ctx, fc.width, fc.height, ix, iy);
    setPickedColor(res.hex);
    setLoupePixels(res.pixels);
  };

  const tools: { id: AnnotationToolId; sfName?: string; textGlyph?: string; label: string }[] = [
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
        data-sm-wheel-adjust="true"
        data-testid="capture-dot-indicator"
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
            applyStyleToActiveAnnotation({ color: c });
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
            onClick={() => {
              setPaletteOpen(false);
              setPickingPaletteColor(true);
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
                applyStyleToActiveAnnotation({ color: c });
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
          <input
            autoComplete="off"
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
                const c = customHex.trim();
                setColor(c);
                applyStyleToActiveAnnotation({ color: c });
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
          {renderDotIndicator(strokeWidth, 24)}
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button
              type="button"
              className={`sm-prop-choice ${shapeKind === 'rect' ? 'is-active' : ''}`}
              onClick={() => { setShapeKind('rect'); applyStyleToActiveAnnotation({ shapeKind: 'rect' }, ['shape']); }}
              aria-label="Rectangle"
            >
              <SfIcon name="square" pt={11.5} />
            </button>
            <button
              type="button"
              className={`sm-prop-choice ${shapeKind === 'oval' ? 'is-active' : ''}`}
              onClick={() => { setShapeKind('oval'); applyStyleToActiveAnnotation({ shapeKind: 'oval' }, ['shape']); }}
              aria-label="Ellipse"
            >
              <SfIcon name="circle" pt={11.5} />
            </button>
          </div>
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button
              type="button"
              className={`sm-prop-choice ${shapeFill === 'outline' ? 'is-active' : ''}`}
              onClick={() => { setShapeFill('outline'); applyStyleToActiveAnnotation({ shapeFill: 'outline' }, ['shape']); }}
              aria-label="Outline"
            >
              <SfIcon name="square" pt={11.5} />
            </button>
            <button
              type="button"
              className={`sm-prop-choice ${shapeFill === 'dashed' ? 'is-active' : ''}`}
              onClick={() => { setShapeFill('dashed'); applyStyleToActiveAnnotation({ shapeFill: 'dashed' }, ['shape']); }}
              aria-label="Dashed"
            >
              <SfIcon name="square.dashed" pt={11.5} />
            </button>
            <button
              type="button"
              className={`sm-prop-choice ${shapeFill === 'solid' ? 'is-active' : ''}`}
              onClick={() => { setShapeFill('solid'); applyStyleToActiveAnnotation({ shapeFill: 'solid' }, ['shape']); }}
              aria-label="Filled"
            >
              <SfIcon name="square.fill" pt={11.5} />
            </button>
          </div>
          <span className="sm-vdiv-16" />
          {renderOpacitySlider(opacity, (pct) => { setOpacity(pct); applyStyleToActiveAnnotation({ opacity: pct }, ['shape']); })}
          <span className="sm-vdiv-16" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'lineArrow') {
      return (
        <>
          {renderDotIndicator(strokeWidth, 24)}
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button
              type="button"
              className={`sm-prop-choice ${lineKind === 'arrow' ? 'is-active' : ''}`}
              onClick={() => { setLineKind('arrow'); applyStyleToActiveAnnotation({ lineKind: 'arrow' }, ['lineArrow']); }}
              aria-label="Arrow"
            >
              <SfIcon name="arrow.up.right" pt={11.5} />
            </button>
            <button
              type="button"
              className={`sm-prop-choice ${lineKind === 'dashedArrow' ? 'is-active' : ''}`}
              onClick={() => { setLineKind('dashedArrow'); applyStyleToActiveAnnotation({ lineKind: 'dashedArrow' }, ['lineArrow']); }}
              aria-label="Dashed Arrow"
            >
              <CustomIcon name="dashed_arrow" size={12} />
            </button>
            <button
              type="button"
              className={`sm-prop-choice ${lineKind === 'line' ? 'is-active' : ''}`}
              onClick={() => { setLineKind('line'); applyStyleToActiveAnnotation({ lineKind: 'line' }, ['lineArrow']); }}
              aria-label="Line"
            >
              <SfIcon name="line.diagonal" pt={11.5} />
            </button>
            <button
              type="button"
              className={`sm-prop-choice ${lineKind === 'dashedLine' ? 'is-active' : ''}`}
              onClick={() => { setLineKind('dashedLine'); applyStyleToActiveAnnotation({ lineKind: 'dashedLine' }, ['lineArrow']); }}
              aria-label="Dashed Line"
            >
              <CustomIcon name="dashed_line" size={12} />
            </button>
            <button
              type="button"
              className={`sm-prop-choice ${lineKind === 'biArrow' ? 'is-active' : ''}`}
              onClick={() => { setLineKind('biArrow'); applyStyleToActiveAnnotation({ lineKind: 'biArrow' }, ['lineArrow']); }}
              aria-label="Double Arrow"
            >
              <SfIcon name="arrow.up.left.and.arrow.down.right" pt={11} />
            </button>
          </div>
          <span className="sm-vdiv-16" />
          {renderOpacitySlider(opacity, (pct) => { setOpacity(pct); applyStyleToActiveAnnotation({ opacity: pct }, ['lineArrow']); })}
          <span className="sm-vdiv-16" />
          {renderSwatches()}
        </>
      );
    }
    if (tool === 'gaussianBlur') {
      return (
        <>
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button
              type="button"
              className={`sm-prop-pill ${maskStyle === 'frosted_gaussian' ? 'is-active' : ''}`}
              onClick={() => { setMaskStyle('frosted_gaussian'); applyStyleToActiveAnnotation({ maskStyle: 'frosted_gaussian' }, ['gaussianBlur']); }}
            >
              {t(lang, '高斯', 'Blur')}
            </button>
            <button
              type="button"
              className={`sm-prop-pill ${maskStyle === 'pixel_mosaic' ? 'is-active' : ''}`}
              onClick={() => { setMaskStyle('pixel_mosaic'); applyStyleToActiveAnnotation({ maskStyle: 'pixel_mosaic' }, ['gaussianBlur']); }}
            >
              {t(lang, '马赛克', 'Mosaic')}
            </button>
          </div>
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3 }}>
            <button
              type="button"
              className={`sm-prop-choice ${blurShape === 'rect' ? 'is-active' : ''}`}
              onClick={() => { setBlurShape('rect'); applyStyleToActiveAnnotation({ blurShape: 'rect' }, ['gaussianBlur']); }}
              aria-label="Rect Blur"
            >
              <SfIcon name="square" pt={11.5} />
            </button>
            <button
              type="button"
              className={`sm-prop-choice ${blurShape === 'oval' ? 'is-active' : ''}`}
              onClick={() => { setBlurShape('oval'); applyStyleToActiveAnnotation({ blurShape: 'oval' }, ['gaussianBlur']); }}
              aria-label="Circle Blur"
            >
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
                onClick={() => {
                  liveStyleRef.current.blurRadius = preset.r;
                  setBlurRadius(preset.r);
                  applyStyleToActiveAnnotation({ blurRadius: preset.r }, ['gaussianBlur']);
                }}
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
                onClick={() => {
                  liveStyleRef.current.stepSize = sz;
                  setStepSize(sz);
                  applyStyleToActiveAnnotation({ stepSize: sz }, ['stepCounter']);
                }}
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
            onChange={(f) => {
              setFontFamily(f);
              applyStyleToActiveAnnotation({ fontFamily: f }, ['text']);
            }}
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
            <button
              type="button"
              onClick={() => {
                const next = Math.max(12, liveStyleRef.current.fontSize - 2);
                liveStyleRef.current.fontSize = next;
                setFontSize(next);
                applyStyleToActiveAnnotation({ fontSize: next }, ['text']);
              }}
              style={{ width: 20, height: 24, border: 0, background: 'transparent', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
            >
              <SfIcon name="minus" pt={9.5} />
            </button>
            <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
            <ThemedSelect
              ariaLabel={t(lang, '字号', 'Font Size')}
              value={String(nearestSize)}
              onChange={(v) => {
                const next = Number(v);
                liveStyleRef.current.fontSize = next;
                setFontSize(next);
                applyStyleToActiveAnnotation({ fontSize: next }, ['text']);
              }}
              width={48}
              height={22}
              menuWidth={96}
              placement="top"
              triggerStyle={{ border: 0, background: 'transparent', padding: '0 4px', fontSize: 11 }}
              options={FONT_SIZES_12.map((sz) => ({ value: String(sz), label: `${sz}pt`, mono: true }))}
            />
            <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
            <button
              type="button"
              onClick={() => {
                const next = Math.min(64, liveStyleRef.current.fontSize + 2);
                liveStyleRef.current.fontSize = next;
                setFontSize(next);
                applyStyleToActiveAnnotation({ fontSize: next }, ['text']);
              }}
              style={{ width: 20, height: 24, border: 0, background: 'transparent', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
            >
              <SfIcon name="plus" pt={9.5} />
            </button>
          </span>
          <span className="sm-vdiv-16" />
          <div style={{ display: 'inline-flex', gap: 3, fontFamily: 'Georgia, serif', fontSize: 12.5 }}>
            <button type="button" className={`sm-btn-24 ${textBold ? 'is-active' : ''}`} onClick={() => { const next = !textBold; setTextBold(next); applyStyleToActiveAnnotation({ bold: next }, ['text']); }}><strong>B</strong></button>
            <button type="button" className={`sm-btn-24 ${textItalic ? 'is-active' : ''}`} onClick={() => { const next = !textItalic; setTextItalic(next); applyStyleToActiveAnnotation({ italic: next }, ['text']); }}><em>I</em></button>
            <button type="button" className={`sm-btn-24 ${textUnderline ? 'is-active' : ''}`} onClick={() => { const next = !textUnderline; setTextUnderline(next); applyStyleToActiveAnnotation({ underline: next }, ['text']); }}><u>U</u></button>
          </div>
          <span className="sm-vdiv-16" />
          {renderOpacitySlider(opacity, (pct) => {
            setOpacity(pct);
            applyStyleToActiveAnnotation({ opacity: pct }, ['text']);
          })}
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
        {renderDotIndicator(strokeWidth, 24)}
        <span className="sm-vdiv-16" />
        {renderOpacitySlider(tool === 'highlighter' ? Math.min(opacity, 45) : opacity, (pct) => {
          setOpacity(pct);
          applyStyleToActiveAnnotation({ opacity: tool === 'highlighter' ? Math.min(pct, 42) : pct }, ['pen', 'highlighter']);
        })}
        <span className="sm-vdiv-16" />
        {renderSwatches()}
      </>
    );
  };

  // Blueprint Section 08: Dedicated Stage 1 Recording Setup Overlay + Stage 2A 112×112 Dark Countdown
  if (payload?.mode === 'record') {
    const r = sel || buildFullScreenRecordRect();
    const vw = typeof window !== 'undefined' && window.innerWidth > 200 ? window.innerWidth : 1280;
    const vh = typeof window !== 'undefined' && window.innerHeight > 200 ? window.innerHeight : 720;
    const isFullScreenRec =
      recPreset === 'full' || (r.x <= 1 && r.y <= 1 && r.w >= vw - 2 && r.h >= vh - 2);
    const physW = Math.max(64, Math.round(r.w * dpr));
    const physH = Math.max(64, Math.round(r.h * dpr));
    const setupBarH = 78;
    const barTop =
      r.y + r.h + setupBarH + 22 <= vh
        ? r.y + r.h + 12
        : Math.max(58, Math.min(vh - setupBarH - 18, r.y + r.h - setupBarH - 16));

    const handles: { id: HandleId; style: React.CSSProperties; cursor: string }[] = [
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
        data-rec-preset={recPreset}
        style={{
          position: 'fixed',
          inset: 0,
          userSelect: 'none',
          cursor: recDrag?.kind === 'move' ? 'move' : 'crosshair',
          background: bgSrc ? '#000' : 'rgba(15, 20, 28, 0.72)',
          overflow: 'hidden',
        }}
        onContextMenu={(e) => {
          e.preventDefault();
          void hideOverlay(true);
        }}
        onMouseDown={(e) => {
          if (e.button !== 0 || recCountdownVal !== null) return;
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
            // Preserve locked aspect ratio when resizing under a fixed aspect preset
            const presetRatios: Partial<Record<RecPreset, number>> = {
              '16:9': 16 / 9,
              '9:16': 9 / 16,
              '4:3': 4 / 3,
              '3:4': 3 / 4,
              '1:1': 1,
              '21:9': 21 / 9,
            };
            const lockedRatio = presetRatios[recPreset];
            if (lockedRatio) {
              if (recDrag.handle === 'n' || recDrag.handle === 's') {
                w = Math.max(minW, Math.min(vw - x, Math.round(h * lockedRatio)));
              } else {
                h = Math.max(minH, Math.min(vh - y, Math.round(w / lockedRatio)));
                w = Math.round(h * lockedRatio);
              }
            }
            setSel({ x, y, w, h });
          }
        }}
        onMouseUp={() => {
          if (recDrag?.kind === 'draw' && sel && (sel.w < 40 || sel.h < 40)) {
            setRecPreset('full');
            setSel(buildFullScreenRecordRect());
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
          {isFullScreenRec
            ? t(lang, '当前为全屏录制 · 拖拽鼠标可框选局部区域 · 点击「开始录制」· 右键 / Esc 取消', 'Full-screen recording · Drag to select a custom region · Click Start · Right-click / Esc cancels')
            : t(lang, '拖动调整录制区域 · 点击「开始录制」进入 3 秒倒计时 · 右键 / Esc 取消', 'Drag to resize region · Click Start Recording for 3s countdown · Right-click / Esc cancels')}
        </div>

        <div
          data-sm-toolbar
          data-testid="recorder-stage1-region"
          onMouseDown={(e) => {
            if (e.button !== 0 || recCountdownVal !== null) return;
            e.stopPropagation();
            if (isFullScreenRec) {
              setRecPreset('free');
              setRecDrag({ kind: 'draw', sx: e.clientX, sy: e.clientY });
              setSel({ x: e.clientX, y: e.clientY, w: 0, h: 0 });
              return;
            }
            setRecDrag({ kind: 'move', ox: e.clientX, oy: e.clientY, init: r });
          }}
          style={{
            position: 'fixed',
            left: r.x,
            top: r.y,
            width: Math.max(24, r.w),
            height: Math.max(24, r.h),
            border: '2px solid var(--sm-selection)',
            boxShadow: isFullScreenRec ? 'none' : '0 0 0 9999px rgba(0, 0, 0, 0.44)',
            cursor: isFullScreenRec ? 'crosshair' : 'move',
            zIndex: 50,
            boxSizing: 'border-box',
          }}
        >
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

          {recCountdownVal === null &&
            handles.map((h) => (
              <span
                key={h.id}
                onMouseDown={(e) => {
                  e.stopPropagation();
                  if (recPreset === 'full') setRecPreset('free');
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

        {recCountdownVal === null && (() => {
          const defaultRecRight =
            recPreset === 'full'
              ? 24
              : Math.max(10, vw - Math.min(vw - 10, r.x + r.w));
          const defaultRecTop =
            recPreset === 'full'
              ? Math.max(58, vh - setupBarH - 24)
              : barTop;
          const activeRecRight = userRecBarPos ? userRecBarPos.right : defaultRecRight;
          const activeRecTop = userRecBarPos ? userRecBarPos.top : defaultRecTop;
          return (
          <div
            data-sm-toolbar
            data-testid="recorder-stage1-setup-bar"
            data-user-dragged={userRecBarPos ? 'true' : 'false'}
            className="sm-floating-panel"
            onMouseDown={(e) => {
              if (e.button !== 0 || !isToolbarEdgeOrBlank(e)) return;
              e.preventDefault();
              e.stopPropagation();
              setRecBarDrag({ ox: e.clientX, oy: e.clientY, initRight: activeRecRight, initTop: activeRecTop });
            }}
            style={{
              position: 'fixed',
              right: activeRecRight,
              top: activeRecTop,
              padding: '8px 10px',
              display: 'flex',
              flexDirection: 'column',
              gap: 6,
              zIndex: 75,
              cursor: recBarDrag ? 'grabbing' : 'grab',
            }}
          >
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
                onClick={() => void hideOverlay(true)}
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
          );
        })()}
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

  const capHandles: { id: HandleId; left: string; top: string; cursor: string }[] = [
    { id: 'nw', left: '0%', top: '0%', cursor: 'nwse-resize' },
    { id: 'n', left: '50%', top: '0%', cursor: 'ns-resize' },
    { id: 'ne', left: '100%', top: '0%', cursor: 'nesw-resize' },
    { id: 'w', left: '0%', top: '50%', cursor: 'ew-resize' },
    { id: 'e', left: '100%', top: '50%', cursor: 'ew-resize' },
    { id: 'sw', left: '0%', top: '100%', cursor: 'nesw-resize' },
    { id: 's', left: '50%', top: '100%', cursor: 'ns-resize' },
    { id: 'se', left: '100%', top: '100%', cursor: 'nwse-resize' },
  ];

  const showLoupe = !sel || selAction?.kind === 'draw' || payload?.mode === 'colorPicker' || pickingPaletteColor;
  const showCaptureToolbar = !isTauriRuntime() || (Boolean(sel && sel.w >= 6 && sel.h >= 6) && payload?.mode !== 'colorPicker');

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
        if ((e.target as HTMLElement).closest('[data-sm-toolbar], [data-sm-popover], [data-sm-select-menu]')) return;
        if (pickingPaletteColor) {
          sampleLoupeLocally(e.clientX, e.clientY);
          setColor(pickedColor);
          setCustomHex(pickedColor);
          applyStyleToActiveAnnotation({ color: pickedColor });
          setPickingPaletteColor(false);
          return;
        }
        if (payload?.mode === 'colorPicker') {
          sampleLoupeLocally(e.clientX, e.clientY);
          return;
        }
        if (sel && sel.w > 8 && sel.h > 8) {
          const inSel =
            e.clientX >= sel.x &&
            e.clientX <= sel.x + sel.w &&
            e.clientY >= sel.y &&
            e.clientY <= sel.y + sel.h;
          if (inSel) {
            if (!tool) {
              finishEditingText(true);
              const lx = e.clientX - sel.x;
              const ly = e.clientY - sel.y;
              const hit = [...annotations].reverse().find((a) => hitTestAnnotation(a, lx, ly, 8));
              if (hit) {
                setSelectedAnnId(hit.id);
                return;
              }
              setSelectedAnnId(null);
              setSelAction({ kind: 'move', ox: e.clientX, oy: e.clientY, init: sel });
              return;
            }
            if (tool === 'text') {
              // Keep focus from reverting to the overlay root before the new <textarea> mounts.
              e.preventDefault();
            }
            beginAnnotationDrag(e.clientX - sel.x, e.clientY - sel.y);
            return;
          }
          // Clicking outside selection when annotations exist only commits/deselects instead of wiping work
          if (annotations.length > 0) {
            finishEditingText(true);
            setSelectedAnnId(null);
            return;
          }
        }
        hoveredWindowRef.current = hoverWindow;
        finishEditingText(true);
        setAnnotations([]);
        setDraftAnn(null);
        setUndoStack([]);
        setRedoStack([]);
        setStepNext(1);
        setSelAction({ kind: 'draw', sx: e.clientX, sy: e.clientY, moved: false });
        setSel({ x: e.clientX, y: e.clientY, w: 0, h: 0 });
      }}
      onMouseMove={(e) => {
        setCursor({ x: e.clientX, y: e.clientY });
        if (showLoupe) {
          sampleLoupeLocally(e.clientX, e.clientY);
        }
        if (selAction) {
          if (selAction.kind === 'draw') {
            const x = Math.min(selAction.sx, e.clientX);
            const y = Math.min(selAction.sy, e.clientY);
            const w = Math.abs(e.clientX - selAction.sx);
            const h = Math.abs(e.clientY - selAction.sy);
            setSelAction({ ...selAction, moved: selAction.moved || w > 4 || h > 4 });
            setSel({ x, y, w, h });
          } else if (selAction.kind === 'move') {
            const dx = e.clientX - selAction.ox;
            const dy = e.clientY - selAction.oy;
            setSel({
              ...selAction.init,
              x: Math.max(0, Math.min(window.innerWidth - selAction.init.w, selAction.init.x + dx)),
              y: Math.max(0, Math.min(window.innerHeight - selAction.init.h, selAction.init.y + dy)),
            });
          } else if (selAction.kind === 'resize') {
            const dx = e.clientX - selAction.ox;
            const dy = e.clientY - selAction.oy;
            let { x, y, w, h } = selAction.init;
            const minS = 16;
            if (selAction.handle.includes('e')) w = Math.max(minS, Math.min(window.innerWidth - x, w + dx));
            if (selAction.handle.includes('s')) h = Math.max(minS, Math.min(window.innerHeight - y, h + dy));
            if (selAction.handle.includes('w')) {
              const nx = Math.max(0, Math.min(x + w - minS, x + dx));
              w = x + w - nx;
              x = nx;
            }
            if (selAction.handle.includes('n')) {
              const ny = Math.max(0, Math.min(y + h - minS, y + dy));
              h = y + h - ny;
              y = ny;
            }
            setSel({ x, y, w, h });
          }
          return;
        }
        if (sel && (dragOrigin || movingText)) {
          updateAnnotationDrag(e.clientX - sel.x, e.clientY - sel.y, e.shiftKey);
        }
      }}
      onMouseUp={async () => {
        if (payload?.mode === 'colorPicker') {
          let finalHex = pickedColor;
          if (!frozenCanvasRef.current) {
            const sample = await safeInvoke<{ hex: string }>('sample_eyedropper');
            if (sample?.hex) finalHex = sample.hex;
          }
          const outVal = hexMode ? finalHex : `rgb(${hexToRgbString(finalHex)})`;
          await safeInvoke('write_text_to_clipboard', { text: outVal });
          emitToast(t(lang, `已复制色值 ${outVal}`, `Copied ${outVal}`));
          await hideOverlay();
          return;
        }

        if (selAction) {
          const action = selAction;
          const snappedWin = hoveredWindowRef.current;
          hoveredWindowRef.current = undefined;
          setSelAction(null);
          if (action.kind === 'draw' && !action.moved && snappedWin && payload) {
            const snapped: Rect = {
              x: (snappedWin.left - payload.originX) / dpr,
              y: (snappedWin.top - payload.originY) / dpr,
              w: (snappedWin.right - snappedWin.left) / dpr,
              h: (snappedWin.bottom - snappedWin.top) / dpr,
            };
            setSel(snapped);
            if (payload.mode === 'ocr') {
              await handleOcrOrAskAi(false, snapped);
            }
            return;
          }
          if (action.kind === 'draw' && sel && (sel.w < 6 || sel.h < 6)) {
            setSel(null);
            return;
          }
          if (payload?.mode === 'ocr' && sel && sel.w > 10 && sel.h > 10) {
            await handleOcrOrAskAi(false, sel);
          }
          return;
        }

        if (dragOrigin || movingText) {
          finishAnnotationDrag();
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
          : payload?.mode === 'colorPicker'
            ? t(lang, '移动十字取色 · 单击复制色值 · Tab 切换 HEX/RGB · Esc 取消', 'Move crosshair to sample · Click to copy · Tab HEX/RGB · Esc cancel')
            : t(lang, '拖拽框选截图区域 · 单击吸附窗口 · 支持 8 工具矢量标注 · Esc 取消', 'Drag to capture · Click window to snap · 8-tool vector annotate · Esc cancel')}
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
            opacity: 0.96,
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

      {/* Active Selection Box: 1.8px stroke + theme halo + 8 draggable 7×7 handles + 22px DimPill (6px above) */}
      {sel && sel.w > 2 && sel.h > 2 && (
        <div
          data-testid="capture-selection-box"
          onMouseMove={(e) => {
            if (tool !== 'eraser') {
              if (eraserCursorPos) setEraserCursorPos(null);
              return;
            }
            if ((e.target as HTMLElement).closest('[data-sm-toolbar]')) {
              setEraserCursorPos(null);
              return;
            }
            const rect = e.currentTarget.getBoundingClientRect();
            setEraserCursorPos({ x: e.clientX - rect.left, y: e.clientY - rect.top });
          }}
          onMouseLeave={() => setEraserCursorPos(null)}
          style={{
            position: 'fixed',
            left: sel.x,
            top: sel.y,
            width: sel.w,
            height: sel.h,
            border: '1.8px solid var(--sm-selection)',
            boxShadow: '0 0 0 1.4px var(--sm-selection-halo), 0 0 0 9999px rgba(0,0,0,0.42)',
            cursor: !tool ? 'move' : tool === 'text' ? 'text' : tool === 'eraser' ? 'none' : 'crosshair',
          }}
        >
          {/* Draggable top border strip to move the selection cleanly */}
          <div
            data-sm-toolbar
            onMouseDown={(e) => {
              e.stopPropagation();
              setSelAction({ kind: 'move', ox: e.clientX, oy: e.clientY, init: sel });
            }}
            className="tabular"
            style={{
              position: 'absolute',
              top: sel.y < 32 ? 4 : -28,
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
              cursor: 'move',
              zIndex: 25,
            }}
          >
            {Math.round(sel.w * dpr)} × {Math.round(sel.h * dpr)}
            {hoverWindow?.title ? ` · ${hoverWindow.title}` : ''}
          </div>

          {capHandles.map((h) => (
            <span
              key={h.id}
              data-sm-toolbar
              onMouseDown={(e) => {
                e.stopPropagation();
                setSelAction({ kind: 'resize', handle: h.id, ox: e.clientX, oy: e.clientY, init: sel });
              }}
              style={{
                position: 'absolute',
                left: h.left,
                top: h.top,
                width: 7,
                height: 7,
                marginLeft: -3.5,
                marginTop: -3.5,
                borderRadius: '50%',
                background: '#fff',
                border: '1.5px solid var(--sm-selection)',
                cursor: h.cursor,
                zIndex: 24,
              }}
            />
          ))}

          {/* Live Dual-Layer WYSIWYG Vector Annotation & Real Blur/Mosaic Canvas */}
          <canvas
            ref={liveCanvasRef}
            style={{
              position: 'absolute',
              inset: 0,
              width: '100%',
              height: '100%',
              pointerEvents: 'none',
            }}
          />

          <EraserRingCursor
            visible={tool === 'eraser' && eraserCursorPos !== null}
            x={eraserCursorPos?.x ?? 0}
            y={eraserCursorPos?.y ?? 0}
            size={eraserSize}
            mode={eraserMode}
          />

          {/* Shared macOS FR-02.3 Secondary-Editing Dashed Selection Frame + Circular Resize Handles */}
          <AnnotationSelectionOverlay
            annotation={
              selectedAnnId && selectedAnnId !== editingTextId
                ? annotations.find((a) => a.id === selectedAnnId) ?? null
                : null
            }
            canvasWidth={sel.w}
            canvasHeight={sel.h}
            onPreviewUpdate={(nextAnn) => {
              setAnnotations((prev) => prev.map((a) => (a.id === nextAnn.id ? nextAnn : a)));
            }}
            onCommitTransform={(beforeAnn, afterAnn) => {
              const beforeSnapshot = annotations.map((a) => (a.id === beforeAnn.id ? beforeAnn : a));
              setUndoStack((u) => pushAnnotationHistory(u, beforeSnapshot));
              setRedoStack([]);
              setAnnotations((prev) => prev.map((a) => (a.id === afterAnn.id ? afterAnn : a)));
            }}
            onDoubleClickText={(ann) => {
              setTool('text');
              if (ann.fontFamily) setFontFamily(ann.fontFamily);
              if (ann.fontSize) setFontSize(ann.fontSize);
              setTextBold(ann.bold ?? true);
              setTextItalic(ann.italic ?? false);
              setTextUnderline(ann.underline ?? false);
              setOpacity(ann.opacity ?? 100);
              setColor(ann.color);
              setCustomHex(ann.color);
              setEditingTextId(ann.id);
              setSelectedAnnId(ann.id);
            }}
          />

          {/* Interactive In-Place Rich Text Layer (Moveable border, Enter commit, Shift+Enter newline, Double-click re-edit) */}
          {annotations
            .filter((ann) => ann.tool === 'text')
            .map((ann) => {
              const isEditing = editingTextId === ann.id;
              return (
                <div
                  key={ann.id}
                  data-sm-toolbar
                  data-sm-wheel-adjust="true"
                  data-testid={`text-annotation-${ann.id}`}
                  onMouseDown={(e) => {
                    if (isEditing && (e.target as HTMLElement).tagName === 'TEXTAREA') return;
                    e.stopPropagation();
                    preMoveSnapshotRef.current = annotations;
                    setSelectedAnnId(ann.id);
                    setMovingText({
                      id: ann.id,
                      ox: e.clientX - sel.x,
                      oy: e.clientY - sel.y,
                      initX: ann.x,
                      initY: ann.y,
                    });
                  }}
                  onDoubleClick={(e) => {
                    e.stopPropagation();
                    setTool('text');
                    if (ann.fontFamily) setFontFamily(ann.fontFamily);
                    if (ann.fontSize) setFontSize(ann.fontSize);
                    setTextBold(ann.bold ?? true);
                    setTextItalic(ann.italic ?? false);
                    setTextUnderline(ann.underline ?? false);
                    setOpacity(ann.opacity ?? 100);
                    setColor(ann.color);
                    setCustomHex(ann.color);
                    setEditingTextId(ann.id);
                  }}
                  style={{
                    position: 'absolute',
                    // Offset editing wrapper outward by exact (padding + border) so <textarea> content starts at EXACT (ann.x, ann.y) -> 0px shift on commit!
                    left: isEditing ? ann.x - 7 : ann.x,
                    top: isEditing ? ann.y - 4 : ann.y,
                    padding: isEditing ? '3px 6px' : '0',
                    border: isEditing ? '1px dashed rgba(56,189,248,0.85)' : '0',
                    outline: 'none',
                    borderRadius: 4,
                    opacity: ann.opacity / 100,
                    cursor: 'move',
                    pointerEvents: isEditing || tool === null || tool === 'text' ? 'auto' : 'none',
                    zIndex: 20,
                  }}
                >
                  {isEditing ? (
                    <textarea
                      ref={(el) => {
                        if (el && document.activeElement !== el) {
                          el.focus();
                          requestAnimationFrame(() => el.focus());
                        }
                      }}
                      autoFocus
                      rows={Math.max(1, (ann.text || '').split('\n').length)}
                      value={ann.text || ''}
                      {...ime.compositionProps}
                      onChange={(e) =>
                        setAnnotations((prev) =>
                          prev.map((a) => (a.id === ann.id ? { ...a, text: e.target.value } : a)),
                        )
                      }
                      onKeyDown={(e) => {
                        if (ime.isComposing(e)) return;
                        if (e.key === 'Enter' && !e.shiftKey) {
                          e.preventDefault();
                          finishEditingText(true);
                        } else if (e.key === 'Escape') {
                          e.preventDefault();
                          finishEditingText(true);
                        }
                      }}
                      placeholder={t(lang, '输入文字…', 'Type text…')}
                      style={{
                        display: 'block',
                        margin: 0,
                        padding: 0,
                        background: 'transparent',
                        border: 0,
                        outline: 'none',
                        resize: 'none',
                        overflow: 'hidden',
                        whiteSpace: 'pre',
                        color: ann.color,
                        fontFamily: resolveAnnotationFontFamily(ann.fontFamily),
                        fontSize: ann.fontSize || 16,
                        fontWeight: ann.bold ? 700 : 400,
                        fontStyle: ann.italic ? 'italic' : 'normal',
                        textDecoration: ann.underline ? 'underline' : 'none',
                        lineHeight: `${(ann.fontSize || 16) * 1.32}px`,
                        height: `${Math.max(1, (ann.text || '').split('\n').length) * (ann.fontSize || 16) * 1.32}px`,
                        minWidth: Math.max(140, Math.min(480, Math.max(...(ann.text || '').split('\n').map((l) => l.length * ((ann.fontSize || 16) * 0.92) + 28)))),
                        textShadow: '0 1px 2px rgba(0,0,0,0.32)',
                      }}
                    />
                  ) : (
                    // Invisible hit box over the canvas-rendered crisp text for drag-move & double-click re-edit
                    <span
                      style={{
                        display: 'block',
                        whiteSpace: 'pre',
                        color: 'transparent',
                        fontFamily: resolveAnnotationFontFamily(ann.fontFamily),
                        fontSize: ann.fontSize || 16,
                        fontWeight: ann.bold ? 700 : 400,
                        fontStyle: ann.italic ? 'italic' : 'normal',
                        lineHeight: `${(ann.fontSize || 16) * 1.32}px`,
                        minWidth: 40,
                        minHeight: (ann.fontSize || 16) * 1.32,
                      }}
                    >
                      {ann.text || ' '}
                    </span>
                  )}
                </div>
              );
            })}
        </div>
      )}

      {/* Exact 168×170px True-Square 11×11 Pixel Magnifier Loupe (flips to top-left near screen edges) */}
      {showLoupe && (
        <div
          data-sm-toolbar
          style={{
            position: 'fixed',
            left: cursor.x + 18 + 168 > window.innerWidth - 8 ? Math.max(8, cursor.x - 186) : cursor.x + 18,
            top: cursor.y + 18 + 170 > window.innerHeight - 8 ? Math.max(8, cursor.y - 188) : cursor.y + 18,
            width: 168,
            height: 170,
            padding: 4,
            pointerEvents: 'none',
            zIndex: 55,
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
                <span style={{ fontWeight: 600 }}>{Math.round(cursor.x * dpr)}, {Math.round(cursor.y * dpr)}</span>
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
      )}

      {/* Exact 657×38px Right-Aligned Primary Bar (8px below selection) + 6px gap + 36px Property Bar */}
      {showCaptureToolbar && (() => {
        const defaultCapRight = Math.max(10, (typeof window !== 'undefined' ? window.innerWidth : 1440) - toolbarRightEdge);
        const activeCapRight = userCaptureBarPos ? userCaptureBarPos.right : defaultCapRight;
        const activeCapTop = userCaptureBarPos ? userCaptureBarPos.top : toolbarTop;
        return (
      <div
        data-sm-toolbar
        data-user-dragged={userCaptureBarPos ? 'true' : 'false'}
        onMouseDown={(e) => {
          if (e.button !== 0 || !isToolbarEdgeOrBlank(e)) return;
          e.preventDefault();
          e.stopPropagation();
          setCaptureBarDrag({ ox: e.clientX, oy: e.clientY, initRight: activeCapRight, initTop: activeCapTop });
        }}
        style={{
          position: 'fixed',
          right: activeCapRight,
          top: activeCapTop,
          display: 'flex',
          flexDirection: 'column',
          alignItems: 'flex-end',
          gap: 6,
          zIndex: 50,
          cursor: captureBarDrag ? 'grabbing' : 'grab',
        }}
      >
        <div className="sm-floating-bar" data-testid="capture-primary-toolbar">
          {tools.map((item) => (
            <DarkTooltip key={item.id} text={item.label} placement="top">
              <button
                type="button"
                aria-label={item.label}
                className={`sm-tile-28 ${tool === item.id ? 'is-active' : ''}`}
                onClick={() => {
                  finishEditingText(true);
                  setSelectedAnnId(null);
                  setTool((cur) => (cur === item.id ? null : item.id));
                }}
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
          <button type="button" className={`sm-tile-28 ${undoStack.length === 0 ? 'is-disabled' : ''}`} aria-label={t(lang, '撤销', 'Undo')} onClick={handleUndo} disabled={undoStack.length === 0}>
            <SfIcon name="arrow.uturn.backward" pt={12.5} />
          </button>
          <button type="button" className={`sm-tile-28 ${redoStack.length === 0 ? 'is-disabled' : ''}`} aria-label={t(lang, '重做', 'Redo')} onClick={handleRedo} disabled={redoStack.length === 0}>
            <SfIcon name="arrow.uturn.forward" pt={12.5} />
          </button>
          <button
            type="button"
            className={`sm-tile-28 ${annotations.length === 0 ? 'is-disabled' : ''}`}
            aria-label={t(lang, '清空标注', 'Clear')}
            onClick={() => {
              pushHistory([]);
              setSelectedAnnId(null);
              setEditingTextId(null);
            }}
            disabled={annotations.length === 0}
          >
            <SfIcon name="trash" pt={12.5} />
          </button>
          <span className="sm-vdiv-18" />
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
            <button type="button" className="sm-tile-28" aria-label="OCR" onClick={() => handleOcrOrAskAi(false)}>
              <SfIcon name="text.viewfinder" pt={12.5} />
            </button>
          </DarkTooltip>
          <DarkTooltip text={t(lang, '问 AI', 'Ask AI')} placement="top">
            <button type="button" className="sm-tile-28" aria-label={t(lang, '问 AI', 'Ask AI')} onClick={() => handleOcrOrAskAi(true)}>
              <SfIcon name="sparkles" pt={12.5} />
            </button>
          </DarkTooltip>
          <span className="sm-vdiv-18" />
          <button type="button" className="sm-tile-28" aria-label={t(lang, '取消', 'Cancel')} onClick={() => void hideOverlay(true)}>
            <SfIcon name="xmark" pt={12.5} />
          </button>
          <span style={{ position: 'relative', display: 'inline-flex' }}>
            <button type="button" className="sm-tile-28" aria-label={t(lang, '保存', 'Save')} onClick={() => setExportOpen((o) => !o)}>
              <CustomIcon name="save_tray" size={14.5} />
            </button>
            <UnifiedExportPopover
              open={exportOpen}
              lang={lang}
              defaultDir={defaultScreenshotDir}
              initialMode={settings?.exportSaveMode === 'ask_every_time' ? 'save_as' : 'quick'}
              formats={[
                { id: 'png', label: t(lang, 'PNG 无损原图', 'PNG Lossless'), ext: '.png', icon: 'photo', sfIcon: 'photo' },
                { id: 'jpg', label: t(lang, 'JPG 压缩图', 'JPG Compact'), ext: '.jpg', icon: 'photo', sfIcon: 'photo.on.rectangle' },
              ]}
              placement="top"
              onClose={() => setExportOpen(false)}
              onExport={(fmt, mode) => void handleExportFormat(fmt, mode)}
            />
          </span>
          <button
            type="button"
            className="sm-tile-28"
            aria-label={t(lang, '复制', 'Copy')}
            onClick={() => void handleCopy()}
          >
            <CustomIcon name="copy_squares" size={14.5} />
          </button>
          <button
            type="button"
            className="sm-tile-30-cta"
            aria-label={payload?.mode === 'record' ? t(lang, '开始录制', 'Start Record') : t(lang, '完成', 'Done')}
            onClick={
              payload?.mode === 'record'
                ? handleDirectRecord
                : payload?.mode === 'ocr'
                  ? () => void handleOcrOrAskAi(false)
                  : () => void handleCompleteDone()
            }
          >
            <SfIcon name={payload?.mode === 'record' ? 'record.circle' : 'checkmark'} pt={12.5} />
          </button>
        </div>

        {tool !== null && (
          <div className="sm-prop-bar" data-testid="capture-property-bar">
            {renderSecondaryPropertyBar()}
          </div>
        )}
      </div>
        );
      })()}
    </div>
  );
};
