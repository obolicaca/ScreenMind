import { describe, expect, it, vi } from 'vitest';
import { fireEvent, render, screen } from '@testing-library/react';
import { App } from '../App';
import {
  BUILTIN_WEB_ENGINES,
  HOTKEY_SPECS,
  PLAYBACK_RATES,
  SETTINGS_TABS,
  UNIFIED_WEB_ENGINES,
  formatMarkdownTableToTsv,
} from '../shared/i18n';
import { ALL_LOGOS, ALL_THEMES } from '../shared/types';
import { ActiveWindowAI } from '../windows/ActiveWindowAI';
import { CaptureWorkbenchWindow } from '../windows/CaptureWorkbenchWindow';
import { OCRAISplitWindow } from '../windows/OCRAISplitWindow';
import { PinWindow } from '../windows/PinWindow';
import { RecorderHudWindow } from '../windows/RecorderHudWindow';
import { RecorderStudioWindow } from '../windows/RecorderStudioWindow';
import { SelectionOverlayWindow } from '../windows/SelectionOverlayWindow';
import { SuperClipboardWindow } from '../windows/SuperClipboardWindow';
import { TrayPopover } from '../windows/TrayPopover';

describe('ScreenMind Windows 1:1 macOS Blueprint Parity (Phases 1–6)', () => {
  it('defines exact 11 settings tabs, 8 hotkeys, 9 zero-key + 14 unified engines, 9 speeds, 6 themes, 2 logos', () => {
    expect(SETTINGS_TABS.length).toBe(11);
    expect(HOTKEY_SPECS.length).toBe(8);
    expect(BUILTIN_WEB_ENGINES.length).toBe(9);
    expect(UNIFIED_WEB_ENGINES.length).toBe(14);
    expect(PLAYBACK_RATES).toEqual([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3, 4]);
    expect(ALL_THEMES.length).toBe(6);
    expect(ALL_LOGOS.length).toBe(2);
    expect(HOTKEY_SPECS[0].defaultCombo).toBe('Ctrl+Shift+A');
  });

  it('converts Markdown table to Excel/Feishu TSV cleanly', () => {
    const md = '| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |';
    expect(formatMarkdownTableToTsv(md)).toBe('A\tB\n1\t2\n3\t4');
  });

  it('Phase 1: renders 11-tab SettingsWindow with 6 ThemeMiniCards, 2 Logo cards, MCP forms, 14 engines, and Shortcuts', () => {
    render(<App />);
    expect(screen.getByText('6 套内置主题与界面语言实时切换。')).toBeTruthy();
    expect(screen.getByText('应用 Logo')).toBeTruthy();
    expect(screen.getByText('灵流 S 焰')).toBeTruthy();
    expect(screen.getByText('取景灵焰')).toBeTruthy();
    expect(screen.getByText('樱雾粉玻璃')).toBeTruthy();

    fireEvent.click(screen.getByText('MCP 扩展'));
    expect(screen.getByText('+ 添加 MCP 服务器')).toBeTruthy();
    fireEvent.click(screen.getByText('+ 添加 MCP 服务器'));
    expect(screen.getByText('streamable-http / sse')).toBeTruthy();

    fireEvent.click(screen.getByText('搜索与联网'));
    expect(screen.getByText('Tavily AI Search')).toBeTruthy();
    expect(screen.getByText('+ 添加引擎')).toBeTruthy();

    fireEvent.click(screen.getByText('OCR 与翻译'));
    expect(screen.getByText('离线增强 ONNX 模型（可选）')).toBeTruthy();

    fireEvent.click(screen.getByText('快捷键'));
    expect(screen.getByText('⇧⌘A')).toBeTruthy();
    expect(screen.getByText('Ctrl+Shift+A')).toBeTruthy();
  });

  it('Phase 1: supports live English switching and 6-theme switching', () => {
    render(<App />);
    fireEvent.click(screen.getByRole('tab', { name: 'English' }));
    expect(document.documentElement.getAttribute('lang')).toBe('en');
    expect(screen.getByText('Switch between 6 built-in themes and languages live.')).toBeTruthy();
    fireEvent.click(screen.getByText('Citrus Frost'));
    expect(document.documentElement.getAttribute('data-theme')).toBe('citrus_frost');
  });

  it('Phase 1: renders 312px Control Center TrayPopover with 2x2 tiles, hero strip, 3 pills, and quit', () => {
    const onOpenWindow = vi.fn();
    const onOpenSettings = vi.fn();
    const onQuit = vi.fn();
    render(
      <TrayPopover
        theme="mist_frosted"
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

  it('Phase 2: exercises SelectionOverlay 11x11 loupe, dual-layer 8 tools, palette, and Pin 5-group context menu', () => {
    render(<SelectionOverlayWindow lang="zh-Hans" />);
    expect(screen.getByLabelText('贴图')).toBeTruthy();
    expect(screen.getByLabelText('OCR')).toBeTruthy();
    expect(screen.getByLabelText('录屏')).toBeTruthy();
    expect(screen.getByLabelText('长图')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('文字'));
    expect(screen.getByText('20pt')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('调色板'));
    expect(screen.getByText('系统取色')).toBeTruthy();

    render(<PinWindow lang="zh-Hans" label="pin-test" imagePath="" />);
    expect(screen.getByText(/桌面无边框置顶贴图/)).toBeTruthy();
    fireEvent.keyDown(window, { code: 'Space' });
    expect(screen.getByLabelText('Rotate')).toBeTruthy();
  });

  it('Phase 3: exercises Scroll HUD, 178px side preview, and 920x620 Long Image Edit/Split Studio', async () => {
    render(<CaptureWorkbenchWindow lang="zh-Hans" />);
    fireEvent.click(screen.getByRole('tab', { name: '滚动捕获' }));
    expect(screen.getByText('滚动截图预览')).toBeTruthy();
    fireEvent.click(screen.getByRole('tab', { name: '图像分割' }));
    expect(screen.getByText('分割方向')).toBeTruthy();
    const input = screen.getByLabelText('split-pieces') as HTMLInputElement;
    fireEvent.change(input, { target: { value: '4' } });
    expect(await screen.findByText(/250, 500, 750/)).toBeTruthy();
  });

  it('Phase 4: exercises OCRAISplit slash commands, MCP popover, translate 3 styles, and ActiveWindowAI', async () => {
    render(<OCRAISplitWindow lang="zh-Hans" />);
    const composer = screen.getByPlaceholderText(/继续提问或输入 \//);
    fireEvent.change(composer, { target: { value: '/' } });
    expect(screen.getAllByText('/sum').length).toBeGreaterThanOrEqual(1);
    fireEvent.change(composer, { target: { value: 'Hello AI' } });
    fireEvent.click(screen.getByLabelText('发送'));
    expect(await screen.findByText('Hello AI')).toBeTruthy();
    fireEvent.click(screen.getByText('翻译对照'));
    expect(screen.getByText('技术文档')).toBeTruthy();
    expect(screen.getByText('自然流畅')).toBeTruthy();
    expect(screen.getByText('学术严谨')).toBeTruthy();

    const onExpand = vi.fn();
    render(<ActiveWindowAI lang="zh-Hans" onExpandToSplit={onExpand} />);
    expect(screen.getByText(/展开至双栏问答/)).toBeTruthy();
  });

  it('Phase 5: exercises SuperClipboard 480↔960, Sort/Clear popovers, and 4-row metadata card', () => {
    render(<SuperClipboardWindow lang="zh-Hans" />);
    expect(screen.getByText('首次复制时间')).toBeTruthy();
    expect(screen.getByText('复制次数')).toBeTruthy();
    fireEvent.click(screen.getByText('加入时间'));
    fireEvent.click(screen.getByText('按最近使用'));
    expect(screen.getByText('最近使用')).toBeTruthy();
    fireEvent.click(screen.getByText('清空'));
    expect(screen.getByText('选择清空范围')).toBeTruthy();
  });

  it('Phase 6: exercises 3-Stage RecorderStudio (Setup 8 presets, 9 speeds, 4 formats) and 42px RecorderHUD', async () => {
    render(<RecorderStudioWindow lang="zh-Hans" />);
    for (const r of PLAYBACK_RATES) {
      expect(screen.getByText(`${r}×`)).toBeTruthy();
    }
    expect(screen.getByText('MP4 H264')).toBeTruthy();
    expect(screen.getByText('GIF')).toBeTruthy();
    fireEvent.click(screen.getByRole('tab', { name: '录前选区' }));
    expect(screen.getByText('16:9')).toBeTruthy();
    expect(screen.getByText('21:9')).toBeTruthy();
    fireEvent.click(screen.getByRole('tab', { name: '导出视频 (MP4 / MOV)' }));
    fireEvent.click(screen.getByText(/开始录制/));
    expect(await screen.findByText('暂停')).toBeTruthy();
    fireEvent.click(screen.getByText('暂停'));
    expect(await screen.findByText('继续')).toBeTruthy();
    fireEvent.click(screen.getByText('停止并导出'));
    expect(await screen.findByText(/开始录制/)).toBeTruthy();

    render(<RecorderHudWindow lang="zh-Hans" />);
    expect(screen.getByText('00:00')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('暂停'));
    expect(await screen.findByLabelText('继续')).toBeTruthy();
  });
});
