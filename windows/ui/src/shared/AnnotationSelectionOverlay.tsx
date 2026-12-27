import React, { useEffect, useRef } from 'react';
import {
  getAnnotationBounds,
  getAnnotationHandles,
  resizeAnnotationByHandle,
  translateAnnotation,
  type AnnHandleId,
  type VectorAnnotation,
} from './AnnotationEngine';

interface AnnotationSelectionOverlayProps {
  annotation: VectorAnnotation | null;
  /** Logical canvas bounds so moved/resized annotations stay inside the canvas. */
  canvasWidth: number;
  canvasHeight: number;
  /** Optional zoom/scale divisor from client px to annotation logical px (default 1). */
  coordScale?: number;
  /** Called continuously during move/resize drag to update live canvas rendering. */
  onPreviewUpdate: (next: VectorAnnotation) => void;
  /** Called once on mouseup when the annotation actually changed, providing the pre-drag snapshot for undo. */
  onCommitTransform: (before: VectorAnnotation, after: VectorAnnotation) => void;
  /** Optional double-click handler for re-editing committed text annotations. */
  onDoubleClickText?: (ann: VectorAnnotation) => void;
}

/**
 * Shared macOS FR-02.3 secondary-editing overlay:
 * - Accent dashed bounding box (`1.2px dashed`, `3px` outward padding) around the active annotation
 * - White-filled accent-stroked circular resize handles (`8×8px` visual, `14×14px` hit target):
 *   - 8 handles (4 corners + 4 edge midpoints) for shapes, blur/mosaic, pen & highlighter
 *   - 2 endpoint handles (`lineStart`, `lineEnd`) for lines & arrows
 * - Dragging the dashed border or body translates the annotation; dragging any handle resizes it live.
 * - Pure DOM overlay: NEVER burned into exported PNGs.
 */
export const AnnotationSelectionOverlay: React.FC<AnnotationSelectionOverlayProps> = ({
  annotation,
  canvasWidth,
  canvasHeight,
  coordScale = 1,
  onPreviewUpdate,
  onCommitTransform,
  onDoubleClickText,
}) => {
  const dragRef = useRef<{
    kind: 'move' | 'resize';
    handle?: AnnHandleId;
    startClientX: number;
    startClientY: number;
    initial: VectorAnnotation;
    latest: VectorAnnotation;
    moved: boolean;
  } | null>(null);

  const callbacksRef = useRef({ onPreviewUpdate, onCommitTransform });
  callbacksRef.current = { onPreviewUpdate, onCommitTransform };

  useEffect(() => {
    const onMove = (e: MouseEvent) => {
      const d = dragRef.current;
      if (!d) return;
      const scale = coordScale > 0 ? coordScale : 1;
      const dx = (e.clientX - d.startClientX) / scale;
      const dy = (e.clientY - d.startClientY) / scale;
      if (!d.moved && Math.hypot(dx, dy) < 1.5) return;
      d.moved = true;

      let next: VectorAnnotation;
      if (d.kind === 'move') {
        next = translateAnnotation(d.initial, dx, dy, canvasWidth, canvasHeight);
      } else {
        const handles = getAnnotationHandles(d.initial);
        const hSpec = handles.find((h) => h.id === d.handle);
        const baseX = hSpec ? hSpec.x : d.initial.x;
        const baseY = hSpec ? hSpec.y : d.initial.y;
        const targetX = Math.max(0, Math.min(canvasWidth, baseX + dx));
        const targetY = Math.max(0, Math.min(canvasHeight, baseY + dy));
        next = resizeAnnotationByHandle(d.initial, d.handle!, targetX, targetY, e.shiftKey);
      }
      d.latest = next;
      callbacksRef.current.onPreviewUpdate(next);
    };

    const onUp = () => {
      const d = dragRef.current;
      if (!d) return;
      dragRef.current = null;
      if (d.moved) {
        callbacksRef.current.onCommitTransform(d.initial, d.latest);
      }
    };

    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [canvasWidth, canvasHeight, coordScale]);

  if (!annotation || annotation.tool === 'eraserStroke') return null;

  const box = getAnnotationBounds(annotation);
  const handles = getAnnotationHandles(annotation);
  const pad = 3;
  const boxLeft = box.x - pad;
  const boxTop = box.y - pad;
  const boxW = Math.max(12, box.w + pad * 2);
  const boxH = Math.max(12, box.h + pad * 2);

  const startMove = (e: React.MouseEvent) => {
    if (e.button !== 0) return;
    e.stopPropagation();
    e.preventDefault();
    dragRef.current = {
      kind: 'move',
      startClientX: e.clientX,
      startClientY: e.clientY,
      initial: annotation,
      latest: annotation,
      moved: false,
    };
  };

  const startResize = (handle: AnnHandleId, e: React.MouseEvent) => {
    if (e.button !== 0) return;
    e.stopPropagation();
    e.preventDefault();
    dragRef.current = {
      kind: 'resize',
      handle,
      startClientX: e.clientX,
      startClientY: e.clientY,
      initial: annotation,
      latest: annotation,
      moved: false,
    };
  };

  return (
    <>
      {/* Accent Dashed Bounding Box (macOS FR-02.3: 1.2px dashed, 3px outward inset, move on border & body) */}
      <div
        data-sm-toolbar
        data-pin-ui
        data-sm-wheel-adjust="true"
        data-testid="annotation-selection-box"
        onMouseDown={startMove}
        onDoubleClick={(e) => {
          if (annotation.tool === 'text' && onDoubleClickText) {
            e.stopPropagation();
            onDoubleClickText(annotation);
          }
        }}
        style={{
          position: 'absolute',
          left: boxLeft,
          top: boxTop,
          width: boxW,
          height: boxH,
          border: '1.2px dashed var(--sm-accent)',
          boxSizing: 'border-box',
          cursor: 'move',
          zIndex: 22,
          pointerEvents: 'auto',
          background: 'transparent',
        }}
      >
        {/* 8px-wide invisible grab strips on all 4 edges so hovering right along the dashed border is effortless */}
        <span onMouseDown={startMove} style={{ position: 'absolute', left: -4, right: -4, top: -4, height: 8, cursor: 'move' }} />
        <span onMouseDown={startMove} style={{ position: 'absolute', left: -4, right: -4, bottom: -4, height: 8, cursor: 'move' }} />
        <span onMouseDown={startMove} style={{ position: 'absolute', top: -4, bottom: -4, left: -4, width: 8, cursor: 'move' }} />
        <span onMouseDown={startMove} style={{ position: 'absolute', top: -4, bottom: -4, right: -4, width: 8, cursor: 'move' }} />
      </div>

      {/* Circular White-Fill Accent-Stroke Resize / Endpoint Handles (8×8px visual, 14×14px grab target) */}
      {handles.map((h) => (
        <span
          key={h.id}
          data-sm-toolbar
          data-pin-ui
          data-sm-wheel-adjust="true"
          data-testid={`annotation-handle-${h.id}`}
          onMouseDown={(e) => startResize(h.id, e)}
          style={{
            position: 'absolute',
            left: h.x - 7,
            top: h.y - 7,
            width: 14,
            height: 14,
            display: 'inline-flex',
            alignItems: 'center',
            justifyContent: 'center',
            cursor: h.cursor,
            zIndex: 26,
            pointerEvents: 'auto',
          }}
        >
          <span
            style={{
              width: 8,
              height: 8,
              borderRadius: '50%',
              background: '#FFFFFF',
              border: '1.5px solid var(--sm-accent)',
              boxShadow: '0 0.5px 2px rgba(0,0,0,0.28)',
              boxSizing: 'border-box',
              pointerEvents: 'none',
            }}
          />
        </span>
      ))}
    </>
  );
};

export interface EraserRingCursorProps {
  visible: boolean;
  x: number;
  y: number;
  size: number;
  mode: 'partial' | 'whole';
}

/**
 * macOS `AnnotationCanvasInteractor.drawEraserRingCursor` 1:1 circular eraser ring:
 * - Scales smoothly in real time to `size` (including beyond Win32 32px cursor limits)
 * - Outer white halo + obsidian ink inner ring (`solid` for partial erase, `dashed` for whole-object erase)
 * - Strictly `pointerEvents: 'none'` and pure DOM overlay (never burned into exported PNGs)
 */
export const EraserRingCursor: React.FC<EraserRingCursorProps> = ({
  visible,
  x,
  y,
  size,
  mode,
}) => {
  if (!visible) return null;
  const diameter = Math.max(10, Math.min(72, Math.round(size)));
  const radius = diameter / 2;
  return (
    <span
      data-testid="eraser-ring-cursor"
      data-eraser-mode={mode}
      data-eraser-size={diameter}
      aria-hidden="true"
      style={{
        position: 'absolute',
        left: x - radius,
        top: y - radius,
        width: diameter,
        height: diameter,
        borderRadius: '50%',
        border: mode === 'whole' ? '1.5px dashed #1D1D1F' : '1.5px solid #1D1D1F',
        boxShadow: '0 0 0 1.4px rgba(255, 255, 255, 0.86), inset 0 0 0 1px rgba(255, 255, 255, 0.45)',
        background: 'rgba(255, 255, 255, 0.12)',
        boxSizing: 'border-box',
        pointerEvents: 'none',
        zIndex: 42,
      }}
    />
  );
};
