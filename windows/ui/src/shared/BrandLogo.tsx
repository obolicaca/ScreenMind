import React from 'react';
import type { AppLogoStyleId, AppThemeId } from './types';

interface IconSpec {
  isDark: boolean;
  bgStops: [string, string, string];
  outerStops: [string, string, string];
  innerStops: [string, string];
  frameStroke: string;
  rimColor: string;
  rimWidth: number;
}

const ICON_SPECS: Record<AppThemeId, IconSpec> = {
  citrus_frost: {
    isDark: false,
    bgStops: ['#FFFFFF', '#FFFDFB', '#FFF5EE'],
    outerStops: ['#FF7B29', '#FF4D14', '#E02805'],
    innerStops: ['#FFBE7B', '#FF8E47'],
    frameStroke: '#FF5A1F',
    rimColor: 'rgba(234, 88, 12, 0.14)',
    rimWidth: 1.25,
  },
  apple_monochrome: {
    isDark: false,
    bgStops: ['#FFFFFF', '#FAFAFC', '#F1F2F6'],
    outerStops: ['#3A3B42', '#1F2024', '#0E0F12'],
    innerStops: ['#B8BCC6', '#7A7F8C'],
    frameStroke: '#1D1D1F',
    rimColor: 'rgba(29, 29, 31, 0.12)',
    rimWidth: 1.25,
  },
  liquid_crystal: {
    isDark: true,
    bgStops: ['#6B8D87', '#334E53', '#192B32'],
    outerStops: ['#67E8F9', '#0EA5E9', '#0369A1'],
    innerStops: ['#BAE6FD', '#38BDF8'],
    frameStroke: '#E0F2FE',
    rimColor: 'rgba(255, 255, 255, 0)',
    rimWidth: 0,
  },
  mist_frosted: {
    isDark: false,
    bgStops: ['#FFFFFF', '#F5FAFF', '#E6F2FF'],
    outerStops: ['#47AEFF', '#0A84FF', '#0056CC'],
    innerStops: ['#C2E6FF', '#73C2FF'],
    frameStroke: '#0A84FF',
    rimColor: 'rgba(10, 132, 255, 0.16)',
    rimWidth: 1.3,
  },
  obsidian_smoked: {
    isDark: true,
    bgStops: ['#222F44', '#121A27', '#090D15'],
    outerStops: ['#60D5FA', '#0EA5E9', '#0369A1'],
    innerStops: ['#BAE6FD', '#38BDF8'],
    frameStroke: '#7DD3FC',
    rimColor: 'rgba(125, 211, 252, 0.30)',
    rimWidth: 1.4,
  },
  sakura_mist: {
    isDark: false,
    bgStops: ['#FFFFFF', '#FFF6FA', '#FFE6F0'],
    outerStops: ['#FB98BE', '#EA5B93', '#C42E68'],
    innerStops: ['#FFE0EC', '#FBA8C8'],
    frameStroke: '#EA5B93',
    rimColor: 'rgba(232, 106, 152, 0.20)',
    rimWidth: 1.35,
  },
};

const OUTER_FLAME_PATH =
  'M33.4 9.5 C33.4 9.5 48.2 21.8 49.4 35.6 C50.3 46.2 42.6 54.6 32.0 54.6 C21.4 54.6 14.2 46.8 14.2 37.0 C14.2 30.8 16.9 25.0 20.5 21.1 C21.0 24.4 22.3 26.8 24.1 28.0 C23.6 20.2 27.6 13.8 33.4 9.5 Z';

const INNER_FLAME_PATH =
  'M32.6 25.2 C32.6 25.2 42.4 33.4 42.8 41.6 C43.1 47.9 38.4 52.2 32.1 52.2 C25.8 52.2 21.6 48.0 21.6 42.0 C21.6 35.8 26.8 29.8 32.6 25.2 Z';

const S_WISP_PATH =
  'M36.6 23.4 C30.8 25.6 28.2 29.2 30.8 32.8 C33.4 36.2 40.2 37.2 39.8 43.2 C39.4 47.8 33.8 50.8 26.8 49.4 C31.2 47.8 33.8 45.4 33.6 42.4 C33.4 39.2 26.6 37.8 24.8 33.6 C23.0 29.2 28.2 23.6 36.6 23.4 Z';

export const BrandLogo: React.FC<{
  theme: AppThemeId;
  style: AppLogoStyleId;
  size?: number;
}> = ({ theme, style, size = 36 }) => {
  const uid = React.useId().replace(/:/g, '');
  const spec = ICON_SPECS[theme];

  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 64 64"
      fill="none"
      role="img"
      aria-label="ScreenMind Logo"
    >
      <defs>
        <linearGradient id={`${uid}-bg`} x1="10" y1="4" x2="54" y2="60" gradientUnits="userSpaceOnUse">
          <stop offset="0%" stopColor={spec.bgStops[0]} />
          <stop offset="55%" stopColor={spec.bgStops[1]} />
          <stop offset="100%" stopColor={spec.bgStops[2]} />
        </linearGradient>
        <linearGradient id={`${uid}-sheen`} x1="32" y1="0" x2="32" y2="26" gradientUnits="userSpaceOnUse">
          <stop offset="0%" stopColor="#FFFFFF" stopOpacity={spec.isDark ? 0.28 : 0.55} />
          <stop offset="100%" stopColor="#FFFFFF" stopOpacity="0" />
        </linearGradient>
        <linearGradient id={`${uid}-outer`} x1="32" y1="9" x2="32" y2="55" gradientUnits="userSpaceOnUse">
          <stop offset="0%" stopColor={spec.outerStops[0]} />
          <stop offset="52%" stopColor={spec.outerStops[1]} />
          <stop offset="100%" stopColor={spec.outerStops[2]} />
        </linearGradient>
        <linearGradient id={`${uid}-inner`} x1="32" y1="24" x2="32" y2="53" gradientUnits="userSpaceOnUse">
          <stop offset="0%" stopColor={spec.innerStops[0]} />
          <stop offset="100%" stopColor={spec.innerStops[1]} />
        </linearGradient>
        <clipPath id={`${uid}-squircle`}>
          <rect x="0" y="0" width="64" height="64" rx="15" ry="15" />
        </clipPath>
      </defs>

      <g clipPath={`url(#${uid}-squircle)`}>
        <rect x="0" y="0" width="64" height="64" fill={`url(#${uid}-bg)`} />
        <ellipse cx="32" cy="6" rx="34" ry="16" fill={`url(#${uid}-sheen)`} />

        {style === 's_flow_flame' ? (
          <g>
            <path d={OUTER_FLAME_PATH} fill={`url(#${uid}-outer)`} />
            <path d={INNER_FLAME_PATH} fill={`url(#${uid}-inner)`} opacity="0.68" />
            <path d={S_WISP_PATH} fill="#FFFFFF" opacity="0.96" />
          </g>
        ) : (
          <g>
            <g
              stroke={spec.frameStroke}
              strokeOpacity={spec.isDark ? 0.72 : 0.42}
              strokeWidth="3.6"
              strokeLinecap="round"
              strokeLinejoin="round"
              fill="none"
            >
              <path d="M10.5 23.5 L10.5 15.8 C10.5 12.87 12.87 10.5 15.8 10.5 L23.5 10.5" />
              <path d="M53.5 40.5 L53.5 48.2 C53.5 51.13 51.13 53.5 48.2 53.5 L40.5 53.5" />
            </g>
            <g transform="translate(32 32) scale(0.84) translate(-32 -32)">
              <path d={OUTER_FLAME_PATH} fill={`url(#${uid}-outer)`} />
              <path d={INNER_FLAME_PATH} fill={`url(#${uid}-inner)`} />
            </g>
          </g>
        )}

        {spec.rimWidth > 0 && (
          <rect
            x="0.85"
            y="0.85"
            width="62.3"
            height="62.3"
            rx="14.15"
            ry="14.15"
            stroke={spec.rimColor}
            strokeWidth={spec.rimWidth}
            fill="none"
          />
        )}
      </g>
    </svg>
  );
};
