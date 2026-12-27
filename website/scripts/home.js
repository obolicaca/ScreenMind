(function () {
  'use strict';

  const SITE = window.ScreenMindSite;
  const PROTOS = window.ScreenMindProtos;

  const HERO_PREVIEWS = [
    {
      id: 'split',
      tabZh: '双栏 OCR & AI',
      tabEn: 'Split OCR & AI',
      titleZh: '双栏 OCR / 翻译 / 多模态 AI 工作台',
      titleEn: 'Dual-Pane OCR, Translation & Multimodal AI Workbench',
      capZh: '左侧离线识字 + 原图对照 + 翻译对照，右侧多模态 AI 流式回复、免 Key 9 引擎联网与 MCP 安全写入审批',
      capEn: 'Offline OCR + original capture on the left, streaming multimodal AI, zero-key 9-engine search & MCP write approval on the right'
    },
    {
      id: 'capture',
      tabZh: '截图与微光贴图',
      tabEn: 'Capture & Pin',
      titleZh: '20 键双层矢量标注 · 11×11 取色放大镜 · 微光贴图',
      titleEn: '20-Button Vector Markup · 11×11 Loupe · Luminous Pin',
      capZh: '智能窗口吸附、20 键双层标注（点击工具实时切换下方属性条）、11×11 像素取色放大镜与 6 主题微光无边框贴图',
      capEn: 'Smart window snap, 20-button two-tier markup (click tools live), 11×11 pixel color loupe & 6-theme luminous-rim desktop pins'
    },
    {
      id: 'clipboard',
      tabZh: '超级剪贴板',
      tabEn: 'Super Clipboard',
      titleZh: '超级剪贴板 · SQLite FTS5 + 后台图内 OCR',
      titleEn: 'Super Clipboard · SQLite FTS5 + Background Image OCR',
      capZh: '480px ↔ 960px 自由切换、后台离线识别图片内文字毫秒搜索、单击直贴原光标、多选批量送入 AI 与密码应用隐私过滤',
      capEn: '480px ↔ 960px split view, background offline image OCR search, click-to-paste without stealing focus & privacy guard'
    },
    {
      id: 'recorder',
      tabZh: '屏幕录制工作台',
      tabEn: 'Recording Studio',
      titleZh: '屏幕录制三阶段工作台 · 多段剪辑与硬件导出',
      titleEn: '3-Stage Screen Recording Studio · Multi-Segment Trim & Export',
      capZh: '免虚拟声卡系统内录、录中涂鸦 HUD 不入画、三段可视化剔除卡顿、画面美化底框与 GPU 硬件加速 MP4/HEVC/MOV/GIF 导出',
      capEn: 'Driverless system audio, capture-excluded live HUD, visual multi-segment trimming, beautify backdrops & GPU MP4/HEVC/MOV/GIF export'
    },
    {
      id: 'menubar',
      tabZh: '菜单栏控制中心',
      tabEn: 'Control Center',
      titleZh: '312px 原生控制中心与 6 主题联动图标',
      titleEn: '312px Native Control Center & 6-Theme Synced App Icons',
      capZh: '常驻菜单栏 / 系统托盘的极轻总控枢纽，截图、OCR、录屏、剪贴板、抓窗 AI、贴图与屏幕取色一触即达',
      capEn: 'Ultra-light Menu Bar / System Tray hub launching Capture, OCR, Recording, Super Clipboard, Active Window AI & Eyedropper in one click'
    }
  ];

  const MODULES = [
    {
      num: '02',
      id: 'mod-menubar',
      protoKey: 'menubar',
      layout: 'split',
      reversed: false,
      jumpZh: '控制中心',
      jumpEn: 'Control Center',
      kbds: ['312px', 'macOS 菜单栏 / Win11 托盘'],
      kbdsEn: ['312px', 'Menu Bar / Win11 Tray'],
      titleZh: '常驻极轻的控制中心，与 6 套主题联动图标',
      titleEn: 'Ultra-Light Control Center & 6-Theme Synced Icons',
      leadZh: '平时安静隐身在菜单栏与系统托盘里，零后台负担；点开即出现 312px 精致玻璃面板，把高频截图、OCR 翻译、录屏、剪贴板与抓当前窗口问 AI 收纳在一次点击之内。',
      leadEn: 'Quietly resident in the macOS Menu Bar and Windows 11 System Tray with zero bloat. Click to open a crisp 312px control center uniting every core workflow in one reach.',
      bulletsZh: [
        '4 大主卡片 + 「抓当前窗口问 AI」通栏 + 贴图数量 / 重复选区 / 屏幕取色 3 键快捷底栏',
        '录屏中自动切换为紧凑实时计时与暂停/停止控制条，并支持一键退出全部鼠标穿透贴图',
        '点击右侧任意主题图标即可实时体验 6 套主题与 2 套灵焰 Logo 在 Dock / 任务栏的自动联动'
      ],
      bulletsEn: [
        '4 primary cards + Active Window AI strip + quick Pins count, Repeat Capture & Eyedropper footer',
        'Automatically morphs into a live timer & pause/stop banner while recording, plus one-click click-through recovery',
        'Click any icon on the right to see all 6 themes and 2 Flame logos sync live across Dock and Taskbar'
      ],
      docHash: '#getting-started',
      docZh: '查看快速上手与权限配置',
      docEn: 'Read Quick Start & Permissions'
    },
    {
      num: '03',
      id: 'mod-split',
      protoKey: 'split',
      layout: 'wide',
      jumpZh: '双栏 OCR & AI',
      jumpEn: 'Split OCR & AI',
      kbds: ['⇧⌘O / Ctrl+Shift+X', '1080×700 双栏工作台'],
      kbdsEn: ['⇧⌘O / Ctrl+Shift+X', '1080×700 Workbench'],
      titleZh: '1:1 双栏对照：离线识字、精准翻译与多模态 AI Agent',
      titleEn: '1:1 Dual-Pane Workbench: Offline OCR, Translation & AI Agent',
      leadZh: '看报错日志、外文论文或复杂架构图时，不再截图存桌面再上传网页版 AI。框选瞬间在左栏完成毫秒级离线识字与原图对照，右栏直接带着完整上下文流式推理、联网检索或执行 MCP 工具。',
      leadEn: 'Stop saving screenshots just to upload them to web chatbots. Capture any region for instant offline OCR + source image on the left, while streaming multimodal AI, web research, and MCP tools run on the right.',
      bulletsZh: [
        '左栏支持纯文本 / Markdown 排版 / 代码块 3 态切换、页内查找替换、折叠原图对照、大声朗读与多引擎双栏翻译',
        '右栏支持 OpenAI、Claude、Gemini、DeepSeek、OpenRouter 及本地 Ollama，内置 / 快捷指令、思考过程计时、代码表一键复制与语音输入排队',
        '内置免 API Key 9 引擎统一联网搜索（自动回退）与原生 MCP（Streamable HTTP / SSE / STDIO / OAuth 2.1 + 写入操作安全审批卡）'
      ],
      bulletsEn: [
        'Left pane switches seamlessly between Plain Text, Markdown & Code with in-pane Find, collapsible source image, TTS & Split Translation',
        'Right pane connects to OpenAI, Claude, Gemini, DeepSeek, OpenRouter & local Ollama with / slash prompts, thinking timer, TSV/MD tables & voice queue',
        'Zero-key 9-engine unified web search with fallback plus native MCP (Streamable HTTP, SSE, STDIO, OAuth 2.1 & inline write-approval gates)'
      ],
      docHash: '#ocr-ai',
      docZh: '阅读双栏 OCR、联网搜索与 MCP 完整文档',
      docEn: 'Read Split OCR, Web Search & MCP Docs'
    },
    {
      num: '04',
      id: 'mod-active-ai',
      protoKey: 'active-ai',
      layout: 'split',
      reversed: true,
      jumpZh: '抓窗问 AI',
      jumpEn: 'Active Window AI',
      kbds: ['⌥⌘A / Ctrl+Shift+A', '440px 悬浮卡片'],
      kbdsEn: ['⌥⌘A / Ctrl+Shift+A', '440px Floating Card'],
      titleZh: '不切窗口、不用框选：按下快捷键直接对当前应用提问',
      titleEn: 'Zero Context Switch: Ask AI Directly About Your Active Window',
      leadZh: '正在 IDE 里排查编译报错，或浏览满屏报表与长文档？按下全局快捷键，ScreenMind 静默捕获当前活动窗口画面并同步离线提取文字，440px 轻盈浮层当场给出答案。',
      leadEn: 'Debugging a compiler error or skimming a dense report? Hit one shortcut to silently capture the foreground window with offline OCR inside a sleek 440px floating AI card.',
      bulletsZh: [
        '免手动框选，自动附带完整活动窗口截图与离线提取文本，上下文一步到位',
        '内置「总结要点 / 解释代码 / 诊断报错 / 提取表格」4 枚高频一键指令，支持语音与多模态粘贴',
        '随时点击右上角「展开至双栏问答 ↗」无损迁移全部对话上下文、思考记录与工具调用结果'
      ],
      bulletsEn: [
        'Skips manual cropping — automatically pairs the active window image with offline OCR text',
        'One-click Summarize, Explain Code, Diagnose Error & Extract Table actions plus voice input',
        'Click "Expand to Split View ↗" anytime to carry full chat history and tool traces losslessly'
      ],
      docHash: '#active-window',
      docZh: '阅读抓当前窗口问 AI 指南',
      docEn: 'Read Active Window AI Guide'
    },
    {
      num: '05',
      id: 'mod-clipboard',
      protoKey: 'clipboard',
      layout: 'wide',
      jumpZh: '超级剪贴板',
      jumpEn: 'Super Clipboard',
      kbds: ['⇧⌘V / Ctrl+Shift+V', 'SQLite FTS5 · 480↔960px'],
      kbdsEn: ['⇧⌘V / Ctrl+Shift+V', 'SQLite FTS5 · 480↔960px'],
      titleZh: '超级剪贴板：搜文字也搜截图，单击直接贴回原光标',
      titleEn: 'Super Clipboard: Search Text & Screenshots, Click to Paste',
      leadZh: '每一次复制的代码片段、链接、文本与截图都会安全归档到本地 SQLite FTS5 全文数据库。每张截图自动在后台执行离线 OCR——哪怕两周前截过的一句报错，输入两个关键字就能毫秒定位。',
      leadEn: 'Every copied snippet, link, and screenshot is indexed locally in SQLite FTS5. Images undergo silent background offline OCR so you can locate any screenshot weeks later by searching words inside it.',
      bulletsZh: [
        '单击记录不抢输入焦点，自动贴回到原输入框光标处，告别繁琐的切窗与再次 ⌘V / Ctrl+V',
        '支持 480px 紧凑单栏与 960px 双栏详情实时切换，预览原图或可编辑 OCR 文字，支持「加入时间 / 最近使用」双排序',
        '支持多选批量送入 AI 综合分析、单条直接转贴图/长图编辑、并自动屏蔽 1Password / 钥匙串等隐私密码软件'
      ],
      bulletsEn: [
        'Single-click pastes straight into your active text cursor without stealing focus',
        'Toggle live between 480px compact list and 960px split preview (Image & editable OCR text) with Added / Recent sorting',
        'Multi-select records to Ask AI together, open images directly in Studio, and auto-exclude password managers'
      ],
      docHash: '#clipboard',
      docZh: '阅读超级剪贴板完整文档',
      docEn: 'Read Super Clipboard Docs'
    },
    {
      num: '06',
      id: 'mod-capture',
      protoKey: 'capture',
      layout: 'wide',
      jumpZh: '截图与贴图',
      jumpEn: 'Capture & Pin',
      kbds: ['⇧⌘A / Ctrl+Shift+Z', '20 键标注 · 11×11 放大镜 · 微光贴图'],
      kbdsEn: ['⇧⌘A / Ctrl+Shift+Z', '20-Btn Markup · 11×11 Loupe · Pin'],
      titleZh: '窗口吸附、20 键标注与 6 主题微光贴图',
      titleEn: 'Smart Snap Capture, 20-Button Vector Markup & Luminous Pins',
      leadZh: '像素级截图、11×11 实时取色放大镜、20 键双层矢量标注与无边框置顶贴图一气呵成。下方原型支持直接点击各标注工具切换属性栏、点击放大镜切换 HEX/RGB，并可切至微光贴图与 5 组右键菜单预览。',
      leadEn: 'Window-snapping selection, 11×11 pixel color loupe, 20-button two-tier vector markup, and borderless pinned references in one fluid motion. Click tools or the loupe below to test them live.',
      bulletsZh: [
        '8 大矢量标注工具（形状 / 实虚箭头 / 画笔 / 荧光笔 / 高斯打码 / 步进序号 / 原地富文本 / 局部与整条橡皮擦），全部支持二次拖拽缩放与滚轮直调粗细',
        '11×11 像素网格实时放大镜，按 C 一键复制色值、Tab 在 HEX / RGB 间即时切换，设计走查零误差',
        '贴图支持 6 套主题微光无边框特效、中心锁定顺滑缩放、Space 原地批注、滚轮调透明度与鼠标穿透'
      ],
      bulletsEn: [
        '8 re-editable vector tools (Shapes, Solid/Dashed Arrows, Pen, Highlighter, Gaussian Blur, Step Counters, Inline Rich Text, Partial/Whole Eraser) with smart scroll-wheel sizing',
        '11×11 pixel-grid color loupe with one-key C copy and Tab HEX/RGB toggle for pixel-accurate inspection',
        'Borderless 6-theme luminous-rim desktop pins with fixed-center smooth zoom, Space inline editing, opacity wheel & click-through'
      ],
      docHash: '#capture',
      docZh: '阅读截图、标注与桌面贴图指南',
      docEn: 'Read Capture, Markup & Pin Guide'
    },
    {
      num: '07',
      id: 'mod-scroll',
      protoKey: 'scroll',
      layout: 'wide',
      jumpZh: '滚动长图',
      jumpEn: 'Scroll & Studio',
      kbds: ['60fps 实时流拼接', '920×620 长图编辑与分割工作台'],
      kbdsEn: ['60fps Live Stitch', '920×620 Edit & Split Studio'],
      titleZh: '双向 60fps 滚动长截图，与一站式长图编辑 / 智能分割工作台',
      titleEn: '60fps Bidirectional Scroll Capture & Long Image Edit/Split Studio',
      leadZh: '截超长聊天记录、技术文档或宽幅表格不再手动拼图。实时高帧率流在滚动瞬间完成对齐与固定顶栏去重，截完无缝进入内置 920×620 工作台进行二次标注裁剪或智能防断字切分导出。',
      leadEn: 'Capture towering web pages, chat threads, or wide tables effortlessly. Real-time 60fps streaming deduplicates sticky headers and flows straight into the 920×620 Editor & Smart Splitter.',
      bulletsZh: [
        '支持手滚上下回滚校正与一键自动滚动双模式，侧边实时显示高精度长图预览与像素尺寸',
        '「图像编辑」内置无跳动悬浮属性胶囊、裁剪/旋转/翻转、Ctrl+滚轮局部缩放与全套矢量标注复用',
        '「图像智能分割」支持横向 / 纵向 / 宫格切分与空白行智能避字算法，批量导出长图切片或直接送入剪贴板'
      ],
      bulletsEn: [
        'Manual up/down scroll correction or one-click auto-scroll with a sleek live side preview and pixel readout',
        'Image Editor combines floating zero-jump property capsules, crop/rotate/flip, zoom/pan, and full vector annotations',
        'Smart Splitter slices horizontally, vertically, or in grids using whitespace-aware text-line avoidance'
      ],
      docHash: '#capture',
      docZh: '阅读滚动长截图与长图工作台文档',
      docEn: 'Read Scroll Capture & Studio Docs'
    },
    {
      num: '08',
      id: 'mod-recorder',
      protoKey: 'recorder',
      layout: 'wide',
      jumpZh: '屏幕录制',
      jumpEn: 'Screen Recorder',
      kbds: ['⇧⌘R / Ctrl+Shift+S', '1120×680 三阶段录屏与剪辑工作台'],
      kbdsEn: ['⇧⌘R / Ctrl+Shift+S', '1120×680 3-Stage Recording Studio'],
      titleZh: '8 比例选区、不入画涂鸦与多段硬件导出',
      titleEn: '8-Preset Setup, Capture-Excluded Live Drawing & Multi-Segment Studio',
      leadZh: '告别「录屏一个软件、剪辑一个软件、转 GIF 再开第三个软件」。ScreenMind 打通录前 8 比例精准选区、录中系统内录与实时高亮涂鸦，录完秒进三阶段剪辑工作台剔除中间卡顿并硬件加速直出。',
      leadEn: 'Stop juggling separate recorders, video editors, and GIF converters. ScreenMind unifies 8 aspect presets, driverless system audio, capture-excluded live drawing, and multi-segment GPU export in one native studio.',
      bulletsZh: [
        '录前支持自由选区、全屏、16:9 / 9:16 / 4:3 / 1:1 / 21:9 等 8 种比例预设，原生免虚拟声卡同步录制系统音频与麦克风',
        '录制中悬浮控条、计时边框与鼠标点击波纹均智能防穿帮，支持中途随时暂停继续与画面实时画笔圈注',
        '录后内置可视化多段剪辑时间轴（点击切换删段/9 档倍速）、4 款美化底框，硬件直出 MP4 H.264 / HEVC / MOV / 无损调色板 GIF'
      ],
      bulletsEn: [
        '8 aspect presets (Free, Fullscreen, 16:9, 9:16, 4:3, 1:1, 21:9) with driverless system audio + microphone capture',
        'Floating controls are excluded from the recording frame; pause/resume anytime and annotate live while recording',
        'Visual multi-segment timeline with 9 playback speeds, 4 beautify backdrops, and GPU-accelerated MP4/HEVC/MOV/GIF export'
      ],
      docHash: '#recording',
      docZh: '阅读屏幕录制与多段导出完整指南',
      docEn: 'Read Screen Recording & Export Guide'
    }
  ];

  const ICONS = {
    layers: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><polygon points="12 2 2 7 12 12 22 7 12 2"/><polyline points="2 17 12 22 22 17"/><polyline points="2 12 12 17 22 12"/></svg>',
    globe: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><line x1="2" y1="12" x2="22" y2="12"/><path d="M12 2a15.3 15.3 0 0 1 4 10 15.3 15.3 0 0 1-4 10 15.3 15.3 0 0 1-4-10 15.3 15.3 0 0 1 4-10z"/></svg>',
    shield: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/><path d="m9 12 2 2 4-4"/></svg>',
    cpu: '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="4" width="16" height="16" rx="2"/><rect x="9" y="9" width="6" height="6"/><line x1="9" y1="1" x2="9" y2="4"/><line x1="15" y1="1" x2="15" y2="4"/><line x1="9" y1="20" x2="9" y2="23"/><line x1="15" y1="20" x2="15" y2="23"/><line x1="20" y1="9" x2="23" y2="9"/><line x1="20" y1="14" x2="23" y2="14"/><line x1="1" y1="9" x2="4" y2="9"/><line x1="1" y1="14" x2="4" y2="14"/></svg>',
    book: '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M4 19.5A2.5 2.5 0 0 1 6.5 17H20"/><path d="M6.5 2H20v20H6.5A2.5 2.5 0 0 1 4 19.5v-15A2.5 2.5 0 0 1 6.5 2z"/></svg>',
    rocket: '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M4.5 16.5c-1.5 1.26-2 5-2 5s3.74-.5 5-2c.71-.84.7-2.13-.09-2.91a2.18 2.18 0 0 0-2.91-.09z"/><path d="m12 15-3-3a22 22 0 0 1 2-3.95A12.88 12.88 0 0 1 22 2c0 2.72-.78 7.5-6 11a22.35 22.35 0 0 1-4 2z"/><path d="M9 12H4s.55-3.03 2-4c1.62-1.08 5 0 5 0"/><path d="M12 15v5s3.03-.55 4-2c1.08-1.62 0-5 0-5"/></svg>',
    keyboard: '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="4" width="20" height="16" rx="2"/><path d="M6 8h.01M10 8h.01M14 8h.01M18 8h.01M8 12h.01M12 12h.01M16 12h.01M7 16h10"/></svg>',
    expand: '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 3 21 3 21 9"/><polyline points="9 21 3 21 3 15"/><line x1="21" y1="3" x2="14" y2="10"/><line x1="3" y1="21" x2="10" y2="14"/></svg>'
  };

  let activeHeroId = 'split';
  let revealObserver = null;
  let spyObserver = null;

  function renderThemeDots(activeId, isZH) {
    return PROTOS.THEME_SPECS.map((th) => `
      <button type="button" class="proto-theme-dot-btn ${th.id === activeId ? 'is-active' : ''}" data-pick-site-theme="${th.id}" title="${isZH ? th.zh : th.en}" aria-label="${isZH ? th.zh : th.en}">
        <span style="background:${th.dot};"></span>
      </button>
    `).join('');
  }

  function renderThemeShowcaseInner(isZH) {
    const curTheme = PROTOS.THEME_SPECS.find((t) => t.id === SITE.state.theme) || PROTOS.THEME_SPECS[0];
    const curLogo = SITE.LOGOS.find((l) => l.id === SITE.state.logo) || SITE.LOGOS[0];

    const themeCards = PROTOS.THEME_SPECS.map((th) => {
      const active = th.id === SITE.state.theme;
      return `
        <button type="button" class="theme-showcase-card ${active ? 'is-active' : ''}" data-pick-site-theme="${th.id}" aria-pressed="${active ? 'true' : 'false'}">
          ${PROTOS.renderThemePreviewMini(th)}
          <div class="theme-card-meta">
            <div class="theme-card-icon">${PROTOS.renderAppIconSVG(th.id, SITE.state.logo, 38, false)}</div>
            <div class="theme-card-titles">
              <div class="theme-card-name">
                <span>${isZH ? th.zh : th.en}</span>
                ${active ? '<span class="theme-active-check" aria-hidden="true">✓</span>' : ''}
              </div>
              <div class="theme-card-sub">${isZH ? th.subZh : th.subEn}</div>
            </div>
          </div>
        </button>`;
    }).join('');

    const logoDescs = {
      s_flow_flame: {
        zh: '流体 S 曲线贯穿灵焰内核，macOS Dock 与 Win11 任务栏高辨识度默认图标',
        en: 'Fluid S-curve flame core — signature default icon across macOS Dock & Windows Taskbar'
      },
      capture_flame: {
        zh: '双角取景框包裹脉冲灵焰，突出「所见即所捕获」的视觉捕手辨识度',
        en: 'Dual viewfinder corners framing the flame — emphasizing instant visual capture'
      }
    };

    const logoCards = SITE.LOGOS.map((l) => {
      const active = l.id === SITE.state.logo;
      return `
        <button type="button" class="logo-showcase-card ${active ? 'is-active' : ''}" data-pick-site-logo="${l.id}" aria-pressed="${active ? 'true' : 'false'}">
          <div class="logo-card-left">
            <div class="logo-card-preview">${PROTOS.renderAppIconSVG(SITE.state.theme, l.id, 50, false)}</div>
            <div class="logo-card-info">
              <strong>${isZH ? l.zh : l.en} ${active ? (isZH ? '· 当前激活' : '· Active') : ''}</strong>
              <span>${isZH ? logoDescs[l.id].zh : logoDescs[l.id].en}</span>
            </div>
          </div>
          <div class="logo-tray-chip" title="${isZH ? '18pt 菜单栏 / 系统托盘单色模板图' : '18pt Menu Bar / Tray Template Icon'}">
            ${PROTOS.renderMenuBarTemplateSVG(l.id, 18)}
            <span>${isZH ? '托盘单色标' : 'Tray Icon'}</span>
          </div>
        </button>`;
    }).join('');

    return `
      <div class="section-header">
        <div class="section-kicker">${isZH ? '01 · 视觉与光学设计系统' : '01 · Optical Design System'}</div>
        <h2 class="section-title">${isZH ? '6 套原生主题 × 2 套灵焰 Logo<br/>全站与原型实时联动' : '6 Native Themes × 2 Flame Logos<br/>Live Across Every Surface'}</h2>
        <p class="section-desc">
          ${isZH
            ? '从清爽克制的 2 套纯净纯色，到拥有折光亮边与背景散射的 4 套毛玻璃拟态。点击下方任意主题或 Logo，当前整张官网与下方全部 7 大模块软件原型将毫秒级同步蜕变。'
            : 'From 2 crisp solid palettes to 4 optically tuned frosted-glass materials with luminous rims. Click any theme or logo below to transform the entire website and all 7 live app prototypes instantaneously.'}
        </p>
        <div class="theme-live-status">
          <span class="nav-theme-dot" style="background:${curTheme.dot};"></span>
          <span>${isZH ? '当前实时预览：' : 'Active Live Preview:'} <strong>${isZH ? curTheme.zh : curTheme.en}</strong> · <strong>${isZH ? curLogo.zh : curLogo.en}</strong></span>
        </div>
      </div>
      <div class="theme-studio-grid">${themeCards}</div>
      <div class="logo-studio-bar">${logoCards}</div>
    `;
  }

  function renderStageCard(protoKey, modalTitle, isZH, extraClass) {
    const subTabs = PROTOS.getSubTabs(protoKey);
    return `
      <div class="proto-stage-shell ${extraClass || ''}" data-proto-host="${protoKey}">
        <div class="proto-stage-bar">
          <div class="proto-subtabs" role="tablist">
            ${subTabs.map((tb) => `
              <button type="button" role="tab" aria-selected="${tb.active ? 'true' : 'false'}" class="proto-subtab ${tb.active ? 'is-active' : ''}" data-proto-set="${tb.set}">
                ${tb.label}
              </button>`).join('')}
          </div>
          <button type="button" class="proto-expand-btn" data-open-proto-modal="${protoKey}" data-proto-title="${modalTitle}">
            ${ICONS.expand}
            <span>${isZH ? '全屏放大检视' : 'Inspect Fullscreen'}</span>
          </button>
        </div>
        <div class="proto-stage">
          ${PROTOS.renderByKey(protoKey)}
        </div>
      </div>`;
  }

  function renderModuleBlock(mod, isZH) {
    const kbds = isZH ? mod.kbds : mod.kbdsEn;
    const bullets = isZH ? mod.bulletsZh : mod.bulletsEn;
    const title = isZH ? mod.titleZh : mod.titleEn;
    const lead = isZH ? mod.leadZh : mod.leadEn;
    const docLabel = isZH ? mod.docZh : mod.docEn;
    const modalTitle = `${mod.num} · ${isZH ? mod.jumpZh : mod.jumpEn}`;

    const copyHeader = `
      <div class="mod-copy">
        <div class="feature-kbd-row">
          <span class="mod-num-badge">${mod.num}</span>
          ${kbds.map((k) => `<span class="kbd-pill">${k}</span>`).join('')}
        </div>
        <h3>${title}</h3>
        <p>${lead}</p>
      </div>`;

    const highlightsBlock = `
      <div class="mod-highlights-col">
        <ul class="feature-bullets">
          ${bullets.map((b) => `<li><span class="bullet-check" aria-hidden="true">✓</span><span>${b}</span></li>`).join('')}
        </ul>
        <a href="./docs.html${mod.docHash}" class="doc-jump-link">${docLabel} <span aria-hidden="true">→</span></a>
      </div>`;

    if (mod.layout === 'split') {
      return `
        <article id="${mod.id}" class="mod-anchor mod-showcase-split ${mod.reversed ? 'is-reversed' : ''} reveal" data-spy-section="${mod.id}">
          <div class="mod-copy" style="display:flex;flex-direction:column;gap:18px;">
            ${copyHeader}
            ${highlightsBlock}
          </div>
          <div class="mod-stage-col">
            ${renderStageCard(mod.protoKey, modalTitle, isZH)}
          </div>
        </article>`;
    }

    return `
      <article id="${mod.id}" class="mod-anchor mod-showcase-wide reveal" data-spy-section="${mod.id}">
        <div class="mod-editorial-top">
          ${copyHeader}
          ${highlightsBlock}
        </div>
        <div>
          ${renderStageCard(mod.protoKey, modalTitle, isZH)}
        </div>
      </article>`;
  }

  function renderHeroDeckInner(isZH) {
    const cur = HERO_PREVIEWS.find((x) => x.id === activeHeroId) || HERO_PREVIEWS[0];
    const curTheme = PROTOS.THEME_SPECS.find((t) => t.id === SITE.state.theme) || PROTOS.THEME_SPECS[0];
    return `
      <div class="hero-deck-bar">
        <div class="hero-shot-tabs" role="tablist" aria-label="${isZH ? '核心工作台实时原型切换' : 'Interactive Workbench Switcher'}">
          ${HERO_PREVIEWS.map((s) => `
            <button type="button" role="tab" aria-selected="${s.id === activeHeroId ? 'true' : 'false'}" class="hero-shot-tab ${s.id === activeHeroId ? 'is-active' : ''}" data-hero-shot="${s.id}">
              ${isZH ? s.tabZh : s.tabEn}
            </button>`).join('')}
        </div>
        <div class="hero-deck-right">
          <div class="hero-theme-pill">
            <span class="hero-theme-pill-label">${isZH ? curTheme.zh : curTheme.en}</span>
            <div class="proto-theme-dots" style="padding:2px;background:transparent;border:0;">
              ${renderThemeDots(SITE.state.theme, isZH)}
            </div>
          </div>
          <button type="button" class="proto-expand-btn" data-open-proto-modal="${cur.id}" data-proto-title="${isZH ? cur.titleZh : cur.titleEn}">
            ${ICONS.expand}
            <span>${isZH ? '放大细看' : 'Expand'}</span>
          </button>
        </div>
      </div>
      <div class="proto-stage is-hero-stage">
        ${PROTOS.renderByKey(cur.id)}
      </div>
      <div class="hero-stage-footer">
        <span>${isZH ? cur.capZh : cur.capEn}</span>
        <span class="hero-stage-hint">${isZH ? '可直接点击原型内按钮与上方 6 色圆点体验' : 'Interactive — click inside the UI or theme dots above'}</span>
      </div>`;
  }

  function updatePrototypesInPlace() {
    const isZH = SITE.state.lang === 'zh';
    const heroDeck = document.getElementById('hero-live-deck');
    if (heroDeck) {
      heroDeck.innerHTML = renderHeroDeckInner(isZH);
      bindHeroDeck(heroDeck);
      PROTOS.bindInteractive(heroDeck, updatePrototypesInPlace);
    }

    const themeMount = document.getElementById('theme-showcase-mount');
    if (themeMount) {
      themeMount.innerHTML = renderThemeShowcaseInner(isZH);
      PROTOS.bindInteractive(themeMount, updatePrototypesInPlace);
    }

    MODULES.forEach((mod) => {
      const host = document.querySelector(`[data-proto-host="${mod.protoKey}"]`);
      if (!host) return;
      const modalTitle = `${mod.num} · ${isZH ? mod.jumpZh : mod.jumpEn}`;
      const wrap = host.parentElement;
      if (!wrap) return;
      wrap.innerHTML = renderStageCard(mod.protoKey, modalTitle, isZH);
      PROTOS.bindInteractive(wrap, updatePrototypesInPlace);
    });

    requestAnimationFrame(() => PROTOS.fitAllStages(document));
  }

  function bindHeroDeck(heroDeck) {
    heroDeck.querySelectorAll('[data-hero-shot]').forEach((btn) => {
      btn.addEventListener('click', () => {
        activeHeroId = btn.getAttribute('data-hero-shot');
        heroDeck.innerHTML = renderHeroDeckInner(SITE.state.lang === 'zh');
        bindHeroDeck(heroDeck);
        PROTOS.bindInteractive(heroDeck, updatePrototypesInPlace);
        requestAnimationFrame(() => PROTOS.fitAllStages(heroDeck));
      });
    });
  }

  function setupObservers(root) {
    if (revealObserver) revealObserver.disconnect();
    if (spyObserver) spyObserver.disconnect();

    const prefersReduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    const revealEls = Array.from(root.querySelectorAll('.reveal'));

    if (!prefersReduced && 'IntersectionObserver' in window) {
      document.documentElement.classList.add('js-reveal-enabled');
      revealObserver = new IntersectionObserver(
        (entries) => {
          entries.forEach((entry) => {
            if (entry.isIntersecting) {
              entry.target.classList.add('is-visible');
              revealObserver.unobserve(entry.target);
            }
          });
        },
        { threshold: 0.04, rootMargin: '0px 0px 80px 0px' }
      );
      revealEls.forEach((el) => {
        const rect = el.getBoundingClientRect();
        if (rect.top < window.innerHeight * 1.05) {
          el.classList.add('is-visible');
        } else {
          revealObserver.observe(el);
        }
      });
    } else {
      revealEls.forEach((el) => el.classList.add('is-visible'));
    }

    const spyTargets = Array.from(root.querySelectorAll('[data-spy-section]'));
    const jumpPills = Array.from(root.querySelectorAll('[data-jump-target]'));
    if (spyTargets.length && jumpPills.length && 'IntersectionObserver' in window) {
      spyObserver = new IntersectionObserver(
        (entries) => {
          entries.forEach((entry) => {
            if (entry.isIntersecting) {
              const id = entry.target.getAttribute('data-spy-section');
              jumpPills.forEach((p) => {
                p.classList.toggle('is-active', p.getAttribute('data-jump-target') === id);
              });
            }
          });
        },
        { rootMargin: '-25% 0px -60% 0px', threshold: 0.01 }
      );
      spyTargets.forEach((el) => spyObserver.observe(el));
    }
  }

  function renderHome() {
    const isZH = SITE.state.lang === 'zh';
    document.title = isZH
      ? 'ScreenMind — 所见即所捕获，所捕获即所问答的原生 AI 效率套件'
      : 'ScreenMind — Native Capture-to-AI Efficiency Suite for macOS & Windows 11';

    const root = document.getElementById('home-root');
    if (!root) return;

    root.innerHTML = `
      <!-- 1. Flagship Hero + Full-Width Live Interactive Stage -->
      <section class="hero">
        <div class="container">
          <div class="hero-header">
            <div class="hero-eyebrow">
              <span class="eyebrow-dot"></span>
              <span>${isZH ? 'macOS Swift 6 · Windows 11 Rust 原生双端' : 'macOS Swift 6 · Windows 11 Rust Native'}</span>
            </div>
            <h1 class="hero-title">
              <span>${isZH ? '所见即所捕获，' : 'Capture What You See.'}</span>
              <span class="hero-title-accent">${isZH ? '所捕获即所问答' : 'Ask Anything Instantly.'}</span>
            </h1>
            <p class="hero-subtitle">
              ${isZH
                ? '把截图与 60fps 滚动长图、离线 OCR 与翻译、多模态 AI Agent（含免 Key 9 引擎联网与 MCP）、SQLite 超级剪贴板及多段录屏剪辑融为一体。零账号绑定、本地优先，直接连接你自己的大模型。'
                : 'One native menu bar & tray suite uniting screenshot markup, 60fps scroll capture, offline OCR & translation, multimodal AI Agent (zero-key web search + MCP), SQLite Super Clipboard, and multi-segment screen recording. Zero accounts — local-first & BYOK.'}
            </p>
            <div class="hero-actions">
              <a href="#download" class="btn-primary">
                <span>${isZH ? '下载 macOS / Windows 版' : 'Download macOS & Windows'}</span>
                <span aria-hidden="true">→</span>
              </a>
              <a href="#themes-showcase" class="btn-secondary">${isZH ? '体验 6 套原生主题' : 'Try 6 Native Themes'}</a>
              <a href="./docs.html" class="btn-secondary">${isZH ? '完整产品文档' : 'Read Docs'}</a>
            </div>
            <div class="hero-meta-strip">
              <span><i class="hero-meta-check">✓</i> ${isZH ? '零 Electron · 原生丝滑响应' : 'Zero Electron · Native Speed'}</span>
              <span><i class="hero-meta-check">✓</i> ${isZH ? '密钥仅存系统 Keychain / 凭据库' : 'Keys Stored Only in OS Keychain / Vault'}</span>
              <span><i class="hero-meta-check">✓</i> ${isZH ? '6 套原生主题 × 2 套灵焰 Logo' : '6 Native Themes × 2 Flame Logos'}</span>
            </div>
          </div>

          <div class="hero-deck">
            <div class="proto-stage-shell" id="hero-live-deck">
              ${renderHeroDeckInner(isZH)}
            </div>
          </div>
        </div>
      </section>

      <!-- 2. Four Core Value Pillars -->
      <section class="section section-compact section-alt">
        <div class="container">
          <div class="pillars-grid reveal">
            <div class="pillar-card">
              <div class="pillar-icon">${ICONS.layers}</div>
              <h3>${isZH ? '一套工具替代五个软件' : 'One Suite Replaces Five'}</h3>
              <p>${isZH ? '截图贴图、滚动长图、离线 OCR、多模态 AI、剪贴板记忆与录屏剪辑在一条键盘流里无缝打通。' : 'Capture & Pin, Scroll Stitch, Offline OCR, Multimodal AI, Clipboard History & Screen Recording in one keyboard flow.'}</p>
            </div>
            <div class="pillar-card">
              <div class="pillar-icon">${ICONS.globe}</div>
              <h3>${isZH ? '免 Key 联网 + 原生 MCP' : 'Zero-Key Search + Native MCP'}</h3>
              <p>${isZH ? '内置 9 大搜索引擎免 API Key 自动回退，完整支持 Streamable HTTP / SSE / STDIO 与 OAuth 2.1 写入审批。' : '9 built-in search engines with zero-key fallback plus Streamable HTTP, SSE, STDIO & OAuth 2.1 MCP with write gates.'}</p>
            </div>
            <div class="pillar-card">
              <div class="pillar-icon">${ICONS.shield}</div>
              <h3>${isZH ? '本地优先，零账号绑定' : 'Local-First, Zero Accounts'}</h3>
              <p>${isZH ? '剪贴板与会话全存本地 SQLite，OCR 完全离线运行，所有 API Key 与令牌仅托管于系统安全凭据库。' : 'History & chats stay in local SQLite, OCR runs 100% offline, and every API key lives strictly in OS secure storage.'}</p>
            </div>
            <div class="pillar-card">
              <div class="pillar-icon">${ICONS.cpu}</div>
              <h3>${isZH ? '双端 1:1 原生架构' : 'macOS & Win11 Native Parity'}</h3>
              <p>${isZH ? 'macOS 纯 Swift 6 + ScreenCaptureKit/Vision，Windows 11 纯 Rust + Tauri 2 + WGC/WinRT，体验像素级同步。' : 'Pure Swift 6 on macOS and Rust + Tauri 2 + WGC/WinRT on Windows 11 with 1:1 visual and workflow parity.'}</p>
            </div>
          </div>
        </div>
      </section>

      <!-- 3. Dedicated 6-Theme × 2-Logo Immersive Showcase (Module 01) -->
      <section class="section" id="themes-showcase">
        <div class="container reveal" id="theme-showcase-mount">
          ${renderThemeShowcaseInner(isZH)}
        </div>
      </section>

      <!-- Sticky Quick-Jump Module Rail -->
      <div class="module-jump-wrap" aria-label="${isZH ? '核心模块快速导航' : 'Core Modules Quick Jump'}">
        <div class="container">
          <div class="module-jump-rail">
            ${MODULES.map((m, idx) => `
              <a href="#${m.id}" class="module-jump-pill ${idx === 0 ? 'is-active' : ''}" data-jump-target="${m.id}">
                <span class="module-jump-num">${m.num}</span>
                <span>${isZH ? m.jumpZh : m.jumpEn}</span>
              </a>`).join('')}
          </div>
        </div>
      </div>

      <!-- 4. All 7 Core Product Modules (02–08, Strictly Zero Preferences Clutter) -->
      <section class="section section-alt" id="modules">
        <div class="container">
          <div class="section-header reveal">
            <div class="section-kicker">${isZH ? '核心产品矩阵 · 02 — 08' : 'Core Product Matrix · 02 — 08'}</div>
            <h2 class="section-title">${isZH ? '屏幕上看到的每一帧，都能立刻捕获、检索、剪辑与问 AI' : 'Every Pixel on Screen — Ready to Capture, Search, Edit & Ask AI'}</h2>
            <p class="section-desc">
              ${isZH
                ? '以下 7 大核心模块全部为 1:1 纯代码交互原型：你可以直接点击各窗口内的子标签、工具按钮与缩放控件，并随顶部 6 套主题实时联动预览。'
                : 'All 7 flagship modules below are live 1:1 pure-code interactive prototypes. Click sub-tabs, toolbar buttons, and toggles inside each window — synced live with all 6 themes.'}
            </p>
          </div>

          <div class="modules-stack">
            ${MODULES.map((m) => renderModuleBlock(m, isZH)).join('')}
          </div>
        </div>
      </section>

      <!-- 5. Why ScreenMind Comparison -->
      <section class="section">
        <div class="container reveal">
          <div class="section-header">
            <div class="section-kicker">${isZH ? '效率闭环对比' : 'Workflow Comparison'}</div>
            <h2 class="section-title">${isZH ? '告别在 5 个工具间反复切换，一步直达结果' : 'Stop Bouncing Between 5 Separate Apps'}</h2>
            <p class="section-desc">${isZH ? '把分散的截图工具、OCR 翻译工具、剪贴板工具、录屏剪辑软件和网页版 AI 整合成一条原生链路。' : 'Replace fragmented capture, OCR, clipboard, recording, and AI web tabs with one unified native pipeline.'}</p>
          </div>

          <div class="compare-card">
            <table class="compare-table">
              <thead>
                <tr>
                  <th>${isZH ? '高频工作流' : 'Daily Workflow'}</th>
                  <th>${isZH ? '传统多软件拼接方案' : 'Fragmented Multi-App Setup'}</th>
                  <th>ScreenMind</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td><strong>${isZH ? '看到外文 / 报错截图问 AI' : 'Ask AI About Screen Errors'}</strong></td>
                  <td>${isZH ? '截图存桌面 → 打开网页版 AI → 手动上传图片 → 打字提问' : 'Save screenshot → open web AI → upload image → type prompt'}</td>
                  <td class="compare-highlight">${isZH ? '一键唤起双栏工作台或抓当前窗口，离线 OCR + 原图自动上下文' : '1 shortcut opens Split View or Active Window AI with automatic offline OCR & image context'}</td>
                </tr>
                <tr>
                  <td><strong>${isZH ? '翻找上周截过的一张图' : 'Find Last Week’s Screenshot'}</strong></td>
                  <td>${isZH ? '在桌面/下载目录逐张预览，记不清文件名就大海捞针' : 'Scroll through hundreds of unnamed PNG files on Desktop'}</td>
                  <td class="compare-highlight">${isZH ? '超级剪贴板直接搜图内文字，毫秒定位并单击直贴原光标' : 'Super Clipboard searches OCR text inside screenshots in milliseconds & pastes on click'}</td>
                </tr>
                <tr>
                  <td><strong>${isZH ? 'AI 需要查最新资讯或调工具' : 'Web Research & Tool Use'}</strong></td>
                  <td>${isZH ? '额外购买搜索 API Key，手动复制网页内容粘贴喂给模型' : 'Pay extra for search APIs and manually paste web pages into chat'}</td>
                  <td class="compare-highlight">${isZH ? '内置免 API Key 9 引擎自动回退联网 + 原生 MCP（含写入审批）' : 'Built-in zero-key 9-engine web search + native MCP with write-approval gates'}</td>
                </tr>
                <tr>
                  <td><strong>${isZH ? '录演示视频并剔除中间卡顿' : 'Record & Trim Product Demos'}</strong></td>
                  <td>${isZH ? '录完导出大文件 → 再开剪辑软件切段 → 再开工具转 GIF' : 'Record raw video → open separate NLE to trim → convert to GIF'}</td>
                  <td class="compare-highlight">${isZH ? '录完秒进内置工作台多段剔除、画框美化并 GPU 硬件直出 MP4/GIF' : 'Records straight into built-in multi-segment trimmer with GPU MP4/HEVC/MOV/GIF export'}</td>
                </tr>
                <tr>
                  <td><strong>${isZH ? '隐私安全与平台体验' : 'Privacy & Native Parity'}</strong></td>
                  <td>${isZH ? '多个云账号 + 多份订阅费，跨系统体验割裂且占满内存' : 'Multiple cloud accounts, multiple subscriptions, heavy Electron bloat'}</td>
                  <td class="compare-highlight">${isZH ? '零账号本地优先，BYOK 直连自有模型，macOS + Windows 11 双端原生' : 'Zero accounts, local-first SQLite, BYOK direct to your models, native on macOS & Win11'}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </section>

      <!-- 6. Docs / Changelog / Dual-Platform Download Hub -->
      <section class="section section-alt" id="download">
        <div class="container reveal">
          <div class="portal-grid">
            <a href="./docs.html" class="portal-card">
              <div>
                <div class="portal-card-head">
                  <span class="portal-card-icon">${ICONS.book}</span>
                  <h3>${isZH ? '完整产品文档与配置指南' : 'Full Documentation & Guides'}</h3>
                </div>
                <p>${isZH ? '涵盖安装授权、大模型与 Keychain 配置、免 Key 联网搜索、MCP 扩展接入与全部偏好设置详解。' : 'Step-by-step guides covering installation, LLM providers, web search, MCP extensions & detailed preferences.'}</p>
              </div>
              <span class="doc-jump-link">${isZH ? '进入文档中心 →' : 'Browse Docs →'}</span>
            </a>

            <a href="./changelog.html" class="portal-card">
              <div>
                <div class="portal-card-head">
                  <span class="portal-card-icon">${ICONS.rocket}</span>
                  <h3>${isZH ? '版本更新日志' : 'Release Changelog'}</h3>
                </div>
                <p>${isZH ? '追溯从双栏离线 OCR、超级剪贴板、录屏工作台、60fps 滚动长图到 6 套玻璃主题与 Windows 11 双端同步的完整演进。' : 'Track every milestone from offline OCR and Super Clipboard to Screen Recording, Scroll Capture & Windows 11 parity.'}</p>
              </div>
              <span class="doc-jump-link">${isZH ? '查看更新说明 →' : 'View Changelog →'}</span>
            </a>

            <a href="./docs.html#shortcuts" class="portal-card">
              <div>
                <div class="portal-card-head">
                  <span class="portal-card-icon">${ICONS.keyboard}</span>
                  <h3>${isZH ? '全键盘快捷键速查' : 'Keyboard Shortcuts Reference'}</h3>
                </div>
                <p>${isZH ? '8 组全局核心工作流热键与标注/剪贴板/录屏页内快捷键全表，均支持在客户端中自由录制改键。' : 'Complete reference for all 8 global hotkeys plus in-app shortcuts, all freely customizable.'}</p>
              </div>
              <span class="doc-jump-link">${isZH ? '查看快捷键表 →' : 'Open Shortcuts →'}</span>
            </a>
          </div>

          <div class="download-banner">
            <div>
              <h2>${isZH ? '立即体验 ScreenMind 原生双端套件' : 'Get ScreenMind Native Suite'}</h2>
              <p>${isZH ? '无账号绑定、无订阅捆绑，自带你熟悉的 AI 模型即可即刻开工。' : 'No accounts, no recurring lock-in — bring your own models and start immediately.'}</p>
              <div class="download-os-badges">
                <span class="download-os-badge">macOS 14+ · Apple Silicon · Swift 6</span>
                <span class="download-os-badge">Windows 11 x64 · Rust + Tauri 2</span>
              </div>
            </div>
            <div class="download-actions">
              <a href="https://github.com/obolicaca/ScreenMind/releases" target="_blank" rel="noopener noreferrer" class="btn-primary">
                <span>${isZH ? '前往 GitHub Releases 下载' : 'Download on GitHub Releases'}</span>
                <span aria-hidden="true">↗</span>
              </a>
              <button type="button" class="btn-secondary" id="copy-run-cmd-btn">
                ${isZH ? '复制源码构建命令' : 'Copy Build Command'}
              </button>
            </div>
          </div>
        </div>
      </section>
    `;

    const heroDeck = document.getElementById('hero-live-deck');
    if (heroDeck) bindHeroDeck(heroDeck);

    PROTOS.bindInteractive(root, updatePrototypesInPlace);
    setupObservers(root);

    const copyBtn = document.getElementById('copy-run-cmd-btn');
    if (copyBtn) {
      copyBtn.addEventListener('click', () => {
        SITE.copyText(
          'swift build && ./scripts/run.sh',
          isZH ? '已复制 macOS 构建启动命令' : 'Copied macOS build & run command'
        );
      });
    }

    requestAnimationFrame(() => PROTOS.fitAllStages(root));
  }

  function init() {
    SITE.mountShell('home');
    renderHome();
    window.__smRerenderHomeProtos = updatePrototypesInPlace;
    SITE.onLangChange(() => renderHome());
    SITE.onThemeChange(() => {
      updatePrototypesInPlace();
      PROTOS.refreshModal();
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
