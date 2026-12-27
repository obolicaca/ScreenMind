/**
 * Shared 8-tool vector annotation model, hit-testing, geometry snapping,
 * trackpad wheel stepper, local 11x11 pixel loupe sampler, and lossless
 * dual-layer composite PNG renderer shared by SelectionOverlayWindow,
 * PinWindow (Space inline annotation), and CaptureWorkbenchWindow (LongImageStudio).
 */

export type AnnotationToolId =
  | 'shape'
  | 'lineArrow'
  | 'pen'
  | 'highlighter'
  | 'gaussianBlur'
  | 'stepCounter'
  | 'text'
  | 'eraser';

export type ShapeKind = 'rect' | 'rounded' | 'oval';
export type ShapeFill = 'outline' | 'dashed' | 'solid';
export type LineKind = 'arrow' | 'dashedArrow' | 'line' | 'dashedLine' | 'biArrow';
export type BlurMaskStyle = 'frosted_gaussian' | 'pixel_mosaic';

export type AnnHandleId =
  | 'nw'
  | 'n'
  | 'ne'
  | 'e'
  | 'se'
  | 's'
  | 'sw'
  | 'w'
  | 'lineStart'
  | 'lineEnd';

export interface AnnBox {
  x: number;
  y: number;
  w: number;
  h: number;
}

export interface AnnHandleSpec {
  id: AnnHandleId;
  x: number;
  y: number;
  cursor: string;
}

export interface VecPoint {
  x: number;
  y: number;
}

export interface VectorAnnotation {
  id: string;
  tool: AnnotationToolId | 'eraserStroke';
  /** Bounding/start coordinates in canvas logical space (origin = top-left of selection/image). */
  x: number;
  y: number;
  w: number;
  h: number;
  /** End point for lineArrow. */
  x2?: number;
  y2?: number;
  /** Freehand points for pen / highlighter / partial eraserStroke. */
  points?: VecPoint[];
  color: string;
  strokeWidth: number;
  opacity: number; // 0..100
  shapeKind?: ShapeKind;
  shapeFill?: ShapeFill;
  lineKind?: LineKind;
  blurRadius?: number;
  blurShape?: 'rect' | 'oval';
  maskStyle?: BlurMaskStyle;
  stepNum?: number;
  stepSize?: 'S' | 'M' | 'L';
  text?: string;
  fontFamily?: string;
  fontSize?: number;
  bold?: boolean;
  italic?: boolean;
  underline?: boolean;
  eraserSize?: number;
}

export interface ImageTransformSpec {
  rotation?: number; // 0, 90, 180, 270
  flipH?: boolean;
  flipV?: boolean;
  grayscale?: boolean;
}

export const ANNOTATION_HISTORY_LIMIT = 60;

export type ScrollWheelAction = 'passThrough' | 'adjustAnnotation' | 'zoomCanvas';

export interface ScrollWheelRouteInput {
  isOverPassthroughRegion: boolean;
  ctrlPressed: boolean;
  hasActiveAnnotationTool: boolean;
  hasSelectedAnnotation: boolean;
  supportsCanvasZoom: boolean;
}

/**
 * Stateless 4-level priority scroll-wheel router (1:1 parity with macOS `ScrollWheelRouter`):
 * 1. Passthrough region (popovers, menus, titlebar, sidebar, bottom bar, floating capsules) -> `passThrough`
 * 2. `Ctrl + Wheel` (Windows equivalent of `Cmd + Wheel`) when `supportsCanvasZoom` -> `zoomCanvas`
 * 3. Active annotation tool OR selected annotation -> `adjustAnnotation`
 * 4. Browse fallback -> `zoomCanvas` if supported, else `passThrough`.
 */
export const ScrollWheelRouter = {
  route(input: ScrollWheelRouteInput): ScrollWheelAction {
    if (input.isOverPassthroughRegion) return 'passThrough';
    if (input.ctrlPressed && input.supportsCanvasZoom) return 'zoomCanvas';
    if (input.hasActiveAnnotationTool || input.hasSelectedAnnotation) return 'adjustAnnotation';
    return input.supportsCanvasZoom ? 'zoomCanvas' : 'passThrough';
  },
};

/**
 * Determines whether a wheel event originated over a UI passthrough zone (open popover/menu,
 * titlebar, sidebar, bottom toolbar, floating property/transform capsules) so window-level
 * zoom/annotation handlers never collide with native scrolling or inline wheel controls.
 */
export function isEventOverWheelPassthrough(target: EventTarget | null): boolean {
  const el = target instanceof Element ? target : null;
  if (el?.closest('[data-sm-wheel-adjust]')) return false;
  if (
    el?.closest(
      '[data-sm-wheel-passthrough], [data-sm-toolbar], [data-pin-toolbar], [data-sm-popover], [data-sm-select-menu], [role="menu"], [role="listbox"], [data-testid="edit-floating-property-bar"], [data-testid="edit-floating-transform-bar"], [data-testid="edit-bottom-toolbar"], [data-testid="long-image-titlebar"]',
    )
  ) {
    return true;
  }
  if (typeof document !== 'undefined') {
    if (document.querySelector('[data-sm-popover], [data-sm-select-menu]')) {
      return true;
    }
  }
  return false;
}

/** Heuristic distinguishing Windows precision touchpad pixel deltas from discrete 120-notch mouse wheels. */
export function isPreciseWheelEvent(deltaY: number, deltaMode = 0): boolean {
  if (deltaMode !== 0) return false;
  const abs = Math.abs(deltaY);
  if (abs === 0) return false;
  if (abs >= 80 && (abs % 100 === 0 || abs % 120 === 0 || abs >= 100)) return false;
  return abs < 80;
}

/**
 * Trackpad & discrete mouse wheel debounce stepper (1:1 parity with macOS `WheelStepperFilter`):
 * - Ignores trackpad momentum phase (clears accumulator & returns `0`);
 * - Discrete mouse wheel (`±120` notches): clears accumulator & returns integer notch steps;
 * - Precision touchpad: accumulates continuous pixel deltas with `preciseThreshold = 8.0`,
 *   immediately clears accumulator on direction reversal, and subtracts consumed threshold.
 */
export class WheelStepperFilter {
  private accumulator = 0;
  private readonly preciseThreshold: number;

  constructor(preciseThreshold = 8.0) {
    this.preciseThreshold = preciseThreshold;
  }

  feed(
    deltaY: number,
    options?: { isPrecise?: boolean; isMomentum?: boolean; deltaMode?: number },
  ): number {
    if (options?.isMomentum) {
      this.accumulator = 0;
      return 0;
    }
    if (deltaY === 0 || !Number.isFinite(deltaY)) return 0;

    // Positive step = wheel UP (deltaY < 0 -> increase thickness/zoom in)
    const signedDelta = -deltaY;
    const precise =
      options?.isPrecise !== undefined
        ? options.isPrecise
        : isPreciseWheelEvent(deltaY, options?.deltaMode ?? 0);

    if (!precise) {
      this.accumulator = 0;
      const sign = signedDelta > 0 ? 1 : -1;
      const notches = Math.max(1, Math.round(Math.abs(deltaY) / 120));
      return sign * notches;
    }

    // Reverse direction resets accumulator immediately for crisp back-and-forth micro-adjustments
    if (this.accumulator !== 0 && Math.sign(this.accumulator) !== Math.sign(signedDelta)) {
      this.accumulator = 0;
    }

    this.accumulator += signedDelta;
    if (Math.abs(this.accumulator) < this.preciseThreshold) {
      return 0;
    }

    const steps = Math.trunc(this.accumulator / this.preciseThreshold);
    this.accumulator -= steps * this.preciseThreshold;
    return steps;
  }

  reset() {
    this.accumulator = 0;
  }
}

/**
 * Computes next canvas zoom scale clamped strictly to `[minScale, 4.0]` (default 20%–400%):
 * - Discrete mouse wheel: smooth `× 1.05` (up) / `÷ 1.05` (down) per notch
 * - Precision trackpad: silky `× (1.0 + clamp((-deltaY) * 0.002, -0.04, 0.04))`
 */
export function computeCanvasZoomScale(
  currentZoom: number,
  deltaY: number,
  isPrecise = false,
  minScale = 0.2,
): number {
  const floor = Math.max(0.02, Math.min(0.2, minScale));
  if (deltaY === 0 || !Number.isFinite(deltaY)) return Math.max(floor, Math.min(4.0, currentZoom));
  let next: number;
  if (!isPrecise) {
    next = deltaY < 0 ? currentZoom * 1.05 : currentZoom / 1.05;
  } else {
    const factor = 1.0 + Math.max(-0.04, Math.min(0.04, (-deltaY) * 0.002));
    next = currentZoom * factor;
  }
  return Math.max(floor, Math.min(4.0, Number(next.toFixed(4))));
}

export function scaleAnnotationCoords(ann: VectorAnnotation, factor: number): VectorAnnotation {
  if (factor === 1 || !Number.isFinite(factor) || factor <= 0) return ann;
  return {
    ...ann,
    x: ann.x * factor,
    y: ann.y * factor,
    w: ann.w * factor,
    h: ann.h * factor,
    x2: ann.x2 !== undefined ? ann.x2 * factor : undefined,
    y2: ann.y2 !== undefined ? ann.y2 * factor : undefined,
    points: ann.points?.map((p) => ({ x: p.x * factor, y: p.y * factor })),
    strokeWidth: ann.strokeWidth * factor,
    fontSize: ann.fontSize !== undefined ? ann.fontSize * factor : undefined,
    blurRadius: ann.blurRadius !== undefined ? ann.blurRadius * factor : undefined,
    eraserSize: ann.eraserSize !== undefined ? ann.eraserSize * factor : undefined,
  };
}

/**
 * Scales a selected annotation when NO annotation tool is active (`steps` from `WheelStepperFilter`):
 * - Shape / Blur: proportional `1.06 ^ steps` resize around center
 * - Text: `fontSize + steps` clamped `[10, 72]`
 * - Step counter: `fontSize + steps` clamped `[11, 48]`
 */
export function scaleSelectedAnnotationBySteps(
  ann: VectorAnnotation,
  steps: number,
): Partial<VectorAnnotation> | null {
  if (steps === 0) return null;
  if (ann.tool === 'shape' || ann.tool === 'gaussianBlur') {
    const scale = Math.pow(1.06, steps);
    const nextW = Math.max(12, ann.w * scale);
    const nextH = Math.max(12, ann.h * scale);
    const cx = ann.x + ann.w / 2;
    const cy = ann.y + ann.h / 2;
    return {
      x: cx - nextW / 2,
      y: cy - nextH / 2,
      w: nextW,
      h: nextH,
    };
  }
  if (ann.tool === 'text') {
    const next = Math.max(10, Math.min(72, Math.round((ann.fontSize ?? 16) + steps)));
    return { fontSize: next };
  }
  if (ann.tool === 'stepCounter') {
    const cur = ann.fontSize ?? (ann.stepSize === 'S' ? 14 : ann.stepSize === 'L' ? 23 : 18);
    const next = Math.max(11, Math.min(48, Math.round(cur + steps)));
    const nextTag: 'S' | 'M' | 'L' = next <= 16 ? 'S' : next >= 21 ? 'L' : 'M';
    return { fontSize: next, stepSize: nextTag };
  }
  return null;
}

export function pushAnnotationHistory(
  undoStack: VectorAnnotation[][],
  snapshot: VectorAnnotation[],
): VectorAnnotation[][] {
  return [...undoStack.slice(-(ANNOTATION_HISTORY_LIMIT - 1)), snapshot];
}

export function nextStepNumber(annotations: VectorAnnotation[]): number {
  let maxNum = 0;
  for (const a of annotations) {
    if (a.tool === 'stepCounter' && typeof a.stepNum === 'number' && a.stepNum > maxNum) {
      maxNum = a.stepNum;
    }
  }
  return maxNum + 1;
}

/** Locks 1:1 square/circle when Shift is held during shape/blur drag. */
export function constrainShapeBox(
  sx: number,
  sy: number,
  cx: number,
  cy: number,
  shiftKey: boolean,
): { x: number; y: number; w: number; h: number } {
  let dx = cx - sx;
  let dy = cy - sy;
  if (shiftKey) {
    const side = Math.max(Math.abs(dx), Math.abs(dy));
    dx = (dx < 0 ? -1 : 1) * side;
    dy = (dy < 0 ? -1 : 1) * side;
  }
  const x = dx < 0 ? sx + dx : sx;
  const y = dy < 0 ? sy + dy : sy;
  return { x, y, w: Math.abs(dx), h: Math.abs(dy) };
}

/** Snaps line/arrow endpoint to 15-degree increments when Shift is held. */
export function snapLineEndpoint(
  x1: number,
  y1: number,
  x2: number,
  y2: number,
  shiftKey: boolean,
): VecPoint {
  if (!shiftKey) return { x: x2, y: y2 };
  const dx = x2 - x1;
  const dy = y2 - y1;
  const dist = Math.hypot(dx, dy);
  if (dist < 1) return { x: x2, y: y2 };
  const angle = Math.atan2(dy, dx);
  const step = Math.PI / 12; // 15 deg
  const snapped = Math.round(angle / step) * step;
  return {
    x: x1 + Math.cos(snapped) * dist,
    y: y1 + Math.sin(snapped) * dist,
  };
}

function pointToSegmentDist(px: number, py: number, x1: number, y1: number, x2: number, y2: number): number {
  const vx = x2 - x1;
  const vy = y2 - y1;
  const wx = px - x1;
  const wy = py - y1;
  const c1 = vx * wx + vy * wy;
  if (c1 <= 0) return Math.hypot(px - x1, py - y1);
  const c2 = vx * vx + vy * vy;
  if (c2 <= c1) return Math.hypot(px - x2, py - y2);
  const t = c1 / c2;
  return Math.hypot(px - (x1 + t * vx), py - (y1 + t * vy));
}

export function stepBadgeRadius(sz?: 'S' | 'M' | 'L'): number {
  return sz === 'S' ? 11 : sz === 'L' ? 16 : 13;
}

/** Shared CSS & Canvas 2D font stack so live <textarea> and committed canvas text align with 0px shift. */
export function resolveAnnotationFontFamily(fontFamily?: string): string {
  if (!fontFamily || fontFamily === '系统默认') {
    return '"Inter", "Microsoft YaHei UI", "Segoe UI", sans-serif';
  }
  return `"${fontFamily}", "Microsoft YaHei UI", sans-serif`;
}

function estimateTextLineWidth(line: string, fontSize: number): number {
  let w = 0;
  for (let i = 0; i < line.length; i++) {
    const code = line.charCodeAt(i);
    // CJK / full-width glyphs are ~1.0em, ASCII ~0.62em
    w += code > 0x2e80 ? fontSize * 1.0 : fontSize * 0.62;
  }
  return Math.max(fontSize * 0.8, Math.ceil(w));
}

/** Computes exact logical bounding rectangle for any vector annotation (used by FR-02.3 dashed selection frame). */
export function getAnnotationBounds(ann: VectorAnnotation): AnnBox {
  if (ann.tool === 'stepCounter') {
    const r = stepBadgeRadius(ann.stepSize);
    return { x: ann.x - r, y: ann.y - r, w: r * 2, h: r * 2 };
  }
  if (ann.tool === 'lineArrow') {
    const x2 = ann.x2 ?? ann.x + ann.w;
    const y2 = ann.y2 ?? ann.y + ann.h;
    const minX = Math.min(ann.x, x2);
    const minY = Math.min(ann.y, y2);
    return { x: minX, y: minY, w: Math.max(4, Math.abs(x2 - ann.x)), h: Math.max(4, Math.abs(y2 - ann.y)) };
  }
  if ((ann.tool === 'pen' || ann.tool === 'highlighter') && ann.points && ann.points.length > 0) {
    let minX = ann.points[0].x;
    let maxX = ann.points[0].x;
    let minY = ann.points[0].y;
    let maxY = ann.points[0].y;
    for (const p of ann.points) {
      if (p.x < minX) minX = p.x;
      if (p.x > maxX) maxX = p.x;
      if (p.y < minY) minY = p.y;
      if (p.y > maxY) maxY = p.y;
    }
    return { x: minX, y: minY, w: Math.max(8, maxX - minX), h: Math.max(8, maxY - minY) };
  }
  if (ann.tool === 'text') {
    const fs = ann.fontSize || 16;
    const lines = (ann.text || ' ').split('\n');
    const maxW = Math.max(24, ...lines.map((l) => estimateTextLineWidth(l, fs)));
    const totalH = Math.max(fs * 1.32, lines.length * fs * 1.32);
    return { x: ann.x, y: ann.y, w: maxW, h: totalH };
  }
  const left = Math.min(ann.x, ann.x + ann.w);
  const top = Math.min(ann.y, ann.y + ann.h);
  return { x: left, y: top, w: Math.max(8, Math.abs(ann.w)), h: Math.max(8, Math.abs(ann.h)) };
}

/** Returns interactive white/accent circular handles matching macOS `AnnotationElement.handles`. */
export function getAnnotationHandles(ann: VectorAnnotation): AnnHandleSpec[] {
  if (ann.tool === 'lineArrow') {
    const x2 = ann.x2 ?? ann.x + ann.w;
    const y2 = ann.y2 ?? ann.y + ann.h;
    return [
      { id: 'lineStart', x: ann.x, y: ann.y, cursor: 'grab' },
      { id: 'lineEnd', x: x2, y: y2, cursor: 'grab' },
    ];
  }
  if (ann.tool === 'shape' || ann.tool === 'gaussianBlur' || ann.tool === 'pen' || ann.tool === 'highlighter') {
    const b = getAnnotationBounds(ann);
    const mx = b.x + b.w / 2;
    const my = b.y + b.h / 2;
    return [
      { id: 'nw', x: b.x, y: b.y, cursor: 'nwse-resize' },
      { id: 'n', x: mx, y: b.y, cursor: 'ns-resize' },
      { id: 'ne', x: b.x + b.w, y: b.y, cursor: 'nesw-resize' },
      { id: 'e', x: b.x + b.w, y: my, cursor: 'ew-resize' },
      { id: 'se', x: b.x + b.w, y: b.y + b.h, cursor: 'nwse-resize' },
      { id: 's', x: mx, y: b.y + b.h, cursor: 'ns-resize' },
      { id: 'sw', x: b.x, y: b.y + b.h, cursor: 'nesw-resize' },
      { id: 'w', x: b.x, y: my, cursor: 'ew-resize' },
    ];
  }
  return [];
}

/** Translates any vector annotation by `(dx, dy)` cleanly clamped inside `[0, maxW] × [0, maxH]`. */
export function translateAnnotation(
  ann: VectorAnnotation,
  dx: number,
  dy: number,
  maxW?: number,
  maxH?: number,
): VectorAnnotation {
  const b = getAnnotationBounds(ann);
  let cdx = dx;
  let cdy = dy;
  if (typeof maxW === 'number' && maxW > 0) {
    cdx = Math.max(-b.x, Math.min(maxW - (b.x + b.w), cdx));
  }
  if (typeof maxH === 'number' && maxH > 0) {
    cdy = Math.max(-b.y, Math.min(maxH - (b.y + b.h), cdy));
  }
  if (ann.tool === 'lineArrow') {
    const x2 = (ann.x2 ?? ann.x + ann.w) + cdx;
    const y2 = (ann.y2 ?? ann.y + ann.h) + cdy;
    return { ...ann, x: ann.x + cdx, y: ann.y + cdy, x2, y2 };
  }
  if ((ann.tool === 'pen' || ann.tool === 'highlighter') && ann.points) {
    return {
      ...ann,
      x: ann.x + cdx,
      y: ann.y + cdy,
      points: ann.points.map((p) => ({ x: p.x + cdx, y: p.y + cdy })),
    };
  }
  return { ...ann, x: ann.x + cdx, y: ann.y + cdy };
}

/** Resizes a selected annotation via one of its circular handles (matching macOS `updatingHandle`). */
export function resizeAnnotationByHandle(
  ann: VectorAnnotation,
  handle: AnnHandleId,
  ptX: number,
  ptY: number,
  shiftKey: boolean,
): VectorAnnotation {
  if (ann.tool === 'lineArrow') {
    const curX2 = ann.x2 ?? ann.x + ann.w;
    const curY2 = ann.y2 ?? ann.y + ann.h;
    if (handle === 'lineStart') {
      const snapped = snapLineEndpoint(curX2, curY2, ptX, ptY, shiftKey);
      return { ...ann, x: snapped.x, y: snapped.y, x2: curX2, y2: curY2, w: curX2 - snapped.x, h: curY2 - snapped.y };
    }
    if (handle === 'lineEnd') {
      const snapped = snapLineEndpoint(ann.x, ann.y, ptX, ptY, shiftKey);
      return { ...ann, x2: snapped.x, y2: snapped.y, w: snapped.x - ann.x, h: snapped.y - ann.y };
    }
    return ann;
  }

  const orig = getAnnotationBounds(ann);
  let minX = orig.x;
  let maxX = orig.x + orig.w;
  let minY = orig.y;
  let maxY = orig.y + orig.h;

  if (handle === 'nw' || handle === 'w' || handle === 'sw') minX = ptX;
  if (handle === 'ne' || handle === 'e' || handle === 'se') maxX = ptX;
  if (handle === 'nw' || handle === 'n' || handle === 'ne') minY = ptY;
  if (handle === 'sw' || handle === 's' || handle === 'se') maxY = ptY;

  let nx = Math.min(minX, maxX);
  let ny = Math.min(minY, maxY);
  let nw = Math.max(8, Math.abs(maxX - minX));
  let nh = Math.max(8, Math.abs(maxY - minY));

  if (shiftKey && (handle === 'nw' || handle === 'ne' || handle === 'sw' || handle === 'se')) {
    const side = Math.max(nw, nh);
    if (handle === 'nw' || handle === 'sw') nx = orig.x + orig.w - side;
    if (handle === 'nw' || handle === 'ne') ny = orig.y + orig.h - side;
    nw = side;
    nh = side;
  }

  if ((ann.tool === 'pen' || ann.tool === 'highlighter') && ann.points && ann.points.length > 0) {
    const sx = orig.w > 1 ? nw / orig.w : 1;
    const sy = orig.h > 1 ? nh / orig.h : 1;
    return {
      ...ann,
      x: nx,
      y: ny,
      w: nw,
      h: nh,
      points: ann.points.map((p) => ({
        x: nx + (p.x - orig.x) * sx,
        y: ny + (p.y - orig.y) * sy,
      })),
    };
  }

  return { ...ann, x: nx, y: ny, w: nw, h: nh };
}

/** Accurate hit test for whole-object eraser & interactive text selection/move. */
export function hitTestAnnotation(ann: VectorAnnotation, px: number, py: number, tolerance = 8): boolean {
  if (ann.tool === 'eraserStroke') return false;
  if (ann.tool === 'stepCounter') {
    const r = stepBadgeRadius(ann.stepSize) + tolerance;
    return Math.hypot(px - ann.x, py - ann.y) <= r;
  }
  if (ann.tool === 'lineArrow') {
    const x2 = ann.x2 ?? ann.x + ann.w;
    const y2 = ann.y2 ?? ann.y + ann.h;
    return pointToSegmentDist(px, py, ann.x, ann.y, x2, y2) <= Math.max(tolerance, ann.strokeWidth + 5);
  }
  if ((ann.tool === 'pen' || ann.tool === 'highlighter') && ann.points && ann.points.length > 0) {
    const hitR = Math.max(tolerance, ann.strokeWidth + 5);
    if (ann.points.length === 1) {
      return Math.hypot(px - ann.points[0].x, py - ann.points[0].y) <= hitR;
    }
    for (let i = 1; i < ann.points.length; i++) {
      if (pointToSegmentDist(px, py, ann.points[i - 1].x, ann.points[i - 1].y, ann.points[i].x, ann.points[i].y) <= hitR) {
        return true;
      }
    }
    return false;
  }
  if (ann.tool === 'text') {
    const lines = (ann.text || ' ').split('\n');
    const fs = ann.fontSize || 16;
    const estW = Math.max(ann.w || 60, ...lines.map((l) => l.length * fs * 0.7 + 20));
    const estH = Math.max(ann.h || fs * 1.4, lines.length * fs * 1.35 + 10);
    return px >= ann.x - tolerance && px <= ann.x + estW + tolerance && py >= ann.y - tolerance && py <= ann.y + estH + tolerance;
  }
  // shape or gaussianBlur
  const left = Math.min(ann.x, ann.x + ann.w);
  const top = Math.min(ann.y, ann.y + ann.h);
  const w = Math.abs(ann.w);
  const h = Math.abs(ann.h);
  if (ann.tool === 'gaussianBlur' || ann.shapeFill === 'solid') {
    return px >= left - tolerance && px <= left + w + tolerance && py >= top - tolerance && py <= top + h + tolerance;
  }
  // Outline shape: test near perimeter
  const pad = Math.max(tolerance, ann.strokeWidth + 4);
  const insideOuter = px >= left - pad && px <= left + w + pad && py >= top - pad && py <= top + h + pad;
  const insideInner = px >= left + pad && px <= left + w - pad && py >= top + pad && py <= top + h - pad;
  return insideOuter && !insideInner;
}

function drawRoundedRectPath(ctx: CanvasRenderingContext2D, x: number, y: number, w: number, h: number, r: number) {
  const rr = Math.min(r, w / 2, h / 2);
  ctx.beginPath();
  ctx.moveTo(x + rr, y);
  ctx.arcTo(x + w, y, x + w, y + h, rr);
  ctx.arcTo(x + w, y + h, x, y + h, rr);
  ctx.arcTo(x, y + h, x, y, rr);
  ctx.arcTo(x, y, x + w, y, rr);
  ctx.closePath();
}

function drawArrowhead(ctx: CanvasRenderingContext2D, fromX: number, fromY: number, toX: number, toY: number, strokeWidth: number) {
  const headLen = Math.max(10, strokeWidth * 3.4);
  const angle = Math.atan2(toY - fromY, toX - fromX);
  const spread = Math.PI / 6.5;
  ctx.beginPath();
  ctx.moveTo(toX, toY);
  ctx.lineTo(toX - headLen * Math.cos(angle - spread), toY - headLen * Math.sin(angle - spread));
  ctx.lineTo(toX - headLen * Math.cos(angle + spread), toY - headLen * Math.sin(angle + spread));
  ctx.closePath();
  ctx.fill();
}

function drawSmoothPolyline(ctx: CanvasRenderingContext2D, points: VecPoint[]) {
  if (points.length === 0) return;
  ctx.beginPath();
  ctx.moveTo(points[0].x, points[0].y);
  if (points.length === 1) {
    ctx.lineTo(points[0].x + 0.1, points[0].y + 0.1);
  } else if (points.length === 2) {
    ctx.lineTo(points[1].x, points[1].y);
  } else {
    for (let i = 1; i < points.length - 1; i++) {
      const mx = (points[i].x + points[i + 1].x) / 2;
      const my = (points[i].y + points[i + 1].y) / 2;
      ctx.quadraticCurveTo(points[i].x, points[i].y, mx, my);
    }
    const last = points[points.length - 1];
    ctx.lineTo(last.x, last.y);
  }
  ctx.stroke();
}

function applyBlurOrMosaicAnnotation(
  ctx: CanvasRenderingContext2D,
  sourceCanvas: HTMLCanvasElement,
  ann: VectorAnnotation,
  scaleX: number,
  scaleY: number,
) {
  const x = Math.round(ann.x * scaleX);
  const y = Math.round(ann.y * scaleY);
  const w = Math.max(2, Math.round(ann.w * scaleX));
  const h = Math.max(2, Math.round(ann.h * scaleY));
  const rad = Math.max(4, Math.round((ann.blurRadius ?? 16) * ((scaleX + scaleY) / 2)));

  ctx.save();
  ctx.beginPath();
  if (ann.blurShape === 'oval') {
    ctx.ellipse(x + w / 2, y + h / 2, w / 2, h / 2, 0, 0, Math.PI * 2);
  } else {
    ctx.rect(x, y, w, h);
  }
  ctx.clip();

  if (ann.maskStyle === 'pixel_mosaic') {
    const block = Math.max(4, Math.round(rad * 0.65));
    const smallW = Math.max(1, Math.ceil(w / block));
    const smallH = Math.max(1, Math.ceil(h / block));
    const tmp = document.createElement('canvas');
    tmp.width = smallW;
    tmp.height = smallH;
    const tctx = tmp.getContext('2d');
    if (tctx) {
      tctx.imageSmoothingEnabled = true;
      tctx.drawImage(sourceCanvas, x, y, w, h, 0, 0, smallW, smallH);
      ctx.imageSmoothingEnabled = false;
      ctx.drawImage(tmp, 0, 0, smallW, smallH, x, y, w, h);
      ctx.imageSmoothingEnabled = true;
    }
  } else {
    // True Gaussian blur via offscreen padded scratch canvas so edges never bleed transparent
    const pad = Math.min(48, rad * 2);
    const sx = Math.max(0, x - pad);
    const sy = Math.max(0, y - pad);
    const sw = Math.min(sourceCanvas.width - sx, w + pad * 2);
    const sh = Math.min(sourceCanvas.height - sy, h + pad * 2);
    const tmp = document.createElement('canvas');
    tmp.width = Math.max(1, sw);
    tmp.height = Math.max(1, sh);
    const tctx = tmp.getContext('2d');
    if (tctx) {
      tctx.filter = `blur(${Math.max(2, Math.round(rad * 0.55))}px)`;
      tctx.drawImage(sourceCanvas, sx, sy, sw, sh, 0, 0, sw, sh);
      ctx.drawImage(tmp, sx, sy);
    }
  }
  ctx.restore();
}

/**
 * Renders vector annotations onto `targetCtx` (scaled by `scaleX`, `scaleY` from logical
 * annotation coordinates to physical canvas pixels).
 * Uses a separate offscreen vector layer so partial-eraser (`eraserStroke`) ONLY erases
 * annotations and NEVER damages the underlying base screenshot pixels!
 */
function hexLuminance(hex: string): number {
  const clean = hex.replace('#', '').trim();
  const full = clean.length === 3 ? clean.split('').map((c) => c + c).join('') : clean;
  if (full.length !== 6) return 0;
  const r = parseInt(full.slice(0, 2), 16) / 255;
  const g = parseInt(full.slice(2, 4), 16) / 255;
  const b = parseInt(full.slice(4, 6), 16) / 255;
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function renderAnnotationsOntoCanvas(
  targetCtx: CanvasRenderingContext2D,
  canvasWidth: number,
  canvasHeight: number,
  annotations: VectorAnnotation[],
  scaleX = 1,
  scaleY = 1,
  baseBackdropCanvas?: HTMLCanvasElement | null,
  skipTextId?: string | null,
) {
  if (annotations.length === 0) return;

  // Render ALL annotations (including blur/mosaic patches AND partial eraser strokes)
  // onto one isolated offscreen layer in exact chronological Z-order so partial erasing
  // cleanly removes blur/mosaic patches and restores the pristine base screenshot.
  const layer = document.createElement('canvas');
  layer.width = Math.max(1, canvasWidth);
  layer.height = Math.max(1, canvasHeight);
  const ctx = layer.getContext('2d');
  if (!ctx) return;

  ctx.save();
  ctx.scale(scaleX, scaleY);

  for (const ann of annotations) {
    if (ann.tool === 'gaussianBlur') {
      if (baseBackdropCanvas) {
        ctx.save();
        ctx.setTransform(1, 0, 0, 1, 0, 0);
        applyBlurOrMosaicAnnotation(ctx, baseBackdropCanvas, ann, scaleX, scaleY);
        ctx.restore();
      } else {
        ctx.save();
        ctx.fillStyle = ann.maskStyle === 'pixel_mosaic' ? 'rgba(148, 163, 184, 0.45)' : 'rgba(255, 255, 255, 0.34)';
        ctx.strokeStyle = 'rgba(255, 255, 255, 0.55)';
        ctx.lineWidth = 1;
        ctx.setLineDash([4, 3]);
        ctx.beginPath();
        if (ann.blurShape === 'oval') {
          ctx.ellipse(ann.x + ann.w / 2, ann.y + ann.h / 2, Math.abs(ann.w) / 2, Math.abs(ann.h) / 2, 0, 0, Math.PI * 2);
        } else {
          ctx.rect(ann.x, ann.y, ann.w, ann.h);
        }
        ctx.fill();
        ctx.stroke();
        ctx.restore();
      }
      continue;
    }

    if (ann.tool === 'eraserStroke' && ann.points && ann.points.length > 0) {
      ctx.save();
      ctx.globalCompositeOperation = 'destination-out';
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.lineWidth = ann.eraserSize ?? 18;
      ctx.strokeStyle = 'rgba(0,0,0,1)';
      drawSmoothPolyline(ctx, ann.points);
      ctx.restore();
      continue;
    }

    ctx.save();
    ctx.globalAlpha = Math.max(0.05, Math.min(1, (ann.opacity ?? 100) / 100));
    ctx.strokeStyle = ann.color;
    ctx.fillStyle = ann.color;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';

    if (ann.tool === 'shape') {
      ctx.lineWidth = ann.strokeWidth;
      if (ann.shapeFill === 'dashed') {
        ctx.setLineDash([Math.max(6, ann.strokeWidth * 2.5), Math.max(4, ann.strokeWidth * 1.8)]);
      }
      if (ann.shapeKind === 'oval') {
        ctx.beginPath();
        ctx.ellipse(ann.x + ann.w / 2, ann.y + ann.h / 2, Math.abs(ann.w) / 2, Math.abs(ann.h) / 2, 0, 0, Math.PI * 2);
      } else if (ann.shapeKind === 'rounded') {
        drawRoundedRectPath(ctx, ann.x, ann.y, ann.w, ann.h, 8);
      } else {
        ctx.beginPath();
        ctx.rect(ann.x, ann.y, ann.w, ann.h);
      }
      if (ann.shapeFill === 'solid') {
        ctx.fill();
      } else {
        ctx.stroke();
      }
    } else if (ann.tool === 'lineArrow') {
      const x1 = ann.x;
      const y1 = ann.y;
      const x2 = ann.x2 ?? ann.x + ann.w;
      const y2 = ann.y2 ?? ann.y + ann.h;
      const lk = ann.lineKind ?? 'arrow';
      ctx.lineWidth = ann.strokeWidth;
      if (lk === 'dashedArrow' || lk === 'dashedLine') {
        ctx.setLineDash([Math.max(7, ann.strokeWidth * 2.6), Math.max(5, ann.strokeWidth * 1.8)]);
      }
      // Shorten shaft slightly when arrowheads exist so tip stays sharp
      const dx = x2 - x1;
      const dy = y2 - y1;
      const len = Math.hypot(dx, dy) || 1;
      const trim = Math.min(len * 0.35, Math.max(6, ann.strokeWidth * 2.2));
      const hasEndHead = lk === 'arrow' || lk === 'dashedArrow' || lk === 'biArrow';
      const hasStartHead = lk === 'biArrow';
      const sx = hasStartHead ? x1 + (dx / len) * trim : x1;
      const sy = hasStartHead ? y1 + (dy / len) * trim : y1;
      const ex = hasEndHead ? x2 - (dx / len) * trim : x2;
      const ey = hasEndHead ? y2 - (dy / len) * trim : y2;
      ctx.beginPath();
      ctx.moveTo(sx, sy);
      ctx.lineTo(ex, ey);
      ctx.stroke();
      ctx.setLineDash([]);
      if (hasEndHead) drawArrowhead(ctx, x1, y1, x2, y2, ann.strokeWidth);
      if (hasStartHead) drawArrowhead(ctx, x2, y2, x1, y1, ann.strokeWidth);
    } else if (ann.tool === 'pen' && ann.points && ann.points.length > 0) {
      ctx.lineWidth = ann.strokeWidth;
      drawSmoothPolyline(ctx, ann.points);
    } else if (ann.tool === 'highlighter' && ann.points && ann.points.length > 0) {
      ctx.globalAlpha = Math.min(0.45, Math.max(0.18, (ann.opacity ?? 40) / 100));
      ctx.lineWidth = Math.max(12, ann.strokeWidth * 3.2);
      drawSmoothPolyline(ctx, ann.points);
    } else if (ann.tool === 'stepCounter') {
      const r = stepBadgeRadius(ann.stepSize);
      const isLightBg = hexLuminance(ann.color) > 0.65;
      ctx.beginPath();
      ctx.arc(ann.x, ann.y, r, 0, Math.PI * 2);
      ctx.fill();
      ctx.lineWidth = 1.6;
      ctx.strokeStyle = isLightBg ? 'rgba(29,29,31,0.35)' : 'rgba(255,255,255,0.9)';
      ctx.stroke();
      ctx.fillStyle = isLightBg ? '#1D1D1F' : '#FFFFFF';
      ctx.font = `700 ${Math.round(r * 1.08)}px "Inter", "Segoe UI", system-ui, sans-serif`;
      ctx.textAlign = 'center';
      ctx.textBaseline = 'middle';
      ctx.fillText(String(ann.stepNum ?? 1), ann.x, ann.y + 0.5);
    } else if (ann.tool === 'text' && ann.id !== skipTextId && ann.text && ann.text.length > 0) {
      const fs = ann.fontSize || 16;
      const weight = ann.bold ? '700' : '400';
      const style = ann.italic ? 'italic' : 'normal';
      const family = resolveAnnotationFontFamily(ann.fontFamily);
      ctx.font = `${style} ${weight} ${fs}px ${family}`;
      ctx.textBaseline = 'middle';
      ctx.shadowColor = 'rgba(0, 0, 0, 0.28)';
      ctx.shadowBlur = 2.5;
      ctx.shadowOffsetY = 1;
      const lines = ann.text.split('\n');
      const lineH = fs * 1.32;
      lines.forEach((line, idx) => {
        const ly = ann.y + idx * lineH + lineH / 2;
        ctx.fillText(line, ann.x, ly);
        if (ann.underline) {
          const metrics = ctx.measureText(line);
          ctx.fillRect(ann.x, ly + fs * 0.48, metrics.width, Math.max(1.2, fs * 0.08));
        }
      });
    }

    ctx.restore();
  }

  ctx.restore();
  targetCtx.drawImage(layer, 0, 0);
}

/**
 * Losslessly composites a cropped region (from a frozen screen canvas or HTMLImageElement)
 * with optional rotation/flip/grayscale transforms AND all vector annotations (incl. real
 * blur/mosaic & partial eraser) at full physical resolution, returning a `data:image/png;base64,...` string.
 */
export function compositeImageWithAnnotationsToDataUrl(
  source: HTMLImageElement | HTMLCanvasElement,
  crop: { sx: number; sy: number; sw: number; sh: number },
  logicalWidth: number,
  logicalHeight: number,
  annotations: VectorAnnotation[],
  transforms?: ImageTransformSpec,
): string {
  const rot = ((transforms?.rotation ?? 0) % 360 + 360) % 360;
  const swapped = rot === 90 || rot === 270;
  const outW = Math.max(1, Math.round(swapped ? crop.sh : crop.sw));
  const outH = Math.max(1, Math.round(swapped ? crop.sw : crop.sh));

  const baseCanvas = document.createElement('canvas');
  baseCanvas.width = outW;
  baseCanvas.height = outH;
  const bctx = baseCanvas.getContext('2d');
  if (!bctx) return '';

  bctx.save();
  if (transforms?.grayscale) {
    bctx.filter = 'grayscale(1)';
  }
  bctx.translate(outW / 2, outH / 2);
  if (rot !== 0) {
    bctx.rotate((rot * Math.PI) / 180);
  }
  const fx = transforms?.flipH ? -1 : 1;
  const fy = transforms?.flipV ? -1 : 1;
  if (fx !== 1 || fy !== 1) {
    bctx.scale(fx, fy);
  }
  bctx.drawImage(
    source,
    crop.sx,
    crop.sy,
    crop.sw,
    crop.sh,
    -crop.sw / 2,
    -crop.sh / 2,
    crop.sw,
    crop.sh,
  );
  bctx.restore();

  const outCanvas = document.createElement('canvas');
  outCanvas.width = outW;
  outCanvas.height = outH;
  const octx = outCanvas.getContext('2d');
  if (!octx) return '';
  octx.drawImage(baseCanvas, 0, 0);

  const scaleX = logicalWidth > 0 ? outW / logicalWidth : 1;
  const scaleY = logicalHeight > 0 ? outH / logicalHeight : 1;
  renderAnnotationsOntoCanvas(octx, outW, outH, annotations, scaleX, scaleY, baseCanvas);

  return outCanvas.toDataURL('image/png');
}

/**
 * Zero-IPC local 11x11 magnifier loupe sampler directly reading the frozen desktop canvas.
 */
export function sample11x11FromCanvas(
  ctx: CanvasRenderingContext2D,
  canvasWidth: number,
  canvasHeight: number,
  imgX: number,
  imgY: number,
): { hex: string; pixels: string[] } {
  const cx = Math.max(0, Math.min(canvasWidth - 1, Math.round(imgX)));
  const cy = Math.max(0, Math.min(canvasHeight - 1, Math.round(imgY)));
  const pixels: string[] = [];
  let centerHex = '#0A84FF';
  const startX = cx - 5;
  const startY = cy - 5;
  const readX = Math.max(0, startX);
  const readY = Math.max(0, startY);
  const readR = Math.min(canvasWidth, startX + 11);
  const readB = Math.min(canvasHeight, startY + 11);
  const readW = Math.max(1, readR - readX);
  const readH = Math.max(1, readB - readY);
  const data = ctx.getImageData(readX, readY, readW, readH).data;

  const toHex = (r: number, g: number, b: number) =>
    `#${[r, g, b].map((v) => v.toString(16).padStart(2, '0')).join('').toUpperCase()}`;

  for (let row = 0; row < 11; row++) {
    for (let col = 0; col < 11; col++) {
      const px = startX + col;
      const py = startY + row;
      if (px < readX || px >= readR || py < readY || py >= readB) {
        pixels.push('#0F172A');
      } else {
        const idx = ((py - readY) * readW + (px - readX)) * 4;
        const hex = toHex(data[idx], data[idx + 1], data[idx + 2]);
        pixels.push(hex);
        if (row === 5 && col === 5) centerHex = hex;
      }
    }
  }
  return { hex: centerHex, pixels };
}

/**
 * Computes the default horizontal-centered position of a floating primary toolbar
 * relative to an anchor rect (selection / pin / full screen), returning both `left`
 * and `right` (distance from viewport right edge) so double-layer containers using
 * `right` + `align-items: flex-end` keep the primary bar horizontally centered while
 * aligning any expanded secondary property bar strictly flush-right with the primary bar.
 */
export function computeCenteredFloatingBarPos(params: {
  anchorX: number;
  anchorY: number;
  anchorW: number;
  anchorH: number;
  barW: number;
  barH: number;
  viewportW: number;
  viewportH: number;
  gap?: number;
  margin?: number;
}): { left: number; right: number; top: number } {
  const {
    anchorX,
    anchorY,
    anchorW,
    anchorH,
    barW,
    barH,
    viewportW,
    viewportH,
    gap = 8,
    margin = 10,
  } = params;

  const maxLeft = Math.max(margin, viewportW - barW - margin);
  const left = Math.round(
    Math.max(margin, Math.min(maxLeft, anchorX + anchorW / 2 - barW / 2)),
  );
  const right = Math.max(margin, Math.round(viewportW - (left + barW)));

  const belowTop = anchorY + anchorH + gap;
  const aboveTop = anchorY - barH - gap;
  let top: number;
  if (belowTop + barH <= viewportH - margin) {
    top = belowTop;
  } else if (aboveTop >= margin) {
    top = aboveTop;
  } else {
    top = Math.max(margin, Math.min(viewportH - barH - margin, anchorY + anchorH - barH - margin));
  }

  return { left, right, top: Math.round(top) };
}
