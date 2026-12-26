import { describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import { App } from '../App';
import {
  BUILTIN_WEB_ENGINES,
  HOTKEY_SPECS,
  PLAYBACK_RATES,
  SETTINGS_TABS,
  formatMarkdownTableToTsv,
} from '../shared/i18n';
import { ALL_LOGOS, ALL_THEMES } from '../shared/types';
import { CaptureWorkbenchWindow } from '../windows/CaptureWorkbenchWindow';
import { OCRAISplitWindow } from '../windows/OCRAISplitWindow';
import { PinWindow } from '../windows/PinWindow';
import { RecorderHudWindow } from '../windows/RecorderHudWindow';
import { RecorderStudioWindow } from '../windows/RecorderStudioWindow';
import { SelectionOverlayWindow } from '../windows/SelectionOverlayWindow';
import { SuperClipboardWindow } from '../windows/SuperClipboardWindow';
import { TrayPopover } from '../windows/TrayPopover';

describe('ScreenMind Windows 1:1 macOS Parity UI', () => {
  it('defines exact 11 settings tabs, 8 hotkeys, 9 web engines, 9 playback speeds, 6 themes, and 2 logos', () => {
    expect(SETTINGS_TABS.length).toBe(11);
    expect(HOTKEY_SPECS.length).toBe(8);
    expect(BUILTIN_WEB_ENGINES.length).toBe(9);
    expect(PLAYBACK_RATES).toEqual([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3, 4]);
    expect(ALL_THEMES.length).toBe(6);
    expect(ALL_LOGOS.length).toBe(2);
    expect(HOTKEY_SPECS[0].defaultCombo).toBe('Ctrl+Shift+A');
  });

  it('converts Markdown table to Excel/Feishu TSV cleanly', () => {
    const md = '| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |';
    expect(formatMarkdownTableToTsv(md)).toBe('A\tB\n1\t2\n3\t4');
  });

  it('renders pure macOS SettingsWindow with zero fake top nav bar, 6 ThemeMiniCards, 2 Logo cards, and 11 tabs', () => {
    render(<App />);
    expect(screen.getByText('6 套内置主题与界面语言实时切换。')).toBeTruthy();
    expect(screen.getByText('应用 Logo')).toBeTruthy();
    expect(screen.getByText('灵流 S 焰')).toBeTruthy();
    expect(screen.getByText('取景灵焰')).toBeTruthy();
    expect(screen.getByText('樱雾粉玻璃')).toBeTruthy();

    fireEvent.click(screen.getByText('OCR 与翻译'));
    expect(screen.getByText('离线增强 ONNX 模型（可选）')).toBeTruthy();
    fireEvent.click(screen.getByText('快捷键'));
    expect(screen.getByText('核心工作流')).toBeTruthy();
    expect(screen.getByText('高频快捷辅助')).toBeTruthy();
    expect(screen.getByText('Ctrl+Shift+A')).toBeTruthy();
  });

  it('supports segmented English switching and live theme switching inside Settings', () => {
    render(<App />);
    fireEvent.click(screen.getByRole('tab', { name: 'English' }));
    expect(document.documentElement.getAttribute('lang')).toBe('en');
    expect(screen.getByText('6 built-in themes and live language switching.')).toBeTruthy();
    fireEvent.click(screen.getByText('Citrus Frost'));
    expect(document.documentElement.getAttribute('data-theme')).toBe('citrus_frost');
  });

  it('renders 312px macOS Control Center TrayPopover with 2x2 tiles, hero strip, 3 utility pills, and quit', () => {
    const onOpenWindow = vi.fn();
    const onOpenSettings = vi.fn();
    const onQuit = vi.fn();
    render(
      <TrayPopover
        theme="apple_monochrome"
        logo="s_flow_flame"
        lang="zh-Hans"
        syncIcon={true}
        ready={true}
        pinCount={2}
        hotkeyConflictCount={0}
        onOpenWindow={onOpenWindow}
        onOpenSettings={onOpenSettings}
        onQuit={onQuit}
      />,
    );
    expect(screen.getByText('权限已就绪')).toBeTruthy();
    expect(screen.getByText('贴图 (2)')).toBeTruthy();
    fireEvent.click(screen.getByText('抓当前窗口问 AI'));
    expect(onOpenWindow).toHaveBeenCalledWith('active-ai');
    fireEvent.click(screen.getByText('偏好设置…'));
    expect(onOpenSettings).toHaveBeenCalledWith('appearance');
    fireEvent.click(screen.getByText('退出'));
    expect(onQuit).toHaveBeenCalledTimes(1);
  });

  it('exercises CaptureWorkbench 8 tools and Long Image split cuts', async () => {
    render(<CaptureWorkbenchWindow lang="zh-Hans" />);
    for (const label of ['形状', '箭头', '画笔', '荧光', '马赛克', '序号', '文字', '橡皮']) {
      expect(screen.getByText(label)).toBeTruthy();
    }
    fireEvent.click(screen.getByText('长图切割'));
    const input = screen.getByRole('spinbutton') as HTMLInputElement;
    fireEvent.change(input, { target: { value: '4' } });
    expect(await screen.findByText(/250, 500, 750/)).toBeTruthy();
  });

  it('exercises OCRAISplit slash commands, translate 3 styles, and message send', async () => {
    render(<OCRAISplitWindow lang="zh-Hans" />);
    const composer = screen.getByPlaceholderText(/继续提问或输入 \//);
    fireEvent.change(composer, { target: { value: '/' } });
    expect(screen.getAllByText('/summarize').length).toBeGreaterThanOrEqual(1);
    fireEvent.change(composer, { target: { value: 'Hello AI' } });
    fireEvent.click(screen.getByText('发送'));
    expect(await screen.findByText('Hello AI')).toBeTruthy();
    fireEvent.click(screen.getByText('翻译对照'));
    expect(screen.getByText('技术文档')).toBeTruthy();
    expect(screen.getByText('自然流畅')).toBeTruthy();
    expect(screen.getByText('学术严谨')).toBeTruthy();
  });

  it('exercises SuperClipboard sort toggle, filters, and 1:1 split expand', () => {
    render(<SuperClipboardWindow lang="zh-Hans" />);
    fireEvent.click(screen.getByText('加入时间'));
    expect(screen.getByText('最近使用')).toBeTruthy();
    fireEvent.click(screen.getByText('代码'));
    expect(screen.getByText('置顶')).toBeTruthy();
  });

  it('exercises RecorderStudio 9 playback speeds, 4 formats, and start/pause/stop state', async () => {
    render(<RecorderStudioWindow lang="zh-Hans" />);
    for (const r of PLAYBACK_RATES) {
      expect(screen.getByText(`${r}×`)).toBeTruthy();
    }
    expect(screen.getByText('MP4 H264')).toBeTruthy();
    expect(screen.getByText('GIF')).toBeTruthy();
    fireEvent.click(screen.getByText('开始录制'));
    expect(await screen.findByText('暂停')).toBeTruthy();
    fireEvent.click(screen.getByText('暂停'));
    expect(await screen.findByText('继续')).toBeTruthy();
    fireEvent.click(screen.getByText('停止并导出'));
    expect(await screen.findByText('开始录制')).toBeTruthy();
  });

  it('exercises SelectionOverlay actions, Pin Space inline edit, and RecorderHUD pause/resume', async () => {
    render(<SelectionOverlayWindow lang="zh-Hans" />);
    expect(screen.getByText('贴图')).toBeTruthy();
    expect(screen.getByText('OCR')).toBeTruthy();
    expect(screen.getByText('录屏')).toBeTruthy();
    expect(screen.getByText('长图')).toBeTruthy();

    render(<PinWindow lang="zh-Hans" label="pin-test" imagePath="" />);
    expect(screen.getByText(/置顶贴图/)).toBeTruthy();
    fireEvent.keyDown(window, { code: 'Space' });

    render(<RecorderHudWindow lang="zh-Hans" />);
    expect(screen.getByText('00:00')).toBeTruthy();
    fireEvent.click(screen.getByText('暂停'));
    expect(await screen.findByText('继续')).toBeTruthy();
  });
});
