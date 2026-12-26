import React, { useEffect, useRef, useState } from 'react';
import { safeListen } from '../shared/tauriBridge';

interface Stroke {
  points: { x: number; y: number }[];
  color: string;
  width: number;
}

/**
 * Capturable transparent overlay placed directly over the active recording region.
 * Intentionally NOT excluded from capture (`WDA_EXCLUDEFROMCAPTURE` is off) so live
 * freehand annotations drawn during recording are burned directly into the output video.
 * When `drawing` is false, the native Win32 window sets `WS_EX_TRANSPARENT` for click-through.
 */
export const RecorderLiveOverlayWindow: React.FC = () => {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const [drawingEnabled, setDrawingEnabled] = useState(false);
  const strokesRef = useRef<Stroke[]>([]);
  const activeStrokeRef = useRef<Stroke | null>(null);

  const redraw = () => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    const dpr = window.devicePixelRatio || 1;
    const w = Math.max(1, Math.round(window.innerWidth * dpr));
    const h = Math.max(1, Math.round(window.innerHeight * dpr));
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
    }
    const ctx = canvas.getContext('2d');
    if (!ctx) return;
    ctx.clearRect(0, 0, w, h);
    ctx.save();
    ctx.scale(dpr, dpr);
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    const all = activeStrokeRef.current
      ? [...strokesRef.current, activeStrokeRef.current]
      : strokesRef.current;
    for (const st of all) {
      if (st.points.length < 2) continue;
      ctx.strokeStyle = st.color;
      ctx.lineWidth = st.width;
      ctx.beginPath();
      ctx.moveTo(st.points[0].x, st.points[0].y);
      for (let i = 1; i < st.points.length; i += 1) {
        ctx.lineTo(st.points[i].x, st.points[i].y);
      }
      ctx.stroke();
    }
    ctx.restore();
  };

  useEffect(() => {
    let unBrush: (() => void) | undefined;
    let unClear: (() => void) | undefined;
    safeListen<boolean>('screenmind://recorder-live-brush', (enabled) => {
      setDrawingEnabled(Boolean(enabled));
    }).then((fn) => {
      unBrush = fn;
    });
    safeListen<boolean>('screenmind://recorder-live-clear', () => {
      strokesRef.current = [];
      activeStrokeRef.current = null;
      setDrawingEnabled(false);
      redraw();
    }).then((fn) => {
      unClear = fn;
    });
    const onResize = () => redraw();
    window.addEventListener('resize', onResize);
    return () => {
      if (unBrush) unBrush();
      if (unClear) unClear();
      window.removeEventListener('resize', onResize);
    };
  }, []);

  return (
    <canvas
      ref={canvasRef}
      onMouseDown={(e) => {
        if (!drawingEnabled || e.button !== 0) return;
        activeStrokeRef.current = {
          points: [{ x: e.clientX, y: e.clientY }],
          color: '#EF4444',
          width: 4,
        };
        redraw();
      }}
      onMouseMove={(e) => {
        if (!activeStrokeRef.current) return;
        activeStrokeRef.current.points.push({ x: e.clientX, y: e.clientY });
        redraw();
      }}
      onMouseUp={() => {
        if (!activeStrokeRef.current) return;
        strokesRef.current.push(activeStrokeRef.current);
        activeStrokeRef.current = null;
        redraw();
      }}
      style={{
        position: 'fixed',
        inset: 0,
        width: '100vw',
        height: '100vh',
        background: 'transparent',
        cursor: drawingEnabled ? 'crosshair' : 'default',
        pointerEvents: drawingEnabled ? 'auto' : 'none',
      }}
    />
  );
};
