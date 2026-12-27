import { fireEvent, render, screen } from '@testing-library/react';
import { describe, expect, it, vi } from 'vitest';
import {
  AICitationList,
  AIMcpApprovalCard,
  AIReasoningFold,
  RecentClipboardPopover,
} from '../shared/AIChatComponents';
import { ANNOTATION_TEXT_FONTS_10, AnnotationPropertyBar } from '../shared/AnnotationPropertyBar';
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
  ConfirmPopover,
  ContextMenu,
  CURATED_PALETTE_18,
  DarkTooltip,
  EmptyStateCard,
  normalizeHexColor,
  SegmentedControl,
  ThemedCheckbox,
  ThemedCombobox,
  ThemedNumberInput,
  ThemedSearchInput,
  ThemedSelect,
  ThemedSlider,
  ToastHUD,
  UnifiedExportPopover,
  WindowTitlebar,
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

  it('renders unified WindowTitlebar (flex + 3-column grid), SegmentedControl (accent & clean), ConfirmPopover, ThemedSearchInput, ThemedSlider & EmptyStateCard', () => {
    const onSeg = vi.fn();
    const onConfirm = vi.fn();
    const onCloseConfirm = vi.fn();
    const onSearch = vi.fn();
    const onSlide = vi.fn();

    const { unmount } = render(
      <div>
        <WindowTitlebar
          theme="sakura_mist"
          logo="s_flow_flame"
          lang="zh-Hans"
          title="测试窗口"
          testId="test-grid-titlebar"
          center={
            <SegmentedControl
              variant="accent"
              value="a"
              onChange={onSeg}
              testId="test-seg-accent"
              options={[
                { value: 'a', label: '模式 A', sfIcon: 'sparkles' },
                { value: 'b', label: '模式 B', sfIcon: 'character.book.closed' },
              ]}
            />
          }
        />
        <SegmentedControl
          variant="clean"
          fullWidth
          value="x"
          onChange={onSeg}
          testId="test-seg-clean"
          options={[
            { value: 'x', label: '选项 X' },
            { value: 'y', label: '选项 Y' },
          ]}
        />
        <ConfirmPopover
          open={true}
          onClose={onCloseConfirm}
          title="确认删除？"
          description="该操作不可撤销。"
          cancelLabel="取消"
          testId="test-confirm-popover"
          actions={[{ id: 'del', label: '立即删除', variant: 'danger', onClick: onConfirm }]}
        />
        <ThemedSearchInput
          value="hello"
          onChange={onSearch}
          countBadge={3}
          placeholder="搜索内容"
          testId="test-search-input"
        />
        <ThemedSlider
          variant="slender"
          min={20}
          max={100}
          value={80}
          onChange={onSlide}
          ariaLabel="Opacity"
          leadingIconSf="circle.lefthalf.filled"
          testId="test-slender-slider"
        />
        <ThemedSlider
          variant="standard"
          min={0}
          max={48}
          value={24}
          onChange={onSlide}
          ariaLabel="Frame Padding"
          testId="test-standard-slider"
        />
        <EmptyStateCard iconSf="clipboard" title="暂无内容" subtitle="复制后自动入库" testId="test-empty-card" />
      </div>,
    );

    expect(screen.getByTestId('test-grid-titlebar').style.display).toBe('grid');
    expect(screen.getByTestId('window-brand-logo').getAttribute('data-theme-logo')).toBe('sakura_mist');
    expect(screen.getByTestId('window-caption-controls').querySelectorAll('button').length).toBe(3);

    fireEvent.click(screen.getByText('模式 B'));
    expect(onSeg).toHaveBeenCalledWith('b');
    fireEvent.click(screen.getByText('选项 Y'));
    expect(onSeg).toHaveBeenCalledWith('y');

    expect(screen.getByTestId('test-confirm-popover')).toBeTruthy();
    fireEvent.click(screen.getByText('立即删除'));
    expect(onConfirm).toHaveBeenCalledTimes(1);
    fireEvent.click(screen.getByText('取消'));
    expect(onCloseConfirm).toHaveBeenCalledTimes(1);

    fireEvent.click(screen.getByLabelText('Clear search'));
    expect(onSearch).toHaveBeenCalledWith('');

    fireEvent.change(screen.getByLabelText('Opacity'), { target: { value: '60' } });
    expect(onSlide).toHaveBeenCalledWith(60);
    fireEvent.change(screen.getByLabelText('Frame Padding'), { target: { value: '32' } });
    expect(onSlide).toHaveBeenCalledWith(32);

    expect(screen.getByTestId('test-empty-card').textContent).toContain('暂无内容');
    unmount();
  });

  it('renders shared AnnotationPropertyBar (standard + floatingCapsuleMode) and AIChatComponents cleanly', () => {
    const onShapeKind = vi.fn();
    const onColor = vi.fn();
    const onDecision = vi.fn();
    const onToggleReason = vi.fn();

    const { unmount } = render(
      <div>
        <AnnotationPropertyBar
          tool="shape"
          lang="zh-Hans"
          floatingCapsuleMode
          strokeWidth={4}
          color="#E30000"
          onChangeColor={onColor}
          paletteOpen={false}
          onSetPaletteOpen={() => {}}
          opacityPct={100}
          onChangeOpacityPct={() => {}}
          shapeKind="rect"
          onChangeShapeKind={onShapeKind}
          shapeFill="outline"
          onChangeShapeFill={() => {}}
          lineKind="arrow"
          onChangeLineKind={() => {}}
          maskStyle="frosted_gaussian"
          onChangeMaskStyle={() => {}}
          blurRadius={16}
          onChangeBlurRadius={() => {}}
          stepNext={1}
          onResetStepNext={() => {}}
          stepSize="M"
          onChangeStepSize={() => {}}
          fontFamily={ANNOTATION_TEXT_FONTS_10[0]}
          onChangeFontFamily={() => {}}
          fontSize={16}
          onChangeFontSize={() => {}}
          textBold={false}
          onToggleTextBold={() => {}}
          textItalic={false}
          onToggleTextItalic={() => {}}
          textUnderline={false}
          onToggleTextUnderline={() => {}}
          eraserMode="partial"
          onChangeEraserMode={() => {}}
          eraserSize={16}
          dotTestId="shared-dot"
          opacityTestId="shared-opacity"
        />
        <AIReasoningFold lang="zh-Hans" reasoning="步骤一：分析文本" reasoningSecs={1.2} expanded={true} onToggle={onToggleReason} />
        <AIMcpApprovalCard
          lang="zh-Hans"
          approval={{ id: 'ap-1', server: 'fs', tool: 'write_file', argsJson: '{"path":"a.txt"}' }}
          onDecision={onDecision}
          testId="shared-mcp-card"
        />
        <AICitationList citations={[{ idx: 1, title: 'ScreenMind Docs', url: 'https://example.com' }]} />
      </div>,
    );

    expect(screen.getByTestId('shared-dot')).toBeTruthy();
    expect(screen.getByTestId('shared-opacity')).toBeTruthy();
    const ellipseBtn = screen.getByLabelText('椭圆');
    expect(ellipseBtn.getAttribute('data-sm-tip-pos')).toBe('top');
    fireEvent.click(ellipseBtn);
    expect(onShapeKind).toHaveBeenCalledWith('oval');

    expect(screen.getByText('步骤一：分析文本')).toBeTruthy();
    fireEvent.click(screen.getByText('允许一次'));
    expect(onDecision).toHaveBeenCalledWith('allow_once');
    expect(screen.getByText('[1] ScreenMind Docs ↗')).toBeTruthy();
    unmount();
  });

  it('renders unified RecentClipboardPopover with 6 filter pills, OCR badge, item select & open full clipboard', () => {
    const onFilter = vi.fn();
    const onSelect = vi.fn();
    const onOpenFull = vi.fn();

    const { unmount } = render(
      <RecentClipboardPopover
        open={true}
        onClose={() => {}}
        lang="zh-Hans"
        headerTitle="最近剪贴板记录（点击载入）"
        filter="all"
        onChangeFilter={onFilter}
        onSelectItem={onSelect}
        onOpenFullClipboard={onOpenFull}
        testId="test-recent-clip"
        items={[
          {
            id: 'c1',
            contentType: 'image',
            ocrText: '识别出的示例文本',
            sourceAppName: 'ScreenMind',
            metaSummary: '1376×784',
          },
        ]}
      />,
    );

    const pop = screen.getByTestId('test-recent-clip');
    expect(pop.textContent).toContain('全部');
    expect(pop.textContent).toContain('图片');
    expect(pop.textContent).toContain('文本');
    expect(pop.textContent).toContain('代码');
    expect(pop.textContent).toContain('链接');
    expect(pop.textContent).toContain('文件');
    expect(pop.textContent).toContain('OCR');

    fireEvent.click(screen.getByText('图片'));
    expect(onFilter).toHaveBeenCalledWith('image');

    fireEvent.click(screen.getByText('识别出的示例文本'));
    expect(onSelect).toHaveBeenCalledWith(expect.objectContaining({ id: 'c1' }));

    fireEvent.click(screen.getByText('打开完整超级剪贴板 (Ctrl+Shift+V)'));
    expect(onOpenFull).toHaveBeenCalledTimes(1);
    unmount();
  });

  it('anchors upward RecentClipboardPopover by CSS bottom so async first-click data load never clips off the window bottom', () => {
    const origInnerW = window.innerWidth;
    const origInnerH = window.innerHeight;
    Object.defineProperty(window, 'innerWidth', { value: 1080, configurable: true });
    Object.defineProperty(window, 'innerHeight', { value: 700, configurable: true });

    const rectSpy = vi.spyOn(HTMLElement.prototype, 'getBoundingClientRect').mockImplementation(function (this: HTMLElement) {
      if (this.getAttribute('data-testid') === 'clip-anchor-host') {
        return {
          x: 974,
          y: 646,
          left: 974,
          top: 646,
          right: 1002,
          bottom: 674,
          width: 28,
          height: 28,
          toJSON: () => ({}),
        } as DOMRect;
      }
      return {
        x: 0,
        y: 0,
        left: 0,
        top: 0,
        right: 0,
        bottom: 0,
        width: 0,
        height: 0,
        toJSON: () => ({}),
      } as DOMRect;
    });

    const renderPopover = (items: { id: string; contentType: string; textContent: string; sourceAppName: string; metaSummary: string }[], loading: boolean) => (
      <span data-testid="clip-anchor-host" style={{ position: 'relative', display: 'inline-flex' }}>
        <button type="button">Clip</button>
        <RecentClipboardPopover
          open={true}
          onClose={() => {}}
          lang="zh-Hans"
          placement="top"
          align="right"
          headerTitle="最近剪贴板记录（点击插入提问）"
          items={items}
          loading={loading}
          filter="all"
          onChangeFilter={() => {}}
          onSelectItem={() => {}}
          onOpenFullClipboard={() => {}}
          testId="async-clip-pop"
        />
      </span>
    );

    // 1. Cold first click: empty items while async IPC is in flight
    const { rerender, unmount } = render(renderPopover([], true));
    expect(screen.getByText('正在加载剪贴板记录…')).toBeTruthy();

    const portal = document.querySelector('[data-sm-popover="true"]') as HTMLElement;
    expect(portal).toBeTruthy();
    expect(portal.getAttribute('data-placement')).toBe('top');
    // Bottom locked at vh (700) - ar.top (646) + gap (6) = 60px; top stays unset so growth expands UPWARD
    expect(portal.style.bottom).toBe('60px');
    expect(portal.style.top).toBe('');

    // 2. Async IPC resolves with 6 items: bottom anchor remains rock-solid at 60px (zero downward overflow)
    const loadedItems = Array.from({ length: 6 }, (_, i) => ({
      id: `clip-${i}`,
      contentType: 'text',
      textContent: `Clipboard entry #${i + 1}`,
      sourceAppName: 'ScreenMind',
      metaSummary: '42 chars',
    }));
    rerender(renderPopover(loadedItems, false));

    expect(screen.getByText('Clipboard entry #6')).toBeTruthy();
    expect(screen.getByText('打开完整超级剪贴板 (Ctrl+Shift+V)')).toBeTruthy();
    expect(portal.getAttribute('data-placement')).toBe('top');
    expect(portal.style.bottom).toBe('60px');
    expect(portal.style.top).toBe('');
    expect(Number.parseInt(portal.style.maxHeight, 10)).toBeLessThanOrEqual(630);

    unmount();
    rectSpy.mockRestore();
    Object.defineProperty(window, 'innerWidth', { value: origInnerW, configurable: true });
    Object.defineProperty(window, 'innerHeight', { value: origInnerH, configurable: true });
  });

  it('enforces UI consistency invariants across all Windows surfaces (zero native controls, zero orphan <svg>, zero raw range/switch, zero numeric radii)', () => {
    const auditedSources = import.meta.glob(
      ['../windows/*.tsx', '../shared/ImagePreviewLightbox.tsx', '../shared/Primitives.tsx'],
      { query: '?raw', import: 'default', eager: true },
    ) as Record<string, string>;
    expect(Object.keys(auditedSources).length).toBeGreaterThanOrEqual(12);

    for (const [file, raw] of Object.entries(auditedSources)) {
      const noComments = raw.replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:])\/\/.*$/gm, '$1');

      expect(noComments, `${file} must not contain native <select> or <datalist>`).not.toMatch(/<select\b|<datalist\b/);
      expect(noComments, `${file} must not contain native checkbox inputs`).not.toMatch(/type=["']checkbox["']/);
      expect(noComments, `${file} must use semantic CSS radius tokens instead of numeric borderRadius literals`).not.toMatch(
        /borderRadius:\s*[1-9][0-9.]*\b/,
      );

      if (!file.endsWith('Primitives.tsx')) {
        expect(noComments, `${file} must not contain orphan inline <svg> (move icons to Icons.tsx)`).not.toMatch(/<svg\b/);
        expect(noComments, `${file} must use ThemedSlider instead of raw <input type="range">`).not.toMatch(/type=["']range["']/);
        expect(noComments, `${file} must use ThemedSwitch instead of raw .sm-switch buttons`).not.toMatch(/className="[^"]*sm-switch/);
      }
    }
  });
});
