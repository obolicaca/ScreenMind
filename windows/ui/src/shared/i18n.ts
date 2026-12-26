import type { AppLanguageId } from './types';

export function t(lang: AppLanguageId, zh: string, en: string): string {
  return lang === 'zh-Hans' ? zh : en;
}

export interface HotkeySpec {
  id: string;
  labelZh: string;
  labelEn: string;
  defaultCombo: string;
}

export const HOTKEY_SPECS: HotkeySpec[] = [
  { id: 'captureArea', labelZh: '区域截图与贴图', labelEn: 'Capture & Pin', defaultCombo: 'Ctrl+Shift+A' },
  { id: 'ocrArea', labelZh: 'OCR 识字与双栏 AI', labelEn: 'OCR & Split AI', defaultCombo: 'Ctrl+Shift+O' },
  { id: 'recordScreen', labelZh: '区域 / 全屏录屏', labelEn: 'Screen Record', defaultCombo: 'Ctrl+Shift+R' },
  { id: 'clipboardHistory', labelZh: '超级剪贴板', labelEn: 'Super Clipboard', defaultCombo: 'Ctrl+Shift+V' },
  { id: 'askActiveWindow', labelZh: '抓当前窗口问 AI', labelEn: 'Ask AI on Window', defaultCombo: 'Ctrl+Alt+A' },
  { id: 'togglePins', labelZh: '显示 / 隐藏全部贴图', labelEn: 'Toggle All Pins', defaultCombo: 'Ctrl+Alt+P' },
  { id: 'repeatLastCapture', labelZh: '重复上次选区截图', labelEn: 'Repeat Last Capture', defaultCombo: 'Ctrl+Shift+Alt+A' },
  { id: 'colorPicker', labelZh: '屏幕像素取色', labelEn: 'Color Picker', defaultCombo: 'Ctrl+Alt+C' },
];

export interface SettingsTabSpec {
  id: string;
  groupZh?: string;
  groupEn?: string;
  labelZh: string;
  labelEn: string;
}

export const SETTINGS_TABS: SettingsTabSpec[] = [
  { id: 'appearance', groupZh: '基础', groupEn: 'General', labelZh: '外观与主题', labelEn: 'Appearance' },
  { id: 'models', groupZh: '智能与检索', groupEn: 'AI & Search', labelZh: '大模型', labelEn: 'AI Models' },
  { id: 'mcp', labelZh: 'MCP 扩展', labelEn: 'MCP Tools' },
  { id: 'ocr', labelZh: 'OCR 与翻译', labelEn: 'OCR & Translate' },
  { id: 'search', labelZh: '搜索与联网', labelEn: 'Web Search' },
  { id: 'voice', labelZh: '语音输入', labelEn: 'Voice Input' },
  { id: 'capture', groupZh: '捕获与效率', groupEn: 'Capture & Tools', labelZh: '截图与录制', labelEn: 'Capture & Record' },
  { id: 'clipboard', labelZh: '剪贴板', labelEn: 'Clipboard' },
  { id: 'hotkeys', labelZh: '快捷键', labelEn: 'Shortcuts' },
  { id: 'about', groupZh: '系统', groupEn: 'System', labelZh: '关于', labelEn: 'About' },
  { id: 'permissions', labelZh: '系统权限', labelEn: 'Permissions' },
];

export const BUILTIN_WEB_ENGINES = [
  { id: 'bing', name: 'Bing', kind: 'general', url: 'https://www.bing.com/search?q={query}' },
  { id: 'google', name: 'Google', kind: 'general', url: 'https://www.google.com/search?q={query}' },
  { id: 'baidu', name: '百度', kind: 'general', url: 'https://www.baidu.com/s?wd={query}' },
  { id: 'duckduckgo', name: 'DuckDuckGo', kind: 'general', url: 'https://html.duckduckgo.com/html/?q={query}' },
  { id: 'brave', name: 'Brave', kind: 'general', url: 'https://search.brave.com/search?q={query}' },
  { id: 'so360', name: '360 搜索', kind: 'vertical', url: 'https://www.so.com/s?q={query}' },
  { id: 'wechat', name: '搜狗微信', kind: 'vertical', url: 'https://weixin.sogou.com/weixin?type=2&query={query}' },
  { id: 'zhihu', name: '知乎', kind: 'vertical', url: 'https://www.zhihu.com/search?q={query}&type=content' },
  { id: 'toutiao', name: '今日头条', kind: 'vertical', url: 'https://so.toutiao.com/search?keyword={query}' },
] as const;

export const PLAYBACK_RATES = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0, 4.0] as const;

export const SLASH_COMMANDS = [
  { cmd: '/summarize', labelZh: '总结要点', labelEn: 'Summarize', body: '请基于提供的原文与画面内容，提炼核心要点与关键结论，使用清晰的条列结构输出。' },
  { cmd: '/explain', labelZh: '解释代码', labelEn: 'Explain Code', body: '请逐段解释这段代码的核心逻辑、关键数据结构、潜在边界问题与可优化建议。' },
  { cmd: '/diagnose', labelZh: '诊断报错', labelEn: 'Diagnose Error', body: '请分析当前报错信息或异常现象的根本原因，按优先级给出排查步骤与可直接执行的修复方案。' },
  { cmd: '/table', labelZh: '提取表格', labelEn: 'Extract Table', body: '请将内容中的结构化字段、指标或对比信息准确提取为规范的 Markdown 表格。' },
] as const;

export function formatMarkdownTableToTsv(markdown: string): string {
  return markdown
    .split('\n')
    .map((line) => line.trim())
    .filter((line) => line.startsWith('|') && line.endsWith('|'))
    .filter((line) => !/^\|[\s:|-]+\|$/.test(line))
    .map((line) =>
      line
        .slice(1, -1)
        .split('|')
        .map((cell) => cell.trim())
        .join('\t'),
    )
    .join('\n');
}
