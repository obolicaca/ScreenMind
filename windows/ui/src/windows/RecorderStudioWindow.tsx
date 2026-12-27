import React, { useEffect, useRef, useState } from 'react';
import { convertFileSrc } from '@tauri-apps/api/core';
import { getCurrentWindow } from '@tauri-apps/api/window';
import { WindowBrandBadge } from '../shared/BrandLogo';
import { ThemedSwitch } from '../shared/components';
import { CustomIcon, SfIcon } from '../shared/Icons';
import { PLAYBACK_RATES, t } from '../shared/i18n';
import {
  CompactPopover,
  emitExportToast,
  emitToast,
  handleTitlebarDoubleClick,
  handleTitlebarMouseDown,
  WindowCaptionControls,
} from '../shared/Primitives';
import { isTauriRuntime, safeInvoke, subscribeEvent, syncWindowMinSize } from '../shared/tauriBridge';
import type { AppLanguageId, AppLogoStyleId, AppThemeId } from '../shared/types';

interface TimelineSegment {
  id: string;
  startSec: number;
  endSec: number;
  excluded: boolean;
}

const ASPECT_PRESETS = ['全屏', '自由框选', '16:9', '9:16', '4:3', '3:4', '1:1', '21:9'] as const;

const BACKDROP_STYLES: Record<'none' | 'soft_gray' | 'obsidian' | 'warm_apricot', string> = {
  none: 'transparent',
  soft_gray: 'linear-gradient(135deg, #F3F4F6, #E5E7EB)',
  obsidian: 'linear-gradient(135deg, #27272A, #111827)',
  warm_apricot: 'linear-gradient(135deg, #FFF4EB, #FDE0CC)',
};

/**
 * Exact 1:1 port of `screenmind-ui-blueprint-pure.html` Section 08:
 * - Stage 1 Setup: solid `0.75px` Rule-of-Thirds + 8×(`9×9 r=2.5`) handles + shadowless dual-row bar (`7×7` solid start dot) + dark `112×112 r=22` countdown
 * - Stage 3 `1120×680` Studio:
 *   - Titlebar `316×30` (`photo.on.rectangle` / `video`) equal-width center switch
 *   - Left 50%: Player + Scrubber + Playback Strip (compact `0.5x..2x` + 9-speed `3×3` popover + 4 actions) + Multi-Segment Timeline with playhead (`8×6` cap + `2×44` bar) and `4.5×42` accentInk handles
 *   - 5px `.sm-split-divider`
 *   - Right 50%: `40px` Quick Toolbar (`.sm-toolbar-40`) + Encoding Card + Beautification Card (`28×22` gradient swatches) + Pinned Export Card (`16.5pt` bold estimate, `copy_squares` Copy + `arrow.down.to.line` 36px Export CTA) + `268px` Delete Confirm Popover.
 */
interface RecordingClipMeta {
  recordingId?: number;
  path: string;
  posterPath?: string | null;
  previewReady?: boolean;
  width: number;
  height: number;
  fps: number;
  durationSecs: number;
  hasAudio?: boolean;
  clickRipple?: boolean;
  keystrokeHud?: boolean;
}

const MIN_SEG_SECS = 0.15;

function formatClock(secs: number): string {
  const s = Math.max(0, secs);
  const mins = Math.floor(s / 60);
  const rem = s - mins * 60;
  return `${String(mins).padStart(2, '0')}:${rem.toFixed(1).padStart(4, '0')}`;
}

export const RecorderStudioWindow: React.FC<{
  lang: AppLanguageId;
  theme?: AppThemeId;
  logo?: AppLogoStyleId;
  defaultRecordingFormat?: string;
  recordingFps?: 30 | 60;
  captureSystemAudio?: boolean;
  exportSaveMode?: 'default_directory' | 'ask_every_time';
}> = ({
  lang,
  theme = 'mist_frosted',
  logo = 's_flow_flame',
  defaultRecordingFormat = 'mp4_h264',
  recordingFps = 60,
  captureSystemAudio = true,
  exportSaveMode = 'default_directory',
}) => {
  const normalizedInitFmt = (
    ['mp4_h264', 'mp4_hevc', 'mov', 'gif'].includes(defaultRecordingFormat)
      ? defaultRecordingFormat
      : 'mp4_h264'
  ) as 'mp4_h264' | 'mp4_hevc' | 'mov' | 'gif';
  const [stage, setStage] = useState<'setup' | 'studio_gif' | 'studio_video'>(
    normalizedInitFmt === 'gif' ? 'studio_gif' : 'studio_video',
  );
  const [windowPinned, setWindowPinned] = useState(false);
  const [clipMeta, setClipMeta] = useState<RecordingClipMeta | null>(null);
  const videoRef = useRef<HTMLVideoElement | null>(null);
  const cinemaVideoRef = useRef<HTMLVideoElement | null>(null);
  const timelineTrackRef = useRef<HTMLDivElement | null>(null);
  const segmentsRef = useRef<TimelineSegment[]>([]);
  const loopPreviewRef = useRef<boolean>(true);
  const totalDurRef = useRef<number>(12.3);
  const countdownTimersRef = useRef<number[]>([]);
  const [aspectPreset, setAspectPreset] = useState<string>('自由框选');
  const [sysAudio, setSysAudio] = useState(captureSystemAudio);
  const [micAudio, setMicAudio] = useState(false);
  const [clickRipple, setClickRipple] = useState(true);
  const [keystrokeHud, setKeystrokeHud] = useState(true);
  const [countdownOn, setCountdownOn] = useState(true);
  const [countdownVal, setCountdownVal] = useState<number | null>(null);
  const [fps, setFps] = useState<30 | 60>(recordingFps);

  // Stage 3 Studio state
  const [playing, setPlaying] = useState(false);
  const [playheadPct, setPlayheadPct] = useState(0);
  const [scrubbingTrack, setScrubbingTrack] = useState(false);
  const [cinemaOpen, setCinemaOpen] = useState(false);
  const [rate, setRate] = useState<number>(1.0);
  const [speedPopoverOpen, setSpeedPopoverOpen] = useState(false);
  const [deletePopoverOpen, setDeletePopoverOpen] = useState(false);
  const [beautifyPreview, setBeautifyPreview] = useState(true);
  const [loopPreview, setLoopPreview] = useState(true);
  const [mutePreview, setMutePreview] = useState(false);

  const [format, setFormat] = useState<'mp4_h264' | 'mp4_hevc' | 'mov' | 'gif'>(normalizedInitFmt);
  const [quality, setQuality] = useState<'original' | 'standard' | 'compact'>('standard');
  const [gifFps, setGifFps] = useState<10 | 15 | 24 | 30>(15);
  const [gifScale, setGifScale] = useState<100 | 75 | 50>(75);
  const [gifPalette, setGifPalette] = useState<256 | 128 | 64>(256);
  const [gifLoopForever, setGifLoopForever] = useState(true);
  const [dedupGif, setDedupGif] = useState(true);
  const [includeAudio, setIncludeAudio] = useState(true);
  const [backdrop, setBackdrop] = useState<'none' | 'soft_gray' | 'obsidian' | 'warm_apricot'>('none');
  const [paddingPx, setPaddingPx] = useState(0);

  const [segments, setSegments] = useState<TimelineSegment[]>([
    { id: 'seg-1', startSec: 0, endSec: 12.3, excluded: false },
  ]);
  const [timelineUndoStack, setTimelineUndoStack] = useState<TimelineSegment[][]>([]);
  const [selectedSegId, setSelectedSegId] = useState('seg-1');
  const [draggingBoundary, setDraggingBoundary] = useState<number | null>(null);
  const [draggingOuterEdge, setDraggingOuterEdge] = useState<'start' | 'end' | null>(null);

  const [defaultRecordingDir, setDefaultRecordingDir] = useState('%USERPROFILE%\\Videos\\ScreenMind');
  const [lastExportedPath, setLastExportedPath] = useState<string | null>(null);
  const [exportStatus, setExportStatus] = useState('');
  const [exportStatusTone, setExportStatusTone] = useState<'working' | 'success' | 'error'>('success');
  const [exporting, setExporting] = useState(false);
  const [extractingFrame, setExtractingFrame] = useState(false);
  const [recState, setRecState] = useState<'idle' | 'recording' | 'paused'>('idle');
  const [estimatedBytes, setEstimatedBytes] = useState<number>(10_400_000);

  const totalSourceDuration = Math.max(
    0.5,
    clipMeta?.durationSecs ?? segments[segments.length - 1]?.endSec ?? 12.3,
  );
  segmentsRef.current = segments;
  loopPreviewRef.current = loopPreview;
  totalDurRef.current = totalSourceDuration;

  const currentTimeSec = (playheadPct / 100) * totalSourceDuration;
  const keptDuration =
    segments.filter((s) => !s.excluded).reduce((acc, s) => acc + Math.max(0.05, s.endSec - s.startSec), 0) / rate;
  const stitchedElapsed =
    segments
      .filter((s) => !s.excluded)
      .reduce((acc, s) => {
        if (currentTimeSec <= s.startSec) return acc;
        return acc + Math.min(currentTimeSec, s.endSec) - s.startSec;
      }, 0) / rate;

  const seekToTimeSec = (targetSec: number, selectSegment = false) => {
    const dur = Math.max(0.1, totalDurRef.current);
    const clampedSec = Math.max(0, Math.min(dur, targetSec));
    const pct = (clampedSec / dur) * 100;
    setPlayheadPct(pct);
    const v = cinemaOpen ? cinemaVideoRef.current : videoRef.current;
    if (v && Number.isFinite(v.duration) && v.duration > 0) {
      v.currentTime = Math.max(0, Math.min(v.duration, (pct / 100) * v.duration));
    } else if (v) {
      v.currentTime = clampedSec;
    }
    if (selectSegment) {
      const hit = segmentsRef.current.find((s) => clampedSec >= s.startSec && clampedSec <= s.endSec);
      if (hit) setSelectedSegId(hit.id);
    }
  };

  const seekToClientX = (clientX: number, selectSegment = false) => {
    const track = timelineTrackRef.current;
    if (!track) return;
    const rect = track.getBoundingClientRect();
    const ratio = Math.max(0, Math.min(1, (clientX - rect.left) / Math.max(1, rect.width)));
    seekToTimeSec(ratio * totalDurRef.current, selectSegment);
  };

  const syncPlayheadFromVideo = (v: HTMLVideoElement | null) => {
    if (!v) return;
    const dur =
      Number.isFinite(v.duration) && v.duration > 0.05 ? v.duration : Math.max(0.1, totalDurRef.current);
    const segs = segmentsRef.current;
    const cur = v.currentTime;
    const inExcluded = segs.find((s) => s.excluded && cur >= s.startSec && cur < s.endSec);
    if (inExcluded) {
      const nextKept = segs.find((s) => !s.excluded && s.startSec >= inExcluded.endSec - 0.02);
      if (nextKept) {
        v.currentTime = Math.min(dur, nextKept.startSec);
        setPlayheadPct(Math.max(0, Math.min(100, (nextKept.startSec / dur) * 100)));
        return;
      }
      if (loopPreviewRef.current) {
        const firstKept = segs.find((s) => !s.excluded);
        if (firstKept) {
          v.currentTime = Math.min(dur, firstKept.startSec);
          setPlayheadPct(Math.max(0, Math.min(100, (firstKept.startSec / dur) * 100)));
          return;
        }
      } else {
        v.pause();
        setPlaying(false);
        return;
      }
    }
    const lastKept = [...segs].reverse().find((s) => !s.excluded);
    if (lastKept && cur >= lastKept.endSec - 0.015) {
      if (loopPreviewRef.current) {
        const firstKept = segs.find((s) => !s.excluded);
        if (firstKept) {
          v.currentTime = Math.min(dur, firstKept.startSec);
          setPlayheadPct(Math.max(0, Math.min(100, (firstKept.startSec / dur) * 100)));
          return;
        }
      } else {
        v.pause();
        setPlaying(false);
        setPlayheadPct(Math.max(0, Math.min(100, (lastKept.endSec / dur) * 100)));
        return;
      }
    }
    setPlayheadPct(Math.max(0, Math.min(100, (cur / dur) * 100)));
  };

  useEffect(() => {
    setSysAudio(captureSystemAudio);
  }, [captureSystemAudio]);

  useEffect(() => {
    setFps(recordingFps);
  }, [recordingFps]);

  useEffect(() => {
    if (['mp4_h264', 'mp4_hevc', 'mov', 'gif'].includes(defaultRecordingFormat)) {
      const f = defaultRecordingFormat as 'mp4_h264' | 'mp4_hevc' | 'mov' | 'gif';
      setFormat(f);
      if (f === 'gif') setStage('studio_gif');
      else setStage((s) => (s === 'setup' ? 'setup' : 'studio_video'));
    }
  }, [defaultRecordingFormat]);

  // Invalidate cached export path whenever any timeline or encoding parameter changes so Copy never copies stale output
  useEffect(() => {
    setLastExportedPath(null);
  }, [
    format,
    stage,
    segments,
    rate,
    quality,
    fps,
    includeAudio,
    backdrop,
    paddingPx,
    gifFps,
    gifScale,
    gifPalette,
    gifLoopForever,
    dedupGif,
  ]);

  useEffect(() => {
    safeInvoke<string>('resolve_export_directory', { category: 'recording' }).then((p) => {
      if (p) setDefaultRecordingDir(p);
    });
  }, []);

  useEffect(() => {
    const applyMeta = (meta: RecordingClipMeta | null) => {
      if (!meta) return;
      setClipMeta(meta);
      setStage((cur) => {
        if (cur === 'studio_gif') return 'studio_gif';
        return defaultRecordingFormat === 'gif' ? 'studio_gif' : 'studio_video';
      });
      setRecState('idle');
      setLastExportedPath(null);
      setExportStatus('');
      const dur = Math.max(0.5, Number(meta.durationSecs.toFixed(2)));
      setSegments([{ id: 'seg-1', startSec: 0, endSec: dur, excluded: false }]);
      setTimelineUndoStack([]);
      setSelectedSegId('seg-1');
      setPlayheadPct(0);
      if (meta.fps === 30 || meta.fps === 60) setFps(meta.fps);
    };
    safeInvoke<RecordingClipMeta | null>('get_last_recording_info').then(applyMeta);
    const unsubFinished = subscribeEvent<RecordingClipMeta>('screenmind://recording-finished', applyMeta);
    const unsubPreviewReady = subscribeEvent<{ recordingId?: number; path: string }>(
      'screenmind://recording-preview-ready',
      (data) => {
        if (!data?.path) return;
        setClipMeta((prev) => {
          if (!prev) return prev;
          if (data.recordingId && prev.recordingId && data.recordingId !== prev.recordingId) {
            return prev;
          }
          return { ...prev, path: data.path, previewReady: true };
        });
      },
    );
    return () => {
      unsubFinished();
      unsubPreviewReady();
      countdownTimersRef.current.forEach((id) => window.clearTimeout(id));
      countdownTimersRef.current = [];
    };
  }, [defaultRecordingFormat]);

  useEffect(() => {
    const activeVideo = cinemaOpen ? cinemaVideoRef.current : videoRef.current;
    const inactiveVideo = cinemaOpen ? videoRef.current : cinemaVideoRef.current;
    if (inactiveVideo) {
      inactiveVideo.pause();
    }
    if (!activeVideo) return;
    activeVideo.playbackRate = rate;
    activeVideo.loop = loopPreview;
    activeVideo.muted = mutePreview;
    if (playing) {
      // If playhead currently sits inside an excluded segment or at the very end, jump to next/first kept segment.
      const dur =
        Number.isFinite(activeVideo.duration) && activeVideo.duration > 0.05
          ? activeVideo.duration
          : totalDurRef.current;
      const segs = segmentsRef.current;
      const cur = (playheadPct / 100) * dur;
      const inKept = segs.some((s) => !s.excluded && cur >= s.startSec && cur < s.endSec - 0.03);
      if (!inKept) {
        const targetSeg =
          segs.find((s) => !s.excluded && s.startSec >= cur - 0.02) || segs.find((s) => !s.excluded);
        if (targetSeg) {
          activeVideo.currentTime = Math.min(dur, targetSeg.startSec);
          setPlayheadPct(Math.max(0, Math.min(100, (targetSeg.startSec / Math.max(0.1, dur)) * 100)));
        }
      } else if (Math.abs(activeVideo.currentTime - cur) > 0.08) {
        activeVideo.currentTime = cur;
      }
      activeVideo.play().catch(() => {});
    } else {
      activeVideo.pause();
    }
  }, [playing, rate, loopPreview, mutePreview, cinemaOpen]);

  // Smooth 60fps playhead & timer synchronization during playback (HTML onTimeUpdate alone ticks only ~4fps!)
  useEffect(() => {
    if (!playing || scrubbingTrack) return;
    let rafId = 0;
    const tick = () => {
      const v = cinemaOpen ? cinemaVideoRef.current : videoRef.current;
      if (v && !v.paused && !v.ended) {
        syncPlayheadFromVideo(v);
      }
      rafId = window.requestAnimationFrame(tick);
    };
    rafId = window.requestAnimationFrame(tick);
    return () => window.cancelAnimationFrame(rafId);
  }, [playing, scrubbingTrack, cinemaOpen]);

  const commitSegments = (updater: (prev: TimelineSegment[]) => TimelineSegment[] | null) => {
    setSegments((prev) => {
      const next = updater(prev);
      if (!next) return prev;
      setTimelineUndoStack((st) => [...st.slice(-29), prev]);
      return next;
    });
  };

  const handleUndoTimeline = () => {
    setTimelineUndoStack((st) => {
      if (st.length === 0) return st;
      const last = st[st.length - 1];
      setSegments(last);
      if (last.length > 0) setSelectedSegId(last[0].id);
      return st.slice(0, -1);
    });
  };

  const splitAtPlayheadOrSelected = () => {
    commitSegments((prev) => {
      // First try exact playhead position
      const t = Number(currentTimeSec.toFixed(2));
      const hitIdx = prev.findIndex(
        (s) => t - s.startSec >= MIN_SEG_SECS && s.endSec - t >= MIN_SEG_SECS,
      );
      if (hitIdx >= 0) {
        const seg = prev[hitIdx];
        const next = [...prev];
        const rightId = `seg-${Date.now()}-${hitIdx}`;
        next.splice(
          hitIdx,
          1,
          { id: seg.id, startSec: seg.startSec, endSec: t, excluded: seg.excluded },
          { id: rightId, startSec: t, endSec: seg.endSec, excluded: seg.excluded },
        );
        setSelectedSegId(rightId);
        return next;
      }
      // Fallback: split selected segment at midpoint (with >= 0.15s protection)
      const idx = prev.findIndex((s) => s.id === selectedSegId);
      if (idx < 0) return null;
      const seg = prev[idx];
      if (seg.endSec - seg.startSec < MIN_SEG_SECS * 2) return null;
      const mid = Number(((seg.startSec + seg.endSec) / 2).toFixed(2));
      const next = [...prev];
      const rightId = `seg-${Date.now()}-${idx}`;
      next.splice(
        idx,
        1,
        { id: seg.id, startSec: seg.startSec, endSec: mid, excluded: seg.excluded },
        { id: rightId, startSec: mid, endSec: seg.endSec, excluded: seg.excluded },
      );
      setSelectedSegId(rightId);
      return next;
    });
  };

  const toggleExcludeSegment = (segId: string) => {
    commitSegments((prev) => {
      const target = prev.find((s) => s.id === segId);
      if (!target) return null;
      const keptCount = prev.filter((s) => !s.excluded).length;
      if (!target.excluded && keptCount <= 1) {
        emitToast(t(lang, '至少保留 1 个有效视频片段', 'At least 1 segment must remain kept'));
        return null;
      }
      return prev.map((s) => (s.id === segId ? { ...s, excluded: !s.excluded } : s));
    });
  };

  // Drag segment boundary handle to trim adjacent segments cleanly (>= 0.15s min duration)
  useEffect(() => {
    if (draggingBoundary === null) return;
    const onMove = (e: MouseEvent) => {
      const track = timelineTrackRef.current;
      if (!track) return;
      const rect = track.getBoundingClientRect();
      const pct = Math.max(0, Math.min(1, (e.clientX - rect.left) / Math.max(1, rect.width)));
      const t = Number((pct * totalSourceDuration).toFixed(2));
      setSegments((prev) => {
        if (draggingBoundary <= 0 || draggingBoundary >= prev.length) return prev;
        const left = prev[draggingBoundary - 1];
        const right = prev[draggingBoundary];
        const clamped = Math.max(left.startSec + MIN_SEG_SECS, Math.min(right.endSec - MIN_SEG_SECS, t));
        const next = [...prev];
        next[draggingBoundary - 1] = { ...left, endSec: clamped };
        next[draggingBoundary] = { ...right, startSec: clamped };
        return next;
      });
    };
    const onUp = () => setDraggingBoundary(null);
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [draggingBoundary, totalSourceDuration]);

  // Drag outer start/end trim handles on first/last segment (>= 0.15s min duration)
  useEffect(() => {
    if (!draggingOuterEdge) return;
    const onMove = (e: MouseEvent) => {
      const track = timelineTrackRef.current;
      if (!track) return;
      const rect = track.getBoundingClientRect();
      const pct = Math.max(0, Math.min(1, (e.clientX - rect.left) / Math.max(1, rect.width)));
      const t = Number((pct * totalSourceDuration).toFixed(2));
      setSegments((prev) => {
        if (prev.length === 0) return prev;
        const next = [...prev];
        if (draggingOuterEdge === 'start') {
          const first = next[0];
          const clamped = Math.max(0, Math.min(first.endSec - MIN_SEG_SECS, t));
          next[0] = { ...first, startSec: clamped };
        } else {
          const lastIdx = next.length - 1;
          const last = next[lastIdx];
          const clamped = Math.min(totalSourceDuration, Math.max(last.startSec + MIN_SEG_SECS, t));
          next[lastIdx] = { ...last, endSec: clamped };
        }
        return next;
      });
    };
    const onUp = () => setDraggingOuterEdge(null);
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [draggingOuterEdge, totalSourceDuration]);

  // Continuous playhead drag scrubbing on timeline track
  useEffect(() => {
    if (!scrubbingTrack) return;
    const onMove = (e: MouseEvent) => {
      seekToClientX(e.clientX, false);
    };
    const onUp = () => setScrubbingTrack(false);
    window.addEventListener('mousemove', onMove);
    window.addEventListener('mouseup', onUp);
    return () => {
      window.removeEventListener('mousemove', onMove);
      window.removeEventListener('mouseup', onUp);
    };
  }, [scrubbingTrack, cinemaOpen]);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if ((e.target as HTMLElement).tagName === 'INPUT') return;
      if (e.key === 'Escape') {
        if (countdownVal !== null) {
          e.preventDefault();
          countdownTimersRef.current.forEach((id) => window.clearTimeout(id));
          countdownTimersRef.current = [];
          setCountdownVal(null);
        } else if (speedPopoverOpen) {
          e.preventDefault();
          setSpeedPopoverOpen(false);
        } else if (deletePopoverOpen) {
          e.preventDefault();
          setDeletePopoverOpen(false);
        } else if (cinemaOpen) {
          e.preventDefault();
          setCinemaOpen(false);
        }
      } else if (e.key.toLowerCase() === 'f' && stage !== 'setup') {
        e.preventDefault();
        setCinemaOpen((v) => !v);
      } else if (e.key === ' ' && stage !== 'setup') {
        e.preventDefault();
        setPlaying((p) => !p);
      } else if (e.key.toLowerCase() === 's' && !e.ctrlKey && stage !== 'setup') {
        e.preventDefault();
        splitAtPlayheadOrSelected();
      } else if ((e.key === 'Backspace' || e.key === 'Delete') && stage !== 'setup') {
        e.preventDefault();
        toggleExcludeSegment(selectedSegId);
      } else if (e.ctrlKey && e.key.toLowerCase() === 'z' && stage !== 'setup') {
        e.preventDefault();
        handleUndoTimeline();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [cinemaOpen, stage, selectedSegId, currentTimeSec, segments, countdownVal, speedPopoverOpen, deletePopoverOpen]);

  useEffect(() => {
    const isGif = stage === 'studio_gif' || format === 'gif';
    const w = clipMeta?.width || 1920;
    const h = clipMeta?.height || 1080;
    safeInvoke<number>('estimate_recording_size', {
      durationSecs: keptDuration,
      width: isGif ? Math.round((w * gifScale) / 100) : w,
      height: isGif ? Math.round((h * gifScale) / 100) : h,
      fps: isGif ? gifFps : fps,
      isGif,
    }).then((bytes) => {
      if (typeof bytes === 'number' && bytes > 0) setEstimatedBytes(bytes);
      else setEstimatedBytes(Math.round(keptDuration * (isGif ? 845_000 : 1_150_000)));
    });
  }, [keptDuration, stage, format, gifFps, gifScale, fps, clipMeta?.width, clipMeta?.height]);

  const computeSetupCaptureRegion = () => {
    const sw = typeof window !== 'undefined' && window.screen?.width ? window.screen.width : 1920;
    const sh = typeof window !== 'undefined' && window.screen?.height ? window.screen.height : 1080;
    if (aspectPreset === '全屏') return { x: 0, y: 0, width: 0, height: 0 };
    const ratioMap: Record<string, number> = {
      '16:9': 16 / 9,
      '9:16': 9 / 16,
      '4:3': 4 / 3,
      '3:4': 3 / 4,
      '1:1': 1,
      '21:9': 21 / 9,
    };
    const r = ratioMap[aspectPreset];
    if (!r) return { x: 0, y: 0, width: 0, height: 0 };
    let w = Math.round(sw * 0.72);
    let h = Math.round(w / r);
    if (h > Math.round(sh * 0.75)) {
      h = Math.round(sh * 0.75);
      w = Math.round(h * r);
    }
    return {
      x: Math.max(0, Math.round((sw - w) / 2)),
      y: Math.max(0, Math.round((sh - h) / 2)),
      width: Math.max(160, w),
      height: Math.max(120, h),
    };
  };

  const handleStartRecording = async () => {
    try {
      const region = computeSetupCaptureRegion();
      if (isTauriRuntime()) {
        await getCurrentWindow().hide().catch(() => {});
        await new Promise((r) => window.setTimeout(r, 140));
      }
      const dims = await safeInvoke<[number, number, number]>('start_screen_recording', {
        x: region.x,
        y: region.y,
        width: region.width,
        height: region.height,
        fps: format === 'gif' ? gifFps : fps,
        includeSystemAudio: sysAudio,
        includeMicAudio: micAudio,
        clickRipple,
        keystrokeHud,
      });
      setRecState('recording');
      if (dims) {
        await safeInvoke('open_recorder_hud');
        setExportStatus(t(lang, `录制中 ${dims[0]}×${dims[1]} @ ${dims[2]}fps`, `Recording ${dims[0]}×${dims[1]} @ ${dims[2]}fps`));
      } else {
        setExportStatus(t(lang, '预览模式：录制已模拟启动', 'Preview mode: recording simulated'));
      }
    } catch (e) {
      setExportStatus(String(e));
    }
  };

  const handleExport = async (mode: 'quick' | 'save_as' = 'quick'): Promise<string | null> => {
    if (exporting) return null;
    setExporting(true);
    setExportStatusTone('working');
    setExportStatus(t(lang, '正在硬件编码导出…', 'Exporting…'));
    try {
      const isGif = stage === 'studio_gif' || format === 'gif';
      const path = await safeInvoke<string | null>('export_recorded_clip', {
        req: {
          format: isGif ? 'gif' : format,
          quality,
          fps: isGif ? gifFps : fps,
          rate,
          includeAudio,
          backdrop,
          paddingPx: backdrop === 'none' ? 0 : Math.max(12, paddingPx || 24),
          segments,
          gifScale,
          gifPalette,
          gifLoopForever,
          gifDedup: dedupGif,
          exportMode: mode,
        },
      });
      if (path) {
        setLastExportedPath(path);
        setExportStatusTone('success');
        setExportStatus(t(lang, `已导出：${path}`, `Exported: ${path}`));
        emitExportToast(t(lang, '导出成功并已入库剪贴板', 'Exported & added to Clipboard'), path, lang, (p) => {
          void safeInvoke('reveal_in_explorer', { path: p });
        });
        return path;
      }
      if (mode === 'save_as') {
        setExportStatusTone('working');
        setExportStatus(t(lang, '已取消另存为', 'Save cancelled'));
      } else {
        setExportStatusTone('error');
        setExportStatus(t(lang, '请先完成一段录屏再导出', 'Record a clip first to export'));
      }
      return null;
    } catch (e) {
      const msg = String(e);
      setExportStatusTone('error');
      setExportStatus(msg);
      emitToast(msg, { tone: 'error' });
      return null;
    } finally {
      setExporting(false);
    }
  };

  const handleCopyExportedFile = async () => {
    let target = lastExportedPath;
    if (!target) {
      target = await handleExport('quick');
    }
    if (!target) return;
    await safeInvoke('write_files_to_clipboard', { paths: [target] });
    emitToast(t(lang, '已复制录屏文件至剪贴板（可直接粘贴文件）', 'Copied recording file to clipboard'));
  };

  const handleFrameAction = async (action: 'copy' | 'pin' | 'ocr' | 'ai') => {
    if (extractingFrame) return;
    setExtractingFrame(true);
    try {
      const framePath = await safeInvoke<string>('extract_recording_frame', {
        timestampSecs: currentTimeSec,
        backdrop: beautifyPreview ? backdrop : 'none',
        paddingPx: backdrop === 'none' || !beautifyPreview ? 0 : Math.max(12, paddingPx || 24),
      });
      if (!framePath) {
        emitToast(t(lang, '当前没有可截帧的录制缓存', 'No recording buffer available'));
        return;
      }
      if (action === 'copy') {
        await safeInvoke('write_image_to_clipboard', {
          path: framePath,
          alsoIngestHistory: true,
          sourceName: 'ScreenMind Recorder',
        });
        emitToast(t(lang, '已截取当前视频帧并复制入库剪贴板', 'Captured frame & copied to clipboard'));
      } else if (action === 'pin') {
        await safeInvoke('create_pin_window', {
          imagePath: framePath,
          x: null,
          y: null,
          width: Math.min(720, Math.round((clipMeta?.width || 960) * 0.6)),
          height: Math.min(480, Math.round((clipMeta?.height || 540) * 0.6)),
        });
        emitToast(t(lang, '已将当前视频帧置顶贴图', 'Pinned current frame'));
      } else {
        const ocr = await safeInvoke<{ text: string }>('run_ocr_on_file', { path: framePath });
        const text = ocr?.text || '';
        await safeInvoke('ingest_capture_to_clipboard', {
          imagePath: framePath,
          ocrText: text || null,
          copyImageToSystem: false,
        });
        await safeInvoke('expand_active_ai_to_split', {
          payload: {
            imagePath: framePath,
            ocrText: text,
            prompt: null,
            messages: [],
            focusAi: action === 'ai',
          },
        });
      }
    } catch (e) {
      emitToast(String(e), { tone: 'error' });
    } finally {
      setExtractingFrame(false);
    }
  };

  const handleVideoTimeUpdate = (sourceEl?: HTMLVideoElement | null) => {
    if (scrubbingTrack) return;
    const v = sourceEl || (cinemaOpen ? cinemaVideoRef.current : videoRef.current);
    syncPlayheadFromVideo(v);
  };

  const handleVideoLoadedMetadata = (v: HTMLVideoElement) => {
    if (Number.isFinite(v.duration) && v.duration > 0.1) {
      const realDur = Number(v.duration.toFixed(2));
      setClipMeta((prev) => (prev && Math.abs(prev.durationSecs - realDur) > 0.08 ? { ...prev, durationSecs: realDur } : prev));
      setSegments((prev) => {
        if (prev.length === 1 && prev[0].startSec === 0 && Math.abs(prev[0].endSec - realDur) > 0.08) {
          return [{ ...prev[0], endSec: realDur }];
        }
        return prev;
      });
    }
  };

  const splitSelectedSegment = splitAtPlayheadOrSelected;
  const toggleExcludeSelected = () => toggleExcludeSegment(selectedSegId);

  const isGIF = stage === 'studio_gif' || format === 'gif';
  const estMb = (estimatedBytes / 1_000_000).toFixed(1);
  const circledNums = ['①', '②', '③', '④', '⑤', '⑥', '⑦', '⑧'];
  const keptSummary = segments
    .map((s, i) => (!s.excluded ? circledNums[i] || `#${i + 1}` : null))
    .filter(Boolean)
    .join('+');

  // L1: Enforce OS min_inner_size 960×580
  useEffect(() => {
    void syncWindowMinSize(960, 580, false);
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
        data-testid="recorder-studio-titlebar"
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
          <strong style={{ fontSize: 13.2, fontWeight: 600, whiteSpace: 'nowrap', overflow: 'hidden', textOverflow: 'ellipsis' }}>{t(lang, '录屏回放与导出', 'Recording Studio')}</strong>
          <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: 'var(--sm-text-secondary)', whiteSpace: 'nowrap', flexShrink: 0 }}>
            {clipMeta ? `${clipMeta.width}×${clipMeta.height}` : '1920×1080'} · {clipMeta?.fps || fps}fps
          </span>
        </div>

        {/* Exact 316×30 (ZH) / 296×30 (EN) Equal-Width Segmented Switch */}
        <div
          style={{
            justifySelf: 'center',
            width: lang === 'zh-Hans' ? 316 : 296,
            height: 30,
            padding: 2,
            borderRadius: 8,
            background: 'var(--sm-control-fill)',
            border: '1px solid var(--sm-border-card)',
            display: 'grid',
            gridTemplateColumns: '1fr 1fr',
          }}
        >
          <button
            type="button"
            onClick={() => { setStage('studio_gif'); setFormat('gif'); }}
            style={{
              borderRadius: 6,
              border: isGIF && stage !== 'setup' ? '0.8px solid var(--sm-border-card)' : 0,
              fontSize: 11.8,
              fontWeight: isGIF && stage !== 'setup' ? 600 : 500,
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: 5,
              background: isGIF && stage !== 'setup' ? 'var(--sm-control-active)' : 'transparent',
              color: isGIF && stage !== 'setup' ? 'var(--sm-text-primary)' : 'var(--sm-text-secondary)',
              cursor: 'pointer',
            }}
          >
            <SfIcon name="photo.on.rectangle" pt={11} /> {t(lang, '转为 GIF 动图', 'Export GIF')}
          </button>
          <button
            type="button"
            onClick={() => { setStage('studio_video'); if (format === 'gif') setFormat('mp4_h264'); }}
            style={{
              borderRadius: 6,
              border: !isGIF && stage !== 'setup' ? '0.8px solid var(--sm-border-card)' : 0,
              fontSize: 11.8,
              fontWeight: !isGIF && stage !== 'setup' ? 600 : 500,
              display: 'inline-flex',
              alignItems: 'center',
              justifyContent: 'center',
              gap: 5,
              background: !isGIF && stage !== 'setup' ? 'var(--sm-control-active)' : 'transparent',
              color: !isGIF && stage !== 'setup' ? 'var(--sm-text-primary)' : 'var(--sm-text-secondary)',
              cursor: 'pointer',
            }}
          >
            <SfIcon name="video" pt={11} /> {t(lang, '导出视频 (MP4 / MOV)', 'Video (MP4 / MOV)')}
          </button>
        </div>

        <div style={{ display: 'flex', gap: 6, alignItems: 'center', justifySelf: 'end', flexShrink: 0 }}>
          <button
            type="button"
            className="sm-secondary-btn"
            style={{ height: 26, fontSize: 11.2 }}
            onClick={async () => {
              if (stage !== 'setup') {
                setPlaying(false);
                await safeInvoke('open_selection_overlay', { mode: 'record' });
              } else {
                setStage('studio_video');
              }
            }}
          >
            {stage === 'setup' ? t(lang, '剪辑工作台', 'Studio') : t(lang, '新建录制', 'New Rec')}
          </button>
          <button type="button" className="sm-tile-28-r7" onClick={() => safeInvoke('open_settings_window', { tab: 'capture' })}>
            <SfIcon name="gearshape" pt={13} />
          </button>
          <button
            type="button"
            className={`sm-tile-28-r7 ${windowPinned ? 'is-soft-active' : ''}`}
            onClick={() => {
              const next = !windowPinned;
              setWindowPinned(next);
              if (isTauriRuntime()) getCurrentWindow().setAlwaysOnTop(next).catch(() => {});
              emitToast(next ? t(lang, '已置顶窗口', 'Window pinned') : t(lang, '已取消置顶', 'Window unpinned'));
            }}
          >
            <SfIcon name={windowPinned ? 'pin.fill' : 'pin'} pt={12.5} />
          </button>
          <span className="sm-vdiv" />
          <WindowCaptionControls lang={lang} />
        </div>
      </div>

      {/* Stage 1: Setup Overlay + Rule-of-Thirds + 9×9 Handles + Shadowless Dual-Row Bar + 112×112 Dark Countdown */}
      {stage === 'setup' ? (
        <div style={{ flex: 1, padding: 20, display: 'flex', flexDirection: 'column', alignItems: 'center', justifyContent: 'center', gap: 14, background: 'rgba(0,0,0,0.28)' }}>
          <div style={{ padding: '7px 14px', borderRadius: 999, background: 'var(--sm-tooltip-bg)', border: '0.8px solid rgba(255,255,255,0.16)', color: 'var(--sm-tooltip-fg)', fontSize: 12, fontWeight: 500 }}>
            {t(lang, '拖动调整录制区域 · 点击「开始录制」进入 3 秒倒计时 · Esc 取消', 'Drag to resize region · Click Start Recording for 3s countdown · Esc cancels')}
          </div>

          {countdownVal !== null ? (
            /* Exact 112×112 r=22 Dark Countdown */
            <div
              style={{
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
              }}
            >
              <strong className="tabular" style={{ fontSize: 52, fontWeight: 700, lineHeight: 1 }}>{countdownVal}</strong>
              <span style={{ fontSize: 10.5, fontWeight: 500, opacity: 0.8 }}>{t(lang, 'Esc 取消', 'Esc to Cancel')}</span>
            </div>
          ) : (
            /* Rule-of-Thirds 0.75px solid + 8×(9×9 r=2.5) Handles */
            <div style={{ position: 'relative', width: 540, maxWidth: '100%', height: 196, border: '2px solid var(--sm-selection)', background: 'rgba(255,255,255,0.05)' }}>
              <div className="tabular" style={{ position: 'absolute', top: -28, left: 0, height: 22, padding: '0 8px', borderRadius: 6, background: 'var(--sm-tooltip-bg)', border: '0.8px solid rgba(255,255,255,0.16)', color: 'var(--sm-tooltip-fg)', fontFamily: 'var(--font-mono)', fontSize: 11, display: 'inline-flex', alignItems: 'center' }}>
                1920 × 1080 px
              </div>
              <div style={{ position: 'absolute', inset: 0, display: 'grid', gridTemplateColumns: '1fr 1fr 1fr', gridTemplateRows: '1fr 1fr 1fr', pointerEvents: 'none' }}>
                {Array.from({ length: 9 }, (_, i) => (
                  <div key={i} style={{ border: '0.75px solid rgba(255,255,255,0.22)' }} />
                ))}
              </div>
              {[
                [0, 0], [50, 0], [100, 0],
                [0, 50], [100, 50],
                [0, 100], [50, 100], [100, 100],
              ].map(([px, py], i) => (
                <span key={i} style={{ position: 'absolute', left: `${px}%`, top: `${py}%`, width: 9, height: 9, marginLeft: -4.5, marginTop: -4.5, borderRadius: 2.5, background: '#fff', border: '1.5px solid var(--sm-selection)' }} />
              ))}
            </div>
          )}

          {/* Shadowless Setup Bar (hasShadow = false, 1px hdiv, 7×7 solid dot Start CTA) */}
          <div className="sm-floating-panel" style={{ padding: '8px 10px', display: 'flex', flexDirection: 'column', gap: 6 }}>
            <div style={{ display: 'flex', alignItems: 'center', gap: 4, flexWrap: 'wrap' }}>
              {ASPECT_PRESETS.map((p) => (
                <button
                  key={p}
                  type="button"
                  onClick={() => setAspectPreset(p)}
                  style={{
                    height: 24,
                    padding: '0 8px',
                    borderRadius: 6,
                    border: 0,
                    background: aspectPreset === p ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                    color: aspectPreset === p ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                    fontSize: 11.2,
                    fontWeight: aspectPreset === p ? 600 : 400,
                    cursor: 'pointer',
                  }}
                >
                  {p}
                </button>
              ))}
              <span className="tabular" style={{ height: 24, padding: '0 7px', borderRadius: 6, background: 'var(--sm-control-fill)', fontFamily: 'var(--font-mono)', fontSize: 10.8, color: 'var(--sm-text-secondary)', display: 'inline-flex', alignItems: 'center', marginLeft: 4 }}>
                1920 × 1080
              </span>
            </div>
            <div className="sm-hdiv" />
            <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
              <button type="button" onClick={() => setSysAudio((v) => !v)} style={{ width: 28, height: 26, borderRadius: 6, border: 0, background: sysAudio ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)', color: sysAudio ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
                <SfIcon name="speaker.wave.2.fill" pt={12.5} />
              </button>
              <button type="button" onClick={() => setMicAudio((v) => !v)} style={{ width: 28, height: 26, borderRadius: 6, border: 0, background: micAudio ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)', color: micAudio ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
                <SfIcon name={micAudio ? 'mic.fill' : 'mic.slash'} pt={12.5} />
              </button>
              <span className="sm-vdiv-16" />
              <button type="button" onClick={() => setClickRipple((v) => !v)} style={{ width: 28, height: 26, borderRadius: 6, border: 0, background: clickRipple ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)', color: clickRipple ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
                <SfIcon name="cursorarrow.click.2" pt={12.5} />
              </button>
              <button type="button" onClick={() => setKeystrokeHud((v) => !v)} style={{ width: 28, height: 26, borderRadius: 6, border: 0, background: keystrokeHud ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)', color: keystrokeHud ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
                <SfIcon name="keyboard.fill" pt={12.5} />
              </button>
              <button type="button" onClick={() => setCountdownOn((v) => !v)} style={{ width: 28, height: 26, borderRadius: 6, border: 0, background: countdownOn ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)', color: countdownOn ? 'var(--sm-accent-ink)' : 'var(--sm-text-secondary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
                <SfIcon name="timer" pt={12.5} />
              </button>
              <button type="button" className="tabular" onClick={() => setFps(fps === 60 ? 30 : 60)} style={{ height: 26, padding: '0 8px', borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', fontFamily: 'var(--font-mono)', fontSize: 11, fontWeight: 600, cursor: 'pointer' }}>
                {fps} fps
              </button>
              <span className="sm-vdiv-16" />
              <button type="button" onClick={() => setStage('studio_video')} style={{ height: 28, padding: '0 10px', borderRadius: 6, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-secondary)', fontSize: 11.8, fontWeight: 500, cursor: 'pointer' }}>
                {t(lang, '取消', 'Cancel')}
              </button>
              <button
                type="button"
                className="sm-primary-btn"
                style={{ height: 28, padding: '0 12px', borderRadius: 6, fontSize: 12, gap: 5 }}
                onClick={() => {
                  if (countdownOn) {
                    countdownTimersRef.current.forEach((id) => window.clearTimeout(id));
                    setCountdownVal(3);
                    countdownTimersRef.current = [
                      window.setTimeout(() => setCountdownVal(2), 1000),
                      window.setTimeout(() => setCountdownVal(1), 2000),
                      window.setTimeout(() => { setCountdownVal(null); void handleStartRecording(); }, 3000),
                    ];
                  } else {
                    void handleStartRecording();
                  }
                }}
              >
                <span style={{ width: 7, height: 7, borderRadius: '50%', background: 'var(--sm-accent-fg)', display: 'inline-block' }} />
                {t(lang, '开始录制', 'Start Recording')}
              </button>
            </div>
          </div>
        </div>
      ) : (
        /* Stage 3: 1120×680 1:1 Multi-Segment Trim & Export Studio */
        <div className="sm-recorder-split-body" style={{ flex: 1, display: 'flex', minHeight: 0, minWidth: 0, containerType: 'inline-size' }}>
          {/* Left 50%: Player + Scrubber + Playback Strip + Playhead Multi-Segment Timeline */}
          <section style={{ flex: 1, minWidth: 0, padding: 12, display: 'flex', flexDirection: 'column', gap: 10, background: 'var(--sm-pane-bg)' }}>
            <div className="sm-card-10" style={{ flex: 1, padding: '14px 14px 8px', display: 'flex', flexDirection: 'column', justifyContent: 'space-between', gap: 8, minHeight: 180 }}>
              <div
                onClick={() => setPlaying((p) => !p)}
                style={{ flex: 1, position: 'relative', borderRadius: 6, padding: backdrop === 'none' || !beautifyPreview ? 0 : Math.min(36, paddingPx), background: beautifyPreview ? BACKDROP_STYLES[backdrop] : 'transparent', display: 'flex', alignItems: 'center', justifyContent: 'center', transition: 'padding 140ms ease', overflow: 'hidden', cursor: 'pointer' }}
              >
                {clipMeta?.path && isTauriRuntime() ? (
                  <video
                    ref={videoRef}
                    src={convertFileSrc(clipMeta.path)}
                    poster={clipMeta.posterPath ? convertFileSrc(clipMeta.posterPath) : undefined}
                    controls={false}
                    playsInline
                    onLoadedMetadata={(e) => handleVideoLoadedMetadata(e.currentTarget)}
                    onLoadedData={(e) => {
                      e.currentTarget.playbackRate = rate;
                      e.currentTarget.loop = loopPreview;
                      e.currentTarget.muted = mutePreview;
                      if (playing) {
                        e.currentTarget.play().catch(() => {});
                      }
                    }}
                    onTimeUpdate={(e) => handleVideoTimeUpdate(e.currentTarget)}
                    onEnded={() => {
                      if (!loopPreview) setPlaying(false);
                    }}
                    style={{ width: '100%', height: '100%', objectFit: 'contain', borderRadius: 5, background: '#0f172a', border: '1px solid var(--sm-border-subtle)' }}
                  />
                ) : clipMeta?.posterPath && isTauriRuntime() ? (
                  <div style={{ position: 'relative', width: '100%', height: '100%', display: 'flex', alignItems: 'center', justifyContent: 'center' }}>
                    <img
                      src={convertFileSrc(clipMeta.posterPath)}
                      alt={t(lang, '录屏首帧预览', 'Recording First Frame')}
                      style={{ width: '100%', height: '100%', objectFit: 'contain', borderRadius: 5, background: '#0f172a', border: '1px solid var(--sm-border-subtle)' }}
                    />
                    <span
                      style={{
                        position: 'absolute',
                        right: 10,
                        bottom: 10,
                        padding: '3px 8px',
                        borderRadius: 999,
                        background: 'rgba(15, 23, 42, 0.72)',
                        color: '#f8fafc',
                        fontSize: 10.5,
                        fontWeight: 500,
                        border: '1px solid rgba(255,255,255,0.16)',
                        pointerEvents: 'none',
                      }}
                    >
                      {t(lang, '准备回放…', 'Preparing playback…')}
                    </span>
                  </div>
                ) : (
                  <div style={{ width: '100%', height: '100%', borderRadius: 5, background: 'linear-gradient(135deg,#1e293b,#334155)', border: '1px solid var(--sm-border-subtle)', display: 'flex', alignItems: 'center', justifyContent: 'center', color: '#e2e8f0', fontSize: 12.5 }}>
                    {recState === 'recording'
                      ? t(lang, '录制进行中…', 'Recording live…')
                      : `Video Canvas Preview (${clipMeta ? `${clipMeta.width} × ${clipMeta.height}` : '1920 × 1080'})`}
                  </div>
                )}
              </div>
              {/* Interactive Scrubber */}
              <div style={{ height: 18, display: 'flex', alignItems: 'center', position: 'relative' }}>
                <div style={{ width: '100%', height: 3, borderRadius: 99, background: 'var(--sm-scrubber-track, var(--sm-control-fill))', position: 'relative' }}>
                  <span style={{ position: 'absolute', left: 0, top: 0, bottom: 0, width: `${playheadPct}%`, borderRadius: 99, background: 'var(--sm-accent)' }} />
                  <span style={{ position: 'absolute', left: `calc(${playheadPct}% - 5px)`, top: -3.5, width: 10, height: 10, borderRadius: '50%', background: '#fff', border: '1.6px solid var(--sm-accent)', pointerEvents: 'none' }} />
                </div>
                <input
                  type="range"
                  min={0}
                  max={100}
                  step={0.1}
                  value={playheadPct}
                  aria-label="Scrub timeline"
                  onChange={(e) => {
                    const pct = Number(e.target.value);
                    seekToTimeSec((pct / 100) * totalSourceDuration, true);
                  }}
                  style={{ position: 'absolute', inset: 0, opacity: 0, cursor: 'pointer', margin: 0 }}
                />
              </div>
            </div>

            {/* Playback Control Strip + Compact 9-Speed Popover + 4 Actions */}
            <div className="sm-card-10" style={{ padding: '7px 9px', display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 6, position: 'relative' }}>
              <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                <button
                  type="button"
                  onClick={() => setPlaying((p) => !p)}
                  style={{ width: 26, height: 26, borderRadius: 7, border: 0, background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
                >
                  <SfIcon name={playing ? 'pause.fill' : 'play.fill'} pt={11} />
                </button>
                <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11.4 }}>
                  {formatClock(stitchedElapsed)} <span style={{ color: 'var(--sm-text-secondary)' }}>/ {formatClock(keptDuration)}</span>
                </span>
              </div>

              <div style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
                <span style={{ position: 'relative', display: 'inline-flex' }}>
                  <div style={{ display: 'inline-flex', alignItems: 'center', gap: 2, padding: 2, borderRadius: 7, background: 'var(--sm-control-fill)', fontFamily: 'var(--font-mono)', fontSize: 10.6 }}>
                    {[0.5, 1, 1.5, 2].map((r) => (
                      <button
                        key={r}
                        type="button"
                        onClick={() => setRate(r)}
                        style={{
                          height: 22,
                          padding: '0 5.5px',
                          borderRadius: 5,
                          border: 0,
                          background: rate === r ? 'var(--sm-accent)' : 'transparent',
                          color: rate === r ? 'var(--sm-accent-fg)' : 'var(--sm-text-secondary)',
                          fontWeight: rate === r ? 600 : 400,
                          cursor: 'pointer',
                        }}
                      >
                        {r}x
                      </button>
                    ))}
                    <button
                      type="button"
                      aria-label="All 9 Speeds"
                      onClick={() => setSpeedPopoverOpen((o) => !o)}
                      style={{ width: 18, height: 22, borderRadius: 5, border: 0, background: 'transparent', color: 'var(--sm-text-secondary)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}
                    >
                      <SfIcon name="chevron.down" pt={8.5} />
                    </button>
                  </div>
                  <CompactPopover open={speedPopoverOpen} onClose={() => setSpeedPopoverOpen(false)} width={196} placement="top" align="right">
                    <div style={{ fontSize: 11, fontWeight: 600, color: 'var(--sm-text-secondary)', marginBottom: 6 }}>{t(lang, '播放 / 导出倍速（9 档）', 'Playback / Export Speed (9)')}</div>
                    <div className="tabular" style={{ display: 'grid', gridTemplateColumns: 'repeat(3,1fr)', gap: 4, fontFamily: 'var(--font-mono)', fontSize: 11 }}>
                      {PLAYBACK_RATES.map((spd) => (
                        <button
                          key={spd}
                          type="button"
                          onClick={() => { setRate(spd); setSpeedPopoverOpen(false); }}
                          style={{
                            height: 24,
                            borderRadius: 6,
                            border: 0,
                            background: rate === spd ? 'var(--sm-accent)' : 'var(--sm-control-fill)',
                            color: rate === spd ? 'var(--sm-accent-fg)' : 'var(--sm-text-primary)',
                            fontWeight: rate === spd ? 600 : 500,
                            cursor: 'pointer',
                          }}
                        >
                          {spd}x
                        </button>
                      ))}
                    </div>
                  </CompactPopover>
                </span>

                <div style={{ display: 'inline-flex', gap: 4 }}>
                  <button type="button" className={`sm-btn-26 ${beautifyPreview ? 'is-active' : ''}`} data-sm-tip="Beautify Preview" aria-label="Beautify Preview" onClick={() => setBeautifyPreview((v) => !v)}><SfIcon name="photo.artframe" pt={12.2} /></button>
                  <button type="button" className={`sm-btn-26 ${loopPreview ? 'is-active' : ''}`} data-sm-tip="Loop" aria-label="Loop" onClick={() => setLoopPreview((v) => !v)}><SfIcon name="repeat" pt={12.2} /></button>
                  <button type="button" className={`sm-btn-26 ${!mutePreview ? 'is-active' : ''}`} data-sm-tip="Audio" aria-label="Audio" onClick={() => setMutePreview((v) => !v)}><SfIcon name="speaker.wave.2" pt={12.2} /></button>
                  <button type="button" className={`sm-btn-26 ${cinemaOpen ? 'is-active' : ''}`} aria-label={t(lang, '影院全屏预览', 'Cinema Preview')} data-sm-tip={t(lang, '影院全屏预览 (F)', 'Cinema Preview (F)')} onClick={() => setCinemaOpen(true)}><SfIcon name="arrow.up.left.and.arrow.down.right" pt={12} /></button>
                </div>
              </div>
            </div>

            {/* Multi-Segment Timeline (r=8, 46px track, playhead 8×6 + 2×44, 4.5×42 handles) */}
            <div className="sm-card" style={{ padding: '10px 12px', borderRadius: 8, display: 'flex', flexDirection: 'column', gap: 8 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', fontSize: 11.2 }}>
                <span className="tabular" style={{ fontWeight: 600 }}>
                  {t(lang, `拼接：${keptSummary || '—'} · 00:${keptDuration.toFixed(1).padStart(4, '0')}`, `Stitch: ${keptSummary || '—'} · 00:${keptDuration.toFixed(1).padStart(4, '0')}`)}
                </span>
                <div style={{ display: 'flex', gap: 6 }}>
                  <button type="button" onClick={splitSelectedSegment} style={{ height: 22, padding: '0 7px', borderRadius: 5, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', fontSize: 11, display: 'inline-flex', alignItems: 'center', gap: 5, cursor: 'pointer' }}>
                    <SfIcon name="scissors" pt={10.5} /> {t(lang, '分割', 'Split')} <span className="sm-kbd" style={{ fontSize: 9.5 }}>S</span>
                  </button>
                  <button type="button" onClick={toggleExcludeSelected} style={{ height: 22, padding: '0 7px', borderRadius: 5, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-primary)', fontSize: 11, display: 'inline-flex', alignItems: 'center', gap: 5, cursor: 'pointer' }}>
                    <SfIcon name="eye.slash" pt={10.5} /> {t(lang, '剔除段', 'Exclude')} <span className="sm-kbd" style={{ fontSize: 9.5 }}>⌫</span>
                  </button>
                  <button
                    type="button"
                    data-sm-tip={t(lang, '重置时间轴', 'Reset Timeline')}
                    aria-label={t(lang, '重置时间轴', 'Reset Timeline')}
                    onClick={() => {
                      commitSegments(() => [{ id: 'seg-1', startSec: 0, endSec: totalSourceDuration, excluded: false }]);
                      setSelectedSegId('seg-1');
                    }}
                    style={{ height: 22, padding: '0 6px', borderRadius: 5, border: 0, background: 'var(--sm-control-fill)', color: 'var(--sm-text-secondary)', fontSize: 11, display: 'inline-flex', alignItems: 'center', cursor: 'pointer' }}
                  >
                    <SfIcon name="arrow.counterclockwise" pt={10.5} />
                  </button>
                </div>
              </div>
              <div
                style={{ height: 46, borderRadius: 7, background: 'var(--sm-control-fill)', border: '1px solid var(--sm-border-card)', padding: '3px 4px', position: 'relative', display: 'flex', alignItems: 'center', gap: 4, userSelect: 'none' }}
              >
                {/* Interactive Outer Start Trim Handle */}
                <span
                  data-sm-tip={t(lang, '拖动裁剪起始入点', 'Drag In-Point Trim Handle')}
                  onMouseDown={(e) => {
                    e.stopPropagation();
                    e.preventDefault();
                    setTimelineUndoStack((st) => [...st.slice(-29), segments]);
                    setDraggingOuterEdge('start');
                  }}
                  style={{ width: 5, height: 38, borderRadius: 2.5, background: 'var(--sm-accent-ink)', flexShrink: 0, cursor: 'col-resize', zIndex: 5 }}
                />
                {/* Exact 1:1 Time-Coordinate Inner Track (0%..100% strictly aligns segments & playhead!) */}
                <div
                  ref={timelineTrackRef}
                  data-testid="recorder-timeline-track"
                  onMouseDown={(e) => {
                    if (e.button !== 0) return;
                    e.preventDefault();
                    seekToClientX(e.clientX, true);
                    setScrubbingTrack(true);
                  }}
                  style={{ flex: 1, height: 40, position: 'relative', cursor: 'pointer', touchAction: 'none' }}
                >
                  {segments.map((seg, i) => {
                    const leftPct = Math.max(0, Math.min(100, (seg.startSec / totalSourceDuration) * 100));
                    const widthPct = Math.max(2, Math.min(100 - leftPct, ((seg.endSec - seg.startSec) / totalSourceDuration) * 100));
                    return (
                      <React.Fragment key={seg.id}>
                        <div
                          role="button"
                          tabIndex={0}
                          onClick={() => setSelectedSegId(seg.id)}
                          onDoubleClick={(e) => {
                            e.stopPropagation();
                            toggleExcludeSegment(seg.id);
                          }}
                          onKeyDown={(e) => {
                            if (e.key === 'Enter' || e.key === ' ') {
                              e.preventDefault();
                              setSelectedSegId(seg.id);
                            }
                          }}
                          style={{
                            position: 'absolute',
                            left: `calc(${leftPct}% + ${i > 0 ? 2 : 0}px)`,
                            width: `calc(${widthPct}% - ${i > 0 ? 4 : 2}px)`,
                            top: 0,
                            height: 40,
                            borderRadius: 5,
                            background: seg.excluded ? 'color-mix(in srgb,var(--sm-status-danger) 12%,transparent)' : 'var(--sm-accent-soft)',
                            border: seg.excluded ? '1px dashed var(--sm-status-danger)' : selectedSegId === seg.id ? '1.6px solid var(--sm-accent)' : '1px solid var(--sm-border-card)',
                            display: 'flex',
                            flexDirection: 'column',
                            alignItems: 'center',
                            justifyContent: 'center',
                            boxSizing: 'border-box',
                            cursor: 'pointer',
                            overflow: 'hidden',
                          }}
                        >
                          <span style={{ fontSize: 11.5, fontWeight: 600, color: seg.excluded ? 'var(--sm-status-danger)' : 'var(--sm-text-primary)', pointerEvents: 'none' }}>{circledNums[i] || `#${i + 1}`}</span>
                          <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 9.5, color: 'var(--sm-text-secondary)', pointerEvents: 'none' }}>
                            {(seg.endSec - seg.startSec).toFixed(1)}s
                          </span>
                        </div>
                        {i > 0 && (
                          <span
                            data-sm-tip={t(lang, '拖动调整段间切分点', 'Drag Segment Boundary Handle')}
                            onMouseDown={(e) => {
                              e.stopPropagation();
                              e.preventDefault();
                              setTimelineUndoStack((st) => [...st.slice(-29), segments]);
                              setDraggingBoundary(i);
                            }}
                            style={{
                              position: 'absolute',
                              left: `${leftPct}%`,
                              top: 2,
                              transform: 'translateX(-50%)',
                              width: 5,
                              height: 36,
                              borderRadius: 2.5,
                              background: 'var(--sm-accent-ink)',
                              cursor: 'col-resize',
                              zIndex: 6,
                            }}
                          />
                        )}
                      </React.Fragment>
                    );
                  })}
                  {/* Interactive Draggable Playhead Needle (centered strictly on playheadPct with wide grab hitbox) */}
                  <div
                    data-testid="recorder-playhead"
                    onMouseDown={(e) => {
                      e.stopPropagation();
                      e.preventDefault();
                      seekToClientX(e.clientX, false);
                      setScrubbingTrack(true);
                    }}
                    style={{
                      position: 'absolute',
                      left: `${playheadPct}%`,
                      top: -5,
                      transform: 'translateX(-50%)',
                      width: 16,
                      height: 50,
                      display: 'flex',
                      flexDirection: 'column',
                      alignItems: 'center',
                      cursor: 'ew-resize',
                      zIndex: 10,
                    }}
                  >
                    <i style={{ width: 9, height: 7, borderRadius: 2, background: 'var(--sm-accent-ink)', display: 'block', boxShadow: '0 1px 2px rgba(0,0,0,0.28)' }} />
                    <i style={{ width: 2, height: 43, background: 'var(--sm-accent-ink)', display: 'block' }} />
                  </div>
                </div>
                {/* Interactive Outer End Trim Handle */}
                <span
                  data-sm-tip={t(lang, '拖动裁剪结束出点', 'Drag Out-Point Trim Handle')}
                  onMouseDown={(e) => {
                    e.stopPropagation();
                    e.preventDefault();
                    setTimelineUndoStack((st) => [...st.slice(-29), segments]);
                    setDraggingOuterEdge('end');
                  }}
                  style={{ width: 5, height: 38, borderRadius: 2.5, background: 'var(--sm-accent-ink)', flexShrink: 0, cursor: 'col-resize', zIndex: 5 }}
                />
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 10.2, color: 'var(--sm-text-secondary)' }}>
                <span>{t(lang, '点击轨道定位播放头 · 按 S 分割 · 双击片段或按 ⌫ 剔除/恢复', 'Click to scrub · S split · Double-click or ⌫ exclude/restore')}</span>
                <span className="tabular" style={{ fontSize: 10.5 }}>
                  {t(lang, '原始', 'Orig')} 00:{(clipMeta?.durationSecs ?? 12.3).toFixed(1).padStart(4, '0')}
                </span>
              </div>
            </div>
          </section>

          <div className="sm-split-divider" />

          {/* Right Pane: 50% at default, clamped 420..520px on wide/maximized screens so video preview breathes */}
          <section className="sm-recorder-right-pane" style={{ minWidth: 0, padding: 12, display: 'flex', flexDirection: 'column', gap: 10, overflowY: 'auto', background: 'var(--sm-pane-bg)' }}>
            {/* Exact 40px Quick Toolbar (all wired to real backend commands) */}
            <div className="sm-toolbar-40" style={{ position: 'relative' }}>
              <button
                type="button"
                className="sm-btn-24"
                data-sm-tip={t(lang, '撤销时间轴编辑 (Ctrl+Z)', 'Undo Timeline (Ctrl+Z)')}
                aria-label="Undo"
                disabled={timelineUndoStack.length === 0}
                style={{ opacity: timelineUndoStack.length === 0 ? 0.45 : 1 }}
                onClick={handleUndoTimeline}
              >
                <SfIcon name="arrow.uturn.backward" pt={12.2} />
              </button>
              <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '截取当前视频帧', 'Capture Frame')} aria-label="Capture Frame" onClick={() => void handleFrameAction('copy')}>
                <SfIcon name="camera" pt={12.2} />
              </button>
              <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '当前帧置顶贴图', 'Pin Frame')} aria-label="Pin Frame" onClick={() => void handleFrameAction('pin')}>
                <SfIcon name="pin" pt={12.2} />
              </button>
              <span className="sm-vdiv" style={{ margin: '0 2px' }} />
              <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '当前帧 OCR 识字', 'OCR Frame')} aria-label="OCR Frame" onClick={() => void handleFrameAction('ocr')}>
                <SfIcon name="text.viewfinder" pt={12.2} />
              </button>
              <button type="button" className="sm-btn-24" data-sm-tip={t(lang, '在播放头分割 (S)', 'Split at Playhead (S)')} aria-label="Split" onClick={splitSelectedSegment}>
                <SfIcon name="scissors" pt={12.2} />
              </button>
              <button
                type="button"
                className="sm-btn-24"
                data-sm-tip={t(lang, '在资源管理器中显示', 'Reveal in Explorer')}
                aria-label="Reveal Folder"
                onClick={() => void safeInvoke('reveal_in_explorer', { path: lastExportedPath || defaultRecordingDir })}
              >
                <SfIcon name="folder" pt={12.2} />
              </button>
              <span style={{ position: 'relative', display: 'inline-flex' }}>
                <button type="button" className="sm-btn-24" style={{ color: 'var(--sm-status-danger)' }} data-sm-tip={t(lang, '丢弃或删除录屏', 'Discard or Delete')} aria-label="Discard" onClick={() => setDeletePopoverOpen((o) => !o)}>
                  <SfIcon name="trash" pt={12.2} />
                </button>
                <CompactPopover open={deletePopoverOpen} onClose={() => setDeletePopoverOpen(false)} width={268} align="left" style={{ padding: 12 }}>
                  <div style={{ display: 'flex', alignItems: 'center', gap: 7 }}>
                    <svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="var(--sm-status-danger)" strokeWidth="1.45" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
                      <path d="M4 2.5h5l3 3V13.5H4V2.5z" />
                      <path d="M9 2.5v3h3" />
                      <path d="M6.2 9.5h3.6" />
                    </svg>
                    <strong style={{ fontSize: 12 }}>{t(lang, '放弃当前录制？', 'Discard Recording?')}</strong>
                  </div>
                  <p style={{ margin: '5px 0 10px', fontSize: 11, color: 'var(--sm-text-secondary)', lineHeight: 1.45 }}>
                    {t(lang, '可仅清理临时录制缓存，或将刚导出的成品文件移入 Windows 回收站。', 'Clear temp buffer or move the last exported file to the Recycle Bin.')}
                  </p>
                  <div style={{ display: 'flex', flexDirection: 'column', gap: 6 }}>
                    <button
                      type="button"
                      className="sm-secondary-btn is-danger"
                      onClick={async () => {
                        setPlaying(false);
                        await safeInvoke('discard_recording', { mode: 'buffer' });
                        setClipMeta(null);
                        setLastExportedPath(null);
                        setDeletePopoverOpen(false);
                        emitToast(t(lang, '已清理临时录制缓存，正在开启新建录制', 'Cleared buffer · opening new recording'));
                        await safeInvoke('open_selection_overlay', { mode: 'record' });
                      }}
                    >
                      {t(lang, '放弃临时录制缓存（不影响已导出）', 'Discard Temp Buffer')}
                    </button>
                    {lastExportedPath && (
                      <button
                        type="button"
                        className="sm-secondary-btn is-danger"
                        onClick={async () => {
                          await safeInvoke('discard_recording', { mode: 'exported' });
                          setLastExportedPath(null);
                          setDeletePopoverOpen(false);
                          emitToast(t(lang, '已将导出文件移入回收站', 'Moved exported file to Recycle Bin'));
                        }}
                      >
                        {t(lang, '将已导出成品移入回收站', 'Move Exported File to Recycle Bin')}
                      </button>
                    )}
                    <button type="button" className="sm-secondary-btn" onClick={() => setDeletePopoverOpen(false)}>
                      {t(lang, '取消', 'Cancel')}
                    </button>
                  </div>
                </CompactPopover>
              </span>
              <div style={{ flex: 1 }} />
              <button type="button" data-sm-tip={t(lang, '当前帧问 AI', 'Ask AI on Frame')} aria-label="Ask AI on Frame" onClick={() => void handleFrameAction('ai')} style={{ width: 28, height: 28, borderRadius: 7, border: 0, background: 'var(--sm-accent)', color: 'var(--sm-accent-fg)', display: 'inline-flex', alignItems: 'center', justifyContent: 'center', cursor: 'pointer' }}>
                <SfIcon name="sparkles" pt={12.5} />
              </button>
            </div>

            {/* Encoding Card (r=10, clean segmented tracks) */}
            <div className="sm-card-10" style={{ padding: '13px 14px', display: 'flex', flexDirection: 'column', gap: 9, fontSize: 12 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <strong style={{ fontSize: 12.8, fontWeight: 600 }}>{isGIF ? t(lang, 'GIF 参数', 'GIF Settings') : t(lang, '视频参数', 'Video Settings')}</strong>
                <span style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>
                  {isGIF ? t(lang, '静止帧去重编码', 'Static-Frame Dedup') : t(lang, 'Media Foundation 硬编', 'Media Foundation HW')}
                </span>
              </div>

              {isGIF ? (
                <>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '输出帧率', 'Frame Rate')}</span>
                    <div className="sm-seg-clean">
                      {([10, 15, 24, 30] as const).map((g) => (
                        <button key={g} type="button" className={`sm-seg-clean-btn ${gifFps === g ? 'is-active' : ''}`} onClick={() => setGifFps(g)}>{g} fps</button>
                      ))}
                    </div>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '画面尺寸缩放', 'Scale')}</span>
                    <div className="sm-seg-clean">
                      {([100, 75, 50] as const).map((sc) => (
                        <button key={sc} type="button" className={`sm-seg-clean-btn ${gifScale === sc ? 'is-active' : ''}`} onClick={() => setGifScale(sc)}>{sc}%</button>
                      ))}
                    </div>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '色彩压缩', 'Palette')}</span>
                    <div className="sm-seg-clean">
                      {([256, 128, 64] as const).map((p) => (
                        <button key={p} type="button" className={`sm-seg-clean-btn ${gifPalette === p ? 'is-active' : ''}`} onClick={() => setGifPalette(p)}>{t(lang, `${p}色`, String(p))}</button>
                      ))}
                    </div>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '循环方式', 'Loop')}</span>
                    <div className="sm-seg-clean">
                      <button type="button" className={`sm-seg-clean-btn ${gifLoopForever ? 'is-active' : ''}`} onClick={() => setGifLoopForever(true)}>{t(lang, '无限循环', 'Loop Forever')}</button>
                      <button type="button" className={`sm-seg-clean-btn ${!gifLoopForever ? 'is-active' : ''}`} onClick={() => setGifLoopForever(false)}>{t(lang, '仅播放一次', 'Play Once')}</button>
                    </div>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '去重静止帧以缩小体积', 'Deduplicate Static Frames')}</span>
                    <ThemedSwitch checked={dedupGif} onChange={setDedupGif} />
                  </div>
                </>
              ) : (
                <>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '容器与编码', 'Format')}</span>
                    <div className="sm-seg-clean">
                      {(['mp4_h264', 'mp4_hevc', 'mov'] as const).map((f) => (
                        <button key={f} type="button" className={`sm-seg-clean-btn ${format === f ? 'is-active' : ''}`} onClick={() => setFormat(f)}>
                          {f === 'mp4_h264' ? 'MP4 (H.264)' : f === 'mp4_hevc' ? 'MP4 (HEVC)' : 'MOV'}
                        </button>
                      ))}
                    </div>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '画质档位', 'Quality')}</span>
                    <div className="sm-seg-clean">
                      {(['original', 'standard', 'compact'] as const).map((q) => (
                        <button key={q} type="button" className={`sm-seg-clean-btn ${quality === q ? 'is-active' : ''}`} onClick={() => setQuality(q)}>
                          {q === 'original' ? t(lang, '原画', 'Original') : q === 'standard' ? t(lang, '标准', 'Standard') : t(lang, '轻量', 'Compact')}
                        </button>
                      ))}
                    </div>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '输出帧率', 'Frame Rate')}</span>
                    <div className="sm-seg-clean">
                      <button type="button" className={`sm-seg-clean-btn ${fps === 60 ? 'is-active' : ''}`} onClick={() => setFps(60)}>60 fps</button>
                      <button type="button" className={`sm-seg-clean-btn ${fps === 30 ? 'is-active' : ''}`} onClick={() => setFps(30)}>30 fps</button>
                    </div>
                  </div>
                  <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', opacity: clipMeta && clipMeta.hasAudio === false ? 0.5 : 1 }}>
                    <span style={{ color: 'var(--sm-text-secondary)' }}>
                      {clipMeta && clipMeta.hasAudio === false
                        ? t(lang, '本次录制未捕获音轨', 'No Audio Track Captured')
                        : t(lang, '保留录制音轨（系统音 / 麦克风）', 'Include Audio Track (System / Mic)')}
                    </span>
                    <ThemedSwitch
                      checked={clipMeta && clipMeta.hasAudio === false ? false : includeAudio}
                      onChange={(v) => {
                        if (clipMeta && clipMeta.hasAudio === false) return;
                        setIncludeAudio(v);
                      }}
                    />
                  </div>
                </>
              )}
            </div>

            {/* Beautification Card (28×22 gradient swatches + neutral diagonal slash on none) */}
            <div className="sm-card-10" style={{ padding: '13px 14px', display: 'flex', flexDirection: 'column', gap: 10, fontSize: 12 }}>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <strong style={{ fontSize: 12.8, fontWeight: 600 }}>{t(lang, '画面美化与特效叠加', 'Beautification & Effects')}</strong>
                <span style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>{t(lang, '实时预览', 'Live Preview')}</span>
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '背景底框', 'Backdrop')}</span>
                <div style={{ display: 'flex', gap: 6 }}>
                  {(['none', 'soft_gray', 'obsidian', 'warm_apricot'] as const).map((b) => (
                    <button
                      key={b}
                      type="button"
                      aria-label={b}
                      onClick={() => {
                        setBackdrop(b);
                        if (b !== 'none' && paddingPx === 0) setPaddingPx(24);
                        if (b === 'none') setPaddingPx(0);
                      }}
                      style={{
                        padding: 2,
                        borderRadius: 7.5,
                        border: backdrop === b ? '1.6px solid var(--sm-accent)' : '1.6px solid transparent',
                        background: 'transparent',
                        display: 'inline-flex',
                        cursor: 'pointer',
                      }}
                    >
                      <span
                        style={{
                          width: 28,
                          height: 22,
                          borderRadius: 5.5,
                          background: b === 'none' ? '#fff' : BACKDROP_STYLES[b],
                          border: '0.8px solid var(--sm-border-card)',
                          position: 'relative',
                          overflow: 'hidden',
                          display: 'block',
                        }}
                      >
                        {b === 'none' && (
                          <i style={{ position: 'absolute', inset: 0, background: 'linear-gradient(-35deg,transparent 48%,rgba(0,0,0,0.16) 49%,rgba(0,0,0,0.16) 51%,transparent 52%)' }} />
                        )}
                      </span>
                    </button>
                  ))}
                </div>
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '画框留白边距', 'Frame Padding')}</span>
                <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                  <input
                    type="range"
                    className="sm-range"
                    aria-label={t(lang, '画框留白边距', 'Frame Padding')}
                    min={0}
                    max={48}
                    value={paddingPx}
                    onChange={(e) => setPaddingPx(Number(e.target.value))}
                    style={{ width: 112 }}
                  />
                  <span className="tabular" style={{ width: 34, textAlign: 'right', fontFamily: 'var(--font-mono)', fontSize: 11.5, color: 'var(--sm-text-secondary)' }}>
                    {paddingPx}px
                  </span>
                </div>
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                <span style={{ color: 'var(--sm-text-secondary)' }}>{t(lang, '鼠标点击波纹 / 快捷键气泡', 'Click Ripple / Keystroke HUD')}</span>
                <div style={{ display: 'flex', gap: 6 }}>
                  {(() => {
                    const rippleCaptured = clipMeta ? Boolean(clipMeta.clickRipple) : true;
                    const keysCaptured = clipMeta ? Boolean(clipMeta.keystrokeHud) : true;
                    return (
                      <>
                        <span
                          style={{
                            height: 24,
                            padding: '0 10px',
                            borderRadius: 6,
                            background: rippleCaptured ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
                            color: rippleCaptured ? 'var(--sm-accent-ink)' : 'var(--sm-text-tertiary)',
                            border: rippleCaptured ? '1px solid color-mix(in srgb,var(--sm-accent) 32%,transparent)' : '1px solid var(--sm-border-subtle)',
                            fontSize: 11.2,
                            fontWeight: 500,
                            display: 'inline-flex',
                            alignItems: 'center',
                          }}
                        >
                          {rippleCaptured ? t(lang, '波纹 已录', 'Ripple Captured') : t(lang, '波纹 未录', 'Ripple Off')}
                        </span>
                        <span
                          style={{
                            height: 24,
                            padding: '0 10px',
                            borderRadius: 6,
                            background: keysCaptured ? 'var(--sm-accent-soft)' : 'var(--sm-control-fill)',
                            color: keysCaptured ? 'var(--sm-accent-ink)' : 'var(--sm-text-tertiary)',
                            border: keysCaptured ? '1px solid color-mix(in srgb,var(--sm-accent) 32%,transparent)' : '1px solid var(--sm-border-subtle)',
                            fontSize: 11.2,
                            fontWeight: 500,
                            display: 'inline-flex',
                            alignItems: 'center',
                          }}
                        >
                          {keysCaptured ? t(lang, '按键 已录', 'Keys Captured') : t(lang, '按键 未录', 'Keys Off')}
                        </span>
                      </>
                    );
                  })()}
                </div>
              </div>
            </div>

            {/* Pinned Export Card (16.5pt bold size + copy_squares + arrow.down.to.line 36px CTA) */}
            <div className="sm-card-10" style={{ marginTop: 'auto', padding: '12px 14px', display: 'flex', flexDirection: 'column', gap: 9 }}>
              <div style={{ padding: '10px 12px', borderRadius: 8, background: 'var(--sm-control-fill)', display: 'flex', flexDirection: 'column', gap: 4 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center' }}>
                  <span style={{ fontSize: 11.8, fontWeight: 500, color: 'var(--sm-text-secondary)' }}>{t(lang, '实时预估输出体积', 'Estimated Output Size')}</span>
                  <strong className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 16.5, fontWeight: 700, color: 'var(--sm-status-warning)' }}>
                    {estMb} MB
                  </strong>
                </div>
                <div className="tabular" style={{ fontSize: 11, color: 'var(--sm-text-secondary)' }}>
                  {isGIF
                    ? `GIF · ${Math.round((clipMeta?.width || 1920) * (gifScale / 100))}×${Math.round((clipMeta?.height || 1080) * (gifScale / 100))} · ${gifFps}fps · ${gifPalette}${t(lang, '色', ' colors')} · ${keptDuration.toFixed(1)}s`
                    : `${format === 'mov' ? 'MOV' : 'MP4'} · ${clipMeta?.width || 1920}×${clipMeta?.height || 1080} · ${clipMeta?.fps || fps}fps · ${includeAudio ? t(lang, '含音轨', 'With Audio') : t(lang, '静音', 'Muted')} · ${keptDuration.toFixed(1)}s`}
                </div>
                {exportStatus && (
                  <div
                    className="tabular"
                    style={{
                      display: 'flex',
                      alignItems: 'center',
                      gap: 5,
                      fontSize: 11,
                      fontWeight: 500,
                      color:
                        exportStatusTone === 'error'
                          ? 'var(--sm-status-danger)'
                          : exportStatusTone === 'working'
                            ? 'var(--sm-accent-ink)'
                            : 'var(--sm-status-success)',
                    }}
                  >
                    <span
                      style={{
                        width: 6.5,
                        height: 6.5,
                        borderRadius: '50%',
                        background:
                          exportStatusTone === 'error'
                            ? 'var(--sm-status-danger)'
                            : exportStatusTone === 'working'
                              ? 'var(--sm-accent)'
                              : 'var(--sm-status-success)',
                        flexShrink: 0,
                      }}
                    />
                    <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>{exportStatus}</span>
                  </div>
                )}
              </div>
              <div style={{ display: 'grid', gridTemplateColumns: '1fr 1fr', gap: 8 }}>
                <button
                  type="button"
                  className="sm-secondary-btn"
                  disabled={exporting}
                  style={{ height: 36, fontSize: 12, opacity: exporting ? 0.6 : 1 }}
                  onClick={() => void handleCopyExportedFile()}
                >
                  <CustomIcon name="copy_squares" size={13.5} />{' '}
                  {isGIF
                    ? t(lang, '复制 GIF', 'Copy GIF')
                    : format === 'mp4_hevc'
                      ? t(lang, '复制 MP4 (HEVC)', 'Copy MP4 (HEVC)')
                      : format === 'mov'
                        ? t(lang, '复制 MOV', 'Copy MOV')
                        : t(lang, '复制 MP4 (H.264)', 'Copy MP4 (H.264)')}
                </button>
                <button
                  type="button"
                  className="sm-primary-btn"
                  disabled={exporting}
                  style={{ height: 36, fontSize: 12.2, opacity: exporting ? 0.6 : 1 }}
                  onClick={() => void handleExport(exportSaveMode === 'ask_every_time' ? 'save_as' : 'quick')}
                >
                  <SfIcon name="arrow.down.to.line" pt={11.5} />{' '}
                  {isGIF
                    ? t(lang, '导出 GIF 文件', 'Export GIF')
                    : format === 'mp4_hevc'
                      ? t(lang, '导出 MP4 (HEVC) 文件', 'Export MP4 (HEVC)')
                      : format === 'mov'
                        ? t(lang, '导出 MOV 文件', 'Export MOV')
                        : t(lang, '导出 MP4 (H.264) 文件', 'Export MP4 (H.264)')}
                </button>
              </div>
              <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 10.8, color: 'var(--sm-text-secondary)', gap: 8 }}>
                <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                  {t(lang, `保存路径：${defaultRecordingDir}`, `Path: ${defaultRecordingDir}`)}
                </span>
                <div style={{ display: 'inline-flex', gap: 10, flexShrink: 0 }}>
                  <button
                    type="button"
                    onClick={async () => {
                      const picked = await safeInvoke<string | null>('pick_export_directory', { category: 'recording' });
                      if (picked) {
                        setDefaultRecordingDir(picked);
                        emitToast(t(lang, `已更新录屏默认目录：${picked}`, `Updated recording folder: ${picked}`));
                      }
                    }}
                    style={{ border: 0, background: 'none', color: 'inherit', textDecoration: 'underline', cursor: 'pointer', padding: 0, fontSize: 10.8 }}
                  >
                    {t(lang, '更改目录', 'Change Folder')}
                  </button>
                  <button
                    type="button"
                    disabled={exporting}
                    onClick={() => void handleExport('save_as')}
                    style={{ border: 0, background: 'none', color: 'inherit', textDecoration: 'underline', cursor: exporting ? 'default' : 'pointer', opacity: exporting ? 0.5 : 1, padding: 0, fontSize: 10.8 }}
                  >
                    {t(lang, '另存到其他位置…', 'Save As…')}
                  </button>
                </div>
              </div>
            </div>
          </section>
        </div>
      )}

      {/* #0B0B0E @ 96% RecordingFullscreenCinemaOverlay (Blueprint-1 exact with apple_monochrome white slider guard) */}
      {cinemaOpen && (
        <div
          data-testid="recording-cinema-overlay"
          style={{
            position: 'fixed',
            inset: 0,
            zIndex: 9980,
            background: 'rgba(11, 11, 14, 0.96)',
            color: '#F5F5F7',
            display: 'flex',
            flexDirection: 'column',
            padding: 18,
            gap: 14,
          }}
        >
          <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between' }}>
            <div style={{ display: 'inline-flex', alignItems: 'center', gap: 8 }}>
              <WindowBrandBadge theme={theme} logo={logo} size={18} />
              <strong style={{ fontSize: 13 }}>{t(lang, '影院全屏预览', 'Fullscreen Cinema Preview')}</strong>
              <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11, color: '#94A3B8' }}>
                {clipMeta ? `${clipMeta.width}×${clipMeta.height}` : '1920×1080'} · {rate}x
              </span>
            </div>
            <button
              type="button"
              onClick={() => setCinemaOpen(false)}
              style={{
                height: 28,
                padding: '0 10px',
                borderRadius: 7,
                border: '1px solid rgba(255,255,255,0.18)',
                background: 'rgba(255,255,255,0.10)',
                color: '#F5F5F7',
                fontSize: 11.5,
                display: 'inline-flex',
                alignItems: 'center',
                gap: 5,
                cursor: 'pointer',
              }}
            >
              <SfIcon name="xmark" pt={11} /> {t(lang, '退出全屏 (Esc / F)', 'Exit (Esc / F)')}
            </button>
          </div>

          <div
            style={{
              flex: 1,
              minHeight: 0,
              borderRadius: 12,
              padding: backdrop === 'none' || !beautifyPreview ? 0 : Math.min(40, paddingPx),
              background: beautifyPreview ? BACKDROP_STYLES[backdrop] : 'transparent',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              overflow: 'hidden',
            }}
          >
            {clipMeta?.path && isTauriRuntime() ? (
              <video
                ref={cinemaVideoRef}
                src={convertFileSrc(clipMeta.path)}
                poster={clipMeta.posterPath ? convertFileSrc(clipMeta.posterPath) : undefined}
                playsInline
                controls={false}
                onTimeUpdate={(e) => handleVideoTimeUpdate(e.currentTarget)}
                onClick={() => setPlaying((p) => !p)}
                style={{ maxWidth: '100%', maxHeight: '100%', borderRadius: 8, cursor: 'pointer' }}
              />
            ) : clipMeta?.posterPath && isTauriRuntime() ? (
              <img
                src={convertFileSrc(clipMeta.posterPath)}
                alt={t(lang, '录屏首帧预览', 'Recording First Frame')}
                style={{ maxWidth: '100%', maxHeight: '100%', objectFit: 'contain', borderRadius: 8 }}
              />
            ) : (
              <div style={{ width: '82%', height: '82%', borderRadius: 10, background: 'linear-gradient(135deg,#1e293b,#0f172a)', border: '1px solid rgba(255,255,255,0.16)', display: 'flex', alignItems: 'center', justifyContent: 'center', fontSize: 14, color: '#CBD5E1' }}>
                {t(lang, '影院全屏回放画布', 'Fullscreen Cinema Playback Canvas')}
              </div>
            )}
          </div>

          <div
            style={{
              padding: '10px 14px',
              borderRadius: 10,
              background: 'rgba(255,255,255,0.08)',
              border: '1px solid rgba(255,255,255,0.14)',
              display: 'flex',
              alignItems: 'center',
              gap: 12,
            }}
          >
            <button
              type="button"
              onClick={() => setPlaying((p) => !p)}
              style={{
                width: 30,
                height: 30,
                borderRadius: 8,
                border: 0,
                background: theme === 'apple_monochrome' ? '#FFFFFF' : 'var(--sm-accent)',
                color: theme === 'apple_monochrome' ? '#1D1D1F' : 'var(--sm-accent-fg)',
                display: 'inline-flex',
                alignItems: 'center',
                justifyContent: 'center',
                cursor: 'pointer',
              }}
            >
              <SfIcon name={playing ? 'pause.fill' : 'play.fill'} pt={12} />
            </button>
            <input
              type="range"
              className="sm-range"
              aria-label={t(lang, '影院播放进度', 'Cinema Playback Progress')}
              min={0}
              max={100}
              step={0.1}
              value={playheadPct}
              onChange={(e) => {
                const pct = Number(e.target.value);
                setPlayheadPct(pct);
                if (cinemaVideoRef.current && totalSourceDuration > 0) {
                  cinemaVideoRef.current.currentTime = (pct / 100) * totalSourceDuration;
                }
              }}
              style={{ flex: 1 }}
            />
            <span className="tabular" style={{ fontFamily: 'var(--font-mono)', fontSize: 11.5 }}>
              {formatClock(stitchedElapsed)} / {formatClock(keptDuration)}
            </span>
          </div>
        </div>
      )}
    </div>
  );
};
