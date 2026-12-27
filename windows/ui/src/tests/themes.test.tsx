/// <reference types="vite/client" />
import { describe, expect, it } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import { App } from '../App';
import { ALL_LOGOS, ALL_THEMES } from '../shared/types';
import { PinWindow } from '../windows/PinWindow';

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

  it('wires 6-theme Pin luminous rim & subtle glow tokens to PinWindow and removes both when shadow is disabled', () => {
    const { unmount } = render(<PinWindow lang="zh-Hans" label="pin-glow-test" imagePath="" />);
    const surface = screen.getByTestId('pin-image-surface');
    expect(surface.style.border).toContain('var(--sm-pin-rim-border)');
    expect(surface.style.boxShadow).toContain('var(--sm-pin-glow-shadow)');

    // Unchecking "阴影" in right-click menu removes BOTH glow shadow and theme rim border completely
    fireEvent.contextMenu(surface, { clientX: 40, clientY: 40 });
    fireEvent.click(screen.getByText('阴影'));
    expect(surface.style.border).not.toContain('var(--sm-pin-rim-border)');
    expect(surface.style.boxShadow).toBe('none');
    unmount();
  });
});
