import type { AppLanguageId } from './types';

export function t(lang: AppLanguageId, zh: string, en: string): string {
  return lang === 'zh-Hans' ? zh : en;
}

export interface HotkeySpec {
  id: string;
  labelZh: string;
  labelEn: string;
  macCombo: string;
  defaultCombo: string;
}

export const HOTKEY_SPECS: HotkeySpec[] = [
  { id: 'captureArea', labelZh: '截图选区与桌面贴图', labelEn: 'Area Capture & Pin', macCombo: '⇧⌘A', defaultCombo: 'Ctrl+Shift+A' },
  { id: 'ocrArea', labelZh: '截图 OCR 与双栏翻译 / 问答', labelEn: 'OCR & Split AI / Translate', macCombo: '⇧⌘O', defaultCombo: 'Ctrl+Shift+O' },
  { id: 'recordScreen', labelZh: '区域 / 全屏屏幕录制', labelEn: 'Screen Recording', macCombo: '⇧⌘R', defaultCombo: 'Ctrl+Shift+R' },
  { id: 'clipboardHistory', labelZh: '唤出超级剪贴板', labelEn: 'Open Super Clipboard', macCombo: '⇧⌘V', defaultCombo: 'Ctrl+Shift+V' },
  { id: 'askActiveWindow', labelZh: '抓取当前活动窗口并问 AI', labelEn: 'Ask AI Active Window', macCombo: '⌥⌘A', defaultCombo: 'Ctrl+Alt+A' },
  { id: 'togglePins', labelZh: '一键显示 / 隐藏全部桌面贴图', labelEn: 'Toggle All Desktop Pins', macCombo: '⌥⌘P', defaultCombo: 'Ctrl+Alt+P' },
  { id: 'repeatLastCapture', labelZh: '重复上次截图区域', labelEn: 'Repeat Last Capture', macCombo: '⌃⇧⌘A', defaultCombo: 'Ctrl+Alt+Shift+A' },
  { id: 'colorPicker', labelZh: '屏幕取色器', labelEn: 'Screen Color Picker', macCombo: '⌃⌘C', defaultCombo: 'Ctrl+Shift+C' },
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

export interface UnifiedWebEngine {
  id: string;
  kind: 'web' | 'api' | 'searxng' | 'mcp';
  nameZh: string;
  nameEn: string;
  domain: string;
  url?: string;
  hintZh?: string;
  hintEn?: string;
  badgeZh: string;
  badgeEn: string;
  enabled: boolean;
  preferred?: boolean;
}

export const UNIFIED_WEB_ENGINES: UnifiedWebEngine[] = [
  { id: 'bing', kind: 'web', nameZh: 'Bing', nameEn: 'Bing', domain: 'bing.com', url: 'https://www.bing.com/search?q={query}', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true, preferred: true },
  { id: 'google', kind: 'web', nameZh: 'Google', nameEn: 'Google', domain: 'google.com', url: 'https://www.google.com/search?q={query}', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true },
  { id: 'baidu', kind: 'web', nameZh: '百度', nameEn: 'Baidu', domain: 'baidu.com', hintZh: '中文查询', hintEn: 'Chinese queries', url: 'https://www.baidu.com/s?wd={query}', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true },
  { id: 'duckduckgo', kind: 'web', nameZh: 'DuckDuckGo', nameEn: 'DuckDuckGo', domain: 'html.duckduckgo.com', url: 'https://html.duckduckgo.com/html/?q={query}', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true },
  { id: 'brave', kind: 'web', nameZh: 'Brave', nameEn: 'Brave', domain: 'search.brave.com', url: 'https://search.brave.com/search?q={query}', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true },
  { id: 'so360', kind: 'web', nameZh: '360 搜索', nameEn: '360 Search', domain: 'so.com', hintZh: '中文补充回退', hintEn: 'ZH fallback', url: 'https://www.so.com/s?q={query}', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true },
  { id: 'wechat', kind: 'web', nameZh: '搜狗微信', nameEn: 'WeChat (Sogou)', domain: 'weixin.sogou.com', hintZh: '微信公众号文章', hintEn: 'WeChat articles', url: 'https://weixin.sogou.com/weixin?type=2&query={query}', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true },
  { id: 'zhihu', kind: 'web', nameZh: '知乎', nameEn: 'Zhihu', domain: 'zhihu.com', hintZh: '知乎问答与专栏', hintEn: 'Zhihu Q&A', url: 'https://www.zhihu.com/search?q={query}&type=content', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true },
  { id: 'toutiao', kind: 'web', nameZh: '今日头条', nameEn: 'Toutiao', domain: 'so.toutiao.com', hintZh: '今日头条资讯', hintEn: 'News', url: 'https://so.toutiao.com/search?keyword={query}', badgeZh: '免 Key', badgeEn: 'No Key', enabled: true },
  { id: 'tavily', kind: 'api', nameZh: 'Tavily AI Search', nameEn: 'Tavily AI Search', domain: 'api.tavily.com', hintZh: 'AI 摘要与高质量网页检索（需 API Key）', hintEn: 'AI web search with summary (API Key)', badgeZh: 'API', badgeEn: 'API', enabled: false },
  { id: 'perplexity', kind: 'api', nameZh: 'Perplexity Sonar', nameEn: 'Perplexity Sonar', domain: 'api.perplexity.ai', hintZh: '深度综述检索（需 API Key）', hintEn: 'Deep synthesis search (API Key)', badgeZh: 'API', badgeEn: 'API', enabled: false },
  { id: 'brave_api', kind: 'api', nameZh: 'Brave Search API', nameEn: 'Brave Search API', domain: 'api.search.brave.com', hintZh: '官方 API 检索（需 API Key）', hintEn: 'Official API search (API Key)', badgeZh: 'API', badgeEn: 'API', enabled: false },
  { id: 'searxng', kind: 'searxng', nameZh: 'SearXNG', nameEn: 'SearXNG', domain: 'http://127.0.0.1:8080', hintZh: '本地或自建元搜索引擎', hintEn: 'Self-hosted meta search', badgeZh: '自托管', badgeEn: 'Self-Hosted', enabled: false },
  { id: 'mcp_search', kind: 'mcp', nameZh: 'MCP 搜索工具', nameEn: 'MCP Search Tool', domain: 'mcp://enabled-servers', hintZh: '复用已挂载的 MCP 搜索服务', hintEn: 'Reuse mounted MCP search servers', badgeZh: 'MCP', badgeEn: 'MCP', enabled: false },
];

export const PLAYBACK_RATES = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0, 2.5, 3.0, 4.0] as const;

export const SLASH_COMMANDS = [
  { cmd: '/summarize', sfIcon: 'list.bullet.rectangle', labelZh: '总结要点', labelEn: 'Summarize', body: '请基于提供的原文与画面内容，提炼核心要点与关键结论，使用清晰的条列结构输出。' },
  { cmd: '/explain-code', sfIcon: 'chevron.left.forwardslash.chevron.right', labelZh: '解释代码', labelEn: 'Explain Code', body: '请逐段解释这段代码的核心逻辑、关键数据结构、潜在边界问题与可优化建议。' },
  { cmd: '/diagnose-error', sfIcon: 'stethoscope', labelZh: '诊断报错', labelEn: 'Diagnose Error', body: '请分析当前报错信息或异常现象的根本原因，按优先级给出排查步骤与可直接执行的修复方案。' },
  { cmd: '/extract-table', sfIcon: 'tablecells', labelZh: '提取表格', labelEn: 'Extract Table', body: '请将内容中的结构化字段、指标或对比信息准确提取为规范的 Markdown 表格。' },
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
