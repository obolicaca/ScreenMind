import React from 'react';
import sfMetricsJson from '../assets/sfMetrics.json';
import customManifestJson from '../assets/customManifest.json';

export interface SfMetricEntry {
  w: number;
  h: number;
  f: string;
}

export const SF_METRICS = sfMetricsJson as Record<string, SfMetricEntry>;
export const CUSTOM_SVGS = customManifestJson as Record<CustomIconName, string>;

export type CustomIconName =
  | 'copy_squares'
  | 'save_tray'
  | 'copy_markdown'
  | 'retry_arc'
  | 'quote_marks'
  | 'speaker_wave'
  | 'pulse_waveform'
  | 'edit_pencil'
  | 'more_dots'
  | 'dashed_arrow'
  | 'dashed_line';

/**
 * Authentic 3x macOS SF Symbol PNG template renderer.
 * Uses CSS mask-image tinted with currentColor and exact optical sizing:
 *   renderW = nativeW * (pt / 14.5), renderH = nativeH * (pt / 14.5).
 */
export function computeSfOpticalSize(name: string, pt = 13): { w: number; h: number; file: string } {
  const entry = SF_METRICS[name];
  if (!entry) {
    return { w: pt, h: pt, file: `${name}.png` };
  }
  const scale = pt / 14.5;
  return {
    w: Number((entry.w * scale).toFixed(2)),
    h: Number((entry.h * scale).toFixed(2)),
    file: entry.f,
  };
}

export const SfIcon: React.FC<{
  name: string;
  pt?: number;
  className?: string;
  style?: React.CSSProperties;
}> = ({ name, pt = 13, className, style }) => {
  const { w, h, file } = computeSfOpticalSize(name, pt);
  const url = `url("/icons/sf/${file}")`;
  return (
    <span
      className={className ? `sf-ico ${className}` : 'sf-ico'}
      data-sf={name}
      aria-hidden="true"
      style={
        {
          '--ico-w': `${w}px`,
          '--ico-h': `${h}px`,
          WebkitMaskImage: url,
          maskImage: url,
          ...style,
        } as React.CSSProperties
      }
    />
  );
};

/**
 * Exact SwiftUI Path Custom SVG Icon Renderer (11 exact custom SVGs, 1.45px stroke).
 */
export const CustomIcon: React.FC<{
  name: CustomIconName;
  size?: number;
  className?: string;
  style?: React.CSSProperties;
}> = ({ name, size = 14.5, className, style }) => {
  const svg = CUSTOM_SVGS[name];
  return (
    <span
      className={className ? `c-ico ${className}` : 'c-ico'}
      data-custom={name}
      aria-hidden="true"
      style={{ '--ico-s': `${size}px`, ...style } as React.CSSProperties}
      dangerouslySetInnerHTML={{ __html: svg }}
    />
  );
};

/**
 * Backwards-compatible semantic icon facade mapped 1:1 to exact SF Symbol 3x templates
 * or SwiftUI exact custom SVGs (zero generic hand-drawn fallback glyphs).
 */
export type SmIconName =
  | 'copy'
  | 'save'
  | 'crop'
  | 'ocr'
  | 'record'
  | 'clipboard'
  | 'window'
  | 'pin'
  | 'repeat'
  | 'eyedropper'
  | 'gear'
  | 'sparkles'
  | 'translate'
  | 'sidebar'
  | 'globe'
  | 'mcp'
  | 'search'
  | 'history'
  | 'trash'
  | 'mic'
  | 'up'
  | 'check'
  | 'x'
  | 'undo'
  | 'redo'
  | 'photo'
  | 'code'
  | 'text'
  | 'arrow'
  | 'shapes'
  | 'pen'
  | 'blur'
  | 'step'
  | 'eraser'
  | 'scroll'
  | 'split'
  | 'play'
  | 'pause'
  | 'shield'
  | 'keyboard'
  | 'cpu'
  | 'info'
  | 'sun'
  | 'plus'
  | 'edit'
  | 'grip'
  | 'chevDown'
  | 'chevRight'
  | 'expand'
  | 'speaker'
  | 'scissors'
  | 'clock'
  | 'more'
  | 'eye';

const SM_TO_CUSTOM: Partial<Record<SmIconName, CustomIconName>> = {
  copy: 'copy_squares',
  save: 'save_tray',
  edit: 'edit_pencil',
  more: 'more_dots',
};

const SM_TO_SF: Record<Exclude<SmIconName, 'copy' | 'save' | 'edit' | 'more'>, string> = {
  crop: 'crop',
  ocr: 'text.viewfinder',
  record: 'record.circle',
  clipboard: 'clipboard',
  window: 'macwindow',
  pin: 'pin',
  repeat: 'arrow.counterclockwise',
  eyedropper: 'eyedropper',
  gear: 'gearshape',
  sparkles: 'sparkles',
  translate: 'character.book.closed',
  sidebar: 'sidebar.right',
  globe: 'globe',
  mcp: 'point.3.connected.trianglepath.dotted',
  search: 'magnifyingglass',
  history: 'clock.arrow.circlepath',
  trash: 'trash',
  mic: 'mic',
  up: 'arrow.up',
  check: 'checkmark',
  x: 'xmark',
  undo: 'arrow.uturn.backward',
  redo: 'arrow.uturn.forward',
  photo: 'photo',
  code: 'chevron.left.forwardslash.chevron.right',
  text: 'text.alignleft',
  arrow: 'arrow.up.right',
  shapes: 'square.on.circle',
  pen: 'highlighter',
  blur: 'aqi.medium',
  step: '1.circle',
  eraser: 'eraser',
  scroll: 'arrow.up.and.down.text.horizontal',
  split: 'rectangle.split.2x1',
  play: 'play.fill',
  pause: 'pause.fill',
  shield: 'checkmark.shield',
  keyboard: 'keyboard',
  cpu: 'cpu',
  info: 'info.circle',
  sun: 'sun.max',
  plus: 'plus',
  grip: 'line.3.horizontal',
  chevDown: 'chevron.down',
  chevRight: 'chevron.right',
  expand: 'arrow.up.left.and.arrow.down.right',
  speaker: 'speaker.wave.2',
  scissors: 'scissors',
  clock: 'clock',
  eye: 'eye',
};

export const SmIcon: React.FC<{
  name: SmIconName;
  size?: number;
  className?: string;
  style?: React.CSSProperties;
}> = ({ name, size = 13, className, style }) => {
  const custom = SM_TO_CUSTOM[name];
  if (custom) {
    return <CustomIcon name={custom} size={size} className={className} style={style} />;
  }
  const sfName = SM_TO_SF[name as Exclude<SmIconName, 'copy' | 'save' | 'edit' | 'more'>];
  return <SfIcon name={sfName} pt={size} className={className} style={style} />;
};

/**
 * Crisp theme-matched vector recording frame overlay with contrast halo
 * (solid when recording, dashed [6,4] when paused).
 * Kept in Icons.tsx so business windows contain zero raw inline `<svg>` tags.
 */
export const RecordingFrameOverlay: React.FC<{
  paused: boolean;
  frameTop: number;
}> = ({ paused, frameTop }) => (
  <svg
    width="100%"
    height={`calc(100% - ${frameTop}px)`}
    aria-hidden="true"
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
);
