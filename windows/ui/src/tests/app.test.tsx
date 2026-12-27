/// <reference types="vite/client" />
import { beforeEach, describe, expect, it, vi } from 'vitest';
import { act, fireEvent, render, screen, waitFor } from '@testing-library/react';
import { App } from '../App';
import * as AnnotationEngine from '../shared/AnnotationEngine';
import { SF_METRICS } from '../shared/Icons';
import {
  BUILTIN_WEB_ENGINES,
  HOTKEY_SPECS,
  PLAYBACK_RATES,
  SETTINGS_TABS,
  SLASH_COMMANDS,
  UNIFIED_WEB_ENGINES,
  formatMarkdownTableToTsv,
} from '../shared/i18n';
import { ALL_LOGOS, ALL_THEMES } from '../shared/types';
import { ImagePreviewLightbox } from '../shared/ImagePreviewLightbox';
import { emitExportToast, ResponsiveToolbar, ToastHUD } from '../shared/Primitives';
import * as tauriBridge from '../shared/tauriBridge';
import { ActiveWindowAI } from '../windows/ActiveWindowAI';
import { CaptureWorkbenchWindow } from '../windows/CaptureWorkbenchWindow';
import { OCRAISplitWindow } from '../windows/OCRAISplitWindow';
import { PinWindow } from '../windows/PinWindow';
import { RecorderHudWindow } from '../windows/RecorderHudWindow';
import { RecorderStudioWindow } from '../windows/RecorderStudioWindow';
import { ScrollHudOverlayWindow, ScrollPreviewOverlayWindow } from '../windows/ScrollOverlaySurfaces';
import {
  ANNOTATION_TEXT_FONTS_10,
  CURATED_PALETTE_18,
  SelectionOverlayWindow,
} from '../windows/SelectionOverlayWindow';
import { SettingsWindow, type SettingsState } from '../windows/SettingsWindow';
import { SuperClipboardWindow } from '../windows/SuperClipboardWindow';
import { TrayPopover } from '../windows/TrayPopover';

describe('ScreenMind Windows 1:1 macOS Blueprint Parity (Stages 1–6)', () => {
  beforeEach(() => {
    localStorage.clear();
  });
  it('matches design-spec.json exact counts, 14 search engines order, 9 speeds, 8 hotkeys, 4 slash cmds & 18 colors', () => {
    expect(SETTINGS_TABS.length).toBe(11);
    expect(HOTKEY_SPECS.length).toBe(8);
    expect(BUILTIN_WEB_ENGINES.length).toBe(9);
    expect(UNIFIED_WEB_ENGINES.map((e) => e.nameZh)).toEqual([
      'Bing', 'Google', '百度', 'DuckDuckGo', 'Brave', '360 搜索', '搜狗微信',
      '知乎', '今日头条', 'Tavily AI Search', 'Perplexity Sonar', 'Brave Search API',
      'SearXNG', 'MCP 搜索工具',
    ]);
    expect(PLAYBACK_RATES).toEqual([0.5, 0.75, 1, 1.25, 1.5, 2, 2.5, 3, 4]);
    expect(SLASH_COMMANDS.map((c) => c.cmd)).toEqual([
      '/summarize', '/explain-code', '/diagnose-error', '/extract-table',
    ]);
    expect(CURATED_PALETTE_18.length).toBe(18);
    expect(CURATED_PALETTE_18[0]).toBe('#E30000');
    expect(CURATED_PALETTE_18[17]).toBe('#FFFFFF');
    expect(ANNOTATION_TEXT_FONTS_10.length).toBe(10);
    expect(ALL_THEMES.length).toBe(6);
    expect(ALL_LOGOS.length).toBe(2);
    expect(HOTKEY_SPECS[7].defaultCombo).toBe('Ctrl+Shift+C');
  });

  it('converts Markdown table to Excel/Feishu TSV cleanly', () => {
    const md = '| A | B |\n| --- | --- |\n| 1 | 2 |\n| 3 | 4 |';
    expect(formatMarkdownTableToTsv(md)).toBe('A\tB\n1\t2\n3\t4');
  });

  it('Stage 2: renders 11-tab SettingsWindow with 6 ThemeMiniCards, 2 Logo cards, MCP forms, 14 engines, Voice & Shortcuts', () => {
    render(<App />);
    expect(screen.getByText('6 套内置主题与界面语言实时切换。')).toBeTruthy();
    expect(screen.getByText('应用 Logo')).toBeTruthy();
    expect(screen.getByText('灵流 S 焰')).toBeTruthy();
    expect(screen.getByText('取景灵焰')).toBeTruthy();
    expect(screen.getByText('樱雾粉玻璃')).toBeTruthy();

    fireEvent.click(screen.getByText('MCP 扩展'));
    expect(screen.getByText('添加 MCP 服务器')).toBeTruthy();
    expect(screen.getByTestId('mcp-empty-state')).toBeTruthy();
    fireEvent.click(screen.getByText('添加 MCP 服务器'));
    expect(screen.getByText('Streamable HTTP')).toBeTruthy();
    expect(screen.getByText('OAuth 2.1 PKCE 浏览器登录')).toBeTruthy();

    fireEvent.click(screen.getByText('搜索与联网'));
    expect(screen.getByText('Tavily AI Search')).toBeTruthy();
    expect(screen.getByText('添加引擎')).toBeTruthy();

    fireEvent.click(screen.getByText('OCR 与翻译'));
    expect(screen.getByText('AI 增强视觉模型（VLM）')).toBeTruthy();

    fireEvent.click(screen.getByText('快捷键'));
    expect(screen.getByText('核心工作流')).toBeTruthy();
    expect(screen.getByText('高频快捷辅助')).toBeTruthy();
    expect(screen.getByText('Ctrl+Shift+C')).toBeTruthy();

    fireEvent.click(screen.getByText('关于'));
    expect(screen.getByText('所见即所捕获，所捕获即所问答')).toBeTruthy();
  });

  it('Stage 2: supports live English switching and 6-theme switching', () => {
    render(<App />);
    fireEvent.click(screen.getByRole('tab', { name: 'English' }));
    expect(document.documentElement.getAttribute('lang')).toBe('en');
    expect(screen.getByText('6 built-in themes and live language switching.')).toBeTruthy();
    fireEvent.click(screen.getByText('Citrus Frost'));
    expect(document.documentElement.getAttribute('data-theme')).toBe('citrus_frost');
  });

  it('Stage 2: renders 312px Control Center TrayPopover with 2x2 tiles, hero strip, 3 pills, and footer', () => {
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

  it('Stage 3: renders exact 20-button Capture primary bar, 36px property bar (Text opacity + 18 palette), loupe & Pin', () => {
    render(<SelectionOverlayWindow lang="zh-Hans" />);
    const bar = screen.getByTestId('capture-primary-toolbar');
    expect(bar.querySelectorAll('button').length).toBe(20);
    fireEvent.click(screen.getByLabelText('文字'));
    expect(screen.getByLabelText('Opacity')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('调色板'));
    expect(screen.getByText('系统取色')).toBeTruthy();

    render(<PinWindow lang="zh-Hans" label="pin-test" imagePath="" />);
    expect(screen.getByText(/桌面置顶无边框贴图/)).toBeTruthy();
    fireEvent.keyDown(window, { code: 'Space' });
    const pinBar = screen.getByTestId('pin-primary-toolbar');
    expect(pinBar.querySelectorAll('button').length).toBe(20);
  });

  it('Stage 4: renders Image-6-style Scroll HUD (with Split/Edit buttons), shadowless 178px preview, and 2-tab Edit & Split Studio', async () => {
    const hud = render(<ScrollHudOverlayWindow lang="zh-Hans" />);
    const hudBar = screen.getByTestId('scroll-hud-bar');
    expect(hudBar.className).toContain('sm-floating-bar');
    expect(hudBar.querySelectorAll('button').length).toBe(9);
    expect(screen.getByLabelText('图像分割')).toBeTruthy();
    expect(screen.getByLabelText('图像编辑')).toBeTruthy();
    hud.unmount();

    const prev = render(<ScrollPreviewOverlayWindow lang="zh-Hans" />);
    expect(screen.getByText('滚动截图预览')).toBeTruthy();
    prev.unmount();

    render(<CaptureWorkbenchWindow lang="zh-Hans" />);
    expect(screen.getAllByText('图像编辑').length).toBeGreaterThanOrEqual(1);
    fireEvent.click(screen.getByText('图像分割'));
    expect(screen.getByText('分割方向')).toBeTruthy();
    const input = screen.getByLabelText('split-pieces') as HTMLInputElement;
    fireEvent.change(input, { target: { value: '4' } });
    expect(await screen.findByText(/250, 500, 750/)).toBeTruthy();
  });

  it('Stage 5: renders Split OCR 17 left + 13 right controls, single-row caption controls, outside-bubble 7-icon bar, outside MCP card & ActiveWindowAI', async () => {
    render(<OCRAISplitWindow lang="zh-Hans" />);
    expect(screen.getByTestId('window-caption-controls').querySelectorAll('button').length).toBe(3);
    expect(screen.getByTestId('split-left-toolbar').querySelectorAll('button').length).toBe(17);
    expect(screen.getByTestId('split-right-toolbar').querySelectorAll('button').length).toBe(13);

    const composer = screen.getByPlaceholderText(/继续提问或输入 \//);
    fireEvent.change(composer, { target: { value: '/' } });
    expect(screen.getAllByText('/summarize').length).toBeGreaterThanOrEqual(1);
    fireEvent.change(composer, { target: { value: 'create_issue for windows port' } });
    fireEvent.click(screen.getByLabelText('发送'));
    expect(await screen.findByTestId('assistant-outside-bar')).toBeTruthy();
    expect(await screen.findByTestId('outside-mcp-approval-card')).toBeTruthy();
    expect(screen.getByText('拒绝')).toBeTruthy();
    expect(screen.getByText('本会话允许该工具')).toBeTruthy();
    expect(screen.getByText('允许一次')).toBeTruthy();

    fireEvent.click(screen.getByText('翻译对照'));
    expect(screen.getByText('大模型精译')).toBeTruthy();

    const onExpand = vi.fn();
    render(<ActiveWindowAI lang="zh-Hans" onExpandToSplit={onExpand} />);
    expect(screen.getByText(/展开至双栏问答/)).toBeTruthy();
  });

  it('Stage 6: renders SuperClipboard 5 solid filters, unified caption controls, Sort/Clear popovers, 4-row metadata & 3-Stage RecorderStudio', async () => {
    render(<SuperClipboardWindow lang="zh-Hans" />);
    expect(screen.getByTestId('window-caption-controls').querySelectorAll('button').length).toBe(3);
    expect(screen.getByLabelText('置顶窗口')).toBeTruthy();
    expect(screen.getByLabelText('偏好设置')).toBeTruthy();
    expect(screen.getByLabelText('切换双栏预览')).toBeTruthy();
    expect(screen.getByText('首次复制时间')).toBeTruthy();
    expect(screen.getByText('复制次数')).toBeTruthy();
    fireEvent.click(screen.getByText('加入时间'));
    fireEvent.click(screen.getByText('按最近使用'));
    expect(screen.getByText('最近使用')).toBeTruthy();
    fireEvent.click(screen.getByText('一键清空'));
    expect(screen.getByText('清空剪贴板历史')).toBeTruthy();

    render(<RecorderStudioWindow lang="zh-Hans" />);
    expect(screen.getByText('MP4 (H.264)')).toBeTruthy();
    expect(screen.getByText('转为 GIF 动图')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('All 9 Speeds'));
    for (const r of PLAYBACK_RATES) {
      expect(screen.getAllByText(`${r}x`).length).toBeGreaterThanOrEqual(1);
    }
    const recSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);
    fireEvent.click(screen.getByText('新建录制'));
    expect(recSpy).toHaveBeenCalledWith('open_selection_overlay', { mode: 'record' });
    recSpy.mockRestore();

    render(<RecorderHudWindow lang="zh-Hans" />);
    expect(screen.getByText('00:00')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('暂停'));
    expect(await screen.findByLabelText('继续')).toBeTruthy();
  });

  it('Stage 7: renders Blueprint-1 deltas (8 aspect presets, Cinema overlay, eraser.fill HUD, Grid/Exact Split, QuickPrompts, Lightbox, Search inline config)', async () => {
    const { unmount: u0 } = render(<SelectionOverlayWindow lang="zh-Hans" initialMode="record" />);
    expect(screen.getByTestId('recorder-stage1-overlay')).toBeTruthy();
    expect(screen.getByTestId('recorder-stage1-setup-bar')).toBeTruthy();
    for (const preset of ['全屏', '自由框选', '16:9', '9:16', '4:3', '3:4', '1:1', '21:9']) {
      expect(screen.getByText(preset)).toBeTruthy();
    }
    expect(screen.getByText('60 fps')).toBeTruthy();
    fireEvent.click(screen.getByText('开始录制'));
    expect(await screen.findByTestId('recorder-countdown')).toBeTruthy();
    expect(screen.getByText('Esc 取消')).toBeTruthy();
    u0();

    // RecorderHudWindow eraser.fill + RecorderStudioWindow Cinema Overlay
    const { unmount: uHud } = render(<RecorderHudWindow lang="zh-Hans" />);
    expect(screen.getByLabelText('清除实时圈注')).toBeTruthy();
    uHud();

    const { unmount: uRec } = render(<RecorderStudioWindow lang="zh-Hans" theme="apple_monochrome" logo="capture_flame" />);
    expect(screen.getByTestId('window-brand-logo').getAttribute('data-theme-logo')).toBe('apple_monochrome');
    fireEvent.click(screen.getByLabelText('影院全屏预览'));
    expect(screen.getByTestId('recording-cinema-overlay')).toBeTruthy();
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(screen.queryByTestId('recording-cinema-overlay')).toBeNull();
    uRec();

    // LongImageStudio Grid + Exact px/% Split + Text-only Footer
    const { unmount: uSplit } = render(<CaptureWorkbenchWindow lang="zh-Hans" theme="sakura_mist" logo="capture_flame" />);
    expect(screen.getByTestId('window-brand-logo').getAttribute('data-theme-logo')).toBe('sakura_mist');
    fireEvent.click(screen.getByText('图像分割'));
    fireEvent.click(screen.getByText('精确分割'));
    expect(screen.getByText('像素 (px)')).toBeTruthy();
    expect(screen.getByText('百分比 (%)')).toBeTruthy();
    fireEvent.click(screen.getByText('网格'));
    expect(screen.getByTestId('split-grid-preview')).toBeTruthy();
    expect(screen.getByLabelText('grid-rows')).toBeTruthy();
    expect(screen.getByLabelText('grid-cols')).toBeTruthy();
    uSplit();

    // ImagePreviewLightbox zoom + close
    const onCloseLb = vi.fn();
    const { unmount: uLb } = render(
      <ImagePreviewLightbox
        open
        src="data:image/png;base64,iVBORw0KGgo="
        title="Test Lightbox"
        lang="zh-Hans"
        theme="mist_frosted"
        logo="s_flow_flame"
        onClose={onCloseLb}
      />,
    );
    expect(screen.getByTestId('image-preview-lightbox')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('放大'));
    expect(screen.getByText('125%')).toBeTruthy();
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(onCloseLb).toHaveBeenCalledTimes(1);
    uLb();

    // OCRAISplitWindow QuickPromptsManager + Live Markdown + CompactUsageHUD + All Blueprint-1 Popovers + Zero native controls
    const { unmount: uSplitAi } = render(<OCRAISplitWindow lang="zh-Hans" theme="sakura_mist" logo="capture_flame" />);
    expect(screen.getByTestId('window-brand-logo').getAttribute('data-theme-logo')).toBe('sakura_mist');
    expect(document.querySelectorAll('select, datalist, input[list], input[type="checkbox"], [title]').length).toBe(0);
    fireEvent.click(screen.getByLabelText('排版视图'));
    expect(screen.getByTestId('ocr-markdown-rendered')).toBeTruthy();

    // Model Selector Popover (Provider ThemedSelect + grouped provider headers)
    fireEvent.click(screen.getByText('claude-sonnet-4'));
    expect(screen.getByText('ANTHROPIC')).toBeTruthy();
    expect(screen.getByText('OPENAI')).toBeTruthy();
    const providerCombo = screen.getByRole('combobox', { name: '筛选服务商' });
    fireEvent.click(providerCombo);
    fireEvent.click(screen.getByRole('option', { name: 'Anthropic Claude' }));
    expect(screen.getByText('ANTHROPIC')).toBeTruthy();
    expect(document.querySelectorAll('select').length).toBe(0);

    // Web Search Popover
    fireEvent.click(screen.getByLabelText('联网搜索'));
    expect(screen.getByText('启用 AI 联网融合检索')).toBeTruthy();

    // MCP Mount Popover (checkboxes, protocol pill vs auth CTA)
    fireEvent.click(screen.getByLabelText('MCP Tools'));
    expect(screen.getByText('挂载 MCP 工具服务器')).toBeTruthy();
    expect(screen.getByText('身份验证')).toBeTruthy();

    // Session Persona 5 cases + reset + subtitles
    fireEvent.click(screen.getByLabelText('会话角色'));
    expect(screen.getByText('恢复默认')).toBeTruthy();
    expect(screen.getByText('默认助手')).toBeTruthy();
    expect(screen.getByText('精炼总结')).toBeTruthy();
    expect(screen.getByText('翻译润色')).toBeTruthy();

    // QuickPromptsManager Popover
    fireEvent.click(screen.getByLabelText('管理快捷指令'));
    expect(screen.getByText('新增快捷指令')).toBeTruthy();
    expect(screen.getByText('添加指令')).toBeTruthy();

    // History Popover with search input
    fireEvent.click(screen.getByLabelText('历史对话'));
    expect(screen.getByPlaceholderText('搜索历史标题或模型…')).toBeTruthy();

    // Selection Search Popover (exact blueprint header)
    fireEvent.click(screen.getByLabelText('划词检索'));
    expect(screen.getByText(/搜索：「/)).toBeTruthy();
    uSplitAi();

    // SettingsWindow zero native <select>/<datalist>/input[list]/checkbox/[title] + Default Model ThemedCombobox + Search overflow popover
    const { unmount: uSet } = render(<App />);
    fireEvent.click(screen.getByText('大模型'));
    expect(document.querySelectorAll('select, datalist, input[list], input[type="checkbox"], [title]').length).toBe(0);
    const modelCombo = screen.getByRole('combobox', { name: '默认模型' });
    fireEvent.focus(modelCombo);
    expect(screen.getByTestId('themed-combobox-menu')).toBeTruthy();
    fireEvent.click(screen.getByRole('option', { name: 'gpt-4.1-mini' }));
    expect((modelCombo as HTMLInputElement).value).toBe('gpt-4.1-mini');

    fireEvent.click(screen.getByText('搜索与联网'));
    expect(document.querySelectorAll('select, datalist, input[list], input[type="checkbox"], [title]').length).toBe(0);
    const moreBtns = screen.getAllByLabelText(/更多操作/);
    fireEvent.click(moreBtns[0]);
    expect(screen.getByText('设为首选')).toBeTruthy();
    expect(screen.getByText('测试搜索')).toBeTruthy();
    uSet();

    // SelectionOverlayWindow zero native <select>/[title] in Text tool
    const { unmount: uCap } = render(<SelectionOverlayWindow lang="zh-Hans" />);
    fireEvent.click(screen.getByLabelText('文字'));
    expect(document.querySelectorAll('select, datalist, input[list], input[type="checkbox"], [title]').length).toBe(0);
    uCap();

    // SuperClipboard 已置顶 pill + WindowBrandBadge + zero native checkbox in multi-select mode
    const { unmount: uClip } = render(<SuperClipboardWindow lang="zh-Hans" theme="sakura_mist" logo="capture_flame" />);
    expect(screen.getByTestId('window-brand-logo').getAttribute('data-theme-logo')).toBe('sakura_mist');
    expect(screen.getByText('已置顶')).toBeTruthy();
    fireEvent.click(screen.getByText('多选清空'));
    expect(document.querySelectorAll('select, datalist, input[list], input[type="checkbox"], [title]').length).toBe(0);
    uClip();

    // ActiveWindowAI BrandBadge
    const { unmount: uAct } = render(<ActiveWindowAI lang="zh-Hans" theme="sakura_mist" logo="capture_flame" onExpandToSplit={() => {}} />);
    expect(screen.getByTestId('window-brand-logo').getAttribute('data-theme-logo')).toBe('sakura_mist');
    expect(document.querySelectorAll('select, datalist, input[list], input[type="checkbox"], [title]').length).toBe(0);
    uAct();
  });

  it('Stage 8 (F1–F6 Functional Parity): RecorderStudio multi-segment split/exclude/last-segment-guard/undo & dynamic format CTAs', () => {
    const { unmount } = render(<RecorderStudioWindow lang="zh-Hans" theme="mist_frosted" logo="s_flow_flame" />);

    // Split initial segment into 2 segments
    fireEvent.click(screen.getByRole('button', { name: /分割/ }));
    expect(screen.getByText('①')).toBeTruthy();
    expect(screen.getByText('②')).toBeTruthy();

    // Exclude one segment, then verify last remaining segment cannot be excluded
    const excludeBtn = screen.getByRole('button', { name: /剔除段/ });
    fireEvent.click(excludeBtn);
    expect(screen.getByText(/拼接：①/)).toBeTruthy();
    // Select ① and attempt to exclude -> protected (still shows ①)
    fireEvent.click(screen.getByText('①'));
    fireEvent.click(excludeBtn);
    expect(screen.getByText(/拼接：①/)).toBeTruthy();

    // Undo restores excluded state
    fireEvent.click(screen.getByLabelText('Undo'));
    expect(screen.getByText(/拼接：①\+②/)).toBeTruthy();

    // Switch formats -> Export & Copy CTA labels stay synced
    fireEvent.click(screen.getByText('MP4 (HEVC)'));
    expect(screen.getByText(/导出 MP4 \(HEVC\) 文件/)).toBeTruthy();
    expect(screen.getByText(/复制 MP4 \(HEVC\)/)).toBeTruthy();
    fireEvent.click(screen.getByText('MOV'));
    expect(screen.getByText(/导出 MOV 文件/)).toBeTruthy();
    expect(screen.getByText(/复制 MOV/)).toBeTruthy();

    expect(document.querySelectorAll('select, datalist, input[list], input[type="checkbox"], [title]').length).toBe(0);
    unmount();
  });

  it('Stage 9 (QA Audit Regressions): slash filter, honest Usage HUD, Tray pinsVisible, CaptureWorkbench Exact/FlipV & RecorderStudio backdrop auto-padding', () => {
    // 1. TrayPopover hidden pins state
    const { unmount: uTray } = render(
      <TrayPopover
        theme="mist_frosted"
        logo="s_flow_flame"
        lang="zh-Hans"
        syncIcon
        ready
        pinCount={2}
        pinsVisible={false}
        clickThroughCount={0}
        isRecording={false}
        isRecordingPaused={false}
        recordingElapsedSecs={0}
        activeWindowTitle="VS Code"
        hotkeyConflictCount={0}
        onOpenWindow={() => {}}
        onOpenSettings={() => {}}
        onTogglePauseRecording={() => {}}
        onStopRecording={() => {}}
        onExitClickThrough={() => {}}
        onQuit={() => {}}
      />,
    );
    expect(screen.getByText('已隐藏 (2)')).toBeTruthy();
    uTray();

    // 2. OCRAISplitWindow live /prefix slash filtering + Traditional Chinese target + real Usage HUD (no fake 2.4k)
    const { unmount: uSplit } = render(<OCRAISplitWindow lang="zh-Hans" theme="sakura_mist" logo="s_flow_flame" />);
    const composer = screen.getByPlaceholderText(/继续提问或输入 \//);
    fireEvent.change(composer, { target: { value: '/sum' } });
    const slashPop = screen.getByTestId('slash-command-popover');
    expect(slashPop.textContent).toContain('/summarize');
    expect(slashPop.textContent).not.toContain('/diagnose-error');
    fireEvent.keyDown(composer, { key: 'Enter' });
    expect((composer as HTMLTextAreaElement).value).toContain('核心要点');
    // Submit message & verify CompactUsageHUD shows real fields without fake hardcoded "2.4k"
    fireEvent.click(screen.getByLabelText('发送'));
    fireEvent.click(screen.getByLabelText('用量统计'));
    const hud = screen.getByTestId('compact-usage-hud');
    expect(hud.textContent).not.toContain('2.4k');
    expect(hud.textContent).toContain('320 命中');
    // Switch to Translate & verify 繁體中文 option exists
    fireEvent.click(screen.getByText('翻译对照'));
    fireEvent.click(screen.getByRole('combobox', { name: '目标语言' }));
    expect(screen.getByRole('option', { name: '繁體中文' })).toBeTruthy();
    uSplit();

    // 3. CaptureWorkbench FlipV button & Exact Split hides Split Count
    const { unmount: uWb } = render(<CaptureWorkbenchWindow lang="zh-Hans" />);
    expect(screen.getByLabelText('Flip Vertical')).toBeTruthy();
    fireEvent.click(screen.getByText('图像分割'));
    fireEvent.click(screen.getByText('精确分割'));
    expect(screen.queryByLabelText('split-pieces')).toBeNull();
    uWb();

    // 4. RecorderStudio backdrop swatch auto-enables 24px padding & Reset Timeline exists
    const { unmount: uRec } = render(<RecorderStudioWindow lang="zh-Hans" />);
    expect(screen.getByText('0px')).toBeTruthy();
    fireEvent.click(screen.getByLabelText('obsidian'));
    expect(screen.getByText('24px')).toBeTruthy();
    expect(screen.getByLabelText('重置时间轴')).toBeTruthy();
    uRec();
  });

  it('Stage 10 (Final Audit Regressions): actionable export ToastHUD, Settings no-clobber mount, SuperClipboard no-refetch on row click, Split Ctrl+F & Model keyboard nav', async () => {
    // 1. Actionable ToastHUD with "打开文件夹"
    const onReveal = vi.fn();
    const { unmount: uToast } = render(<ToastHUD />);
    act(() => {
      emitExportToast('已保存截图', 'C:\\Users\\demo\\Pictures\\ScreenMind\\shot.png', 'zh-Hans', onReveal);
    });
    const actionBtn = await screen.findByText('打开文件夹');
    fireEvent.click(actionBtn);
    expect(onReveal).toHaveBeenCalledWith('C:\\Users\\demo\\Pictures\\ScreenMind\\shot.png');
    uToast();

    // 2. SettingsWindow mount must NOT invoke onChange (prevents startup settings clobber)
    const onSettingsChange = vi.fn();
    const mockSettings: SettingsState = {
      theme: 'mist_frosted',
      logo: 's_flow_flame',
      lang: 'zh-Hans',
      syncIconWithTheme: true,
      launchAtLogin: true,
      rememberWindowGeometry: true,
      aiProvider: 'openAICompatible',
      aiBaseUrl: '',
      aiModel: 'gpt-4.1-mini',
      aiStreaming: true,
      activeWindowFrontmostOnly: true,
      ocrEngine: 'windows_media_ocr',
      onnxInstalled: false,
      autoCopyAfterOcr: true,
      mergeOcrLineBreaks: false,
      translateStyle: '技术文档 · 精准直白',
      translateTarget: '简体中文',
      confirmBeforeWriteMcp: true,
      chineseVerticalRouting: true,
      includeCitations: true,
      voiceEngine: 'windows_speech',
      voiceLocale: 'zh-CN',
      voiceSilenceSecs: 2.5,
      voiceAutoSend: false,
      completePinAndCopy: false,
      maskStyle: 'frosted_gaussian',
      pinSpaceInlineEdit: true,
      clipboardInitialLayout: 'split_preview',
      clipboardSingleClickPaste: true,
      clipboardBgImageOcr: true,
      clipboardSortOrder: 'added_time',
      clipboardRetentionDays: 30,
      clipboardMaxItems: 1000,
      ignoredApps: ['1Password.exe'],
      captureSystemAudio: true,
      recordingFps: 60,
      exportSaveMode: 'default_directory',
    };
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockImplementation(async (cmd: string) => {
      if (cmd === 'get_onnx_model_status') return { installed: true, sizeBytes: 1024 * 1024, modelId: 'rapidocr-v4' } as never;
      if (cmd === 'search_clipboard_items') {
        return [
          {
            id: 'c1',
            contentType: 'text',
            contentHash: 'h1',
            textContent: 'First item',
            sourceAppName: 'Notepad',
            metaSummary: '10 chars',
            isPinned: false,
            copyCount: 1,
            createdAt: 1700000000,
            lastUsedAt: 1700000000,
          },
          {
            id: 'c2',
            contentType: 'text',
            contentHash: 'h2',
            textContent: 'Second item',
            sourceAppName: 'Code',
            metaSummary: '11 chars',
            isPinned: false,
            copyCount: 1,
            createdAt: 1700000001,
            lastUsedAt: 1700000001,
          },
        ] as never;
      }
      return null as never;
    });

    const { unmount: uSet } = render(<SettingsWindow state={mockSettings} onChange={onSettingsChange} />);
    await act(async () => {
      await Promise.resolve();
    });
    expect(onSettingsChange).not.toHaveBeenCalled();
    uSet();

    // 3. SuperClipboard: Ctrl+F focuses search input & clicking a row must NOT refetch SQLite
    const { unmount: uClip } = render(<SuperClipboardWindow lang="zh-Hans" />);
    const secondRow = await screen.findByText('Second item');
    const searchCallsBeforeClick = invokeSpy.mock.calls.filter((c) => c[0] === 'search_clipboard_items').length;
    fireEvent.click(secondRow);
    await act(async () => {
      await Promise.resolve();
    });
    const searchCallsAfterClick = invokeSpy.mock.calls.filter((c) => c[0] === 'search_clipboard_items').length;
    expect(searchCallsAfterClick).toBe(searchCallsBeforeClick);
    const searchBox = screen.getByPlaceholderText(/搜索剪贴板历史/);
    fireEvent.keyDown(window, { key: 'f', ctrlKey: true });
    expect(document.activeElement).toBe(searchBox);
    uClip();

    // 4. OCRAISplitWindow: Ctrl+F focuses find input & Model selector ArrowDown+Enter picks next model
    const { unmount: uSplit } = render(<OCRAISplitWindow lang="zh-Hans" />);
    fireEvent.keyDown(window, { key: 'f', ctrlKey: true });
    const findInput = await screen.findByPlaceholderText('查找 OCR 文本…');
    expect(document.activeElement).toBe(findInput);
    fireEvent.click(screen.getByText('claude-sonnet-4'));
    const modelSearchInput = screen.getByPlaceholderText(/搜索模型/);
    fireEvent.keyDown(modelSearchInput, { key: 'ArrowDown' });
    fireEvent.keyDown(modelSearchInput, { key: 'Enter' });
    expect(screen.getByText('claude-3.7-sonnet')).toBeTruthy();
    uSplit();

    invokeSpy.mockRestore();
  });

  it('Stage 11 (OCR Re-Capture & Timeline Playhead Scrubbing): Re-Capture hides OCR split and timeline playhead follows pointer click/drag', () => {
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);

    // 1. OCRAISplitWindow Re-Capture button passes hideOcrSplit: true so capture overlay opens cleanly over desktop
    const { unmount: uSplit } = render(<OCRAISplitWindow lang="zh-Hans" />);
    fireEvent.click(screen.getByLabelText('重新截屏 OCR'));
    expect(invokeSpy).toHaveBeenCalledWith('open_selection_overlay', {
      mode: 'ocr',
      hideOcrSplit: true,
    });
    uSplit();

    // 2. RecorderStudioWindow timeline playhead jumps strictly to pointerDown clientX & tracks pointerMove
    const { unmount: uRec } = render(<RecorderStudioWindow lang="zh-Hans" />);
    const track = screen.getByTestId('recorder-timeline-track');
    vi.spyOn(track, 'getBoundingClientRect').mockReturnValue({
      left: 100,
      top: 0,
      right: 500,
      bottom: 40,
      width: 400,
      height: 40,
      x: 100,
      y: 0,
      toJSON: () => {},
    });
    const playhead = screen.getByTestId('recorder-playhead');
    expect(playhead.style.left).toBe('0%');
    // Click at 50% of track (x = 300)
    fireEvent.mouseDown(track, { clientX: 300, button: 0 });
    expect(parseFloat(playhead.style.left)).toBeCloseTo(50, 2);
    // Drag to 75% of track (x = 400)
    fireEvent.mouseMove(window, { clientX: 400 });
    expect(parseFloat(playhead.style.left)).toBeCloseTo(75, 2);
    fireEvent.mouseUp(window);
    uRec();

    invokeSpy.mockRestore();
  });

  it('Stage 12 (Shape Bar Zero Blank Icons & Live Mouse-Wheel Annotation Resizing): no missing SF icons, wheel resizes active annotation and locks previous once next is placed', () => {
    // 1. Static guard: every SF symbol literal in windows/ui/src must exist in SF_METRICS (zero blank boxes)
    const rawModules = import.meta.glob('../**/*.{ts,tsx}', { query: '?raw', import: 'default', eager: true }) as Record<string, string>;
    const missingSf: string[] = [];
    for (const [file, txt] of Object.entries(rawModules)) {
      if (file.includes('/tests/')) continue;
      for (const m of txt.matchAll(/(?:<SfIcon[^>]*name=|sfName:\s*|sfIcon:\s*)["']([^"']+)["']/g)) {
        if (!SF_METRICS[m[1]]) missingSf.push(`${file}:${m[1]}`);
      }
    }
    expect(missingSf).toEqual([]);

    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);
    const renderSpy = vi.spyOn(AnnotationEngine, 'renderAnnotationsOntoCanvas');
    // Mock canvas 2d context so SelectionOverlayWindow invokes renderAnnotationsOntoCanvas in jsdom
    const origGetCtx = HTMLCanvasElement.prototype.getContext;
    HTMLCanvasElement.prototype.getContext = vi.fn(() => ({
      clearRect: vi.fn(),
      save: vi.fn(),
      restore: vi.fn(),
      scale: vi.fn(),
      setTransform: vi.fn(),
      drawImage: vi.fn(),
      beginPath: vi.fn(),
      moveTo: vi.fn(),
      lineTo: vi.fn(),
      closePath: vi.fn(),
      stroke: vi.fn(),
      fill: vi.fn(),
      rect: vi.fn(),
      ellipse: vi.fn(),
      arc: vi.fn(),
      quadraticCurveTo: vi.fn(),
      setLineDash: vi.fn(),
      fillText: vi.fn(),
      measureText: vi.fn(() => ({ width: 40 })),
    })) as unknown as typeof HTMLCanvasElement.prototype.getContext;

    const { container, unmount } = render(<SelectionOverlayWindow lang="zh-Hans" />);

    // 2. Shape bar renders strictly Rectangle (square) and Ellipse (circle) — no blank Rounded Rectangle icon
    const rootOverlay = container.firstElementChild as HTMLElement;
    // First drag a selection box (100,100) -> (600,500) so annotations can be drawn inside it
    fireEvent.mouseDown(rootOverlay, { clientX: 100, clientY: 100 });
    fireEvent.mouseMove(rootOverlay, { clientX: 600, clientY: 500 });
    fireEvent.mouseUp(rootOverlay);
    if (!screen.queryByLabelText('Rectangle')) {
      fireEvent.click(screen.getByLabelText('形状'));
    }
    expect(screen.getByLabelText('Rectangle')).toBeTruthy();
    expect(screen.getByLabelText('Ellipse')).toBeTruthy();
    expect(screen.queryByLabelText('Rounded Rectangle')).toBeNull();

    // 3. Text annotation: wheel over text resizes 1st text live (during & right after commit), then placing 2nd text locks 1st
    fireEvent.click(screen.getByLabelText('文字'));
    fireEvent.mouseDown(rootOverlay, { clientX: 200, clientY: 180 });
    const text1Area = screen.getByPlaceholderText('输入文字…') as HTMLTextAreaElement;
    fireEvent.change(text1Area, { target: { value: 'First Line' } });
    expect(text1Area.style.fontSize).toBe('16px');
    fireEvent.wheel(text1Area, { deltaY: -120 });
    fireEvent.wheel(text1Area, { deltaY: -120 });
    expect(text1Area.style.fontSize).toBe('18px');
    fireEvent.keyDown(text1Area, { key: 'Enter' });
    const textNodesAfterCommit = container.querySelectorAll('[data-testid^="text-annotation-"]');
    expect(textNodesAfterCommit.length).toBe(1);
    const text1Span = textNodesAfterCommit[0].querySelector('span') as HTMLElement;
    expect(text1Span.style.fontSize).toBe('18px');
    fireEvent.wheel(rootOverlay, { deltaY: -120 });
    expect(text1Span.style.fontSize).toBe('19px');

    // Place 2nd text elsewhere -> 1st text stays locked at 19px, wheel only resizes 2nd text (19 -> 21)
    fireEvent.mouseDown(rootOverlay, { clientX: 200, clientY: 320 });
    const text2Area = screen.getByPlaceholderText('输入文字…') as HTMLTextAreaElement;
    fireEvent.change(text2Area, { target: { value: 'Second Line' } });
    expect(text2Area.style.fontSize).toBe('19px');
    fireEvent.wheel(text2Area, { deltaY: -120 });
    fireEvent.wheel(text2Area, { deltaY: -120 });
    expect(text2Area.style.fontSize).toBe('21px');
    expect(text1Span.style.fontSize).toBe('19px');

    // 4. Arrow annotation: wheel live-resizes 1st arrow's strokeWidth; once 2nd arrow is drawn, 1st stays locked & only 2nd resizes
    fireEvent.click(screen.getByLabelText('线条/箭头'));
    const dot = screen.getByTestId('capture-dot-indicator');
    expect(dot.getAttribute('data-sm-tip')).toContain('4px');
    // Draw 1st arrow
    fireEvent.mouseDown(rootOverlay, { clientX: 180, clientY: 160 });
    fireEvent.mouseMove(rootOverlay, { clientX: 340, clientY: 220 });
    fireEvent.mouseUp(rootOverlay);
    // Scroll UP twice (canvas + dot indicator) -> 1st arrow grows 4 -> 6
    fireEvent.wheel(rootOverlay, { deltaY: -120 });
    fireEvent.wheel(dot, { deltaY: -120 });
    expect(dot.getAttribute('data-sm-tip')).toContain('6px');
    let latestAnns = renderSpy.mock.calls[renderSpy.mock.calls.length - 1]?.[3] ?? [];
    let arrows = latestAnns.filter((a) => a.tool === 'lineArrow');
    expect(arrows.length).toBe(1);
    expect(arrows[0].strokeWidth).toBe(6);

    // Draw 2nd arrow -> inherits 6px, locks 1st arrow at 6px
    fireEvent.mouseDown(rootOverlay, { clientX: 200, clientY: 260 });
    fireEvent.mouseMove(rootOverlay, { clientX: 380, clientY: 310 });
    fireEvent.mouseUp(rootOverlay);
    // Scroll UP 3 times -> ONLY 2nd arrow grows 6 -> 9, 1st arrow remains locked at 6!
    fireEvent.wheel(rootOverlay, { deltaY: -120 });
    fireEvent.wheel(rootOverlay, { deltaY: -120 });
    fireEvent.wheel(rootOverlay, { deltaY: -120 });
    latestAnns = renderSpy.mock.calls[renderSpy.mock.calls.length - 1]?.[3] ?? [];
    arrows = latestAnns.filter((a) => a.tool === 'lineArrow');
    expect(arrows.length).toBe(2);
    expect(arrows[0].strokeWidth).toBe(6);
    expect(arrows[1].strokeWidth).toBe(9);

    unmount();
    HTMLCanvasElement.prototype.getContext = origGetCtx;
    renderSpy.mockRestore();
    invokeSpy.mockRestore();
  });

  it('Stage 13 (Zero-Shift Inline Text Commit & Pin Space-Edit / Double-Click Close Parity): text aligns 0px on commit, Pin double-click closes reliably, Pin Space toolbar matches capture toolbar 1:1', () => {
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);

    // 1. SelectionOverlayWindow zero-shift inline text commit geometry
    const { container, unmount: uCap } = render(<SelectionOverlayWindow lang="zh-Hans" />);
    const rootOverlay = container.firstElementChild as HTMLElement;
    fireEvent.mouseDown(rootOverlay, { clientX: 100, clientY: 100 });
    fireEvent.mouseMove(rootOverlay, { clientX: 600, clientY: 500 });
    fireEvent.mouseUp(rootOverlay);
    fireEvent.click(screen.getByLabelText('文字'));
    fireEvent.mouseDown(rootOverlay, { clientX: 250, clientY: 220 }); // local (150, 120)
    const ta = screen.getByPlaceholderText('输入文字…') as HTMLTextAreaElement;
    const wrapper = ta.parentElement as HTMLElement;
    // Editing wrapper offsets outward by exact padding(6,3)+border(1,1) = (-7, -4) while textarea has padding:0 -> exact (150, 120)!
    expect(wrapper.style.left).toBe('143px');
    expect(wrapper.style.top).toBe('116px');
    expect(ta.style.padding).toBe('0px');
    expect(ta.style.margin).toBe('0px');
    fireEvent.change(ta, { target: { value: '你好' } });
    fireEvent.keyDown(ta, { key: 'Enter' });
    // After commit, wrapper sits at exact (150, 120) with 0px padding and 0px border -> 0.0px shift!
    expect(wrapper.style.left).toBe('150px');
    expect(wrapper.style.top).toBe('120px');
    expect(wrapper.style.padding).toBe('0px');
    uCap();

    // 2. PinWindow double-click closes reliably (even via mouseDown detail=2 without startDragging eating it)
    const { unmount: uPin } = render(
      <PinWindow lang="zh-Hans" label="pin-test-1" imagePath="" allowSpaceInlineEdit={true} />,
    );
    const surface = screen.getByTestId('pin-image-surface');
    fireEvent.mouseDown(surface, { button: 0, detail: 2, screenX: 200, screenY: 200 });
    expect(invokeSpy).toHaveBeenCalledWith('close_pin_window', { label: 'pin-test-1' });

    // 3. PinWindow Space inline edit opens Screenshot-3 identical 20-button single-row bar (no pre-selected tool!)
    fireEvent.keyDown(window, { code: 'Space', key: ' ' });
    const pinBar = screen.getByTestId('pin-primary-toolbar');
    expect(pinBar.querySelectorAll('button').length).toBe(20);
    expect(screen.queryByTestId('pin-inline-property-bar')).toBeNull();
    // Clicking Shape opens the 1:1 secondary property bar (with dot indicator, Rectangle+Ellipse only, slender opacity)
    fireEvent.click(screen.getByLabelText('形状'));
    const propBar = screen.getByTestId('pin-inline-property-bar');
    expect(propBar).toBeTruthy();
    expect(screen.getByLabelText('Rectangle')).toBeTruthy();
    expect(screen.getByLabelText('Ellipse')).toBeTruthy();
    expect(screen.queryByText('100%')).toBeNull();
    uPin();

    invokeSpy.mockRestore();
  });

  it('Stage 14 (FR-02.3 Secondary-Editing Dashed Box & Circular Resize Handles): works for Arrow (2 endpoints), Shape (8 handles), Text (move), Undo & Delete across Capture and Pin', () => {
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);
    const { container, unmount } = render(<SelectionOverlayWindow lang="zh-Hans" />);
    const rootOverlay = container.firstElementChild as HTMLElement;
    fireEvent.mouseDown(rootOverlay, { clientX: 100, clientY: 100 });
    fireEvent.mouseMove(rootOverlay, { clientX: 700, clientY: 500 });
    fireEvent.mouseUp(rootOverlay);

    // 1. Arrow -> renders dashed selection box + 2 circular endpoint handles; drag box moves, drag lineEnd resizes!
    fireEvent.click(screen.getByLabelText('线条/箭头'));
    fireEvent.mouseDown(rootOverlay, { clientX: 160, clientY: 220 });
    fireEvent.mouseMove(rootOverlay, { clientX: 360, clientY: 160 });
    fireEvent.mouseUp(rootOverlay);
    const arrowBox = screen.getByTestId('annotation-selection-box');
    const hStart = screen.getByTestId('annotation-handle-lineStart');
    const hEnd = screen.getByTestId('annotation-handle-lineEnd');
    expect(arrowBox.style.border).toContain('dashed');
    const initEndLeft = parseFloat(hEnd.style.left);
    // Drag dashed border to move (+40, +20)
    fireEvent.mouseDown(arrowBox, { button: 0, clientX: 250, clientY: 190 });
    fireEvent.mouseMove(window, { clientX: 290, clientY: 210 });
    fireEvent.mouseUp(window);
    expect(parseFloat(screen.getByTestId('annotation-handle-lineEnd').style.left)).toBeCloseTo(initEndLeft + 40, 1);
    // Drag lineEnd handle to extend (+50, 0) while lineStart stays fixed
    const startLeftAfterMove = parseFloat(hStart.style.left);
    fireEvent.mouseDown(screen.getByTestId('annotation-handle-lineEnd'), { button: 0, clientX: 400, clientY: 180 });
    fireEvent.mouseMove(window, { clientX: 450, clientY: 180 });
    fireEvent.mouseUp(window);
    expect(parseFloat(screen.getByTestId('annotation-handle-lineStart').style.left)).toBeCloseTo(startLeftAfterMove, 1);
    expect(parseFloat(screen.getByTestId('annotation-handle-lineEnd').style.left)).toBeCloseTo(initEndLeft + 90, 1);

    // 2. Shape -> renders dashed selection box + all 8 circular handles; drag SE resizes; Delete removes it
    fireEvent.click(screen.getByLabelText('形状'));
    fireEvent.mouseDown(rootOverlay, { clientX: 150, clientY: 150 });
    fireEvent.mouseMove(rootOverlay, { clientX: 270, clientY: 230 });
    fireEvent.mouseUp(rootOverlay);
    for (const hid of ['nw', 'n', 'ne', 'e', 'se', 's', 'sw', 'w']) {
      expect(screen.getByTestId(`annotation-handle-${hid}`)).toBeTruthy();
    }
    const seHandle = screen.getByTestId('annotation-handle-se');
    const seBefore = parseFloat(seHandle.style.left);
    fireEvent.mouseDown(seHandle, { button: 0, clientX: 270, clientY: 230 });
    fireEvent.mouseMove(window, { clientX: 330, clientY: 280 });
    fireEvent.mouseUp(window);
    expect(parseFloat(screen.getByTestId('annotation-handle-se').style.left)).toBeCloseTo(seBefore + 60, 1);
    // Delete selected shape
    fireEvent.keyDown(window, { key: 'Delete' });
    expect(screen.queryByTestId('annotation-selection-box')).toBeNull();

    unmount();
    invokeSpy.mockRestore();
  });

  it('Stage 15: circular eraser ring cursor, fullscreen recording start with right-click cancel, and studio delete -> fullscreen record overlay', async () => {
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);

    // 1. Circular eraser ring cursor in SelectionOverlayWindow (no CSS `cell`, solid partial vs dashed whole)
    const cap = render(<SelectionOverlayWindow lang="zh-Hans" initialMode="capture" />);
    const rootOverlay = cap.container.firstElementChild as HTMLElement;
    fireEvent.mouseDown(rootOverlay, { clientX: 80, clientY: 80 });
    fireEvent.mouseMove(rootOverlay, { clientX: 520, clientY: 360 });
    fireEvent.mouseUp(rootOverlay);
    fireEvent.click(screen.getByLabelText('橡皮擦'));
    const selBox = screen.getByTestId('capture-selection-box');
    expect(selBox.style.cursor).toBe('none');
    vi.spyOn(selBox, 'getBoundingClientRect').mockReturnValue({
      left: 80, top: 80, width: 440, height: 280, right: 520, bottom: 360, x: 80, y: 80, toJSON: () => {},
    });
    fireEvent.mouseMove(selBox, { clientX: 220, clientY: 180 });
    const ring = screen.getByTestId('eraser-ring-cursor');
    expect(ring.style.borderRadius).toBe('50%');
    expect(ring.getAttribute('data-eraser-mode')).toBe('partial');
    expect(ring.style.border).toContain('solid');
    fireEvent.click(screen.getByText('整条擦除'));
    expect(screen.getByTestId('eraser-ring-cursor').getAttribute('data-eraser-mode')).toBe('whole');
    expect(screen.getByTestId('eraser-ring-cursor').style.border).toContain('dashed');
    fireEvent.mouseLeave(selBox);
    expect(screen.queryByTestId('eraser-ring-cursor')).toBeNull();
    cap.unmount();

    // 2. Recording overlay starts in Full Screen mode with crosshair, drags custom local region, and right-click cancels
    const rec = render(<SelectionOverlayWindow lang="zh-Hans" initialMode="record" />);
    const recOverlay = screen.getByTestId('recorder-stage1-overlay');
    const recRegion = screen.getByTestId('recorder-stage1-region');
    expect(recOverlay.getAttribute('data-rec-preset')).toBe('full');
    expect(recRegion.style.cursor).toBe('crosshair');
    expect(recRegion.style.left).toBe('0px');
    expect(recRegion.style.top).toBe('0px');
    // Drag on full-screen region to draw a custom local recording rectangle
    fireEvent.mouseDown(recRegion, { button: 0, clientX: 160, clientY: 120 });
    fireEvent.mouseMove(recOverlay, { clientX: 640, clientY: 440 });
    fireEvent.mouseUp(recOverlay);
    expect(recOverlay.getAttribute('data-rec-preset')).toBe('free');
    expect(recRegion.style.cursor).toBe('move');
    expect(parseFloat(recRegion.style.width)).toBe(480);
    expect(parseFloat(recRegion.style.height)).toBe(320);
    // Right-click cancels cleanly (preventDefault called)
    const ctxEvt = new MouseEvent('contextmenu', { bubbles: true, cancelable: true });
    recOverlay.dispatchEvent(ctxEvt);
    expect(ctxEvt.defaultPrevented).toBe(true);
    rec.unmount();

    // 3. Recorder Studio Delete -> discards buffer AND opens fullscreen selection-overlay in `record` mode
    invokeSpy.mockClear();
    const studio = render(<RecorderStudioWindow lang="zh-Hans" />);
    fireEvent.click(screen.getByLabelText('Discard'));
    fireEvent.click(screen.getByText('放弃临时录制缓存（不影响已导出）'));
    await waitFor(() => {
      expect(invokeSpy).toHaveBeenCalledWith('discard_recording', { mode: 'buffer' });
      expect(invokeSpy).toHaveBeenCalledWith('open_selection_overlay', { mode: 'record' });
    });
    studio.unmount();
    invokeSpy.mockRestore();
  });

  it('Stage 16 (Visual Polish Audit): concentric radius tokens, seamless 6-theme borders, CJK-safe fonts, zero macOS symbols & zero duplicate engine subtitles', async () => {
    const fsName = 'node:fs';
    const pathName = 'node:path';
    const fs = (await import(/* @vite-ignore */ fsName)) as { readFileSync: (p: string, enc: string) => string };
    const path = (await import(/* @vite-ignore */ pathName)) as { resolve: (...p: string[]) => string };
    const css = fs.readFileSync(path.resolve('src/styles/themes.css'), 'utf8');

    // 1. Concentric radius token hierarchy + maximized 0px rule
    for (const token of [
      '--sm-radius-window: 16px;',
      '--sm-radius-card: 12px;',
      '--sm-radius-popover: 12px;',
      '--sm-radius-control-lg: 10px;',
      '--sm-radius-control: 8px;',
      '--sm-radius-sm: 6px;',
      '--sm-radius-pin: 6px;',
      '--sm-radius-pill: 999px;',
    ]) {
      expect(css).toContain(token);
    }
    expect(css).toMatch(/\[data-maximized="true"\]\s*\{[^}]*--sm-radius-window:\s*0px;/);

    // 2. All 6 themes use seamless same-hue borders (--sm-rim: none, zero glaring white 0.5+ outer borders)
    const rimMatches = css.match(/--sm-rim:\s*none;/g) ?? [];
    expect(rimMatches.length).toBeGreaterThanOrEqual(6);
    expect(css).not.toMatch(/--sm-border-outer:\s*rgba\(\s*255\s*,\s*255\s*,\s*255\s*,\s*0\.[5-9]/);

    // 3. CJK sans fallback in --font-mono (prevents NSimSun) + explicit placeholder font
    expect(css).toMatch(/--font-mono:[^;]*Microsoft YaHei UI[^;]*ui-monospace,\s*monospace;/);
    expect(css).toMatch(/input::placeholder,\s*textarea::placeholder\s*\{[^}]*font-family:\s*var\(--font-sans\);/);

    // 4. Static scan across all UI components: zero macOS shortcut symbols & zero native <select>/<datalist>
    const uiSources = import.meta.glob(['../windows/*.tsx', '../shared/*.tsx'], { query: '?raw', import: 'default', eager: true }) as Record<string, string>;
    expect(Object.keys(uiSources).length).toBeGreaterThanOrEqual(10);
    for (const [file, src] of Object.entries(uiSources)) {
      const noComments = src.replace(/\/\*[\s\S]*?\*\/|\/\/.*/g, '');
      expect(noComments, `${file} should not contain macOS symbols`).not.toMatch(/[⌘⌥⇧]|访达|废纸篓/);
      expect(noComments, `${file} should not use native <select> or <datalist>`).not.toMatch(/<select\b|<datalist\b/);
    }

    // 5. SettingsWindow search engine hydration deduplicates legacy "baidu.com · 中文查询" cleanly
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockImplementation(async (cmd) => {
      if (cmd === 'get_settings') {
        return {
          unifiedSearchEngines: [
            {
              id: 'baidu',
              nameZh: '百度',
              nameEn: 'Baidu',
              host: 'baidu.com · 中文查询',
              kind: 'free',
              enabled: true,
              urlTemplate: 'https://www.baidu.com/s?wd={query}',
              modelName: '',
              mcpToolName: '',
              whenHint: '',
              extractScript: '',
            },
          ],
        } as never;
      }
      return null as never;
    });
    const { container, unmount } = render(<App />);
    fireEvent.click(screen.getByText('搜索与联网'));
    await waitFor(() => {
      expect(container.textContent).toContain('baidu.com');
    });
    expect(container.textContent).not.toContain('中文查询 · 中文查询');
    unmount();
    invokeSpy.mockRestore();
  });

  it('Stage 17 (All-Window Edge & Diagonal Corner Drag-Resize): mounts all 8 resize handles on resizable surfaces, hides when maximized, and declares Tauri ACL', async () => {
    const fsName = 'node:fs';
    const pathName = 'node:path';
    const fs = (await import(/* @vite-ignore */ fsName)) as { readFileSync: (p: string, enc: string) => string };
    const path = (await import(/* @vite-ignore */ pathName)) as { resolve: (...p: string[]) => string };

    // 1. Default App surface (`settings`) mounts all 8 edge/corner resize handles
    const { unmount } = render(<App />);
    const expected: Record<string, string> = {
      North: 'ns-resize',
      South: 'ns-resize',
      East: 'ew-resize',
      West: 'ew-resize',
      NorthWest: 'nwse-resize',
      SouthEast: 'nwse-resize',
      NorthEast: 'nesw-resize',
      SouthWest: 'nesw-resize',
    };
    for (const [dir, cursor] of Object.entries(expected)) {
      const el = screen.getByTestId(`window-resize-handle-${dir}`);
      expect(el.className).toContain('sm-resize-handle');
      expect(el.style.cursor).toBe(cursor);
    }
    unmount();

    // 2. CSS hides resize handles when window is maximized
    const css = fs.readFileSync(path.resolve('src/styles/themes.css'), 'utf8');
    expect(css).toMatch(/:root\[data-maximized="true"\]\s+\.sm-resize-handle\s*\{\s*display:\s*none;\s*\}/);

    // 3. Tauri v2 capability declares allow-start-resize-dragging
    const cap = fs.readFileSync(path.resolve('../src-tauri/capabilities/default.json'), 'utf8');
    expect(cap).toContain('"core:window:allow-start-resize-dragging"');
  });

  it('Stage 18 (Plan C Full Suite — Dynamic Min-Size, 3-Col Safe Grid Headers, ResponsiveToolbar, Maximize Locks & Wide Layouts): all 6 windows pass L1-L3 invariants', async () => {
    const fsName = 'node:fs';
    const pathName = 'node:path';
    const fs = (await import(/* @vite-ignore */ fsName)) as { readFileSync: (p: string, enc: string) => string };
    const path = (await import(/* @vite-ignore */ pathName)) as { resolve: (...p: string[]) => string };

    // 1. Tauri v2 capability declares allow-set-min-size
    const cap = fs.readFileSync(path.resolve('../src-tauri/capabilities/default.json'), 'utf8');
    expect(cap).toContain('"core:window:allow-set-min-size"');

    // Reset maximized state cleanly
    tauriBridge.setWindowMaximizedState(false);
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);
    const minSizeSpy = vi.spyOn(tauriBridge, 'syncWindowMinSize').mockResolvedValue(undefined);

    // 2. Dynamic min-size + 3-column safe Grid titlebar on OCRAISplitWindow (920×540 expanded -> 480×500 collapsed)
    const ocr = render(<OCRAISplitWindow lang="zh-Hans" />);
    const ocrBar = screen.getByTestId('ocr-split-titlebar');
    expect(ocrBar.style.display).toBe('grid');
    expect(ocrBar.style.gridTemplateColumns).toBe('minmax(0, 1fr) auto minmax(0, 1fr)');
    expect(minSizeSpy).toHaveBeenCalledWith(920, 540, true);
    fireEvent.click(screen.getByLabelText('Toggle Right Pane'));
    expect(minSizeSpy).toHaveBeenCalledWith(480, 500, true);
    ocr.unmount();

    // 3. SuperClipboardWindow: dynamic min-size (820×480 <-> 460×460), fluid clamp(340px,44%,560px),
    // and compact -> maximize auto-expands to split -> unmaximize restores compact!
    minSizeSpy.mockClear();
    const clip = render(<SuperClipboardWindow lang="zh-Hans" />);
    expect(minSizeSpy).toHaveBeenCalledWith(820, 480, true);
    expect(screen.getByTestId('clipboard-list-pane').style.width).toBe('clamp(380px, 46%, 560px)');
    // Collapse to compact single-column
    fireEvent.click(screen.getByLabelText('切换双栏预览'));
    expect(minSizeSpy).toHaveBeenCalledWith(460, 460, true);
    expect(screen.getByTestId('clipboard-list-pane').style.width).toBe('100%');
    // Maximize atomically flips data-maximized="true", button tooltip to 还原, and auto-expands split preview
    fireEvent.click(screen.getByTestId('window-maximize-btn'));
    await waitFor(() => {
      expect(document.documentElement.getAttribute('data-maximized')).toBe('true');
      expect(screen.getByTestId('window-maximize-btn').getAttribute('aria-label')).toBe('还原');
      expect(screen.getByTestId('clipboard-list-pane').style.width).toBe('clamp(380px, 46%, 560px)');
    });
    // Restore atomically flips back to data-maximized="false" and restores compact single-column
    fireEvent.click(screen.getByTestId('window-maximize-btn'));
    await waitFor(() => {
      expect(document.documentElement.getAttribute('data-maximized')).toBe('false');
      expect(screen.getByTestId('clipboard-list-pane').style.width).toBe('100%');
    });
    clip.unmount();

    // 4. RecorderStudioWindow & CaptureWorkbenchWindow: 3-column safe Grid titlebars + OS min-sizes (960×580, 820×540)
    minSizeSpy.mockClear();
    const rec = render(<RecorderStudioWindow lang="zh-Hans" />);
    expect(screen.getByTestId('recorder-studio-titlebar').style.display).toBe('grid');
    expect(minSizeSpy).toHaveBeenCalledWith(960, 580, false);
    rec.unmount();

    minSizeSpy.mockClear();
    const longImg = render(<CaptureWorkbenchWindow lang="zh-Hans" />);
    expect(screen.getByTestId('long-image-titlebar').style.display).toBe('grid');
    expect(minSizeSpy).toHaveBeenCalledWith(820, 540, false);
    longImg.unmount();

    // 5. SettingsWindow centered max-width: 820px container + ActiveWindowAI 400×340 & maximize 820px stream
    minSizeSpy.mockClear();
    const appSet = render(<App />);
    expect(screen.getByTestId('settings-content-inner').style.maxWidth).toBe('540px');
    expect(minSizeSpy).toHaveBeenCalledWith(720, 500, false);
    appSet.unmount();

    minSizeSpy.mockClear();
    tauriBridge.setWindowMaximizedState(true);
    const actAi = render(<ActiveWindowAI lang="zh-Hans" onExpandToSplit={() => {}} />);
    expect(minSizeSpy).toHaveBeenCalledWith(400, 340, false);
    expect(screen.getByTestId('active-ai-stream-container').style.maxWidth).toBe('820px');
    actAi.unmount();
    tauriBridge.setWindowMaximizedState(false);

    // 6. ResponsiveToolbar: wide -> 100% inline (0 overflow btn), narrow -> collapses trailing items into `···` while keeping pinned items visible
    const clicked: string[] = [];
    const items = [
      { id: 'a', width: 40, render: () => <button type="button">A</button>, overflowLabel: 'Action A', onOverflowClick: () => clicked.push('a') },
      { id: 'b', width: 40, render: () => <button type="button">B</button>, overflowLabel: 'Action B', onOverflowClick: () => clicked.push('b') },
      { id: 'c', width: 40, render: () => <button type="button">C</button>, overflowLabel: 'Action C', onOverflowClick: () => clicked.push('c') },
      { id: 'pin', pinned: true, width: 40, render: () => <button type="button">PIN</button>, overflowLabel: 'Pinned', onOverflowClick: () => clicked.push('pin') },
    ];
    const wideTb = render(<ResponsiveToolbar items={items} lang="zh-Hans" measuredWidthOverride={300} testId="rtb" />);
    expect(screen.queryByTestId('rtb-overflow-btn')).toBeNull();
    expect(screen.getByText('C')).toBeTruthy();
    wideTb.unmount();

    const narrowTb = render(<ResponsiveToolbar items={items} lang="zh-Hans" measuredWidthOverride={120} testId="rtb" />);
    expect(screen.getByText('PIN')).toBeTruthy();
    expect(screen.getByTestId('rtb-overflow-btn')).toBeTruthy();
    fireEvent.click(screen.getByTestId('rtb-overflow-btn'));
    expect(screen.getByTestId('rtb-overflow-menu')).toBeTruthy();
    fireEvent.click(screen.getByText('Action C'));
    expect(clicked).toEqual(['c']);
    narrowTb.unmount();

    minSizeSpy.mockRestore();
    invokeSpy.mockRestore();
  });

  it('Stage 19 (Long-Image Edit Floating Side-by-Side Capsules): zero bottom-bar height jump, Left Property Bar + Right Transform Capsule unified 36px/10px spec, upward tooltips & crop auto-hides tool', async () => {
    const fsName = 'node:fs';
    const pathName = 'node:path';
    const fs = (await import(/* @vite-ignore */ fsName)) as { readFileSync: (p: string, enc: string) => string };
    const path = (await import(/* @vite-ignore */ pathName)) as { resolve: (...p: string[]) => string };

    const css = fs.readFileSync(path.resolve('src/styles/themes.css'), 'utf8');
    expect(css).toContain('.sm-edit-floating-capsule');
    expect(css).toContain('rgba(38, 41, 46, 0.90)');
    expect(css).toContain('rgba(255, 255, 255, 0.92)');

    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);
    const { unmount } = render(<CaptureWorkbenchWindow lang="zh-Hans" />);

    // 1. Default unselected state: left property bar hidden, right transform capsule centered in absolute floating row
    const overlayRow = screen.getByTestId('edit-floating-overlay-row');
    expect(overlayRow.style.position).toBe('absolute');
    expect(overlayRow.style.bottom).toBe('12px');
    expect(overlayRow.style.gap).toBe('8px');
    expect(screen.queryByTestId('edit-floating-property-bar')).toBeNull();
    const transformBar = screen.getByTestId('edit-floating-transform-bar');
    expect(transformBar.className).toContain('sm-edit-floating-capsule');

    // 2. Selecting Shape mounts left property bar BEFORE transform bar with reused SelectionOverlay dot + slender opacity slider
    fireEvent.click(screen.getByLabelText('形状'));
    const propBar = screen.getByTestId('edit-floating-property-bar');
    expect(propBar.className).toContain('sm-edit-floating-capsule');
    expect(propBar.getAttribute('data-floating-capsule')).toBe('true');
    expect(screen.getByTestId('edit-dot-indicator')).toBeTruthy();
    expect(screen.getByTestId('edit-slender-opacity-slider')).toBeTruthy();
    // Strict Left -> Right DOM order
    expect(overlayRow.children[0]).toBe(propBar);
    expect(overlayRow.children[1]).toBe(transformBar);
    // Upward tooltips inside floating property bar
    const rectBtn = screen.getByLabelText('矩形');
    expect(rectBtn.getAttribute('data-sm-tip-pos')).toBe('top');

    // 3. Clicking Crop automatically deactivates active tool and hides left property bar
    fireEvent.click(screen.getByLabelText('Crop'));
    expect(screen.queryByTestId('edit-floating-property-bar')).toBeNull();

    // 4. Selecting Text exits crop and shows font/size/B/I/U + slender opacity controls with upward tooltips
    fireEvent.click(screen.getByLabelText('文字'));
    expect(screen.getByTestId('edit-floating-property-bar')).toBeTruthy();
    expect(screen.getByLabelText('Bold').getAttribute('data-sm-tip-pos')).toBe('top');
    expect(screen.getByTestId('edit-slender-opacity-slider')).toBeTruthy();

    // 5. Unified ScrollWheelRouter + cursor-anchored local zoom on LongImageStudio Edit tab:
    const zoomBtn = screen.getByLabelText('切换适配 / 1:1');
    expect(zoomBtn.textContent).toBe('适配');
    expect(zoomBtn.getAttribute('data-sm-tip')).toContain('Ctrl+滚轮随时缩放');
    const canvasArea = overlayRow.parentElement as HTMLElement;
    // - With Text tool active, plain wheel adjusts text size while canvas stays in Fit mode (zero zoom)
    fireEvent.wheel(canvasArea, { deltaY: -120 });
    expect(zoomBtn.textContent).toBe('适配');
    // - Switch to 100%, then Ctrl+Wheel with Text tool active forces canvas zoom (100% -> 112%)
    fireEvent.click(zoomBtn);
    expect(zoomBtn.textContent).toBe('100%');
    fireEvent.wheel(canvasArea, { deltaY: -120, ctrlKey: true });
    expect(zoomBtn.textContent).toBe('105%');
    // - Wheel over floating property bar is passthrough (does NOT zoom canvas even with Ctrl)
    fireEvent.wheel(screen.getByTestId('edit-floating-property-bar'), { deltaY: -120, ctrlKey: true });
    expect(zoomBtn.textContent).toBe('105%');

    unmount();
    invokeSpy.mockRestore();
  });

  it('Stage 20 (Unified 4 Edge-Draggable Toolbars, Bidirectional Scroll HUD/Preview, & 3-Group Split Floating Capsule): all 3 specs pass', () => {
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);

    // 1. Scroll HUD: no left grip icon (`line.3.horizontal`), 9 action buttons intact; Preview has bidirectional hint & zero "滚动过快"
    const hud = render(<ScrollHudOverlayWindow lang="zh-Hans" />);
    const hudBar = screen.getByTestId('scroll-hud-bar');
    expect(hudBar.innerHTML).not.toContain('line.3.horizontal');
    expect(hudBar.querySelectorAll('button').length).toBe(9);
    hud.unmount();

    const prev = render(<ScrollPreviewOverlayWindow lang="zh-Hans" />);
    const prevPanel = screen.getByTestId('scroll-preview-panel');
    expect(prevPanel.textContent).toContain('上下滚动页面');
    expect(prevPanel.textContent).not.toContain('滚动过快');
    prev.unmount();

    // 2. Recording Stage-1 Setup Bar: horizontally centered relative to screen in full-screen mode + edge-drag sets data-user-dragged="true"
    const rec = render(<SelectionOverlayWindow lang="zh-Hans" initialMode="record" />);
    const recBar = screen.getByTestId('recorder-stage1-setup-bar');
    const recVw = window.innerWidth > 200 ? window.innerWidth : 1280;
    const expectedRecRight = `${Math.max(14, Math.round((recVw - 560) / 2))}px`;
    expect(recBar.style.right).toBe(expectedRecRight);
    expect(recBar.style.transform).toBe('');
    expect(recBar.getAttribute('data-user-dragged')).toBe('false');
    // Drag on blank/edge area moves bar and remembers position
    fireEvent.mouseDown(recBar, { button: 0, clientX: 2, clientY: 2 });
    fireEvent.mouseMove(window, { clientX: 50, clientY: 40 });
    fireEvent.mouseUp(window);
    expect(recBar.getAttribute('data-user-dragged')).toBe('true');
    rec.unmount();

    // 2b. Capture Annotation Toolbar Stack: primary bar centered, secondary property bar flush-right, drag preserves position on toggle
    const cap = render(<SelectionOverlayWindow lang="zh-Hans" />);
    const capStack = screen.getByTestId('capture-toolbar-stack');
    expect(capStack.style.alignItems).toBe('flex-end');
    expect(capStack.getAttribute('data-user-dragged')).toBe('false');
    fireEvent.mouseDown(capStack, { button: 0, clientX: 2, clientY: 2 });
    fireEvent.mouseMove(window, { clientX: 40, clientY: 30 });
    fireEvent.mouseUp(window);
    expect(capStack.getAttribute('data-user-dragged')).toBe('true');
    const draggedRight = capStack.style.right;
    const draggedTop = capStack.style.top;
    // Toggle secondary property bar (文字 -> 形状 -> off): top-right anchor stays locked (no bounce-back!)
    fireEvent.click(screen.getByLabelText('文字'));
    expect(capStack.style.right).toBe(draggedRight);
    expect(capStack.style.top).toBe(draggedTop);
    cap.unmount();

    // 2c. Pin Inline Edit: root centers primary bar under pin, inner stack keeps secondary property bar flush-right
    const pin = render(<PinWindow lang="zh-Hans" label="pin-center-test" imagePath="" />);
    fireEvent.keyDown(window, { code: 'Space' });
    const pinToolbar = screen.getByTestId('pin-primary-toolbar').parentElement!;
    expect(pinToolbar.style.alignItems).toBe('flex-end');
    expect(pinToolbar.parentElement!.style.alignItems).toBe('center');
    pin.unmount();

    // 3. Image Split 3-Group Floating Capsule: exact `.sm-edit-floating-capsule` + Crop switches directly to Edit+Crop
    const wb = render(<CaptureWorkbenchWindow lang="zh-Hans" />);
    fireEvent.click(screen.getByText('图像分割'));
    const splitBar = screen.getByTestId('split-floating-bar');
    expect(splitBar.className).toContain('sm-edit-floating-capsule');
    expect(screen.getByLabelText('裁剪')).toBeTruthy();
    expect(screen.getByLabelText('向左旋转 90°')).toBeTruthy();
    expect(screen.getByLabelText('向右旋转 90°')).toBeTruthy();
    expect(screen.getByLabelText('水平翻转')).toBeTruthy();
    expect(screen.getByLabelText('重置为适配').getAttribute('data-sm-tip')).toContain('Ctrl+滚轮随时缩放');
    // Clicking Crop in Split switches to Edit tab and opens Crop Confirm bar
    fireEvent.click(screen.getByLabelText('裁剪'));
    expect(screen.getByText('应用裁剪')).toBeTruthy();
    wb.unmount();

    invokeSpy.mockRestore();
  });

  it('Shortcuts Pane 1:1 macOS Parity: recording flow, hotkey suspension, Esc/Backspace, validation, internal conflict & conditional reset', () => {
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockResolvedValue(null as never);
    render(<App />);
    fireEvent.click(screen.getByText('快捷键'));

    // Exact 2 groups & labels matching Fig 1
    expect(screen.getByText('核心工作流')).toBeTruthy();
    expect(screen.getByText('高频快捷辅助')).toBeTruthy();
    expect(screen.getByText('一键显示 / 隐藏全部桌面贴图')).toBeTruthy();

    // Header "恢复默认" & per-row reset button hidden when all hotkeys are default
    expect(screen.queryByText('恢复默认')).toBeNull();
    expect(screen.queryByTestId('hotkey-reset-captureArea')).toBeNull();

    // Click pill -> enters recording state & suspends global Win32 hotkeys
    const capPill = screen.getByTestId('hotkey-pill-captureArea');
    expect(capPill.textContent).toBe('Ctrl+Shift+A');
    fireEvent.click(capPill);
    expect(capPill.textContent).toBe('按下快捷键…');
    expect(invokeSpy).toHaveBeenCalledWith('set_hotkeys_suspended', { suspended: true });

    // Pure modifier key press is ignored (stays in recording mode)
    fireEvent.keyDown(window, { key: 'Control', ctrlKey: true });
    expect(capPill.textContent).toBe('按下快捷键…');
    expect(screen.queryByTestId('hotkey-validation-banner')).toBeNull();

    // Invalid bare key (no Ctrl/Alt/Win, not F1-F12) shows dismissible validation banner
    fireEvent.keyDown(window, { key: 'a', code: 'KeyA' });
    const banner = screen.getByTestId('hotkey-validation-banner');
    expect(banner.textContent).toContain('请搭配 Ctrl / Alt / Win 修饰键，或使用 F1–F12。');
    expect(capPill.textContent).toBe('按下快捷键…');
    fireEvent.click(screen.getByLabelText('关闭警示'));
    expect(screen.queryByTestId('hotkey-validation-banner')).toBeNull();

    // Internal conflict against ocrArea (Ctrl+Shift+O) rejects without overwriting
    fireEvent.keyDown(window, { key: 'O', code: 'KeyO', ctrlKey: true, shiftKey: true });
    expect(screen.getByTestId('hotkey-validation-banner').textContent).toContain('与「截图 OCR 与双栏翻译 / 问答」冲突');
    expect(capPill.textContent).toBe('按下快捷键…');

    // Esc cancels recording without changing binding & resumes global hotkeys
    fireEvent.keyDown(window, { key: 'Escape' });
    expect(capPill.textContent).toBe('Ctrl+Shift+A');
    expect(invokeSpy).toHaveBeenCalledWith('set_hotkeys_suspended', { suspended: false });

    // Record valid custom combo Ctrl+Shift+Z -> persists, shows left ↺ & header 恢复默认
    fireEvent.click(capPill);
    fireEvent.keyDown(window, { key: 'Z', code: 'KeyZ', ctrlKey: true, shiftKey: true });
    expect(capPill.textContent).toBe('Ctrl+Shift+Z');
    const resetRowBtn = screen.getByTestId('hotkey-reset-captureArea');
    expect(resetRowBtn).toBeTruthy();
    // ↺ reset icon MUST appear to the LEFT of the hotkey capsule
    expect(resetRowBtn.nextElementSibling).toBe(capPill);
    expect(screen.getByText('恢复默认')).toBeTruthy();

    // Bare F9 is valid without modifiers
    const colorPill = screen.getByTestId('hotkey-pill-colorPicker');
    fireEvent.click(colorPill);
    fireEvent.keyDown(window, { key: 'F9', code: 'F9' });
    expect(colorPill.textContent).toBe('F9');
    expect(screen.getByTestId('hotkey-reset-colorPicker')).toBeTruthy();

    // Backspace during recording immediately resets that action to default
    fireEvent.click(colorPill);
    fireEvent.keyDown(window, { key: 'Backspace' });
    expect(colorPill.textContent).toBe('Ctrl+Shift+C');
    expect(screen.queryByTestId('hotkey-reset-colorPicker')).toBeNull();

    // Header "恢复默认" resets remaining customized hotkeys and hides itself
    fireEvent.click(screen.getByText('恢复默认'));
    expect(capPill.textContent).toBe('Ctrl+Shift+A');
    expect(screen.queryByText('恢复默认')).toBeNull();
    expect(screen.queryByTestId('hotkey-reset-captureArea')).toBeNull();

    invokeSpy.mockRestore();
  });

  it('MCP Extensions Pane 1:1 macOS Parity: empty state, inline Add/Edit with secret masking, 2-step JSON import & cross-server tool search', async () => {
    const mockTools = [
      { name: 'list_issues', description: 'List repository issues', isMutating: false },
      { name: 'create_issue', description: 'Create a new issue in repo', isMutating: true },
    ];
    let backendServers: Record<string, unknown>[] = [];
    const invokeSpy = vi.spyOn(tauriBridge, 'safeInvoke').mockImplementation(async (cmd, args) => {
      if (cmd === 'list_mcp_servers') return backendServers as never;
      if (cmd === 'save_mcp_server') {
        const payload = args as { server: Record<string, unknown> };
        const srv: Record<string, unknown> = { ...payload.server, status: 'connected', tools: mockTools, lastVerifiedAt: String(Date.now()) };
        const idx = backendServers.findIndex((s) => s.id === srv.id || s.name === srv.name);
        if (idx >= 0) backendServers[idx] = srv;
        else backendServers = [...backendServers, srv];
        return backendServers as never;
      }
      if (cmd === 'probe_mcp_server_cmd') {
        const { id } = args as { id: string };
        return (backendServers.find((s) => s.id === id) || null) as never;
      }
      if (cmd === 'preview_mcp_import') {
        return [
          {
            name: 'github-demo',
            transport: 'streamableHttp',
            commandOrUrl: 'https://api.example.com/mcp',
            args: [],
            secretEnvKeys: [],
            secretHeaderKeys: ['Authorization'],
          },
          {
            name: 'fs-local',
            transport: 'stdio',
            commandOrUrl: 'npx',
            args: ['-y', '@mcp/server-fs'],
            secretEnvKeys: ['API_TOKEN'],
            secretHeaderKeys: [],
          },
        ] as never;
      }
      if (cmd === 'confirm_mcp_json_import') {
        backendServers = [
          ...backendServers.filter((s) => s.name !== 'github-demo' && s.name !== 'fs-local'),
          {
            id: 'mcp-gh',
            name: 'github-demo',
            transport: 'streamableHttp',
            endpointOrCommand: 'https://api.example.com/mcp',
            args: [],
            publicEnv: {},
            secretEnvKeys: [],
            publicHeaders: {},
            secretHeaderKeys: ['Authorization'],
            authMode: 'bearer',
            enabled: true,
            disabledTools: [],
            status: 'connected',
            lastError: null,
            latencyMs: 42,
            lastVerifiedAt: String(Date.now()),
            tools: mockTools,
          },
          {
            id: 'mcp-fs',
            name: 'fs-local',
            transport: 'stdio',
            endpointOrCommand: 'npx',
            args: ['-y', '@mcp/server-fs'],
            publicEnv: {},
            secretEnvKeys: ['API_TOKEN'],
            publicHeaders: {},
            secretHeaderKeys: [],
            authMode: 'none',
            enabled: true,
            disabledTools: [],
            status: 'connected',
            lastError: null,
            latencyMs: 18,
            lastVerifiedAt: String(Date.now()),
            tools: [{ name: 'read_file', description: 'Read local file contents', isMutating: false }],
          },
        ];
        return backendServers as never;
      }
      if (cmd === 'toggle_mcp_server_state') return backendServers as never;
      if (cmd === 'delete_mcp_server') {
        const { id } = args as { id: string };
        backendServers = backendServers.filter((s) => s.id !== id);
        return backendServers as never;
      }
      return null as never;
    });

    render(<App />);
    fireEvent.click(screen.getByText('MCP 扩展'));

    // Empty state matches Fig 2: centered card shown, cross-server tool search hidden
    expect(screen.getByTestId('mcp-empty-state')).toBeTruthy();
    expect(screen.getByText('尚未配置任何 MCP 服务器')).toBeTruthy();
    expect(screen.queryByText('搜索工具 · 来源排序')).toBeNull();
    expect(screen.getByText('写入前确认').parentElement?.getAttribute('data-sm-tip')).toContain('只读工具自动执行');

    // Open Add form -> validate required fields -> add dynamic secret Header -> save
    fireEvent.click(screen.getByText('添加 MCP 服务器'));
    expect(screen.getByTestId('mcp-add-form')).toBeTruthy();
    fireEvent.click(screen.getByText('保存并连接'));
    expect(screen.getByText('请输入服务器名称。')).toBeTruthy();

    fireEvent.change(screen.getByLabelText('MCP 服务器名称'), { target: { value: 'github-demo' } });
    fireEvent.change(screen.getByLabelText('Endpoint URL'), { target: { value: 'https://api.example.com/mcp' } });
    fireEvent.click(screen.getByText('+ 添加 Header'));
    const headerKeyInput = screen.getByPlaceholderText('Header-Name');
    fireEvent.change(headerKeyInput, { target: { value: 'X-API-KEY' } });
    // Secret key auto-masks value field as password and shows Vault badge
    const headerValInput = screen.getByPlaceholderText('Value') as HTMLInputElement;
    expect(headerValInput.type).toBe('password');
    fireEvent.change(headerValInput, { target: { value: 'secret-val-123' } });
    expect(screen.getByText('凭据库托管')).toBeTruthy();

    fireEvent.click(screen.getByText('保存并连接'));
    await waitFor(() => expect(screen.queryByTestId('mcp-empty-state')).toBeNull());
    expect(screen.getByTestId('mcp-status-banner')).toBeTruthy();
    expect(screen.getByText('github-demo')).toBeTruthy();
    expect(screen.getByText('搜索工具 · 来源排序')).toBeTruthy();

    // Edit existing server opens inline form pre-filled with existing data
    fireEvent.click(screen.getByLabelText('编辑 github-demo'));
    expect(screen.getByText('编辑 MCP 服务器：github-demo')).toBeTruthy();
    expect((screen.getByLabelText('Endpoint URL') as HTMLInputElement).value).toBe('https://api.example.com/mcp');
    fireEvent.click(screen.getByText('取消'));

    // Two-step JSON import shows Overwrite for existing github-demo & New for fs-local
    fireEvent.click(screen.getByText('导入 JSON'));
    expect(screen.getByTestId('mcp-import-panel')).toBeTruthy();
    fireEvent.click(screen.getByText('填入示例'));
    fireEvent.click(screen.getByText('解析预览'));
    await waitFor(() => expect(screen.getByText('覆盖')).toBeTruthy());
    expect(screen.getByText('新增')).toBeTruthy();
    expect(screen.getAllByText(/1 项密钥 → 凭据库/).length).toBeGreaterThanOrEqual(2);
    fireEvent.click(screen.getByText(/确认导入 \(2\)/));
    await waitFor(() => expect(screen.getByText('fs-local')).toBeTruthy());

    // Cross-server tool search matches description and supports per-tool toggle
    fireEvent.click(screen.getByText('搜索工具 · 来源排序'));
    const searchInput = screen.getByPlaceholderText('按工具名称或功能描述搜索…');
    fireEvent.change(searchInput, { target: { value: 'local file' } });
    expect(screen.getByText('read_file')).toBeTruthy();
    expect(screen.queryByText('create_issue')).toBeNull();
    fireEvent.click(screen.getByText('read_file'));
    expect(invokeSpy).toHaveBeenCalledWith('toggle_mcp_server_state', {
      id: 'mcp-fs',
      enabled: null,
      disabledTools: ['read_file'],
    });

    invokeSpy.mockRestore();
  });

  it('OCRAISplitWindow exits embedded Settings immediately when a new OCR capture handoff arrives', async () => {
    let splitHandler: ((payload: unknown) => void) | null = null;
    const subSpy = vi.spyOn(tauriBridge, 'subscribeEvent').mockImplementation((event, cb) => {
      if (event === 'screenmind://open-split-with-context') {
        splitHandler = cb as (payload: unknown) => void;
      }
      return () => {};
    });
    const dummySettings: SettingsState = {
      theme: 'obsidian_smoked',
      logo: 's_flow_flame',
      lang: 'zh-Hans',
      syncIconWithTheme: true,
      launchAtLogin: false,
      rememberWindowGeometry: true,
      aiProvider: 'openAICompatible',
      aiBaseUrl: '',
      aiModel: 'claude-sonnet-4',
      aiStreaming: true,
      activeWindowFrontmostOnly: true,
      ocrEngine: 'windows_media_ocr',
      onnxInstalled: false,
      autoCopyAfterOcr: true,
      mergeOcrLineBreaks: true,
      translateStyle: 'tech',
      translateTarget: '简体中文',
      confirmBeforeWriteMcp: true,
      chineseVerticalRouting: true,
      includeCitations: true,
      voiceEngine: 'windows_speech',
      voiceLocale: 'zh-CN',
      voiceSilenceSecs: 2.5,
      voiceAutoSend: false,
      completePinAndCopy: true,
      maskStyle: 'frosted_gaussian',
      pinSpaceInlineEdit: true,
      clipboardInitialLayout: 'split_preview',
      clipboardSingleClickPaste: true,
      clipboardBgImageOcr: true,
      clipboardSortOrder: 'added_time',
      clipboardRetentionDays: 30,
      clipboardMaxItems: 1000,
      ignoredApps: [],
      captureSystemAudio: true,
      recordingFps: 60,
      exportSaveMode: 'default_directory',
    };

    render(
      <OCRAISplitWindow
        lang="zh-Hans"
        theme="obsidian_smoked"
        settingsState={dummySettings}
        onChangeSettings={() => {}}
      />,
    );

    // Enter embedded Settings inside OCR Split (like Screenshot 1: "< 返回识别结果  偏好设置")
    fireEvent.click(screen.getByLabelText('偏好设置'));
    expect(screen.getByText('返回识别结果')).toBeTruthy();

    // New OCR handoff arrives -> must exit embedded Settings and show the OCR & Translate split view!
    expect(splitHandler).not.toBeNull();
    act(() => {
      splitHandler!({
        imagePath: 'C:/tmp/ocr-fresh.png',
        ocrText: 'Fresh OCR Result Line',
        prompt: null,
        messages: [],
        focusAi: false,
      });
    });

    expect(screen.queryByText('返回识别结果')).toBeNull();
    expect(screen.getByTestId('ocr-split-titlebar')).toBeTruthy();
    expect((screen.getByDisplayValue('Fresh OCR Result Line') as HTMLTextAreaElement).value).toBe('Fresh OCR Result Line');

    subSpy.mockRestore();
  });
});
