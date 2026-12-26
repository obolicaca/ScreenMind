(function () {
  'use strict';

  const SITE = window.ScreenMindSite;

  const RELEASES = [
    {
      version: 'v0.6.0',
      date: '2026-12-25',
      titleZh: 'AI 体验系统升级、免 Key 9 引擎联网搜索与程序坞主题联动',
      titleEn: 'AI UX Upgrade, Zero-Key 9-Engine Web Search & Theme-Synced Dock Icons',
      summaryZh: '全面打磨双栏与悬浮 AI 的日常输入、阅读与检索体验，内置免 API Key 自动回退联网搜索，并补齐各主窗口最小化至 Dock 恢复能力。',
      summaryEn: 'A major upgrade to AI chat ergonomics, built-in 9-engine zero-key web search with auto-fallback, and full Dock minimize/restore with live theme-synced icons.',
      shot: './assets/screenshots/ocr-ai-split.png',
      shotCapZh: '升级后的双栏 OCR + AI 问答工作台（更清爽的输入框与原生 Agent 联网/MCP 能力）',
      shotCapEn: 'Upgraded Split OCR & AI Workbench with streamlined composer, web search & MCP',
      items: [
        { type: 'add', zh: '内置免 API Key 9 引擎统一联网搜索（Bing / Brave / Google / DuckDuckGo / 百度 + 360 / 搜狗微信 / 知乎 / 今日头条），支持自动回退、中文意图路由与单一列表拖拽排序', en: 'Added zero-API-key 9-engine web search (Bing, Brave, Google, DuckDuckGo, Baidu + 4 Chinese vertical engines) with auto-fallback and unified drag-to-reorder settings' },
        { type: 'add', zh: 'AI 输入框新增 / 斜杠指令菜单、拖拽图片与代码/文档文件、用户消息编辑重发、AI 回复一键换模型重答、思考过程计时折叠与 Markdown 表格一键复制', en: 'Added / slash command menu, drag-and-drop image/file composer, edit-and-resend, re-answer with another model, reasoning timer, and one-click Markdown table copy' },
        { type: 'add', zh: '双栏 OCR、超级剪贴板与抓当前窗口 AI 全面支持最小化至程序坞（Dock）并一键恢复原窗口，Dock 图标遵循 Apple HIG 规范并与 6 套主题实时联动', en: 'Enabled minimize-to-Dock and exact restore for Split OCR, Super Clipboard, and Active Window AI with HIG-scaled live theme-synced Dock icons' },
        { type: 'imp', zh: '移除 AI 输入框上方常驻附件芯片，改为由 Agent 根据问题相关性智能判断画面上下文，输入框更清爽', en: 'Removed permanent screenshot/OCR chips above the composer so the Agent intelligently decides context relevance' },
        { type: 'imp', zh: '超级剪贴板全屏最大化时自动铺满可用宽度；所有设置页开关统一为 38×22 主题胶囊控件', en: 'Super Clipboard now fills full available width on maximize; unified all settings switches to 38×22 themed capsule toggles' },
        { type: 'fix', zh: '新增 Qwen3 XML/JSON 内联 tool_call 兼容解析，修复部分兼容接口工具调用返回原文的问题；去掉液态冰晶主题图标外圈白边', en: 'Added Qwen3 inline XML/JSON tool_call fallback parser and removed the white outer rim on the Liquid Crystal icon' }
      ]
    },
    {
      version: 'v0.5.0',
      date: '2026-12-23',
      titleZh: 'MCP 扩展引擎重构与浏览器 OAuth 2.1 认证闭环',
      titleEn: 'MCP Extension Engine Overhaul & Browser OAuth 2.1 Auth',
      summaryZh: '重构「偏好设置 → MCP 扩展」与底层多协议客户端，完整支持浏览器 OAuth 登录、两步式 JSON 导入、单工具开关与对话内嵌写入确认。',
      summaryEn: 'Rebuilt MCP settings and native protocol transports with browser OAuth 2.1 PKCE, two-step JSON import, per-tool toggles, and inline write approvals.',
      items: [
        { type: 'add', zh: '补齐 SSE（Legacy HTTP + SSE）传输协议，与 Streamable HTTP、STDIO 共同构成完整三协议支持', en: 'Added SSE transport alongside Streamable HTTP and STDIO for complete MCP protocol coverage' },
        { type: 'add', zh: '支持标准 MCP 浏览器 OAuth 2.1 + PKCE 身份验证（自动发现元数据、本地 NWListener 回调监听、令牌仅存 Keychain 并支持自动续期）', en: 'Added native browser OAuth 2.1 + PKCE authentication using NWListener loopback callbacks and Keychain-only token storage' },
        { type: 'add', zh: '新增两步式「导入 JSON」预览确认、跨服务器工具搜索与单工具级启停开关，聊天流内支持内嵌写入类工具确认卡片', en: 'Added two-step JSON import preview, cross-server tool search, per-tool toggles, and inline mutating tool approval cards' },
        { type: 'imp', zh: '自动补全 macOS .app 启动 STDIO 子进程时的 PATH（Homebrew / nvm / volta），统一 MCP 设置页字体与全局单杠细滑滚动条拖拽灵敏度', en: 'Auto-augmented PATH for bundled STDIO subprocesses and improved slim scrollbar drag hit-testing across the app' }
      ]
    },
    {
      version: 'v0.4.0',
      date: '2026-12-21',
      titleZh: '滚动长截图拼接、画布原地富文本标注与剪贴板单击直贴',
      titleEn: 'Scrolling Capture Stitching, Inline Canvas Text & Click-to-Paste Clipboard',
      summaryZh: '打通横/纵向滚动长截图与长图编辑工作台，全面统一全应用画布文字编辑与滚轮交互，并升级超级剪贴板单击直接输入体验。',
      summaryEn: 'Introduced vertical/horizontal scrolling capture and Long Image Studio, unified inline text editing and scroll-wheel routing, and upgraded Super Clipboard to click-to-paste.',
      shot: './assets/screenshots/super-clipboard.jpg',
      shotCapZh: '超级剪贴板支持单击直接输入到原光标处，并提供「加入时间 / 最近使用」双排序切换',
      shotCapEn: 'Super Clipboard click-to-paste without stealing focus plus Added Time / Recently Used sorting',
      items: [
        { type: 'add', zh: '新增横/纵向滚动长截图（手动免权限 + 自动滚轮双模式），多尺度条带匹配自动去重固定顶栏与滚动条，完成后直达长图编辑与分割工作台', en: 'Added horizontal & vertical scrolling capture with sticky-header/scrollbar deduplication and unified Long Image Studio' },
        { type: 'add', zh: '超级剪贴板支持非激活面板「单击直接粘贴到原输入框光标处」，新增「加入时间 / 最近使用」双排序与右键直接导出', en: 'Upgraded Super Clipboard with non-activating click-to-paste, Added Time / Recently Used sorting, and right-click export' },
        { type: 'imp', zh: '统一全应用画布原地富文本标注：Enter 确认、⌘/⇧+Enter 换行、拖边缘四向移动、双击定位光标二次编辑；统一滚轮分流规则（标注调粗细 / 浏览缩放 / ⌘+滚轮强制缩放）', en: 'Unified inline text annotations (Enter commit, drag border to move, double-click caret re-edit) and conflict-free scroll-wheel routing' },
        { type: 'imp', zh: '支持在「偏好设置 → 快捷键」自由录制自定义全局快捷键，截图/贴图/录屏选区统一立即显示十字准星', en: 'Added custom global shortcut recording and unified immediate crosshair cursor across capture, pin, and recording' }
      ]
    },
    {
      version: 'v0.3.0',
      date: '2026-12-18',
      titleZh: '6 套内置主题、文案精简与全应用统一下载导出体验',
      titleEn: '6 Built-in Themes, Concise Bilingual Copy & Unified Export',
      summaryZh: '推出 2 套经典纯色 + 4 套原生毛玻璃主题与 2 套灵焰 Logo，对全应用所有窗口文案、图标线宽与导出弹窗做系统性收口。',
      summaryEn: 'Shipped 6 built-in themes (2 solid + 4 frosted glass), 2 vector logos, concise bilingual macOS copy, and unified one-click Save / Save As export.',
      items: [
        { type: 'add', zh: '新增 6 套内置主题（苹果黑白灰、柑橘冰霜、液态冰晶、云雾亮玻璃、深邃烟熏、樱雾粉）与 2 套矢量 Logo（灵流 S 焰 / 取景灵焰），支持简体中文 / English 实时切换', en: 'Shipped 6 built-in themes, 2 brand logos, and live Simplified Chinese / English switching' },
        { type: 'imp', zh: '全应用统一「一键保存 / 另存为…」导出弹窗与 10pt 圆角紧凑浮层，系统精简全部 11 个设置页与右键菜单文案', en: 'Unified export popovers across all modules and polished concise bilingual copy across all 11 settings panes and context menus' },
        { type: 'fix', zh: '统一全应用滚动条为细滑单杠样式，修复视频播放条交互与录屏图标线条粗细一致性', en: 'Standardized slim single-bar scrollbars app-wide and aligned recording toolbar icon stroke weights' }
      ]
    },
    {
      version: 'v0.2.0',
      date: '2026-12-12',
      titleZh: '屏幕录制多段剪辑工作台 & 超级剪贴板 SQLite FTS5 闭环',
      titleEn: 'Screen Recording Studio & SQLite FTS5 Super Clipboard',
      summaryZh: '落地三阶段屏幕录制与硬件加速多段剪辑导出，以及带后台离线图片 OCR 的超级剪贴板记忆库。',
      summaryEn: 'Delivered the 3-stage screen recording and multi-segment hardware export studio alongside SQLite FTS5 Super Clipboard with background image OCR.',
      items: [
        { type: 'add', zh: '新增基于 ScreenCaptureKit 的区域/全屏录屏（免虚拟声卡系统内录）、录制中实时圈注、多段无损切分与剔除、9 档倍速、Metal 画框美化与 VideoToolbox MP4/HEVC/MOV/GIF 导出', en: 'Added driverless ScreenCaptureKit recording, live drawing, multi-segment trim, 9 speed steps, Metal framing, and hardware MP4/HEVC/MOV/GIF export' },
        { type: 'add', zh: '落地超级剪贴板（SQLite WAL + FTS5 trigram 检索、后台串行离线 Vision 图片 OCR、隐私应用黑名单过滤与多选送入 AI）', en: 'Shipped Super Clipboard with SQLite FTS5 trigram search, background offline image OCR, privacy exclusion list, and multi-select AI handoff' }
      ]
    },
    {
      version: 'v0.1.0',
      date: '2026-12-05',
      titleZh: 'ScreenMind 首个原生版本：截图贴图、离线 Vision OCR 与双栏多模态 AI',
      titleEn: 'Initial Native Release: Capture & Pin, Offline Vision OCR & Split AI',
      summaryZh: '以纯 Swift 6 + SwiftUI + AppKit 打造 8 模块零外部依赖原生架构，打通「所见即所捕获，所捕获即所问答」核心闭环。',
      summaryEn: 'Launched the pure Swift 6 8-module native architecture uniting capture, desktop pins, offline Apple Vision OCR, and dual-pane multimodal AI.',
      items: [
        { type: 'add', zh: '推出菜单栏 312pt 控制中心、多屏 Retina 选区吸附、双层矢量标注工具条、桌面无边框贴图与 Space 原地二次标注', en: 'Launched 312pt Menu Bar Control Center, multi-display Retina capture, vector markup toolbar, and desktop pins with Space-to-edit' },
        { type: 'add', zh: '推出 100% 离线 Apple Vision OCR、1:1 等宽双栏 AI 问答与翻译对照、抓当前活动窗口悬浮 AI（⌥⌘A）及 Keychain 密钥托管', en: 'Launched 100% offline Apple Vision OCR, 1:1 split AI/translation workbench, Active Window AI (⌥⌘A), and Keychain credential storage' }
      ]
    }
  ];

  let activeFilter = 'all';

  function badgeMeta(type, isZH) {
    if (type === 'add') return { cls: 'is-add', label: isZH ? '新增' : 'Added' };
    if (type === 'imp') return { cls: 'is-imp', label: isZH ? '优化' : 'Improved' };
    return { cls: 'is-fix', label: isZH ? '修复' : 'Fixed' };
  }

  function renderChangelog() {
    const isZH = SITE.state.lang === 'zh';
    document.title = isZH ? '更新日志 — ScreenMind' : 'Changelog — ScreenMind';
    const root = document.getElementById('changelog-root');
    if (!root) return;

    const filters = [
      { id: 'all', zh: '全部变更', en: 'All Changes' },
      { id: 'add', zh: '新增功能', en: 'Added' },
      { id: 'imp', zh: '体验优化', en: 'Improved' },
      { id: 'fix', zh: '问题修复', en: 'Fixed' }
    ];

    const entriesHTML = RELEASES.map((rel) => {
      const visibleItems = rel.items.filter((it) => activeFilter === 'all' || it.type === activeFilter);
      if (!visibleItems.length) return '';

      return `
        <article class="release-entry">
          <div class="release-aside">
            <div class="release-version">${rel.version}</div>
            <div class="release-date">${rel.date}</div>
          </div>
          <div class="release-card">
            <h2>${isZH ? rel.titleZh : rel.titleEn}</h2>
            <p class="release-summary">${isZH ? rel.summaryZh : rel.summaryEn}</p>
            ${
              rel.shot
                ? `<figure class="docs-figure" style="margin-top:0;margin-bottom:20px;" data-lightbox-src="${rel.shot}" data-lightbox-cap="${isZH ? rel.shotCapZh : rel.shotCapEn}">
                    <img src="${rel.shot}" alt="${isZH ? rel.titleZh : rel.titleEn}" loading="lazy" />
                    <figcaption><span>${isZH ? rel.shotCapZh : rel.shotCapEn}</span><span>${isZH ? '点击放大 ↗' : 'Zoom ↗'}</span></figcaption>
                  </figure>`
                : ''
            }
            <ul class="release-items">
              ${visibleItems
                .map((it) => {
                  const b = badgeMeta(it.type, isZH);
                  return `<li><span class="chg-badge ${b.cls}">${b.label}</span><span>${isZH ? it.zh : it.en}</span></li>`;
                })
                .join('')}
            </ul>
          </div>
        </article>
      `;
    }).join('');

    root.innerHTML = `
      <section class="changelog-hero">
        <div class="container">
          <div class="section-kicker">${isZH ? '持续迭代 · 原生打磨' : 'Release Notes'}</div>
          <h1>${isZH ? '更新日志' : 'Changelog'}</h1>
          <p>${isZH ? '记录 ScreenMind 从首个原型到全链路 AI 效率套件的每一次重要发布、功能演进与细节修复。' : 'Every major milestone, workflow improvement, and polish fix across ScreenMind releases.'}</p>
          <div class="filter-pills" role="group" aria-label="${isZH ? '按变更类型筛选' : 'Filter by category'}">
            ${filters
              .map(
                (f) => `<button type="button" class="filter-pill ${f.id === activeFilter ? 'is-active' : ''}" data-chg-filter="${f.id}">${isZH ? f.zh : f.en}</button>`
              )
              .join('')}
          </div>
        </div>
      </section>

      <section class="container release-feed">
        ${entriesHTML}
      </section>
    `;

    root.querySelectorAll('[data-chg-filter]').forEach((btn) => {
      btn.addEventListener('click', () => {
        activeFilter = btn.getAttribute('data-chg-filter');
        renderChangelog();
      });
    });

    root.querySelectorAll('[data-lightbox-src]').forEach((el) => {
      el.addEventListener('click', () => {
        SITE.openLightbox(el.getAttribute('data-lightbox-src'), el.getAttribute('data-lightbox-cap'));
      });
    });
  }

  function init() {
    SITE.mountShell('changelog');
    renderChangelog();
    SITE.onLangChange(() => renderChangelog());
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
