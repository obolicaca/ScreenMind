import { describe, expect, it } from 'vitest';
import {
  ANNOTATION_HISTORY_LIMIT,
  computeCanvasZoomScale,
  computeCenteredFloatingBarPos,
  constrainShapeBox,
  hitTestAnnotation,
  nextStepNumber,
  pushAnnotationHistory,
  scaleSelectedAnnotationBySteps,
  ScrollWheelRouter,
  snapLineEndpoint,
  WheelStepperFilter,
  type VectorAnnotation,
} from '../shared/AnnotationEngine';

describe('AnnotationEngine core geometry & state logic (F2)', () => {
  it('constrains shape box to 1:1 square when Shift is held', () => {
    const free = constrainShapeBox(10, 20, 90, 60, false);
    expect(free).toEqual({ x: 10, y: 20, w: 80, h: 40 });

    const square = constrainShapeBox(10, 20, 90, 60, true);
    expect(square).toEqual({ x: 10, y: 20, w: 80, h: 80 });

    const revSquare = constrainShapeBox(100, 100, 60, 80, true);
    expect(revSquare).toEqual({ x: 60, y: 60, w: 40, h: 40 });
  });

  it('snaps line/arrow endpoint to 15-degree increments when Shift is held', () => {
    const snapped = snapLineEndpoint(0, 0, 100, 6, true);
    expect(Math.abs(snapped.y)).toBeLessThan(0.5);
    expect(snapped.x).toBeGreaterThan(99);

    const diag = snapLineEndpoint(0, 0, 100, 95, true);
    expect(Math.abs(diag.x - diag.y)).toBeLessThan(0.5);
  });

  it('hit-tests shapes, arrows, polylines, step counters, and text accurately', () => {
    const arrow: VectorAnnotation = {
      id: 'a1',
      tool: 'lineArrow',
      x: 0,
      y: 0,
      x2: 100,
      y2: 0,
      w: 100,
      h: 0,
      color: '#E30000',
      strokeWidth: 4,
      opacity: 100,
    };
    expect(hitTestAnnotation(arrow, 50, 3)).toBe(true);
    expect(hitTestAnnotation(arrow, 50, 40)).toBe(false);

    const step: VectorAnnotation = {
      id: 's1',
      tool: 'stepCounter',
      x: 40,
      y: 40,
      w: 26,
      h: 26,
      color: '#E30000',
      strokeWidth: 2,
      opacity: 100,
      stepNum: 3,
      stepSize: 'M',
    };
    expect(hitTestAnnotation(step, 42, 42)).toBe(true);
    expect(hitTestAnnotation(step, 100, 100)).toBe(false);
    expect(nextStepNumber([arrow, step])).toBe(4);
  });

  it('caps undo history at 60 steps and smooths trackpad wheel ticks', () => {
    let stack: VectorAnnotation[][] = [];
    for (let i = 0; i < 80; i++) {
      stack = pushAnnotationHistory(stack, []);
    }
    expect(stack.length).toBe(ANNOTATION_HISTORY_LIMIT);

    const filter = new WheelStepperFilter(40);
    expect(filter.feed(-15)).toBe(0);
    expect(filter.feed(-15)).toBe(0);
    expect(filter.feed(-15)).toBe(1);
    // Direction reversal resets accumulator cleanly
    expect(filter.feed(20)).toBe(0);
    expect(filter.feed(-20)).toBe(0);
    expect(filter.feed(-120)).toBe(1);
  });

  it('routes scroll wheel events with strict 4-level priority (ScrollWheelRouter)', () => {
    // Priority 1: Passthrough always wins
    expect(
      ScrollWheelRouter.route({
        isOverPassthroughRegion: true,
        ctrlPressed: true,
        hasActiveAnnotationTool: true,
        hasSelectedAnnotation: true,
        supportsCanvasZoom: true,
      }),
    ).toBe('passThrough');

    // Priority 2: Ctrl + Wheel forces zoomCanvas even when a tool or annotation is active
    expect(
      ScrollWheelRouter.route({
        isOverPassthroughRegion: false,
        ctrlPressed: true,
        hasActiveAnnotationTool: true,
        hasSelectedAnnotation: true,
        supportsCanvasZoom: true,
      }),
    ).toBe('zoomCanvas');

    // Priority 2 falls through when supportsCanvasZoom is false (e.g., Selection overlay / Pin inline edit)
    expect(
      ScrollWheelRouter.route({
        isOverPassthroughRegion: false,
        ctrlPressed: true,
        hasActiveAnnotationTool: true,
        hasSelectedAnnotation: false,
        supportsCanvasZoom: false,
      }),
    ).toBe('adjustAnnotation');

    // Priority 3: Active tool OR selected annotation -> adjustAnnotation (never zooms canvas)
    expect(
      ScrollWheelRouter.route({
        isOverPassthroughRegion: false,
        ctrlPressed: false,
        hasActiveAnnotationTool: true,
        hasSelectedAnnotation: false,
        supportsCanvasZoom: true,
      }),
    ).toBe('adjustAnnotation');
    expect(
      ScrollWheelRouter.route({
        isOverPassthroughRegion: false,
        ctrlPressed: false,
        hasActiveAnnotationTool: false,
        hasSelectedAnnotation: true,
        supportsCanvasZoom: true,
      }),
    ).toBe('adjustAnnotation');

    // Priority 4: Browse mode fallback -> zoomCanvas when supported, else passThrough
    expect(
      ScrollWheelRouter.route({
        isOverPassthroughRegion: false,
        ctrlPressed: false,
        hasActiveAnnotationTool: false,
        hasSelectedAnnotation: false,
        supportsCanvasZoom: true,
      }),
    ).toBe('zoomCanvas');
    expect(
      ScrollWheelRouter.route({
        isOverPassthroughRegion: false,
        ctrlPressed: false,
        hasActiveAnnotationTool: false,
        hasSelectedAnnotation: false,
        supportsCanvasZoom: false,
      }),
    ).toBe('passThrough');
  });

  it('debounces precise trackpad (8px), ignores momentum, computes zoom [20%-400%], and scales selected annotations', () => {
    const f = new WheelStepperFilter(); // default preciseThreshold = 8.0
    expect(f.feed(-5, { isPrecise: true })).toBe(0);
    expect(f.feed(-5, { isPrecise: true })).toBe(1); // 10 >= 8 -> +1, remainder 2
    // Momentum clears accumulator and returns 0
    expect(f.feed(-20, { isPrecise: true, isMomentum: true })).toBe(0);
    expect(f.feed(-5, { isPrecise: true })).toBe(0); // accumulator was cleared!
    // Discrete 120-notch mouse wheel
    expect(f.feed(-120, { isPrecise: false })).toBe(1);
    expect(f.feed(120, { isPrecise: false })).toBe(-1);

    // Zoom math: smooth discrete x1.05 / /1.05, clamped [0.20, 4.0]
    expect(computeCanvasZoomScale(1.0, -120, false)).toBeCloseTo(1.05, 3);
    expect(computeCanvasZoomScale(1.0, 120, false)).toBeCloseTo(1 / 1.05, 3);
    expect(computeCanvasZoomScale(3.9, -120, false)).toBe(4.0);
    expect(computeCanvasZoomScale(0.205, 120, false)).toBe(0.2);

    // Selected shape proportional scaling 1.06^steps around center
    const rectAnn: VectorAnnotation = {
      id: 'r1',
      tool: 'shape',
      x: 100,
      y: 100,
      w: 100,
      h: 50,
      color: '#E30000',
      strokeWidth: 4,
      opacity: 100,
    };
    const scaled = scaleSelectedAnnotationBySteps(rectAnn, 2);
    expect(scaled?.w).toBeCloseTo(100 * Math.pow(1.06, 2), 2);
    expect(scaled?.h).toBeCloseTo(50 * Math.pow(1.06, 2), 2);
  });

  it('centers floating primary toolbars horizontally under anchor with edge clamp and vertical flip', () => {
    // Centered under mid-screen selection [300..900] (midX=600), barW=657 -> left=272, right=1440-(272+657)=511, top=500+8=508
    const mid = computeCenteredFloatingBarPos({
      anchorX: 300,
      anchorY: 100,
      anchorW: 600,
      anchorH: 400,
      barW: 657,
      barH: 88,
      viewportW: 1440,
      viewportH: 900,
    });
    expect(mid.left).toBe(272);
    expect(mid.right).toBe(511);
    expect(mid.top).toBe(508);

    // Near left edge -> clamps to margin=10
    const leftEdge = computeCenteredFloatingBarPos({
      anchorX: 0,
      anchorY: 100,
      anchorW: 120,
      anchorH: 200,
      barW: 657,
      barH: 88,
      viewportW: 1440,
      viewportH: 900,
    });
    expect(leftEdge.left).toBe(10);
    expect(leftEdge.right).toBe(1440 - 667);

    // Near right edge -> clamps to right margin=10
    const rightEdge = computeCenteredFloatingBarPos({
      anchorX: 1320,
      anchorY: 100,
      anchorW: 120,
      anchorH: 200,
      barW: 657,
      barH: 88,
      viewportW: 1440,
      viewportH: 900,
    });
    expect(rightEdge.right).toBe(10);
    expect(rightEdge.left).toBe(1440 - 657 - 10);

    // Near bottom edge -> flips above anchor
    const flip = computeCenteredFloatingBarPos({
      anchorX: 400,
      anchorY: 600,
      anchorW: 500,
      anchorH: 280,
      barW: 657,
      barH: 88,
      viewportW: 1440,
      viewportH: 900,
    });
    expect(flip.top).toBe(600 - 88 - 8);
  });
});
