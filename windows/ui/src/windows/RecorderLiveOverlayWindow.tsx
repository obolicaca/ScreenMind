import React, { useEffect, useRef, useState } from 'react';
import { safeInvoke, subscribeEvent } from '../shared/tauriBridge';

interface Stroke {
  points: { x: number; y: number }[];
  color: string;
  width: number;
}

interface Ripple {
  id: number;
  x: number;
  y: number;
  button: string;
  bornAt: number;
}

interface KeyCap {
  id: number;
  label: string;
  bornAt: number;
}

/**
 * Capturable transparent overlay placed directly over the active recording region.
 * Intentionally NOT excluded from capture (`WDA_EXCLUDEFROMCAPTURE` is off) so live
 * freehand annotations, mouse click ripples (`WH_MOUSE_LL`), and keystroke capsules
 * (`WH_KEYBOARD_LL`) burn directly into the recorded video.
 */
export const RecorderLiveOverlayWindow: React.FC = () => {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const [drawingEnabled, setDrawingEnabled] = useState(false);
  const [keyCaps, setKeyCaps] = useState<KeyCap[]>([]);
  const strokesRef = useRef<Stroke[]>([]);
  const activeStrokeRef = useRef<Stroke | null>(null);
  const ripplesRef = useRef<Ripple[]>([]);
  const rafRef = useRef<number | null>(null);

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

    // 1. Freehand live annotations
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

    // 2. Animated expanding click ripples (480ms lifetime)
    const now = performance.now();
    ripplesRef.current = ripplesRef.current.filter((rp) => now - rp.bornAt < 480);
    for (const rp of ripplesRef.current) {
      const progress = (now - rp.bornAt) / 480;
      const radius = 10 + progress * 28;
      const alpha = (1 - progress) * 0.85;
      ctx.beginPath();
      ctx.arc(rp.x, rp.y, radius, 0, Math.PI * 2);
      ctx.strokeStyle = rp.button === 'right' ? `rgba(245, 158, 11, ${alpha})` : `rgba(56, 189, 248, ${alpha})`;
      ctx.lineWidth = 3;
      ctx.stroke();
      ctx.beginPath();
      ctx.arc(rp.x, rp.y, radius * 0.45, 0, Math.PI * 2);
      ctx.fillStyle = rp.button === 'right' ? `rgba(245, 158, 11, ${alpha * 0.32})` : `rgba(56, 189, 248, ${alpha * 0.32})`;
      ctx.fill();
    }

    ctx.restore();
    if (ripplesRef.current.length > 0) {
      rafRef.current = window.requestAnimationFrame(redraw);
    } else {
      rafRef.current = null;
    }
  };

  useEffect(() => {
    // Hydrate initial drawing state on mount so first brush toggle is NEVER lost to creation race!
    safeInvoke<{ drawing?: boolean }>('get_recording_live_status').then((st) => {
      if (st && typeof st.drawing === 'boolean') {
        setDrawingEnabled(st.drawing);
      }
    });

    const keyTimers = new Set<number>();

    const unBrush = subscribeEvent<boolean>('screenmind://recorder-live-brush', (enabled) => {
      setDrawingEnabled(Boolean(enabled));
    });
    const unClear = subscribeEvent<boolean>('screenmind://recorder-live-clear', () => {
      strokesRef.current = [];
      activeStrokeRef.current = null;
      setDrawingEnabled(false);
      redraw();
    });
    const unRipple = subscribeEvent<{ x: number; y: number; button: string }>('screenmind://recorder-click-ripple', (ev) => {
      if (!ev) return;
      ripplesRef.current.push({ id: Date.now() + Math.random(), x: ev.x, y: ev.y, button: ev.button || 'left', bornAt: performance.now() });
      if (rafRef.current === null) redraw();
    });
    const unKey = subscribeEvent<{ label: string }>('screenmind://recorder-keystroke', (ev) => {
      if (!ev?.label) return;
      const id = Date.now() + Math.random();
      setKeyCaps((prev) => [...prev.slice(-3), { id, label: ev.label, bornAt: Date.now() }]);
      const timerId = window.setTimeout(() => {
        keyTimers.delete(timerId);
        setKeyCaps((prev) => prev.filter((k) => k.id !== id));
      }, 1450);
      keyTimers.add(timerId);
    });

    const onResize = () => redraw();
    window.addEventListener('resize', onResize);
    return () => {
      unBrush();
      unClear();
      unRipple();
      unKey();
      keyTimers.forEach((tid) => window.clearTimeout(tid));
      keyTimers.clear();
      if (rafRef.current !== null) window.cancelAnimationFrame(rafRef.current);
      window.removeEventListener('resize', onResize);
    };
  }, []);

  return (
    <div style={{ position: 'fixed', inset: 0, pointerEvents: 'none', overflow: 'hidden' }}>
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
      {keyCaps.length > 0 && (
        <div
          style={{
            position: 'fixed',
            bottom: 24,
            left: '50%',
            transform: 'translateX(-50%)',
            display: 'flex',
            gap: 6,
            pointerEvents: 'none',
            zIndex: 40,
          }}
        >
          {keyCaps.map((k) => (
            <span
              key={k.id}
              style={{
                padding: '6px 12px',
                borderRadius: 8,
                background: 'rgba(20, 22, 26, 0.88)',
                border: '1px solid rgba(255, 255, 255, 0.22)',
                color: '#FFFFFF',
                fontFamily: 'var(--font-mono)',
                fontSize: 13.5,
                fontWeight: 600,
                boxShadow: '0 4px 14px rgba(0,0,0,0.35)',
              }}
            >
              {k.label}
            </span>
          ))}
        </div>
      )}
    </div>
  );
};

/**
 * Excluded-from-capture (`WDA_EXCLUDEFROMCAPTURE` + `WS_EX_TRANSPARENT`) border window
 * framing the live recording region (1:1 parity with macOS `RecordingBorderOverlayView`):
 * - Crisp theme-matched border (`--sm-selection` solid when recording, `--sm-status-warning` dashed when paused)
 * - Subtle contrast halo under the border so it stays readable on any light/dark wallpaper
 * - Top-left charcoal `● REC 00:xx` / `● PAUSED 00:xx` pill sitting cleanly outside above the frame.
 */
export const RecorderBorderWindow: React.FC = () => {
  const [paused, setPaused] = useState(false);
  const [elapsed, setElapsed] = useState(0);
  const [badgeOutside, setBadgeOutside] = useState(true);

  useEffect(() => {
    const unsub = subscribeEvent<boolean>('screenmind://recorder-border-layout', (outside) => {
      setBadgeOutside(Boolean(outside));
    });
    const poll = () => {
      safeInvoke<{ active: boolean; paused: boolean; elapsedSecs: number }>('get_recording_live_status').then((st) => {
        if (!st) return;
        setPaused(st.paused);
        setElapsed(Math.floor(st.elapsedSecs || 0));
      });
    };
    poll();
    const id = window.setInterval(poll, 280);
    return () => {
      unsub();
      window.clearInterval(id);
    };
  }, []);

  const mm = String(Math.floor(elapsed / 60)).padStart(2, '0');
  const ss = String(elapsed % 60).padStart(2, '0');
  const frameTop = badgeOutside ? 28 : 0;

  return (
    <div style={{ position: 'fixed', inset: 0, pointerEvents: 'none', background: 'transparent' }}>
      {/* Top-left charcoal `● REC / PAUSED 00:xx` pill matching macOS RecordingBorderOverlayView */}
      <div
        className="tabular"
        style={{
          position: 'fixed',
          top: badgeOutside ? 3 : 6,
          left: badgeOutside ? 6 : 8,
          height: 22,
          padding: '0 8px',
          borderRadius: 6,
          background: 'rgba(28, 28, 30, 0.90)',
          border: '1px solid rgba(255, 255, 255, 0.14)',
          color: '#FFFFFF',
          fontFamily: 'var(--font-mono)',
          fontSize: 10.5,
          fontWeight: 600,
          display: 'inline-flex',
          alignItems: 'center',
          gap: 5,
          zIndex: 2,
        }}
      >
        <span
          style={{
            width: 7,
            height: 7,
            borderRadius: '50%',
            background: paused ? 'var(--sm-status-warning)' : '#EF4444',
            display: 'inline-block',
            flexShrink: 0,
          }}
        />
        <span style={{ fontSize: 10, fontWeight: 700, letterSpacing: '0.02em' }}>
          {paused ? 'PAUSED' : 'REC'}
        </span>
        <span style={{ opacity: 0.94 }}>
          {mm}:{ss}
        </span>
      </div>

      {/* Crisp theme-matched SVG recording frame with contrast halo (solid when REC, dashed [6,4] when PAUSED) */}
      <svg
        width="100%"
        height={`calc(100% - ${frameTop}px)`}
        style={{
          position: 'fixed',
          left: 0,
          top: frameTop,
          right: 0,
          bottom: 0,
          width: '100%',
          height: `calc(100% - ${frameTop}px)`,
          display: 'block',
          overflow: 'visible',
        }}
      >
        <rect
          x="1.5"
          y="1.5"
          width="calc(100% - 3px)"
          height="calc(100% - 3px)"
          rx="2"
          fill="none"
          stroke="var(--sm-selection-halo)"
          strokeWidth="4"
          strokeDasharray={paused ? '6 4' : undefined}
        />
        <rect
          x="1.5"
          y="1.5"
          width="calc(100% - 3px)"
          height="calc(100% - 3px)"
          rx="2"
          fill="none"
          stroke={paused ? 'var(--sm-status-warning)' : 'var(--sm-selection)'}
          strokeWidth="2.4"
          strokeDasharray={paused ? '6 4' : undefined}
        />
      </svg>
    </div>
  );
};
