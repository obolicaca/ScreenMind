import React, { useEffect, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import {
  compositeImageWithAnnotationsToDataUrl,
  constrainShapeBox,
  hitTestAnnotation,
  nextStepNumber,
  pushAnnotationHistory,
  renderAnnotationsOntoCanvas,
  snapLineEndpoint,
  type AnnotationToolId,
  type VectorAnnotation,
} from '../shared/AnnotationEngine';
import { SfIcon } from '../shared/Icons';
import { t } from '../shared/i18n';
import { ContextMenu, emitToast, type ContextMenuEntry } from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, safeListen } from '../shared/tauriBridge';
import type { AppLanguageId } from '../shared/types';
import { useImeGuard } from '../shared/useImeGuard';
import { SWATCHES_5 } from './SelectionOverlayWindow';

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 06 Desktop Pin (`PinnedImagePanel`):
 * Frameless borderless topmost pin (`r=4px`), real Win32 window resize on zoom/rotate/mini-mode,
 * Alt/Shift+Scroll opacity 25-100%, full 8-tool `Space` zero-veil inline annotation with lossless burn-in,
 * `WS_EX_TRANSPARENT` click-through + accent exit pill, and complete 18-item 5-group context menu.
 */
export const PinWindow: React.FC<{
  lang: AppLanguageId;
  label: string;
  imagePath: string;
  allowSpaceInlineEdit?: boolean;
}> = ({ lang, label, imagePath, allowSpaceInlineEdit = true }) => {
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
  const [menuPos, setMenuPos] = useState<{ x: number; y: number } | null>(null);

  // Full 8-tool Space inline annotation state
  const [inlineEdit, setInlineEdit] = useState(false);
  const [activeTool, setActiveTool] = useState<AnnotationToolId>('shape');
  const [annColor, setAnnColor] = useState('#E30000');
  const [annStroke, setAnnStroke] = useState(4);
  const [annotations, setAnnotations] = useState<VectorAnnotation[]>([]);
  const [draftAnn, setDraftAnn] = useState<VectorAnnotation | null>(null);
  const [dragOrigin, setDragOrigin] = useState<{ x: number; y: number } | null>(null);
  const [undoStack, setUndoStack] = useState<VectorAnnotation[][]>([]);
  const [redoStack, setRedoStack] = useState<VectorAnnotation[][]>([]);
  const [editingTextId, setEditingTextId] = useState<string | null>(null);

  const imgRef = useRef<HTMLImageElement | null>(null);
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const containerRef = useRef<HTMLDivElement | null>(null);
  const ime = useImeGuard();
  const dpr = typeof window !== 'undefined' && window.devicePixelRatio ? window.devicePixelRatio : 1;

  useEffect(() => {
    setCurrentPath(imagePath);
  }, [imagePath]);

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
  }, [currentPath]);

  // Sync real Win32 frameless window geometry whenever zoom / rotation / miniMode changes
  const syncWindowGeometry = (nextZoom: number, nextRot: number, nextMini: boolean, nat = naturalSize) => {
    if (!isTauriRuntime()) return;
    if (nextMini) {
      void safeInvoke('update_pin_window', {
        label,
        width: 68,
        height: 68,
        alwaysOnTop: null,
        shadow: null,
        groupName: null,
      });
      return;
    }
    const swapped = nextRot % 180 !== 0;
    const baseW = (swapped ? nat.h : nat.w) / dpr;
    const baseH = (swapped ? nat.w : nat.h) / dpr;
    const targetW = Math.max(120, Math.min(1800, Math.round(baseW * nextZoom)));
    const targetH = Math.max(80, Math.min(1200, Math.round(baseH * nextZoom)));
    void safeInvoke('update_pin_window', {
      label,
      width: targetW,
      height: targetH,
      alwaysOnTop: null,
      shadow: null,
      groupName: null,
    });
  };

  const applyZoom = (nextZoom: number) => {
    const clamped = Math.max(0.35, Math.min(2.0, Number(nextZoom.toFixed(2))));
    setZoom(clamped);
    syncWindowGeometry(clamped, rotation, miniMode);
  };

  const applyRotation = (delta: number) => {
    const next = (rotation + delta + 360) % 360;
    setRotation(next);
    syncWindowGeometry(zoom, next, miniMode);
  };

  const applyMiniMode = (nextMini: boolean) => {
    setMiniMode(nextMini);
    syncWindowGeometry(zoom, rotation, nextMini);
  };

  const toggleClickThrough = (next?: boolean) => {
    setClickThrough((prev) => {
      const target = next ?? !prev;
      void safeInvoke('set_pin_click_through', { label, enabled: target });
      return target;
    });
  };

  // Render live dual-layer annotation canvas inside PinWindow
  useEffect(() => {
    const canvas = canvasRef.current;
    const box = containerRef.current;
    if (!canvas || !box) return;
    const cw = Math.max(1, Math.round(box.clientWidth * dpr));
    const ch = Math.max(1, Math.round(box.clientHeight * dpr));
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
  }, [annotations, draftAnn, editingTextId, dpr, inlineEdit, zoom, rotation]);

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

  /** Produces a lossless composite PNG dataUrl incorporating all current transforms & inline annotations. */
  const renderCompositeDataUrl = (): string | null => {
    const img = imgRef.current;
    const box = containerRef.current;
    if (!img || !img.complete || img.naturalWidth <= 0) return null;
    const hasChanges = rotation !== 0 || flipH || flipV || grayscale || annotations.length > 0;
    if (!hasChanges) return null;
    return compositeImageWithAnnotationsToDataUrl(
      img,
      { sx: 0, sy: 0, sw: img.naturalWidth, sh: img.naturalHeight },
      box?.clientWidth || img.naturalWidth / dpr,
      box?.clientHeight || img.naturalHeight / dpr,
      annotations,
      { rotation, flipH, flipV, grayscale },
    );
  };

  /** Burns current transforms & inline annotations into a persisted temp PNG path. */
  const ensureLatestImagePath = async (): Promise<{ path: string; pngDataUrl: string | null }> => {
    setEditingTextId(null);
    const dataUrl = renderCompositeDataUrl();
    if (dataUrl) {
      const saved = await safeInvoke<string>('save_base64_png_temp', { pngBase64: dataUrl });
      if (saved) return { path: saved, pngDataUrl: dataUrl };
    }
    return { path: currentPath, pngDataUrl: dataUrl };
  };

  const commitInlineAnnotationsToPin = async () => {
    setEditingTextId(null);
    if (annotations.length > 0 || rotation !== 0 || flipH || flipV || grayscale) {
      const { path } = await ensureLatestImagePath();
      if (path && path !== currentPath) {
        setCurrentPath(path);
        setAnnotations([]);
        setUndoStack([]);
        setRedoStack([]);
        setRotation(0);
        setFlipH(false);
        setFlipV(false);
        setGrayscale(false);
      }
    }
    setInlineEdit(false);
  };

  const handleCopyPin = async () => {
    const { path } = await ensureLatestImagePath();
    if (!path) return;
    await safeInvoke('ingest_capture_to_clipboard', {
      imagePath: path,
      ocrText: null,
      copyImageToSystem: true,
    });
    emitToast(t(lang, '已复制贴图位图至剪贴板', 'Copied pin bitmap to clipboard'));
  };

  const handleExportPin = async (mode: 'quick' | 'save_as') => {
    const { path, pngDataUrl } = await ensureLatestImagePath();
    if (!path && !pngDataUrl) return;
    const saved = await safeInvoke<string | null>('export_payload', {
      req: {
        category: 'screenshot',
        format: 'png',
        mode,
        sourcePath: pngDataUrl ? null : path,
        textContent: null,
        pngBase64: pngDataUrl,
        suggestedName: null,
      },
    });
    if (saved) {
      setLastSavedPath(saved);
      emitToast(t(lang, `已保存贴图至 ${saved}`, `Saved pin to ${saved}`));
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
    setRotation(0);
    setFlipH(false);
    setFlipV(false);
    setGrayscale(false);
    setZoom(1.0);
    const dims = await safeInvoke<[number, number]>('get_image_dimensions', { path: picked });
    if (dims && dims[0] > 0 && dims[1] > 0) {
      setNaturalSize({ w: dims[0], h: dims[1] });
      syncWindowGeometry(1.0, 0, false, { w: dims[0], h: dims[1] });
    }
    emitToast(t(lang, '已替换贴图图片', 'Replaced pin image'));
  };

  const runPinOcrAi = async (prompt: string | null, focusAi: boolean) => {
    const { path } = await ensureLatestImagePath();
    const ocr = path ? await safeInvoke<{ text: string }>('run_ocr_on_file', { path }) : null;
    await safeInvoke('expand_active_ai_to_split', {
      payload: { imagePath: path || null, ocrText: ocr?.text || '', prompt, messages: [], focusAi },
    });
  };

  useEffect(() => {
    let unlisten: (() => void) | undefined;
    safeListen<boolean>('screenmind://pin-click-through-changed', (enabled) => {
      setClickThrough(enabled);
    }).then((fn) => {
      unlisten = fn;
    });
    return () => {
      if (unlisten) unlisten();
    };
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (editingTextId) {
        if (e.key === 'Escape') {
          e.preventDefault();
          setEditingTextId(null);
        }
        return;
      }
      if (e.code === 'Space' && allowSpaceInlineEdit) {
        e.preventDefault();
        if (inlineEdit) {
          void commitInlineAnnotationsToPin();
        } else {
          setInlineEdit(true);
        }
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
      } else if (e.key === 'Escape' && inlineEdit) {
        e.preventDefault();
        setInlineEdit(false);
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [label, inlineEdit, editingTextId, allowSpaceInlineEdit, annotations, undoStack, redoStack, currentPath, rotation, flipH, flipV, grayscale]);

  const imgUrl = currentPath && isTauriRuntime() ? convertFileSrc(currentPath) : null;

  const beginPinAnnotate = (lx: number, ly: number) => {
    if (activeTool === 'eraser') {
      const hitIdx = [...annotations].reverse().findIndex((a) => hitTestAnnotation(a, lx, ly, 10));
      if (hitIdx >= 0) {
        const idx = annotations.length - 1 - hitIdx;
        pushHistory(annotations.filter((_, i) => i !== idx));
      }
      return;
    }
    if (activeTool === 'text') {
      const id = `pann-${Date.now()}`;
      pushHistory([
        ...annotations,
        { id, tool: 'text', x: lx, y: ly, w: 140, h: 28, color: annColor, strokeWidth: annStroke, opacity: 100, text: '', fontSize: 16, bold: true },
      ]);
      setEditingTextId(id);
      return;
    }
    if (activeTool === 'stepCounter') {
      const id = `pann-${Date.now()}`;
      pushHistory([
        ...annotations,
        { id, tool: 'stepCounter', x: lx, y: ly, w: 26, h: 26, color: annColor, strokeWidth: annStroke, opacity: 100, stepNum: nextStepNumber(annotations), stepSize: 'M' },
      ]);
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
        opacity: activeTool === 'highlighter' ? 40 : 100,
      });
    } else if (activeTool === 'lineArrow') {
      setDraftAnn({ id, tool: 'lineArrow', x: lx, y: ly, x2: lx, y2: ly, w: 0, h: 0, color: annColor, strokeWidth: annStroke, opacity: 100, lineKind: 'arrow' });
    } else if (activeTool === 'gaussianBlur') {
      setDraftAnn({ id, tool: 'gaussianBlur', x: lx, y: ly, w: 0, h: 0, color: annColor, strokeWidth: annStroke, opacity: 100, blurRadius: 16, blurShape: 'rect', maskStyle: 'frosted_gaussian' });
    } else {
      setDraftAnn({ id, tool: 'shape', x: lx, y: ly, w: 0, h: 0, color: annColor, strokeWidth: annStroke, opacity: 100, shapeKind: 'rect', shapeFill: 'outline' });
    }
  };

  const movePinAnnotate = (lx: number, ly: number, shiftKey: boolean) => {
    if (!dragOrigin || !draftAnn) return;
    if (draftAnn.tool === 'pen' || draftAnn.tool === 'highlighter') {
      setDraftAnn({ ...draftAnn, points: [...(draftAnn.points || []), { x: lx, y: ly }] });
    } else if (draftAnn.tool === 'lineArrow') {
      const end = snapLineEndpoint(dragOrigin.x, dragOrigin.y, lx, ly, shiftKey);
      setDraftAnn({ ...draftAnn, x2: end.x, y2: end.y, w: end.x - dragOrigin.x, h: end.y - dragOrigin.y });
    } else if (draftAnn.tool === 'shape' || draftAnn.tool === 'gaussianBlur') {
      setDraftAnn({ ...draftAnn, ...constrainShapeBox(dragOrigin.x, dragOrigin.y, lx, ly, shiftKey) });
    }
  };

  const endPinAnnotate = () => {
    if (draftAnn) {
      pushHistory([...annotations, draftAnn]);
      setDraftAnn(null);
    }
    setDragOrigin(null);
  };

  const dimsLabel = `${naturalSize.w} × ${naturalSize.h} (${Math.round(zoom * 100)}%)`;

  // Full 18-Item 5-Group Pin Context Menu — 100% REAL BACKEND ACTIONS
  const contextItems: ContextMenuEntry[] = [
    // Group 1: Copy / Save / Save As / OCR-AI
    {
      id: 'copy',
      label: t(lang, '复制', 'Copy'),
      shortcut: 'Ctrl+C',
      onSelect: () => void handleCopyPin(),
    },
    {
      id: 'save',
      label: t(lang, '保存', 'Save'),
      shortcut: 'Ctrl+S',
      onSelect: () => void handleExportPin('quick'),
    },
    {
      id: 'save-as',
      label: t(lang, '另存为…', 'Save As…'),
      shortcut: 'Ctrl+Shift+S',
      onSelect: () => void handleExportPin('save_as'),
    },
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
    // Group 2: Annotate / Shadow / Always on Top / Click-Through
    {
      id: 'toolbar',
      label: t(lang, '标注工具条', 'Annotation Toolbar'),
      shortcut: 'Space',
      checked: inlineEdit,
      onSelect: () => (inlineEdit ? void commitInlineAnnotationsToPin() : setInlineEdit(true)),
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
    // Group 3: Cascading Zoom / Opacity / Transform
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
      children: [1.0, 0.85, 0.7, 0.5, 0.35].map((op) => ({
        id: `op-${op}`,
        label: `${Math.round(op * 100)}%`,
        checked: Math.abs(opacity - op) < 0.04,
        onSelect: () => setOpacity(op),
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
            applyZoom(1.0);
          },
        },
      ],
    },
    { type: 'sep' },
    // Group 4: New from Clipboard / Replace / Group / Reveal in Explorer
    {
      id: 'new-from-clip',
      label: t(lang, '剪贴板新建贴图', 'New Pin from Clipboard'),
      shortcut: 'Ctrl+V',
      onSelect: () => void handleNewFromClipboard(),
    },
    {
      id: 'replace-image',
      label: t(lang, '替换图片…', 'Replace Image…'),
      onSelect: () => void handleReplaceImage(),
    },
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
          id: 'grp-hide',
          label: t(lang, `隐藏「${groupName}」整组`, `Hide "${groupName}" Group`),
          onSelect: () => void safeInvoke('set_pin_group_visibility', { groupName, visible: false }),
        },
        {
          id: 'grp-mini',
          label: t(lang, '迷你圆标模式', 'Mini Thumbnail Mode'),
          shortcut: 'Shift+双击',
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
    // Group 5: Close / Destroy / Dimensions Info
    {
      id: 'close',
      label: t(lang, '关闭 (双击)', 'Close (Double-Click)'),
      onSelect: () => void safeInvoke('close_pin_window', { label }),
    },
    {
      id: 'destroy',
      label: t(lang, '销毁', 'Destroy'),
      shortcut: 'Ctrl+Shift+W',
      danger: true,
      onSelect: () => void safeInvoke('close_pin_window', { label }),
    },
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

  return (
    <div
      ref={containerRef}
      onMouseDown={(e) => {
        if ((e.target as HTMLElement).closest('[data-pin-ui]')) return;
        if (inlineEdit && e.button === 0) {
          const rect = e.currentTarget.getBoundingClientRect();
          beginPinAnnotate(e.clientX - rect.left, e.clientY - rect.top);
          return;
        }
        if (e.button === 0 && isTauriRuntime()) {
          getCurrentWindow().startDragging().catch(() => {});
        }
      }}
      onMouseMove={(e) => {
        if (!inlineEdit || !dragOrigin) return;
        const rect = e.currentTarget.getBoundingClientRect();
        movePinAnnotate(e.clientX - rect.left, e.clientY - rect.top, e.shiftKey);
      }}
      onMouseUp={() => {
        if (inlineEdit && dragOrigin) endPinAnnotate();
      }}
      onContextMenu={(e) => {
        e.preventDefault();
        setMenuPos({ x: e.clientX, y: e.clientY });
      }}
      onDoubleClick={(e) => {
        if (inlineEdit) return;
        if (e.shiftKey) applyMiniMode(!miniMode);
        else void safeInvoke('close_pin_window', { label });
      }}
      onWheel={(e) => {
        if (inlineEdit) {
          setAnnStroke((w) => Math.max(1, Math.min(20, w + (e.deltaY < 0 ? 1 : -1))));
          return;
        }
        if (e.altKey || e.shiftKey) {
          setOpacity((o) => Math.max(0.25, Math.min(1, o + (e.deltaY < 0 ? 0.05 : -0.05))));
        } else {
          applyZoom(zoom + (e.deltaY < 0 ? 0.08 : -0.08));
        }
      }}
      style={{
        position: 'fixed',
        inset: 0,
        display: 'flex',
        flexDirection: 'column',
        alignItems: 'center',
        justifyContent: 'center',
        opacity,
        background: imgUrl ? 'transparent' : 'var(--sm-bg-window)',
        border: inlineEdit ? '2.5px solid var(--sm-accent)' : '1px solid var(--sm-border-strong)',
        borderRadius: miniMode ? 999 : 4,
        boxShadow: inlineEdit
          ? '0 0 0 3px var(--sm-accent-soft), 0 16px 36px rgba(0, 0, 0, 0.45)'
          : shadowEnabled
            ? '0 16px 36px rgba(0, 0, 0, 0.45)'
            : 'none',
        overflow: 'hidden',
        cursor: inlineEdit ? 'crosshair' : 'move',
      }}
    >
      {clickThrough && (
        <button
          data-pin-ui
          type="button"
          onClick={() => toggleClickThrough(false)}
          style={{
            position: 'fixed',
            top: 7,
            right: 7,
            padding: '4px 9px',
            borderRadius: 999,
            border: 0,
            background: 'color-mix(in srgb, var(--sm-accent) 94%, transparent)',
            color: 'var(--sm-accent-fg)',
            fontSize: 10.5,
            fontWeight: 500,
            display: 'inline-flex',
            alignItems: 'center',
            gap: 4,
            cursor: 'pointer',
            zIndex: 20,
          }}
        >
          <SfIcon name="cursorarrow.click" pt={10} /> {t(lang, '退出穿透', 'Exit Pass-Through')}
        </button>
      )}

      {imgUrl ? (
        <img
          ref={imgRef}
          src={imgUrl}
          alt="pin"
          draggable={false}
          crossOrigin="anonymous"
          onLoad={(e) => {
            const el = e.currentTarget;
            if (el.naturalWidth > 0 && el.naturalHeight > 0) {
              setNaturalSize({ w: el.naturalWidth, h: el.naturalHeight });
            }
          }}
          style={{
            width: '100%',
            height: '100%',
            objectFit: miniMode ? 'cover' : 'contain',
            transform: `rotate(${rotation}deg) scaleX(${flipH ? -1 : 1}) scaleY(${flipV ? -1 : 1})`,
            filter: grayscale ? 'grayscale(1)' : 'none',
            transition: 'transform 80ms linear',
          }}
        />
      ) : (
        <div style={{ padding: 14, textAlign: 'center' }}>
          <div style={{ fontSize: 12, fontWeight: 600, color: 'var(--sm-text-primary)' }}>
            {t(lang, '桌面置顶无边框贴图 (Pin)', 'Borderless Desktop Pin')}
          </div>
          <div style={{ fontSize: 10.5, color: 'var(--sm-text-secondary)', marginTop: 4 }}>
            {t(lang, 'Space 原地标注 · 滚轮缩放 · Alt/Shift+滚轮调透明 · 双击关闭', 'Space Edit · Scroll Zoom · Alt/Shift+Scroll Opacity · DblClick Close')}
          </div>
        </div>
      )}

      {/* Live Dual-Layer Annotation Canvas for Space Zero-Veil Inline Editing */}
      <canvas
        ref={canvasRef}
        style={{
          position: 'fixed',
          inset: 0,
          width: '100%',
          height: '100%',
          pointerEvents: 'none',
          zIndex: 12,
        }}
      />

      {/* Inline Text Editor inside Pin */}
      {inlineEdit &&
        annotations
          .filter((a) => a.tool === 'text' && editingTextId === a.id)
          .map((ann) => (
            <textarea
              key={ann.id}
              data-pin-ui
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
                position: 'fixed',
                left: ann.x,
                top: ann.y,
                background: 'transparent',
                border: '1px dashed var(--sm-accent)',
                borderRadius: 4,
                outline: 'none',
                color: ann.color,
                fontSize: ann.fontSize || 16,
                fontWeight: 700,
                minWidth: 110,
                zIndex: 25,
              }}
            />
          ))}

      {/* Space Zero-Veil Full 8-Tool Shadowless Inline Annotation Bar */}
      {inlineEdit && (
        <div
          data-pin-ui
          style={{
            position: 'fixed',
            bottom: 8,
            left: '50%',
            transform: 'translateX(-50%)',
            display: 'flex',
            flexDirection: 'column',
            alignItems: 'center',
            gap: 5,
            zIndex: 30,
          }}
        >
          <div className="sm-floating-bar">
            {inlineTools.map((tl) => (
              <button
                key={tl.id}
                type="button"
                aria-label={tl.label}
                className={`sm-tile-28 ${activeTool === tl.id ? 'is-active' : ''}`}
                onClick={() => setActiveTool(tl.id)}
              >
                {tl.glyph ? (
                  <span style={{ fontFamily: 'Georgia, serif', fontSize: 15, fontWeight: activeTool === tl.id ? 600 : 400 }}>{tl.glyph}</span>
                ) : (
                  <SfIcon name={tl.sf!} pt={13} />
                )}
              </button>
            ))}
            <span className="sm-vdiv-18" />
            <button type="button" className={`sm-tile-28 ${undoStack.length === 0 ? 'is-disabled' : ''}`} onClick={handleUndo} disabled={undoStack.length === 0} aria-label="Undo">
              <SfIcon name="arrow.uturn.backward" pt={12} />
            </button>
            <button type="button" className={`sm-tile-28 ${redoStack.length === 0 ? 'is-disabled' : ''}`} onClick={handleRedo} disabled={redoStack.length === 0} aria-label="Redo">
              <SfIcon name="arrow.uturn.forward" pt={12} />
            </button>
            <span className="sm-vdiv-18" />
            <div style={{ display: 'inline-flex', alignItems: 'center', gap: 4, padding: '0 4px' }}>
              {SWATCHES_5.map((c) => (
                <button
                  key={c}
                  type="button"
                  aria-label={`Pin color ${c}`}
                  onClick={() => setAnnColor(c)}
                  style={{
                    width: 13,
                    height: 13,
                    borderRadius: '50%',
                    background: c,
                    border: annColor === c ? '2px solid var(--sm-accent)' : '1px solid rgba(255,255,255,0.4)',
                    padding: 0,
                    cursor: 'pointer',
                  }}
                />
              ))}
            </div>
            <span className="sm-vdiv-18" />
            <button type="button" className="sm-tile-28" onClick={() => applyRotation(90)} aria-label="Rotate">
              <SfIcon name="rotate.right" pt={12.5} />
            </button>
            <button type="button" className="sm-tile-28" onClick={() => toggleClickThrough()} aria-label="Click-through">
              <SfIcon name="cursorarrow.click" pt={12.5} />
            </button>
            <button type="button" className="sm-tile-30-cta" onClick={() => void commitInlineAnnotationsToPin()} aria-label={t(lang, '完成标注', 'Commit')}>
              <SfIcon name="checkmark" pt={12.5} />
            </button>
          </div>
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
