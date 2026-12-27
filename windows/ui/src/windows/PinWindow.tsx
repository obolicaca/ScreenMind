import React, { useCallback, useEffect, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import {
  compositeImageWithAnnotationsToDataUrl,
  constrainShapeBox,
  hitTestAnnotation,
  isEventOverWheelPassthrough,
  isPreciseWheelEvent,
  nextStepNumber,
  pushAnnotationHistory,
  renderAnnotationsOntoCanvas,
  resolveAnnotationFontFamily,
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
import { ANNOTATION_TEXT_FONTS_10, AnnotationPropertyBar } from '../shared/AnnotationPropertyBar';
import { AnnotationSelectionOverlay, EraserRingCursor } from '../shared/AnnotationSelectionOverlay';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import {
  ContextMenu,
  DarkTooltip,
  emitExportToast,
  emitToast,
  UnifiedExportPopover,
  type ContextMenuEntry,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';

const PIN_SHADOW_PAD = 12;

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 06 Desktop Pin (`PinnedImagePanel`):
 * - Frameless borderless topmost pin (`r=4px`)
 * - Physically rotated/flipped/grayscale backing buffer so 90°/270° rotation fills 100% of swapped HWND
 * - Transparent HWND auto-padding during ContextMenu or Space Inline Edit so menus & double-layer toolbars NEVER clip even on 68×68 mini pins
 * - Full 8-tool `Space` zero-veil inline annotation with complete 2nd-layer property bar, partial/whole eraser, lossless burn-in & cross-engine handoff
 * - `WS_EX_TRANSPARENT` click-through paired with a separate non-click-through floating exit pill HWND
 * - Complete 18-item 5-group context menu (including Pin Group creation & show/hide)
 */
export const PinWindow: React.FC<{
  lang: AppLanguageId;
  label: string;
  imagePath: string;
  allowSpaceInlineEdit?: boolean;
  defaultMaskStyle?: BlurMaskStyle;
}> = ({
  lang,
  label,
  imagePath,
  allowSpaceInlineEdit = true,
  defaultMaskStyle = 'frosted_gaussian',
}) => {
  const [currentPath, setCurrentPath] = useState(imagePath);
  const [lastSavedPath, setLastSavedPath] = useState<string | null>(null);
  const [naturalSize, setNaturalSize] = useState<{ w: number; h: number }>({ w: 480, h: 320 });
  const [zoom, setZoom] = useState(1.0);
  const [opacity, setOpacity] = useState(1.0);
  const [rotation, setRotation] = useState(0);
  const [flipH, setFlipH] = useState(false);
  const [flipV, setFlipV] = useState(false);
  const [grayscale, setGrayscale] = useState(false);
  const [shadowEnabled, setShadowEnabled] = useState(true);
  const [alwaysOnTop, setAlwaysOnTop] = useState(true);
  const [miniMode, setMiniMode] = useState(false);
  const [clickThrough, setClickThrough] = useState(false);
  const [groupName, setGroupName] = useState('默认分组');
  const [groups, setGroups] = useState<string[]>(['默认分组', '工作参考', '设计素材']);
  const [creatingGroup, setCreatingGroup] = useState(false);
  const [newGroupDraft, setNewGroupDraft] = useState('');
  const [menuPos, setMenuPos] = useState<{ x: number; y: number } | null>(null);
  const [hudBadge, setHudBadge] = useState<string | null>(null);
  const [nativeZooming, setNativeZooming] = useState(false);
  const skipNextResizeRef = useRef(false);
  const nativeZoomGenRef = useRef(0);

  // Offscreen physically transformed image URL for 100% WYSIWYG rotation/flip/grayscale
  const [transformedUrl, setTransformedUrl] = useState<string | null>(null);

  // Full 8-tool Space inline annotation + full 2nd-layer property bar state (starts null tool like SelectionOverlayWindow)
  const [inlineEdit, setInlineEdit] = useState(false);
  const [activeTool, setActiveTool] = useState<AnnotationToolId | null>(null);
  const [annColor, setAnnColor] = useState('#E30000');
  const [annOpacity, setAnnOpacity] = useState(100);
  const [annStroke, setAnnStroke] = useState(4);
  const [shapeKind, setShapeKind] = useState<ShapeKind>('rect');
  const [shapeFill, setShapeFill] = useState<ShapeFill>('outline');
  const [lineKind, setLineKind] = useState<LineKind>('arrow');
  const [blurRadius, setBlurRadius] = useState(16);
  const [blurShape, setBlurShape] = useState<'rect' | 'oval'>('rect');
  const [maskStyle, setMaskStyle] = useState<BlurMaskStyle>(defaultMaskStyle);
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
  const [userPinBarOffset, setUserPinBarOffset] = useState<{ x: number; y: number } | null>(null);
  const [pinBarDrag, setPinBarDrag] = useState<{ ox: number; oy: number; ix: number; iy: number } | null>(null);

  useEffect(() => {
    if (!inlineEdit) {
      setUserPinBarOffset(null);
      setPinBarDrag(null);
    }
  }, [inlineEdit]);

  useEffect(() => {
    if (!pinBarDrag) return;
    const onMove = (e: MouseEvent) => {
      setUserPinBarOffset({
        x: pinBarDrag.ix + (e.clientX - pinBarDrag.ox),
        y: pinBarDrag.iy + (e.clientY - pinBarDrag.oy),
      });
    };
    const onUp = () => setPinBarDrag(null);
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [pinBarDrag]);
  const [paletteOpen, setPaletteOpen] = useState(false);
  const [exportOpen, setExportOpen] = useState(false);
  const [defaultDir, setDefaultDir] = useState('%USERPROFILE%\\Pictures\\ScreenMind');

  const [annotations, setAnnotations] = useState<VectorAnnotation[]>([]);
  const [draftAnn, setDraftAnn] = useState<VectorAnnotation | null>(null);
  const [dragOrigin, setDragOrigin] = useState<{ x: number; y: number } | null>(null);
  const [movingText, setMovingText] = useState<{ id: string; ox: number; oy: number; initX: number; initY: number } | null>(null);
  const preMoveRef = useRef<VectorAnnotation[] | null>(null);
  const [undoStack, setUndoStack] = useState<VectorAnnotation[][]>([]);
  const [redoStack, setRedoStack] = useState<VectorAnnotation[][]>([]);
  const [editingTextId, setEditingTextId] = useState<string | null>(null);
  const [selectedAnnId, setSelectedAnnId] = useState<string | null>(null);

  const liveStyleRef = useRef({ annStroke, fontSize, blurRadius, eraserSize, stepSize });
  liveStyleRef.current = { annStroke, fontSize, blurRadius, eraserSize, stepSize };

  const imgRef = useRef<HTMLImageElement | null>(null);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const pinBoxRef = useRef<HTMLDivElement | null>(null);
  const wheelFilterRef = useRef(new WheelStepperFilter());
  const hudTimerRef = useRef<number | null>(null);
  const windowDragRef = useRef<{ sx: number; sy: number; dragging: boolean } | null>(null);
  const lastClickRef = useRef<{ t: number; x: number; y: number } | null>(null);
  const prevGeomRef = useRef<{ displayW: number; displayH: number; inlineEdit: boolean; needsMenuRoom: boolean } | null>(null);
  const ime = useImeGuard();
  const dpr = typeof window !== 'undefined' && window.devicePixelRatio ? window.devicePixelRatio : 1;

  const flashHud = (text: string) => {
    setHudBadge(text);
    if (hudTimerRef.current) window.clearTimeout(hudTimerRef.current);
    hudTimerRef.current = window.setTimeout(() => setHudBadge(null), 950);
  };

  useEffect(() => {
    setMaskStyle(defaultMaskStyle);
  }, [defaultMaskStyle]);

  useEffect(() => {
    setCurrentPath(imagePath);
  }, [imagePath]);

  const imgUrl = currentPath && isTauriRuntime() ? convertFileSrc(currentPath) : null;

  // Compute physical display dimensions of the pin image with STRICT uniform aspect-ratio scaling:
  // 1. First fit the full image uniformly into a comfortable initial box (`initFitScale` at zoom=1.0).
  // 2. Then multiply that fitted base size by `zoom` (`0.25..2.5`) so even ultra-tall scroll screenshots
  //    smoothly shrink AND enlarge on every mouse-wheel tick instead of getting stuck at a height cap!
  const swapped = rotation % 180 !== 0;
  const baseLogicalW = Math.max(1, (swapped ? naturalSize.h : naturalSize.w) / dpr);
  const baseLogicalH = Math.max(1, (swapped ? naturalSize.w : naturalSize.h) / dpr);
  const initMaxW = Math.min(1400, Math.max(640, (typeof window !== 'undefined' && window.screen?.availWidth ? window.screen.availWidth - 80 : 1400)));
  const initMaxH = Math.min(900, Math.max(480, (typeof window !== 'undefined' && window.screen?.availHeight ? window.screen.availHeight - 80 : 900)));
  const initFitScale = Math.min(1, initMaxW / baseLogicalW, initMaxH / baseLogicalH);
  const rawW = baseLogicalW * initFitScale * zoom;
  const rawH = baseLogicalH * initFitScale * zoom;
  const maxFit = Math.min(1, 2200 / rawW, 2200 / rawH);
  const fittedW = rawW * maxFit;
  const fittedH = rawH * maxFit;
  const minFit = Math.max(1, 80 / Math.max(fittedW, 1), 80 / Math.max(fittedH, 1));
  const uniformScale = maxFit * minFit;
  const displayW = miniMode ? 68 : Math.max(1, Math.round(rawW * uniformScale));
  const displayH = miniMode ? 68 : Math.max(1, Math.round(rawH * uniformScale));

  // Transparent HWND stays strictly frameless (`shadow(false)` + DWM border none) and expands
  // invisibly only for floating toolbars/menus while keeping the pinned image pixel-locked on screen.
  const needsMenuRoom = menuPos !== null || creatingGroup;
  const needsToolbarRoom = inlineEdit;
  const toolbarExtraH = inlineEdit
    ? 8 + 38 + (activeTool ? 6 + 36 : 0) + (exportOpen || paletteOpen ? 208 : 6)
    : 0;
  const hwndW = needsToolbarRoom
    ? Math.max(displayW, 657) + PIN_SHADOW_PAD * 2
    : needsMenuRoom
      ? Math.min(1280, Math.max(displayW + 440, 560) + PIN_SHADOW_PAD * 2)
      : displayW + PIN_SHADOW_PAD * 2;
  const hwndH = needsToolbarRoom
    ? displayH + PIN_SHADOW_PAD * 2 + toolbarExtraH
    : needsMenuRoom
      ? Math.max(displayH + PIN_SHADOW_PAD * 2, 520)
      : displayH + PIN_SHADOW_PAD * 2;

  useEffect(() => {
    if (!currentPath) return;
    safeInvoke<[number, number]>('get_image_dimensions', { path: currentPath }).then((dims) => {
      if (dims && dims[0] > 0 && dims[1] > 0) {
        setNaturalSize({ w: dims[0], h: dims[1] });
      }
    });
    safeInvoke<string[]>('list_pin_groups').then((g) => {
      if (g && g.length > 0) setGroups(g);
    });
    safeInvoke<string>('resolve_export_directory', { category: 'screenshot' }).then((p) => {
      if (p) setDefaultDir(p);
    });
  }, [currentPath]);

  // Synchronize real Win32 HWND dimensions atomically with paced ~30Hz in-flight coalescing
  // so WebView2's GPU swapchain finishes each frame cleanly with ZERO vibration or overshoot!
  const resizeInFlightRef = useRef(false);
  const lastResizeCommitRef = useRef(0);
  const resizeTimerRef = useRef<number | null>(null);
  const pendingResizeRef = useRef<{ width: number; height: number; anchorMode: string } | null>(null);
  const flushPinResize = useCallback(() => {
    if (resizeInFlightRef.current || !pendingResizeRef.current) return;
    const now = performance.now();
    const waitMs = Math.max(0, 32 - (now - lastResizeCommitRef.current));
    if (waitMs > 2) {
      if (resizeTimerRef.current === null) {
        resizeTimerRef.current = window.setTimeout(() => {
          resizeTimerRef.current = null;
          flushPinResize();
        }, waitMs);
      }
      return;
    }
    const req = pendingResizeRef.current;
    pendingResizeRef.current = null;
    resizeInFlightRef.current = true;
    lastResizeCommitRef.current = performance.now();
    void safeInvoke('update_pin_window', {
      label,
      width: req.width,
      height: req.height,
      alwaysOnTop: null,
      shadow: null,
      groupName: null,
      anchorMode: req.anchorMode,
    }).finally(() => {
      resizeInFlightRef.current = false;
      if (pendingResizeRef.current) {
        flushPinResize();
      }
    });
  }, [label]);

  useEffect(() => {
    return () => {
      if (resizeTimerRef.current !== null) {
        window.clearTimeout(resizeTimerRef.current);
        resizeTimerRef.current = null;
      }
    };
  }, []);

  // Pre-decode current Pin PNG on the native Win32 zoom proxy thread so tick-1 wheel zoom has 0ms decode latency
  useEffect(() => {
    if (!isTauriRuntime() || !currentPath) return;
    void safeInvoke('prewarm_pin_native_zoom', {
      imagePath: currentPath,
      rotation,
      flipH,
      flipV,
      grayscale,
    });
  }, [currentPath, rotation, flipH, flipV, grayscale]);

  // Listen for native Win32 fixed-center zoom commit, reveal WebView2 cleanly, then hide the layered proxy
  const lastCommittedZoomRef = useRef<number | null>(null);
  useEffect(() => {
    const unsub = subscribeEvent<{ label: string; zoom: number }>('screenmind://pin-zoom-commit', (payload) => {
      if (!payload || payload.label !== label) return;
      nativeZoomGenRef.current += 1;
      const committed = Number(payload.zoom.toFixed(4));
      lastCommittedZoomRef.current = committed;
      skipNextResizeRef.current = true;
      setZoom(committed);
      setNativeZooming(false);
      requestAnimationFrame(() => {
        requestAnimationFrame(() => {
          void safeInvoke('finish_pin_native_zoom', { label, force: false });
        });
      });
    });
    return () => {
      unsub();
      if (isTauriRuntime()) {
        void safeInvoke('finish_pin_native_zoom', { label, force: true });
      }
    };
  }, [label]);

  useEffect(() => {
    const prev = prevGeomRef.current;
    prevGeomRef.current = { displayW, displayH, inlineEdit, needsMenuRoom };
    if (!isTauriRuntime()) return;
    if (nativeZooming) return;
    if (skipNextResizeRef.current) {
      skipNextResizeRef.current = false;
      if (!inlineEdit && !needsMenuRoom && !miniMode) {
        return;
      }
    }
    if (
      lastCommittedZoomRef.current !== null &&
      Math.abs(zoom - lastCommittedZoomRef.current) < 0.0002 &&
      !inlineEdit &&
      !needsMenuRoom &&
      !miniMode &&
      prev &&
      !prev.inlineEdit &&
      !prev.needsMenuRoom
    ) {
      lastCommittedZoomRef.current = null;
      return;
    }
    lastCommittedZoomRef.current = null;
    const imageSizeChanged = !prev || prev.displayW !== displayW || prev.displayH !== displayH;
    const anchorMode = imageSizeChanged
      ? 'center'
      : inlineEdit || prev?.inlineEdit
        ? 'top_center'
        : 'top_left';
    pendingResizeRef.current = { width: hwndW, height: hwndH, anchorMode };
    flushPinResize();
  }, [label, hwndW, hwndH, displayW, displayH, zoom, inlineEdit, needsMenuRoom, miniMode, nativeZooming, flushPinResize]);

  // Physically bake rotation / flip / grayscale onto an offscreen canvas so rotated pins fill 100% with zero letterboxing
  useEffect(() => {
    if (!imgUrl) {
      setTransformedUrl(null);
      return;
    }
    if (rotation === 0 && !flipH && !flipV && !grayscale) {
      setTransformedUrl(null);
      return;
    }
    let cancelled = false;
    const srcImg = new Image();
    srcImg.crossOrigin = 'anonymous';
    srcImg.onload = () => {
      if (cancelled || srcImg.naturalWidth <= 0) return;
      const rotSwap = rotation % 180 !== 0;
      const cw = rotSwap ? srcImg.naturalHeight : srcImg.naturalWidth;
      const ch = rotSwap ? srcImg.naturalWidth : srcImg.naturalHeight;
      const off = document.createElement('canvas');
      off.width = cw;
      off.height = ch;
      let ctx: CanvasRenderingContext2D | null = null;
      try {
        ctx = off.getContext('2d');
      } catch {
        return;
      }
      if (!ctx) return;
      ctx.save();
      ctx.translate(cw / 2, ch / 2);
      if (rotation) ctx.rotate((rotation * Math.PI) / 180);
      ctx.scale(flipH ? -1 : 1, flipV ? -1 : 1);
      if (grayscale) ctx.filter = 'grayscale(1)';
      ctx.drawImage(srcImg, -srcImg.naturalWidth / 2, -srcImg.naturalHeight / 2);
      ctx.restore();
      setTransformedUrl(off.toDataURL('image/png'));
    };
    srcImg.src = imgUrl;
    return () => {
      cancelled = true;
    };
  }, [imgUrl, rotation, flipH, flipV, grayscale]);

  const applyZoom = (nextZoom: number) => {
    const clamped = Math.max(0.35, Math.min(2.0, Number(nextZoom.toFixed(3))));
    if (miniMode) setMiniMode(false);
    setZoom(clamped);
    flashHud(`${Math.round(clamped * 100)}%`);
  };

  const applyRotation = (delta: number) => {
    if (miniMode) setMiniMode(false);
    setRotation((r) => (r + delta + 360) % 360);
  };

  const applyMiniMode = (nextMini: boolean) => {
    if (nextMini && inlineEdit) setInlineEdit(false);
    setMiniMode(nextMini);
  };

  const toggleClickThrough = (next?: boolean) => {
    const target = next ?? !clickThrough;
    if (target && inlineEdit) {
      void commitInlineAnnotationsToPin();
    }
    setClickThrough(target);
    void safeInvoke('set_pin_click_through', { label, enabled: target });
  };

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

  // Render live dual-layer annotation canvas inside Pin image box (1:1 WYSIWYG with transformed image)
  useEffect(() => {
    const canvas = canvasRef.current;
    const box = pinBoxRef.current;
    if (!canvas || !box) return;
    const cw = Math.max(1, Math.round((box.clientWidth || displayW) * dpr));
    const ch = Math.max(1, Math.round((box.clientHeight || displayH) * dpr));
    if (canvas.width !== cw || canvas.height !== ch) {
      canvas.width = cw;
      canvas.height = ch;
    }
    const all = draftAnn ? [...annotations, draftAnn] : annotations;
    if (all.length === 0 && !inlineEdit) return;
    let ctx: CanvasRenderingContext2D | null = null;
    try {
      ctx = canvas.getContext('2d');
    } catch {
      return;
    }
    if (!ctx) return;
    ctx.clearRect(0, 0, cw, ch);
    if (all.length === 0) return;

    let backdrop: HTMLCanvasElement | null = null;
    if (imgRef.current && imgRef.current.complete && all.some((a) => a.tool === 'gaussianBlur')) {
      const tmp = document.createElement('canvas');
      tmp.width = cw;
      tmp.height = ch;
      const tctx = tmp.getContext('2d');
      if (tctx) {
        tctx.drawImage(imgRef.current, 0, 0, cw, ch);
        backdrop = tmp;
      }
    }
    renderAnnotationsOntoCanvas(ctx, cw, ch, all, dpr, dpr, backdrop, editingTextId);
  }, [annotations, draftAnn, editingTextId, dpr, inlineEdit, displayW, displayH, transformedUrl]);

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

  /** Produces a lossless composite PNG dataUrl incorporating all transforms & inline annotations (and normalizes JPG/BMP/WebP to PNG). */
  const renderCompositeDataUrl = (forcePng = false): string | null => {
    const img = imgRef.current;
    const box = pinBoxRef.current;
    if (!img || !img.complete || img.naturalWidth <= 0) return null;
    const isNonPngFile = currentPath && !currentPath.toLowerCase().endsWith('.png');
    const hasChanges = rotation !== 0 || flipH || flipV || grayscale || annotations.length > 0;
    if (!hasChanges && !forcePng && !isNonPngFile) return null;
    // Since `img` already displays `transformedUrl` when rotated/flipped/grayscale,
    // pass identity transform if `transformedUrl` is active to avoid double-rotating.
    const alreadyBaked = Boolean(transformedUrl);
    return compositeImageWithAnnotationsToDataUrl(
      img,
      { sx: 0, sy: 0, sw: img.naturalWidth, sh: img.naturalHeight },
      box?.clientWidth || displayW,
      box?.clientHeight || displayH,
      annotations,
      alreadyBaked ? undefined : { rotation, flipH, flipV, grayscale },
    );
  };

  /** Burns current transforms & inline annotations into a persisted temp PNG path. */
  const ensureLatestImagePath = async (forcePng = false): Promise<{ path: string; pngDataUrl: string | null }> => {
    finishEditingText(true);
    const dataUrl = renderCompositeDataUrl(forcePng);
    if (dataUrl) {
      const saved = await safeInvoke<string>('save_base64_png_temp', { pngBase64: dataUrl });
      if (saved) return { path: saved, pngDataUrl: dataUrl };
    }
    return { path: currentPath, pngDataUrl: dataUrl };
  };

  const commitInlineAnnotationsToPin = async () => {
    finishEditingText(true);
    setPaletteOpen(false);
    setExportOpen(false);
    setActiveTool(null);
    setSelectedAnnId(null);
    if (annotations.length > 0 || rotation !== 0 || flipH || flipV || grayscale) {
      const { path } = await ensureLatestImagePath(true);
      if (path && path !== currentPath) {
        setCurrentPath(path);
        setAnnotations([]);
        setUndoStack([]);
        setRedoStack([]);
        setStepNext(1);
        setRotation(0);
        setFlipH(false);
        setFlipV(false);
        setGrayscale(false);
      }
    }
    setInlineEdit(false);
  };

  const getPinScreenRect = async (): Promise<{ x: number; y: number; w: number; h: number }> => {
    if (isTauriRuntime()) {
      try {
        const win = getCurrentWindow();
        const pos = await win.outerPosition();
        const sf = (await win.scaleFactor()) || dpr;
        const padPx = Math.round(PIN_SHADOW_PAD * sf);
        const extraLeft = inlineEdit ? Math.round(Math.max(0, 657 - displayW) * 0.5 * sf) : 0;
        return {
          x: pos.x + padPx + extraLeft,
          y: pos.y + padPx,
          w: Math.max(64, Math.round(displayW * sf)),
          h: Math.max(64, Math.round(displayH * sf)),
        };
      } catch {
        // fallback below
      }
    }
    return { x: 0, y: 0, w: Math.round(displayW * dpr), h: Math.round(displayH * dpr) };
  };

  const handlePinScrollCapture = async () => {
    const rect = await getPinScreenRect();
    await commitInlineAnnotationsToPin();
    await safeInvoke('open_long_image_studio', {
      ctx: { imagePath: null, startScroll: true, x: rect.x, y: rect.y, width: rect.w, height: rect.h, sourceKind: 'pin' },
    });
  };

  const handlePinDirectRecord = async () => {
    const rect = await getPinScreenRect();
    await commitInlineAnnotationsToPin();
    await safeInvoke('start_screen_recording', {
      x: rect.x,
      y: rect.y,
      width: rect.w,
      height: rect.h,
      fps: 30,
      includeSystemAudio: true,
      includeMicAudio: false,
      clickRipple: false,
      keystrokeHud: false,
    });
    await safeInvoke('open_recorder_hud');
  };

  const handleCopyPin = async () => {
    const { path } = await ensureLatestImagePath(true);
    if (!path) return;
    await safeInvoke('ingest_capture_to_clipboard', {
      imagePath: path,
      ocrText: null,
      copyImageToSystem: true,
    });
    emitToast(t(lang, '已复制贴图位图至剪贴板', 'Copied pin bitmap to clipboard'));
  };

  const handleClonePin = async () => {
    const { path } = await ensureLatestImagePath(true);
    if (!path) return;
    await safeInvoke('create_pin_window', {
      imagePath: path,
      x: null,
      y: null,
      width: displayW,
      height: displayH,
    });
    emitToast(t(lang, '已克隆新贴图', 'Cloned pin window'));
  };

  const handleExportPin = async (mode: 'quick' | 'save_as') => {
    const { path, pngDataUrl } = await ensureLatestImagePath(true);
    if (!path && !pngDataUrl) return;
    const saved = await safeInvoke<string | null>('export_payload', {
      category: 'screenshot',
      format: 'png',
      mode,
      sourcePath: pngDataUrl ? null : path,
      textContent: null,
      pngBase64: pngDataUrl,
      suggestedName: null,
    });
    if (saved) {
      setLastSavedPath(saved);
      emitExportToast(t(lang, '已保存贴图', 'Saved pin image'), saved, lang, (p) => {
        void safeInvoke('reveal_in_explorer', { path: p });
      });
    }
  };

  const handleNewFromClipboard = async () => {
    const clipImg = await safeInvoke<string | null>('read_clipboard_image_temp');
    if (!clipImg) {
      emitToast(t(lang, '当前剪贴板中未检测到图片', 'No image found in clipboard'));
      return;
    }
    const dims = await safeInvoke<[number, number]>('get_image_dimensions', { path: clipImg });
    const w = dims && dims[0] > 0 ? Math.min(900, Math.round(dims[0] / dpr)) : 480;
    const h = dims && dims[1] > 0 ? Math.min(700, Math.round(dims[1] / dpr)) : 320;
    await safeInvoke('create_pin_window', { imagePath: clipImg, x: null, y: null, width: w, height: h });
    emitToast(t(lang, '已从剪贴板创建新贴图', 'Created pin from clipboard'));
  };

  const handleReplaceImage = async () => {
    const picked = await safeInvoke<string | null>('pick_local_file', {
      filterLabel: '图片文件 (*.png;*.jpg;*.jpeg;*.bmp;*.webp)',
      filterPattern: '*.png;*.jpg;*.jpeg;*.bmp;*.webp',
    });
    if (!picked) return;
    setCurrentPath(picked);
    setLastSavedPath(picked);
    setAnnotations([]);
    setUndoStack([]);
    setRedoStack([]);
    setStepNext(1);
    setRotation(0);
    setFlipH(false);
    setFlipV(false);
    setGrayscale(false);
    setMiniMode(false);
    setOpacity(1.0);
    setZoom(1.0);
    const dims = await safeInvoke<[number, number]>('get_image_dimensions', { path: picked });
    if (dims && dims[0] > 0 && dims[1] > 0) {
      setNaturalSize({ w: dims[0], h: dims[1] });
    }
    emitToast(t(lang, '已替换贴图图片', 'Replaced pin image'));
  };

  const runPinOcrAi = async (prompt: string | null, focusAi: boolean) => {
    const { path } = await ensureLatestImagePath(true);
    const ocr = path ? await safeInvoke<{ text: string }>('run_ocr_on_file', { path }) : null;
    if (path) {
      await safeInvoke('ingest_capture_to_clipboard', {
        imagePath: path,
        ocrText: ocr?.text || null,
        copyImageToSystem: false,
      });
    }
    await safeInvoke('expand_active_ai_to_split', {
      payload: { imagePath: path || null, ocrText: ocr?.text || '', prompt, messages: [], focusAi },
    });
  };

  const enterInlineEdit = () => {
    if (!allowSpaceInlineEdit) {
      emitToast(t(lang, '已在设置中关闭「贴图按 Space 原地标注」', 'Pin Space inline edit is disabled in Settings'));
      return;
    }
    if (nativeZooming) {
      setNativeZooming(false);
      void safeInvoke('finish_pin_native_zoom', { label, force: true });
    }
    if (miniMode) setMiniMode(false);
    setActiveTool(null);
    setSelectedAnnId(null);
    setPaletteOpen(false);
    setExportOpen(false);
    setInlineEdit(true);
  };

  useEffect(() => {
    return subscribeEvent<boolean>('screenmind://pin-click-through-changed', (enabled) => {
      setClickThrough(enabled);
    });
  }, []);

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
      if (creatingGroup) {
        if (e.key === 'Escape') {
          e.preventDefault();
          setCreatingGroup(false);
        }
        return;
      }
      if (e.key === 'Escape') {
        if (menuPos) {
          e.preventDefault();
          setMenuPos(null);
          return;
        }
        if (exportOpen) {
          e.preventDefault();
          setExportOpen(false);
          return;
        }
        if (paletteOpen) {
          e.preventDefault();
          setPaletteOpen(false);
          return;
        }
        if (inlineEdit && selectedAnnId) {
          e.preventDefault();
          setSelectedAnnId(null);
          return;
        }
        if (inlineEdit && activeTool) {
          e.preventDefault();
          setActiveTool(null);
          setSelectedAnnId(null);
          return;
        }
        if (inlineEdit) {
          e.preventDefault();
          setInlineEdit(false);
          setActiveTool(null);
          setSelectedAnnId(null);
          return;
        }
      } else if ((e.key === 'Delete' || e.key === 'Backspace') && inlineEdit && selectedAnnId && !editingTextId) {
        e.preventDefault();
        pushHistory(annotations.filter((a) => a.id !== selectedAnnId));
        setSelectedAnnId(null);
      } else if (e.code === 'Space' || e.key === ' ') {
        e.preventDefault();
        if (inlineEdit) {
          void commitInlineAnnotationsToPin();
        } else {
          enterInlineEdit();
        }
      } else if (e.ctrlKey && e.shiftKey && e.key.toLowerCase() === 'o') {
        e.preventDefault();
        void runPinOcrAi(null, false);
      } else if (e.ctrlKey && e.altKey && e.key.toLowerCase() === 'a') {
        e.preventDefault();
        void runPinOcrAi(t(lang, '请结合截图内容回答问题', 'Analyze this capture'), true);
      } else if (e.ctrlKey && e.key.toLowerCase() === 'c') {
        e.preventDefault();
        void handleCopyPin();
      } else if (e.ctrlKey && e.key.toLowerCase() === 's') {
        e.preventDefault();
        void handleExportPin(e.shiftKey ? 'save_as' : 'quick');
      } else if (e.ctrlKey && e.key.toLowerCase() === 'v') {
        e.preventDefault();
        void handleNewFromClipboard();
      } else if (e.ctrlKey && e.key.toLowerCase() === 'z' && inlineEdit) {
        e.preventDefault();
        if (e.shiftKey) handleRedo();
        else handleUndo();
      } else if (e.ctrlKey && e.altKey && e.key.toLowerCase() === 't') {
        toggleClickThrough();
      } else if (e.ctrlKey && e.shiftKey && e.key.toLowerCase() === 'w') {
        void safeInvoke('close_pin_window', { label });
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [
    ime,
    label,
    lang,
    inlineEdit,
    editingTextId,
    creatingGroup,
    menuPos,
    paletteOpen,
    exportOpen,
    activeTool,
    selectedAnnId,
    allowSpaceInlineEdit,
    annotations,
    undoStack,
    redoStack,
    currentPath,
    rotation,
    flipH,
    flipV,
    grayscale,
    miniMode,
  ]);

  const beginPinAnnotate = (lx: number, ly: number) => {
    if (!activeTool) return;
    if (editingTextId) finishEditingText(true);
    if (activeTool === 'eraser') {
      if (eraserMode === 'whole') {
        const hitIdx = [...annotations].reverse().findIndex((a) => hitTestAnnotation(a, lx, ly, Math.max(8, eraserSize / 2)));
        if (hitIdx >= 0) {
          const idx = annotations.length - 1 - hitIdx;
          pushHistory(annotations.filter((_, i) => i !== idx));
        }
        setDragOrigin({ x: lx, y: ly });
        return;
      }
      const id = `perase-${Date.now()}`;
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
    if (activeTool === 'text') {
      const existing = [...annotations].reverse().find((a) => a.tool === 'text' && hitTestAnnotation(a, lx, ly, 4));
      if (existing) {
        preMoveRef.current = annotations;
        setSelectedAnnId(existing.id);
        setMovingText({ id: existing.id, ox: lx, oy: ly, initX: existing.x, initY: existing.y });
        return;
      }
      const baseList =
        editingTextId
          ? annotations.filter((a) => !(a.id === editingTextId && a.tool === 'text' && !(a.text || '').trim()))
          : annotations;
      const id = `pann-${Date.now()}`;
      pushHistory([
        ...baseList,
        {
          id,
          tool: 'text',
          x: lx,
          y: ly,
          w: 140,
          h: 28,
          color: annColor,
          strokeWidth: annStroke,
          opacity: annOpacity,
          text: '',
          fontFamily,
          fontSize,
          bold: textBold,
          italic: textItalic,
          underline: textUnderline,
        },
      ]);
      setEditingTextId(id);
      setSelectedAnnId(id);
      return;
    }
    finishEditingText(true);
    setSelectedAnnId(null);
    if (activeTool === 'stepCounter') {
      const id = `pann-${Date.now()}`;
      pushHistory(
        [
          ...annotations,
          { id, tool: 'stepCounter', x: lx, y: ly, w: 26, h: 26, color: annColor, strokeWidth: annStroke, opacity: annOpacity, stepNum: stepNext, stepSize },
        ],
        stepNext + 1,
      );
      setSelectedAnnId(id);
      return;
    }
    const id = `pann-${Date.now()}`;
    setDragOrigin({ x: lx, y: ly });
    if (activeTool === 'pen' || activeTool === 'highlighter') {
      setDraftAnn({
        id,
        tool: activeTool,
        x: lx,
        y: ly,
        w: 0,
        h: 0,
        points: [{ x: lx, y: ly }],
        color: annColor,
        strokeWidth: annStroke,
        opacity: activeTool === 'highlighter' ? Math.min(annOpacity, 42) : annOpacity,
      });
    } else if (activeTool === 'lineArrow') {
      setDraftAnn({ id, tool: 'lineArrow', x: lx, y: ly, x2: lx, y2: ly, w: 0, h: 0, color: annColor, strokeWidth: annStroke, opacity: annOpacity, lineKind });
    } else if (activeTool === 'gaussianBlur') {
      setDraftAnn({ id, tool: 'gaussianBlur', x: lx, y: ly, w: 0, h: 0, color: annColor, strokeWidth: annStroke, opacity: 100, blurRadius, blurShape, maskStyle });
    } else {
      setDraftAnn({ id, tool: 'shape', x: lx, y: ly, w: 0, h: 0, color: annColor, strokeWidth: annStroke, opacity: annOpacity, shapeKind, shapeFill });
    }
  };

  const movePinAnnotate = (lx: number, ly: number, shiftKey: boolean) => {
    if (movingText) {
      const dx = lx - movingText.ox;
      const dy = ly - movingText.oy;
      setAnnotations((prev) =>
        prev.map((a) => (a.id === movingText.id ? { ...a, x: movingText.initX + dx, y: movingText.initY + dy } : a)),
      );
      return;
    }
    if (!dragOrigin) return;
    if (activeTool === 'eraser' && eraserMode === 'whole') {
      const hitIdx = [...annotations].reverse().findIndex((a) => hitTestAnnotation(a, lx, ly, Math.max(8, eraserSize / 2)));
      if (hitIdx >= 0) {
        const idx = annotations.length - 1 - hitIdx;
        pushHistory(annotations.filter((_, i) => i !== idx));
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
      setDraftAnn({ ...draftAnn, ...constrainShapeBox(dragOrigin.x, dragOrigin.y, lx, ly, shiftKey) });
    }
  };

  const endPinAnnotate = () => {
    if (movingText) {
      if (preMoveRef.current) {
        const snap = preMoveRef.current;
        preMoveRef.current = null;
        setUndoStack((u) => pushAnnotationHistory(u, snap));
        setRedoStack([]);
      }
      setMovingText(null);
      return;
    }
    if (draftAnn) {
      pushHistory([...annotations, draftAnn]);
      setSelectedAnnId(draftAnn.tool === 'eraserStroke' ? null : draftAnn.id);
      setDraftAnn(null);
    }
    setDragOrigin(null);
  };

  const effW = swapped ? naturalSize.h : naturalSize.w;
  const effH = swapped ? naturalSize.w : naturalSize.h;
  const dimsLabel = `${effW} × ${effH} (${Math.round(zoom * 100)}%)`;

  // Full 18-Item 5-Group Pin Context Menu — 100% REAL BACKEND ACTIONS
  const contextItems: ContextMenuEntry[] = [
    { id: 'copy', label: t(lang, '复制', 'Copy'), shortcut: 'Ctrl+C', onSelect: () => void handleCopyPin() },
    { id: 'save', label: t(lang, '保存', 'Save'), shortcut: 'Ctrl+S', onSelect: () => void handleExportPin('quick') },
    { id: 'save-as', label: t(lang, '另存为…', 'Save As…'), shortcut: 'Ctrl+Shift+S', onSelect: () => void handleExportPin('save_as') },
    {
      id: 'ocr-ai',
      label: t(lang, 'OCR / 问 AI', 'OCR / Ask AI'),
      children: [
        { id: 'pin-ocr', label: t(lang, '识别文字 (OCR)', 'Extract Text (OCR)'), onSelect: () => void runPinOcrAi(null, false) },
        { id: 'pin-translate', label: t(lang, '翻译图中文字', 'Translate Image'), onSelect: () => void runPinOcrAi(t(lang, '请翻译这张截图中的内容', 'Translate this capture'), true) },
        { id: 'pin-ai', label: t(lang, '送入多模态 AI 问答', 'Ask Multimodal AI'), onSelect: () => void runPinOcrAi(t(lang, '请结合截图内容回答问题', 'Analyze this capture'), true) },
      ],
    },
    { type: 'sep' },
    {
      id: 'toolbar',
      label: t(lang, '标注工具条', 'Annotation Toolbar'),
      shortcut: 'Space',
      checked: inlineEdit,
      disabled: !allowSpaceInlineEdit,
      onSelect: () => (inlineEdit ? void commitInlineAnnotationsToPin() : enterInlineEdit()),
    },
    {
      id: 'shadow',
      label: t(lang, '阴影', 'Window Shadow'),
      checked: shadowEnabled,
      onSelect: () => {
        const next = !shadowEnabled;
        setShadowEnabled(next);
        void safeInvoke('update_pin_window', { label, width: null, height: null, alwaysOnTop: null, shadow: next, groupName: null });
      },
    },
    {
      id: 'top',
      label: t(lang, '始终置顶', 'Always on Top'),
      checked: alwaysOnTop,
      onSelect: () => {
        const next = !alwaysOnTop;
        setAlwaysOnTop(next);
        void safeInvoke('update_pin_window', { label, width: null, height: null, alwaysOnTop: next, shadow: null, groupName: null });
      },
    },
    {
      id: 'ct',
      label: t(lang, '鼠标穿透', 'Click-Through'),
      shortcut: 'Ctrl+Alt+T',
      checked: clickThrough,
      onSelect: () => toggleClickThrough(),
    },
    { type: 'sep' },
    {
      id: 'zoom-menu',
      label: t(lang, `缩放 (${Math.round(zoom * 100)}%)`, `Zoom (${Math.round(zoom * 100)}%)`),
      children: [0.5, 0.75, 1.0, 1.25, 1.5, 2.0].map((z) => ({
        id: `zoom-${z}`,
        label: `${Math.round(z * 100)}%`,
        checked: Math.abs(zoom - z) < 0.04,
        onSelect: () => applyZoom(z),
      })),
    },
    {
      id: 'opacity-menu',
      label: t(lang, `不透明度 (${Math.round(opacity * 100)}%)`, `Opacity (${Math.round(opacity * 100)}%)`),
      children: [1.0, 0.85, 0.7, 0.5, 0.35, 0.25].map((op) => ({
        id: `op-${op}`,
        label: `${Math.round(op * 100)}%`,
        checked: Math.abs(opacity - op) < 0.04,
        onSelect: () => {
          setOpacity(op);
          flashHud(`${t(lang, '透明', 'Opacity')} ${Math.round(op * 100)}%`);
        },
      })),
    },
    {
      id: 'transform',
      label: t(lang, '变换', 'Transform'),
      children: [
        { id: 'rot-cw', label: t(lang, '顺时针旋转 90°', 'Rotate 90° CW'), onSelect: () => applyRotation(90) },
        { id: 'rot-ccw', label: t(lang, '逆时针旋转 90°', 'Rotate 90° CCW'), onSelect: () => applyRotation(-90) },
        { id: 'flip-h', label: t(lang, '水平翻转', 'Flip Horizontal'), checked: flipH, onSelect: () => setFlipH((f) => !f) },
        { id: 'flip-v', label: t(lang, '垂直翻转', 'Flip Vertical'), checked: flipV, onSelect: () => setFlipV((f) => !f) },
        { id: 'gray', label: t(lang, '灰度模式', 'Grayscale'), checked: grayscale, onSelect: () => setGrayscale((g) => !g) },
        { type: 'sep' },
        {
          id: 'reset-xf',
          label: t(lang, '重置变换', 'Reset Transform'),
          onSelect: () => {
            setRotation(0);
            setFlipH(false);
            setFlipV(false);
            setGrayscale(false);
            setOpacity(1.0);
            setMiniMode(false);
            applyZoom(1.0);
          },
        },
      ],
    },
    { type: 'sep' },
    { id: 'new-from-clip', label: t(lang, '剪贴板新建贴图', 'New Pin from Clipboard'), shortcut: 'Ctrl+V', onSelect: () => void handleNewFromClipboard() },
    { id: 'replace-image', label: t(lang, '替换图片…', 'Replace Image…'), onSelect: () => void handleReplaceImage() },
    {
      id: 'group',
      label: t(lang, `分组 (${groupName})`, `Group (${groupName})`),
      children: [
        ...groups.map((g) => ({
          id: `grp-${g}`,
          label: g,
          checked: groupName === g && !miniMode,
          onSelect: () => {
            setGroupName(g);
            applyMiniMode(false);
            void safeInvoke('update_pin_window', { label, width: null, height: null, alwaysOnTop: null, shadow: null, groupName: g });
          },
        })),
        { type: 'sep' as const },
        {
          id: 'grp-new',
          label: t(lang, '新建分组…', 'New Group…'),
          onSelect: () => {
            setNewGroupDraft('');
            setCreatingGroup(true);
          },
        },
        {
          id: 'grp-show',
          label: t(lang, `显示「${groupName}」整组`, `Show "${groupName}" Group`),
          onSelect: () => void safeInvoke('set_pin_group_visibility', { groupName, visible: true }),
        },
        {
          id: 'grp-hide',
          label: t(lang, `隐藏「${groupName}」整组`, `Hide "${groupName}" Group`),
          onSelect: () => void safeInvoke('set_pin_group_visibility', { groupName, visible: false }),
        },
        {
          id: 'grp-mini',
          label: t(lang, '迷你圆标模式', 'Mini Thumbnail Mode'),
          checked: miniMode,
          onSelect: () => applyMiniMode(!miniMode),
        },
      ],
    },
    {
      id: 'reveal-explorer',
      label: t(lang, '在资源管理器中显示', 'Reveal in Explorer'),
      onSelect: async () => {
        const target = lastSavedPath || currentPath;
        if (!target) {
          emitToast(t(lang, '尚未生成本地图像文件', 'No local file yet'));
          return;
        }
        await safeInvoke('reveal_in_explorer', { path: target });
      },
    },
    { type: 'sep' },
    { id: 'close', label: t(lang, '关闭 (双击)', 'Close (Double-Click)'), onSelect: () => void safeInvoke('close_pin_window', { label }) },
    { id: 'destroy', label: t(lang, '销毁', 'Destroy'), shortcut: 'Ctrl+Shift+W', danger: true, onSelect: () => void safeInvoke('close_pin_window', { label }) },
    {
      id: 'dims-info',
      label: t(lang, `尺寸与缩放 ${dimsLabel}`, `Dimensions ${dimsLabel}`),
      children: [
        {
          id: 'copy-dims',
          label: t(lang, `复制 ${dimsLabel}`, `Copy ${dimsLabel}`),
          onSelect: async () => {
            await safeInvoke('write_text_to_clipboard', { text: dimsLabel });
            emitToast(t(lang, `已复制 ${dimsLabel}`, `Copied ${dimsLabel}`));
          },
        },
        { id: 'reset-100', label: t(lang, '还原 100% 原始尺寸', 'Reset to 100%'), onSelect: () => applyZoom(1.0) },
      ],
    },
  ];

  const inlineTools: { id: AnnotationToolId; sf?: string; glyph?: string; label: string }[] = [
    { id: 'shape', sf: 'square.on.circle', label: t(lang, '形状', 'Shape') },
    { id: 'lineArrow', sf: 'arrow.up.right', label: t(lang, '箭头', 'Arrow') },
    { id: 'pen', sf: 'highlighter', label: t(lang, '画笔', 'Pen') },
    { id: 'highlighter', sf: 'pencil.tip', label: t(lang, '荧光笔', 'Highlight') },
    { id: 'gaussianBlur', sf: 'aqi.medium', label: t(lang, '模糊', 'Blur') },
    { id: 'stepCounter', sf: '1.circle', label: t(lang, '序号', 'Step') },
    { id: 'text', glyph: 'T', label: t(lang, '文字', 'Text') },
    { id: 'eraser', sf: 'eraser', label: t(lang, '橡皮', 'Eraser') },
  ];

  const renderInlinePropertyBar = () => {
    if (!activeTool) return null;
    return (
      <AnnotationPropertyBar
        tool={activeTool}
        lang={lang}
        strokeWidth={annStroke}
        maxStrokeWidth={24}
        color={annColor}
        onChangeColor={(c) => {
          setAnnColor(c);
          applyStyleToActiveAnnotation({ color: c });
        }}
        paletteOpen={paletteOpen}
        onSetPaletteOpen={setPaletteOpen}
        opacityPct={annOpacity}
        onChangeOpacityPct={(pct) => {
          setAnnOpacity(pct);
          const applied = activeTool === 'highlighter' ? Math.min(pct, 42) : pct;
          applyStyleToActiveAnnotation({ opacity: applied }, [activeTool]);
        }}
        shapeKind={shapeKind}
        onChangeShapeKind={(k) => {
          setShapeKind(k);
          applyStyleToActiveAnnotation({ shapeKind: k }, ['shape']);
        }}
        shapeFill={shapeFill}
        onChangeShapeFill={(f) => {
          setShapeFill(f);
          applyStyleToActiveAnnotation({ shapeFill: f }, ['shape']);
        }}
        lineKind={lineKind}
        onChangeLineKind={(k) => {
          setLineKind(k);
          applyStyleToActiveAnnotation({ lineKind: k }, ['lineArrow']);
        }}
        maskStyle={maskStyle}
        onChangeMaskStyle={(m) => {
          setMaskStyle(m);
          applyStyleToActiveAnnotation({ maskStyle: m }, ['gaussianBlur']);
        }}
        blurShape={blurShape}
        onChangeBlurShape={(s) => {
          setBlurShape(s);
          applyStyleToActiveAnnotation({ blurShape: s }, ['gaussianBlur']);
        }}
        blurRadius={blurRadius}
        onChangeBlurRadius={(r) => {
          liveStyleRef.current.blurRadius = r;
          setBlurRadius(r);
          applyStyleToActiveAnnotation({ blurRadius: r }, ['gaussianBlur']);
        }}
        stepNext={stepNext}
        onResetStepNext={() => setStepNext(1)}
        stepSize={stepSize}
        onChangeStepSize={(sz) => {
          liveStyleRef.current.stepSize = sz;
          setStepSize(sz);
          applyStyleToActiveAnnotation({ stepSize: sz }, ['stepCounter']);
        }}
        fontFamily={fontFamily}
        onChangeFontFamily={(f) => {
          setFontFamily(f);
          applyStyleToActiveAnnotation({ fontFamily: f }, ['text']);
        }}
        fontSize={fontSize}
        onChangeFontSize={(n) => {
          liveStyleRef.current.fontSize = n;
          setFontSize(n);
          applyStyleToActiveAnnotation({ fontSize: n }, ['text']);
        }}
        textBold={textBold}
        onToggleTextBold={() => {
          const next = !textBold;
          setTextBold(next);
          applyStyleToActiveAnnotation({ bold: next }, ['text']);
        }}
        textItalic={textItalic}
        onToggleTextItalic={() => {
          const next = !textItalic;
          setTextItalic(next);
          applyStyleToActiveAnnotation({ italic: next }, ['text']);
        }}
        textUnderline={textUnderline}
        onToggleTextUnderline={() => {
          const next = !textUnderline;
          setTextUnderline(next);
          applyStyleToActiveAnnotation({ underline: next }, ['text']);
        }}
        eraserMode={eraserMode}
        onChangeEraserMode={setEraserMode}
        eraserSize={eraserSize}
        maxEraserSize={64}
      />
    );
  };

  const handlePinWheel = (e: React.WheelEvent) => {
    const action = ScrollWheelRouter.route({
      isOverPassthroughRegion: isEventOverWheelPassthrough(e.target),
      ctrlPressed: e.ctrlKey,
      hasActiveAnnotationTool: inlineEdit && Boolean(activeTool),
      hasSelectedAnnotation: inlineEdit && Boolean(selectedAnnId || editingTextId),
      supportsCanvasZoom: !inlineEdit,
    });
    if (action === 'passThrough') return;
    if (action === 'adjustAnnotation') {
      const steps = wheelFilterRef.current.feed(e.deltaY, { deltaMode: e.deltaMode });
      if (steps === 0) return;
      e.preventDefault();
      if (!activeTool) {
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
      if (activeTool === 'text') {
        const n = Math.max(10, Math.min(72, Math.round(liveStyleRef.current.fontSize + steps)));
        liveStyleRef.current.fontSize = n;
        setFontSize(n);
        applyStyleToActiveAnnotation({ fontSize: n }, ['text']);
      } else if (activeTool === 'gaussianBlur') {
        const n = Math.max(4, Math.min(42, Math.round(liveStyleRef.current.blurRadius + steps * 2)));
        liveStyleRef.current.blurRadius = n;
        setBlurRadius(n);
        applyStyleToActiveAnnotation({ blurRadius: n }, ['gaussianBlur']);
      } else if (activeTool === 'eraser') {
        const n = Math.max(3, Math.min(48, Math.round(liveStyleRef.current.eraserSize + steps * 2)));
        liveStyleRef.current.eraserSize = n;
        setEraserSize(n);
      } else if (activeTool === 'stepCounter') {
        const order: ('S' | 'M' | 'L')[] = ['S', 'M', 'L'];
        const idx = order.indexOf(liveStyleRef.current.stepSize);
        const n = order[Math.max(0, Math.min(2, idx + (steps > 0 ? 1 : -1)))];
        liveStyleRef.current.stepSize = n;
        setStepSize(n);
        applyStyleToActiveAnnotation({ stepSize: n }, ['stepCounter']);
      } else {
        const n = Math.max(1, Math.min(18, Math.round(liveStyleRef.current.annStroke + steps)));
        liveStyleRef.current.annStroke = n;
        setAnnStroke(n);
        applyStyleToActiveAnnotation({ strokeWidth: n }, ['shape', 'lineArrow', 'pen', 'highlighter']);
      }
      return;
    }
    if (e.altKey || e.shiftKey) {
      const steps = wheelFilterRef.current.feed(e.deltaY, { deltaMode: e.deltaMode });
      if (steps === 0) return;
      setOpacity((o) => {
        const next = Math.max(0.25, Math.min(1, Number((o + steps * 0.05).toFixed(2))));
        flashHud(`${t(lang, '透明', 'Opacity')} ${Math.round(next * 100)}%`);
        return next;
      });
    } else {
      // Native Win32 UpdateLayeredWindow fixed-center zoom: 120Hz, 0ms IPC lag, strictly locked image center, 0 jitter!
      if (!inlineEdit && !miniMode && !needsMenuRoom && isTauriRuntime() && currentPath) {
        e.preventDefault();
        const fitW = baseLogicalW * initFitScale;
        const fitH = baseLogicalH * initFitScale;
        const gen = nativeZoomGenRef.current;
        void safeInvoke<boolean>('start_pin_native_zoom', {
          label,
          imagePath: currentPath,
          rotation,
          flipH,
          flipV,
          grayscale,
          fitW,
          fitH,
          initialZoom: zoom,
          deltaY: e.deltaY,
          opacity,
          shadowEnabled,
        }).then((started) => {
          if (started) {
            if (nativeZoomGenRef.current === gen) {
              setNativeZooming(true);
            }
          } else {
            // Non-PNG fallback (e.g. replaced with JPEG/WebP): smooth JS zoom
            const precise = isPreciseWheelEvent(e.deltaY, e.deltaMode);
            setZoom((prev) => {
              const rawNext = precise
                ? prev * (1.0 + Math.max(-0.02, Math.min(0.02, (-e.deltaY) * 0.001)))
                : e.deltaY < 0
                  ? prev * 1.035
                  : prev / 1.035;
              const next = Math.max(0.25, Math.min(2.5, Number(rawNext.toFixed(4))));
              flashHud(`${Math.round(next * 100)}%`);
              return next;
            });
          }
        });
        return;
      }
      const precise = isPreciseWheelEvent(e.deltaY, e.deltaMode);
      if (miniMode) setMiniMode(false);
      setZoom((prev) => {
        const rawNext = precise
          ? prev * (1.0 + Math.max(-0.02, Math.min(0.02, (-e.deltaY) * 0.001)))
          : e.deltaY < 0
            ? prev * 1.035
            : prev / 1.035;
        const next = Math.max(0.25, Math.min(2.5, Number(rawNext.toFixed(4))));
        flashHud(`${Math.round(next * 100)}%`);
        return next;
      });
    }
  };

  const activeSrc = transformedUrl || imgUrl;

  return (
    <div
      onWheel={handlePinWheel}
      style={{
        position: 'fixed',
        inset: 0,
        display: 'flex',
        flexDirection: 'column',
        alignItems: inlineEdit ? 'center' : 'flex-start',
        justifyContent: 'flex-start',
        padding: PIN_SHADOW_PAD,
        background: 'transparent',
        overflow: 'visible',
      }}
      onContextMenu={(e) => {
        e.preventDefault();
        setMenuPos({ x: e.clientX, y: e.clientY });
      }}
    >
      {/* Exact-Size Pin Image Surface (zero outer DWM box; CSS shadow hugs strictly the image itself) */}
      <div
        ref={pinBoxRef}
        data-testid="pin-image-surface"
        onMouseDown={(e) => {
          if ((e.target as HTMLElement).closest('[data-pin-ui]')) return;
          if (e.button !== 0) return;
          if (inlineEdit && activeTool) {
            const rect = e.currentTarget.getBoundingClientRect();
            beginPinAnnotate(e.clientX - rect.left, e.clientY - rect.top);
            return;
          }
          if (inlineEdit && !activeTool) {
            const rect = e.currentTarget.getBoundingClientRect();
            const lx = e.clientX - rect.left;
            const ly = e.clientY - rect.top;
            const hit = [...annotations].reverse().find((a) => hitTestAnnotation(a, lx, ly, 8));
            if (hit) {
              setSelectedAnnId(hit.id);
              return;
            }
            setSelectedAnnId(null);
          }
          if (!inlineEdit) {
            // Detect double-click reliably on Windows WebView2 (startDragging on mouseDown previously swallowed 2nd click!)
            const now = Date.now();
            const prev = lastClickRef.current;
            const isDouble =
              e.detail >= 2 ||
              (prev !== null &&
                now - prev.t <= 380 &&
                Math.hypot(e.screenX - prev.x, e.screenY - prev.y) <= 8);
            if (isDouble) {
              lastClickRef.current = null;
              windowDragRef.current = null;
              if (e.shiftKey) applyMiniMode(!miniMode);
              else void safeInvoke('close_pin_window', { label });
              return;
            }
            lastClickRef.current = { t: now, x: e.screenX, y: e.screenY };
          }
          // Arm native window drag only once cursor moves >= 5px so single/double clicks never get eaten!
          windowDragRef.current = { sx: e.screenX, sy: e.screenY, dragging: false };
        }}
        onMouseMove={(e) => {
          if (inlineEdit && activeTool === 'eraser') {
            if ((e.target as HTMLElement).closest('[data-pin-ui]')) {
              setEraserCursorPos(null);
            } else {
              const rect = e.currentTarget.getBoundingClientRect();
              setEraserCursorPos({ x: e.clientX - rect.left, y: e.clientY - rect.top });
            }
          } else if (eraserCursorPos) {
            setEraserCursorPos(null);
          }
          if (windowDragRef.current && !windowDragRef.current.dragging) {
            if ((e.buttons & 1) === 0) {
              windowDragRef.current = null;
            } else if (Math.hypot(e.screenX - windowDragRef.current.sx, e.screenY - windowDragRef.current.sy) >= 5) {
              windowDragRef.current.dragging = true;
              lastClickRef.current = null;
              if (isTauriRuntime()) {
                getCurrentWindow().startDragging().catch(() => {});
              }
            }
          }
          if (!inlineEdit || (!dragOrigin && !movingText)) return;
          const rect = e.currentTarget.getBoundingClientRect();
          movePinAnnotate(e.clientX - rect.left, e.clientY - rect.top, e.shiftKey);
        }}
        onMouseLeave={() => setEraserCursorPos(null)}
        onMouseUp={() => {
          windowDragRef.current = null;
          if (inlineEdit && (dragOrigin || movingText)) endPinAnnotate();
        }}
        onDoubleClick={(e) => {
          if (inlineEdit) return;
          lastClickRef.current = null;
          windowDragRef.current = null;
          if (e.shiftKey) applyMiniMode(!miniMode);
          else void safeInvoke('close_pin_window', { label });
        }}
        style={{
          position: 'relative',
          // In normal viewing mode, lock image box to 100% of HWND inner area so React NEVER resizes
          // out-of-phase with Win32 SetWindowPos — eliminating the 2-frame zoom jitter completely!
          width: isTauriRuntime() && (inlineEdit || needsMenuRoom || miniMode) ? displayW : '100%',
          height: isTauriRuntime() && (inlineEdit || needsMenuRoom || miniMode) ? displayH : '100%',
          opacity: nativeZooming ? 0 : opacity,
          background: activeSrc ? 'transparent' : 'var(--sm-bg-window)',
          border: inlineEdit
            ? '1.8px solid var(--sm-selection)'
            : shadowEnabled
              ? '1px solid var(--sm-pin-rim-border)'
              : 'none',
          borderRadius: miniMode ? 'var(--sm-radius-pill)' : inlineEdit ? 0 : 'var(--sm-radius-pin)',
          boxShadow: shadowEnabled
            ? 'var(--sm-pin-glow-shadow), 0 3px 10px rgba(0, 0, 0, 0.20), 0 1px 3px rgba(0, 0, 0, 0.12)'
            : 'none',
          overflow: 'hidden',
          cursor: inlineEdit
            ? activeTool === 'eraser'
              ? 'none'
              : activeTool === 'text'
                ? 'text'
                : activeTool
                  ? 'crosshair'
                  : 'default'
            : 'default',
          flexShrink: 0,
        }}
      >
        {activeSrc ? (
          <img
            ref={imgRef}
            src={activeSrc}
            alt="pin"
            draggable={false}
            crossOrigin="anonymous"
            onLoad={(e) => {
              const el = e.currentTarget;
              if (!transformedUrl && el.naturalWidth > 0 && el.naturalHeight > 0) {
                setNaturalSize({ w: el.naturalWidth, h: el.naturalHeight });
              }
            }}
            style={{
              width: '100%',
              height: '100%',
              objectFit: miniMode ? 'cover' : 'fill',
              display: 'block',
            }}
          />
        ) : (
          <div style={{ padding: 14, textAlign: 'center', height: '100%', display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center' }}>
            <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--sm-text-primary)' }}>
              {t(lang, '桌面置顶无边框贴图 (Pin)', 'Borderless Desktop Pin')}
            </div>
            <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)', marginTop: 4 }}>
              {t(lang, 'Space 原地标注 · 滚轮缩放 · Alt/Shift+滚轮调透明 · 双击关闭', 'Space Edit · Scroll Zoom · Alt/Shift+Scroll Opacity · DblClick Close')}
            </div>
          </div>
        )}

        {/* Live Dual-Layer Annotation Canvas */}
        <canvas
          ref={canvasRef}
          style={{
            position: 'absolute',
            inset: 0,
            width: '100%',
            height: '100%',
            pointerEvents: 'none',
            zIndex: 12,
          }}
        />

        <EraserRingCursor
          visible={inlineEdit && activeTool === 'eraser' && eraserCursorPos !== null}
          x={eraserCursorPos?.x ?? 0}
          y={eraserCursorPos?.y ?? 0}
          size={eraserSize}
          mode={eraserMode}
        />

        {/* Shared macOS FR-02.3 Secondary-Editing Dashed Selection Frame + Circular Resize Handles */}
        {inlineEdit && (
          <AnnotationSelectionOverlay
            annotation={
              selectedAnnId && selectedAnnId !== editingTextId
                ? annotations.find((a) => a.id === selectedAnnId) ?? null
                : null
            }
            canvasWidth={displayW}
            canvasHeight={displayH}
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
              setActiveTool('text');
              if (ann.fontFamily) setFontFamily(ann.fontFamily);
              if (ann.fontSize) setFontSize(ann.fontSize);
              setTextBold(ann.bold ?? true);
              setTextItalic(ann.italic ?? false);
              setTextUnderline(ann.underline ?? false);
              setAnnColor(ann.color);
              setEditingTextId(ann.id);
              setSelectedAnnId(ann.id);
            }}
          />
        )}

        {/* Interactive In-Place Text Annotations inside Pin (drag-move + double-click re-edit) */}
        {inlineEdit &&
          annotations
            .filter((a) => a.tool === 'text')
            .map((ann) => {
              const isEd = editingTextId === ann.id;
              return (
                <div
                  key={ann.id}
                  data-pin-ui
                  data-sm-wheel-adjust="true"
                  onMouseDown={(e) => {
                    if (isEd && (e.target as HTMLElement).tagName === 'TEXTAREA') return;
                    e.stopPropagation();
                    preMoveRef.current = annotations;
                    setSelectedAnnId(ann.id);
                    setMovingText({ id: ann.id, ox: e.clientX, oy: e.clientY, initX: ann.x, initY: ann.y });
                  }}
                  onDoubleClick={(e) => {
                    e.stopPropagation();
                    setActiveTool('text');
                    if (ann.fontFamily) setFontFamily(ann.fontFamily);
                    if (ann.fontSize) setFontSize(ann.fontSize);
                    setTextBold(ann.bold ?? true);
                    setTextItalic(ann.italic ?? false);
                    setTextUnderline(ann.underline ?? false);
                    setAnnColor(ann.color);
                    setEditingTextId(ann.id);
                    setSelectedAnnId(ann.id);
                  }}
                  style={{
                    position: 'absolute',
                    left: isEd ? ann.x - 7 : ann.x,
                    top: isEd ? ann.y - 4 : ann.y,
                    padding: isEd ? '3px 6px' : '0',
                    border: isEd ? '1px dashed rgba(56,189,248,0.85)' : '0',
                    outline: 'none',
                    borderRadius: 'var(--sm-radius-xs)',
                    opacity: ann.opacity / 100,
                    zIndex: 25,
                    cursor: 'move',
                    pointerEvents: isEd || activeTool === null || activeTool === 'text' ? 'auto' : 'none',
                  }}
                >
                  {isEd ? (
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

        {/* Transient Zoom / Opacity % HUD Pill (unified UI sans font + tabular numerals) */}
        {hudBadge && (
          <div
            className="tabular"
            style={{
              position: 'absolute',
              top: '50%',
              left: '50%',
              transform: 'translate(-50%, -50%)',
              padding: '4px 10px',
              borderRadius: 'var(--sm-radius-pill)',
              background: 'var(--sm-tooltip-bg)',
              border: '0.8px solid rgba(255, 255, 255, 0.14)',
              color: 'var(--sm-tooltip-fg)',
              fontFamily: 'var(--font-sans)',
              fontSize: 12,
              fontWeight: 600,
              pointerEvents: 'none',
              zIndex: 28,
            }}
          >
            {hudBadge}
          </div>
        )}
      </div>

      {/* Inline New Group Prompt Card */}
      {creatingGroup && (
        <div
          data-pin-ui
          className="sm-popover"
          style={{
            position: 'fixed',
            top: '50%',
            left: '50%',
            transform: 'translate(-50%, -50%)',
            width: 240,
            padding: 12,
            display: 'flex',
            flexDirection: 'column',
            gap: 8,
            zIndex: 45,
          }}
        >
          <strong style={{ fontSize: 12 }}>{t(lang, '新建贴图分组', 'New Pin Group')}</strong>
          <input
            autoFocus
            autoComplete="off"
            value={newGroupDraft}
            onChange={(e) => setNewGroupDraft(e.target.value)}
            placeholder={t(lang, '例如：设计对比 / 调试日志', 'e.g. Design Refs')}
            className="sm-input"
            onKeyDown={(e) => {
              if (e.key === 'Enter' && newGroupDraft.trim()) {
                const g = newGroupDraft.trim();
                if (!groups.includes(g)) setGroups((prev) => [...prev, g]);
                setGroupName(g);
                void safeInvoke('update_pin_window', { label, width: null, height: null, alwaysOnTop: null, shadow: null, groupName: g });
                setCreatingGroup(false);
              }
            }}
          />
          <div style={{ display: 'flex', justifyContent: 'flex-end', gap: 6 }}>
            <button type="button" className="sm-secondary-btn" onClick={() => setCreatingGroup(false)}>
              {t(lang, '取消', 'Cancel')}
            </button>
            <button
              type="button"
              className="sm-primary-btn"
              onClick={() => {
                const g = newGroupDraft.trim();
                if (!g) return;
                if (!groups.includes(g)) setGroups((prev) => [...prev, g]);
                setGroupName(g);
                void safeInvoke('update_pin_window', { label, width: null, height: null, alwaysOnTop: null, shadow: null, groupName: g });
                setCreatingGroup(false);
              }}
            >
              {t(lang, '创建', 'Create')}
            </button>
          </div>
        </div>
      )}

      {/* Space Zero-Veil 1:1 Screenshot-3 Double-Layer Floating Annotation Bar (Right-Aligned, Edge-Draggable, Zero Bounce) */}
      {inlineEdit && (
        <div
          data-pin-ui
          data-pin-toolbar
          data-user-dragged={userPinBarOffset ? 'true' : 'false'}
          onMouseDown={(e) => {
            if (e.button !== 0) return;
            const rect = e.currentTarget.getBoundingClientRect();
            const edgePad = 6.5;
            const onEdge =
              e.clientX - rect.left <= edgePad ||
              rect.right - e.clientX <= edgePad ||
              e.clientY - rect.top <= edgePad ||
              rect.bottom - e.clientY <= edgePad;
            const target = e.target as HTMLElement;
            if (!onEdge && target.closest('button, input, textarea, select, [role="button"]')) return;
            e.preventDefault();
            e.stopPropagation();
            const cur = userPinBarOffset ?? { x: 0, y: 0 };
            setPinBarDrag({ ox: e.clientX, oy: e.clientY, ix: cur.x, iy: cur.y });
          }}
          style={{
            marginTop: 8,
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'flex-end',
            gap: 6,
            zIndex: 30,
            transform: userPinBarOffset ? `translate(${userPinBarOffset.x}px, ${userPinBarOffset.y}px)` : undefined,
            cursor: pinBarDrag ? 'grabbing' : 'grab',
          }}
        >
          <div className="sm-floating-bar" data-testid="pin-primary-toolbar">
            {inlineTools.map((tl) => (
              <DarkTooltip key={tl.id} text={tl.label} placement="top">
                <button
                  type="button"
                  aria-label={tl.label}
                  className={`sm-tile-28 ${activeTool === tl.id ? 'is-active' : ''}`}
                  onClick={() => {
                    finishEditingText(true);
                    setSelectedAnnId(null);
                    setActiveTool((cur) => (cur === tl.id ? null : tl.id));
                  }}
                >
                  {tl.glyph ? (
                    <span style={{ fontFamily: 'Georgia, serif', fontSize: 15.5, fontWeight: activeTool === tl.id ? 600 : 400 }}>{tl.glyph}</span>
                  ) : (
                    <SfIcon name={tl.sf!} pt={13} />
                  )}
                </button>
              </DarkTooltip>
            ))}
            <span className="sm-vdiv-18" />
            <button type="button" className={`sm-tile-28 ${undoStack.length === 0 ? 'is-disabled' : ''}`} onClick={handleUndo} disabled={undoStack.length === 0} aria-label={t(lang, '撤销', 'Undo')}>
              <SfIcon name="arrow.uturn.backward" pt={12.5} />
            </button>
            <button type="button" className={`sm-tile-28 ${redoStack.length === 0 ? 'is-disabled' : ''}`} onClick={handleRedo} disabled={redoStack.length === 0} aria-label={t(lang, '重做', 'Redo')}>
              <SfIcon name="arrow.uturn.forward" pt={12.5} />
            </button>
            <button type="button" className={`sm-tile-28 ${annotations.length === 0 ? 'is-disabled' : ''}`} onClick={() => { pushHistory([], 1); setSelectedAnnId(null); setEditingTextId(null); }} disabled={annotations.length === 0} aria-label={t(lang, '清空标注', 'Clear')}>
              <SfIcon name="trash" pt={12.5} />
            </button>
            <span className="sm-vdiv-18" />
            <DarkTooltip text={t(lang, '克隆贴图', 'Clone Pin')} placement="top">
              <button type="button" className="sm-tile-28" onClick={() => void handleClonePin()} aria-label={t(lang, '克隆贴图', 'Clone Pin')}>
                <SfIcon name="pin" pt={12.5} />
              </button>
            </DarkTooltip>
            <DarkTooltip text={t(lang, '长图', 'Scroll Capture')} placement="top">
              <button type="button" className="sm-tile-28" onClick={() => void handlePinScrollCapture()} aria-label={t(lang, '长图', 'Scroll Capture')}>
                <SfIcon name="arrow.up.and.down.text.horizontal" pt={12.5} />
              </button>
            </DarkTooltip>
            <DarkTooltip text={t(lang, '录屏', 'Record Area')} placement="top">
              <button type="button" className="sm-tile-28" onClick={() => void handlePinDirectRecord()} aria-label={t(lang, '录屏', 'Record Area')}>
                <SfIcon name="record.circle" pt={12.5} />
              </button>
            </DarkTooltip>
            <DarkTooltip text="OCR" placement="top">
              <button type="button" className="sm-tile-28" onClick={() => void runPinOcrAi(null, false)} aria-label="OCR">
                <SfIcon name="text.viewfinder" pt={12.5} />
              </button>
            </DarkTooltip>
            <DarkTooltip text={t(lang, '问 AI', 'Ask AI')} placement="top">
              <button type="button" className="sm-tile-28" onClick={() => void runPinOcrAi(t(lang, '请结合截图内容回答问题', 'Analyze this capture'), true)} aria-label={t(lang, '问 AI', 'Ask AI')}>
                <SfIcon name="sparkles" pt={12.5} />
              </button>
            </DarkTooltip>
            <span className="sm-vdiv-18" />
            <DarkTooltip text={t(lang, '取消', 'Cancel')} placement="top">
              <button type="button" className="sm-tile-28" onClick={() => { setAnnotations([]); setUndoStack([]); setRedoStack([]); setActiveTool(null); setSelectedAnnId(null); setEditingTextId(null); setInlineEdit(false); }} aria-label={t(lang, '取消标注', 'Cancel Edit')}>
                <SfIcon name="xmark" pt={12.5} />
              </button>
            </DarkTooltip>
            <span style={{ position: 'relative', display: 'inline-flex' }}>
              <DarkTooltip text={t(lang, '保存', 'Save')} placement="top">
                <button type="button" className="sm-tile-28" onClick={() => setExportOpen((o) => !o)} aria-label={t(lang, '保存贴图', 'Save Pin')}>
                  <CustomIcon name="save_tray" size={14.5} />
                </button>
              </DarkTooltip>
              <UnifiedExportPopover
                open={exportOpen}
                lang={lang}
                defaultDir={defaultDir}
                placement="bottom"
                onClose={() => setExportOpen(false)}
                onExport={async (_fmt, mode) => {
                  setExportOpen(false);
                  await handleExportPin(mode);
                }}
              />
            </span>
            <DarkTooltip text={t(lang, '复制', 'Copy')} placement="top">
              <button type="button" className="sm-tile-28" onClick={() => void handleCopyPin()} aria-label={t(lang, '复制贴图', 'Copy Pin')}>
                <CustomIcon name="copy_squares" size={14.5} />
              </button>
            </DarkTooltip>
            <DarkTooltip text={t(lang, '完成标注', 'Commit')} placement="top">
              <button type="button" className="sm-tile-30-cta" onClick={() => void commitInlineAnnotationsToPin()} aria-label={t(lang, '完成标注', 'Commit')}>
                <SfIcon name="checkmark" pt={13} />
              </button>
            </DarkTooltip>
          </div>
          {activeTool && (
            <div className="sm-prop-bar" data-testid="pin-inline-property-bar">
              {renderInlinePropertyBar()}
            </div>
          )}
        </div>
      )}

      <ContextMenu
        open={menuPos !== null}
        x={menuPos?.x ?? 0}
        y={menuPos?.y ?? 0}
        items={contextItems}
        onClose={() => setMenuPos(null)}
      />
    </div>
  );
};
