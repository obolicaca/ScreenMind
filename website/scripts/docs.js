(function () {
  'use strict';

  const SITE = window.ScreenMindSite;

  const DOC_GROUPS = [
    {
      id: 'getting-started',
      zh: '开始使用',
      en: 'Getting Started',
      items: ['quickstart']
    },
    {
      id: 'core-features',
      zh: '核心功能指南',
      en: 'Core Features',
      items: ['capture', 'ocr-ai', 'active-window', 'clipboard', 'recording']
    },
    {
      id: 'ai-and-extensions',
      zh: 'AI、搜索与扩展',
      en: 'AI, Search & MCP',
      items: ['models', 'web-search', 'mcp']
    },
    {
      id: 'reference',
      zh: '自定义与参考',
      en: 'Reference',
      items: ['shortcuts', 'privacy-faq']
    }
  ];

  const DOCS = {
    quickstart: {
      groupZh: '开始使用',
      groupEn: 'Getting Started',
      titleZh: '快速开始与安装授权',
      titleEn: 'Quick Start & Permissions',
      leadZh: '三分钟完成 ScreenMind 安装、macOS 系统权限授权与首个工作流体验。',
      leadEn: 'Install ScreenMind, grant macOS permissions, and run your first workflow in three minutes.',
      htmlZh: `
        <h2 id="requirements">系统要求</h2>
        <ul>
          <li><strong>操作系统</strong>：macOS 14.0 (Sonoma) 及以上版本</li>
          <li><strong>芯片架构</strong>：Apple Silicon（<code>arm64</code>，M1 / M2 / M3 / M4 全系原生运行）</li>
          <li><strong>运行形态</strong>：原生菜单栏应用（<code>LSUIElement</code>），常驻右上角菜单栏，零 Electron 内存负担</li>
        </ul>

        <h2 id="install">安装方式</h2>
        <h3>方式一：直接下载 DMG 安装（推荐）</h3>
        <ol>
          <li>前往 GitHub Releases 下载最新 <code>ScreenMind-arm64.dmg</code> 镜像。</li>
          <li>双击打开镜像，将 <code>ScreenMind.app</code> 拖入 <code>Applications</code>（应用程序）文件夹。</li>
          <li>启动后，macOS 右上角菜单栏会出现 ScreenMind 灵焰图标，点击即可打开 312pt 控制中心。</li>
        </ol>

        <h3>方式二：从源码一键编译运行</h3>
        <pre><code>git clone https://github.com/&lt;your-org&gt;/ScreenMind.git
cd ScreenMind
./scripts/run.sh</code></pre>

        <figure class="docs-figure" data-lightbox-src="./assets/screenshots/menubar-control-center.png" data-lightbox-cap="ScreenMind 312pt 原生菜单栏控制中心">
          <img src="./assets/screenshots/menubar-control-center.png" alt="ScreenMind Menu Bar Control Center" />
          <figcaption><span>ScreenMind 菜单栏控制中心：顶部右侧显示系统权限就绪状态</span><span>点击放大 ↗</span></figcaption>
        </figure>

        <h2 id="permissions">首次权限授权说明</h2>
        <p>为保障截图、全局热键、超级剪贴板单击直贴与录屏正常工作，请在「偏好设置 → 系统权限」按需开启以下 macOS 权限：</p>
        <div class="docs-table-wrap">
          <table class="docs-table">
            <thead><tr><th>权限项</th><th>用途说明</th><th>是否必需</th></tr></thead>
            <tbody>
              <tr><td><strong>屏幕录制</strong></td><td>供 <code>ScreenCaptureKit</code> 采集屏幕截图、窗口快照、滚动长图与视频录制</td><td>必需</td></tr>
              <tr><td><strong>辅助功能</strong></td><td>支持超级剪贴板单击直贴到目标输入框、以及滚动长截图的自动滚轮推进</td><td>推荐（不开启也可手动复制/手动滚动）</td></tr>
              <tr><td><strong>麦克风</strong></td><td>用于屏幕录制时同步录入人声讲解，以及 AI 输入框离线语音输入</td><td>按需开启</td></tr>
            </tbody>
          </table>
        </div>

        <div class="docs-callout">
          <div class="docs-callout-title">提示：离线功能开箱即用</div>
          即使暂未填写任何大模型 API Key，你也可以立即使用 <strong>截图与标注、滚动长截图、桌面贴图、100% 离线 Vision OCR、超级剪贴板（含图内 OCR 搜图）及录屏剪辑导出</strong> 全部本地功能。
        </div>
      `,
      htmlEn: `
        <h2 id="requirements">System Requirements</h2>
        <ul>
          <li><strong>OS</strong>: macOS 14.0 (Sonoma) or later</li>
          <li><strong>Architecture</strong>: Apple Silicon (<code>arm64</code> — M1 / M2 / M3 / M4 native)</li>
          <li><strong>Form Factor</strong>: Native menu bar utility (<code>LSUIElement</code>), zero Electron overhead</li>
        </ul>

        <h2 id="install">Installation</h2>
        <h3>Option 1: Download DMG (Recommended)</h3>
        <ol>
          <li>Download the latest <code>ScreenMind-arm64.dmg</code> from GitHub Releases.</li>
          <li>Drag <code>ScreenMind.app</code> into your <code>Applications</code> folder and launch it.</li>
          <li>Click the flame icon in your macOS menu bar to open the 312pt Control Center.</li>
        </ol>

        <h3>Option 2: Build from Source</h3>
        <pre><code>git clone https://github.com/&lt;your-org&gt;/ScreenMind.git
cd ScreenMind
./scripts/run.sh</code></pre>

        <figure class="docs-figure" data-lightbox-src="./assets/screenshots/menubar-control-center.png" data-lightbox-cap="ScreenMind 312pt Native Menu Bar Control Center">
          <img src="./assets/screenshots/menubar-control-center.png" alt="ScreenMind Menu Bar Control Center" />
          <figcaption><span>ScreenMind Menu Bar Control Center with live permission indicator</span><span>Zoom ↗</span></figcaption>
        </figure>

        <h2 id="permissions">macOS Permissions</h2>
        <div class="docs-table-wrap">
          <table class="docs-table">
            <thead><tr><th>Permission</th><th>Purpose</th><th>Requirement</th></tr></thead>
            <tbody>
              <tr><td><strong>Screen Recording</strong></td><td>Enables <code>ScreenCaptureKit</code> capture for screenshots, scroll stitching, and screen recording</td><td>Required</td></tr>
              <tr><td><strong>Accessibility</strong></td><td>Powers Super Clipboard single-click paste at cursor and auto-scroll capture</td><td>Recommended</td></tr>
              <tr><td><strong>Microphone</strong></td><td>Records voiceover during screen capture and powers voice input in AI chat</td><td>Optional</td></tr>
            </tbody>
          </table>
        </div>
      `
    },

    capture: {
      groupZh: '核心功能指南',
      groupEn: 'Core Features',
      titleZh: '截图、双层标注、滚动长截图与贴图',
      titleEn: 'Capture, Markup, Scroll Stitch & Pin',
      leadZh: '融合智能窗口吸附、矢量标注、横/纵向滚动长截图与桌面置顶贴图，一次框选打通全部视觉操作。',
      leadEn: 'Smart window snapping, vector annotations, horizontal/vertical scrolling capture, and frameless desktop pins.',
      htmlZh: `
        <h2 id="selection">智能选区与像素取色</h2>
        <ul>
          <li>按 <code>⇧⌘A</code> 进入全局截图选区，鼠标自动切换为精准十字准星，悬停窗口自动沿 z-order 吸附高亮。</li>
          <li>移动光标时自动跟随 <strong>11×11 像素取色放大镜</strong>，实时显示当前像素的 HEX / RGB 色值；按 <code>⌃⌘C</code> 也可直接唤起屏幕取色器。</li>
          <li>按 <code>⇧⌘D</code>（或菜单栏「重复选区」）直接按上一次的坐标区域快速重截。</li>
        </ul>

        <h2 id="annotation">双层矢量标注与原地富文本编辑</h2>
        <p>框选后弹出无脏底影的悬浮双层工具栏，支持矩形、椭圆、箭头/虚线箭头、画笔、序号标、圆形毛玻璃马赛克、局部橡皮擦与原地富文本文字：</p>
        <ul>
          <li><strong>原地富文本文字</strong>：点击画布即出现无边框文字输入区；按 <code>Enter</code> 直接确认落图，<code>⌘+Enter</code> 或 <code>⇧+Enter</code> 换行。</li>
          <li><strong>二次移动与重编</strong>：确认后的文字标注，<strong>单击拖动边缘</strong>（光标变为四向移动十字）可自由挪动位置；<strong>双击文字</strong>可精准定位光标再次编辑内容。</li>
          <li><strong>滚轮智能分流</strong>：未选标注工具时滚轮缩放画布；选中标注或绘制工具下滚轮直接调粗细/字号/模糊半径；任意状态下按住 <code>⌘ + 滚轮</code> 强制缩放画布，互不冲突。</li>
        </ul>

        <h2 id="scroll-capture">滚动长截图（横向 + 纵向）与图像编辑工作台</h2>
        <ol>
          <li>在截图工具栏点击「滚动截图」图标，选区内部自动变为<strong>透明且鼠标穿透</strong>，底部弹出精简浮动控制条。</li>
          <li><strong>手动滚动（免辅助功能权限）</strong>或点击<strong>自动滚动</strong>按钮，系统采用多尺度条带匹配实时对齐拼接，自动忽略右侧系统滚动条并去重固定顶栏/底栏。</li>
          <li>点击 <code>✓</code> 完成后直接进入<strong>长图编辑与分割工作台</strong>，支持二次标注、精确裁剪、按高度均分切图、一键复制或通过「一键保存 / 另存为…」导出 PNG / JPG。</li>
        </ol>

        <h2 id="pin">桌面置顶贴图（Pin）</h2>
        <ul>
          <li>在截图工具条点击「贴图」或按 <code>⌥⌘P</code>，即可将当前截图以无边框卡片置顶浮在所有窗口之上。</li>
          <li>滚轮缩放大小、拖动移动位置；按 <code>Space</code> 即可在贴图原地直接开启完整标注工具条做二次修改；右键支持复制、保存、送入 OCR / AI、灰度化、透明度调节与销毁。</li>
        </ul>
      `,
      htmlEn: `
        <h2 id="selection">Smart Selection & Eyedropper</h2>
        <ul>
          <li>Press <code>⇧⌘A</code> to enter capture mode with immediate crosshair cursor and automatic window snapping.</li>
          <li>An 11×11 pixel magnifier tracks your pointer with live HEX/RGB values; press <code>⌃⌘C</code> for standalone eyedropper mode.</li>
        </ul>
        <h2 id="annotation">Vector Markup & Inline Rich Text</h2>
        <ul>
          <li>Supports rectangle, ellipse, arrow, freehand pen, step badges, circular frosted blur, partial eraser, and inline rich text.</li>
          <li>Press <code>Enter</code> to commit text, <code>⌘+Enter</code> / <code>⇧+Enter</code> for newlines; drag borders to move, double-click to re-edit at the exact caret position.</li>
          <li>Smart scroll-wheel routing: scroll adjusts stroke/font/blur size when editing annotations, zooms the canvas when browsing, and <code>⌘ + Scroll</code> always zooms.</li>
        </ul>
        <h2 id="scroll-capture">Scrolling Capture & Long Image Studio</h2>
        <ul>
          <li>Click the Scroll Capture button on the toolbar to make the region click-through and stitch vertical or horizontal content seamlessly (automatically deduplicating sticky headers and scrollbars).</li>
          <li>Finish directly into the unified Long Image Studio for markup, cropping, splitting, pinning, OCR/AI handoff, or PNG/JPG export.</li>
        </ul>
        <h2 id="pin">Desktop Pins</h2>
        <p>Press <code>⌥⌘P</code> to float any capture above all windows. Press <code>Space</code> on a pin to annotate in place without leaving your workspace.</p>
      `
    },

    'ocr-ai': {
      groupZh: '核心功能指南',
      groupEn: 'Core Features',
      titleZh: '双栏离线 OCR、翻译对照与多模态 AI 问答',
      titleEn: 'Split Offline OCR, Translation & AI Chat',
      leadZh: '1:1 等宽双栏工作台：左侧离线 Vision 识字与原图对照，右侧多模态 AI 流式对话、翻译与工具调用。',
      leadEn: 'A 1:1 dual-pane workbench pairing offline Apple Vision OCR with multimodal AI streaming, translation, and tools.',
      htmlZh: `
        <figure class="docs-figure" data-lightbox-src="./assets/screenshots/ocr-ai-split.png" data-lightbox-cap="ScreenMind 1:1 双栏 OCR 与 AI 问答工作台">
          <img src="./assets/screenshots/ocr-ai-split.png" alt="ScreenMind Dual-Pane OCR and AI Workbench" />
          <figcaption><span>左侧离线 Vision OCR + 原始截图对照，右侧多模态 AI 问答与快捷指令</span><span>点击放大 ↗</span></figcaption>
        </figure>

        <h2 id="ocr-left">左栏：100% 离线 Apple Vision OCR</h2>
        <ul>
          <li>按 <code>⇧⌘O</code> 框选任意区域，松手即调用系统原生 <code>VNRecognizeTextRequest (.accurate)</code> 离线识别中/繁/英/日/韩文字，无需联网、毫秒出结果。</li>
          <li><strong>原始截图对照</strong>：默认上图下文展示原图，点击原图可在内置编辑器中放大预览、裁剪或标注，修改后实时同步回左栏并支持重新识别。</li>
          <li><strong>文本清洗与视图模式</strong>：支持「智能合并断行」「代码块等宽视图」「全文查找」「朗读」以及「切换视觉模型（VLM）增强识别复杂公式与表格」。</li>
        </ul>

        <h2 id="ai-right">右栏：原生多模态 AI Agent 对话体验</h2>
        <ul>
          <li><strong>上下文自动智能判断</strong>：无需手动勾选附件芯片，Agent 会根据你的问题相关性自主决定是否引用当前截图与 OCR 文本；也可直接 <code>⌘V</code> 贴图或从 Finder 拖入图片/代码/文档文件。</li>
          <li><strong>斜杠指令 <code>/</code></strong>：在输入框键入 <code>/</code> 弹出快捷指令菜单，支持方向键选择、拼音过滤与自定义快捷提示词（兼容中文输入法，选词不误触发）。</li>
          <li><strong>流式阅读与思考计时</strong>：支持推理模型流式展示思考过程与用时统计（正文输出后自动折叠）；生成期间向上翻阅历史自动暂停滚底并浮现「↓ 回到最新」。</li>
          <li><strong>高效复用与重答</strong>：代码块一键复制、Markdown 表格一键复制（TSV/Markdown）、用户消息支持「编辑重发」、AI 回复支持「一键换模型重答」、历史会话支持关键词搜索/置顶/导出 <code>.md</code>。</li>
        </ul>

        <h2 id="translate">翻译对照模式</h2>
        <p>点击顶栏中轴的「翻译对照」即可将右栏切换为多语种逐段翻译界面，与左侧原文 1:1 并排阅读，支持一键复制译文或切回 AI 问答继续追问。</p>
      `,
      htmlEn: `
        <figure class="docs-figure" data-lightbox-src="./assets/screenshots/ocr-ai-split.png" data-lightbox-cap="ScreenMind 1:1 Split OCR & AI Workbench">
          <img src="./assets/screenshots/ocr-ai-split.png" alt="ScreenMind Dual-Pane OCR and AI Workbench" />
          <figcaption><span>Left: offline Vision OCR & source capture · Right: multimodal AI chat & slash commands</span><span>Zoom ↗</span></figcaption>
        </figure>
        <h2 id="ocr-left">Left Pane: 100% Offline Apple Vision OCR</h2>
        <ul>
          <li>Press <code>⇧⌘O</code> to capture and recognize Chinese, English, Japanese, and Korean text completely offline.</li>
          <li>Click the source image preview to crop or annotate in place; changes sync back immediately.</li>
          <li>Switch to monospace code mode, smart line merge, or VLM-enhanced OCR for complex formulas and tables.</li>
        </ul>
        <h2 id="ai-right">Right Pane: Multimodal AI Agent Workbench</h2>
        <ul>
          <li>Type <code>/</code> for slash commands, paste images with <code>⌘V</code>, or drag-and-drop images and code files directly into the composer.</li>
          <li>Live reasoning timer with auto-collapse, smart auto-scroll pause with jump-to-bottom pill, one-click code & table copy, edit-and-resend, re-answer with another model, and searchable Markdown history export.</li>
        </ul>
      `
    },

    'active-window': {
      groupZh: '核心功能指南',
      groupEn: 'Core Features',
      titleZh: '抓当前活动窗口悬浮问 AI',
      titleEn: 'Active Window Floating AI',
      leadZh: '按下 ⌥⌘A，无需框选、无需切屏，直接在当前窗口上方浮出 AI 卡片秒问屏幕内容。',
      leadEn: 'Press ⌥⌘A to silently capture your active window and ask AI in a compact floating card without leaving context.',
      htmlZh: `
        <figure class="docs-figure" style="max-width:480px;" data-lightbox-src="./assets/screenshots/active-window-ai.jpg" data-lightbox-cap="⌥⌘A 抓当前活动窗口悬浮 AI 卡片">
          <img src="./assets/screenshots/active-window-ai.jpg" alt="ScreenMind Active Window AI" />
          <figcaption><span>自动静默捕获当前窗口画面与离线 OCR 文本，支持一键快捷提问</span><span>点击放大 ↗</span></figcaption>
        </figure>

        <h2 id="workflow">典型使用场景</h2>
        <ul>
          <li><strong>IDE / 终端报错诊断</strong>：看到满屏红色堆栈时按 <code>⌥⌘A</code> → 点「诊断报错」，无需复制日志直接获得根因与修复代码。</li>
          <li><strong>长文档/论文/网页速读</strong>：阅读英文文档或财报时按 <code>⌥⌘A</code> → 点「总结要点」或「提取表格」。</li>
          <li><strong>无损展开至双栏深聊</strong>：需要对比原文、多轮追问或挂载更多文件时，点击右上角「展开至双栏问答 ↗」，完整迁移当前截图、OCR 与对话记录。</li>
          <li><strong>最小化至程序坞</strong>：点击左上角黄色最小化按钮可收纳至 Dock，点击程序坞中的 ScreenMind 主题图标即可原样唤回。</li>
        </ul>
      `,
      htmlEn: `
        <figure class="docs-figure" style="max-width:480px;" data-lightbox-src="./assets/screenshots/active-window-ai.jpg" data-lightbox-cap="⌥⌘A Active Window Floating AI Card">
          <img src="./assets/screenshots/active-window-ai.jpg" alt="ScreenMind Active Window AI" />
          <figcaption><span>Silent active-window capture + offline OCR in a compact floating card</span><span>Zoom ↗</span></figcaption>
        </figure>
        <h2 id="workflow">Key Workflows</h2>
        <ul>
          <li>Press <code>⌥⌘A</code> over any IDE error, spreadsheet, or document and hit Summarize, Explain Code, Diagnose Error, or Extract Table.</li>
          <li>Click <strong>Expand to Split View ↗</strong> to migrate the exact conversation and image context into the dual-pane workbench.</li>
          <li>Minimize directly to the macOS Dock and restore anytime with a single click.</li>
        </ul>
      `
    },

    clipboard: {
      groupZh: '核心功能指南',
      groupEn: 'Core Features',
      titleZh: '超级剪贴板与 SQLite FTS5 搜图',
      titleEn: 'Super Clipboard & Image OCR Search',
      leadZh: '按 ⇧⌘V 唤出本地剪贴板记忆库：全文秒搜、图内 OCR 搜截图、单击直接贴回原光标、自动过滤密码应用。',
      leadEn: 'Press ⇧⌘V for local SQLite FTS5 clipboard history with background image OCR search, click-to-paste, and privacy filtering.',
      htmlZh: `
        <figure class="docs-figure" data-lightbox-src="./assets/screenshots/super-clipboard.jpg" data-lightbox-cap="ScreenMind 超级剪贴板（支持全屏展开、图内 OCR 徽标与时间排序）">
          <img src="./assets/screenshots/super-clipboard.jpg" alt="ScreenMind Super Clipboard" />
          <figcaption><span>支持 480pt 紧凑模式、960pt 双栏详情及全屏铺满，图片行带 OCR 检索徽标</span><span>点击放大 ↗</span></figcaption>
        </figure>

        <h2 id="fts5-ocr">SQLite FTS5 毫秒检索 + 后台图片 OCR</h2>
        <ul>
          <li>所有文本、代码、链接、文件与图片均采用 <code>SHA-256</code> 去重并存入本地 SQLite WAL 数据库，通过 FTS5 <code>trigram</code> 倒排索引实现中英文毫秒级子串检索。</li>
          <li>每当你复制或截取一张图片时，后台串行队列会自动调用离线 Apple Vision 识别图内文字并写入索引——以后只需输入截图里出现过的任意关键词即可搜出原图。</li>
        </ul>

        <h2 id="click-paste">单击直贴不抢光标 & 双时间排序</h2>
        <ul>
          <li><strong>单击直接输入</strong>：当光标停留在任意应用输入框时，唤出超级剪贴板并<strong>单击某一条目</strong>，内容将直接输入到原光标处（非激活面板设计，不抢输入焦点；支持 <code>⌥1–⌥9</code> 键盘瞬贴）。</li>
          <li><strong>双排序模式</strong>：顶栏时间筛选菜单支持在「<strong>加入时间</strong>（按入库先后稳定排列）」与「<strong>最近使用</strong>（点击即置顶至首位）」之间自由切换。</li>
          <li><strong>生态联动</strong>：选中条目支持右键直接下载导出、点击图片放大标注并同步更新、或勾选多条一键「送入 AI」综合分析。</li>
        </ul>

        <h2 id="privacy-filter">隐私应用自动过滤</h2>
        <p>默认拦截系统标记为 <code>ConcealedType</code> / <code>TransientType</code> 的敏感剪贴板，以及 1Password、macOS 钥匙串等隐私应用；你也可以在「偏好设置 → 剪贴板」自由增删黑名单应用与保留周期。</p>
      `,
      htmlEn: `
        <figure class="docs-figure" data-lightbox-src="./assets/screenshots/super-clipboard.jpg" data-lightbox-cap="ScreenMind Super Clipboard">
          <img src="./assets/screenshots/super-clipboard.jpg" alt="ScreenMind Super Clipboard" />
          <figcaption><span>Expandable 480pt / 960pt / full-width layout with image OCR badges</span><span>Zoom ↗</span></figcaption>
        </figure>
        <h2 id="fts5-ocr">SQLite FTS5 + Background Image OCR</h2>
        <p>Every text snippet, code block, link, and screenshot is deduplicated via SHA-256 in local SQLite. Images are OCR'd offline in the background so you can search inside screenshots by keyword.</p>
        <h2 id="click-paste">Click-to-Paste & Dual Time Sorting</h2>
        <ul>
          <li>Clicking an item pastes directly into your active cursor without stealing focus (<code>⌥1–⌥9</code> also supported).</li>
          <li>Switch between <strong>Added Time</strong> (stable chronological order) and <strong>Recently Used</strong> (bumps clicked items to top).</li>
          <li>Right-click any item to export directly, click images to annotate in place, or multi-select items to send to AI.</li>
        </ul>
      `
    },

    recording: {
      groupZh: '核心功能指南',
      groupEn: 'Core Features',
      titleZh: '屏幕录制、多段剪辑与导出',
      titleEn: 'Screen Recording & Multi-Segment Editor',
      leadZh: '基于 ScreenCaptureKit 与 VideoToolbox，免虚拟声卡录制系统声音，录完直接多段剪辑、画框美化并硬件导出。',
      leadEn: 'Driverless system audio recording via ScreenCaptureKit, live annotations, multi-segment trimming, and hardware MP4/HEVC/MOV/GIF export.',
      htmlZh: `
        <h2 id="record-setup">阶段一：选区与录制参数</h2>
        <ul>
          <li>按 <code>⇧⌘R</code> 进入录屏选区，支持自由拖拽选区、智能窗口吸附与 16:9 / 4:3 / 9:16 等常用比例预设。</li>
          <li>录前参数条可一键开关：<strong>系统内录声音</strong>（macOS 14+ 原生采集，无需安装 BlackHole 等虚拟声卡）、<strong>麦克风人声</strong>、<strong>帧率（30 / 60 fps）</strong>及点击波纹/按键气泡特效。</li>
        </ul>

        <h2 id="record-live">阶段二：录制中悬浮 HUD 与实时圈注</h2>
        <ul>
          <li>3-2-1 倒计时后开始录制，红框与控制 HUD 自动排除在画面外（绝不入画）。</li>
          <li>支持随时暂停/继续（三轨时间戳零漂移对齐），并可在录制过程中直接使用临时画笔在屏幕上圈注讲解重点。</li>
        </ul>

        <h2 id="record-studio">阶段三：1:1 多段剪辑与硬件加速导出</h2>
        <ul>
          <li>结束录制后自动进入内置剪辑工作台：按 <code>S</code> 在任意时间点无损切分片段，一键剔除中间卡顿/等待片段，并支持 <code>0.5× – 4×</code> 共 9 档倍速。</li>
          <li>内置 <strong>Metal 画框美化</strong>（背景渐变底框、圆角、阴影与 <code>0–48px</code> 留白），右侧实时预估导出体积。</li>
          <li>支持 VideoToolbox 硬件编码导出 <strong>MP4 (H.264) / HEVC / MOV</strong> 与带帧差去重减重的 <strong>GIF</strong>，导出成品自动入库超级剪贴板，且支持抓取当前视频帧直接贴图、OCR 或问 AI。</li>
        </ul>
      `,
      htmlEn: `
        <h2 id="record-setup">Stage 1: Region & Audio Setup</h2>
        <p>Press <code>⇧⌘R</code> to select a custom region, snap to a window, or pick aspect presets. Toggle driverless system audio, microphone, 30/60 fps, and click/keystroke overlays.</p>
        <h2 id="record-live">Stage 2: Live HUD & On-Screen Drawing</h2>
        <p>The recording frame and HUD are excluded from capture. Pause/resume with zero audio drift and draw temporary highlights live while explaining.</p>
        <h2 id="record-studio">Stage 3: Multi-Segment Trimming & Hardware Export</h2>
        <p>Split clips with <code>S</code>, remove dead pauses, choose from 9 speed presets, add Metal-accelerated frames/padding, and export MP4/HEVC/MOV or deduplicated GIF directly to disk and Super Clipboard.</p>
      `
    },

    models: {
      groupZh: 'AI、搜索与扩展',
      groupEn: 'AI, Search & MCP',
      titleZh: '大模型配置与 Keychain 密钥安全',
      titleEn: 'LLM Providers & Keychain Security',
      leadZh: 'BYOK（自带密钥）直连你的模型服务商，支持多模型快速切换，所有密钥 100% 托管在 macOS 钥匙串。',
      leadEn: 'Bring your own API keys or connect local Ollama — switch models effortlessly with Keychain-only credential storage.',
      htmlZh: `
        <h2 id="providers">支持的大模型服务商</h2>
        <div class="docs-table-wrap">
          <table class="docs-table">
            <thead><tr><th>服务商类型</th><th>适用模型与协议</th><th>说明</th></tr></thead>
            <tbody>
              <tr><td><strong>OpenAI 兼容接口</strong></td><td>GPT-4o / o3、DeepSeek、DeepSeek、OpenRouter 等</td><td>支持自定义 Base URL、自动拉取 <code>/v1/models</code>、多模态图片、推理过程与工具调用</td></tr>
              <tr><td><strong>Anthropic Claude</strong></td><td>Claude Sonnet / Opus / Haiku</td><td>原生 Messages API 流式输出与多轮 Tool Calling</td></tr>
              <tr><td><strong>Google Gemini</strong></td><td>Gemini 2.5 Pro / Flash 等</td><td>原生流式生成、多模态图像理解与函数调用</td></tr>
              <tr><td><strong>Ollama（本地）</strong></td><td>Qwen / Llama / DeepSeek 本地部署模型</td><td>100% 离线隐私对话，无需 API Key</td></tr>
            </tbody>
          </table>
        </div>

        <h2 id="keychain">Keychain 零明文与免弹窗设计</h2>
        <p>在「偏好设置 → 大模型」中保存的每一项 API Key 都严格写入 macOS 原生 <code>Security.framework</code> Keychain，绝不落盘至 <code>UserDefaults</code>、SQLite 或配置文件，也绝不写入日志。采用签名标记的 v2 静默读取机制，重启应用后零钥匙串弹窗打扰。</p>
      `,
      htmlEn: `
        <h2 id="providers">Supported Model Providers</h2>
        <ul>
          <li><strong>OpenAI-Compatible</strong>: OpenAI, DeepSeek, OpenRouter, or any custom <code>/v1</code> endpoint with auto model discovery.</li>
          <li><strong>Anthropic Claude</strong>, <strong>Google Gemini</strong>, and <strong>Local Ollama</strong> (100% offline).</li>
        </ul>
        <h2 id="keychain">Zero-Plaintext Keychain Storage</h2>
        <p>All API keys live exclusively in macOS Keychain — never in UserDefaults, SQLite, or plain files — using silent v2 reads without repetitive password prompts.</p>
      `
    },

    'web-search': {
      groupZh: 'AI、搜索与扩展',
      groupEn: 'AI, Search & MCP',
      titleZh: '统一联网搜索引擎（免 Key 自动回退）',
      titleEn: 'Unified Web Search (Zero-Key Fallback)',
      leadZh: '无需购买收费搜索 API，内置 9 大搜索引擎自动回退与中文垂直意图路由，统一在设置页拖拽排序。',
      leadEn: 'Built-in 9-engine zero-API-key web search with automatic fallback, vertical routing, and drag-to-reorder priority.',
      htmlZh: `
        <h2 id="how-search-works">工作原理：Agent 原生调用 <code>web_search</code></h2>
        <p>当在 AI 对话顶栏开启「🌐 联网」开关后，Agent 会自动获得原生 <code>web_search</code> 工具。模型判断需要查询实时资讯、天气、文档或报错时，会自动构造关键词并按你设定的搜索引擎优先级依次检索，将真实网页摘要与 <code>[1][2]</code> 来源引用角标整合进回答。</p>

        <h2 id="builtin-engines">内置统一搜索引擎清单</h2>
        <ul>
          <li><strong>5 大通用免 Key 引擎</strong>：Bing、Brave、Google、DuckDuckGo、百度（均支持反爬拦截检测与自动回退下一个引擎）。</li>
          <li><strong>4 大中文垂直扩展引擎</strong>：360 搜索、搜狗微信（公众号文章）、知乎、今日头条。开启「中文垂直意图路由」后，提问含知乎/微信/头条等关键词时自动优先对应垂直引擎，中文查询自动切 <code>cn.bing.com</code>。</li>
          <li><strong>API 与自托管引擎</strong>：同时支持 Tavily AI Search、Perplexity Sonar、Brave Search API、本地 SearXNG、MCP 搜索工具及任意自定义 URL 模板引擎。</li>
        </ul>

        <div class="docs-callout">
          <div class="docs-callout-title">统一拖拽排优</div>
          在「偏好设置 → 搜索与联网」中，所有免 Key、垂直、API、自托管与自定义引擎全部整合在同一张列表里，直接拖拽调整顺序即可决定首选与回退链路，并支持单引擎点击「测试」验证连通性。
        </div>
      `,
      htmlEn: `
        <h2 id="how-search-works">How Native <code>web_search</code> Works</h2>
        <p>Toggle the globe button in AI Chat to expose the native <code>web_search</code> tool. The Agent automatically queries real web results using your configured engine order and cites sources with <code>[1][2]</code> links.</p>
        <h2 id="builtin-engines">Unified Engine List</h2>
        <ul>
          <li><strong>5 General Zero-Key Engines</strong>: Bing, Brave, Google, DuckDuckGo, Baidu with automatic fallback when blocked.</li>
          <li><strong>4 Chinese Vertical Engines</strong>: 360 Search, Sogou WeChat, Zhihu, Toutiao with intent routing.</li>
          <li><strong>API & Custom Engines</strong>: Tavily, Perplexity Sonar, Brave API, SearXNG, MCP Search, or custom URL + extract engines — all reorderable in one unified list.</li>
        </ul>
      `
    },

    mcp: {
      groupZh: 'AI、搜索与扩展',
      groupEn: 'AI, Search & MCP',
      titleZh: 'MCP 扩展协议与浏览器 OAuth 2.1',
      titleEn: 'MCP Protocol & Browser OAuth 2.1',
      leadZh: '零第三方依赖原生 MCP 客户端，支持 streamable-http / SSE / STDIO、一键导入 JSON、浏览器 OAuth 2.1 授权与写入确认。',
      leadEn: 'Zero-dependency native MCP client supporting streamable-http, SSE, STDIO, JSON import, browser OAuth 2.1 PKCE, and write approvals.',
      htmlZh: `
        <h2 id="mcp-transports">支持的三种传输协议</h2>
        <ul>
          <li><strong>Streamable HTTP</strong>：新版远程 MCP 标准协议，支持会话保持、Bearer Token 与自定义 Headers。</li>
          <li><strong>SSE（Legacy HTTP + SSE）</strong>：完整兼容旧版远程 MCP 端点握手与事件流。</li>
          <li><strong>STDIO（本地命令行）</strong>：自动补全 Homebrew / nvm / volta / local bin 路径，解决 macOS 双击 <code>.app</code> 找不到 <code>npx</code> / <code>uvx</code> / <code>node</code> 的痛点，退出应用时同步彻底清理子进程。</li>
        </ul>

        <h2 id="mcp-json">两步式导入 <code>mcp.json</code></h2>
        <p>在「偏好设置 → MCP 扩展」点击「导入 JSON」，支持粘贴或上传 Claude Desktop / Cursor / Windsurf 标准配置，先预览解析结果与密钥托管项数，确认后再写入并自动连接：</p>
        <pre><code>{
  "mcpServers": {
    "filesystem": {
      "command": "npx",
      "args": ["-y", "@modelcontextprotocol/server-filesystem", "/Users/you/Documents"]
    },
    "github": {
      "url": "https://api.githubcopilot.com/mcp/",
      "headers": {
        "Authorization": "Bearer YOUR_TOKEN"
      }
    }
  }
}</code></pre>
        <p>导入时，含 <code>Authorization</code>、<code>token</code>、<code>secret</code>、<code>key</code> 的敏感字段会自动剥离并转存至 macOS Keychain，绝不以明文留存在本地配置中。</p>

        <h2 id="mcp-oauth">浏览器 OAuth 2.1 + PKCE 登录</h2>
        <p>当远程 MCP 服务器返回 <code>401 Unauthorized</code> 或认证方式设为「OAuth 浏览器登录」时，卡片右侧会直接出现「<strong>进行身份验证</strong>」按钮：点击后自动发现授权元数据、启动本地 <code>127.0.0.1</code> 临时回调监听并拉起默认浏览器完成登录，获取的 <code>access_token</code> / <code>refresh_token</code> 仅存 Keychain 并支持静默续期。</p>

        <h2 id="mcp-safety">单工具开关与写入类确认门禁</h2>
        <ul>
          <li>展开任意服务器卡片可逐个启用或禁用单个工具，避免无关工具挤占模型上下文。</li>
          <li>开启顶部「写入前确认」后，模型调用删除、修改、发帖、建 Issue 等写入类 MCP 工具时，会在对话流中弹出内嵌确认卡片，由你决定「允许一次 / 本会话允许 / 拒绝」。</li>
        </ul>
      `,
      htmlEn: `
        <h2 id="mcp-transports">Three Native Transports</h2>
        <ul>
          <li><strong>Streamable HTTP</strong> & <strong>SSE</strong>: Remote MCP with Bearer Token, custom headers, and automatic Keychain secret stripping.</li>
          <li><strong>STDIO</strong>: Auto-augments macOS PATH (<code>/opt/homebrew/bin</code>, <code>~/.nvm</code>, etc.) so <code>npx</code> / <code>uvx</code> work reliably from a bundled <code>.app</code>, with clean child process termination on quit.</li>
        </ul>
        <h2 id="mcp-json">Two-Step JSON Import</h2>
        <p>Paste or upload standard Claude Desktop / Cursor / Windsurf <code>mcp.json</code> configs in <strong>Preferences → MCP</strong>, preview parsed servers and Keychain-protected secrets, then confirm to connect.</p>
        <h2 id="mcp-oauth">Browser OAuth 2.1 + PKCE</h2>
        <p>Servers returning <code>401</code> show a one-click <strong>Authenticate</strong> button that opens your default browser via local <code>NWListener</code> loopback callback and stores tokens exclusively in Keychain.</p>
        <h2 id="mcp-safety">Per-Tool Toggles & Write Confirmation</h2>
        <p>Toggle individual tools per server to keep prompts lean, and approve or deny mutating tool calls inline directly inside the chat bubble.</p>
      `
    },

    shortcuts: {
      groupZh: '自定义与参考',
      groupEn: 'Reference',
      titleZh: '全局快捷键速查与自定义改键',
      titleEn: 'Keyboard Shortcuts & Customization',
      leadZh: '所有核心功能均支持全键盘触发，并可在「偏好设置 → 快捷键」中录制属于你自己的组合键。',
      leadEn: 'Trigger every capability from the keyboard and rebind any global shortcut in Preferences → Shortcuts.',
      htmlZh: `
        <h2 id="global-shortcuts">默认全局快捷键</h2>
        <div class="docs-table-wrap">
          <table class="docs-table">
            <thead><tr><th>快捷键</th><th>功能</th><th>所属模块</th></tr></thead>
            <tbody>
              <tr><td><code>⇧⌘A</code></td><td>截图、双层矢量标注与滚动长截图</td><td>截图与贴图</td></tr>
              <tr><td><code>⌥⌘P</code></td><td>将剪贴板或选区贴图置顶到桌面（Pin）</td><td>截图与贴图</td></tr>
              <tr><td><code>⌃⌘C</code></td><td>屏幕像素取色放大镜（HEX / RGB）</td><td>截图与贴图</td></tr>
              <tr><td><code>⇧⌘D</code></td><td>按上次区域快速重复截图</td><td>截图与贴图</td></tr>
              <tr><td><code>⇧⌘O</code></td><td>框选并离线 Vision OCR → 打开双栏 AI 问答 / 翻译对照</td><td>OCR 与 AI</td></tr>
              <tr><td><code>⌥⌘A</code></td><td>静默抓取当前活动窗口并唤出悬浮 AI 卡片</td><td>OCR 与 AI</td></tr>
              <tr><td><code>⇧⌘V</code></td><td>打开超级剪贴板（SQLite FTS5 搜索与图内 OCR）</td><td>剪贴板</td></tr>
              <tr><td><code>⇧⌘R</code></td><td>开始屏幕录制（选区 / 全屏 / 多段剪辑导出）</td><td>屏幕录制</td></tr>
            </tbody>
          </table>
        </div>

        <h2 id="in-window-shortcuts">常用窗内快捷键</h2>
        <ul>
          <li><strong>贴图窗内</strong>：按 <code>Space</code> 开启/退出原地标注；<code>⌘S</code> 一键保存；<code>⇧⌘S</code> 另存为；<code>⌘C</code> 复制合成图。</li>
          <li><strong>AI 输入框</strong>：<code>Enter</code> 发送；<code>⇧+Enter</code> 换行；键入 <code>/</code> 唤起斜杠指令；<code>⌘V</code> 直接贴图；<code>⌘I</code> 折叠/展开右侧栏。</li>
          <li><strong>录屏剪辑台</strong>：<code>Space</code> 播放/暂停；<code>S</code> 在播放头处切分片段；<code>F</code> 全屏预览回放。</li>
          <li><strong>超级剪贴板</strong>：<code>⌥1 – ⌥9</code> 快速粘贴对应条目；<code>⌘I</code> 展开/收起右侧详情栏。</li>
        </ul>

        <h2 id="custom-hotkeys">如何自定义快捷键</h2>
        <p>打开「偏好设置 → 快捷键」，点击任意功能右侧的按键录制框，按下新的组合键即可立即生效并自动校验冲突；如需恢复默认，点击「恢复默认快捷键」即可。</p>
      `,
      htmlEn: `
        <h2 id="global-shortcuts">Default Global Shortcuts</h2>
        <div class="docs-table-wrap">
          <table class="docs-table">
            <thead><tr><th>Shortcut</th><th>Action</th><th>Module</th></tr></thead>
            <tbody>
              <tr><td><code>⇧⌘A</code></td><td>Capture region, annotate, or start Scroll Capture</td><td>Capture & Pin</td></tr>
              <tr><td><code>⌥⌘P</code></td><td>Pin capture to desktop</td><td>Capture & Pin</td></tr>
              <tr><td><code>⌃⌘C</code></td><td>Pixel color eyedropper</td><td>Capture & Pin</td></tr>
              <tr><td><code>⇧⌘O</code></td><td>Offline Vision OCR & Dual-Pane AI / Translate</td><td>OCR & AI</td></tr>
              <tr><td><code>⌥⌘A</code></td><td>Capture active window & ask floating AI</td><td>OCR & AI</td></tr>
              <tr><td><code>⇧⌘V</code></td><td>Open Super Clipboard</td><td>Clipboard</td></tr>
              <tr><td><code>⇧⌘R</code></td><td>Start Screen Recording & Trimming Studio</td><td>Recording</td></tr>
            </tbody>
          </table>
        </div>
        <h2 id="custom-hotkeys">Customizing Shortcuts</h2>
        <p>Open <strong>Preferences → Shortcuts</strong>, click any recorder field, and press your preferred key combination to rebind instantly.</p>
      `
    },

    'privacy-faq': {
      groupZh: '自定义与参考',
      groupEn: 'Reference',
      titleZh: '外观主题、隐私架构与常见问题',
      titleEn: 'Themes, Privacy & FAQ',
      leadZh: '了解 ScreenMind 的 6 套原生主题、Dock 最小化行为、本地优先隐私承诺与常见问题解答。',
      leadEn: 'Explore the 6 native themes, Dock minimize/restore behavior, local-first privacy guarantees, and FAQ.',
      htmlZh: `
        <h2 id="themes-logos">6 套内置主题与 2 套应用 Logo</h2>
        <p>在「偏好设置 → 外观与主题」中可实时切换 <strong>2 套经典纯色主题</strong>（苹果极简黑白灰、柑橘冰霜）与 <strong>4 套原生毛玻璃折射主题</strong>（液态冰晶玻璃、云雾亮玻璃、深邃烟熏玻璃、樱雾粉玻璃），以及「灵流 S 焰 / 取景灵焰」2 套 Logo 与简体中文 / English 双语。</p>
        <p>将双栏 OCR、超级剪贴板或抓窗口 AI 最小化时，程序坞（Dock）会自动显示与当前主题实时联动的 ScreenMind 图标，点击即可原样恢复对应窗口。</p>

        <h2 id="privacy">本地优先与隐私保障</h2>
        <ul>
          <li><strong>零账号体系</strong>：无需注册登录，不上传剪贴板历史、本地截图或会话记录至任何云端中转服务器。</li>
          <li><strong>离线识字</strong>：默认 OCR 与剪贴板后台搜图 100% 由本机 Apple Vision 框架完成。</li>
          <li><strong>密钥隔离</strong>：所有大模型 API Key、搜索 API Key、MCP Bearer Token 与 OAuth 令牌全部仅存 macOS Keychain。</li>
        </ul>

        <h2 id="faq">常见问题 FAQ</h2>
        <h3>Q：不配置 AI API Key 也能正常使用吗？</h3>
        <p>可以。截图、双层标注、滚动长截图、贴图、离线 Vision OCR、超级剪贴板（含图内 OCR 搜图）与录屏多段剪辑全部为 100% 本地能力，零配置即可使用。</p>

        <h3>Q：AI 联网搜索需要额外买搜索 API 吗？</h3>
        <p>不需要。ScreenMind 内置 Bing、Brave、Google、DuckDuckGo、百度及 4 个中文垂直引擎，零 API Key 即可开箱联网并自动回退；如果你已有 Tavily / Perplexity / SearXNG 也可在同一列表启用。</p>

        <h3>Q：为什么需要辅助功能权限？不授权会怎样？</h3>
        <p>辅助功能权限仅用于两项增强体验：超级剪贴板「单击直接粘贴到原输入框」和滚动长截图「自动向下滚轮」。不授予也完全不影响使用——剪贴板点击仍会复制到剪贴板，滚动长截图仍支持手动滚轮拼接。</p>
      `,
      htmlEn: `
        <h2 id="themes-logos">6 Built-in Themes & 2 Logos</h2>
        <p>Switch live between 2 solid themes (Apple Monochrome, Citrus Frost) and 4 frosted glass themes (Liquid Crystal, Mist Frosted, Obsidian Smoked, Sakura Mist), plus 2 vector logos and bilingual UI. Minimized windows display a live theme-synced Dock icon.</p>
        <h2 id="privacy">Local-First Privacy Architecture</h2>
        <ul>
          <li>No account required — clipboard history, captures, and chats stay in local SQLite.</li>
          <li>Apple Vision OCR runs 100% offline on Apple Silicon.</li>
          <li>All API keys and MCP OAuth tokens are stored exclusively in macOS Keychain.</li>
        </ul>
        <h2 id="faq">Frequently Asked Questions</h2>
        <h3>Can I use ScreenMind without an AI API key?</h3>
        <p>Yes — capture, markup, scrolling capture, pins, offline Vision OCR, Super Clipboard with image search, and screen recording all work 100% locally without any key.</p>
        <h3>Do I need to pay for a web search API?</h3>
        <p>No — ScreenMind ships with 9 zero-key engines with automatic fallback out of the box, while also supporting Tavily, Perplexity, Brave API, and SearXNG.</p>
      `
    }
  };

  const ALL_IDS = DOC_GROUPS.flatMap((g) => g.items);
  let activeId = 'quickstart';
  let searchQuery = '';

  function resolveInitialId() {
    const hash = window.location.hash.replace(/^#/, '').trim();
    if (hash && DOCS[hash]) return hash;
    return 'quickstart';
  }

  function renderSidebar() {
    const isZH = SITE.state.lang === 'zh';
    const aside = document.getElementById('docs-sidebar');
    const mobileSel = document.getElementById('docs-mobile-select');
    const q = searchQuery.trim().toLowerCase();

    if (aside) {
      aside.innerHTML = `
        <input
          type="search"
          id="docs-search-input"
          class="docs-search-input"
          value="${searchQuery.replace(/"/g, '&quot;')}"
          placeholder="${isZH ? '搜索文档章节或关键词…' : 'Filter docs…'}"
          aria-label="${isZH ? '搜索文档' : 'Filter docs'}"
        />
        ${DOC_GROUPS.map((g) => {
          const matched = g.items.filter((id) => {
            if (!q) return true;
            const d = DOCS[id];
            const hay = (d.titleZh + ' ' + d.titleEn + ' ' + d.leadZh + ' ' + d.leadEn + ' ' + id).toLowerCase();
            return hay.includes(q);
          });
          if (!matched.length) return '';
          return `
            <div class="docs-nav-group">
              <div class="docs-nav-group-title">${isZH ? g.zh : g.en}</div>
              ${matched
                .map((id) => {
                  const d = DOCS[id];
                  return `<button type="button" class="docs-nav-item ${id === activeId ? 'is-active' : ''}" data-doc-id="${id}">${isZH ? d.titleZh : d.titleEn}</button>`;
                })
                .join('')}
            </div>
          `;
        }).join('')}
      `;

      const input = document.getElementById('docs-search-input');
      if (input) {
        input.addEventListener('input', (e) => {
          searchQuery = e.target.value;
          renderSidebar();
          const refreshed = document.getElementById('docs-search-input');
          if (refreshed) {
            refreshed.focus();
            refreshed.setSelectionRange(searchQuery.length, searchQuery.length);
          }
        });
      }

      aside.querySelectorAll('[data-doc-id]').forEach((btn) => {
        btn.addEventListener('click', () => selectDoc(btn.getAttribute('data-doc-id')));
      });
    }

    if (mobileSel) {
      mobileSel.innerHTML = DOC_GROUPS.map(
        (g) => `
        <optgroup label="${isZH ? g.zh : g.en}">
          ${g.items
            .map((id) => `<option value="${id}" ${id === activeId ? 'selected' : ''}>${isZH ? DOCS[id].titleZh : DOCS[id].titleEn}</option>`)
            .join('')}
        </optgroup>
      `
      ).join('');
      mobileSel.onchange = (e) => selectDoc(e.target.value);
    }
  }

  function renderArticle() {
    const isZH = SITE.state.lang === 'zh';
    const doc = DOCS[activeId] || DOCS.quickstart;
    document.title = (isZH ? doc.titleZh : doc.titleEn) + ' — ScreenMind ' + (isZH ? '文档' : 'Docs');

    const idx = ALL_IDS.indexOf(activeId);
    const prevId = idx > 0 ? ALL_IDS[idx - 1] : null;
    const nextId = idx < ALL_IDS.length - 1 ? ALL_IDS[idx + 1] : null;

    const body = document.getElementById('docs-article-body');
    if (body) {
      body.innerHTML = `
        <div class="docs-breadcrumb">${isZH ? '文档' : 'Docs'} / ${isZH ? doc.groupZh : doc.groupEn}</div>
        <h1>${isZH ? doc.titleZh : doc.titleEn}</h1>
        <p class="docs-lead">${isZH ? doc.leadZh : doc.leadEn}</p>
        ${isZH ? doc.htmlZh : doc.htmlEn}
        <nav class="docs-pager" aria-label="${isZH ? '上下章节导航' : 'Chapter navigation'}">
          ${
            prevId
              ? `<button type="button" class="docs-pager-btn" data-doc-id="${prevId}">
                  <span class="docs-pager-label">← ${isZH ? '上一章' : 'Previous'}</span>
                  <span class="docs-pager-title">${isZH ? DOCS[prevId].titleZh : DOCS[prevId].titleEn}</span>
                </button>`
              : '<div></div>'
          }
          ${
            nextId
              ? `<button type="button" class="docs-pager-btn is-next" data-doc-id="${nextId}">
                  <span class="docs-pager-label">${isZH ? '下一章' : 'Next'} →</span>
                  <span class="docs-pager-title">${isZH ? DOCS[nextId].titleZh : DOCS[nextId].titleEn}</span>
                </button>`
              : '<div></div>'
          }
        </nav>
      `;

      body.querySelectorAll('[data-doc-id]').forEach((btn) => {
        btn.addEventListener('click', () => selectDoc(btn.getAttribute('data-doc-id')));
      });

      body.querySelectorAll('[data-lightbox-src]').forEach((el) => {
        el.addEventListener('click', () => {
          SITE.openLightbox(el.getAttribute('data-lightbox-src'), el.getAttribute('data-lightbox-cap'));
        });
      });

      const toc = document.getElementById('docs-toc');
      if (toc) {
        const headings = Array.from(body.querySelectorAll('h2[id]'));
        toc.innerHTML = `
          <div class="docs-toc-title">${isZH ? '本页目录' : 'On This Page'}</div>
          ${headings.map((h) => `<a href="#${h.id}">${h.textContent}</a>`).join('')}
        `;
      }
    }
  }

  function selectDoc(id) {
    if (!DOCS[id]) return;
    activeId = id;
    if (window.location.hash !== '#' + id) {
      history.replaceState(null, '', '#' + id);
    }
    renderSidebar();
    renderArticle();
    window.scrollTo({ top: 0, behavior: 'smooth' });
  }

  function init() {
    activeId = resolveInitialId();
    SITE.mountShell('docs');
    renderSidebar();
    renderArticle();
    SITE.onLangChange(() => {
      renderSidebar();
      renderArticle();
    });
    window.addEventListener('hashchange', () => {
      const next = resolveInitialId();
      if (next !== activeId) {
        activeId = next;
        renderSidebar();
        renderArticle();
      }
    });
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
