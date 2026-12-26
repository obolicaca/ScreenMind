(function () {
  'use strict';

  const SITE = window.ScreenMindSite;

  const HERO_PREVIEWS = [
    {
      id: 'ocr-ai',
      tabZh: '双栏 OCR & AI',
      tabEn: 'Split OCR & AI',
      capZh: '双栏工作台：左侧离线 Vision 识字与原图对照，右侧多模态 AI 流式问答、联网检索与 MCP 工具调用',
      capEn: 'Dual-pane workbench: offline Apple Vision OCR + original image on the left, multimodal AI + web search + MCP on the right'
    },
    {
      id: 'clipboard',
      tabZh: '超级剪贴板',
      tabEn: 'Super Clipboard',
      capZh: '超级剪贴板：SQLite FTS5 毫秒搜索、图片后台离线 OCR 搜图、单击直贴不抢光标与隐私应用过滤',
      capEn: 'Super Clipboard: SQLite FTS5 search, background offline image OCR, click-to-paste without stealing focus, and privacy filter'
    },
    {
      id: 'active-ai',
      tabZh: '抓当前窗口 AI',
      tabEn: 'Active Window AI',
      capZh: '⌥⌘A 静默抓取当前活动窗口并离线提取文字，悬浮窗内秒问 AI，支持一键无损展开至双栏深聊',
      capEn: 'Press ⌥⌘A to silently capture the active window with offline OCR and ask AI immediately, or expand to Split View'
    },
    {
      id: 'menubar',
      tabZh: '菜单栏控制中心',
      tabEn: 'Menu Bar Center',
      capZh: '312pt 原生菜单栏控制中心：截图贴图、OCR 翻译、屏幕录制、超级剪贴板、抓窗口问 AI 与屏幕取色一触即达',
      capEn: '312pt native Menu Bar Control Center: Capture & Pin, OCR & Translate, Screen Recording, Super Clipboard, Active Window AI & Eyedropper'
    }
  ];

  let activeShotId = 'ocr-ai';

  function renderPreviewCard(id, isZH) {
    if (id === 'ocr-ai') {
      return `
        <div class="ui-mockup-card">
          <div class="ui-mockup-bar">
            <span class="ui-mockup-dots"><i></i><i></i><i></i></span>
            <span class="ui-mockup-title">${isZH ? '双栏 OCR 与 AI 问答' : 'Split OCR & AI'}</span>
            <span class="ui-mockup-pill">${isZH ? '⇧⌘O' : '⇧⌘O'}</span>
          </div>
          <div class="ui-mockup-split">
            <div class="ui-mockup-pane">
              <div class="ui-mockup-pane-hd">${isZH ? '离线 Vision OCR' : 'Offline Vision OCR'}</div>
              <div class="ui-mockup-line w-90"></div>
              <div class="ui-mockup-line w-75"></div>
              <div class="ui-mockup-code">VNRecognizeTextRequest (.accurate)<br/>zh-Hans · en-US · ja-JP · ko-KR</div>
              <div class="ui-mockup-line w-60"></div>
            </div>
            <div class="ui-mockup-pane">
              <div class="ui-mockup-pane-hd is-accent">${isZH ? '多模态 AI · 联网 · MCP' : 'AI · Web Search · MCP'}</div>
              <div class="ui-mockup-bubble">${isZH ? '帮我总结报错原因并给出修复方案' : 'Summarize this error and suggest a fix'}</div>
              <div class="ui-mockup-bubble is-ai">${isZH ? '已检索并结合左侧原文，建议检查并发隔离与超时取消逻辑…' : 'Analyzed context — check actor isolation and timeout cancellation…'}</div>
              <div class="ui-mockup-tags">
                <span>/ ${isZH ? '快捷指令' : 'Slash'}</span>
                <span>🌐 ${isZH ? '联网' : 'Search'}</span>
                <span>MCP</span>
              </div>
            </div>
          </div>
        </div>`;
    }
    if (id === 'clipboard') {
      return `
        <div class="ui-mockup-card">
          <div class="ui-mockup-bar">
            <span class="ui-mockup-dots"><i></i><i></i><i></i></span>
            <span class="ui-mockup-title">${isZH ? '超级剪贴板 · SQLite FTS5' : 'Super Clipboard · SQLite FTS5'}</span>
            <span class="ui-mockup-pill">⇧⌘V</span>
          </div>
          <div class="ui-mockup-search">${isZH ? '🔍 搜索文字、代码或截图内的关键词…' : '🔍 Search text, code, or text inside screenshots…'}</div>
          <div class="ui-mockup-list">
            <div class="ui-mockup-row is-selected">
              <span class="ui-mockup-badge">OCR</span>
              <span class="ui-mockup-row-text">${isZH ? '截图记录 · 已自动提取图内文字' : 'Image clip · Background OCR indexed'}</span>
              <kbd>⌥1</kbd>
            </div>
            <div class="ui-mockup-row">
              <span class="ui-mockup-badge">CODE</span>
              <span class="ui-mockup-row-text">swift build -c release</span>
              <kbd>⌥2</kbd>
            </div>
            <div class="ui-mockup-row">
              <span class="ui-mockup-badge">LINK</span>
              <span class="ui-mockup-row-text">https://github.com/obolicaca/ScreenMind</span>
              <kbd>⌥3</kbd>
            </div>
          </div>
        </div>`;
    }
    if (id === 'active-ai') {
      return `
        <div class="ui-mockup-card is-compact">
          <div class="ui-mockup-bar">
            <span class="ui-mockup-dots"><i></i><i></i><i></i></span>
            <span class="ui-mockup-title">${isZH ? '抓当前窗口问 AI' : 'Active Window AI'}</span>
            <span class="ui-mockup-pill">⌥⌘A</span>
          </div>
          <div class="ui-mockup-status">● ${isZH ? '已静默捕获当前窗口并提取离线 OCR 文本' : 'Active window captured with offline Vision OCR'}</div>
          <div class="ui-mockup-chips">
            <span>${isZH ? '总结要点' : 'Summarize'}</span>
            <span>${isZH ? '解释代码' : 'Explain Code'}</span>
            <span>${isZH ? '诊断报错' : 'Diagnose'}</span>
            <span>${isZH ? '提取表格' : 'Table'}</span>
          </div>
          <div class="ui-mockup-input">${isZH ? '直接提问当前画面，或一键展开至双栏深聊 ↗' : 'Ask about this window or expand to Split View ↗'}</div>
        </div>`;
    }
    return `
      <div class="ui-mockup-card is-compact">
        <div class="ui-mockup-bar">
          <span class="ui-mockup-dots"><i></i><i></i><i></i></span>
          <span class="ui-mockup-title">${isZH ? '菜单栏控制中心' : 'Menu Bar Control Center'}</span>
          <span class="ui-mockup-pill is-ok">● ${isZH ? '就绪' : 'Ready'}</span>
        </div>
        <div class="ui-mockup-grid">
          <div class="ui-mockup-tile"><strong>${isZH ? '截图与贴图' : 'Capture & Pin'}</strong><span>⇧⌘A · ⌥⌘P</span></div>
          <div class="ui-mockup-tile"><strong>${isZH ? 'OCR 与翻译' : 'OCR & Translate'}</strong><span>⇧⌘O</span></div>
          <div class="ui-mockup-tile"><strong>${isZH ? '屏幕录制' : 'Recording'}</strong><span>⇧⌘R</span></div>
          <div class="ui-mockup-tile"><strong>${isZH ? '超级剪贴板' : 'Super Clipboard'}</strong><span>⇧⌘V</span></div>
        </div>
        <div class="ui-mockup-wide-tile"><strong>${isZH ? '抓当前窗口问 AI' : 'Ask Active Window AI'}</strong><span>⌥⌘A</span></div>
      </div>`;
  }

  function renderHome() {
    const isZH = SITE.state.lang === 'zh';
    document.title = isZH
      ? 'ScreenMind — 常驻 macOS 菜单栏的所见即所问 AI 效率套件'
      : 'ScreenMind — Native macOS Menu Bar AI Efficiency Suite';

    const curShot = HERO_PREVIEWS.find((s) => s.id === activeShotId) || HERO_PREVIEWS[0];
    const root = document.getElementById('home-root');
    if (!root) return;

    root.innerHTML = `
      <!-- 1. Hero -->
      <section class="hero">
        <div class="container hero-grid">
          <div>
            <div class="hero-eyebrow">
              <span class="eyebrow-dot"></span>
              <span>${isZH ? 'macOS 14+ Apple Silicon · 纯 Swift 6 原生打造' : 'macOS 14+ Apple Silicon · Pure Swift 6 Native'}</span>
            </div>
            <h1 class="hero-title">
              <span>${isZH ? '常驻 macOS 菜单栏的' : 'Your macOS Menu Bar'}</span>
              <span class="hero-title-accent">${isZH ? '所见即所问 AI 效率套件' : 'Capture-to-AI Suite'}</span>
            </h1>
            <p class="hero-subtitle">
              ${
                isZH
                  ? '把截图与滚动长图、离线 Vision OCR、多模态 AI Agent（含免 Key 联网搜索与 MCP）、SQLite 超级剪贴板及多段录屏剪辑融为一款原生工具。无需注册账号，数据本地存储，直接连接你自己的大模型。'
                  : 'Unify screenshot & scrolling capture, offline Apple Vision OCR, multimodal AI Agent (with zero-key web search & MCP), SQLite Super Clipboard, and multi-segment screen recording into one native app. No account required — local-first & BYOK.'
              }
            </p>
            <div class="hero-actions">
              <a href="#download" class="btn-primary">
                <span>${isZH ? '下载 macOS 版' : 'Download for macOS'}</span>
                <span aria-hidden="true">→</span>
              </a>
              <a href="./docs.html" class="btn-secondary">${isZH ? '查看完整文档' : 'Read Docs'}</a>
            </div>
            <div class="hero-meta-strip">
              <span>✓ ${isZH ? '零 Electron · 原生丝滑' : 'Zero Electron · Native Speed'}</span>
              <span>✓ ${isZH ? 'API Key 仅存 macOS Keychain' : 'Keys Stored Only in Keychain'}</span>
              <span>✓ ${isZH ? '支持 6 套内置主题与双语' : '6 Built-in Themes & Bilingual'}</span>
            </div>
          </div>

          <div class="hero-stage">
            <div class="hero-shot-tabs" role="tablist" aria-label="${isZH ? '核心模块交互预览' : 'Interactive Module Previews'}">
              ${HERO_PREVIEWS.map(
                (s) => `
                <button type="button" role="tab" aria-selected="${s.id === activeShotId ? 'true' : 'false'}" class="hero-shot-tab ${s.id === activeShotId ? 'is-active' : ''}" data-hero-shot="${s.id}">
                  ${isZH ? s.tabZh : s.tabEn}
                </button>
              `
              ).join('')}
            </div>
            <div class="hero-shot-frame" id="hero-shot-frame">
              ${renderPreviewCard(curShot.id, isZH)}
              <div class="shot-caption-bar">
                <span>${isZH ? curShot.capZh : curShot.capEn}</span>
              </div>
            </div>
          </div>
        </div>
      </section>

      <!-- 2. Four Core Value Pillars -->
      <section class="section section-alt" style="padding:56px 0;">
        <div class="container">
          <div class="pillars-grid">
            <div class="pillar-card">
              <div class="pillar-icon">⚡</div>
              <h3>${isZH ? '一套工具替代五个软件' : 'One App Replaces Five'}</h3>
              <p>${isZH ? '截图贴图、离线 OCR、多模态 AI、剪贴板记忆、录屏剪辑在同一条键盘流里打通，不再来回切换导出。' : 'Capture & Pin, Offline OCR, Multimodal AI, Clipboard History, and Screen Recording connected in one keyboard flow.'}</p>
            </div>
            <div class="pillar-card">
              <div class="pillar-icon">🌐</div>
              <h3>${isZH ? '免 Key 联网 + 原生 MCP' : 'Zero-Key Search + Native MCP'}</h3>
              <p>${isZH ? '内置 Bing / Google / 百度等 9 大搜索引擎自动回退，完整支持 streamable-http / SSE / STDIO 与浏览器 OAuth 2.1。' : '9 built-in search engines with auto-fallback plus full streamable-http, SSE, STDIO, and browser OAuth 2.1 MCP support.'}</p>
            </div>
            <div class="pillar-card">
              <div class="pillar-icon">🛡️</div>
              <h3>${isZH ? '本地优先，零账号绑定' : 'Local-First, Zero Accounts'}</h3>
              <p>${isZH ? '剪贴板与会话全存本地 SQLite，Vision OCR 完全离线运行，所有 API Key 与令牌仅托管在 macOS Keychain。' : 'Clipboard & chats stay in local SQLite, Vision OCR runs 100% offline, and every API key lives strictly in macOS Keychain.'}</p>
            </div>
            <div class="pillar-card">
              <div class="pillar-icon">🍎</div>
              <h3>${isZH ? '纯 Swift 6 原生架构' : 'Pure Swift 6 Native'}</h3>
              <p>${isZH ? '直接调用 ScreenCaptureKit、Vision、VideoToolbox 与 SQLite FTS5，体积轻巧、瞬时唤起、适配 6 套原生主题。' : 'Built directly on ScreenCaptureKit, Vision, VideoToolbox, and SQLite FTS5 — lightweight, instant, with 6 native themes.'}</p>
            </div>
          </div>
        </div>
      </section>

      <!-- 3. Deep Feature Showcases with Real App Screenshots -->
      <section class="section" id="features">
        <div class="container">
          <div class="section-header">
            <div class="section-kicker">${isZH ? '核心模块 · 效率闭环' : 'Core Modules · Unified Workflow'}</div>
            <h2 class="section-title">${isZH ? '屏幕上看到的每一帧，都能立刻识别、检索、剪辑与问 AI' : 'Capture, Recognize, Search, Edit & Ask AI on Anything You See'}</h2>
            <p class="section-desc">${isZH ? '以下为 ScreenMind 各核心模块的结构化界面示意图，随页面 6 套内置主题实时联动。' : 'Structured interface previews of ScreenMind core modules that adapt live to all 6 built-in themes.'}</p>
          </div>

          <div class="feature-stories">
            <!-- Feature 1: Dual-Pane OCR & AI -->
            <div class="feature-row">
              <div class="feature-copy">
                <div class="feature-kbd-row">
                  <span class="kbd-pill">⇧⌘O</span>
                  <span class="kbd-pill">${isZH ? '离线 OCR · 多模态 AI · MCP' : 'Offline OCR · AI Agent · MCP'}</span>
                </div>
                <h3>${isZH ? '1:1 双栏对照：离线识字、翻译与 Agent 深度问答' : '1:1 Split Workbench: Offline OCR, Translation & Agent Chat'}</h3>
                <p>${isZH ? '框选屏幕即刻离线提取中英日韩文字，并保留原始截图对照；右侧直接用任意主流模型追问、代码排错、调用联网搜索或执行 MCP 外部工具。' : 'Select any screen region for instant offline Apple Vision OCR alongside the original capture; chat on the right with any LLM, web search, and MCP tools.'}</p>
                <ul class="feature-bullets">
                  <li><span class="bullet-check">✓</span><span>${isZH ? '支持 OpenAI、Claude、Gemini、DeepSeek、OpenRouter 及本地 Ollama，多模型一键切换重答' : 'Supports OpenAI, Claude, Gemini, DeepSeek, OpenRouter & local Ollama with one-click re-answer on another model'}</span></li>
                  <li><span class="bullet-check">✓</span><span>${isZH ? '输入框键入 / 唤起快捷指令，支持 ⌘V 贴图、拖拽代码文件、思考过程计时与表格一键复制' : 'Type / for slash commands, paste images with ⌘V, drag code/docs, view reasoning timer & copy Markdown tables'}</span></li>
                  <li><span class="bullet-check">✓</span><span>${isZH ? '内置免 API Key 9 引擎统一联网搜索与完整 MCP 写入确认安全门禁' : 'Built-in zero-key 9-engine web search plus inline confirmation gates for mutating MCP tools'}</span></li>
                </ul>
                <a href="./docs.html#ocr-ai" class="doc-jump-link">${isZH ? '阅读双栏 OCR 与 AI 完整文档 →' : 'Read Split OCR & AI Docs →'}</a>
              </div>
              <div class="feature-media">
                ${renderPreviewCard('ocr-ai', isZH)}
              </div>
            </div>

            <!-- Feature 2: Active Window AI -->
            <div class="feature-row is-reversed">
              <div class="feature-copy">
                <div class="feature-kbd-row">
                  <span class="kbd-pill">⌥⌘A</span>
                  <span class="kbd-pill">${isZH ? '不切窗口 · 静默抓窗' : 'No Context Switch'}</span>
                </div>
                <h3>${isZH ? '正在看报错、文档或报表？按下 ⌥⌘A 直接问 AI' : 'Reading Logs, Docs, or Spreadsheets? Hit ⌥⌘A to Ask Instantly'}</h3>
                <p>${isZH ? '无需手动框选，ScreenMind 自动静默捕获当前活动窗口并同步执行离线 OCR，把画面与文字直接交给悬浮 AI 卡片，问完即走或一键展开至双栏继续深聊。' : 'Skip manual cropping — ScreenMind silently captures the active window with offline OCR in a compact floating AI card, ready for quick answers or lossless expansion to Split View.'}</p>
                <ul class="feature-bullets">
                  <li><span class="bullet-check">✓</span><span>${isZH ? '内置「总结要点 / 解释代码 / 诊断报错 / 提取表格」高频快捷按钮' : 'Built-in one-click Summarize, Explain Code, Diagnose Error & Extract Table actions'}</span></li>
                  <li><span class="bullet-check">✓</span><span>${isZH ? '支持点击「展开至双栏问答 ↗」无损保留上下文、队列与工具调用记录' : 'Expand losslessly into the full dual-pane workbench keeping full context and tool logs'}</span></li>
                  <li><span class="bullet-check">✓</span><span>${isZH ? '支持最小化至程序坞（Dock），随时点击图标一键恢复现场' : 'Minimizes cleanly to the macOS Dock and restores your exact session in one click'}</span></li>
                </ul>
                <a href="./docs.html#active-window" class="doc-jump-link">${isZH ? '阅读抓窗口问 AI 使用指南 →' : 'Read Active Window AI Guide →'}</a>
              </div>
              <div class="feature-media">
                ${renderPreviewCard('active-ai', isZH)}
              </div>
            </div>

            <!-- Feature 3: Super Clipboard -->
            <div class="feature-row">
              <div class="feature-copy">
                <div class="feature-kbd-row">
                  <span class="kbd-pill">⇧⌘V</span>
                  <span class="kbd-pill">${isZH ? 'SQLite FTS5 · 图内 OCR 搜图' : 'SQLite FTS5 · Search Inside Images'}</span>
                </div>
                <h3>${isZH ? '超级剪贴板：搜文字也搜截图，单击直接贴回原光标' : 'Super Clipboard: Search Text & Screenshots, Click to Paste'}</h3>
                <p>${isZH ? '每一次复制的文本、代码、链接与截图都会安全归档到本地 SQLite FTS5 数据库。图片在后台自动执行离线 OCR，哪怕几周前截的图，搜图里两个字就能毫秒翻出。' : 'Every copied text, code snippet, link, and screenshot is indexed locally in SQLite FTS5. Images undergo background offline OCR so you can find any screenshot by searching its text.'}</p>
                <ul class="feature-bullets">
                  <li><span class="bullet-check">✓</span><span>${isZH ? '单击条目直接输入到原输入框光标处，不抢焦点、无需再按 ⌘V' : 'Single-click pastes directly at your original cursor without stealing input focus'}</span></li>
                  <li><span class="bullet-check">✓</span><span>${isZH ? '支持「加入时间 / 最近使用」双排序、480pt↔全屏展开、右键直接导出与多选送入 AI' : 'Switch between Added Time & Recently Used sorting, full-width expand, right-click export, and multi-select Send to AI'}</span></li>
                  <li><span class="bullet-check">✓</span><span>${isZH ? '自动识别并过滤 1Password、钥匙串等敏感密码应用，保护隐私不入库' : 'Automatically skips 1Password, Keychain & custom privacy-excluded apps'}</span></li>
                </ul>
                <a href="./docs.html#clipboard" class="doc-jump-link">${isZH ? '阅读超级剪贴板详细文档 →' : 'Read Super Clipboard Docs →'}</a>
              </div>
              <div class="feature-media">
                ${renderPreviewCard('clipboard', isZH)}
              </div>
            </div>

            <!-- Feature 4: Capture, Scroll Capture, Pin & Screen Recording -->
            <div class="feature-row is-reversed">
              <div class="feature-copy">
                <div class="feature-kbd-row">
                  <span class="kbd-pill">⇧⌘A</span>
                  <span class="kbd-pill">⌥⌘P</span>
                  <span class="kbd-pill">⇧⌘R</span>
                  <span class="kbd-pill">${isZH ? '截图 · 滚动长图 · 贴图 · 录屏' : 'Capture · Scroll · Pin · Record'}</span>
                </div>
                <h3>${isZH ? '全能视觉捕获：双层标注、滚动长截图、置顶贴图与多段录屏剪辑' : 'Complete Visual Capture: Markup, Scroll Stitch, Pin & Recording'}</h3>
                <p>${isZH ? '从菜单栏或任意全局快捷键瞬时唤起，覆盖日常全部视觉工作流——不只是截图，更能原地富文本标注、自动/手动拼接超长网页、置顶桌面贴图，以及录屏后直接多段剪辑导出。' : 'Launch instantly from the menu bar or custom shortcuts: inline rich-text markup, automatic/manual scrolling capture, desktop pins with Space-to-edit, and multi-segment video/GIF trimming.'}</p>
                <ul class="feature-bullets">
                  <li><span class="bullet-check">✓</span><span>${isZH ? '智能窗口吸附 + 像素取色放大镜 + 双击重编文字、滚轮智能分流调粗细/缩放' : 'Smart window snapping, pixel eyedropper, double-click text re-edit & smart scroll-wheel routing'}</span></li>
                  <li><span class="bullet-check">✓</span><span>${isZH ? '横/纵向滚动长截图智能对齐拼接（自动去重固定顶栏与滚动条），并支持长图分割导出' : 'Vertical/horizontal scrolling capture with sticky-header deduplication and Long Image Studio splitting'}</span></li>
                  <li><span class="bullet-check">✓</span><span>${isZH ? 'ScreenCaptureKit 免虚拟声卡系统内录、录制中实时圈注、多段剔除/9 档倍速与硬件加速 MP4/HEVC/MOV/GIF 导出' : 'Driverless system audio recording, live drawing while recording, multi-segment trim, 9 speed steps & hardware MP4/HEVC/MOV/GIF export'}</span></li>
                </ul>
                <a href="./docs.html#capture" class="doc-jump-link">${isZH ? '阅读截图、贴图与录屏完整指南 →' : 'Read Capture, Pin & Recording Docs →'}</a>
              </div>
              <div class="feature-media">
                ${renderPreviewCard('menubar', isZH)}
              </div>
            </div>
          </div>
        </div>
      </section>

      <!-- 4. Why ScreenMind Comparison -->
      <section class="section section-alt">
        <div class="container">
          <div class="section-header">
            <div class="section-kicker">${isZH ? '为什么选择 ScreenMind' : 'Why ScreenMind'}</div>
            <h2 class="section-title">${isZH ? '告别在 5 个工具间来回复制粘贴，一步直达结果' : 'Stop Bouncing Between 5 Separate Apps'}</h2>
            <p class="section-desc">${isZH ? '把分散的截图工具、OCR 翻译工具、剪贴板工具、录屏剪辑工具和 AI 聊天窗整合成一条原生链路。' : 'Replace fragmented screenshot, OCR, clipboard, screen recording, and AI apps with one unified native pipeline.'}</p>
          </div>

          <div class="compare-card">
            <table class="compare-table">
              <thead>
                <tr>
                  <th>${isZH ? '日常场景' : 'Daily Workflow'}</th>
                  <th>${isZH ? '传统多软件拼接方案' : 'Fragmented Multi-App Setup'}</th>
                  <th>ScreenMind</th>
                </tr>
              </thead>
              <tbody>
                <tr>
                  <td><strong>${isZH ? '看到外文/报错截图问 AI' : 'Ask AI About Screen Errors'}</strong></td>
                  <td>${isZH ? '截图存桌面 → 打开网页版 AI → 手动上传图片 → 打字提问' : 'Save screenshot → open web AI → upload image → type prompt'}</td>
                  <td class="compare-highlight">${isZH ? '⇧⌘O 或 ⌥⌘A 一步直达，离线 OCR + 原图自动上下文' : '1 shortcut (⇧⌘O / ⌥⌘A) with automatic offline OCR & visual context'}</td>
                </tr>
                <tr>
                  <td><strong>${isZH ? '翻找上周截过的一张图' : 'Find Last Week’s Screenshot'}</strong></td>
                  <td>${isZH ? '在桌面/下载目录逐张预览，记不清文件名就找不到' : 'Scroll through hundreds of unnamed PNG files on Desktop'}</td>
                  <td class="compare-highlight">${isZH ? '⇧⌘V 超级剪贴板直接搜图内文字，毫秒定位并单击直贴' : '⇧⌘V Super Clipboard searches OCR text inside screenshots in milliseconds'}</td>
                </tr>
                <tr>
                  <td><strong>${isZH ? 'AI 需要联网或操作本地工具' : 'Web Research & Tool Use'}</strong></td>
                  <td>${isZH ? '额外购买搜索 API Key，手动复制网页内容喂给模型' : 'Pay extra for search APIs and manually paste web pages'}</td>
                  <td class="compare-highlight">${isZH ? '内置 9 引擎免 Key 自动回退联网 + 原生 MCP（含 OAuth 2.1）' : 'Built-in zero-key 9-engine web search + native MCP with OAuth 2.1'}</td>
                </tr>
                <tr>
                  <td><strong>${isZH ? '录演示视频并去掉中间卡顿' : 'Record & Trim Demos'}</strong></td>
                  <td>${isZH ? '录完导出原始大文件 → 再开剪辑软件切段 → 再转 GIF' : 'Record raw video → open separate NLE to trim → convert to GIF'}</td>
                  <td class="compare-highlight">${isZH ? '⇧⌘R 录完即在内置工作台多段剔除、画框美化并硬件直出 MP4/GIF' : '⇧⌘R records directly into built-in multi-segment trimmer & hardware exporter'}</td>
                </tr>
                <tr>
                  <td><strong>${isZH ? '隐私安全与费用模式' : 'Privacy & Cost'}</strong></td>
                  <td>${isZH ? '多个云账号 + 多份订阅费，敏感截图上传第三方服务器' : 'Multiple cloud accounts, multiple subscriptions, data uploaded to third parties'}</td>
                  <td class="compare-highlight">${isZH ? '零账号本地优先，BYOK 直连你自己的模型，密钥仅存 Keychain' : 'Zero accounts, local-first SQLite, BYOK direct to your models, Keychain-only secrets'}</td>
                </tr>
              </tbody>
            </table>
          </div>
        </div>
      </section>

      <!-- 5. Docs / Changelog / Download Hub -->
      <section class="section" id="download">
        <div class="container">
          <div class="portal-grid">
            <a href="./docs.html" class="portal-card">
              <div>
                <h3>📖 ${isZH ? '完整产品文档与使用说明' : 'Full Product Documentation'}</h3>
                <p>${isZH ? '涵盖安装授权、全部快捷键、大模型与 Keychain 配置、免 Key 联网搜索与 MCP 接入实战。' : 'Step-by-step guides for installation, permissions, shortcuts, LLM providers, web search & MCP setup.'}</p>
              </div>
              <span class="doc-jump-link">${isZH ? '进入文档中心 →' : 'Browse Docs →'}</span>
            </a>

            <a href="./changelog.html" class="portal-card">
              <div>
                <h3>🚀 ${isZH ? '版本更新日志' : 'Release Changelog'}</h3>
                <p>${isZH ? '查看从双栏离线 OCR、超级剪贴板、录屏工作台、滚动长截图到 MCP 与免 Key 联网搜索的完整演进。' : 'Track every milestone from offline Vision OCR and Super Clipboard to Screen Recording, Scroll Capture, MCP & Web Search.'}</p>
              </div>
              <span class="doc-jump-link">${isZH ? '查看更新说明 →' : 'View Changelog →'}</span>
            </a>

            <a href="./docs.html#shortcuts" class="portal-card">
              <div>
                <h3>⌨️ ${isZH ? '全键盘快捷键速查' : 'Keyboard Shortcuts Reference'}</h3>
                <p>${isZH ? '所有核心功能均支持全局一键唤起，并可在「偏好设置 → 快捷键」中自由定制改键。' : 'Trigger every workflow from the keyboard and customize any global shortcut in Preferences.'}</p>
              </div>
              <span class="doc-jump-link">${isZH ? '查看快捷键表 →' : 'Open Shortcuts →'}</span>
            </a>
          </div>

          <div class="download-banner">
            <div>
              <h2>${isZH ? '立即体验 ScreenMind for macOS' : 'Get ScreenMind for macOS'}</h2>
              <p>${isZH ? '要求 macOS 14.0 (Sonoma) 及以上 · Apple Silicon (arm64) 原生构建 · 纯 SwiftPM 源码可自编译' : 'Requires macOS 14.0 (Sonoma)+ · Apple Silicon (arm64) Native · Pure SwiftPM Source Buildable'}</p>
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

    root.querySelectorAll('[data-hero-shot]').forEach((btn) => {
      btn.addEventListener('click', () => {
        activeShotId = btn.getAttribute('data-hero-shot');
        renderHome();
      });
    });

    root.querySelectorAll('[data-lightbox-src]').forEach((el) => {
      el.addEventListener('click', () => {
        SITE.openLightbox(el.getAttribute('data-lightbox-src'), el.getAttribute('data-lightbox-cap'));
      });
    });

    const copyBtn = document.getElementById('copy-run-cmd-btn');
    if (copyBtn) {
      copyBtn.addEventListener('click', () => {
        SITE.copyText(
          'swift build && ./scripts/run.sh',
          isZH ? '已复制构建启动命令' : 'Copied build & run command'
        );
      });
    }
  }

  function init() {
    SITE.mountShell('home');
    renderHome();
    SITE.onLangChange(() => renderHome());
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', init);
  } else {
    init();
  }
})();
