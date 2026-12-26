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

describe('ScreenMind Windows 1:1 macOS Parity UI', () => {
  it('defines exact 11 settings tabs, 8 hotkeys, 9 web engines, and 9 playback speeds', () => {
    expect(SETTINGS_TABS.length).toBe(11);
    expect(HOTKEY_SPECS.length).toBe(8);
    expect(BUILTIN_WEB_ENGINES.length).toBe(9);
    expect(PLAYBACK_RATES).toEqual([0.5, 0.75, 1, 1.25, 1.5, 1.75, 2, 3, 4]);
    expect(HOTKEY_SPECS[0].defaultCombo).toBe('Ctrl+Shift+A');
  });

  it('converts Markdown table to Excel/Feishu TSV cleanly', () => {
    const md = '| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |';
    expect(formatMarkdownTableToTsv(md)).toBe('A\tB\n1\t2\n3\t4');
  });

  it('switches cleanly across Tray, Settings, OCR/AI, Clipboard, and Recorder views', () => {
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
});
