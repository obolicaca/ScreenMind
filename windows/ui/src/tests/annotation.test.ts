import { describe, expect, it } from 'vitest';
import {
  ANNOTATION_HISTORY_LIMIT,
  constrainShapeBox,
  hitTestAnnotation,
  nextStepNumber,
  pushAnnotationHistory,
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
});
