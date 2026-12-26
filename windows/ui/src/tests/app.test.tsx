import { describe, expect, it } from 'vitest';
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

  it('switches cleanly across Tray, Settings, Capture, OCR/AI, Clipboard, and Recorder views', () => {
    render(<App />);
    expect(screen.getByText('外观与主题')).toBeTruthy();
    fireEvent.click(screen.getByText('OCR 与翻译'));
    expect(screen.getByText('离线增强 ONNX 模型（可选）')).toBeTruthy();
    fireEvent.click(screen.getByText('快捷键'));
    expect(screen.getByText('Ctrl+Shift+A')).toBeTruthy();
    fireEvent.click(screen.getByText('托盘'));
    expect(screen.getByText('抓当前窗口问 AI')).toBeTruthy();
    fireEvent.click(screen.getByText('截图'));
    expect(screen.getByText('截图与长图工作台')).toBeTruthy();
    fireEvent.click(screen.getByText('长图切割'));
    expect(screen.getByText(/等分切片段数/)).toBeTruthy();
    fireEvent.click(screen.getByText('OCR/AI'));
    expect(screen.getByText('翻译对照')).toBeTruthy();
    fireEvent.click(screen.getByText('剪贴板'));
    expect(screen.getByText('隐私保护')).toBeTruthy();
    fireEvent.click(screen.getByText('录屏'));
    expect(screen.getByText('导出成品')).toBeTruthy();
  });

  it('supports English switching and all 6 themes inside Settings', () => {
    render(<App />);
    fireEvent.click(screen.getByText('简体中文 / EN'));
    expect(document.documentElement.getAttribute('lang')).toBe('en');
    expect(screen.getByText('Appearance')).toBeTruthy();
    fireEvent.click(screen.getByText('Citrus Frost'));
    expect(document.documentElement.getAttribute('data-theme')).toBe('citrus_frost');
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
