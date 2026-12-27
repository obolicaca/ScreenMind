import { fireEvent, render, screen } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import { BrandLogo, ICON_SPECS, MenuBarGlyph } from '../shared/BrandLogo';
import {
  CUSTOM_SVGS,
  CustomIcon,
  SF_METRICS,
  SfIcon,
  SmIcon,
  computeSfOpticalSize,
} from '../shared/Icons';
import {
  ColorPalettePopover,
  ContextMenu,
  CURATED_PALETTE_18,
  DarkTooltip,
  normalizeHexColor,
  ThemedCheckbox,
  ThemedCombobox,
  ThemedNumberInput,
  ThemedSelect,
  ToastHUD,
  UnifiedExportPopover,
} from '../shared/Primitives';
import { isImeComposingEvent } from '../shared/useImeGuard';
import { TrayPopover } from '../windows/TrayPopover';

describe('Stage 1 blueprint primitives, 178 SF icons & design system', () => {
  it('bundles all 178 authentic macOS SF Symbol 3x metrics (incl. bolt/bookmark/link/arrow.up.to.line) and computes optical dimensions', () => {
    expect(Object.keys(SF_METRICS).length).toBe(178);
    expect(SF_METRICS['arrow.up.to.line']).toBeTruthy();
    expect(SF_METRICS['bolt']).toBeTruthy();
    expect(SF_METRICS['bookmark']).toBeTruthy();
    expect(SF_METRICS['link']).toBeTruthy();
    expect(Object.keys(CUSTOM_SVGS).length).toBe(11);
    const sz = computeSfOpticalSize('aqi.medium', 13);
    expect(sz.w).toBeCloseTo((19 * 13) / 14.5, 2);
    expect(sz.h).toBeCloseTo((18 * 13) / 14.5, 2);
    const { container } = render(<SfIcon name="square.on.circle" pt={13} />);
    const el = container.querySelector('.sf-ico');
    expect(el?.getAttribute('data-sf')).toBe('square.on.circle');
  });

  it('renders authentic 1.45px SwiftUI custom SVGs via CustomIcon and SmIcon', () => {
    const { container } = render(<CustomIcon name="copy_squares" size={14.5} />);
    expect(container.querySelector('svg')?.getAttribute('stroke-width')).toBe('1.45');
    const { container: c2 } = render(<SmIcon name="save" size={14.5} />);
    expect(c2.querySelector('.c-ico')?.getAttribute('data-custom')).toBe('save_tray');
  });

  it('keeps liquid_crystal strictly borderless and renders MenuBarGlyph + HIG dock mode', () => {
    expect(ICON_SPECS.liquid_crystal.rimWidth).toBe(0);
    const { container: c1 } = render(<BrandLogo theme="liquid_crystal" style="s_flow_flame" size={52} higDock />);
    expect(c1.querySelector('svg')?.getAttribute('viewBox')).toBe('0 0 80 80');
    const { container: c2 } = render(<MenuBarGlyph style="capture_flame" size={16} />);
    expect(c2.querySelector('path')?.getAttribute('fill-rule')).toBe('evenodd');
  });

  it('renders 218px UnifiedExportPopover with Quick Save / Save As toggle and exports selected format', () => {
    const onExport = vi.fn();
    const onClose = vi.fn();
    render(
      <UnifiedExportPopover
        open={true}
        lang="zh-Hans"
        defaultDir="~/Pictures/ScreenMind"
        onExport={onExport}
        onClose={onClose}
      />,
    );
    expect(screen.getByText('一键保存')).toBeTruthy();
    fireEvent.click(screen.getByText('另存为…'));
    fireEvent.click(screen.getByText('无损原图'));
    expect(onExport).toHaveBeenCalledWith('png', 'save_as');
    expect(onClose).toHaveBeenCalled();
  });

  it('renders ToastHUD, DarkTooltip, and Portal ContextMenu with cascading submenu cleanly', () => {
    const onSub = vi.fn();
    render(
      <>
        <ToastHUD message="已保存至默认截图目录" />
        <DarkTooltip text="复制到剪贴板 (Ctrl+C)">
          <button type="button">Copy</button>
        </DarkTooltip>
        <ContextMenu
          open={true}
          x={20}
          y={20}
          onClose={() => {}}
          items={[
            { id: 'copy', label: '复制', shortcut: 'Ctrl+C', onSelect: () => {} },
            {
              id: 'zoom',
              label: '缩放',
              children: [{ id: 'z-150', label: '150%', onSelect: onSub }],
            },
          ]}
        />
      </>,
    );
    expect(screen.getByText('已保存至默认截图目录')).toBeTruthy();
    expect(screen.getAllByRole('menuitem').length).toBe(2);
    fireEvent.mouseEnter(screen.getByText('缩放'));
    expect(screen.getByText('150%')).toBeTruthy();
    fireEvent.click(screen.getByText('150%'));
    expect(onSub).toHaveBeenCalledTimes(1);
  });

  it('renders Blueprint-1 frosted Portal ThemedSelect with group headers, keyboard nav, and zero native <select>', () => {
    const onChange = vi.fn();
    render(
      <ThemedSelect
        ariaLabel="模型服务商"
        value="openai"
        onChange={onChange}
        options={[
          { value: 'openai', label: 'OpenAI', group: '云端服务商' },
          { value: 'claude', label: 'Anthropic Claude', group: '云端服务商' },
          { value: 'ollama', label: 'Ollama 本地模型', group: '本地推理' },
        ]}
      />,
    );
    expect(document.querySelectorAll('select').length).toBe(0);
    const trigger = screen.getByRole('combobox', { name: '模型服务商' });
    fireEvent.click(trigger);
    expect(screen.getByRole('listbox')).toBeTruthy();
    expect(screen.getByText('云端服务商')).toBeTruthy();
    expect(screen.getByText('本地推理')).toBeTruthy();
    fireEvent.keyDown(window, { key: 'ArrowDown' });
    fireEvent.keyDown(window, { key: 'Enter' });
    expect(onChange).toHaveBeenCalledWith('claude');
  });

  it('renders Portal ThemedCombobox (zero <datalist> / input[list]), filters live, handles ArrowDown/Enter/Esc & outside click', () => {
    const onChange = vi.fn();
    const { rerender } = render(
      <ThemedCombobox
        ariaLabel="默认模型"
        value=""
        options={['claude-sonnet-4', 'gpt-4.1-mini', 'gemini-2.5-flash', 'qwen3-vl-plus']}
        onChange={onChange}
      />,
    );
    expect(document.querySelectorAll('datalist').length).toBe(0);
    expect(document.querySelectorAll('input[list]').length).toBe(0);
    const input = screen.getByRole('combobox', { name: '默认模型' }) as HTMLInputElement;
    expect(input.getAttribute('autocomplete')).toBe('off');

    fireEvent.focus(input);
    expect(screen.getByTestId('themed-combobox-menu')).toBeTruthy();
    expect(screen.getAllByRole('option').length).toBe(4);

    // Filter live
    fireEvent.change(input, { target: { value: 'gpt' } });
    expect(onChange).toHaveBeenCalledWith('gpt');
    rerender(
      <ThemedCombobox
        ariaLabel="默认模型"
        value="gpt"
        options={['claude-sonnet-4', 'gpt-4.1-mini', 'gemini-2.5-flash', 'qwen3-vl-plus']}
        onChange={onChange}
      />,
    );
    expect(screen.getAllByRole('option').length).toBe(1);
    fireEvent.keyDown(input, { key: 'Enter' });
    expect(onChange).toHaveBeenLastCalledWith('gpt-4.1-mini');
    expect(screen.queryByTestId('themed-combobox-menu')).toBeNull();

    // Reopen via chevron toggle & close on Escape
    fireEvent.click(screen.getByLabelText('默认模型 列表'));
    expect(screen.getByTestId('themed-combobox-menu')).toBeTruthy();
    fireEvent.keyDown(input, { key: 'Escape' });
    expect(screen.queryByTestId('themed-combobox-menu')).toBeNull();

    // Reopen & close on outside mousedown
    fireEvent.click(screen.getByLabelText('默认模型 列表'));
    expect(screen.getByTestId('themed-combobox-menu')).toBeTruthy();
    fireEvent.mouseDown(document.body);
    expect(screen.queryByTestId('themed-combobox-menu')).toBeNull();
  });

  it('renders ThemedCheckbox and ThemedNumberInput with zero native checkboxes', () => {
    const onCheck = vi.fn();
    const onNum = vi.fn();
    render(
      <>
        <ThemedCheckbox checked={false} ariaLabel="勾选条目" onChange={onCheck} />
        <ThemedNumberInput value={3} min={1} max={8} ariaLabel="行数" onChange={onNum} />
      </>,
    );
    expect(document.querySelectorAll('input[type="checkbox"]').length).toBe(0);
    fireEvent.click(screen.getByRole('checkbox', { name: '勾选条目' }));
    expect(onCheck).toHaveBeenCalledWith(true);
    fireEvent.click(screen.getByLabelText('行数 增加'));
    expect(onNum).toHaveBeenCalledWith(4);
    fireEvent.click(screen.getByLabelText('行数 减小'));
    expect(onNum).toHaveBeenCalledWith(2);
  });

  it('blocks IME composition events (isComposing or keyCode 229)', () => {
    expect(isImeComposingEvent({ nativeEvent: { isComposing: true } as KeyboardEvent, keyCode: 13 })).toBe(true);
    expect(isImeComposingEvent({ nativeEvent: { isComposing: false } as KeyboardEvent, keyCode: 229 })).toBe(true);
    expect(isImeComposingEvent({ nativeEvent: { isComposing: false } as KeyboardEvent, keyCode: 13 })).toBe(false);
  });

  it('renders TrayPopover live recording banner, click-through bar, and exact Windows shortcuts', () => {
    const onExit = vi.fn();
    render(
      <TrayPopover
        theme="mist_frosted"
        logo="s_flow_flame"
        lang="zh-Hans"
        syncIcon={true}
        ready={true}
        pinCount={2}
        clickThroughCount={1}
        isRecording={true}
        recordingElapsedSecs={42}
        activeWindowTitle="VS Code · parser.rs"
        hotkeyConflictCount={0}
        onOpenWindow={() => {}}
        onOpenSettings={() => {}}
        onExitClickThrough={onExit}
      />,
    );
    expect(screen.getByText('Ctrl+Shift+A')).toBeTruthy();
    expect(screen.getByText('Ctrl+Alt+A')).toBeTruthy();
    expect(screen.getByText('00:42')).toBeTruthy();
    expect(screen.getByText('VS Code · parser.rs')).toBeTruthy();
    fireEvent.click(screen.getByText('退出穿透'));
    expect(onExit).toHaveBeenCalled();
  });

  it('renders 1:1 macOS ColorPalettePopover (header, system picker, 18 swatches, HEX input & Apply)', () => {
    expect(normalizeHexColor('ff5500')).toBe('#FF5500');
    expect(normalizeHexColor('#0af')).toBe('#00AAFF');
    expect(normalizeHexColor('xyz')).toBeNull();

    const onSelect = vi.fn();
    const onClose = vi.fn();
    const onSystemPick = vi.fn();
    render(
      <ColorPalettePopover
        open={true}
        onClose={onClose}
        value="#E30000"
        lang="zh-Hans"
        onSelect={onSelect}
        onSystemPick={onSystemPick}
      />,
    );
    expect(screen.getByText('调色板')).toBeTruthy();
    expect(screen.getByText('系统取色')).toBeTruthy();
    expect(screen.getByText('HEX')).toBeTruthy();
    expect(screen.getByText('应用')).toBeTruthy();
    for (const c of CURATED_PALETTE_18) {
      expect(screen.getByLabelText(`Palette ${c}`)).toBeTruthy();
    }

    fireEvent.click(screen.getByLabelText('Palette #2563EB'));
    expect(onSelect).toHaveBeenCalledWith('#2563EB');

    const hexInput = screen.getByLabelText('HEX 色值') as HTMLInputElement;
    fireEvent.change(hexInput, { target: { value: '12ab34' } });
    fireEvent.click(screen.getByText('应用'));
    expect(onSelect).toHaveBeenLastCalledWith('#12AB34');
    expect(onClose).toHaveBeenCalledTimes(1);

    fireEvent.click(screen.getByText('系统取色'));
    expect(onSystemPick).toHaveBeenCalledTimes(1);
  });

  it('aligns ALL ContextMenu rows on a uniform left checkmark gutter when any item is checkable (1:1 macOS NSMenu)', () => {
    const { unmount } = render(
      <ContextMenu
        open={true}
        x={40}
        y={40}
        onClose={() => {}}
        items={[
          { id: 'copy', label: '复制', shortcut: 'Ctrl+C' },
          { type: 'sep' },
          { id: 'shadow', label: '阴影', checked: true },
          { id: 'top', label: '始终置顶', checked: false },
          {
            id: 'zoom',
            label: '缩放 (100%)',
            children: [
              { id: 'z50', label: '50%', checked: false },
              { id: 'z100', label: '100%', checked: true },
            ],
          },
          { id: 'close', label: '关闭' },
        ]}
      />,
    );
    const menu = screen.getByTestId('context-menu-primary');
    expect(menu.getAttribute('data-has-check-column')).toBe('true');
    // Every single one of the 5 menuitem rows reserves the exact same fixed left checkmark gutter
    expect(menu.querySelectorAll('[data-menu-check-gutter="true"]').length).toBe(5);
    expect(menu.textContent).not.toContain('✓'); // uses crisp SF checkmark icon instead of Unicode tick

    // Hovering submenu opens compact max-content submenu to the RIGHT of the primary menu
    fireEvent.mouseEnter(screen.getByText('缩放 (100%)').closest('button')!);
    const sub = screen.getByTestId('context-menu-submenu');
    expect(sub.style.width).toBe('max-content');
    expect(sub.style.minWidth).toBe('84px');
    expect(parseFloat(sub.style.left)).toBeGreaterThan(parseFloat(menu.style.left) + 200);
    unmount();
  });
});
