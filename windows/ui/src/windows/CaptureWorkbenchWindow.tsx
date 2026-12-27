import React, { useEffect, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import {
  compositeImageWithAnnotationsToDataUrl,
  computeCanvasZoomScale,
  constrainShapeBox,
  hitTestAnnotation,
  isEventOverWheelPassthrough,
  isPreciseWheelEvent,
  nextStepNumber,
  pushAnnotationHistory,
  renderAnnotationsOntoCanvas,
  resolveAnnotationFontFamily,
  scaleAnnotationCoords,
  scaleSelectedAnnotationBySteps,
  ScrollWheelRouter,
  snapLineEndpoint,
  WheelStepperFilter,
  type AnnotationToolId,
  type VectorAnnotation,
} from '../shared/AnnotationEngine';
import { AnnotationSelectionOverlay, EraserRingCursor } from '../shared/AnnotationSelectionOverlay';
import { WindowBrandBadge } from '../shared/BrandLogo';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import {
  CompactPopover,
  emitExportToast,
  emitToast,
  handleTitlebarDoubleClick,
  handleTitlebarMouseDown,
  ThemedNumberInput,
  ThemedSelect,
  UnifiedExportPopover,
  WindowCaptionControls,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent, syncWindowMinSize } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';
import { ANNOTATION_TEXT_FONTS_10, CURATED_PALETTE_18, SWATCHES_5 } from './SelectionOverlayWindow';

type StudioStage = 'capturing' | 'studio_edit' | 'studio_split';

interface CaptureResult {
  path: string;
  originX: number;
  originY: number;
  width: number;
  height: number;
  title?: string | null;
}

interface LongImageContext {
  imagePath?: string | null;
  sourceKind?: string | null;
  sourceId?: string | null;
  startScroll?: boolean | null;
  initialTab?: 'edit' | 'split' | null;
}

interface ScrollProgressPayload {
  path: string;
  width: number;
  height: number;
  frameCount: number;
  completed: boolean;
}

interface SplitCutsResult {
  yCuts: number[];
  xCuts: number[];
  width: number;
  height: number;
}

interface CropNorm {
  left: number; // 0..1
  top: number;
  right: number;
  bottom: number;
}

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 07:
 * - Real mouse-pass-through Scroll Capture (SendInput auto/manual wheel + live ScrollStitcher preview)
 * - 920×620 `LongImageStudio`:
 *   - Edit tab: real 90° rotate/flip, anchored 4-corner crop, full 8-tool AnnotationEngine canvas, lossless composite export/Pin/OCR/AI & write-back
 *   - Split tab: Smart Seam / Equal / Exact (px/%) / Grid (rows×cols), draggable cut lines on canvas, real multi-page PDF & batch PNG slice export.
 */
export const CaptureWorkbenchWindow: React.FC<{
  lang: AppLanguageId;
  theme?: AppThemeId;
  logo?: AppLogoStyleId;
  exportSaveMode?: 'default_directory' | 'ask_every_time';
  maskStyle?: 'frosted_gaussian' | 'pixel_mosaic';
  onSendToOcr?: (imagePath: string) => void;
}> = ({
  lang,
  theme = 'mist_frosted',
  logo = 's_flow_flame',
  exportSaveMode = 'default_directory',
  maskStyle = 'frosted_gaussian',
  onSendToOcr,
}) => {
  const [stage, setStage] = useState<StudioStage>('studio_edit');
  const [windowPinned, setWindowPinned] = useState(false);
  const [scrollDirection, setScrollDirection] = useState<'vertical' | 'horizontal'>('vertical');
  const [autoScrolling, setAutoScrolling] = useState(true);
  const [captureEnabled, setCaptureEnabled] = useState(true);
  const [previewOpen, setPreviewOpen] = useState(true);
  const [scrollCompleted, setScrollCompleted] = useState(false);
  const [scrollRunning, setScrollRunning] = useState(false);
  const [scrollFrames, setScrollFrames] = useState(0);
  const [sourceContext, setSourceContext] = useState<LongImageContext | null>(null);
  const [defaultDir, setDefaultDir] = useState('%USERPROFILE%\\Pictures\\ScreenMind');

  // Edit studio state (shared AnnotationEngine; nullable tool enables left-drag pan when no tool is selected)
  const [tool, setTool] = useState<AnnotationToolId | null>(null);
  const [color, setColor] = useState('#E30000');
  const [strokeWidth, setStrokeWidth] = useState(4);
  const [opacity, setOpacity] = useState(1.0);
  const [shapeKind, setShapeKind] = useState<'rect' | 'oval'>('rect');
  const [shapeFilled, setShapeFilled] = useState(false);
  const [shapeDashed, setShapeDashed] = useState(false);
  const [lineKind, setLineKind] = useState<'arrow' | 'dashedArrow' | 'line' | 'dashedLine' | 'biArrow'>('arrow');
  const [blurMode, setBlurMode] = useState<'frosted_gaussian' | 'pixel_mosaic'>(maskStyle);
  const [textFont, setTextFont] = useState<string>(ANNOTATION_TEXT_FONTS_10[0] || '系统默认');
  const [textBold, setTextBold] = useState(false);
  const [textItalic, setTextItalic] = useState(false);
  const [textUnderline, setTextUnderline] = useState(false);
  const [textFontSize, setTextFontSize] = useState(16);
  const [blurRadius, setBlurRadius] = useState(16);
  const [stepSize, setStepSize] = useState<number>(22);
  const [eraserMode, setEraserMode] = useState<'partial' | 'whole'>('partial');
  const [eraserSize, setEraserSize] = useState(18);
  const [colorPopoverOpen, setColorPopoverOpen] = useState(false);
  const [customHex, setCustomHex] = useState('#E30000');
  const [eraserCursorPos, setEraserCursorPos] = useState<{ x: number; y: number } | null>(null);
  const [zoom, setZoom] = useState<number | 'fit'>('fit');
  const [panOffset, setPanOffset] = useState<{ x: number; y: number }>({ x: 0, y: 0 });
  const [viewportSize, setViewportSize] = useState<{ w: number; h: number }>({ w: 860, h: 460 });
  const [splitZoom, setSplitZoom] = useState<number | 'fit'>('fit');
  const [splitPanOffset, setSplitPanOffset] = useState<{ x: number; y: number }>({ x: 0, y: 0 });
  const [splitViewportSize, setSplitViewportSize] = useState<{ w: number; h: number }>({ w: 580, h: 460 });
  const [splitPanDrag, setSplitPanDrag] = useState<{
    ox: number;
    oy: number;
    px: number;
    py: number;
    moved: boolean;
  } | null>(null);
  const [ctrlHeld, setCtrlHeld] = useState(false);
  const [rotation, setRotation] = useState(0);
  const [flipH, setFlipH] = useState(false);
  const [flipV, setFlipV] = useState(false);
  const [cropMode, setCropMode] = useState(false);
  const [cropBox, setCropBox] = useState<CropNorm>({ left: 0.08, top: 0.08, right: 0.92, bottom: 0.92 });
  const [cropDrag, setCropDrag] = useState<{
    handle: 'nw' | 'ne' | 'sw' | 'se' | 'move';
    ox: number;
    oy: number;
    init: CropNorm;
  } | null>(null);
  const [panDrag, setPanDrag] = useState<{
    ox: number;
    oy: number;
    px: number;
    py: number;
    moved: boolean;
  } | null>(null);

  const [capture, setCapture] = useState<CaptureResult | null>(null);
  const [annotations, setAnnotations] = useState<VectorAnnotation[]>([]);
  const [draftAnn, setDraftAnn] = useState<VectorAnnotation | null>(null);
  const [dragOrigin, setDragOrigin] = useState<{ x: number; y: number } | null>(null);
  const [undoStack, setUndoStack] = useState<VectorAnnotation[][]>([]);
  const [redoStack, setRedoStack] = useState<VectorAnnotation[][]>([]);
  const [editingTextId, setEditingTextId] = useState<string | null>(null);
  const [selectedAnnId, setSelectedAnnId] = useState<string | null>(null);
  const [exportOpen, setExportOpen] = useState(false);

  const liveStyleRef = useRef({ strokeWidth, textFontSize, blurRadius, eraserSize, stepSize });
  liveStyleRef.current = { strokeWidth, textFontSize, blurRadius, eraserSize, stepSize };

  const effectiveEditScaleRef = useRef(1);

  const applyStyleToActiveAnnotation = (
    patch: Partial<VectorAnnotation>,
    allowedTools?: AnnotationToolId[],
  ) => {
    const activeId = editingTextId ?? selectedAnnId;
    if (!activeId) return;
    const inv = 1 / Math.max(0.01, effectiveEditScaleRef.current);
    const scaledPatch: Partial<VectorAnnotation> = {
      ...patch,
      ...(patch.strokeWidth !== undefined ? { strokeWidth: patch.strokeWidth * inv } : {}),
      ...(patch.fontSize !== undefined ? { fontSize: patch.fontSize * inv } : {}),
      ...(patch.blurRadius !== undefined ? { blurRadius: patch.blurRadius * inv } : {}),
    };
    setAnnotations((prev) =>
      prev.map((a) => {
        if (a.id !== activeId) return a;
        if (allowedTools && !allowedTools.includes(a.tool as AnnotationToolId)) return a;
        return { ...a, ...scaledPatch };
      }),
    );
  };
  const [busyAction, setBusyAction] = useState<'crop' | 'pdf' | 'slices' | null>(null);

  // Split inspector state (280px right pane — supports vertical / horizontal / grid & smart / equal / exact px/%)
  const [splitDir, setSplitDir] = useState<'vertical' | 'horizontal' | 'grid'>('vertical');
  const [splitMode, setSplitMode] = useState<'smart' | 'equal' | 'exact'>('smart');
  const [exactUnit, setExactUnit] = useState<'px' | 'percent'>('px');
  const [exactStep, setExactStep] = useState(1080);
  const [gridRows, setGridRows] = useState(2);
  const [gridCols, setGridCols] = useState(2);
  const [overlapPx, setOverlapPx] = useState(0);
  const [splitPieces, setSplitPieces] = useState<number>(3);
  const [yCuts, setYCuts] = useState<number[]>([333, 666]);
  const [xCuts, setXCuts] = useState<number[]>([]);
  const [splitUndoStack, setSplitUndoStack] = useState<{ yCuts: number[]; xCuts: number[] }[]>([]);
  const [splitRedoStack, setSplitRedoStack] = useState<{ yCuts: number[]; xCuts: number[] }[]>([]);
  const [draggingCut, setDraggingCut] = useState<{ axis: 'y' | 'x'; index: number } | null>(null);

  const editScrollRef = useRef<HTMLDivElement | null>(null);
  const splitScrollRef = useRef<HTMLDivElement | null>(null);
  const editImgRef = useRef<HTMLImageElement | null>(null);
  const editBoxRef = useRef<HTMLDivElement | null>(null);
  const editCanvasRef = useRef<HTMLCanvasElement | null>(null);
  const splitBoxRef = useRef<HTMLDivElement | null>(null);
  const wheelFilterRef = useRef(new WheelStepperFilter());
  const ime = useImeGuard();
  const dpr = typeof window !== 'undefined' && window.devicePixelRatio ? window.devicePixelRatio : 1;

  const tools: { id: AnnotationToolId; zh: string; en: string; sfName?: string; glyph?: string }[] = [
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
  const imgUrl = capture?.path && isTauriRuntime() ? convertFileSrc(capture.path) : null;
  const rot90 = ((rotation % 360) + 360) % 180 === 90;
  const effW = rot90 ? totalH : totalW;
  const effH = rot90 ? totalW : totalH;
  const editFitScale = Math.min(
    Math.max(180, viewportSize.w - 32) / Math.max(1, effW),
    Math.max(140, viewportSize.h - 76) / Math.max(1, effH),
  );
  // Real pixel scale: in 'fit' mode uses editFitScale; in zoomed mode uses actual scale (0.20..4.0)
  // so tall long-screenshots (e.g. 2154x8213) zoom straight into crisp, readable 1:1 local text!
  const effectiveEditScale = zoom === 'fit' ? editFitScale : zoom;
  effectiveEditScaleRef.current = effectiveEditScale;
  const numericZoom = zoom === 'fit' ? editFitScale : zoom;
  const editDisplayW = Math.max(24, Math.round(effW * effectiveEditScale));
  const editDisplayH = Math.max(24, Math.round(effH * effectiveEditScale));
  // Strict uniform aspect-ratio scale for Split preview (ZERO horizontal stretching!)
  const splitFitScale = Math.min(
    Math.max(160, splitViewportSize.w - 32) / Math.max(1, totalW),
    Math.max(160, splitViewportSize.h - 32) / Math.max(1, totalH),
  );
  const splitEffectiveScale = splitZoom === 'fit' ? splitFitScale : splitZoom;
  const splitDisplayW = Math.max(24, Math.round(totalW * splitEffectiveScale));
  const splitDisplayH = Math.max(24, Math.round(totalH * splitEffectiveScale));

  // Track live edit & split canvas viewport sizes via ResizeObserver for accurate fit & cursor-anchored zoom
  useEffect(() => {
    const syncEdit = () => {
      const el = editScrollRef.current;
      if (el && el.clientWidth > 0 && el.clientHeight > 0) {
        setViewportSize({ w: el.clientWidth, h: el.clientHeight });
      }
    };
    const syncSplit = () => {
      const el = splitScrollRef.current;
      if (el && el.clientWidth > 0 && el.clientHeight > 0) {
        setSplitViewportSize({ w: el.clientWidth, h: el.clientHeight });
      }
    };
    syncEdit();
    syncSplit();
    if (typeof ResizeObserver === 'undefined') return;
    const ro = new ResizeObserver(() => {
      syncEdit();
      syncSplit();
    });
    if (editScrollRef.current) ro.observe(editScrollRef.current);
    if (splitScrollRef.current) ro.observe(splitScrollRef.current);
    return () => ro.disconnect();
  }, [stage]);

  // Cursor-anchored local zoom for Split tab (1:1 parity with Edit tab, down to 5% / full-fit!)
  const splitZoomAroundPoint = (nextScaleRaw: number, clientX?: number, clientY?: number) => {
    const minScale = Math.min(0.05, splitFitScale);
    const nextScale = Math.max(minScale, Math.min(4.0, Number(nextScaleRaw.toFixed(4))));
    const prevScale = splitZoom === 'fit' ? splitFitScale : splitZoom;
    const vp = splitScrollRef.current;
    if (vp && clientX !== undefined && clientY !== undefined && prevScale > 0) {
      const rect = vp.getBoundingClientRect();
      const cx = clientX - (rect.left + rect.width / 2);
      const cy = clientY - (rect.top + rect.height / 2);
      const ratio = nextScale / prevScale;
      setSplitPanOffset((p) => ({
        x: Math.round(cx - (cx - p.x) * ratio),
        y: Math.round(cy - (cy - p.y) * ratio),
      }));
    }
    setSplitZoom(nextScale);
  };

  // Cursor-anchored local zoom: keeps the exact image pixel under (clientX, clientY) stationary!
  // Allows zooming all the way down to 5% (or full-fit scale) for ultra-tall long screenshots.
  const zoomAroundPoint = (nextScaleRaw: number, clientX?: number, clientY?: number) => {
    const minScale = Math.min(0.05, editFitScale);
    const nextScale = Math.max(minScale, Math.min(4.0, Number(nextScaleRaw.toFixed(4))));
    const prevScale = zoom === 'fit' ? editFitScale : zoom;
    const vp = editScrollRef.current;
    if (vp && clientX !== undefined && clientY !== undefined && prevScale > 0) {
      const rect = vp.getBoundingClientRect();
      const cx = clientX - (rect.left + rect.width / 2);
      const cy = clientY - (rect.top + rect.height / 2);
      const ratio = nextScale / prevScale;
      setPanOffset((p) => ({
        x: Math.round(cx - (cx - p.x) * ratio),
        y: Math.round(cy - (cy - p.y) * ratio),
      }));
    }
    setZoom(nextScale);
  };

  const loadContext = async (ctx: LongImageContext) => {
    setSourceContext(ctx);
    if (ctx.imagePath) {
      const dims = await safeInvoke<[number, number]>('get_image_dimensions', { path: ctx.imagePath });
      setCapture({
        path: ctx.imagePath,
        originX: 0,
        originY: 0,
        width: dims?.[0] || 1080,
        height: dims?.[1] || 1440,
      });
      setAnnotations([]);
      setUndoStack([]);
      setRedoStack([]);
      setRotation(0);
      setFlipH(false);
      setFlipV(false);
      setZoom('fit');
      setPanOffset({ x: 0, y: 0 });
      setSplitZoom('fit');
      setSplitPanOffset({ x: 0, y: 0 });
      setTool(null);
      setCropMode(false);
      setSelectedAnnId(null);
      setEditingTextId(null);
      setStage(ctx.initialTab === 'split' ? 'studio_split' : 'studio_edit');
    } else if (ctx.startScroll) {
      setStage('capturing');
      void startRealScrollCapture();
    }
  };

  useEffect(() => {
    safeInvoke<string>('resolve_export_directory', { category: 'screenshot' }).then((p) => {
      if (p) setDefaultDir(p);
    });
    safeInvoke<LongImageContext | null>('get_long_image_context').then((ctx) => {
      if (ctx) void loadContext(ctx);
    });
    const unsubCtx = subscribeEvent<LongImageContext>('screenmind://long-image-context', (ctx) => {
      if (ctx) void loadContext(ctx);
    });
    const unsubScroll = subscribeEvent<ScrollProgressPayload>('screenmind://scroll-progress', (p) => {
      if (!p) return;
      setCapture({ path: p.path, originX: 0, originY: 0, width: p.width, height: p.height });
      setScrollFrames(p.frameCount);
      if (p.completed) {
        setScrollRunning(false);
        setScrollCompleted(true);
      }
    });
    return () => {
      unsubCtx();
      unsubScroll();
    };
  }, []);

  // Track Ctrl key state for instant grab-cursor feedback when Ctrl+dragging zoomed canvas
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if (e.key === 'Control') setCtrlHeld(true);
    };
    const onKeyUp = (e: KeyboardEvent) => {
      if (e.key === 'Control') setCtrlHeld(false);
    };
    const onBlur = () => setCtrlHeld(false);
    window.addEventListener('keydown', onKeyDown);
    window.addEventListener('keyup', onKeyUp);
    window.addEventListener('blur', onBlur);
    return () => {
      window.removeEventListener('keydown', onKeyDown);
      window.removeEventListener('keyup', onKeyUp);
      window.removeEventListener('blur', onBlur);
    };
  }, []);

  // Window-level pan-drag tracking for BOTH Edit and Split tabs so dragging never drops at pane edges
  useEffect(() => {
    if (!panDrag) return;
    const onMove = (e: MouseEvent) => {
      const dx = e.clientX - panDrag.ox;
      const dy = e.clientY - panDrag.oy;
      const moved = panDrag.moved || Math.hypot(dx, dy) >= 4;
      if (moved) {
        if (!panDrag.moved) setPanDrag((cur) => (cur ? { ...cur, moved: true } : null));
        setPanOffset({ x: panDrag.px + dx, y: panDrag.py + dy });
      }
    };
    const onUp = () => setPanDrag(null);
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [panDrag]);

  useEffect(() => {
    if (!splitPanDrag || draggingCut) return;
    const onMove = (e: MouseEvent) => {
      const dx = e.clientX - splitPanDrag.ox;
      const dy = e.clientY - splitPanDrag.oy;
      const moved = splitPanDrag.moved || Math.hypot(dx, dy) >= 4;
      if (moved) {
        if (!splitPanDrag.moved) setSplitPanDrag((cur) => (cur ? { ...cur, moved: true } : null));
        setSplitPanOffset({ x: splitPanDrag.px + dx, y: splitPanDrag.py + dy });
      }
    };
    const onUp = () => setSplitPanDrag(null);
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [splitPanDrag, draggingCut]);

  // Window-level Escape & Delete priority handling
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.defaultPrevented || ime.isComposing(e)) return;
      if ((e.key === 'Delete' || e.key === 'Backspace') && selectedAnnId && !editingTextId && stage === 'studio_edit') {
        e.preventDefault();
        pushHistory(annotations.filter((a) => a.id !== selectedAnnId));
        setSelectedAnnId(null);
        return;
      }
      if (e.key !== 'Escape') return;
      if (editingTextId) {
        e.preventDefault();
        setEditingTextId(null);
      } else if (selectedAnnId) {
        e.preventDefault();
        setSelectedAnnId(null);
      } else if (cropMode) {
        e.preventDefault();
        setCropMode(false);
      } else if (exportOpen) {
        e.preventDefault();
        setExportOpen(false);
      } else if (isTauriRuntime()) {
        e.preventDefault();
        getCurrentWindow().hide().catch(() => {});
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [editingTextId, selectedAnnId, cropMode, exportOpen, stage, annotations, ime]);

  // Window-level split cut-line dragging with neighbor clamping (prevents mid-drag index jump)
  useEffect(() => {
    if (!draggingCut) return;
    const onMove = (e: MouseEvent) => {
      const box = splitBoxRef.current;
      if (!box) return;
      const rect = box.getBoundingClientRect();
      if (draggingCut.axis === 'y') {
        const pct = Math.max(0.02, Math.min(0.98, (e.clientY - rect.top) / Math.max(1, rect.height)));
        const rawPx = Math.round(pct * totalH);
        setYCuts((prev) => {
          const idx = draggingCut.index;
          if (idx < 0 || idx >= prev.length) return prev;
          const lo = idx > 0 ? prev[idx - 1] + 16 : 16;
          const hi = idx < prev.length - 1 ? prev[idx + 1] - 16 : Math.max(lo, totalH - 16);
          const clamped = Math.max(lo, Math.min(hi, rawPx));
          return prev.map((v, i) => (i === idx ? clamped : v));
        });
      } else {
        const pct = Math.max(0.02, Math.min(0.98, (e.clientX - rect.left) / Math.max(1, rect.width)));
        const rawPx = Math.round(pct * totalW);
        setXCuts((prev) => {
          const idx = draggingCut.index;
          if (idx < 0 || idx >= prev.length) return prev;
          const lo = idx > 0 ? prev[idx - 1] + 16 : 16;
          const hi = idx < prev.length - 1 ? prev[idx + 1] - 16 : Math.max(lo, totalW - 16);
          const clamped = Math.max(lo, Math.min(hi, rawPx));
          return prev.map((v, i) => (i === idx ? clamped : v));
        });
      }
    };
    const onUp = () => setDraggingCut(null);
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [draggingCut, totalW, totalH]);

  const handleSplitUndo = () => {
    if (splitUndoStack.length === 0) return;
    const prev = splitUndoStack[splitUndoStack.length - 1];
    setSplitRedoStack((r) => [...r, { yCuts, xCuts }]);
    setSplitUndoStack((u) => u.slice(0, -1));
    setYCuts(prev.yCuts);
    setXCuts(prev.xCuts);
  };

  const handleSplitRedo = () => {
    if (splitRedoStack.length === 0) return;
    const next = splitRedoStack[splitRedoStack.length - 1];
    setSplitUndoStack((u) => [...u.slice(-29), { yCuts, xCuts }]);
    setSplitRedoStack((r) => r.slice(0, -1));
    setYCuts(next.yCuts);
    setXCuts(next.xCuts);
  };

  // Recompute real Smart Seam / Equal / Exact / Grid cuts from backend
  useEffect(() => {
    safeInvoke<SplitCutsResult>('compute_smart_split_cuts', {
      imagePath: capture?.path || null,
      fallbackWidth: totalW,
      fallbackHeight: totalH,
      direction: splitDir,
      mode: splitMode,
      pieces: splitPieces,
      exactUnit,
      exactStep,
      gridRows,
      gridCols,
    }).then((res) => {
      if (res) {
        setYCuts(res.yCuts);
        setXCuts(res.xCuts);
      } else {
        const n = Math.max(1, Math.min(32, splitPieces));
        const baseTotal = splitDir === 'horizontal' ? (capture?.width || 1000) : (capture?.height || 1000);
        const cuts = Array.from({ length: n - 1 }, (_, i) => Math.floor((baseTotal * (i + 1)) / n));
        if (splitDir === 'horizontal') {
          setXCuts(cuts);
          setYCuts([]);
        } else if (splitDir === 'grid') {
          setYCuts(Array.from({ length: gridRows - 1 }, (_, i) => Math.floor((totalH * (i + 1)) / gridRows)));
          setXCuts(Array.from({ length: gridCols - 1 }, (_, i) => Math.floor((totalW * (i + 1)) / gridCols)));
        } else {
          setYCuts(cuts);
          setXCuts([]);
        }
      }
    });
  }, [capture?.path, totalW, totalH, splitDir, splitMode, splitPieces, exactUnit, exactStep, gridRows, gridCols]);

  // Live dual-layer annotation canvas inside Edit Studio
  useEffect(() => {
    const canvas = editCanvasRef.current;
    const box = editBoxRef.current;
    if (!canvas || !box || stage !== 'studio_edit') return;
    const all = draftAnn ? [...annotations, draftAnn] : annotations;
    if (all.length === 0) {
      let ctx: CanvasRenderingContext2D | null = null;
      try {
        ctx = canvas.getContext('2d');
      } catch {
        return;
      }
      if (ctx) ctx.clearRect(0, 0, canvas.width, canvas.height);
      return;
    }
    const cw = Math.max(1, Math.round(box.clientWidth * dpr));
    const ch = Math.max(1, Math.round(box.clientHeight * dpr));
    if (canvas.width !== cw || canvas.height !== ch) {
      canvas.width = cw;
      canvas.height = ch;
    }
    let ctx: CanvasRenderingContext2D | null = null;
    try {
      ctx = canvas.getContext('2d');
    } catch {
      return;
    }
    if (!ctx) return;
    ctx.clearRect(0, 0, cw, ch);
    let backdrop: HTMLCanvasElement | null = null;
    if (editImgRef.current && editImgRef.current.complete && all.some((a) => a.tool === 'gaussianBlur')) {
      const tmp = document.createElement('canvas');
      tmp.width = cw;
      tmp.height = ch;
      const tctx = tmp.getContext('2d');
      if (tctx) {
        tctx.drawImage(editImgRef.current, 0, 0, cw, ch);
        backdrop = tmp;
      }
    }
    renderAnnotationsOntoCanvas(
      ctx,
      cw,
      ch,
      all,
      effectiveEditScale * dpr,
      effectiveEditScale * dpr,
      backdrop,
      editingTextId,
    );
  }, [annotations, draftAnn, editingTextId, stage, dpr, zoom, rotation, effectiveEditScale]);

  const startRealScrollCapture = async () => {
    setScrollCompleted(false);
    setScrollRunning(true);
    const res = await safeInvoke<ScrollProgressPayload>('start_scroll_capture', {
      x: null,
      y: null,
      width: null,
      height: null,
      direction: scrollDirection,
      autoScroll: autoScrolling,
    });
    if (res) {
      setCapture({ path: res.path, originX: 0, originY: 0, width: res.width, height: res.height });
      setScrollFrames(res.frameCount);
    }
  };

  const finishRealScrollCapture = async (targetStage?: StudioStage) => {
    setScrollRunning(false);
    const res = await safeInvoke<CaptureResult | null>('finish_scroll_capture');
    if (res) setCapture(res);
    setZoom('fit');
    setPanOffset({ x: 0, y: 0 });
    setSplitZoom('fit');
    setSplitPanOffset({ x: 0, y: 0 });
    setTool(null);
    setCropMode(false);
    if (targetStage) {
      setStage(targetStage);
    } else {
      setScrollCompleted(true);
    }
  };

  const handleCaptureScreen = async () => {
    if (isTauriRuntime()) {
      await getCurrentWindow().hide().catch(() => {});
      await safeInvoke('open_selection_overlay', { mode: 'capture' });
      return;
    }
    const res = await safeInvoke<CaptureResult>('capture_virtual_screen');
    if (res) {
      setCapture(res);
      setAnnotations([]);
      setUndoStack([]);
      setRedoStack([]);
      setRotation(0);
      setFlipH(false);
      setFlipV(false);
      emitToast(`${t(lang, '已捕获画面', 'Captured')} ${res.width}×${res.height}`);
    }
  };

  const pushHistory = (next: VectorAnnotation[]) => {
    setUndoStack((u) => pushAnnotationHistory(u, annotations));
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
    setUndoStack((u) => pushAnnotationHistory(u, annotations));
    setRedoStack((r) => r.slice(0, -1));
    setAnnotations(next);
  };

  const compositeEditedImage = async (): Promise<{ path: string; pngDataUrl: string | null } | null> => {
    setEditingTextId(null);
    const img = editImgRef.current;
    const hasEdits = annotations.length > 0 || rotation !== 0 || flipH || flipV;
    if (img && img.complete && img.naturalWidth > 0 && hasEdits) {
      const dataUrl = compositeImageWithAnnotationsToDataUrl(
        img,
        { sx: 0, sy: 0, sw: img.naturalWidth, sh: img.naturalHeight },
        effW,
        effH,
        annotations,
        { rotation, flipH, flipV },
      );
      if (dataUrl) {
        const saved = await safeInvoke<string>('save_base64_png_temp', { pngBase64: dataUrl });
        if (saved) return { path: saved, pngDataUrl: dataUrl };
      }
    }
    if (capture?.path) return { path: capture.path, pngDataUrl: null };
    return null;
  };

  const switchToSplitTab = async () => {
    const hasEdits = annotations.length > 0 || rotation !== 0 || flipH || flipV;
    if (hasEdits) {
      const baked = await compositeEditedImage();
      if (baked?.path) {
        const dims = await safeInvoke<[number, number]>('get_image_dimensions', { path: baked.path });
        setCapture((prev) => ({
          path: baked.path,
          originX: prev?.originX || 0,
          originY: prev?.originY || 0,
          width: dims?.[0] || effW,
          height: dims?.[1] || effH,
        }));
        setAnnotations([]);
        setRotation(0);
        setFlipH(false);
        setFlipV(false);
      }
    }
    setStage('studio_split');
  };

  const applyRealCrop = async () => {
    const img = editImgRef.current;
    if (img && img.complete && img.naturalWidth > 0) {
      // First bake existing annotations + rotation + flipH + flipV onto full physical canvas, then crop!
      const bakedUrl = compositeImageWithAnnotationsToDataUrl(
        img,
        { sx: 0, sy: 0, sw: img.naturalWidth, sh: img.naturalHeight },
        effW,
        effH,
        annotations,
        { rotation, flipH, flipV },
      );
      if (bakedUrl) {
        const bakedImg = await new Promise<HTMLImageElement | null>((resolve) => {
          const el = new Image();
          el.onload = () => resolve(el);
          el.onerror = () => resolve(null);
          el.src = bakedUrl;
        });
        if (bakedImg && bakedImg.naturalWidth > 0) {
          const sx = Math.round(cropBox.left * bakedImg.naturalWidth);
          const sy = Math.round(cropBox.top * bakedImg.naturalHeight);
          const sw = Math.max(16, Math.round((cropBox.right - cropBox.left) * bakedImg.naturalWidth));
          const sh = Math.max(16, Math.round((cropBox.bottom - cropBox.top) * bakedImg.naturalHeight));
          const croppedUrl = compositeImageWithAnnotationsToDataUrl(
            bakedImg,
            { sx, sy, sw, sh },
            sw,
            sh,
            [],
          );
          if (croppedUrl) {
            const saved = await safeInvoke<string>('save_base64_png_temp', { pngBase64: croppedUrl });
            if (saved) {
              setCapture({ path: saved, originX: 0, originY: 0, width: sw, height: sh });
              setRotation(0);
              setFlipH(false);
              setFlipV(false);
              setAnnotations([]);
              setUndoStack([]);
              setRedoStack([]);
              setCropMode(false);
              emitToast(t(lang, `已裁剪为 ${sw} × ${sh}`, `Cropped to ${sw} × ${sh}`));
              return;
            }
          }
        }
      }
    }
    setCropMode(false);
    emitToast(t(lang, '请先捕获或加载图像后再裁剪', 'Capture or load an image before cropping'));
  };

  const handlePinOutput = async () => {
    const out = await compositeEditedImage();
    if (!out) {
      emitToast(t(lang, '暂无可贴图的图像', 'No image to pin'));
      return;
    }
    await safeInvoke('create_pin_window', {
      imagePath: out.path,
      x: null,
      y: null,
      width: Math.min(720, Math.round(totalW / dpr)),
      height: Math.min(720, Math.round(totalH / dpr)),
    });
    emitToast(t(lang, '已置顶为桌面贴图', 'Pinned to desktop'));
  };

  const handleCopyOutput = async () => {
    const out = await compositeEditedImage();
    if (!out) {
      emitToast(t(lang, '暂无可复制的图像', 'No image to copy'));
      return;
    }
    await safeInvoke('ingest_capture_to_clipboard', {
      imagePath: out.path,
      ocrText: null,
      copyImageToSystem: true,
    });
    emitToast(t(lang, '已复制合成长图至剪贴板', 'Copied composite image to clipboard'));
  };

  const handleCompleteEdit = async () => {
    const out = await compositeEditedImage();
    if (!out) {
      emitToast(t(lang, '暂无可提交的图像', 'No image to save'));
      return;
    }
    if (sourceContext?.sourceKind) {
      await safeInvoke('apply_long_image_writeback', {
        imagePath: out.path,
        sourceKind: sourceContext.sourceKind,
        sourceId: sourceContext.sourceId || null,
      });
    }
    if (sourceContext?.sourceKind === 'clipboard') {
      // Clipboard row was updated in-place by apply_long_image_writeback; copy bitmap without duplicating history row
      await safeInvoke('write_image_to_clipboard', {
        path: out.path,
        alsoIngestHistory: false,
        sourceName: 'ScreenMind Studio',
      });
    } else {
      await safeInvoke('ingest_capture_to_clipboard', {
        imagePath: out.path,
        ocrText: null,
        copyImageToSystem: true,
      });
    }
    // Pin the completed image onto the desktop (exact 1:1 parity with Screenshot ✓ Complete: Pin + Copy!)
    const pinScale = Math.min(1, 720 / Math.max(1, effW / dpr), 720 / Math.max(1, effH / dpr));
    await safeInvoke('create_pin_window', {
      imagePath: out.path,
      x: null,
      y: null,
      width: Math.max(120, Math.round((effW / dpr) * pinScale)),
      height: Math.max(120, Math.round((effH / dpr) * pinScale)),
    });
    setCapture((prev) => (prev ? { ...prev, path: out.path } : prev));
    setAnnotations([]);
    setRotation(0);
    setFlipH(false);
    setFlipV(false);
    emitToast(
      sourceContext?.sourceKind
        ? t(lang, '已贴图、复制并回写至来源窗口', 'Pinned, copied & synced to source')
        : t(lang, '已贴图至桌面并复制到剪贴板', 'Pinned to desktop & copied to clipboard'),
    );
    if (isTauriRuntime()) {
      getCurrentWindow().hide().catch(() => {});
    }
  };

  const handleExportOutput = async (fmt: string, mode: 'quick' | 'save_as') => {
    const out = await compositeEditedImage();
    if (!out) {
      emitToast(t(lang, '暂无可导出的图像', 'No image to export'));
      return;
    }
    const saved = await safeInvoke<string | null>('export_payload', {
      category: 'screenshot',
      format: fmt === 'jpg' ? 'jpg' : 'png',
      mode,
      sourcePath: out.pngDataUrl ? null : out.path,
      textContent: null,
      pngBase64: out.pngDataUrl,
      suggestedName: null,
    });
    if (saved) {
      emitExportToast(t(lang, '已导出长图', 'Exported image'), saved, lang, (p) => {
        void safeInvoke('reveal_in_explorer', { path: p });
      });
    }
  };

  const handleSendOcrAi = async (focusAi: boolean) => {
    const out = await compositeEditedImage();
    if (!out) return;
    if (onSendToOcr && !focusAi) {
      onSendToOcr(out.path);
      return;
    }
    const ocr = await safeInvoke<{ text: string }>('run_ocr_on_file', { path: out.path });
    await safeInvoke('expand_active_ai_to_split', {
      payload: { imagePath: out.path, ocrText: ocr?.text || '', prompt: null, messages: [], focusAi },
    });
  };

  const beginEditDraw = (lx: number, ly: number) => {
    if (cropMode || !tool) return;
    // Convert CSS display coords into canonical full-resolution image coords (`effW x effH`)
    // so every annotation stays 100% locked to its exact image pixels across all zoom levels!
    const inv = 1 / Math.max(0.01, effectiveEditScale);
    const ix = lx * inv;
    const iy = ly * inv;
    if (tool === 'eraser') {
      setSelectedAnnId(null);
      if (eraserMode === 'whole') {
        const hitIdx = [...annotations].reverse().findIndex((a) => hitTestAnnotation(a, ix, iy, Math.max(10, eraserSize / 2) * inv));
        if (hitIdx >= 0) {
          const idx = annotations.length - 1 - hitIdx;
          pushHistory(annotations.filter((_, i) => i !== idx));
        }
        setDragOrigin({ x: ix, y: iy });
        return;
      }
      // Partial eraser (`局部擦除`): ALWAYS paint a destination-out stroke ONLY where the cursor touches!
      setDragOrigin({ x: ix, y: iy });
      setDraftAnn({
        id: `lann-${Date.now()}`,
        tool: 'eraserStroke',
        x: ix,
        y: iy,
        w: 0,
        h: 0,
        points: [{ x: ix, y: iy }],
        color: '#000000',
        strokeWidth: eraserSize * inv,
        opacity: 100,
        eraserSize: eraserSize * inv,
      });
      return;
    }
    if (tool === 'text') {
      const baseList =
        editingTextId
          ? annotations.filter((a) => !(a.id === editingTextId && a.tool === 'text' && !(a.text || '').trim()))
          : annotations;
      const id = `lann-${Date.now()}`;
      pushHistory([
        ...baseList,
        {
          id,
          tool: 'text',
          x: ix,
          y: iy,
          w: 140 * inv,
          h: 28 * inv,
          color,
          strokeWidth: strokeWidth * inv,
          opacity: Math.round(opacity * 100),
          text: '',
          fontSize: textFontSize * inv,
          fontFamily: textFont,
          bold: textBold,
          italic: textItalic,
          underline: textUnderline,
        },
      ]);
      setEditingTextId(id);
      setSelectedAnnId(id);
      return;
    }
    setEditingTextId(null);
    setSelectedAnnId(null);
    if (tool === 'stepCounter') {
      const id = `lann-${Date.now()}`;
      const sizeTag = stepSize <= 18 ? 'S' : stepSize >= 28 ? 'L' : 'M';
      pushHistory([
        ...annotations,
        { id, tool: 'stepCounter', x: ix, y: iy, w: 26 * inv, h: 26 * inv, color, strokeWidth: strokeWidth * inv, opacity: Math.round(opacity * 100), stepNum: nextStepNumber(annotations), stepSize: sizeTag },
      ]);
      setSelectedAnnId(id);
      return;
    }
    const id = `lann-${Date.now()}`;
    setDragOrigin({ x: ix, y: iy });
    if (tool === 'pen' || tool === 'highlighter') {
      setDraftAnn({ id, tool, x: ix, y: iy, w: 0, h: 0, points: [{ x: ix, y: iy }], color, strokeWidth: strokeWidth * inv, opacity: Math.round((tool === 'highlighter' ? Math.min(opacity, 0.5) : opacity) * 100) });
    } else if (tool === 'lineArrow') {
      setDraftAnn({ id, tool: 'lineArrow', x: ix, y: iy, x2: ix, y2: iy, w: 0, h: 0, color, strokeWidth: strokeWidth * inv, opacity: Math.round(opacity * 100), lineKind });
    } else if (tool === 'gaussianBlur') {
      setDraftAnn({ id, tool: 'gaussianBlur', x: ix, y: iy, w: 0, h: 0, color, strokeWidth: strokeWidth * inv, opacity: 100, blurRadius: blurRadius * inv, blurShape: 'rect', maskStyle: blurMode });
    } else {
      const fillMode = shapeFilled ? 'solid' : shapeDashed ? 'dashed' : 'outline';
      setDraftAnn({ id, tool: 'shape', x: ix, y: iy, w: 0, h: 0, color, strokeWidth: strokeWidth * inv, opacity: Math.round(opacity * 100), shapeKind, shapeFill: fillMode });
    }
  };

  const moveEditDraw = (lx: number, ly: number, shiftKey: boolean) => {
    if (!dragOrigin) return;
    const inv = 1 / Math.max(0.01, effectiveEditScale);
    const ix = lx * inv;
    const iy = ly * inv;
    if (tool === 'eraser' && eraserMode === 'whole') {
      const hitIdx = [...annotations].reverse().findIndex((a) => hitTestAnnotation(a, ix, iy, Math.max(10, eraserSize / 2) * inv));
      if (hitIdx >= 0) {
        const idx = annotations.length - 1 - hitIdx;
        pushHistory(annotations.filter((_, i) => i !== idx));
      }
      return;
    }
    if (!draftAnn) return;
    if (draftAnn.tool === 'pen' || draftAnn.tool === 'highlighter' || draftAnn.tool === 'eraserStroke') {
      setDraftAnn({ ...draftAnn, points: [...(draftAnn.points || []), { x: ix, y: iy }] });
    } else if (draftAnn.tool === 'lineArrow') {
      const end = snapLineEndpoint(dragOrigin.x, dragOrigin.y, ix, iy, shiftKey);
      setDraftAnn({ ...draftAnn, x2: end.x, y2: end.y, w: end.x - dragOrigin.x, h: end.y - dragOrigin.y });
    } else if (draftAnn.tool === 'shape' || draftAnn.tool === 'gaussianBlur') {
      setDraftAnn({ ...draftAnn, ...constrainShapeBox(dragOrigin.x, dragOrigin.y, ix, iy, shiftKey) });
    }
  };

  const endEditDraw = () => {
    if (draftAnn) {
      pushHistory([...annotations, draftAnn]);
      setSelectedAnnId(draftAnn.tool === 'eraserStroke' ? null : draftAnn.id);
      setDraftAnn(null);
    }
    setDragOrigin(null);
  };

  const splitCuts = splitDir === 'horizontal' ? xCuts : yCuts;

  // Exact 1:1 reused 26×26 Single-Dot Scroll Indicator from SelectionOverlayWindow (Image 2)
  const renderDotIndicator = (val: number, maxVal: number, neutral = false) => {
    const dia = Math.max(4, Math.min(16, Math.round(4 + (val / maxVal) * 12)));
    return (
      <span
        data-sm-wheel-adjust="true"
        data-testid="edit-dot-indicator"
        data-sm-tip={t(lang, `滚轮调节粗细 (${val}px)`, `Scroll to adjust (${val}px)`)}
        data-sm-tip-pos="top"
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

  // Exact 1:1 reused 58×22 Slender 3px Opacity Slider from SelectionOverlayWindow (Image 2)
  const renderOpacitySlider = (pct: number, onChangePct: (next: number) => void) => {
    const clamped = Math.max(20, Math.min(100, Math.round(pct)));
    const ratio = (clamped - 20) / 80;
    const thumbX = Math.round(ratio * 48);
    return (
      <span
        data-testid="edit-slender-opacity-slider"
        data-sm-tip={`${t(lang, '不透明度', 'Opacity')} ${clamped}%`}
        data-sm-tip-pos="top"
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

  // L1: Enforce OS min_inner_size 820×540
  useEffect(() => {
    void syncWindowMinSize(820, 540, false);
  }, []);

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
        data-testid="long-image-titlebar"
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
          <strong style={{ fontSize: 13, fontWeight: 600, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>
            {stage === 'studio_split'
              ? t(lang, '图像分割', 'Image Split')
              : stage === 'capturing'
                ? t(lang, '滚动长截图', 'Scrolling Capture')
                : t(lang, '图像编辑', 'Image Edit')}
          </strong>
        </div>

        <div
          style={{
            justifySelf: 'center',
            display: 'inline-flex',
            gap: 3,
            padding: 2,
            borderRadius: 'var(--sm-radius-control-lg)',
            background: 'var(--sm-control-fill)',
            border: '1px solid var(--sm-border-card)',
          }}
        >
          <button
            type="button"
            onClick={() => setStage('studio_edit')}
            style={{
              height: 26,
              padding: '0 12px',
              borderRadius: 'var(--sm-radius-menu-item)',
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
            onClick={() => void switchToSplitTab()}
            style={{
              height: 26,
              padding: '0 12px',
              borderRadius: 'var(--sm-radius-menu-item)',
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

        <div style={{ display: 'flex', alignItems: 'center', gap: 6, justifySelf: 'end', flexShrink: 0 }}>
          <span
            className="tabular"
            style={{
              padding: '3px 7px',
              borderRadius: 6,
              background: 'var(--sm-control-fill)',
              fontFamily: 'var(--font-mono)',
              fontSize: 10.8,
              color: 'var(--sm-text-secondary)',
              whiteSpace: 'nowrap',
              flexShrink: 0,
            }}
          >
            {totalW} × {totalH} px
          </span>
          <span style={{ width: 1, height: 14, background: 'var(--sm-border-subtle)' }} />
          {sourceContext?.sourceKind !== 'ocr' && sourceContext?.sourceKind !== 'clipboard' && (
            <button type="button" className="sm-tile-28-r7" data-sm-tip={t(lang, '重新选框滚动截图', 'Re-Scroll Capture')} aria-label={t(lang, '重新选框滚动截图', 'Re-Scroll Capture')} onClick={handleCaptureScreen}>
              <SfIcon name="arrow.up.and.down.text.horizontal" pt={12.5} />
            </button>
          )}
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
            }}
          >
            <SfIcon name={windowPinned ? 'pin.fill' : 'pin'} pt={12.5} />
          </button>
          <span className="sm-vdiv" />
          <WindowCaptionControls lang={lang} />
        </div>
      </div>

      {/* Stage 1: Real Scroll Capturing + Completed HUD + Shadowless 178px Side Live Preview */}
      {stage === 'capturing' && (
        <div style={{ flex: 1, padding: 20, display: 'flex', gap: 16, alignItems: 'flex-start', justifyContent: 'center', overflow: 'auto', background: 'rgba(0,0,0,0.28)' }}>
          <div style={{ display: 'flex', flexDirection: 'column', alignItems: 'flex-end', gap: 8 }}>
            <div
              style={{
                position: 'relative',
                width: 460,
                height: 212,
                border: '2.5px solid var(--sm-selection)',
                borderRadius: 3,
                background: 'rgba(255,255,255,0.04)',
                display: 'flex',
                flexDirection: 'column',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 10,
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
              <div>
                {scrollRunning
                  ? t(lang, `正在拼接滚动帧（已合成 ${scrollFrames} 帧 · ${totalW}×${totalH}）`, `Stitching frames (${scrollFrames} frames · ${totalW}×${totalH})`)
                  : t(lang, '透明鼠标穿透选区（直接滚轮 / 自动滚轮拼接下方窗口）', 'Click-Through Region (Auto or manual scroll stitching)')}
              </div>
              {!scrollRunning && !scrollCompleted && (
                <button type="button" className="sm-primary-btn" onClick={() => void startRealScrollCapture()}>
                  {t(lang, '开始滚动拼接', 'Start Scroll Stitch')}
                </button>
              )}
            </div>

            {!scrollCompleted ? (
              <div className="sm-floating-bar">
                <span style={{ width: 14, height: 24, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', color: 'var(--sm-text-tertiary)', opacity: 0.75, cursor: 'grab' }}>
                  <SfIcon name="line.3.horizontal" pt={9.5} />
                </span>
                <button
                  type="button"
                  className={`sm-tile-28 ${autoScrolling ? 'is-soft-active' : ''}`}
                  data-sm-tip="Auto Scroll"
                  aria-label="Auto Scroll"
                  onClick={() => {
                    const next = !autoScrolling;
                    setAutoScrolling(next);
                    void safeInvoke('set_scroll_capture_options', { autoScroll: next, paused: null, direction: null });
                  }}
                >
                  <SfIcon name={autoScrolling ? 'pause.circle' : 'play.circle'} pt={12.5} />
                </button>
                <button
                  type="button"
                  className={`sm-tile-28 ${captureEnabled ? 'is-soft-active' : ''}`}
                  data-sm-tip="Capture Enabled"
                  aria-label="Capture Enabled"
                  onClick={() => {
                    const next = !captureEnabled;
                    setCaptureEnabled(next);
                    void safeInvoke('set_scroll_capture_options', { autoScroll: null, paused: !next, direction: null });
                  }}
                >
                  <SfIcon name="camera.viewfinder" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button
                  type="button"
                  className={`sm-tile-28 ${scrollDirection === 'vertical' ? 'is-soft-active' : ''}`}
                  data-sm-tip="Vertical"
                  aria-label="Vertical"
                  onClick={() => {
                    setScrollDirection('vertical');
                    void safeInvoke('set_scroll_capture_options', { autoScroll: null, paused: null, direction: 'vertical' });
                  }}
                >
                  <SfIcon name="arrow.up.and.down" pt={12.5} />
                </button>
                <button
                  type="button"
                  className={`sm-tile-28 ${scrollDirection === 'horizontal' ? 'is-soft-active' : ''}`}
                  data-sm-tip="Horizontal"
                  aria-label="Horizontal"
                  onClick={() => {
                    setScrollDirection('horizontal');
                    void safeInvoke('set_scroll_capture_options', { autoScroll: null, paused: null, direction: 'horizontal' });
                  }}
                >
                  <SfIcon name="arrow.left.and.right" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button
                  type="button"
                  className="sm-tile-28"
                  data-sm-tip={t(lang, '重置', 'Reset')}
                  aria-label={t(lang, '重置', 'Reset')}
                  onClick={async () => {
                    const r = await safeInvoke<ScrollProgressPayload | null>('reset_scroll_capture');
                    if (r) {
                      setCapture({ path: r.path, originX: 0, originY: 0, width: r.width, height: r.height });
                      setScrollFrames(1);
                    }
                    emitToast(t(lang, '已重置滚动拼接缓存', 'Reset scroll buffer'));
                  }}
                >
                  <SfIcon name="arrow.counterclockwise" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip={t(lang, '完成并分割', 'Finish & Split')} aria-label={t(lang, '完成并分割', 'Finish & Split')} onClick={() => void finishRealScrollCapture('studio_split')}>
                  <SfIcon name="rectangle.split.2x1" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip={t(lang, '完成并编辑', 'Finish & Edit')} aria-label={t(lang, '完成并编辑', 'Finish & Edit')} onClick={() => void finishRealScrollCapture('studio_edit')}>
                  <SfIcon name="slider.horizontal.below.rectangle" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip="Cancel" aria-label="Cancel" onClick={() => void finishRealScrollCapture('studio_edit')}>
                  <SfIcon name="xmark" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-30-cta" data-sm-tip="Finish" aria-label="Finish" onClick={() => void finishRealScrollCapture()}>
                  <SfIcon name="checkmark" pt={12.5} />
                </button>
              </div>
            ) : (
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
                  {imgUrl ? (
                    <img src={imgUrl} alt="thumb" style={{ width: 22, height: 22, borderRadius: 4, objectFit: 'cover' }} />
                  ) : (
                    <span style={{ width: 22, height: 22, borderRadius: 4, background: 'linear-gradient(180deg,#38bdf8,#1e293b)', display: 'inline-block' }} />
                  )}
                  {totalW} × {totalH}
                  <SfIcon name="arrow.up.left.and.arrow.down.right" pt={9.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip={t(lang, '长图分割', 'Split Long Image')} aria-label={t(lang, '长图分割', 'Split Long Image')} onClick={() => setStage('studio_split')}>
                  <SfIcon name="rectangle.split.2x1" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip="Pin" aria-label="Pin" onClick={() => void handlePinOutput()}>
                  <SfIcon name="pin" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip="OCR" aria-label="OCR" onClick={() => void handleSendOcrAi(false)}>
                  <SfIcon name="text.viewfinder" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip="Ask AI" aria-label="Ask AI" onClick={() => void handleSendOcrAi(true)}>
                  <SfIcon name="sparkles" pt={12.5} />
                </button>
                <span className="sm-vdiv-18" />
                <button type="button" className="sm-tile-28" data-sm-tip="Save" aria-label="Save" onClick={() => void handleExportOutput('png', 'quick')}>
                  <SfIcon name="arrow.down.to.line" pt={12.5} />
                </button>
                <button type="button" className="sm-tile-30-cta" data-sm-tip="Copy" aria-label="Copy" onClick={() => void handleCopyOutput()}>
                  <CustomIcon name="copy_squares" size={14} />
                </button>
                <button type="button" className="sm-tile-28" data-sm-tip="Close" aria-label="Close" onClick={() => setScrollCompleted(false)}>
                  <SfIcon name="xmark" pt={12.5} />
                </button>
              </div>
            )}
          </div>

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
                    {scrollCompleted ? t(lang, '已完成', 'Completed') : scrollRunning ? t(lang, '拼接中…', 'Stitching…') : t(lang, '就绪', 'Ready')}
                  </span>
                  <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 9.8, color: 'var(--sm-text-tertiary)' }}>
                    {totalW} × {totalH}
                  </span>
                </div>
              </div>
              <div style={{ padding: 8 }}>
                {imgUrl ? (
                  <div style={{ maxHeight: 220, overflowY: 'auto', borderRadius: 4, border: '1px solid var(--sm-border-subtle)' }}>
                    <img src={imgUrl} alt="live-scroll" style={{ width: '100%', display: 'block' }} />
                  </div>
                ) : (
                  <div style={{ height: 178, borderRadius: 4, background: 'linear-gradient(180deg,rgba(56,189,248,0.22) 0%,rgba(255,255,255,0.08) 45%,rgba(56,189,248,0.16) 100%)', border: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 10, color: 'var(--sm-text-secondary)', textAlign: 'center', padding: 8 }}>
                    {t(lang, '连续实时拼接长图流', 'Continuous Live Stitched Strip')}
                  </div>
                )}
              </div>
            </div>
          )}
        </div>
      )}

      {/* Stage 2: 920×620 Long Image Edit Studio (BOTTOM 36px Transform Capsule + Full 18-Btn Bar + Shared AnnotationEngine) */}
      {stage === 'studio_edit' && (
        <div style={{ flex: 1, minHeight: 0, display: 'flex', flexDirection: 'column' }}>
          <div
            className="sm-checker"
            onWheel={(e) => {
              const action = ScrollWheelRouter.route({
                isOverPassthroughRegion: isEventOverWheelPassthrough(e.target),
                ctrlPressed: e.ctrlKey,
                hasActiveAnnotationTool: tool !== null,
                hasSelectedAnnotation: Boolean(selectedAnnId || editingTextId),
                supportsCanvasZoom: true,
              });
              if (action === 'passThrough') return;
              if (action === 'zoomCanvas') {
                e.preventDefault();
                const precise = isPreciseWheelEvent(e.deltaY, e.deltaMode);
                const curScale = zoom === 'fit' ? editFitScale : zoom;
                const nextScale = computeCanvasZoomScale(curScale, e.deltaY, precise, Math.min(0.05, editFitScale));
                zoomAroundPoint(nextScale, e.clientX, e.clientY);
                return;
              }
              const steps = wheelFilterRef.current.feed(e.deltaY, { deltaMode: e.deltaMode });
              if (steps === 0) return;
              e.preventDefault();
              if (tool === null) {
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
                const next = Math.max(10, Math.min(72, Math.round(liveStyleRef.current.textFontSize + steps)));
                liveStyleRef.current.textFontSize = next;
                setTextFontSize(next);
                applyStyleToActiveAnnotation({ fontSize: next }, ['text']);
              } else if (tool === 'stepCounter') {
                const next = Math.max(11, Math.min(48, Math.round(liveStyleRef.current.stepSize + steps)));
                liveStyleRef.current.stepSize = next;
                setStepSize(next);
                const sizeTag: 'S' | 'M' | 'L' = next <= 16 ? 'S' : next >= 21 ? 'L' : 'M';
                applyStyleToActiveAnnotation({ fontSize: next, stepSize: sizeTag }, ['stepCounter']);
              } else if (tool === 'gaussianBlur') {
                const next = Math.max(4, Math.min(42, Math.round(liveStyleRef.current.blurRadius + steps * 2)));
                liveStyleRef.current.blurRadius = next;
                setBlurRadius(next);
                applyStyleToActiveAnnotation({ blurRadius: next }, ['gaussianBlur']);
              } else if (tool === 'eraser') {
                const next = Math.max(3, Math.min(48, Math.round(liveStyleRef.current.eraserSize + steps * 2)));
                liveStyleRef.current.eraserSize = next;
                setEraserSize(next);
              } else {
                const next = Math.max(1, Math.min(18, Math.round(liveStyleRef.current.strokeWidth + steps)));
                liveStyleRef.current.strokeWidth = next;
                setStrokeWidth(next);
                applyStyleToActiveAnnotation({ strokeWidth: next }, ['shape', 'lineArrow', 'pen', 'highlighter']);
              }
            }}
            style={{ flex: 1, minHeight: 0, position: 'relative', padding: 0, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', overflow: 'hidden' }}
          >
            <div
              ref={editScrollRef}
              onMouseDown={(e) => {
                if (e.button !== 0) return;
                if ((e.target as HTMLElement).closest('button, input, textarea, [data-sm-wheel-passthrough]')) return;
                // Holding Ctrl ALWAYS pans the zoomed canvas — even while an annotation tool is active!
                if (e.ctrlKey) {
                  e.preventDefault();
                  setPanDrag({
                    ox: e.clientX,
                    oy: e.clientY,
                    px: panOffset.x,
                    py: panOffset.y,
                    moved: false,
                  });
                  return;
                }
                // Clicking empty checkerboard outside the image while a tool is active deselects the tool!
                if (tool !== null && !editBoxRef.current?.contains(e.target as Node)) {
                  setTool(null);
                  setSelectedAnnId(null);
                  setEditingTextId(null);
                  setColorPopoverOpen(false);
                  return;
                }
                if (cropMode || tool !== null) return;
                e.preventDefault();
                setPanDrag({
                  ox: e.clientX,
                  oy: e.clientY,
                  px: panOffset.x,
                  py: panOffset.y,
                  moved: false,
                });
              }}
              onMouseUp={(e) => {
                if (panDrag) {
                  const wasClick = !panDrag.moved;
                  setPanDrag(null);
                  // Local click-to-zoom-in when browsing with no tool selected (skip if Ctrl was held for panning)
                  if (wasClick && !e.ctrlKey && tool === null && !cropMode && editBoxRef.current?.contains(e.target as Node)) {
                    const readableScale = Math.max(
                      editFitScale * 2.5,
                      Math.min(1.0, (viewportSize.w - 48) / Math.max(1, effW)),
                    );
                    const nextScale = zoom === 'fit' ? readableScale : Math.min(4.0, zoom * 1.45);
                    zoomAroundPoint(nextScale, e.clientX, e.clientY);
                  }
                }
              }}
              onDoubleClick={(e) => {
                if (cropMode || tool !== null) return;
                if ((e.target as HTMLElement).closest('button, input, textarea')) return;
                if (zoom === 'fit') {
                  const readableScale = Math.max(
                    editFitScale * 2.5,
                    Math.min(1.0, (viewportSize.w - 48) / Math.max(1, effW)),
                  );
                  zoomAroundPoint(readableScale, e.clientX, e.clientY);
                } else {
                  setZoom('fit');
                  setPanOffset({ x: 0, y: 0 });
                }
              }}
              style={{
                flex: 1,
                width: '100%',
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                minHeight: 0,
                overflow: 'hidden',
                userSelect: 'none',
                cursor: ctrlHeld
                  ? panDrag?.moved
                    ? 'grabbing'
                    : 'grab'
                  : cropMode
                    ? 'default'
                    : tool === null
                      ? panDrag?.moved
                        ? 'grabbing'
                        : zoom === 'fit'
                          ? 'zoom-in'
                          : 'grab'
                      : 'default',
              }}
            >
              <div
                ref={editBoxRef}
                onMouseDown={(e) => {
                  if (e.ctrlKey) return; // Let Ctrl+Drag bubble to editScrollRef for canvas panning
                  if (cropMode) return;
                  if ((e.target as HTMLElement).tagName === 'TEXTAREA') return;
                  if (tool === null) {
                    const rect = e.currentTarget.getBoundingClientRect();
                    const inv = 1 / Math.max(0.01, effectiveEditScale);
                    const hit = [...annotations]
                      .reverse()
                      .find((a) => hitTestAnnotation(a, (e.clientX - rect.left) * inv, (e.clientY - rect.top) * inv, 8 * inv));
                    if (hit) {
                      e.stopPropagation();
                      setSelectedAnnId(hit.id);
                      return;
                    }
                    setSelectedAnnId(null);
                    return;
                  }
                  const rect = e.currentTarget.getBoundingClientRect();
                  beginEditDraw(e.clientX - rect.left, e.clientY - rect.top);
                }}
                onMouseMove={(e) => {
                  const rect = e.currentTarget.getBoundingClientRect();
                  if (cropDrag) {
                    const dx = (e.clientX - cropDrag.ox) / Math.max(1, rect.width);
                    const dy = (e.clientY - cropDrag.oy) / Math.max(1, rect.height);
                    const c = { ...cropDrag.init };
                    if (cropDrag.handle === 'nw') {
                      c.left = Math.max(0, Math.min(c.right - 0.1, c.left + dx));
                      c.top = Math.max(0, Math.min(c.bottom - 0.1, c.top + dy));
                    } else if (cropDrag.handle === 'ne') {
                      c.right = Math.min(1, Math.max(c.left + 0.1, c.right + dx));
                      c.top = Math.max(0, Math.min(c.bottom - 0.1, c.top + dy));
                    } else if (cropDrag.handle === 'sw') {
                      c.left = Math.max(0, Math.min(c.right - 0.1, c.left + dx));
                      c.bottom = Math.min(1, Math.max(c.top + 0.1, c.bottom + dy));
                    } else if (cropDrag.handle === 'se') {
                      c.right = Math.min(1, Math.max(c.left + 0.1, c.right + dx));
                      c.bottom = Math.min(1, Math.max(c.top + 0.1, c.bottom + dy));
                    } else {
                      const w = c.right - c.left;
                      const h = c.bottom - c.top;
                      c.left = Math.max(0, Math.min(1 - w, c.left + dx));
                      c.top = Math.max(0, Math.min(1 - h, c.top + dy));
                      c.right = c.left + w;
                      c.bottom = c.top + h;
                    }
                    setCropBox(c);
                    return;
                  }
                  if (!cropMode && tool === 'eraser') {
                    setEraserCursorPos({ x: e.clientX - rect.left, y: e.clientY - rect.top });
                  } else if (eraserCursorPos) {
                    setEraserCursorPos(null);
                  }
                  if (dragOrigin) {
                    moveEditDraw(e.clientX - rect.left, e.clientY - rect.top, e.shiftKey);
                  }
                }}
                onMouseLeave={() => setEraserCursorPos(null)}
                onMouseUp={() => {
                  if (cropDrag) setCropDrag(null);
                  if (dragOrigin) endEditDraw();
                }}
                style={{
                  position: 'relative',
                  width: editDisplayW,
                  height: editDisplayH,
                  flexShrink: 0,
                  transform: `translate(${panOffset.x}px, ${panOffset.y}px)`,
                  borderRadius: 6,
                  border: '1px solid var(--sm-border-strong)',
                  background: 'var(--sm-bg-window)',
                  overflow: 'hidden',
                  cursor: ctrlHeld
                    ? panDrag?.moved
                      ? 'grabbing'
                      : 'grab'
                    : cropMode
                      ? 'default'
                      : tool === null
                        ? panDrag?.moved
                          ? 'grabbing'
                          : zoom === 'fit'
                            ? 'zoom-in'
                            : 'grab'
                        : tool === 'eraser'
                          ? 'none'
                          : tool === 'text'
                            ? 'text'
                            : 'crosshair',
                  display: 'flex',
                  alignItems: 'center',
                  justifyContent: 'center',
                  textAlign: 'center',
                }}
              >
                {imgUrl ? (
                  <img
                    ref={editImgRef}
                    src={imgUrl}
                    alt="long-image"
                    crossOrigin="anonymous"
                    draggable={false}
                    style={{
                      width: rot90 ? editDisplayH : '100%',
                      height: rot90 ? editDisplayW : '100%',
                      objectFit: 'fill',
                      transform: `rotate(${rotation}deg) scaleX(${flipH ? -1 : 1}) scaleY(${flipV ? -1 : 1})`,
                    }}
                  />
                ) : (
                  <div style={{ padding: 16, display: 'flex', flexDirection: 'column', gap: 8, alignItems: 'center' }}>
                    <span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>
                      {t(lang, '画布支持 8 工具实时拖拽标注、裁剪旋转、智能分流滚轮与原图回写', 'Supports 8-tool drag markup, crop/rotate, smart wheel & source write-back')}
                    </span>
                    <button type="button" className="sm-secondary-btn" onClick={handleCaptureScreen}>
                      {t(lang, '捕获当前桌面以编辑', 'Capture Desktop to Edit')}
                    </button>
                  </div>
                )}

                <canvas
                  ref={editCanvasRef}
                  style={{ position: 'absolute', inset: 0, width: '100%', height: '100%', pointerEvents: 'none' }}
                />

                <EraserRingCursor
                  visible={!cropMode && tool === 'eraser' && eraserCursorPos !== null}
                  x={eraserCursorPos?.x ?? 0}
                  y={eraserCursorPos?.y ?? 0}
                  size={eraserSize}
                  mode={eraserMode}
                />

                {!cropMode && (
                  <AnnotationSelectionOverlay
                    annotation={(() => {
                      const raw =
                        selectedAnnId && selectedAnnId !== editingTextId
                          ? annotations.find((a) => a.id === selectedAnnId) ?? null
                          : null;
                      return raw ? scaleAnnotationCoords(raw, effectiveEditScale) : null;
                    })()}
                    canvasWidth={editDisplayW}
                    canvasHeight={editDisplayH}
                    onPreviewUpdate={(nextAnn) => {
                      const inv = 1 / Math.max(0.01, effectiveEditScale);
                      const canonical = scaleAnnotationCoords(nextAnn, inv);
                      setAnnotations((prev) => prev.map((a) => (a.id === canonical.id ? canonical : a)));
                    }}
                    onCommitTransform={(beforeAnn, afterAnn) => {
                      const inv = 1 / Math.max(0.01, effectiveEditScale);
                      const canonicalBefore = scaleAnnotationCoords(beforeAnn, inv);
                      const canonicalAfter = scaleAnnotationCoords(afterAnn, inv);
                      const beforeSnapshot = annotations.map((a) => (a.id === canonicalBefore.id ? canonicalBefore : a));
                      setUndoStack((u) => pushAnnotationHistory(u, beforeSnapshot));
                      setRedoStack([]);
                      setAnnotations((prev) => prev.map((a) => (a.id === canonicalAfter.id ? canonicalAfter : a)));
                    }}
                    onDoubleClickText={(ann) => {
                      setTool('text');
                      setEditingTextId(ann.id);
                      setSelectedAnnId(ann.id);
                    }}
                  />
                )}

                {annotations
                  .filter((a) => a.tool === 'text' && editingTextId === a.id)
                  .map((ann) => (
                    <div
                      key={ann.id}
                      style={{
                        position: 'absolute',
                        left: ann.x * effectiveEditScale - 7,
                        top: ann.y * effectiveEditScale - 4,
                        padding: '3px 6px',
                        border: '1px dashed var(--sm-accent)',
                        borderRadius: 4,
                        zIndex: 25,
                      }}
                    >
                      <textarea
                        autoFocus
                        rows={Math.max(1, (ann.text || '').split('\n').length)}
                        value={ann.text || ''}
                        {...ime.compositionProps}
                        onChange={(e) =>
                          setAnnotations((prev) => prev.map((a) => (a.id === ann.id ? { ...a, text: e.target.value } : a)))
                        }
                        onKeyDown={(e) => {
                          if (ime.isComposing(e)) return;
                          if (e.key === 'Enter' && !e.shiftKey) {
                            e.preventDefault();
                            setEditingTextId(null);
                          }
                        }}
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
                          fontSize: (ann.fontSize || 16) * effectiveEditScale,
                          fontWeight: 700,
                          lineHeight: `${(ann.fontSize || 16) * 1.32}px`,
                          height: `${Math.max(1, (ann.text || '').split('\n').length) * (ann.fontSize || 16) * 1.32}px`,
                          minWidth: 110,
                          textAlign: 'left',
                        }}
                      />
                    </div>
                  ))}

                {/* Interactive Anchored 4-Corner Crop Overlay */}
                {cropMode && (
                  <div
                    onMouseDown={(e) => {
                      e.stopPropagation();
                      setCropDrag({ handle: 'move', ox: e.clientX, oy: e.clientY, init: cropBox });
                    }}
                    style={{
                      position: 'absolute',
                      left: `${cropBox.left * 100}%`,
                      top: `${cropBox.top * 100}%`,
                      width: `${(cropBox.right - cropBox.left) * 100}%`,
                      height: `${(cropBox.bottom - cropBox.top) * 100}%`,
                      border: '2px dashed var(--sm-accent)',
                      boxShadow: '0 0 0 9999px rgba(0,0,0,0.38)',
                      cursor: 'move',
                      zIndex: 30,
                    }}
                  >
                    {(
                      [
                        ['nw', { top: -6, left: -6 }, 'nwse-resize'],
                        ['ne', { top: -6, right: -6 }, 'nesw-resize'],
                        ['sw', { bottom: -6, left: -6 }, 'nesw-resize'],
                        ['se', { bottom: -6, right: -6 }, 'nwse-resize'],
                      ] as const
                    ).map(([h, pos, cur]) => (
                      <span
                        key={h}
                        onMouseDown={(e) => {
                          e.stopPropagation();
                          setCropDrag({ handle: h, ox: e.clientX, oy: e.clientY, init: cropBox });
                        }}
                        style={{
                          position: 'absolute',
                          ...pos,
                          width: 12,
                          height: 12,
                          borderRadius: '50%',
                          background: '#fff',
                          border: '2px solid var(--sm-accent)',
                          cursor: cur,
                        }}
                      />
                    ))}
                  </div>
                )}
              </div>
            </div>

            {/* BOTTOM Floating Side-by-Side Overlay (Left: Tool Property Bar | Right: Transform & Zoom Capsule)
                Zero document-flow height so toggling any tool causes 0px canvas jump! */}
            <div
              data-testid="edit-floating-overlay-row"
              style={{
                position: 'absolute',
                bottom: 12,
                left: 14,
                right: 14,
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 8,
                pointerEvents: 'none',
                zIndex: 20,
              }}
            >
              {/* LEFT: Floating Tool Property Bar (`floatingCapsuleMode = true`, tooltips & popovers open UPWARD) */}
              {tool !== null && !cropMode && (
                <div
                  key={tool}
                  data-testid="edit-floating-property-bar"
                  data-floating-capsule="true"
                  className="sm-edit-floating-capsule sm-edit-capsule-fade"
                >
                  {/* Shape Properties — 1:1 reused from SelectionOverlayWindow (Image 2) */}
                  {tool === 'shape' && (
                    <>
                      {renderDotIndicator(strokeWidth, 18)}
                      <span className="sm-capsule-divider" />
                      <button
                        type="button"
                        className={`sm-btn-26 ${shapeKind === 'rect' ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '矩形', 'Rectangle')}
                        data-sm-tip-pos="top"
                        aria-label={t(lang, '矩形', 'Rectangle')}
                        onClick={() => { setShapeKind('rect'); applyStyleToActiveAnnotation({ shapeKind: 'rect' }, ['shape']); }}
                      >
                        <SfIcon name="square" pt={12} />
                      </button>
                      <button
                        type="button"
                        className={`sm-btn-26 ${shapeKind === 'oval' ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '椭圆', 'Ellipse')}
                        data-sm-tip-pos="top"
                        aria-label={t(lang, '椭圆', 'Ellipse')}
                        onClick={() => { setShapeKind('oval'); applyStyleToActiveAnnotation({ shapeKind: 'oval' }, ['shape']); }}
                      >
                        <SfIcon name="circle" pt={12} />
                      </button>
                      <span className="sm-capsule-divider" />
                      <button
                        type="button"
                        className={`sm-btn-26 ${!shapeFilled && !shapeDashed ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '实线描边', 'Solid Stroke')}
                        data-sm-tip-pos="top"
                        aria-label={t(lang, '实线描边', 'Solid Stroke')}
                        onClick={() => { setShapeFilled(false); setShapeDashed(false); applyStyleToActiveAnnotation({ shapeFill: 'outline' }, ['shape']); }}
                      >
                        <SfIcon name="square" pt={12} />
                      </button>
                      <button
                        type="button"
                        className={`sm-btn-26 ${!shapeFilled && shapeDashed ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '虚线描边', 'Dashed Stroke')}
                        data-sm-tip-pos="top"
                        aria-label={t(lang, '虚线描边', 'Dashed Stroke')}
                        onClick={() => { setShapeFilled(false); setShapeDashed(true); applyStyleToActiveAnnotation({ shapeFill: 'dashed' }, ['shape']); }}
                      >
                        <SfIcon name="square.dashed" pt={12} />
                      </button>
                      <button
                        type="button"
                        className={`sm-btn-26 ${shapeFilled ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '实心填充', 'Solid Fill')}
                        data-sm-tip-pos="top"
                        aria-label={t(lang, '实心填充', 'Solid Fill')}
                        onClick={() => { setShapeFilled(true); setShapeDashed(false); applyStyleToActiveAnnotation({ shapeFill: 'solid' }, ['shape']); }}
                      >
                        <SfIcon name="square.fill" pt={12} />
                      </button>
                      <span className="sm-capsule-divider" />
                      {renderOpacitySlider(opacity * 100, (pct) => {
                        setOpacity(pct / 100);
                        applyStyleToActiveAnnotation({ opacity: pct }, ['shape']);
                      })}
                    </>
                  )}

                  {/* Line / Arrow Properties — 1:1 reused 5-style bar from SelectionOverlayWindow */}
                  {tool === 'lineArrow' && (
                    <>
                      {renderDotIndicator(strokeWidth, 18)}
                      <span className="sm-capsule-divider" />
                      <button type="button" className={`sm-btn-26 ${lineKind === 'arrow' ? 'is-active' : ''}`} data-sm-tip={t(lang, '实线箭头', 'Solid Arrow')} data-sm-tip-pos="top" aria-label={t(lang, '实线箭头', 'Solid Arrow')} onClick={() => { setLineKind('arrow'); applyStyleToActiveAnnotation({ lineKind: 'arrow' }, ['lineArrow']); }}>
                        <SfIcon name="arrow.up.right" pt={12} />
                      </button>
                      <button type="button" className={`sm-btn-26 ${lineKind === 'dashedArrow' ? 'is-active' : ''}`} data-sm-tip={t(lang, '虚线箭头', 'Dashed Arrow')} data-sm-tip-pos="top" aria-label={t(lang, '虚线箭头', 'Dashed Arrow')} onClick={() => { setLineKind('dashedArrow'); applyStyleToActiveAnnotation({ lineKind: 'dashedArrow' }, ['lineArrow']); }}>
                        <CustomIcon name="dashed_arrow" size={14} />
                      </button>
                      <button type="button" className={`sm-btn-26 ${lineKind === 'line' ? 'is-active' : ''}`} data-sm-tip={t(lang, '纯实线', 'Solid Line')} data-sm-tip-pos="top" aria-label={t(lang, '纯实线', 'Solid Line')} onClick={() => { setLineKind('line'); applyStyleToActiveAnnotation({ lineKind: 'line' }, ['lineArrow']); }}>
                        <SfIcon name="line.diagonal" pt={12} />
                      </button>
                      <button type="button" className={`sm-btn-26 ${lineKind === 'dashedLine' ? 'is-active' : ''}`} data-sm-tip={t(lang, '纯虚线', 'Dashed Line')} data-sm-tip-pos="top" aria-label={t(lang, '纯虚线', 'Dashed Line')} onClick={() => { setLineKind('dashedLine'); applyStyleToActiveAnnotation({ lineKind: 'dashedLine' }, ['lineArrow']); }}>
                        <CustomIcon name="dashed_line" size={14} />
                      </button>
                      <button type="button" className={`sm-btn-26 ${lineKind === 'biArrow' ? 'is-active' : ''}`} data-sm-tip={t(lang, '双向箭头', 'Double Arrow')} data-sm-tip-pos="top" aria-label={t(lang, '双向箭头', 'Double Arrow')} onClick={() => { setLineKind('biArrow'); applyStyleToActiveAnnotation({ lineKind: 'biArrow' }, ['lineArrow']); }}>
                        <SfIcon name="arrow.up.left.and.arrow.down.right" pt={12} />
                      </button>
                      <span className="sm-capsule-divider" />
                      {renderOpacitySlider(opacity * 100, (pct) => {
                        setOpacity(pct / 100);
                        applyStyleToActiveAnnotation({ opacity: pct }, ['lineArrow']);
                      })}
                    </>
                  )}

                  {/* Pen & Highlighter Properties — 1:1 reused from SelectionOverlayWindow */}
                  {(tool === 'pen' || tool === 'highlighter') && (
                    <>
                      {renderDotIndicator(strokeWidth, 18)}
                      <span className="sm-capsule-divider" />
                      {renderOpacitySlider(tool === 'highlighter' ? Math.min(opacity * 100, 45) : opacity * 100, (pct) => {
                        setOpacity(pct / 100);
                        applyStyleToActiveAnnotation({ opacity: tool === 'highlighter' ? Math.min(pct, 42) : pct }, ['pen', 'highlighter']);
                      })}
                    </>
                  )}

                  {/* Blur / Mosaic Properties — 1:1 reused from SelectionOverlayWindow */}
                  {tool === 'gaussianBlur' && (
                    <>
                      <button
                        type="button"
                        className={`sm-capsule-seg-btn ${blurMode === 'frosted_gaussian' ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '高斯毛玻璃模糊', 'Frosted Gaussian Blur')}
                        data-sm-tip-pos="top"
                        onClick={() => setBlurMode('frosted_gaussian')}
                      >
                        {t(lang, '模糊', 'Blur')}
                      </button>
                      <button
                        type="button"
                        className={`sm-capsule-seg-btn ${blurMode === 'pixel_mosaic' ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '像素马赛克', 'Pixel Mosaic')}
                        data-sm-tip-pos="top"
                        onClick={() => setBlurMode('pixel_mosaic')}
                      >
                        {t(lang, '马赛克', 'Mosaic')}
                      </button>
                      <span className="sm-capsule-divider" />
                      {([
                        { v: 10, zh: '轻度', en: 'Light' },
                        { v: 18, zh: '标准', en: 'Standard' },
                        { v: 28, zh: '强模糊', en: 'Strong' },
                      ] as const).map((lvl) => (
                        <button
                          key={lvl.v}
                          type="button"
                          className={`sm-capsule-seg-btn ${Math.abs(blurRadius - lvl.v) <= 4 ? 'is-active' : ''}`}
                          data-sm-tip={t(lang, `强度 ${lvl.v}px`, `Radius ${lvl.v}px`)}
                          data-sm-tip-pos="top"
                          onClick={() => { setBlurRadius(lvl.v); applyStyleToActiveAnnotation({ blurRadius: lvl.v }, ['gaussianBlur']); }}
                        >
                          {t(lang, lvl.zh, lvl.en)}
                        </button>
                      ))}
                      <span className="sm-capsule-divider" />
                      {renderDotIndicator(blurRadius, 42, true)}
                    </>
                  )}

                  {/* Step Counter Properties */}
                  {tool === 'stepCounter' && (
                    <>
                      {([
                        { v: 18, zh: '小', en: 'S' },
                        { v: 22, zh: '中', en: 'M' },
                        { v: 28, zh: '大', en: 'L' },
                      ] as const).map((sz) => (
                        <button
                          key={sz.v}
                          type="button"
                          className={`sm-capsule-seg-btn ${stepSize === sz.v ? 'is-active' : ''}`}
                          data-sm-tip={t(lang, `序号尺寸 ${sz.zh}`, `Step Size ${sz.en}`)}
                          data-sm-tip-pos="top"
                          onClick={() => { setStepSize(sz.v); applyStyleToActiveAnnotation({ fontSize: sz.v }, ['stepCounter']); }}
                        >
                          {t(lang, sz.zh, sz.en)}
                        </button>
                      ))}
                      <span className="sm-capsule-divider" />
                      <button
                        type="button"
                        className="sm-capsule-seg-btn"
                        data-sm-tip={t(lang, '清除已有序号并重置为 1', 'Reset Step Number')}
                        data-sm-tip-pos="top"
                        onClick={() => {
                          pushHistory(annotations.filter((a) => a.tool !== 'stepCounter'));
                          emitToast(t(lang, '序号已重置为 1', 'Step counter reset to 1'));
                        }}
                      >
                        {t(lang, '重置 #1', 'Reset #1')}
                      </button>
                    </>
                  )}

                  {/* Text Properties */}
                  {tool === 'text' && (
                    <>
                      <ThemedSelect
                        value={textFont}
                        onChange={(v) => { setTextFont(v); applyStyleToActiveAnnotation({ fontFamily: v }, ['text']); }}
                        options={ANNOTATION_TEXT_FONTS_10.map((f) => ({ value: f, label: f }))}
                        ariaLabel={t(lang, '字体', 'Font Family')}
                        triggerStyle={{ height: 26, minWidth: 82, fontSize: 11 }}
                      />
                      <span className="sm-capsule-divider" />
                      <button
                        type="button"
                        className="sm-btn-26"
                        data-sm-tip={t(lang, '减小字号', 'Decrease Size')}
                        data-sm-tip-pos="top"
                        aria-label={t(lang, '减小字号', 'Decrease Size')}
                        onClick={() => { const n = Math.max(12, textFontSize - 2); setTextFontSize(n); applyStyleToActiveAnnotation({ fontSize: n }, ['text']); }}
                      >
                        <SfIcon name="minus" pt={10} />
                      </button>
                      <span className="tabular" style={{ minWidth: 28, height: 26, display: 'inline-flex', alignItems: 'center', justifyContent: 'center', fontFamily: 'var(--font-mono)', fontSize: 11, fontWeight: 600 }}>
                        {textFontSize}
                      </span>
                      <button
                        type="button"
                        className="sm-btn-26"
                        data-sm-tip={t(lang, '增大字号', 'Increase Size')}
                        data-sm-tip-pos="top"
                        aria-label={t(lang, '增大字号', 'Increase Size')}
                        onClick={() => { const n = Math.min(64, textFontSize + 2); setTextFontSize(n); applyStyleToActiveAnnotation({ fontSize: n }, ['text']); }}
                      >
                        <SfIcon name="plus" pt={10} />
                      </button>
                      <span className="sm-capsule-divider" />
                      <button
                        type="button"
                        className={`sm-btn-26 ${textBold ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '加粗', 'Bold')}
                        data-sm-tip-pos="top"
                        aria-label="Bold"
                        onClick={() => { const n = !textBold; setTextBold(n); applyStyleToActiveAnnotation({ bold: n }, ['text']); }}
                        style={{ fontWeight: 700, fontSize: 11.5 }}
                      >
                        B
                      </button>
                      <button
                        type="button"
                        className={`sm-btn-26 ${textItalic ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '斜体', 'Italic')}
                        data-sm-tip-pos="top"
                        aria-label="Italic"
                        onClick={() => { const n = !textItalic; setTextItalic(n); applyStyleToActiveAnnotation({ italic: n }, ['text']); }}
                        style={{ fontStyle: 'italic', fontFamily: 'Georgia, serif', fontSize: 12 }}
                      >
                        I
                      </button>
                      <button
                        type="button"
                        className={`sm-btn-26 ${textUnderline ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '下划线', 'Underline')}
                        data-sm-tip-pos="top"
                        aria-label="Underline"
                        onClick={() => { const n = !textUnderline; setTextUnderline(n); applyStyleToActiveAnnotation({ underline: n }, ['text']); }}
                        style={{ textDecoration: 'underline', fontSize: 11.5 }}
                      >
                        U
                      </button>
                      <span className="sm-capsule-divider" />
                      {renderOpacitySlider(opacity * 100, (pct) => {
                        setOpacity(pct / 100);
                        applyStyleToActiveAnnotation({ opacity: pct }, ['text']);
                      })}
                    </>
                  )}

                  {/* Eraser Properties — 1:1 reused from SelectionOverlayWindow */}
                  {tool === 'eraser' && (
                    <>
                      <button
                        type="button"
                        className={`sm-capsule-seg-btn ${eraserMode === 'partial' ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '局部擦除', 'Partial Erase')}
                        data-sm-tip-pos="top"
                        onClick={() => setEraserMode('partial')}
                      >
                        {t(lang, '局部擦除', 'Partial')}
                      </button>
                      <button
                        type="button"
                        className={`sm-capsule-seg-btn ${eraserMode === 'whole' ? 'is-active' : ''}`}
                        data-sm-tip={t(lang, '整条擦除', 'Whole Object Erase')}
                        data-sm-tip-pos="top"
                        onClick={() => setEraserMode('whole')}
                      >
                        {t(lang, '整条擦除', 'Whole')}
                      </button>
                      <span className="sm-capsule-divider" />
                      {renderDotIndicator(eraserSize, 48, true)}
                    </>
                  )}

                  {/* Shared 5 Quick Swatches + Upward Custom Color Popover (for color-supporting tools) */}
                  {tool !== 'gaussianBlur' && tool !== 'eraser' && (
                    <>
                      <span className="sm-capsule-divider" />
                      <div style={{ display: 'inline-flex', alignItems: 'center', gap: 4 }}>
                        {SWATCHES_5.map((c) => (
                          <button
                            key={c}
                            type="button"
                            aria-label={`Edit color ${c}`}
                            data-sm-tip={c}
                            data-sm-tip-pos="top"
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
                              border: color === c ? '2px solid var(--sm-accent)' : '1px solid rgba(255,255,255,0.45)',
                              padding: 0,
                              cursor: 'pointer',
                              flexShrink: 0,
                            }}
                          />
                        ))}
                        <span style={{ position: 'relative', display: 'inline-flex' }}>
                          <button
                            type="button"
                            aria-label={t(lang, '更多颜色', 'More Colors')}
                            data-sm-tip={t(lang, '更多颜色与 HEX 取色', 'More Colors & HEX')}
                            data-sm-tip-pos="top"
                            onClick={() => setColorPopoverOpen((o) => !o)}
                            style={{
                              width: 16,
                              height: 16,
                              borderRadius: '50%',
                              background: 'conic-gradient(red, orange, yellow, green, blue, purple, red)',
                              border: '1px solid rgba(255,255,255,0.55)',
                              display: 'inline-flex',
                              alignItems: 'center',
                              justifyContent: 'center',
                              padding: 0,
                              cursor: 'pointer',
                              flexShrink: 0,
                            }}
                          >
                            <span style={{ width: 6, height: 6, borderRadius: '50%', background: '#fff' }} />
                          </button>
                          <CompactPopover
                            open={colorPopoverOpen}
                            onClose={() => setColorPopoverOpen(false)}
                            placement="top"
                            align="right"
                            width={196}
                          >
                            <div style={{ display: 'grid', gridTemplateColumns: 'repeat(6, 1fr)', gap: 6, marginBottom: 8 }}>
                              {CURATED_PALETTE_18.map((hex) => (
                                <button
                                  key={hex}
                                  type="button"
                                  aria-label={`Palette ${hex}`}
                                  onClick={() => {
                                    setColor(hex);
                                    setCustomHex(hex);
                                    applyStyleToActiveAnnotation({ color: hex });
                                    setColorPopoverOpen(false);
                                  }}
                                  style={{
                                    width: 22,
                                    height: 22,
                                    borderRadius: '50%',
                                    background: hex,
                                    border: color === hex ? '2px solid var(--sm-accent)' : '1px solid var(--sm-border-strong)',
                                    cursor: 'pointer',
                                  }}
                                />
                              ))}
                            </div>
                            <div style={{ display: 'flex', gap: 5, alignItems: 'center' }}>
                              <input
                                value={customHex}
                                autoComplete="off"
                                spellCheck={false}
                                onChange={(e) => setCustomHex(e.target.value)}
                                onKeyDown={(e) => {
                                  if (e.key === 'Enter' && /^#[0-9a-fA-F]{6}$/.test(customHex.trim())) {
                                    setColor(customHex.trim());
                                    applyStyleToActiveAnnotation({ color: customHex.trim() });
                                    setColorPopoverOpen(false);
                                  }
                                }}
                                style={{
                                  flex: 1,
                                  height: 24,
                                  padding: '0 6px',
                                  borderRadius: 6,
                                  border: '1px solid var(--sm-border-strong)',
                                  background: 'var(--sm-control-fill)',
                                  color: 'var(--sm-text-primary)',
                                  fontFamily: 'var(--font-mono)',
                                  fontSize: 11,
                                }}
                              />
                              <button
                                type="button"
                                className="sm-primary-btn"
                                style={{ height: 24, padding: '0 8px', fontSize: 11 }}
                                onClick={() => {
                                  if (/^#[0-9a-fA-F]{6}$/.test(customHex.trim())) {
                                    setColor(customHex.trim());
                                    applyStyleToActiveAnnotation({ color: customHex.trim() });
                                    setColorPopoverOpen(false);
                                  }
                                }}
                              >
                                OK
                              </button>
                            </div>
                          </CompactPopover>
                        </span>
                      </div>
                    </>
                  )}
                </div>
              )}

              {/* RIGHT: Unified 36px Transform & Zoom Capsule (exact same container & 26×26px controls) */}
              <div
                data-testid="edit-floating-transform-bar"
                className="sm-edit-floating-capsule"
              >
                <button
                  type="button"
                  className={`sm-btn-26 ${cropMode ? 'is-active' : ''}`}
                  data-sm-tip={t(lang, '裁剪', 'Crop')}
                  data-sm-tip-pos="top"
                  aria-label="Crop"
                  onClick={() => {
                    setCropMode((v) => {
                      const next = !v;
                      if (next) {
                        setTool(null);
                        setEditingTextId(null);
                        setSelectedAnnId(null);
                      }
                      return next;
                    });
                  }}
                >
                  <SfIcon name="crop" pt={12} />
                </button>
                <button type="button" className="sm-btn-26" data-sm-tip={t(lang, '向左旋转 90°', 'Rotate Left')} data-sm-tip-pos="top" aria-label="Rotate Left" onClick={() => setRotation((r) => (r - 90 + 360) % 360)}>
                  <SfIcon name="rotate.left" pt={12} />
                </button>
                <button type="button" className="sm-btn-26" data-sm-tip={t(lang, '向右旋转 90°', 'Rotate Right')} data-sm-tip-pos="top" aria-label="Rotate Right" onClick={() => setRotation((r) => (r + 90) % 360)}>
                  <SfIcon name="rotate.right" pt={12} />
                </button>
                <button type="button" className={`sm-btn-26 ${flipH ? 'is-active' : ''}`} data-sm-tip={t(lang, '水平翻转', 'Flip Horizontal')} data-sm-tip-pos="top" aria-label="Flip Horizontal" onClick={() => setFlipH((f) => !f)}>
                  <SfIcon name="arrow.left.and.right.righttriangle.left.righttriangle.right" pt={12} />
                </button>
                <button type="button" className={`sm-btn-26 ${flipV ? 'is-active' : ''}`} data-sm-tip={t(lang, '垂直翻转', 'Flip Vertical')} data-sm-tip-pos="top" aria-label="Flip Vertical" onClick={() => setFlipV((f) => !f)}>
                  <span style={{ display: 'inline-flex', transform: 'rotate(90deg)' }}>
                    <SfIcon name="arrow.left.and.right.righttriangle.left.righttriangle.right" pt={12} />
                  </span>
                </button>
                <span className="sm-capsule-divider" />
                <button type="button" className="sm-btn-26" data-sm-tip={t(lang, '缩小', 'Zoom Out')} data-sm-tip-pos="top" aria-label="Zoom Out" onClick={() => zoomAroundPoint(numericZoom / 1.12)}>
                  <SfIcon name="minus.magnifyingglass" pt={12} />
                </button>
                <button
                  type="button"
                  data-sm-tip={t(lang, '切换适配 / 1:1（Ctrl+滚轮随时缩放）', 'Toggle Fit / 1:1 (Ctrl+Scroll to zoom anytime)')}
                  data-sm-tip-pos="top"
                  aria-label={t(lang, '切换适配 / 1:1', 'Toggle Fit / 1:1')}
                  onClick={() => {
                    if (zoom === 'fit') {
                      setZoom(1.0);
                      setPanOffset({ x: 0, y: 0 });
                    } else {
                      setZoom('fit');
                      setPanOffset({ x: 0, y: 0 });
                    }
                  }}
                  className="tabular"
                  style={{ minWidth: 44, height: 26, borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', textAlign: 'center', fontFamily: 'var(--font-mono)', fontSize: 11, fontWeight: 500, cursor: 'pointer' }}
                >
                  {zoom === 'fit' ? t(lang, '适配', 'Fit') : `${Math.round(zoom * 100)}%`}
                </button>
                <button type="button" className="sm-btn-26" data-sm-tip={t(lang, '放大', 'Zoom In')} data-sm-tip-pos="top" aria-label="Zoom In" onClick={() => zoomAroundPoint(numericZoom * 1.12)}>
                  <SfIcon name="plus.magnifyingglass" pt={12} />
                </button>
              </div>
            </div>
          </div>

          {cropMode && (
            <div style={{ padding: '8px 14px', borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-chrome-tint)', display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
              <span style={{ fontSize: 12, color: 'var(--sm-text-secondary)' }}>
                {t(lang, '拖动四角与裁剪框调整范围', 'Drag corners or box to adjust crop frame')}
              </span>
              <div style={{ display: 'flex', gap: 8 }}>
                <button type="button" className="sm-secondary-btn" onClick={() => setCropMode(false)}>{t(lang, '取消裁剪', 'Cancel Crop')}</button>
                <button type="button" className="sm-primary-btn" onClick={() => void applyRealCrop()}>{t(lang, '应用裁剪', 'Apply Crop')}</button>
              </div>
            </div>
          )}

          {/* Bottom Chrome Bar: ALWAYS Single-Row 18-Button AnnotationToolbarView (`showInlinePropertyBar = false`) */}
          <div
            data-testid="edit-bottom-toolbar"
            onMouseDown={(e) => {
              // Clicking the blank area outside the floating toolbar buttons deselects the active annotation tool
              if (!(e.target as HTMLElement).closest('.sm-floating-bar, button, input, textarea')) {
                setTool(null);
                setSelectedAnnId(null);
                setEditingTextId(null);
                setColorPopoverOpen(false);
              }
            }}
            style={{ padding: '10px 14px', borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-chrome-tint)', display: 'flex', justifyContent: 'center', flexShrink: 0 }}
          >
            <div className="sm-floating-bar">
              {tools.map((item) => (
                <button
                  key={item.id}
                  type="button"
                  aria-label={t(lang, item.zh, item.en)}
                  className={`sm-tile-28 ${tool === item.id ? 'is-active' : ''}`}
                  onClick={() => {
                    setCropMode(false);
                    setEditingTextId(null);
                    setSelectedAnnId(null);
                    setColorPopoverOpen(false);
                    setTool((cur) => (cur === item.id ? null : item.id));
                  }}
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
              <button type="button" className={`sm-tile-28 ${annotations.length === 0 ? 'is-disabled' : ''}`} onClick={() => { pushHistory([]); setSelectedAnnId(null); setEditingTextId(null); }} disabled={annotations.length === 0}>
                <SfIcon name="trash" pt={12.5} />
              </button>
              <span className="sm-vdiv-18" />
              <button type="button" className="sm-tile-28" onClick={() => void handlePinOutput()} data-sm-tip="Pin" aria-label="Pin">
                <SfIcon name="pin" pt={12.5} />
              </button>
              <button type="button" className="sm-tile-28" onClick={() => void handleSendOcrAi(false)} data-sm-tip="OCR" aria-label="OCR">
                <SfIcon name="text.viewfinder" pt={12.5} />
              </button>
              <button type="button" className="sm-tile-28" onClick={() => void handleSendOcrAi(true)} data-sm-tip="Ask AI" aria-label="Ask AI">
                <SfIcon name="sparkles" pt={12.5} />
              </button>
              <span className="sm-vdiv-18" />
              <button
                type="button"
                className="sm-tile-28"
                onClick={() => {
                  setAnnotations([]);
                  setRotation(0);
                  setFlipH(false);
                  setFlipV(false);
                  setCropMode(false);
                  setTool(null);
                  if (isTauriRuntime()) {
                    getCurrentWindow().hide().catch(() => {});
                  }
                }}
                data-sm-tip={t(lang, '取消并关闭', 'Cancel & Close')}
                aria-label="Cancel"
              >
                <SfIcon name="xmark" pt={12.5} />
              </button>
              <span style={{ position: 'relative', display: 'inline-flex' }}>
                <button type="button" className="sm-tile-28" onClick={() => setExportOpen((o) => !o)} data-sm-tip={t(lang, '保存', 'Save')} aria-label={t(lang, '保存', 'Save')}>
                  <CustomIcon name="save_tray" size={14.5} />
                </button>
                <UnifiedExportPopover
                  open={exportOpen}
                  lang={lang}
                  defaultDir={defaultDir}
                  placement="top"
                  initialMode={exportSaveMode === 'ask_every_time' ? 'save_as' : 'quick'}
                  onClose={() => setExportOpen(false)}
                  onExport={(fmt, mode) => void handleExportOutput(fmt, mode)}
                />
              </span>
              <button type="button" className="sm-tile-28" onClick={() => void handleCopyOutput()} data-sm-tip="Copy" aria-label="Copy">
                <CustomIcon name="copy_squares" size={14.5} />
              </button>
              <button type="button" className="sm-tile-30-cta" onClick={() => void handleCompleteEdit()} data-sm-tip="Complete" aria-label="Complete">
                <SfIcon name="checkmark" pt={12.5} />
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Stage 3: 920×620 Split Studio (Smart Seam / Equal / Exact / Grid + Draggable Cut Lines + Real PDF/PNG Export) */}
      {stage === 'studio_split' && (() => {
        const tileRows = yCuts.length + 1;
        const tileCols = xCuts.length + 1;
        const effectiveTiles = tileRows * tileCols;
        return (
          <div style={{ flex: 1, minHeight: 0, minWidth: 0, display: 'flex', flexDirection: 'column', overflow: 'hidden' }}>
            <div style={{ flex: 1, minHeight: 0, minWidth: 0, display: 'flex', overflow: 'hidden' }}>
              <div style={{ flex: 1, minWidth: 0, minHeight: 0, overflow: 'hidden', display: 'flex', flexDirection: 'column', position: 'relative', background: 'var(--sm-bg-pane-alt)' }}>
                {/* Tick-Marked 28px Top Pixel Ruler */}
                <div className="tabular" style={{ height: 28, flexShrink: 0, paddingLeft: 28, borderBottom: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'flex-end', justifyContent: 'space-around', fontFamily: 'var(--font-mono)', fontSize: 9, color: 'var(--sm-text-tertiary)' }}>
                  {[0, 0.25, 0.5, 0.75, 1].map((f) => (
                    <span key={f} style={{ display: 'inline-flex', flexDirection: 'column', alignItems: 'center', gap: 2 }}>
                      <span>{Math.round(totalW * f)}</span>
                      <i style={{ width: 1, height: 6, background: 'var(--sm-border-strong)' }} />
                    </span>
                  ))}
                </div>
                <div style={{ flex: 1, display: 'flex', minHeight: 0, minWidth: 0, overflow: 'hidden', position: 'relative' }}>
                  {/* Tick-Marked 28px Left Pixel Ruler */}
                  <div className="tabular" style={{ width: 28, flexShrink: 0, borderRight: '1px solid var(--sm-border-subtle)', display: 'flex', flexDirection: 'column', alignItems: 'flex-end', justifyContent: 'space-around', fontFamily: 'var(--font-mono)', fontSize: 8.5, color: 'var(--sm-text-tertiary)' }}>
                    {[0, 1 / 3, 2 / 3, 1].map((f, i) => (
                      <span key={i} style={{ display: 'inline-flex', alignItems: 'center', gap: 2 }}>
                        <span>{Math.round(totalH * f)}</span>
                        <i style={{ width: 5, height: 1, background: 'var(--sm-border-strong)' }} />
                      </span>
                    ))}
                  </div>
                  <div
                    ref={splitScrollRef}
                    onWheel={(e) => {
                      const action = ScrollWheelRouter.route({
                        isOverPassthroughRegion: isEventOverWheelPassthrough(e.target),
                        ctrlPressed: e.ctrlKey,
                        hasActiveAnnotationTool: false,
                        hasSelectedAnnotation: false,
                        supportsCanvasZoom: true,
                      });
                      if (action !== 'zoomCanvas') return;
                      e.preventDefault();
                      const precise = isPreciseWheelEvent(e.deltaY, e.deltaMode);
                      const cur = splitZoom === 'fit' ? splitFitScale : splitZoom;
                      const next = computeCanvasZoomScale(cur, e.deltaY, precise, Math.min(0.05, splitFitScale));
                      splitZoomAroundPoint(next, e.clientX, e.clientY);
                    }}
                    onMouseDown={(e) => {
                      if (e.button !== 0 || draggingCut) return;
                      if ((e.target as HTMLElement).closest('button, input, textarea, [data-sm-wheel-passthrough]')) return;
                      e.preventDefault();
                      setSplitPanDrag({
                        ox: e.clientX,
                        oy: e.clientY,
                        px: splitPanOffset.x,
                        py: splitPanOffset.y,
                        moved: false,
                      });
                    }}
                    onMouseUp={(e) => {
                      if (splitPanDrag) {
                        const wasClick = !splitPanDrag.moved;
                        setSplitPanDrag(null);
                        if (wasClick && !e.ctrlKey && !draggingCut && splitBoxRef.current?.contains(e.target as Node)) {
                          const readableScale = Math.max(
                            splitFitScale * 2.5,
                            Math.min(1.0, (splitViewportSize.w - 48) / Math.max(1, totalW)),
                          );
                          const nextScale = splitZoom === 'fit' ? readableScale : Math.min(4.0, splitZoom * 1.45);
                          splitZoomAroundPoint(nextScale, e.clientX, e.clientY);
                        }
                      }
                    }}
                    onDoubleClick={(e) => {
                      if (draggingCut) return;
                      if ((e.target as HTMLElement).closest('button, input, textarea')) return;
                      if (splitZoom === 'fit') {
                        const readableScale = Math.max(
                          splitFitScale * 2.5,
                          Math.min(1.0, (splitViewportSize.w - 48) / Math.max(1, totalW)),
                        );
                        splitZoomAroundPoint(readableScale, e.clientX, e.clientY);
                      } else {
                        setSplitZoom('fit');
                        setSplitPanOffset({ x: 0, y: 0 });
                      }
                    }}
                    style={{
                      flex: 1,
                      minWidth: 0,
                      minHeight: 0,
                      display: 'flex',
                      flexDirection: 'column',
                      alignItems: 'center',
                      justifyContent: 'center',
                      padding: 0,
                      overflow: 'hidden',
                      userSelect: 'none',
                      cursor: splitPanDrag?.moved ? 'grabbing' : splitZoom === 'fit' ? 'zoom-in' : 'grab',
                    }}
                  >
                    <div
                      ref={splitBoxRef}
                      data-testid={splitDir === 'grid' ? 'split-grid-preview' : 'split-preview'}
                      style={{
                        position: 'relative',
                        width: splitDisplayW,
                        height: splitDisplayH,
                        flexShrink: 0,
                        transform: `translate(${splitPanOffset.x}px, ${splitPanOffset.y}px)`,
                        borderRadius: 6,
                        background: 'var(--sm-card-surface)',
                        border: '1px solid var(--sm-border-card)',
                        overflow: 'hidden',
                      }}
                    >
                      {imgUrl && (
                        <img
                          src={imgUrl}
                          alt="split-base"
                          draggable={false}
                          style={{
                            width: '100%',
                            height: '100%',
                            objectFit: 'contain',
                            display: 'block',
                            opacity: 0.92,
                            transform: `rotate(${rotation}deg) scaleX(${flipH ? -1 : 1}) scaleY(${flipV ? -1 : 1})`,
                          }}
                        />
                      )}
                      {/* Tile index badges */}
                      {(() => {
                        const ys = [0, ...yCuts, totalH];
                        const xs = [0, ...xCuts, totalW];
                        const badges: React.ReactNode[] = [];
                        let num = 1;
                        for (let r = 0; r < ys.length - 1; r++) {
                          for (let c = 0; c < xs.length - 1; c++) {
                            badges.push(
                              <span
                                key={`b-${r}-${c}`}
                                className="tabular"
                                style={{
                                  position: 'absolute',
                                  left: `${(xs[c] / Math.max(1, totalW)) * 100}%`,
                                  top: `${(ys[r] / Math.max(1, totalH)) * 100}%`,
                                  margin: 6,
                                  width: 22,
                                  height: 22,
                                  borderRadius: 5,
                                  background: 'rgba(0,0,0,0.62)',
                                  color: '#fff',
                                  fontFamily: 'var(--font-mono)',
                                  fontSize: 11.5,
                                  fontWeight: 600,
                                  display: 'inline-flex',
                                  alignItems: 'center',
                                  justifyContent: 'center',
                                  pointerEvents: 'none',
                                }}
                              >
                                {num++}
                              </span>,
                            );
                          }
                        }
                        return badges;
                      })()}

                      {/* Draggable Horizontal (Y) Cut Lines */}
                      {yCuts.map((yPx, i) => (
                        <div
                          key={`ycut-${i}`}
                          onMouseDown={(e) => {
                            e.stopPropagation();
                            setSplitUndoStack((u) => [...u.slice(-29), { yCuts, xCuts }]);
                            setSplitRedoStack([]);
                            setDraggingCut({ axis: 'y', index: i });
                          }}
                          style={{
                            position: 'absolute',
                            left: 0,
                            right: 0,
                            top: `${(yPx / Math.max(1, totalH)) * 100}%`,
                            height: 10,
                            marginTop: -5,
                            cursor: 'ns-resize',
                            display: 'flex',
                            alignItems: 'center',
                            zIndex: 10,
                          }}
                        >
                          <div style={{ width: '100%', borderTop: '1.5px dashed var(--sm-accent)' }} />
                        </div>
                      ))}

                      {/* Draggable Vertical (X) Cut Lines */}
                      {xCuts.map((xPx, i) => (
                        <div
                          key={`xcut-${i}`}
                          onMouseDown={(e) => {
                            e.stopPropagation();
                            setSplitUndoStack((u) => [...u.slice(-29), { yCuts, xCuts }]);
                            setSplitRedoStack([]);
                            setDraggingCut({ axis: 'x', index: i });
                          }}
                          style={{
                            position: 'absolute',
                            top: 0,
                            bottom: 0,
                            left: `${(xPx / Math.max(1, totalW)) * 100}%`,
                            width: 10,
                            marginLeft: -5,
                            cursor: 'ew-resize',
                            display: 'flex',
                            justifyContent: 'center',
                            zIndex: 10,
                          }}
                        >
                          <div style={{ height: '100%', borderLeft: '1.5px dashed var(--sm-accent)' }} />
                        </div>
                      ))}
                    </div>
                    <div className="tabular" style={{ fontSize: 10.5, fontFamily: 'var(--font-mono)', color: 'var(--sm-text-secondary)', marginTop: 8 }}>
                      {splitDir === 'grid'
                        ? t(lang, `网格切割：${gridRows} 行 × ${gridCols} 列`, `Grid Split: ${gridRows} × ${gridCols}`)
                        : splitDir === 'horizontal'
                          ? t(lang, `切割线 x = [${splitCuts.join(', ')}]`, `Cut lines x = [${splitCuts.join(', ')}]`)
                          : t(lang, `切割线 y = [${splitCuts.join(', ')}]`, `Cut lines y = [${splitCuts.join(', ')}]`)}
                    </div>
                  </div>
                  {/* Unified 3-Group Floating Bottom Split Capsule (100% identical 36px/10px visual spec to Edit tab) */}
                  <div
                    data-testid="split-floating-bar"
                    data-sm-wheel-passthrough="true"
                    className="sm-edit-floating-capsule"
                    style={{ position: 'absolute', bottom: 12, left: '50%', transform: 'translateX(-50%)', zIndex: 20 }}
                  >
                    {/* Group 1: Image Transform (Crop switches to Edit+Crop; Rotate/Flip apply immediately & recalculate split) */}
                    <button
                      type="button"
                      className="sm-btn-26"
                      data-sm-tip={t(lang, '裁剪', 'Crop')}
                      data-sm-tip-pos="top"
                      aria-label={t(lang, '裁剪', 'Crop')}
                      onClick={() => {
                        setTool(null);
                        setCropMode(true);
                        setStage('studio_edit');
                      }}
                    >
                      <SfIcon name="crop" pt={12} />
                    </button>
                    <button
                      type="button"
                      className="sm-btn-26"
                      data-sm-tip={t(lang, '向左旋转 90°', 'Rotate Left')}
                      data-sm-tip-pos="top"
                      aria-label={t(lang, '向左旋转 90°', 'Rotate Left')}
                      onClick={() => {
                        setRotation((r) => (r - 90 + 360) % 360);
                        setSplitUndoStack([]);
                        setSplitRedoStack([]);
                        setSplitPieces((p) => p);
                      }}
                    >
                      <SfIcon name="rotate.left" pt={12} />
                    </button>
                    <button
                      type="button"
                      className="sm-btn-26"
                      data-sm-tip={t(lang, '向右旋转 90°', 'Rotate Right')}
                      data-sm-tip-pos="top"
                      aria-label={t(lang, '向右旋转 90°', 'Rotate Right')}
                      onClick={() => {
                        setRotation((r) => (r + 90) % 360);
                        setSplitUndoStack([]);
                        setSplitRedoStack([]);
                        setSplitPieces((p) => p);
                      }}
                    >
                      <SfIcon name="rotate.right" pt={12} />
                    </button>
                    <button
                      type="button"
                      className={`sm-btn-26 ${flipH ? 'is-active' : ''}`}
                      data-sm-tip={t(lang, '水平翻转', 'Flip Horizontal')}
                      data-sm-tip-pos="top"
                      aria-label={t(lang, '水平翻转', 'Flip Horizontal')}
                      onClick={() => {
                        setFlipH((f) => !f);
                        setSplitUndoStack([]);
                        setSplitRedoStack([]);
                      }}
                    >
                      <SfIcon name="arrow.left.and.right.righttriangle.left.righttriangle.right" pt={12} />
                    </button>

                    <span className="sm-capsule-divider" />

                    {/* Group 2: Split Line Controls (Undo / Redo / Reset Split Lines) */}
                    <button
                      type="button"
                      className="sm-btn-26"
                      disabled={splitUndoStack.length === 0}
                      style={{ opacity: splitUndoStack.length === 0 ? 0.45 : 1 }}
                      data-sm-tip={t(lang, '撤销分割调整', 'Undo Split')}
                      data-sm-tip-pos="top"
                      aria-label="Undo Split"
                      onClick={handleSplitUndo}
                    >
                      <SfIcon name="arrow.uturn.backward" pt={12} />
                    </button>
                    <button
                      type="button"
                      className="sm-btn-26"
                      disabled={splitRedoStack.length === 0}
                      style={{ opacity: splitRedoStack.length === 0 ? 0.45 : 1 }}
                      data-sm-tip={t(lang, '重做分割调整', 'Redo Split')}
                      data-sm-tip-pos="top"
                      aria-label="Redo Split"
                      onClick={handleSplitRedo}
                    >
                      <SfIcon name="arrow.uturn.forward" pt={12} />
                    </button>
                    <button
                      type="button"
                      className="sm-btn-26"
                      data-sm-tip={t(lang, '重置分割线', 'Reset Split Lines')}
                      data-sm-tip-pos="top"
                      aria-label="Reset Split"
                      onClick={() => {
                        setSplitUndoStack((u) => [...u.slice(-29), { yCuts, xCuts }]);
                        setSplitPieces(3);
                        setGridRows(2);
                        setGridCols(2);
                        setOverlapPx(0);
                      }}
                    >
                      <SfIcon name="arrow.counterclockwise" pt={12} />
                    </button>

                    <span className="sm-capsule-divider" />

                    {/* Group 3: Zoom Controls (×0.8 min 25% | Fit / xx% | ×1.25 max 400%) */}
                    <button
                      type="button"
                      className="sm-btn-26"
                      data-sm-tip={t(lang, '缩小', 'Zoom Out')}
                      data-sm-tip-pos="top"
                      aria-label={t(lang, '缩小', 'Zoom Out')}
                      onClick={() => {
                        const cur = splitZoom === 'fit' ? splitFitScale : splitZoom;
                        splitZoomAroundPoint(Math.max(Math.min(0.05, splitFitScale), Number((cur * 0.8).toFixed(4))));
                      }}
                    >
                      <SfIcon name="minus.magnifyingglass" pt={12} />
                    </button>
                    <button
                      type="button"
                      data-sm-tip={t(lang, '重置为适配（Ctrl+滚轮随时缩放）', 'Reset to Fit (Ctrl+Scroll to zoom anytime)')}
                      data-sm-tip-pos="top"
                      aria-label={t(lang, '重置为适配', 'Reset to Fit')}
                      onClick={() => {
                        setSplitZoom('fit');
                        setSplitPanOffset({ x: 0, y: 0 });
                      }}
                      className="tabular"
                      style={{
                        minWidth: 44,
                        height: 26,
                        borderRadius: 6,
                        border: 0,
                        background: 'var(--sm-control-fill)',
                        color: 'var(--sm-text-primary)',
                        textAlign: 'center',
                        fontFamily: 'var(--font-mono)',
                        fontSize: 11,
                        fontWeight: 500,
                        cursor: 'pointer',
                      }}
                    >
                      {splitZoom === 'fit' || Math.round(splitZoom * 100) === 100
                        ? t(lang, '适配', 'Fit')
                        : `${Math.round(splitZoom * 100)}%`}
                    </button>
                    <button
                      type="button"
                      className="sm-btn-26"
                      data-sm-tip={t(lang, '放大', 'Zoom In')}
                      data-sm-tip-pos="top"
                      aria-label={t(lang, '放大', 'Zoom In')}
                      onClick={() => {
                        const cur = splitZoom === 'fit' ? splitFitScale : splitZoom;
                        splitZoomAroundPoint(Math.min(4.0, Number((cur * 1.25).toFixed(4))));
                      }}
                    >
                      <SfIcon name="plus.magnifyingglass" pt={12} />
                    </button>
                  </div>
                </div>
              </div>

              {/* 280px Split Inspector */}
              <div data-sm-wheel-passthrough="true" style={{ width: 'clamp(240px, 26%, 300px)', borderLeft: '1px solid var(--sm-border-subtle)', padding: 18, display: 'flex', flexDirection: 'column', gap: 14, flexShrink: 0, overflowY: 'auto' }}>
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
                      <ThemedNumberInput min={1} max={16} ariaLabel="grid-rows" value={gridRows} onChange={setGridRows} />
                    </div>
                    <div>
                      <div style={{ fontSize: 12, fontWeight: 600, marginBottom: 6 }}>{t(lang, '列数', 'Columns')}</div>
                      <ThemedNumberInput min={1} max={16} ariaLabel="grid-cols" value={gridCols} onChange={setGridCols} />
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
                          <button
                            type="button"
                            className={`sm-seg-clean-btn ${exactUnit === 'px' ? 'is-active' : ''}`}
                            style={{ flex: 1, height: 26, borderRadius: 6 }}
                            onClick={() => {
                              setExactUnit('px');
                              setExactStep((v) => (v <= 100 ? 1080 : v));
                            }}
                          >
                            {t(lang, '像素 (px)', 'Pixels (px)')}
                          </button>
                          <button
                            type="button"
                            className={`sm-seg-clean-btn ${exactUnit === 'percent' ? 'is-active' : ''}`}
                            style={{ flex: 1, height: 26, borderRadius: 6 }}
                            onClick={() => {
                              setExactUnit('percent');
                              setExactStep((v) => (v > 100 ? 33 : v));
                            }}
                          >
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
                    {splitMode !== 'exact' && (
                      <div>
                        <div style={{ fontSize: 12.2, fontWeight: 600, marginBottom: 6 }}>{t(lang, '分割张数', 'Split Count')}</div>
                        <ThemedNumberInput min={1} max={32} height={32} ariaLabel="split-pieces" value={splitPieces} onChange={setSplitPieces} />
                      </div>
                    )}
                  </>
                )}

                <div>
                  <div style={{ fontSize: 12.2, fontWeight: 600, marginBottom: 6 }}>{t(lang, '重叠边距（像素）', 'Overlap (px)')}</div>
                  <ThemedNumberInput min={0} max={500} step={10} height={32} ariaLabel="overlap-px" value={overlapPx} onChange={setOverlapPx} />
                </div>
                <div style={{ marginTop: 'auto', fontSize: 11, color: 'var(--sm-text-secondary)', lineHeight: 1.45 }}>
                  {t(lang, '提示：可直接拖动左侧画布中的虚线微调每处分割位置。', 'Tip: Drag dashed cut lines on the canvas to fine-tune splits.')}
                </div>
              </div>
            </div>

            {/* 50px Pure Text-Only Footer Bar — Real Multi-Page PDF & Batch PNG Slice Export */}
            <div style={{ height: 50, padding: '0 16px', borderTop: '1px solid var(--sm-border-subtle)', background: 'var(--sm-chrome-tint)', display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
              <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 12, color: 'var(--sm-text-secondary)' }}>
                {totalW} × {totalH} {t(lang, `像素 · 共 ${effectiveTiles} 张图像`, `px · ${effectiveTiles} tiles`)}
              </span>
              <div style={{ display: 'flex', gap: 10 }}>
                <button type="button" className="sm-secondary-btn" style={{ height: 30, fontSize: 12.2 }} onClick={() => setStage('studio_edit')}>
                  {t(lang, '取消', 'Cancel')}
                </button>
                <button
                  type="button"
                  className="sm-secondary-btn"
                  disabled={busyAction !== null}
                  style={{ height: 30, fontSize: 12.2 }}
                  onClick={async () => {
                    if (busyAction) return;
                    setBusyAction('pdf');
                    try {
                      const out = await compositeEditedImage();
                      if (!out) {
                        emitToast(t(lang, '请先捕获或加载图像后再导出 PDF', 'Capture or load an image first'));
                        return;
                      }
                      const saved = await safeInvoke<string | null>('export_long_image_pdf', {
                        imagePath: out.path,
                        yCuts,
                        xCuts,
                        overlapPx,
                        mode: exportSaveMode === 'ask_every_time' ? 'save_as' : 'quick',
                      });
                      if (saved) {
                        emitExportToast(t(lang, `已导出 ${effectiveTiles} 页 PDF`, `Exported ${effectiveTiles}-page PDF`), saved, lang, (p) => {
                          void safeInvoke('reveal_in_explorer', { path: p });
                        });
                      }
                    } catch (e) {
                      emitToast(String(e), { tone: 'error' });
                    } finally {
                      setBusyAction(null);
                    }
                  }}
                >
                  {busyAction === 'pdf' ? t(lang, '生成 PDF 中…', 'Exporting PDF…') : t(lang, '拼接为 PDF', 'Export PDF')}
                </button>
                <button
                  type="button"
                  className="sm-primary-btn"
                  disabled={busyAction !== null}
                  style={{ height: 30, fontSize: 12.2 }}
                  onClick={async () => {
                    if (busyAction) return;
                    setBusyAction('slices');
                    try {
                      const out = await compositeEditedImage();
                      if (!out) {
                        emitToast(t(lang, '请先捕获或加载图像后再批量保存', 'Capture or load an image first'));
                        return;
                      }
                      const res = await safeInvoke<{ dir: string; count: number }>('export_long_image_slices', {
                        imagePath: out.path,
                        yCuts,
                        xCuts,
                        overlapPx,
                      });
                      if (res) {
                        emitExportToast(t(lang, `已批量保存 ${res.count} 张切片`, `Saved ${res.count} slices`), res.dir, lang, (p) => {
                          void safeInvoke('reveal_in_explorer', { path: p });
                        });
                      }
                    } catch (e) {
                      emitToast(String(e), { tone: 'error' });
                    } finally {
                      setBusyAction(null);
                    }
                  }}
                >
                  {busyAction === 'slices' ? t(lang, '切图保存中…', 'Saving…') : t(lang, '全部保存', 'Save All')}
                </button>
              </div>
            </div>
          </div>
        );
      })()}
    </div>
  );
};
