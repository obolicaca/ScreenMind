(function () {
  'use strict';

  function renderHeroPreview(tabId, state) {
    const { lang, theme, logo } = state;
    const isZH = lang === 'zh';
    const { renderBrandIconSVG } = window.ScreenMindSiteData;

    if (tabId === 'menubar') {
      const tiles = isZH
        ? [
            ['截图标注 / 长图', '⇧⌘A'],
            ['离线 OCR + AI', '⇧⌘O'],
            ['抓当前窗口问 AI', '⌥⌘A'],
            ['超级剪贴板', '⇧⌘V'],
            ['桌面贴图 Pin', '⌥⌘P'],
            ['录屏与剪辑', '⇧⌘R']
          ]
        : [
            ['Capture & Scroll', '⇧⌘A'],
            ['Offline OCR + AI', '⇧⌘O'],
            ['Ask Active Window', '⌥⌘A'],
            ['Super Clipboard', '⇧⌘V'],
            ['Pin to Desktop', '⌥⌘P'],
            ['Screen Recorder', '⇧⌘R']
          ];
      return `
        <div class="mac-titlebar">
          <div class="traffic-lights"><span class="tl tl-red"></span><span class="tl tl-yellow"></span><span class="tl tl-green"></span></div>
          <div class="mac-title-pill">${isZH ? '312pt 菜单栏控制中心' : '312pt Menu Bar Control Center'}</div>
          <span class="preview-chip preview-chip-accent">LSUIElement</span>
        </div>
        <div class="preview-menubar-stage">
          <div class="menubar-popover-card">
            <div class="menubar-header">
              <div class="menubar-brand">
                ${renderBrandIconSVG(theme, logo, 'hero-mb')}
                <div>
                  <div style="font-size:13px;font-weight:700;color:var(--text-primary);line-height:1.2;">ScreenMind</div>
                  <div style="font-size:10.5px;color:var(--text-tertiary);">${isZH ? '所见即所捕获，所捕获即所问答' : 'Capture what you see, ask instantly'}</div>
                </div>
              </div>
              <span class="preview-chip" style="color:var(--status-success);background:var(--status-success-soft);">● ${isZH ? '就绪' : 'Ready'}</span>
            </div>
            <div class="menubar-grid">
              ${tiles
                .map(
                  ([title, kbd]) => `
                <div class="menubar-tile">
                  <span class="menubar-tile-title">${title}</span>
                  <span class="menubar-tile-kbd">${kbd}</span>
                </div>
              `
                )
                .join('')}
            </div>
            <div style="display:flex;justify-content:space-between;align-items:center;padding-top:4px;border-top:1px solid var(--border-subtle);font-size:10.8px;color:var(--text-secondary);">
              <span>${isZH ? '取色放大镜 ⌃⌘C' : 'Color Loupe ⌃⌘C'}</span>
              <span>${isZH ? '偏好设置 ⌘,' : 'Settings ⌘,'}</span>
            </div>
          </div>
        </div>
      `;
    }

    if (tabId === 'clipboard') {
      const clips = isZH
        ? [
            { title: 'Swift 6 并发安全迁移 checklist.md', meta: 'ScreenMind · 248 字 · 刚刚', badge: '文本', active: true },
            { title: '架构图截图 · OCR 已索引「AgentLoop」', meta: 'PNG 1920×1080 · 2 分钟前', badge: 'OCR', active: false },
            { title: 'https://developer.apple.com/swift/', meta: 'Safari · 链接 · 8 分钟前', badge: '链接', active: false },
            { title: 'func resolveAttemptOrder(query: String)', meta: 'Xcode · 代码 · 15 分钟前', badge: '代码', active: false }
          ]
        : [
            { title: 'Swift 6 concurrency migration notes.md', meta: 'ScreenMind · 248 chars · Just now', badge: 'TEXT', active: true },
            { title: 'Diagram PNG · OCR indexed "AgentLoop"', meta: 'PNG 1920×1080 · 2m ago', badge: 'OCR', active: false },
            { title: 'https://developer.apple.com/swift/', meta: 'Safari · Link · 8m ago', badge: 'LINK', active: false },
            { title: 'func resolveAttemptOrder(query: String)', meta: 'Xcode · Code · 15m ago', badge: 'CODE', active: false }
          ];
      return `
        <div class="mac-titlebar">
          <div class="traffic-lights"><span class="tl tl-red"></span><span class="tl tl-yellow"></span><span class="tl tl-green"></span></div>
          <div class="mac-title-pill">${isZH ? '超级剪贴板' : 'Super Clipboard'} <span class="preview-chip" style="color:var(--status-success);background:var(--status-success-soft);">● ${isZH ? '隐私保护' : 'Privacy Guard'}</span></div>
          <span class="preview-chip">480 ↔ 960pt</span>
        </div>
        <div class="preview-split">
          <div class="preview-pane preview-pane-left">
            <div class="preview-toolbar">
              <span>🔍 ${isZH ? 'FTS5 搜历史或图内 OCR 文字…' : 'Search text or image OCR…'}</span>
              <span class="preview-chip">⌘F</span>
            </div>
            <div style="display:flex;flex-direction:column;gap:5px;">
              ${clips
                .map(
                  (c, i) => `
                <div class="preview-clip-row ${c.active ? 'is-selected' : ''}">
                  <div style="flex:1;min-width:0;">
                    <div style="font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${c.title}</div>
                    <div style="font-size:10px;color:var(--text-tertiary);">${c.meta}</div>
                  </div>
                  <span class="clip-badge">${c.badge}</span>
                  <span style="font-family:var(--font-mono);font-size:9.5px;color:var(--text-tertiary);">⌥${i + 1}</span>
                </div>
              `
                )
                .join('')}
            </div>
          </div>
          <div class="preview-pane">
            <div class="preview-toolbar">
              <strong style="color:var(--text-primary);">${isZH ? '详情预览' : 'Detail Inspector'}</strong>
              <span class="preview-chip preview-chip-accent">${isZH ? '单击直贴' : 'Click to Paste'}</span>
            </div>
            <div class="preview-card-box" style="flex:1;">
              <div style="font-weight:600;margin-bottom:6px;">${isZH ? 'Swift 6 并发安全迁移清单' : 'Swift 6 Concurrency Checklist'}</div>
              <div style="color:var(--text-secondary);font-size:11px;">
                ${
                  isZH
                    ? '1. 所有跨 Actor 传递模型实现 Sendable<br>2. UI 控制器统一标注 @MainActor<br>3. 后台图像 OCR 队列串行化并加代次防竞态'
                    : '1. Conform cross-actor DTOs to Sendable<br>2. Isolate UI controllers on @MainActor<br>3. Serialize background OCR queue with generation guards'
                }
              </div>
            </div>
            <div style="display:flex;justify-content:space-between;gap:6px;">
              <span class="preview-chip">${isZH ? '翻译' : 'Translate'}</span>
              <span class="preview-chip">${isZH ? '送入 AI' : 'Ask AI'}</span>
              <span class="preview-chip preview-chip-accent" style="margin-left:auto;">↵ ${isZH ? '直接粘贴' : 'Paste'}</span>
            </div>
          </div>
        </div>
      `;
    }

    if (tabId === 'studio') {
      return `
        <div class="mac-titlebar">
          <div class="traffic-lights"><span class="tl tl-red"></span><span class="tl tl-yellow"></span><span class="tl tl-green"></span></div>
          <div class="mac-title-pill">${isZH ? '录屏剪辑与导出工作台' : 'Recording Trim & Export Studio'}</div>
          <span class="preview-chip preview-chip-accent">VideoToolbox</span>
        </div>
        <div class="preview-split">
          <div class="preview-pane preview-pane-left">
            <div class="preview-card-box" style="flex:1;display:flex;flex-direction:column;justify-content:space-between;background:linear-gradient(135deg,var(--accent-soft),var(--surface-code));">
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <span class="preview-chip">● 60 fps · Retina</span>
                <span class="preview-chip">00:18.4 / 00:24.0</span>
              </div>
              <div style="padding:14px;border-radius:10px;background:var(--surface-card);border:1px solid var(--border-card);text-align:center;">
                <div style="font-size:12px;font-weight:650;margin-bottom:4px;">${isZH ? '画框圆角美化实时预览' : 'Live Frame Beautifier Preview'}</div>
                <div style="font-size:10.5px;color:var(--text-secondary);">${isZH ? '系统内录 + 麦克风零漂移同步 · 支持录制中画笔圈注' : 'Zero-drift system + mic audio · Live on-screen markup'}</div>
              </div>
              <div class="preview-timeline-track">
                <div class="tl-seg tl-seg-keep" style="flex:3.2;">00:00–00:09</div>
                <div class="tl-seg tl-seg-cut" style="flex:1.5;">${isZH ? '已剔除' : 'Cut'}</div>
                <div class="tl-seg tl-seg-keep" style="flex:4.3;">00:14–00:24</div>
              </div>
            </div>
          </div>
          <div class="preview-pane">
            <div class="preview-toolbar">
              <strong style="color:var(--text-primary);">${isZH ? '导出参数' : 'Export Settings'}</strong>
              <span class="preview-chip">S ${isZH ? '切分' : 'Split'}</span>
            </div>
            <div class="preview-card-box" style="display:flex;flex-direction:column;gap:8px;flex:1;">
              <div style="display:flex;justify-content:space-between;font-size:11px;">
                <span style="color:var(--text-secondary);">${isZH ? '输出格式' : 'Format'}</span>
                <span><span class="preview-chip preview-chip-accent">MP4 H.264</span> <span class="preview-chip">HEVC</span> <span class="preview-chip">GIF</span></span>
              </div>
              <div style="display:flex;justify-content:space-between;font-size:11px;">
                <span style="color:var(--text-secondary);">${isZH ? '播放倍速' : 'Speed'}</span>
                <span class="preview-chip">1.25×</span>
              </div>
              <div style="display:flex;justify-content:space-between;font-size:11px;">
                <span style="color:var(--text-secondary);">${isZH ? '画框留白' : 'Frame Padding'}</span>
                <span class="preview-chip">24 px · ${isZH ? '柔影' : 'Shadow'}</span>
              </div>
              <div style="display:flex;justify-content:space-between;font-size:11px;">
                <span style="color:var(--text-secondary);">${isZH ? '预估体积' : 'Est. Size'}</span>
                <strong style="font-family:var(--font-mono);color:var(--accent-ink);">3.4 MB</strong>
              </div>
            </div>
            <div class="preview-composer" style="background:var(--accent);color:var(--text-on-accent);border-color:transparent;justify-content:center;font-weight:600;">
              ${isZH ? '一键硬件加速导出并入库剪贴板' : 'Hardware Export & Save to Clipboard'}
            </div>
          </div>
        </div>
      `;
    }

    // Default: Split OCR + AI Chat
    return `
      <div class="mac-titlebar">
        <div class="traffic-lights"><span class="tl tl-red"></span><span class="tl tl-yellow"></span><span class="tl tl-green"></span></div>
        <div class="mac-segment">
          <span class="mac-seg-item is-active">✦ ${isZH ? 'AI 问答' : 'AI Chat'}</span>
          <span class="mac-seg-item">${isZH ? '翻译对照' : 'Translate'}</span>
        </div>
        <span class="preview-chip preview-chip-accent">Vision · 240ms</span>
      </div>
      <div class="preview-split">
        <div class="preview-pane preview-pane-left">
          <div class="preview-toolbar">
            <span>${isZH ? '原始截图对照 · 1420×680' : 'Captured Region · 1420×680'}</span>
            <span class="preview-chip">${isZH ? '离线 OCR' : 'Offline OCR'}</span>
          </div>
          <div class="preview-code-mini">
            error[E0597]: &#96;buf&#96; does not live long enough<br>
            &nbsp;&nbsp;--&gt; src/parser.rs:42:18<br>
            &nbsp;&nbsp;| borrowed value dropped while still in use
          </div>
          <div class="preview-card-box" style="flex:1;color:var(--text-secondary);">
            ${
              isZH
                ? 'Apple Vision 离线提取 148 字符 · 自动合并断行 · 支持划词多引擎搜索与一键导出 Markdown。'
                : 'Apple Vision extracted 148 chars offline · Smart line merge · Multi-engine selection search & Markdown export.'
            }
          </div>
          <div style="font-size:10px;color:var(--text-tertiary);display:flex;justify-content:space-between;">
            <span>Vision · EN / 中 · 148 chars</span>
            <span>⌘F ${isZH ? '查找' : 'Find'}</span>
          </div>
        </div>
        <div class="preview-pane">
          <div class="preview-toolbar">
            <span style="font-weight:600;color:var(--text-primary);">claude-sonnet-4</span>
            <span><span class="preview-chip preview-chip-accent">🌐 ${isZH ? '免 Key 联网' : 'Web'}</span> <span class="preview-chip">MCP (2)</span></span>
          </div>
          <div class="preview-bubble-user">${isZH ? '解释这个借用错误并给最简修复方案' : 'Explain this borrow error with the cleanest fix'}</div>
          <div class="preview-bubble-ai">
            <div class="preview-tool-pill">✓ web_search · Bing · 5 ${isZH ? '条' : 'hits'} · 1.1s</div>
            <div>
              ${
                isZH
                  ? '临时变量 <code>buf</code> 在函数返回前已释放，可改为返回拥有所有权的 <code>String</code> 或延长切片生命周期。'
                  : '<code>buf</code> is dropped before returning; return an owned <code>String</code> or extend the borrowed lifetime.'
              }
            </div>
            <div class="preview-cite-row">
              <span class="preview-cite">[1] Rust Reference</span>
              <span class="preview-cite">[2] E0597 Guide</span>
            </div>
          </div>
          <div class="preview-composer">
            <span>${isZH ? '继续提问或输入 / 唤起指令…' : 'Ask follow-up or type / …'}</span>
            <span class="preview-send-dot">↑</span>
          </div>
        </div>
      </div>
    `;
  }

  function renderGlassLabCard(state) {
    const { THEMES, renderBrandIconSVG } = window.ScreenMindSiteData;
    const activeTheme = THEMES.find((t) => t.id === state.theme) || THEMES[3];
    const isZH = state.lang === 'zh';

    return `
      <div style="display:flex;align-items:center;justify-content:space-between;gap:10px;">
        <div style="display:flex;align-items:center;gap:10px;">
          <span style="width:36px;height:36px;display:inline-flex;flex-shrink:0;">
            ${renderBrandIconSVG(state.theme, state.logo, 'lab-card')}
          </span>
          <div>
            <div style="font-size:13.5px;font-weight:700;color:var(--text-primary);">${activeTheme.name[state.lang]}</div>
            <div style="font-size:11.2px;color:var(--text-secondary);">${activeTheme.sub[state.lang]}</div>
          </div>
        </div>
        <span class="preview-chip preview-chip-accent">${activeTheme.tag[state.lang]}</span>
      </div>
      <div style="font-size:12.5px;line-height:1.65;color:var(--text-secondary);">
        ${activeTheme.summary[state.lang]}
      </div>
      <div style="display:grid;grid-template-columns:1fr 1fr;gap:8px;">
        <div class="preview-card-box" style="padding:9px 10px;">
          <div style="font-size:10.5px;color:var(--text-tertiary);margin-bottom:3px;">${isZH ? '背景材质' : 'Backdrop Material'}</div>
          <div style="font-size:12px;font-weight:650;color:var(--text-primary);">${
            activeTheme.isGlass
              ? isZH
                ? 'NSVisualEffectView 毛玻璃'
                : 'NSVisualEffectView Glass'
              : isZH
                ? '高纯度原生纯色'
                : 'Pure Native Solid'
          }</div>
        </div>
        <div class="preview-card-box" style="padding:9px 10px;">
          <div style="font-size:10.5px;color:var(--text-tertiary);margin-bottom:3px;">${isZH ? '对比度与弹窗规范' : 'Contrast & Popovers'}</div>
          <div style="font-size:12px;font-weight:650;color:var(--text-primary);">WCAG AA · 10pt ${isZH ? '圆角' : 'Radius'}</div>
        </div>
      </div>
      <div style="display:flex;align-items:center;justify-content:space-between;gap:8px;padding-top:4px;">
        <span class="preview-chip">${isZH ? '单杠细滑滚动条' : 'Slim Single Scrollbar'}</span>
        <span style="padding:5px 12px;border-radius:8px;background:var(--accent);color:var(--text-on-accent);font-size:11.5px;font-weight:600;">
          ${isZH ? '主题强调主按钮' : 'Accent Primary CTA'}
        </span>
      </div>
    `;
  }

  function renderFeatureVisual(featureId, lang) {
    const isZH = lang === 'zh';

    if (featureId === 'capture') {
      return `
        <div class="mac-titlebar">
          <div class="traffic-lights"><span class="tl tl-red"></span><span class="tl tl-yellow"></span><span class="tl tl-green"></span></div>
          <div class="mac-title-pill">${isZH ? '双层矢量标注 & 滚动长截图' : 'Vector Markup & Scroll Capture'}</div>
          <span class="preview-chip preview-chip-accent">1440 × 4820 px</span>
        </div>
        <div style="padding:18px;display:flex;flex-direction:column;gap:14px;">
          <div style="position:relative;padding:18px;border-radius:12px;background:var(--surface-code);border:1.5px dashed var(--accent-border);">
            <div style="display:flex;justify-content:space-between;align-items:center;margin-bottom:12px;">
              <span class="preview-chip preview-chip-accent">① ${isZH ? '原地富文本标注' : 'Inline Rich Text'}</span>
              <span class="preview-chip">${isZH ? '圆形毛玻璃模糊' : 'Circular Blur'}</span>
            </div>
            <div style="height:56px;border-radius:9px;background:var(--surface-card);border:1px solid var(--border-card);display:flex;align-items:center;justify-content:space-between;padding:0 14px;font-size:12px;">
              <span>${isZH ? '双击文字精准定位光标 · 拖边缘移动' : 'Double-click to edit · Drag edge to move'}</span>
              <span style="font-family:var(--font-mono);color:var(--accent-ink);font-weight:600;">#0A84FF</span>
            </div>
          </div>
          <div class="preview-toolbar" style="height:36px;padding:0 12px;">
            <span>▢ &nbsp;◯ &nbsp;↗ &nbsp;✎ &nbsp;T &nbsp;① &nbsp;▦</span>
            <span style="display:inline-flex;gap:6px;">
              <span class="preview-chip">${isZH ? '滚动拼接' : 'Scroll'}</span>
              <span class="preview-chip">${isZH ? '贴图' : 'Pin'}</span>
              <span class="preview-chip preview-chip-accent">✓</span>
            </span>
          </div>
        </div>
      `;
    }

    if (featureId === 'ocr_ai') {
      return `
        <div class="mac-titlebar">
          <div class="traffic-lights"><span class="tl tl-red"></span><span class="tl tl-yellow"></span><span class="tl tl-green"></span></div>
          <div class="mac-title-pill">${isZH ? '原生 Agent 工具链路 & 统一搜索引擎' : 'Native Agent Tool Loop & Unified Search'}</div>
          <span class="preview-chip">MCP + Web</span>
        </div>
        <div style="padding:18px;display:flex;flex-direction:column;gap:10px;">
          <div class="preview-card-box" style="display:flex;flex-direction:column;gap:7px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <strong style="font-size:12px;">🌐 ${isZH ? '统一联网搜索引擎（自动回退）' : 'Unified Web Search (Auto-Fallback)'}</strong>
              <span class="preview-chip preview-chip-accent">${isZH ? '免 API Key' : 'Zero Key'}</span>
            </div>
            <div style="display:flex;flex-wrap:wrap;gap:6px;">
              <span class="preview-chip preview-chip-accent">1. Bing</span>
              <span class="preview-chip">2. Google</span>
              <span class="preview-chip">3. ${isZH ? '百度' : 'Baidu'}</span>
              <span class="preview-chip">4. DuckDuckGo</span>
              <span class="preview-chip">+ Tavily / MCP</span>
            </div>
          </div>
          <div class="preview-card-box" style="border-color:var(--accent-border);">
            <div style="display:flex;justify-content:space-between;align-items:center;flex-wrap:wrap;gap:6px;margin-bottom:8px;">
              <strong style="font-size:12px;white-space:nowrap;">🛡️ ${isZH ? '内嵌写入类 MCP 工具确认' : 'Inline Mutating MCP Approval'}</strong>
              <span style="font-family:var(--font-mono);font-size:10.5px;color:var(--accent-ink);white-space:nowrap;">github / create_issue</span>
            </div>
            <div style="display:flex;justify-content:flex-end;gap:6px;">
              <span class="preview-chip">${isZH ? '拒绝' : 'Deny'}</span>
              <span class="preview-chip">${isZH ? '本会话允许' : 'Allow Session'}</span>
              <span class="preview-chip preview-chip-accent">${isZH ? '允许一次' : 'Allow Once'}</span>
            </div>
          </div>
        </div>
      `;
    }

    if (featureId === 'clipboard') {
      return `
        <div class="mac-titlebar">
          <div class="traffic-lights"><span class="tl tl-red"></span><span class="tl tl-yellow"></span><span class="tl tl-green"></span></div>
          <div class="mac-title-pill">${isZH ? 'SQLite FTS5 + 后台图片 OCR' : 'SQLite FTS5 + Background Image OCR'}</div>
          <span class="preview-chip" style="color:var(--status-success);background:var(--status-success-soft);">250 ${isZH ? '条记忆' : 'Clips'}</span>
        </div>
        <div style="padding:18px;display:flex;flex-direction:column;gap:10px;">
          <div class="preview-toolbar" style="min-height:34px;height:auto;padding:5px 8px;flex-wrap:wrap;">
            <span>🔍 ${isZH ? '搜索 “OAuth PKCE” → 命中 3 条文字 + 2 张截图' : 'Search "OAuth PKCE" → 3 text + 2 screenshots'}</span>
            <span class="preview-chip preview-chip-accent">FTS5 · 4ms</span>
          </div>
          <div class="preview-card-box" style="display:flex;align-items:center;justify-content:space-between;gap:10px;">
            <div>
              <div style="font-weight:600;font-size:12px;">${isZH ? '🖼️ 会议白板截图（图内 OCR 命中）' : '🖼️ Whiteboard Snapshot (OCR Hit)'}</div>
              <div style="font-size:11px;color:var(--text-secondary);">${isZH ? '单击直接输入原光标 · 右键直接导出原图' : 'Click to paste at cursor · Right-click to export PNG'}</div>
            </div>
            <span class="preview-chip preview-chip-accent">OCR</span>
          </div>
          <div style="display:flex;justify-content:space-between;font-size:11px;color:var(--text-secondary);">
            <span>${isZH ? '排序：加入时间 / 最近使用' : 'Sort: Added / Recently Used'}</span>
            <span>${isZH ? '已过滤：1Password · 钥匙串' : 'Filtered: 1Password · Keychain'}</span>
          </div>
        </div>
      `;
    }

    return `
      <div class="mac-titlebar">
        <div class="traffic-lights"><span class="tl tl-red"></span><span class="tl tl-yellow"></span><span class="tl tl-green"></span></div>
        <div class="mac-title-pill">${isZH ? '多段无损时间轴 & 硬件导出' : 'Multi-Segment Trim & Hardware Export'}</div>
        <span class="preview-chip">0.5× – 4×</span>
      </div>
      <div style="padding:18px;display:flex;flex-direction:column;gap:12px;">
        <div class="preview-timeline-track" style="height:44px;">
          <div class="tl-seg tl-seg-keep" style="flex:3;">${isZH ? '片段 1 · 保留' : 'Clip 1 · Keep'}</div>
          <div class="tl-seg tl-seg-cut" style="flex:1.6;">${isZH ? '卡顿已剔除' : 'Pause Cut'}</div>
          <div class="tl-seg tl-seg-keep" style="flex:3.4;">${isZH ? '片段 3 · 保留' : 'Clip 3 · Keep'}</div>
        </div>
        <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:8px;">
          <div class="preview-card-box" style="text-align:center;">
            <div style="font-weight:700;color:var(--accent-ink);">MP4 / HEVC</div>
            <div style="font-size:10.5px;color:var(--text-secondary);">VideoToolbox</div>
          </div>
          <div class="preview-card-box" style="text-align:center;">
            <div style="font-weight:700;color:var(--accent-ink);">GIF</div>
            <div style="font-size:10.5px;color:var(--text-secondary);">${isZH ? '帧差去重减重' : 'Frame Dedup'}</div>
          </div>
          <div class="preview-card-box" style="text-align:center;">
            <div style="font-weight:700;color:var(--accent-ink);">${isZH ? '画框美化' : 'Beautify'}</div>
            <div style="font-size:10.5px;color:var(--text-secondary);">0–48px ${isZH ? '留白' : 'Pad'}</div>
          </div>
        </div>
      </div>
    `;
  }

  window.ScreenMindSitePreviews = {
    renderHeroPreview,
    renderGlassLabCard,
    renderFeatureVisual
  };
})();
