import { describe, expect, it } from 'vitest';
import { render, screen } from '@testing-library/react';
import { App } from '../App';
import { ALL_LOGOS, ALL_THEMES } from '../shared/types';

describe('ScreenMind Windows Phase 0 Theme & Logo Parity', () => {
  it('defines all 6 themes matching macOS AppTheme', () => {
    expect(ALL_THEMES.map((t) => t.id)).toEqual([
      'apple_monochrome',
      'citrus_frost',
      'liquid_crystal',
      'mist_frosted',
      'obsidian_smoked',
      'sakura_mist',
    ]);
  });

  it('defines both Flame logo styles matching macOS AppLogoStyle', () => {
    expect(ALL_LOGOS.map((l) => l.id)).toEqual(['s_flow_flame', 'capture_flame']);
  });

  it('renders bootstrap shell with all 6 theme buttons', () => {
    render(<App />);
    for (const t of ALL_THEMES) {
      expect(screen.getByText(t.nameZh)).toBeTruthy();
    }
  });
});
