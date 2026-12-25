(function () {
  'use strict';

  const THEMES = [
    {
      id: 'apple_monochrome',
      isGlass: false,
      isDark: false,
      swatch: '#1D1D1F',
      name: { zh: '苹果极简黑白灰', en: 'Apple Monochrome' },
      tag: { zh: '纯色', en: 'Solid' },
      sub: { zh: '无彩画廊风 · 墨炭灵焰', en: 'Gallery Mono · Graphite' },
      summary: {
        zh: '极净无彩色画廊风，视线完全聚焦内容本身。',
        en: 'Pure monochrome gallery canvas that keeps full focus on your content.'
      },
      mini: { bg: '#F5F5F7', bar: '#FFFFFF', accent: '#1D1D1F', tagBg: '#EBEBEF', tagFg: '#1D1D1F' },
      iconSpec: {
        isDark: false,
        bgStops: ['#FFFFFF', '#FAFAFC', '#F1F2F6'],
        outerFlame: ['#3A3B42', '#1F2024', '#0E0F12'],
        innerFlame: ['#B8BCC6', '#7A7F8C'],
        frameStroke: '#1D1D1F',
        rimColor: 'rgba(29,29,31,0.12)',
        rimWidth: 1.25
      }
    },
    {
      id: 'citrus_frost',
      isGlass: false,
      isDark: false,
      swatch: '#EA580C',
      name: { zh: '柑橘冰霜', en: 'Citrus Frost' },
      tag: { zh: '纯色', en: 'Solid' },
      sub: { zh: '浅杏活力橙 · 柑橘灵焰', en: 'Warm Citrus · Flame' },
      summary: {
        zh: '浅杏底托搭配焦糖活力橙，温和明快不刺眼。',
        en: 'Warm apricot canvas paired with crisp caramel citrus accents.'
      },
      mini: { bg: '#F5F5F3', bar: '#FFFFFF', accent: '#EA580C', tagBg: '#FDECE2', tagFg: '#C2410C' },
      iconSpec: {
        isDark: false,
        bgStops: ['#FFFFFF', '#FFFDFB', '#FFF5EE'],
        outerFlame: ['#FF7B29', '#FF4D14', '#E02805'],
        innerFlame: ['#FFBE7B', '#FF8E47'],
        frameStroke: '#FF5A1F',
        rimColor: 'rgba(234,88,12,0.14)',
        rimWidth: 1.25
      }
    },
    {
      id: 'liquid_crystal',
      isGlass: true,
      isDark: true,
      swatch: '#38BDF8',
      name: { zh: '液态冰晶玻璃', en: 'Liquid Crystal' },
      tag: { zh: '液态玻璃', en: 'Liquid' },
      sub: { zh: '烟雾折射亮边 · 冰晶灵焰', en: 'Refractive Rim · Crystal' },
      summary: {
        zh: '中性烟雾厚玻璃与折射亮边，纯毛玻璃配亮白字兼顾全天候通透可读。',
        en: 'Neutral smoky crystal glass with refractive bevel rims and crisp luminous ink.'
      },
      mini: {
        bg: 'linear-gradient(135deg,#6B8D87,#26302D)',
        bar: 'rgba(255,255,255,0.18)',
        accent: '#38BDF8',
        tagBg: 'rgba(255,255,255,0.22)',
        tagFg: '#FFFFFF'
      },
      iconSpec: {
        isDark: true,
        bgStops: ['#6B8D87', '#334E53', '#192B32'],
        outerFlame: ['#67E8F9', '#0EA5E9', '#0369A1'],
        innerFlame: ['#BAE6FD', '#38BDF8'],
        frameStroke: '#E0F2FE',
        rimColor: 'transparent',
        rimWidth: 0
      }
    },
    {
      id: 'mist_frosted',
      isGlass: true,
      isDark: false,
      swatch: '#0A84FF',
      name: { zh: '云雾亮玻璃', en: 'Mist Frosted' },
      tag: { zh: '毛玻璃', en: 'Frosted' },
      sub: { zh: '瓷雾亮底 · 冰川蓝', en: 'Porcelain Mist · Blue' },
      summary: {
        zh: '清透瓷雾亮面毛玻璃，保留柔和桌面环境光透出感与冷冽高对比文字。',
        en: 'Airy porcelain frosted glass with soft ambient depth and sharp ink contrast.'
      },
      mini: {
        bg: 'linear-gradient(135deg,#E2EEF8,#F5F9FC)',
        bar: 'rgba(255,255,255,0.85)',
        accent: '#0A84FF',
        tagBg: 'rgba(10,132,255,0.14)',
        tagFg: '#0066CC'
      },
      iconSpec: {
        isDark: false,
        bgStops: ['#FFFFFF', '#F5FAFF', '#E6F2FF'],
        outerFlame: ['#47AEFF', '#0A84FF', '#0056CC'],
        innerFlame: ['#C2E6FF', '#73C2FF'],
        frameStroke: '#0A84FF',
        rimColor: 'rgba(10,132,255,0.16)',
        rimWidth: 1.3
      }
    },
    {
      id: 'obsidian_smoked',
      isGlass: true,
      isDark: true,
      swatch: '#0F172A',
      name: { zh: '深邃烟熏玻璃', en: 'Obsidian Smoked' },
      tag: { zh: '暗玻璃', en: 'Smoked' },
      sub: { zh: '曜石暗透 · 夜间护眼', en: 'Smoked Dark · Night' },
      summary: {
        zh: '深空曜石暗透毛玻璃与极光天蓝强调色，适配深色壁纸与夜间沉浸办公。',
        en: 'Deep obsidian smoked glass with sky-blue highlights built for dark setups.'
      },
      mini: {
        bg: 'linear-gradient(135deg,#222F44,#0F131B)',
        bar: 'rgba(255,255,255,0.12)',
        accent: '#38BDF8',
        tagBg: 'rgba(56,189,248,0.20)',
        tagFg: '#7DD3FC'
      },
      iconSpec: {
        isDark: true,
        bgStops: ['#222F44', '#121A27', '#090D15'],
        outerFlame: ['#60D5FA', '#0EA5E9', '#0369A1'],
        innerFlame: ['#BAE6FD', '#38BDF8'],
        frameStroke: '#7DD3FC',
        rimColor: 'rgba(125,211,252,0.30)',
        rimWidth: 1.4
      }
    },
    {
      id: 'sakura_mist',
      isGlass: true,
      isDark: false,
      swatch: '#F28BB0',
      name: { zh: '樱雾粉玻璃', en: 'Sakura Mist' },
      tag: { zh: '粉玻璃', en: 'Sakura' },
      sub: { zh: '清透淡樱 · 亮面毛玻璃', en: 'Airy Sakura · Frosted' },
      summary: {
        zh: '清透明亮的淡樱粉毛玻璃，保留轻盈桌面环境光透出与清晰阅读体验。',
        en: 'Luminous sakura-pink frosted glass balancing airy warmth with crisp legibility.'
      },
      mini: {
        bg: 'linear-gradient(135deg,#FFE6F0,#FFF6FA)',
        bar: 'rgba(255,255,255,0.78)',
        accent: '#E86B9A',
        tagBg: 'rgba(242,139,176,0.24)',
        tagFg: '#B92A62'
      },
      iconSpec: {
        isDark: false,
        bgStops: ['#FFFFFF', '#FFF6FA', '#FFE6F0'],
        outerFlame: ['#FB98BE', '#EA5B93', '#C42E68'],
        innerFlame: ['#FFE0EC', '#FBA8C8'],
        frameStroke: '#EA5B93',
        rimColor: 'rgba(232,106,152,0.20)',
        rimWidth: 1.35
      }
    }
  ];

  const LOGOS = [
    {
      id: 's_flow_flame',
      name: { zh: '灵流 S 焰', en: 'S-Flow Flame' },
      sub: { zh: '焰心 S 光丝 · 菜单栏镂空 S 焰', en: 'Tapered S-wisp · S-cutout bar icon' }
    },
    {
      id: 'capture_flame',
      name: { zh: '取景灵焰', en: 'Capture Flame' },
      sub: { zh: '对角取景灵焰 · 菜单栏纯净火焰', en: 'Framed flame · Pure flame bar icon' }
    }
  ];

  const WALLPAPERS = [
    {
      id: 'alpine',
      label: { zh: '暮色山谷', en: 'Alpine Dusk' },
      css: 'radial-gradient(circle at 20% 20%, #38bdf8 0%, transparent 45%), radial-gradient(circle at 80% 30%, #f472b6 0%, transparent 48%), linear-gradient(135deg, #1e293b 0%, #334155 50%, #0f172a 100%)'
    },
    {
      id: 'porcelain',
      label: { zh: '清晨浅光', en: 'Morning Light' },
      css: 'radial-gradient(circle at 18% 25%, #93c5fd 0%, transparent 50%), radial-gradient(circle at 85% 75%, #fbcfe8 0%, transparent 52%), linear-gradient(135deg, #f8fafc 0%, #e2e8f0 100%)'
    },
    {
      id: 'aurora',
      label: { zh: '极光深夜', en: 'Midnight Aurora' },
      css: 'radial-gradient(circle at 25% 80%, #10b981 0%, transparent 50%), radial-gradient(circle at 78% 22%, #6366f1 0%, transparent 48%), linear-gradient(135deg, #020617 0%, #0f172a 100%)'
    },
    {
      id: 'sakura',
      label: { zh: '樱雾暖阳', en: 'Sakura Glow' },
      css: 'radial-gradient(circle at 22% 24%, #fda4af 0%, transparent 48%), radial-gradient(circle at 82% 72%, #fed7aa 0%, transparent 52%), linear-gradient(135deg, #fff1f2 0%, #fce7f3 100%)'
    }
  ];

  /**
   * Renders ScreenMind's exact 64x64 vector logo directly from BrandIcons.swift Bezier coordinates.
   */
  function renderBrandIconSVG(themeId, logoStyle, uid) {
    const theme = THEMES.find((t) => t.id === themeId) || THEMES[3];
    const spec = theme.iconSpec;
    const id = uid || `${themeId}-${logoStyle}-${Math.random().toString(36).slice(2, 7)}`;

    const outerFlamePath =
      'M33.4 9.5 C33.4 9.5 48.2 21.8 49.4 35.6 C50.3 46.2 42.6 54.6 32.0 54.6 C21.4 54.6 14.2 46.8 14.2 37.0 C14.2 30.8 16.9 25.0 20.5 21.1 C21.0 24.4 22.3 26.8 24.1 28.0 C23.6 20.2 27.6 13.8 33.4 9.5 Z';
    const innerFlamePath =
      'M32.6 25.2 C32.6 25.2 42.4 33.4 42.8 41.6 C43.1 47.9 38.4 52.2 32.1 52.2 C25.8 52.2 21.6 48.0 21.6 42.0 C21.6 35.8 26.8 29.8 32.6 25.2 Z';
    const sWispPath =
      'M36.6 23.4 C30.8 25.6 28.2 29.2 30.8 32.8 C33.4 36.2 40.2 37.2 39.8 43.2 C39.4 47.8 33.8 50.8 26.8 49.4 C31.2 47.8 33.8 45.4 33.6 42.4 C33.4 39.2 26.6 37.8 24.8 33.6 C23.0 29.2 28.2 23.6 36.6 23.4 Z';

    const markBody =
      logoStyle === 'capture_flame'
        ? `
          <g stroke="${spec.frameStroke}" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round" fill="none" opacity="${spec.isDark ? 0.72 : 0.44}">
            <path d="M10.5 23.5 L10.5 15.8 C10.5 12.87 12.87 10.5 15.8 10.5 L23.5 10.5" />
            <path d="M53.5 40.5 L53.5 48.2 C53.5 51.13 51.13 53.5 48.2 53.5 L40.5 53.5" />
          </g>
          <g transform="translate(32 32) scale(0.84) translate(-32 -32)">
            <path d="${outerFlamePath}" fill="url(#of-${id})" />
            <path d="${innerFlamePath}" fill="url(#if-${id})" />
          </g>
        `
        : `
          <path d="${outerFlamePath}" fill="url(#of-${id})" />
          <path d="${innerFlamePath}" fill="url(#if-${id})" opacity="0.68" />
          <path d="${sWispPath}" fill="#FFFFFF" opacity="0.96" />
        `;

    const rimMarkup =
      spec.rimWidth > 0
        ? `<rect x="0.85" y="0.85" width="62.3" height="62.3" rx="14.15" fill="none" stroke="${spec.rimColor}" stroke-width="${spec.rimWidth}" />`
        : '';

    return `
      <svg viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
        <defs>
          <clipPath id="clip-${id}">
            <rect x="0" y="0" width="64" height="64" rx="15" />
          </clipPath>
          <linearGradient id="bg-${id}" x1="10" y1="4" x2="54" y2="60" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stop-color="${spec.bgStops[0]}" />
            <stop offset="55%" stop-color="${spec.bgStops[1]}" />
            <stop offset="100%" stop-color="${spec.bgStops[2]}" />
          </linearGradient>
          <linearGradient id="sheen-${id}" x1="32" y1="0" x2="32" y2="26" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stop-color="#FFFFFF" stop-opacity="${spec.isDark ? 0.28 : 0.55}" />
            <stop offset="100%" stop-color="#FFFFFF" stop-opacity="0" />
          </linearGradient>
          <linearGradient id="of-${id}" x1="32" y1="9" x2="32" y2="55" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stop-color="${spec.outerFlame[0]}" />
            <stop offset="52%" stop-color="${spec.outerFlame[1]}" />
            <stop offset="100%" stop-color="${spec.outerFlame[2]}" />
          </linearGradient>
          <linearGradient id="if-${id}" x1="32" y1="24" x2="32" y2="53" gradientUnits="userSpaceOnUse">
            <stop offset="0%" stop-color="${spec.innerFlame[0]}" />
            <stop offset="100%" stop-color="${spec.innerFlame[1]}" />
          </linearGradient>
        </defs>
        <g clip-path="url(#clip-${id})">
          <rect x="0" y="0" width="64" height="64" fill="url(#bg-${id})" />
          <ellipse cx="32" cy="6" rx="34" ry="16" fill="url(#sheen-${id})" />
          ${markBody}
        </g>
        ${rimMarkup}
      </svg>
    `.trim();
  }

  const I18N = {
    zh: {
      'nav.home': '首页',
      'nav.features': '核心功能',
      'nav.themes': '主题体验',
      'nav.guide': '使用指南',
      'nav.changelog': '更新日志',
      'nav.github': 'GitHub',
      'nav.download': '下载 macOS 版',

      'hero.eyebrow': 'macOS 14+ Apple Silicon · 纯 Swift 6 原生',
      'hero.titleLine1': '所见即所捕获',
      'hero.titleLine2': '所捕获即所问答',
      'hero.subtitle':
        '常驻 macOS 菜单栏的原生效率套件。以纯 Swift 6 + SwiftUI + AppKit 打造，零 Electron 臃肿；整合截图标注与滚动长截图、离线 Vision OCR、免 Key 联网 AI Agent 与 MCP、SQLite 超级剪贴板及硬件加速录屏剪辑。',
      'hero.ctaPrimary': '下载 macOS 版',
      'hero.ctaSecondary': '快速上手',
      'hero.trust1': 'API Key 仅存 macOS Keychain',
      'hero.trust2': '无需注册账号 · 本地优先',
      'hero.trust3': '零 Electron · 原生丝滑',

      'themes.kicker': '6 套内置主题 × 2 套矢量 Logo',
      'themes.title': '从极简画廊到液态玻璃折射，随壁纸与心情实时换肤',
      'themes.desc':
        '每一套主题的色值、毛玻璃透明度与折光亮边均直接提取自 ScreenMind 客户端源码。点击任意主题卡片或下方桌面壁纸，即刻体验整站与窗口实时联动。',

      'features.kicker': '五大核心工作流闭环',
      'features.title': '少装五个工具，把屏幕捕获到 AI 回答压进一次快捷键',
      'features.desc':
        '每一个模块都原生打通：截图可直接 OCR、问 AI 或置顶贴图；剪贴板里的图片后台自动识字可搜索；录屏成片剪辑后自动入库。',

      'guide.kicker': '3 步快速上手',
      'guide.title': '开箱即用，几分钟跑通你的全键盘效率流',
      'guide.desc':
        '无需复杂配置，所有快捷键均可在「偏好设置 → 快捷键」自定义。点击任意快捷键卡片即可复制。',

      'changelog.kicker': '更新日志',
      'changelog.title': '持续打磨原生细节',
      'faq.kicker': '常见问题',
      'faq.title': '使用前你最关心的几个问题',

      'download.title': '把 ScreenMind 放进你的 macOS 菜单栏',
      'download.desc': '支持 macOS 14.0 (Sonoma) 及以上 · Apple Silicon 原生构建 · v0.1.0',
      'download.primary': '前往 GitHub Releases 下载',
      'download.secondary': '复制源码构建命令',
      'footer.copy': 'ScreenMind · 纯 Swift 6 原生 macOS 菜单栏效率套件（macOS 14.0+ Apple Silicon）'
    },
    en: {
      'nav.home': 'Home',
      'nav.features': 'Features',
      'nav.themes': 'Themes',
      'nav.guide': 'Guide',
      'nav.changelog': 'Changelog',
      'nav.github': 'GitHub',
      'nav.download': 'Download for macOS',

      'hero.eyebrow': 'macOS 14+ Apple Silicon · Pure Swift 6 Native',
      'hero.titleLine1': 'Capture What You See',
      'hero.titleLine2': 'Ask What You Capture',
      'hero.subtitle':
        'A native macOS menu-bar suite crafted in pure Swift 6, SwiftUI, and AppKit — zero Electron bloat. Unifies screenshot annotation & scrolling capture, offline Vision OCR, zero-key web-searching AI Agent & MCP, SQLite Super Clipboard, and hardware-accelerated screen recording.',
      'hero.ctaPrimary': 'Download for macOS',
      'hero.ctaSecondary': 'Quick Start',
      'hero.trust1': 'API Keys stay in macOS Keychain',
      'hero.trust2': 'No account required · Local-first',
      'hero.trust3': 'Zero Electron · Native speed',

      'themes.kicker': '6 Built-In Themes × 2 Vector Logos',
      'themes.title': 'From Monochrome Gallery to Liquid Glass Refraction',
      'themes.desc':
        'Every color token, glass translucency, and bevel rim is extracted 1:1 from the ScreenMind macOS app. Pick any theme or desktop wallpaper below to preview live adaptation across the entire page.',

      'features.kicker': 'Five Connected Native Workflows',
      'features.title': 'Replace Five Separate Utilities With One Native Shortcut Flow',
      'features.desc':
        'Every capture flows seamlessly forward: screenshots open directly in OCR, AI chat, or floating desktop pins; clipboard images run offline OCR in the background; edited recordings save straight to history.',

      'guide.kicker': 'Get Started in 3 Steps',
      'guide.title': 'Zero Friction Setup, Keyboard-First Daily Flow',
      'guide.desc':
        'Every global shortcut is customizable inside Settings → Shortcuts. Click any shortcut card below to copy it.',

      'changelog.kicker': 'Changelog',
      'changelog.title': 'Relentless Native Craft',
      'faq.kicker': 'FAQ',
      'faq.title': 'Answers Before You Install',

      'download.title': 'Put ScreenMind in Your macOS Menu Bar',
      'download.desc': 'Requires macOS 14.0 (Sonoma)+ · Apple Silicon Native · v0.1.0',
      'download.primary': 'Download from GitHub Releases',
      'download.secondary': 'Copy Build Command',
      'footer.copy': 'ScreenMind · Pure Swift 6 Native macOS Menu-Bar Suite (macOS 14.0+ Apple Silicon)'
    }
  };

  const HERO_TABS = [
    { id: 'split', label: { zh: '双栏 OCR + AI', en: 'Split OCR + AI' } },
    { id: 'menubar', label: { zh: '菜单栏控制中心', en: '312pt Menu Bar' } },
    { id: 'clipboard', label: { zh: '超级剪贴板', en: 'Super Clipboard' } },
    { id: 'studio', label: { zh: '录屏与剪辑', en: 'Recorder Studio' } }
  ];

  const FEATURE_STORIES = [
    {
      id: 'capture',
      kbd: '⇧⌘A · ⌥⌘P · ⌃⌘C',
      title: {
        zh: '截图标注、滚动长截图与桌面置顶贴图',
        en: 'Vector Annotation, Scrolling Capture & Desktop Pins'
      },
      desc: {
        zh: '智能窗口吸附一框即中；内置双层矢量标注栏、画布原地文字编辑（回车确认、双击定位光标、边缘拖拽移动）与滚轮分流调节，长网页可一键横/纵向滚动拼接并进入分割工作台。',
        en: 'Snap to any window on multi-display setups, annotate with non-destructive vector tools, stitch vertical or horizontal scrolling captures, and pin images to your desktop with instant Spacebar inline editing.'
      },
      points: {
        zh: [
          '支持矩形、椭圆、虚线箭头、圆形毛玻璃模糊、序号徽标与富文本原地编辑',
          '滚动截图自动剔除固定顶栏/滚动条，并内置长图裁剪与智能防切字分割',
          '无边框桌面贴图支持滚轮缩放、穿透模式与 Space 原地无遮罩二次标注',
          '11×11 Retina 取色放大镜，一键复制 HEX / RGB 色值'
        ],
        en: [
          'Vector shapes, dashed arrows, circular frosted blur, step counters, and rich inline text',
          'Scrolling stitcher skips sticky headers/scrollbars with smart non-slicing image splitting',
          'Borderless floating pins with scroll zoom, click-through, and Spacebar re-annotation',
          '11×11 Retina color loupe copying HEX / RGB values in one keystroke'
        ]
      }
    },
    {
      id: 'ocr_ai',
      kbd: '⇧⌘O · ⌥⌘A',
      title: {
        zh: '离线 Vision OCR、双栏翻译与多模态 AI Agent',
        en: 'Offline Vision OCR, Split Translation & Multimodal AI Agent'
      },
      desc: {
        zh: '截图松手即由 Apple Vision 100% 离线高速识字，复杂公式表格可一键切换视觉模型增强。右侧原生集成多模态 AI 问答：免 API Key 多引擎联网搜索、MCP 协议与斜杠指令全部就绪。',
        en: 'Instant 100% offline Apple Vision OCR paired 1:1 with a streaming multimodal AI workbench — complete with built-in zero-key multi-engine web search, MCP tools, OAuth 2.1, slash commands, and voice input.'
      },
      points: {
        zh: [
          '自带 OpenAI / Claude / Gemini / Ollama 兼容网关，支持 / 斜杠指令与一键换模型重答',
          '内置 9 大免 Key 搜索引擎自动回退，也支持统一混排 Tavily / SearXNG / 自定义引擎',
          '完整 MCP 协议（streamable-http / sse / stdio），支持浏览器 OAuth 2.1 与写入内嵌确认',
          '⌥⌘A 抓当前活动窗口悬浮快问，支持无损展开至双栏继续追问'
        ],
        en: [
          'OpenAI, Claude, Gemini & Ollama compatible with / slash commands and one-click model switch retry',
          '9 built-in zero-key search engines with auto-fallback, unified alongside Tavily / SearXNG / custom engines',
          'Native MCP client (streamable-http, sse, stdio) with browser OAuth 2.1 and inline write-tool approval',
          '⌥⌘A captures the frontmost window into a compact floating AI card with lossless handoff to split view'
        ]
      }
    },
    {
      id: 'clipboard',
      kbd: '⇧⌘V',
      title: {
        zh: '超级剪贴板记忆：SQLite FTS5 秒搜与图内文字检索',
        en: 'Super Clipboard Memory: SQLite FTS5 & Background Image OCR'
      },
      desc: {
        zh: '480pt 列表与 960pt 双栏详情一键平滑展开，本地 SQLite FTS5 毫秒级检索文字、代码、链接与文件。截图入库后后台自动离线 OCR，搜图片里的字像搜文本一样快。',
        en: 'Toggle seamlessly between a compact 480pt list and a 960pt split detail inspector. Every captured image runs background offline Vision OCR so you can search screenshots by the words inside them.'
      },
      points: {
        zh: [
          '单击剪贴板条目直接粘贴至原输入框光标处，不抢焦点、零多余步骤',
          '支持「按加入时间」与「按最近点击」双排序切换，高频内容一键置顶',
          '自动屏蔽 1Password、钥匙串与自定义隐私应用，敏感密码绝不入库',
          '右键直接下载导出本地文件，或批量多选直接送入 AI 对比总结'
        ],
        en: [
          'Single-click direct paste into your active cursor without stealing focus',
          'Switch between Added Time and Recently Used sorting, with one-click pinning',
          'Built-in Privacy Guard skips 1Password, Keychain, and your custom app blacklist',
          'Right-click to save locally or multi-select clips to send straight into AI chat'
        ]
      }
    },
    {
      id: 'recorder',
      kbd: '⇧⌘R',
      title: {
        zh: '屏幕录制、实时圈注与多段无损剪辑导出',
        en: 'Screen Recording, Live Markup & Multi-Segment Trim Studio'
      },
      desc: {
        zh: '基于 macOS 原生 ScreenCaptureKit 免虚拟声卡录制系统内录与麦克风，录制中可直接在画面上画笔圈注。录完立即进入剪辑台，多段切分剔除卡顿，硬件加速导出 MP4 / HEVC / MOV / GIF。',
        en: 'Capture system audio and microphone natively via ScreenCaptureKit with live on-screen markup. Trim pauses non-destructively across multiple segments, beautify frames, and export with VideoToolbox.'
      },
      points: {
        zh: [
          '支持自由选区、智能窗口吸附与 16:9 / 4:3 等多比例预设，红框与 HUD 自动不入画',
          '时间轴按 S 键无损切分、一键剔除冗余片段，支持 9 档播放倍速与单帧抓图',
          '4 档圆角渐变画框美化 + 0–48px 留白，轻松产出质感产品演示视频',
          'VideoToolbox 硬件加速 MP4 / HEVC / MOV 与帧差去重轻量 GIF 导出'
        ],
        en: [
          'Free region, window snap, and aspect presets with red frame and HUD excluded from capture',
          'Press S to split segments non-destructively, exclude pauses, adjust 9 speeds, or grab still frames',
          '4 frame beautification styles with customizable corner radius and 0–48px padding',
          'Hardware-accelerated VideoToolbox MP4 / HEVC / MOV and frame-deduplicated GIF export'
        ]
      }
    }
  ];

  const PRIVACY_CARDS = [
    {
      icon: 'cpu',
      title: { zh: '纯 Swift 6 原生引擎', en: 'Pure Swift 6 Native' },
      desc: {
        zh: '零 Electron、零 Chromium 内存黑洞，直接调用 ScreenCaptureKit、Vision 与 VideoToolbox。',
        en: 'Zero Electron or Chromium overhead — direct ScreenCaptureKit, Vision, and VideoToolbox acceleration.'
      }
    },
    {
      icon: 'key',
      title: { zh: 'Keychain 独占密钥托管', en: 'macOS Keychain Only' },
      desc: {
        zh: '所有大模型 API Key 与 MCP 凭据 100% 仅存系统钥匙串，绝不写入配置文件或日志。',
        en: 'All LLM API keys and MCP tokens live exclusively in macOS Keychain — never plain files or logs.'
      }
    },
    {
      icon: 'wifi-off',
      title: { zh: '100% 本地离线存储与 OCR', en: 'Offline Storage & Vision OCR' },
      desc: {
        zh: 'Apple Vision 本地识字与 SQLite FTS5 本地记忆库，断网照样流畅识字、贴图与搜剪贴板。',
        en: 'Offline Apple Vision OCR and local SQLite FTS5 keep OCR, pins, and clipboard search working offline.'
      }
    },
    {
      icon: 'shield',
      title: { zh: '零账号绑定 · BYOK', en: 'Zero Account · BYOK' },
      desc: {
        zh: '无需注册登录，无数据遥测上传；自带任意 OpenAI / Claude / Gemini / 本地 Ollama 模型即用。',
        en: 'No sign-up, no telemetry. Bring your own OpenAI, Claude, Gemini, or local Ollama endpoint.'
      }
    }
  ];

  const QUICK_STEPS = [
    {
      num: '1',
      title: { zh: '安装并授予系统权限', en: 'Install & Grant Permissions' },
      desc: {
        zh: '下载 DMG 拖入「应用程序」启动。首次截图/录屏时在「系统设置 → 屏幕录制」勾选 ScreenMind（自动直贴可按需开启辅助功能）。',
        en: 'Drag ScreenMind to Applications and launch. Grant Screen Recording permission on first capture (Accessibility is optional for one-click auto-paste).'
      }
    },
    {
      num: '2',
      title: { zh: '填入你的大模型 Key（或连本地 Ollama）', en: 'Add Your AI Key (or Local Ollama)' },
      desc: {
        zh: '打开「偏好设置 → 大模型」，填入 OpenAI / Claude / Gemini / 兼容中转 Key 或本机 Ollama 地址，密钥自动安全存入 macOS Keychain；联网搜索免 Key 开箱即用。',
        en: 'Open Settings → AI Models to connect OpenAI, Claude, Gemini, any compatible proxy, or local Ollama. Built-in multi-engine web search works with zero keys.'
      }
    },
    {
      num: '3',
      title: { zh: '用一组顺手的快捷键串联全部工作流', en: 'Run Your Full Flow From the Keyboard' },
      desc: {
        zh: '⇧⌘A 截图/滚动长截图，⇧⌘O 离线 OCR + 双栏 AI 问答，⌥⌘A 抓当前窗口快问，⇧⌘V 呼出超级剪贴板，⇧⌘R 一键录屏剪辑。',
        en: 'Press ⇧⌘A to capture or scroll-stitch, ⇧⌘O for OCR + AI split chat, ⌥⌘A for active window AI, ⇧⌘V for Super Clipboard, and ⇧⌘R to record & trim.'
      }
    }
  ];

  const SHORTCUT_CATEGORIES = [
    { id: 'all', label: { zh: '全部', en: 'All' } },
    { id: 'capture', label: { zh: '截图与贴图', en: 'Capture & Pin' } },
    { id: 'ai', label: { zh: 'OCR 与 AI', en: 'OCR & AI' } },
    { id: 'clipboard', label: { zh: '剪贴板', en: 'Clipboard' } },
    { id: 'recorder', label: { zh: '录屏与通用', en: 'Recorder & General' } }
  ];

  const SHORTCUTS = [
    { cat: 'capture', kbd: '⇧⌘A', label: { zh: '区域 / 窗口截图与标注', en: 'Area / Window Capture' }, sub: { zh: '含滚动长截图入口', en: 'Includes scrolling capture' } },
    { cat: 'capture', kbd: '⌥⌘P', label: { zh: '截图并立即桌面贴图', en: 'Capture & Pin to Desktop' }, sub: { zh: '置顶无边框贴图', en: 'Floating borderless pin' } },
    { cat: 'capture', kbd: '⌃⌘C', label: { zh: '全屏放大镜取色', en: 'Color Picker Loupe' }, sub: { zh: '11×11 像素复制 HEX/RGB', en: 'Copy HEX / RGB' } },
    { cat: 'capture', kbd: 'Space', label: { zh: '贴图原地无遮罩二次编辑', en: 'Inline Edit Pinned Image' }, sub: { zh: '选中桌面贴图时触发', en: 'When a pin is focused' } },
    { cat: 'ai', kbd: '⇧⌘O', label: { zh: '截图识字 → 双栏 OCR / AI', en: 'Capture → Split OCR / AI' }, sub: { zh: '离线 Vision OCR + 翻译/问答', en: 'Offline OCR + Chat/Translate' } },
    { cat: 'ai', kbd: '⌥⌘A', label: { zh: '抓当前活动窗口问 AI', en: 'Ask AI About Active Window' }, sub: { zh: '悬浮快问，可展开双栏', en: 'Floating card, expandable' } },
    { cat: 'ai', kbd: '/', label: { zh: 'AI 输入框唤起斜杠指令', en: 'Slash Command Menu' }, sub: { zh: '支持自定义快捷指令', en: 'Built-in & custom prompts' } },
    { cat: 'ai', kbd: '⌘V', label: { zh: '直接粘贴图片进入 AI 对话', en: 'Paste Image Into AI Chat' }, sub: { zh: '点击芯片可放大预览', en: 'Click chip to zoom preview' } },
    { cat: 'clipboard', kbd: '⇧⌘V', label: { zh: '呼出超级剪贴板', en: 'Open Super Clipboard' }, sub: { zh: 'FTS5 秒搜 + 图内 OCR 检索', en: 'FTS5 + Image OCR search' } },
    { cat: 'clipboard', kbd: '⌘I', label: { zh: '展开 / 收起剪贴板详情栏', en: 'Toggle Detail Inspector' }, sub: { zh: '480pt ↔ 960pt 无缝切换', en: '480pt ↔ 960pt smooth resize' } },
    { cat: 'recorder', kbd: '⇧⌘R', label: { zh: '区域 / 窗口屏幕录制', en: 'Start Screen Recording' }, sub: { zh: '录完进入多段剪辑导出台', en: 'Opens trim & export studio' } },
    { cat: 'recorder', kbd: 'S', label: { zh: '录屏时间轴切分片段', en: 'Split Timeline Segment' }, sub: { zh: '剪辑台内无损切分与剔除', en: 'Non-destructive trim cut' } }
  ];

  const CHANGELOG = [
    {
      ver: 'v0.1.0 · AI & Search',
      date: '2026-12',
      title: { zh: 'AI 对话体验跃升 & 零 API Key 9 引擎原生联网搜索', en: 'AI UX Upgrade & Zero-Key 9-Engine Native Web Search' },
      desc: {
        zh: '新增斜杠 `/` 指令、拖拽文件/图片直入、智能滚底、思考过程计时、表格一键复制 TSV、会话角色切换、内嵌 MCP 写入确认，以及基于原生 WebKit 的 9 引擎免 Key 联网搜索与统一排序管理。',
        en: 'Added / slash commands, file drag-drop, smart auto-scroll, live reasoning timer, TSV table copy, session personas, inline MCP approval, and native WebKit 9-engine zero-key web search.'
      }
    },
    {
      ver: 'v0.1.0 · MCP v2',
      date: '2026-12',
      title: { zh: '完整 MCP 协议接入与浏览器 OAuth 2.1 授权', en: 'Full MCP Protocol & Browser OAuth 2.1 Auth' },
      desc: {
        zh: '支持 streamable-http / sse / stdio 三协议、两步式 JSON 预览导入、单工具开关、跨服务器工具搜索与原生本地回调 OAuth 2.1 + PKCE 登录授权。',
        en: 'Full streamable-http, sse, and stdio support with two-step JSON import preview, per-tool toggles, cross-server tool search, and native OAuth 2.1 + PKCE browser login.'
      }
    },
    {
      ver: 'v0.1.0 · Scroll & Studio',
      date: '2026-12',
      title: { zh: '横/纵向滚动长截图、图像分割与 6 套玻璃主题打磨', en: 'Scrolling Capture, Image Splitter & 6-Theme Polish' },
      desc: {
        zh: '上线智能去重滚动拼接引擎、长图编辑与智能防切字分割工作台、全应用 10pt 紧凑弹窗、单杠细滑滚动条、以及 6 套内置主题 × 2 套矢量灵焰 Logo。',
        en: 'Shipped smart scrolling stitcher, long-image edit & split studio, unified 10pt compact popovers, slim single-bar scrollbars, and 6 built-in themes × 2 vector logos.'
      }
    },
    {
      ver: 'v0.1.0 · Foundation',
      date: '2026-12',
      title: { zh: '五大核心原生引擎全链路闭环', en: 'All Five Core Native Engines Complete' },
      desc: {
        zh: '纯 Swift 6 完成 CaptureEngine、OCREngine、ClipboardEngine、AIEngine 与 RecorderEngine 模块化架构及 210+ Swift Testing 自动化回归测试。',
        en: 'Completed modular Swift 6 architecture across Capture, OCR, Clipboard, AI, and Recorder engines backed by 210+ Swift Testing automated tests.'
      }
    }
  ];

  const FAQS = [
    {
      q: { zh: 'ScreenMind 需要付费订阅或注册账号吗？', en: 'Does ScreenMind require an account or subscription?' },
      a: {
        zh: '完全不需要注册账号。截图、标注、滚动长截图、贴图、离线 Apple Vision OCR、SQLite 超级剪贴板与屏幕录制全部 100% 本地免费运行；AI 问答采用 BYOK 模式，填入你自己的模型 API Key 或连接本机 Ollama 即可。',
        en: 'No account needed. Capture, annotation, scrolling stitch, pins, offline Vision OCR, SQLite Super Clipboard, and screen recording all run 100% locally. AI chat is BYOK — use your own API key or local Ollama.'
      }
    },
    {
      q: { zh: '我的 API Key 和剪贴板隐私安全吗？', en: 'How are my API keys and clipboard privacy protected?' },
      a: {
        zh: '所有大模型 API Key 与 MCP 令牌 100% 仅保存在 macOS 系统钥匙串（Keychain）中，绝不写入配置文件或日志。超级剪贴板内置隐私保护，会自动跳过 1Password、系统钥匙串及你指定的隐私应用，且所有数据仅保存在本地 SQLite。',
        en: 'Every LLM API key and MCP secret is stored strictly inside macOS Keychain — never plain text or logs. Super Clipboard automatically ignores 1Password, Keychain, and your custom privacy blacklist, keeping everything local in SQLite.'
      }
    },
    {
      q: { zh: 'AI 联网搜索必须配置 Tavily 等收费 API 吗？', en: 'Do I need a paid Tavily key for AI Web Search?' },
      a: {
        zh: '不需要。ScreenMind 内置基于 macOS 原生 WebKit 的零 API Key 多引擎联网搜索（默认支持 Bing / Google / 百度 / DuckDuckGo 等自动回退与中文垂直路由），开箱即用；如果你已有 Tavily / Perplexity / SearXNG / MCP，也可以在同一列表中自由排优启用。',
        en: 'No. ScreenMind ships with a native WebKit zero-key multi-engine search runner (Bing, Google, Baidu, DuckDuckGo with automatic fallback) out of the box. You can also enable and prioritize Tavily, Perplexity, SearXNG, or MCP in the exact same list.'
      }
    },
    {
      q: { zh: '支持哪些 macOS 版本与芯片？', en: 'Which macOS versions and Macs are supported?' },
      a: {
        zh: '专为 macOS 14.0 (Sonoma) 及以上版本的 Apple Silicon（M1 / M2 / M3 / M4 系列）原生编译优化，充分利用系统 Vision 神经网络引擎与 VideoToolbox 硬件编码。',
        en: 'Built natively for macOS 14.0 (Sonoma) and newer on Apple Silicon (M1 / M2 / M3 / M4), taking full advantage of Apple Vision Neural Engine and VideoToolbox hardware encoding.'
      }
    },
    {
      q: { zh: '如何在本机从源码直接构建运行？', en: 'How can I build and run ScreenMind from source?' },
      a: {
        zh: '只需安装 macOS Command Line Tools（无需完整 Xcode.app），克隆仓库后运行 `./scripts/run.sh` 即可自动编译、签名组装 `.app` 并启动菜单栏应用。',
        en: 'With macOS Command Line Tools installed (no full Xcode.app required), clone the repo and run `./scripts/run.sh` to compile, bundle, sign, and launch ScreenMind.'
      }
    }
  ];

  window.ScreenMindSiteData = {
    THEMES,
    LOGOS,
    WALLPAPERS,
    I18N,
    HERO_TABS,
    FEATURE_STORIES,
    PRIVACY_CARDS,
    QUICK_STEPS,
    SHORTCUT_CATEGORIES,
    SHORTCUTS,
    CHANGELOG,
    FAQS,
    renderBrandIconSVG
  };
})();
