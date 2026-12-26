import React from 'react';

/**
 * Uniform 1.45px thin-line outline SVG icon set ported 1:1 from `screenmind-ui-blueprint.html`
 * (matching macOS SF Symbols + custom overlapping CopySquares & SaveTray glyphs).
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

const ICON_ELEMENTS: Record<SmIconName, React.ReactNode> = {
  copy: (
    <>
      <rect x="5" y="7" width="8.5" height="8.5" rx="1.7" />
      <path d="M7.8 7V5.3A1.7 1.7 0 0 1 9.5 3.6h4.8A1.7 1.7 0 0 1 16 5.3v4.8a1.7 1.7 0 0 1-1.7 1.7h-1.8" />
    </>
  ),
  save: (
    <path d="M10 3.2v8.2M6.8 8.6L10 11.8l3.2-3.2M3.8 12.8v2.2a1.4 1.4 0 0 0 1.4 1.4h9.6a1.4 1.4 0 0 0 1.4-1.4v-2.2" />
  ),
  crop: <path d="M6 3v10a1 1 0 0 0 1 1h10M3 6h10a1 1 0 0 1 1 1v10" />,
  ocr: (
    <path d="M4 7V5a1 1 0 0 1 1-1h2M13 4h2a1 1 0 0 1 1 1v2M16 13v2a1 1 0 0 1-1 1h-2M7 16H5a1 1 0 0 1-1-1v-2M7 8h6M7 10.5h6M7 13h4" />
  ),
  record: (
    <>
      <circle cx="10" cy="10" r="6.5" />
      <circle cx="10" cy="10" r="2.7" fill="currentColor" stroke="none" />
    </>
  ),
  clipboard: (
    <>
      <rect x="5" y="4.5" width="10" height="12.5" rx="1.8" />
      <path d="M7.8 4.5V3.7a1.2 1.2 0 0 1 1.2-1.2h2a1.2 1.2 0 0 1 1.2 1.2v.8" />
    </>
  ),
  window: (
    <>
      <rect x="3" y="4.2" width="14" height="11.6" rx="2" />
      <path d="M3 7.8h14" />
    </>
  ),
  pin: (
    <path d="M12.2 3.5l4.3 4.3-2.5 2.5.4 3.4-3.7-3.7-4.5 4.5-1.1 1.1M12.2 3.5L9.7 6l-3.4-.4 3.7 3.7" />
  ),
  repeat: <path d="M4.5 10a5.5 5.5 0 1 1 1.6 3.9M4.5 6.2V10h3.8" />,
  eyedropper: (
    <path d="M13.8 3.6l2.6 2.6-1.8 1.8.9.9-1.2 1.2-.9-.9-4.7 4.7a2 2 0 0 1-1.4.6H5v-2.3c0-.5.2-1 .6-1.4l4.7-4.7-.9-.9 1.2-1.2.9.9 2.3-2.3z" />
  ),
  gear: (
    <>
      <circle cx="10" cy="10" r="2.6" />
      <path d="M10 3.2v1.6M10 15.2v1.6M3.2 10h1.6M15.2 10h1.6M5.2 5.2l1.1 1.1M13.7 13.7l1.1 1.1M14.8 5.2l-1.1 1.1M6.3 13.7l-1.1 1.1" />
    </>
  ),
  sparkles: (
    <path d="M10 3.2l1.4 4.1 4.1 1.4-4.1 1.4-1.4 4.1-1.4-4.1-4.1-1.4 4.1-1.4L10 3.2zM15.2 13l.6 1.8 1.8.6-1.8.6-.6 1.8-.6-1.8-1.8-.6 1.8-.6.6-1.8z" />
  ),
  translate: (
    <path d="M3.5 5.5h7M7 4v1.5M9.5 5.5c-.6 2.8-2.4 5-5.2 6.5M5.5 7.5c1 1.7 2.4 3.1 4.2 4.2M11 15.5l2.6-7 2.6 7M11.9 13.2h3.4" />
  ),
  sidebar: (
    <>
      <rect x="3" y="4" width="14" height="12" rx="2" />
      <path d="M12.2 4v12" />
    </>
  ),
  globe: (
    <>
      <circle cx="10" cy="10" r="6.5" />
      <ellipse cx="10" cy="10" rx="3" ry="6.5" />
      <path d="M3.8 10h12.4" />
    </>
  ),
  mcp: (
    <>
      <circle cx="5.2" cy="6" r="1.8" />
      <circle cx="14.8" cy="6" r="1.8" />
      <circle cx="10" cy="14.5" r="1.8" />
      <path d="M6.8 6.9l2.4 6M13.2 6.9l-2.4 6M7 6h6" />
    </>
  ),
  search: (
    <>
      <circle cx="9" cy="9" r="5" />
      <path d="M13 13l3.2 3.2" />
    </>
  ),
  history: <path d="M4.2 10a5.8 5.8 0 1 1 1.7 4.1M4.2 6.5V10h3.5M10 6.8v3.4l2.4 1.5" />,
  trash: (
    <path d="M4.2 6h11.6M7.5 6V4.5a1 1 0 0 1 1-1h3a1 1 0 0 1 1 1V6M6 6l.7 9.6a1.2 1.2 0 0 0 1.2 1.1h4.2a1.2 1.2 0 0 0 1.2-1.1L14 6" />
  ),
  mic: (
    <>
      <rect x="7.5" y="3.2" width="5" height="8.5" rx="2.5" />
      <path d="M5 10.2a5 5 0 0 0 10 0M10 15.2v2.3" />
    </>
  ),
  up: <path d="M10 15.5V4.8M5.8 8.8L10 4.5l4.2 4.3" />,
  check: <path d="M4.5 10.3l3.6 3.6 7.4-7.8" />,
  x: <path d="M5.2 5.2l9.6 9.6M14.8 5.2l-9.6 9.6" />,
  undo: <path d="M5 8.5h6.5a3.5 3.5 0 1 1 0 7H8.5M5 8.5l2.8-2.8M5 8.5l2.8 2.8" />,
  redo: <path d="M15 8.5H8.5a3.5 3.5 0 1 0 0 7h3M15 8.5l-2.8-2.8M15 8.5l-2.8 2.8" />,
  photo: (
    <>
      <rect x="3.2" y="4.5" width="13.6" height="11" rx="1.8" />
      <circle cx="7.2" cy="8" r="1.2" />
      <path d="M3.6 13.6l3.4-3.2 2.8 2.6 2.2-2 4.4 3.5" />
    </>
  ),
  code: <path d="M7 6.5L3.5 10 7 13.5M13 6.5L16.5 10 13 13.5M11.2 5.2L8.8 14.8" />,
  text: <path d="M4 5.5h12M4 9.5h10M4 13.5h7" />,
  arrow: <path d="M5 15L15 5M8.5 5H15v6.5" />,
  shapes: (
    <>
      <rect x="3.5" y="3.5" width="7.5" height="7.5" rx="1.4" />
      <circle cx="12.5" cy="12.5" r="4" />
    </>
  ),
  pen: <path d="M4.2 15.8l1-3.5L13 4.5a1.6 1.6 0 0 1 2.3 2.3l-7.8 7.8-3.3 1.2z" />,
  blur: (
    <>
      <rect x="4" y="4" width="4" height="4" rx="0.8" />
      <rect x="12" y="4" width="4" height="4" rx="0.8" />
      <rect x="8" y="8" width="4" height="4" rx="0.8" />
      <rect x="4" y="12" width="4" height="4" rx="0.8" />
      <rect x="12" y="12" width="4" height="4" rx="0.8" />
    </>
  ),
  step: (
    <>
      <circle cx="10" cy="10" r="6.5" />
      <path d="M9.8 7.2v5.6M8.5 8.2l1.3-1" />
    </>
  ),
  eraser: (
    <path d="M7.5 15.5h8.5M4.4 11.4l6.2-6.2a1.7 1.7 0 0 1 2.4 0l2.6 2.6a1.7 1.7 0 0 1 0 2.4l-5.3 5.3H7.4l-3-3a1.5 1.5 0 0 1 0-1.1z" />
  ),
  scroll: <path d="M10 3.2v13.6M7.2 6L10 3.2 12.8 6M7.2 14l2.8 2.8 2.8-2.8M4 10h12" />,
  split: (
    <>
      <rect x="3.5" y="3.5" width="13" height="13" rx="1.8" />
      <path d="M3.5 10h13" />
    </>
  ),
  play: <path d="M6.5 4.8l9 5.2-9 5.2V4.8z" fill="currentColor" stroke="none" />,
  pause: (
    <>
      <rect x="5.8" y="4.8" width="2.8" height="10.4" rx="0.8" fill="currentColor" stroke="none" />
      <rect x="11.4" y="4.8" width="2.8" height="10.4" rx="0.8" fill="currentColor" stroke="none" />
    </>
  ),
  shield: (
    <path d="M10 3L15.8 5.4v4.6c0 3.6-2.5 6.3-5.8 7.2-3.3-.9-5.8-3.6-5.8-7.2V5.4L10 3zM7.5 10.2l1.8 1.8 3.4-3.6" />
  ),
  keyboard: (
    <>
      <rect x="3" y="5.5" width="14" height="9" rx="1.8" />
      <path d="M6 8.5h1M9.5 8.5h1M13 8.5h1M6.5 11.8h7" />
    </>
  ),
  cpu: (
    <>
      <rect x="5.5" y="5.5" width="9" height="9" rx="1.6" />
      <path d="M8 3.2v2.3M12 3.2v2.3M8 14.5v2.3M12 14.5v2.3M3.2 8h2.3M3.2 12h2.3M14.5 8h2.3M14.5 12h2.3" />
    </>
  ),
  info: (
    <>
      <circle cx="10" cy="10" r="6.5" />
      <path d="M10 9.2v4M10 6.8h.01" />
    </>
  ),
  sun: (
    <>
      <circle cx="10" cy="10" r="3.2" />
      <path d="M10 3v1.6M10 15.4V17M3 10h1.6M15.4 10H17M5 5l1.2 1.2M13.8 13.8L15 15M15 5l-1.2 1.2M6.2 13.8L5 15" />
    </>
  ),
  plus: <path d="M10 4.5v11M4.5 10h11" />,
  edit: <path d="M12.8 4.4l2.8 2.8-8.2 8.2H4.6v-2.8l8.2-8.2z" />,
  grip: <path d="M4.5 7h11M4.5 10h11M4.5 13h11" />,
  chevDown: <path d="M5.5 8l4.5 4.5L14.5 8" />,
  chevRight: <path d="M8 5.5l4.5 4.5L8 14.5" />,
  expand: <path d="M11.5 4.5h4v4M8.5 15.5h-4v-4M15.5 4.5L11 9M4.5 15.5L9 11" />,
  speaker: <path d="M4.5 8.2h2.8l3.5-3v9.6l-3.5-3H4.5V8.2zM13.5 7.5a3.5 3.5 0 0 1 0 5" />,
  scissors: (
    <>
      <circle cx="6.2" cy="6.2" r="2" />
      <circle cx="6.2" cy="13.8" r="2" />
      <path d="M8 7.4l8 5.2M8 12.6l8-5.2" />
    </>
  ),
  clock: (
    <>
      <circle cx="10" cy="10" r="6.5" />
      <path d="M10 6.5V10l2.5 1.8" />
    </>
  ),
  more: (
    <>
      <circle cx="5.5" cy="10" r="1.1" fill="currentColor" stroke="none" />
      <circle cx="10" cy="10" r="1.1" fill="currentColor" stroke="none" />
      <circle cx="14.5" cy="10" r="1.1" fill="currentColor" stroke="none" />
    </>
  ),
  eye: (
    <>
      <path d="M2.8 10s2.8-4.5 7.2-4.5S17.2 10 17.2 10s-2.8 4.5-7.2 4.5S2.8 10 2.8 10z" />
      <circle cx="10" cy="10" r="2.1" />
    </>
  ),
};

export const SmIcon: React.FC<{
  name: SmIconName;
  size?: number;
  className?: string;
  style?: React.CSSProperties;
}> = ({ name, size = 14, className, style }) => (
  <svg
    width={size}
    height={size}
    viewBox="0 0 20 20"
    fill="none"
    stroke="currentColor"
    strokeWidth={1.45}
    strokeLinecap="round"
    strokeLinejoin="round"
    aria-hidden="true"
    className={className}
    style={style}
  >
    {ICON_ELEMENTS[name]}
  </svg>
);
