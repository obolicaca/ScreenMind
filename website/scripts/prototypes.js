/* ==========================================================================
   ScreenMind Official Website — 1:1 Pure-Code Interactive UI Prototypes
   Extracted verbatim from screenmind-ui-blueprint-pure.html (Modules 01–08).
   Strictly excludes Module 09 (11-tab Preferences) and all office screenshots.
   Synced 1:1 with all 6 built-in themes, 2 brand logos, and ZH/EN language.
   ========================================================================== */

(function () {
  'use strict';

  const OUTER_FLAME_64 = 'M33.4 9.5 C33.4 9.5 48.2 21.8 49.4 35.6 C50.3 46.2 42.6 54.6 32.0 54.6 C21.4 54.6 14.2 46.8 14.2 37.0 C14.2 30.8 16.9 25.0 20.5 21.1 C21.0 24.4 22.3 26.8 24.1 28.0 C23.6 20.2 27.6 13.8 33.4 9.5 Z';
  const INNER_FLAME_64 = 'M32.6 25.2 C32.6 25.2 42.4 33.4 42.8 41.6 C43.1 47.9 38.4 52.2 32.1 52.2 C25.8 52.2 21.6 48.0 21.6 42.0 C21.6 35.8 26.8 29.8 32.6 25.2 Z';
  const S_WISP_64 = 'M36.6 23.4 C30.8 25.6 28.2 29.2 30.8 32.8 C33.4 36.2 40.2 37.2 39.8 43.2 C39.4 47.8 33.8 50.8 26.8 49.4 C31.2 47.8 33.8 45.4 33.6 42.4 C33.4 39.2 26.6 37.8 24.8 33.6 C23.0 29.2 28.2 23.6 36.6 23.4 Z';

  const THEME_SPECS = [
    {
      id: 'citrus_frost', zh: '柑橘冰霜', en: 'Citrus Frost', tagZh: '纯净纯色', tagEn: 'Solid Light',
      subZh: '暖杏高对比 · 柑橘灵焰', subEn: 'Warm Apricot · Citrus Flame', isGlass: false, isDark: false,
      dot: '#EA580C', accent: '#EA580C',
      iconBg: ['#FFFFFF', '#FFFDFB', '#FFF5EE'], flameOuter: ['#FF7B29', '#FF4D14', '#E02805'],
      flameInner: ['#FFBE7B', '#FF8E47'], frameStroke: '#FF5A1F', rim: 'rgba(234,88,12,0.14)', rimW: 1.25, isDarkIcon: false
    },
    {
      id: 'apple_monochrome', zh: '苹果极简黑白灰', en: 'Apple Monochrome', tagZh: '纯净纯色', tagEn: 'Gallery Mono',
      subZh: '极简画廊白 · 墨炭灵焰', subEn: 'Pure Gallery · Graphite', isGlass: false, isDark: false,
      dot: '#1D1D1F', accent: '#1D1D1F',
      iconBg: ['#FFFFFF', '#FAFAFC', '#F1F2F6'], flameOuter: ['#3A3B42', '#1F2024', '#0E0F12'],
      flameInner: ['#B8BCC6', '#7A7F8C'], frameStroke: '#1D1D1F', rim: 'rgba(29,29,31,0.12)', rimW: 1.25, isDarkIcon: false
    },
    {
      id: 'mist_frosted', zh: '云雾亮玻璃', en: 'Mist Frosted', tagZh: '亮毛玻璃', tagEn: 'Frosted Glass',
      subZh: '瓷雾通透底 · 冰川蓝', subEn: 'Porcelain Mist · Glacier Blue', isGlass: true, isDark: false,
      dot: '#0A84FF', accent: '#0A84FF',
      iconBg: ['#FFFFFF', '#F5FAFF', '#E6F2FF'], flameOuter: ['#47AEFF', '#0A84FF', '#0056CC'],
      flameInner: ['#C2E6FF', '#73C2FF'], frameStroke: '#0A84FF', rim: 'rgba(10,132,255,0.16)', rimW: 1.3, isDarkIcon: false
    },
    {
      id: 'liquid_crystal', zh: '液态冰晶玻璃', en: 'Liquid Crystal', tagZh: '液态玻璃', tagEn: 'Liquid Glass',
      subZh: '烟雾折光亮边 · 无边冰晶', subEn: 'Refractive Rim · Borderless', isGlass: true, isDark: true,
      dot: '#38BDF8', accent: '#38BDF8',
      iconBg: ['#6B8D87', '#334E53', '#192B32'], flameOuter: ['#67E8F9', '#0EA5E9', '#0369A1'],
      flameInner: ['#BAE6FD', '#38BDF8'], frameStroke: '#E0F2FE', rim: 'none', rimW: 0, isDarkIcon: true
    },
    {
      id: 'obsidian_smoked', zh: '深邃烟熏玻璃', en: 'Obsidian Smoked', tagZh: '暗色玻璃', tagEn: 'Smoked Dark',
      subZh: '曜石暗透质感 · 夜间护眼', subEn: 'Smoked Obsidian · Night Focus', isGlass: true, isDark: true,
      dot: '#141922', accent: '#38BDF8',
      iconBg: ['#222F44', '#121A27', '#090D15'], flameOuter: ['#60D5FA', '#0EA5E9', '#0369A1'],
      flameInner: ['#BAE6FD', '#38BDF8'], frameStroke: '#7DD3FC', rim: 'rgba(125,211,252,0.30)', rimW: 1.4, isDarkIcon: true
    },
    {
      id: 'sakura_mist', zh: '樱雾粉玻璃', en: 'Sakura Mist', tagZh: '樱粉玻璃', tagEn: 'Sakura Glass',
      subZh: '清透淡樱霞 · 柔粉毛玻璃', subEn: 'Airy Blush · Frosted Sakura', isGlass: true, isDark: false,
      dot: '#F28BB0', accent: '#F28BB0',
      iconBg: ['#FFFFFF', '#FFF6FA', '#FFE6F0'], flameOuter: ['#FB98BE', '#EA5B93', '#C42E68'],
      flameInner: ['#FFE0EC', '#FBA8C8'], frameStroke: '#EA5B93', rim: 'rgba(232,106,152,0.20)', rimW: 1.35, isDarkIcon: false
    }
  ];

  const protoState = {
    menuMode: 'normal',
    menuPermState: 'ready',
    menuRecPaused: false,
    splitTab: 'ai',
    splitAIView: 'chat',
    splitOCRMode: 'plain',
    splitShowFind: false,
    splitShowImg: true,
    activeAIMode: 'chat',
    clipMode: 'split',
    clipDetailTab: 'image',
    clipSort: 'added',
    clipMulti: false,
    captureView: 'markup',
    captureTool: 'shape',
    loupeFmt: 'hex',
    scrollStage: 'studio_edit',
    studioCrop: false,
    studioSplitDir: 'horizontal',
    studioSplitType: 'smart',
    recStage: 'studio_video',
    recSetupPreset: 'ratio16x9',
    recActivePaused: false,
    recActiveBrush: true,
    recTimelineMulti: true,
    recBeautify: 'obsidian',
    recPadding: 24,
    recGifFps: 15,
    recGifScale: 75,
    recGifColors: 256,
    recVideoFormat: 'mp4_h264',
    recVideoQuality: 'standard',
    recVideoFps: 60
  };

  let svgCounter = 0;

  function getSiteState() {
    const s = window.ScreenMindSite && window.ScreenMindSite.state;
    return s || { theme: 'citrus_frost', logo: 's_flow_flame', lang: 'zh' };
  }

  function t(zh, en) {
    return getSiteState().lang === 'en' ? en : zh;
  }

  function sf(name, swiftPt) {
    const map = window.SM_SITE_SF_MANIFEST || {};
    const pt = swiftPt || 13;
    const entry = map[name];
    if (!entry) return '';
    const uri = typeof entry === 'string' ? entry : entry.u;
    const sc = pt / 14.5;
    const w = typeof entry === 'string' ? pt : +(entry.w * sc).toFixed(2);
    const h = typeof entry === 'string' ? pt : +(entry.h * sc).toFixed(2);
    return `<span class="sf-ico" style="--ico-w:${w}px;--ico-h:${h}px;-webkit-mask-image:url('${uri}');mask-image:url('${uri}');" aria-hidden="true"></span>`;
  }

  function customIcon(name, size) {
    const map = window.SM_SITE_CUSTOM_MANIFEST || {};
    const s = size || 14.5;
    const svg = map[name];
    if (!svg) return '';
    return `<span class="c-ico" style="--ico-s:${s}px;" aria-hidden="true">${svg}</span>`;
  }

  function renderAppIconSVG(themeId, logoId, size, isDockHIG) {
    const th = THEME_SPECS.find((x) => x.id === themeId) || THEME_SPECS[0];
    const uid = 'smico' + (++svgCounter);
    const rimTag = th.rimW > 0
      ? `<rect x="0.85" y="0.85" width="62.3" height="62.3" rx="14.15" fill="none" stroke="${th.rim}" stroke-width="${th.rimW}"/>`
      : '';
    const markBody = logoId === 'capture_flame'
      ? `<g opacity="${th.isDarkIcon ? 0.72 : 0.42}" stroke="${th.frameStroke}" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round" fill="none">
          <path d="M10.5 23.5 L10.5 15.8 C10.5 12.87 12.87 10.5 15.8 10.5 L23.5 10.5"/>
          <path d="M53.5 40.5 L53.5 48.2 C53.5 51.13 51.13 53.5 48.2 53.5 L40.5 53.5"/>
        </g>
        <g transform="translate(32 32) scale(0.84) translate(-32 -32)">
          <path d="${OUTER_FLAME_64}" fill="url(#${uid}-fo)"/>
          <path d="${INNER_FLAME_64}" fill="url(#${uid}-fi)"/>
        </g>`
      : `<path d="${OUTER_FLAME_64}" fill="url(#${uid}-fo)"/>
         <path d="${INNER_FLAME_64}" fill="url(#${uid}-fi)" opacity="0.68"/>
         <path d="${S_WISP_64}" fill="rgba(255,255,255,0.96)"/>`;

    const inner = `
      <defs>
        <linearGradient id="${uid}-bg" gradientUnits="userSpaceOnUse" x1="10" y1="4" x2="54" y2="60">
          <stop offset="0%" stop-color="${th.iconBg[0]}"/>
          <stop offset="55%" stop-color="${th.iconBg[1]}"/>
          <stop offset="100%" stop-color="${th.iconBg[2]}"/>
        </linearGradient>
        <linearGradient id="${uid}-fo" gradientUnits="userSpaceOnUse" x1="32" y1="9" x2="32" y2="55">
          <stop offset="0%" stop-color="${th.flameOuter[0]}"/>
          <stop offset="52%" stop-color="${th.flameOuter[1]}"/>
          <stop offset="100%" stop-color="${th.flameOuter[2]}"/>
        </linearGradient>
        <linearGradient id="${uid}-fi" gradientUnits="userSpaceOnUse" x1="32" y1="24" x2="32" y2="53">
          <stop offset="0%" stop-color="${th.flameInner[0]}"/>
          <stop offset="100%" stop-color="${th.flameInner[1]}"/>
        </linearGradient>
        <linearGradient id="${uid}-sh" gradientUnits="userSpaceOnUse" x1="32" y1="0" x2="32" y2="26">
          <stop offset="0%" stop-color="#FFFFFF" stop-opacity="${th.isDarkIcon ? 0.28 : 0.55}"/>
          <stop offset="100%" stop-color="#FFFFFF" stop-opacity="0"/>
        </linearGradient>
        <clipPath id="${uid}-sq"><rect width="64" height="64" rx="15"/></clipPath>
      </defs>
      <g clip-path="url(#${uid}-sq)">
        <rect width="64" height="64" fill="url(#${uid}-bg)"/>
        <ellipse cx="32" cy="6" rx="34" ry="16" fill="url(#${uid}-sh)"/>
        ${markBody}
      </g>${rimTag}`;

    if (isDockHIG) {
      return `<svg width="${size}" height="${size}" viewBox="0 0 80 80" xmlns="http://www.w3.org/2000/svg" aria-hidden="true"><g transform="translate(7.81 7.81) scale(1.0059)" style="filter:drop-shadow(0 1px 2.2px rgba(0,0,0,0.24))">${inner}</g></svg>`;
    }
    return `<svg width="${size}" height="${size}" viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">${inner}</svg>`;
  }

  function renderMenuBarTemplateSVG(logoId, size) {
    const outer = 'M12.6 2.8 C12.6 2.8 18.6 7.8 19.1 13.4 C19.5 17.8 16.3 21.2 12.0 21.2 C7.7 21.2 4.8 18.0 4.8 14.0 C4.8 11.4 5.9 9.1 7.4 7.5 C7.6 8.9 8.1 9.8 8.9 10.3 C8.7 7.1 10.3 4.5 12.6 2.8 Z';
    const cutout = logoId === 'capture_flame'
      ? 'M12.1 10.5 C12.1 10.5 15.5 13.3 15.6 16.0 C15.7 18.0 14.2 19.1 12.0 19.1 C9.8 19.1 8.4 18.0 8.4 16.1 C8.4 14.0 10.2 12.0 12.1 10.5 Z'
      : 'M13.6 9.4 C11.5 10.2 10.4 11.5 11.4 12.8 C12.4 14.0 14.8 14.3 14.7 16.5 C14.6 18.1 12.7 19.1 10.3 18.6 C11.8 18.1 12.7 17.2 12.6 16.2 C12.5 15.1 10.2 14.6 9.5 13.1 C8.8 11.5 10.6 9.5 13.6 9.4 Z';
    return `<svg width="${size}" height="${size}" viewBox="0 0 24 24" fill="currentColor" xmlns="http://www.w3.org/2000/svg" aria-hidden="true"><path fill-rule="evenodd" d="${outer} ${cutout}"/></svg>`;
  }

  function renderThemePreviewMini(th) {
    const dots = '<span style="display:inline-flex;gap:3.5px;"><span style="width:6px;height:6px;border-radius:50%;background:#ff5f57;"></span><span style="width:6px;height:6px;border-radius:50%;background:#febc2e;"></span><span style="width:6px;height:6px;border-radius:50%;background:#28c840;"></span></span>';
    if (th.id === 'liquid_crystal') {
      return `
        <div style="height:68px;border-radius:9px;padding:8px;background:linear-gradient(135deg,#8DA8A0 0%,#526E69 52%,#2A3E3F 100%);border:1.25px solid rgba(255,255,255,0.82);display:flex;flex-direction:column;justify-content:space-between;box-shadow:inset 0 1px 0 rgba(255,255,255,0.45);">
          <div style="display:flex;align-items:center;justify-content:space-between;">
            ${dots}
            <span style="font-size:9px;font-weight:600;padding:1.5px 6px;border-radius:999px;background:rgba(255,255,255,0.24);color:#fff;border:0.6px solid rgba(255,255,255,0.65);">${t(th.tagZh, th.tagEn)}</span>
          </div>
          <div style="display:grid;grid-template-columns:1fr 1fr;gap:5px;">
            <div style="height:22px;border-radius:5px;background:rgba(255,255,255,0.14);border:1px solid rgba(56,189,248,0.85);"></div>
            <div style="height:22px;border-radius:5px;background:rgba(26,35,33,0.34);border:0.8px solid rgba(255,255,255,0.36);"></div>
          </div>
        </div>`;
    }
    const cfg = {
      apple_monochrome: { bg: '#F5F5F7', b: '1px solid rgba(0,0,0,0.09)', pb: 'rgba(29,29,31,0.09)', pt: '#1D1D1F', barBg: '#FFFFFF', barBorder: 'rgba(0,0,0,0.08)' },
      citrus_frost: { bg: '#FAF5F0', b: '1px solid rgba(234,88,12,0.18)', pb: '#FDECE2', pt: '#C2410C', barBg: '#FFFFFF', barBorder: 'rgba(234,88,12,0.18)' },
      mist_frosted: { bg: 'linear-gradient(135deg,#EDF4F8 0%,#D8E8F4 100%)', b: '1px solid rgba(255,255,255,0.92)', pb: 'rgba(10,132,255,0.14)', pt: '#0066CC', barBg: 'rgba(255,255,255,0.86)', barBorder: 'rgba(255,255,255,0.92)' },
      obsidian_smoked: { bg: 'linear-gradient(135deg,#1B2838 0%,#0F141E 100%)', b: '1px solid rgba(255,255,255,0.24)', pb: 'rgba(56,189,248,0.22)', pt: '#7DD3FC', barBg: 'rgba(255,255,255,0.10)', barBorder: 'rgba(255,255,255,0.18)' },
      sakura_mist: { bg: 'linear-gradient(135deg,#FFF1F6 0%,#FFE0EC 55%,#F9C8DC 100%)', b: '1px solid rgba(255,255,255,0.94)', pb: 'rgba(242,139,176,0.28)', pt: '#A83862', barBg: 'rgba(255,255,255,0.82)', barBorder: 'rgba(255,255,255,0.94)' }
    }[th.id];
    return `
      <div style="height:68px;border-radius:9px;padding:8px;background:${cfg.bg};border:${cfg.b};display:flex;flex-direction:column;justify-content:space-between;">
        <div style="display:flex;align-items:center;justify-content:space-between;">
          ${dots}
          <span style="font-size:9px;font-weight:600;padding:1.5px 6px;border-radius:999px;background:${cfg.pb};color:${cfg.pt};">${t(th.tagZh, th.tagEn)}</span>
        </div>
        <div style="display:flex;align-items:center;gap:5px;">
          <div style="flex:1;height:22px;border-radius:5px;background:${cfg.barBg};border:1px solid ${cfg.barBorder};"></div>
          <div style="width:22px;height:22px;border-radius:5px;background:${th.accent};flex-shrink:0;"></div>
        </div>
      </div>`;
  }

  function wrapScale(nativeW, nativeH, innerHtml) {
    return `
      <div class="proto-scale-slot" data-native-w="${nativeW}" data-native-h="${nativeH}">
        <div class="proto-scale-inner">${innerHtml}</div>
      </div>`;
  }

  /* ========================================================================
     MODULE 02: MENU BAR / TRAY CONTROL CENTER (312px) + 6-THEME DOCK ICONS
     ======================================================================== */
  function renderMenuBarProto(opts) {
    const site = getSiteState();
    const isRec = protoState.menuMode === 'recording';
    const recPaused = protoState.menuRecPaused;
    const perm = protoState.menuPermState;
    const permMeta = {
      ready: { color: 'var(--sm-success)', label: t('权限已就绪', 'Ready') },
      capture: { color: 'var(--sm-success)', label: t('录屏已就绪', 'Capture Ready') },
      missing: { color: 'var(--sm-danger)', label: t('待授权', 'Setup Needed') }
    }[perm] || { color: 'var(--sm-success)', label: t('权限已就绪', 'Ready') };
    const nextPerm = perm === 'ready' ? 'capture' : (perm === 'capture' ? 'missing' : 'ready');

    const tile = (sym, title, sub, sc) => `
      <div class="sm-mb-tile" style="padding:9px;border-radius:10px;background:var(--sm-card);border:1px solid var(--sm-border-card);display:flex;flex-direction:column;gap:5px;">
        <div style="display:flex;align-items:center;justify-content:space-between;">
          <span class="sm-mb-chip" style="width:24px;height:24px;border-radius:6.5px;background:var(--sm-control);display:inline-flex;align-items:center;justify-content:center;">${sf(sym, 12)}</span>
          <span class="tabular" style="font-family:var(--font-mono);font-size:10px;color:var(--sm-text3);">${sc}</span>
        </div>
        <div style="font-size:12.2px;font-weight:600;line-height:1.22;">${title}</div>
        <div style="font-size:10.2px;color:var(--sm-text2);line-height:1.22;">${sub}</div>
      </div>`;

    const recBanner = isRec ? `
      <div style="display:flex;align-items:center;gap:8px;padding:7px 10px;border-radius:9px;background:var(--sm-card);border:1px solid color-mix(in srgb,${recPaused ? 'var(--sm-warning)' : 'var(--sm-accent)'} 48%,transparent);">
        <span style="width:8px;height:8px;border-radius:50%;background:${recPaused ? 'var(--sm-warning)' : 'var(--sm-accent)'};flex-shrink:0;"></span>
        <div style="flex:1;line-height:1.2;">
          <div style="font-size:11.5px;font-weight:600;">${recPaused ? t('已暂停', 'Paused') : t('录屏中', 'Recording')}</div>
          <div class="tabular" style="font-size:10.5px;font-family:var(--font-mono);color:var(--sm-text2);">00:42</div>
        </div>
        <button type="button" data-proto-toggle="menuRecPaused" class="sm-btn-24" style="border-radius:6px;background:var(--sm-control);" aria-label="${recPaused ? t('继续', 'Resume') : t('暂停', 'Pause')}">${sf(recPaused ? 'play.fill' : 'pause.fill', 11)}</button>
        <span style="height:24px;padding:0 9px;border-radius:6px;background:var(--sm-accent);color:var(--sm-accent-fg);font-size:11px;font-weight:600;display:inline-flex;align-items:center;">${t('停止', 'Stop')}</span>
      </div>` : '';

    const menuWin = `
      <div class="sm-win" style="width:312px;padding:11px;border-radius:12px;background:var(--sm-menubar-bg);background-image:var(--sm-sheen);display:flex;flex-direction:column;gap:9px;flex-shrink:0;text-align:left;">
        <div style="display:flex;align-items:center;justify-content:space-between;">
          <div style="display:flex;align-items:center;gap:7px;">
            <div style="width:20px;height:20px;border-radius:5.5px;overflow:hidden;">${renderAppIconSVG(site.theme, site.logo, 20, false)}</div>
            <strong style="font-size:13px;font-weight:700;">ScreenMind</strong>
          </div>
          <button type="button" data-proto-set="menuPermState:${nextPerm}" style="display:inline-flex;align-items:center;gap:5px;height:22px;padding:0 8px;border-radius:999px;background:var(--sm-card);border:1px solid var(--sm-border-card);font-size:10.5px;font-weight:500;color:var(--sm-text2);">
            <span style="width:6.5px;height:6.5px;border-radius:50%;background:${permMeta.color};"></span>
            ${permMeta.label}
          </button>
        </div>

        ${recBanner}

        <div style="display:grid;grid-template-columns:1fr 1fr;gap:7px;">
          ${tile('crop', t('截图与贴图', 'Capture & Pin'), t('选区 · 窗口吸附 · Pin', 'Area · Snap · Pin'), '⇧⌘A')}
          ${tile('text.viewfinder', t('OCR 与翻译', 'OCR & Translate'), t('本地识字 · 双栏问答', 'Offline OCR · Split AI'), '⇧⌘O')}
          ${tile('record.circle', t('屏幕录制', 'Screen Record'), t('区域 / 全屏 · 剪辑导出', 'Region · Trim · GIF/MP4'), '⇧⌘R')}
          ${tile('clipboard', t('超级剪贴板', 'Super Clipboard'), t('历史记忆 · 图内 OCR', 'FTS5 · Image OCR'), '⇧⌘V')}
        </div>

        <div class="sm-mb-tile" style="padding:8px 10px;border-radius:10px;background:var(--sm-card);border:1px solid var(--sm-border-card);display:flex;align-items:center;justify-content:space-between;gap:8px;">
          <div style="display:flex;align-items:center;gap:9px;">
            <span class="sm-mb-chip" style="width:26px;height:26px;border-radius:7px;background:var(--sm-control);display:inline-flex;align-items:center;justify-content:center;">${sf('macwindow', 12.5)}</span>
            <div style="display:flex;flex-direction:column;gap:1.5px;">
              <div style="font-size:12.2px;font-weight:600;line-height:1.2;">${t('抓当前窗口问 AI', 'Ask AI on Window')}</div>
              <div style="font-size:10.5px;color:var(--sm-text2);line-height:1.2;">VS Code</div>
            </div>
          </div>
          <span class="tabular" style="font-family:var(--font-mono);font-size:10.5px;color:var(--sm-text3);">⌥⌘A</span>
        </div>

        <div style="display:grid;grid-template-columns:repeat(3,1fr);gap:6px;">
          <div class="sm-mb-pill" style="padding:5px 4px;border-radius:8px;background:${isRec ? 'var(--sm-accent-soft)' : 'var(--sm-card)'};border:1px solid ${isRec ? 'color-mix(in srgb,var(--sm-accent) 45%,transparent)' : 'var(--sm-border-card)'};color:${isRec ? 'var(--sm-accent-ink)' : 'var(--sm-text)'};display:flex;flex-direction:column;align-items:center;gap:3px;">
            <span style="width:22px;height:22px;display:inline-flex;align-items:center;justify-content:center;">${sf('pin', 11.5)}</span>
            <span style="font-size:10.5px;font-weight:${isRec ? '600' : '500'};">${isRec ? t('贴图 (1)', 'Pins (1)') : t('贴图 (0)', 'Pins (0)')}</span>
          </div>
          <div class="sm-mb-pill" style="padding:5px 4px;border-radius:8px;background:var(--sm-card);border:1px solid var(--sm-border-card);display:flex;flex-direction:column;align-items:center;gap:3px;">
            <span style="width:22px;height:22px;display:inline-flex;align-items:center;justify-content:center;">${sf('arrow.counterclockwise', 11.5)}</span>
            <span style="font-size:10.5px;font-weight:500;">${t('重复选区', 'Repeat')}</span>
          </div>
          <div class="sm-mb-pill" style="padding:5px 4px;border-radius:8px;background:var(--sm-card);border:1px solid var(--sm-border-card);display:flex;flex-direction:column;align-items:center;gap:3px;">
            <span style="width:22px;height:22px;display:inline-flex;align-items:center;justify-content:center;">${sf('eyedropper', 11.5)}</span>
            <span style="font-size:10.5px;font-weight:500;">${t('屏幕取色', 'Color')}</span>
          </div>
        </div>

        ${isRec ? `
          <div style="display:flex;align-items:center;justify-content:space-between;padding:6px 10px;border-radius:8px;background:var(--sm-card);border:1px solid var(--sm-border-card);">
            <span style="display:inline-flex;align-items:center;gap:6px;font-size:11.2px;font-weight:500;">${sf('cursorarrow.click', 11)} ${t('穿透贴图 (1)', 'Click-Through (1)')}</span>
            <span style="font-size:10.5px;color:var(--sm-text2);">${t('退出穿透', 'Exit')}</span>
          </div>` : ''}

        <div class="sm-hdiv"></div>

        <div style="display:flex;align-items:center;justify-content:space-between;padding:0 2px;font-size:11.8px;font-weight:500;color:var(--sm-text2);">
          <span style="display:inline-flex;align-items:center;gap:5px;">${sf('gearshape', 11.5)} <span>${t('偏好设置…', 'Settings…')}</span> <span class="tabular" style="font-family:var(--font-mono);font-size:10.5px;color:var(--sm-text3);">⌘,</span></span>
          <span style="display:inline-flex;align-items:center;gap:4px;"><span>${t('退出', 'Quit')}</span> <span class="tabular" style="font-family:var(--font-mono);font-size:10.5px;color:var(--sm-text3);">⌘Q</span></span>
        </div>
      </div>`;

    if (opts && opts.compactOnly) {
      return wrapScale(312, isRec ? 444 : 360, menuWin);
    }

    const trayChip = `
      <div style="display:inline-flex;align-items:center;gap:8px;padding:6px 12px;border-radius:9px;background:rgba(12,16,24,0.82);border:1px solid rgba(255,255,255,0.16);color:#fff;font-size:11.5px;margin-bottom:12px;">
        <span style="color:#94a3b8;">${isRec ? t('托盘录制态', 'Tray Live') : t('菜单栏 / 托盘模板图', 'Menu Bar / Tray Icon')}</span>
        <span style="width:1px;height:12px;background:rgba(255,255,255,0.18);"></span>
        ${isRec
          ? `<span class="tabular" style="color:${recPaused ? '#F59E0B' : 'var(--sm-live-dot)'};font-family:var(--font-mono);font-weight:600;display:inline-flex;align-items:center;gap:4px;"><span style="width:8px;height:8px;border-radius:50%;background:currentColor;"></span>00:42</span>`
          : renderMenuBarTemplateSVG(site.logo, 18)}
      </div>`;

    const dockGrid = THEME_SPECS.map((th) => `
      <button type="button" data-pick-site-theme="${th.id}" style="display:flex;flex-direction:column;align-items:center;gap:5px;padding:8px 6px;border-radius:10px;background:${th.id === site.theme ? 'rgba(255,255,255,0.16)' : 'rgba(255,255,255,0.06)'};border:1px solid ${th.id === site.theme ? 'rgba(255,255,255,0.52)' : 'rgba(255,255,255,0.10)'};transition:transform 140ms ease,background 140ms ease;">
        ${renderAppIconSVG(th.id, site.logo, 44, true)}
        <span style="font-size:10.5px;font-weight:600;color:#f8fafc;white-space:nowrap;">${t(th.zh, th.en)}</span>
      </button>`).join('');

    const fullHtml = `
      <div style="width:540px;display:flex;align-items:flex-start;gap:18px;text-align:left;">
        <div style="display:flex;flex-direction:column;align-items:flex-end;">
          ${trayChip}
          ${menuWin}
        </div>
        <div style="flex:1;display:flex;flex-direction:column;gap:10px;padding-top:42px;">
          <div style="padding:12px;border-radius:12px;background:rgba(15,23,42,0.58);backdrop-filter:blur(14px);border:1px solid rgba(255,255,255,0.14);">
            <div style="font-size:11px;font-weight:600;color:#e2e8f0;margin-bottom:9px;">${t('6 主题联动程序坞 / 任务栏图标', '6-Theme Synced App Icons')}</div>
            <div style="display:grid;grid-template-columns:repeat(2,1fr);gap:7px;">${dockGrid}</div>
          </div>
        </div>
      </div>`;

    return wrapScale(540, isRec ? 488 : 420, fullHtml);
  }

  /* ========================================================================
     MODULE 03: DUAL-PANE OCR / TRANSLATION / MULTIMODAL AI (1080×700)
     ======================================================================== */
  function renderSplitProto() {
    const site = getSiteState();
    const isAI = protoState.splitTab === 'ai';
    const ocrMode = protoState.splitOCRMode;
    const aiView = protoState.splitAIView;

    let ocrBody = '';
    if (ocrMode === 'code') {
      ocrBody = `<pre style="margin:0;padding:12px 14px;min-height:100%;background:var(--sm-code-bg);font-family:var(--font-mono);font-size:12.4px;line-height:1.52;color:var(--sm-read-text);white-space:pre-wrap;">// ScreenMindCore.swift — Native Theme Optical Matrix
public static let liquidCrystal = ThemePalette(
  bgWindowHex: 0x2E3835, windowTintAlpha: 0.50,
  accentPrimaryHex: 0x38BDF8, hasLuminousRim: true
)</pre>`;
    } else if (ocrMode === 'markdown') {
      ocrBody = `<div style="padding:12px 14px;font-size:13px;line-height:1.56;color:var(--sm-read-text);display:flex;flex-direction:column;gap:8px;">
        <div style="font-size:14.2px;font-weight:600;">${t('接口延迟与并发排查笔记', 'Latency & Concurrency Audit Notes')}</div>
        <ul style="margin:0;padding-left:18px;display:flex;flex-direction:column;gap:4px;">
          <li>${t('离线 Vision / Windows OCR 在 400ms 内完成中英混排识字', 'Offline Vision / Windows OCR extracts mixed CJK & English in <400ms')}</li>
          <li>${t('右栏流式响应支持免 Key 9 引擎联网与 MCP 安全写入审批', 'Streaming AI integrates zero-key 9-engine web search & MCP write approval')}</li>
        </ul>
        <div style="padding:6px 9px;border-radius:6px;background:var(--sm-code-bg);font-family:var(--font-mono);font-size:11.4px;">swift test → 213 passed · 0 warnings</div>
      </div>`;
    } else {
      ocrBody = `<div style="padding:12px 14px;font-size:13.2px;line-height:1.56;color:var(--sm-read-text);">
        <div>${t('错误定位：TaskGroup 在高并发流式取消时未释放旧代 generation 句柄。', 'Error trace: TaskGroup retained a stale generation handle on rapid stream cancel.')}</div>
        <div style="margin-top:6px;">${t('建议在 AgentLoop 中为每轮推理分配单调递增的 generationID，并在写入前校验归属。', 'Assign a monotonic generationID per turn in AgentLoop and validate ownership before commit.')}</div>
        <div style="margin-top:6px;">${t('本地 Vision / WinRT 离线引擎已提取 381 字符，右侧可直接追问代码修复或一键精译。', 'Offline OCR extracted 381 chars — ask AI for a patch or switch to Translate on the right.')}</div>
      </div>`;
    }

    const aiStreamBody = aiView === 'rich' ? `
      <div style="padding:11px;border-radius:10px;background:var(--sm-bubble-ai);color:var(--sm-bubble-ai-text);border:1px solid var(--sm-read-border);display:flex;flex-direction:column;gap:9px;position:relative;">
        <div style="padding:7px 9px;border-radius:8px;background:var(--sm-code-bg);display:flex;flex-direction:column;gap:4px;">
          <div style="font-size:11.2px;font-weight:500;color:var(--sm-read-text2);display:flex;align-items:center;gap:5px;">
            ${sf('chevron.down', 9.5)} ${sf('brain', 11)} <span class="tabular">${t('正在思考… 2.4s（312 字）', 'Thinking… 2.4s (312 chars)')}</span>
          </div>
          <div style="font-size:11.5px;line-height:1.45;color:var(--sm-read-text2);">${t('先调用 github-mcp 检索最近提交记录，再对比并发隔离方案…', 'Querying github-mcp for recent commits, then verifying actor isolation…')}</div>
        </div>
        <div style="padding:7px 9px;border-radius:8px;background:var(--sm-control);border:1px solid var(--sm-border-subtle);display:flex;flex-direction:column;gap:5px;">
          <div style="display:flex;align-items:center;gap:6px;font-size:11.2px;">
            <span style="color:var(--sm-success);display:inline-flex;">${sf('checkmark.circle.fill', 11.5)}</span>
            <span style="font-family:var(--font-mono);font-weight:600;">github-mcp / search_code</span>
            <span style="padding:1px 5px;border-radius:4px;background:color-mix(in srgb,var(--sm-success) 16%,transparent);color:var(--sm-success);font-size:9.5px;font-weight:600;">${t('已完成', 'Done')}</span>
            <span class="tabular" style="font-family:var(--font-mono);font-size:10px;color:var(--sm-text2);margin-left:auto;">148ms</span>
          </div>
        </div>
        <div style="border-radius:9px;background:var(--sm-code-bg);border:1px solid var(--sm-read-border-subtle);overflow:hidden;">
          <div style="height:25px;padding:0 9px;border-bottom:1px solid var(--sm-read-border-subtle);display:flex;align-items:center;justify-content:space-between;font-family:var(--font-mono);font-size:10.5px;color:var(--sm-read-text2);">
            <span>swift</span>
            <span style="display:inline-flex;align-items:center;gap:4px;padding:2px 6px;border-radius:5px;background:var(--sm-control);font-family:var(--font-ui);font-size:10.5px;">${customIcon('copy_squares', 11)} ${t('复制代码', 'Copy')}</span>
          </div>
          <pre style="margin:0;padding:8px 10px;font-family:var(--font-mono);font-size:11.4px;line-height:1.45;color:var(--sm-read-text);">guard activeGen == turnGen else { return }</pre>
        </div>
        <div style="border-radius:8px;border:1px solid var(--sm-read-border-subtle);overflow:hidden;font-size:11.2px;">
          <div style="height:25px;padding:0 9px;background:var(--sm-code-bg);border-bottom:1px solid var(--sm-read-border-subtle);display:flex;align-items:center;justify-content:space-between;">
            <span style="font-family:var(--font-mono);font-size:10.5px;color:var(--sm-read-text2);">${t('表格（2 行）', 'Table (2 rows)')}</span>
            <span style="display:inline-flex;gap:5px;font-size:10.2px;color:var(--sm-read-text2);">
              <span style="display:inline-flex;align-items:center;gap:3px;padding:1.5px 6px;border-radius:4.5px;background:var(--sm-control);">${customIcon('copy_squares', 10.5)} TSV</span>
              <span style="display:inline-flex;align-items:center;gap:3px;padding:1.5px 6px;border-radius:4.5px;background:var(--sm-control);">${customIcon('copy_squares', 10.5)} Markdown</span>
            </span>
          </div>
          <div style="display:grid;grid-template-columns:1fr 1fr;padding:5px 9px;border-bottom:1px solid var(--sm-read-border-subtle);font-weight:600;background:var(--sm-control);"><span>Engine</span><span>Latency</span></div>
          <div style="display:grid;grid-template-columns:1fr 1fr;padding:5px 9px;font-family:var(--font-mono);font-size:10.6px;"><span>Offline Vision OCR</span><span>431ms</span></div>
        </div>
        <div style="display:flex;flex-wrap:wrap;gap:5px;">
          <span style="display:inline-flex;align-items:center;gap:4px;padding:3px 7px;border-radius:6px;background:var(--sm-code-bg);font-size:10.5px;color:var(--sm-read-text2);"><strong style="font-family:var(--font-mono);color:var(--sm-read-accent);">[1]</strong> Swift Concurrency Spec ${sf('arrow.up.right', 8.5)}</span>
        </div>
      </div>` : `
      <div style="display:flex;flex-direction:column;align-items:flex-end;gap:4px;">
        <div style="max-width:86%;padding:8.5px 12px;border-radius:10px;background:var(--sm-bubble-user);color:var(--sm-bubble-user-text);border:1px solid var(--sm-bubble-user-border);font-size:12.8px;line-height:1.48;">
          ${t('结合左侧截图与报错原文，帮我定位根因并生成一条修复 Issue。', 'Analyze the captured error on the left, diagnose the root cause, and draft a fix issue.')}
        </div>
        <div style="display:flex;gap:3px;">
          <span class="sm-btn-25">${customIcon('copy_squares', 13.5)}</span>
          <span class="sm-btn-25">${customIcon('quote_marks', 13.5)}</span>
          <span class="sm-btn-25">${customIcon('edit_pencil', 13.5)}</span>
          <span class="sm-btn-25">${customIcon('more_dots', 13.5)}</span>
        </div>
      </div>
      <div style="display:flex;flex-direction:column;gap:4px;">
        <div style="padding:11px;border-radius:10px;background:var(--sm-bubble-ai);color:var(--sm-bubble-ai-text);border:1px solid var(--sm-read-border);display:flex;flex-direction:column;gap:8px;">
          <div style="padding:6px 9px;border-radius:8px;background:var(--sm-code-bg);font-size:11.2px;font-weight:500;color:var(--sm-read-text2);display:flex;align-items:center;gap:5px;">
            ${sf('chevron.right', 9.5)} ${sf('brain', 11)} <span class="tabular">${t('已思考 3.8s（640 字）', 'Thought for 3.8s (640 chars)')}</span>
          </div>
          <div style="font-size:13px;line-height:1.54;color:var(--sm-read-text);">
            <div style="font-size:13.8px;font-weight:600;margin-bottom:4px;">${t('根因与修复方案', 'Root Cause & Fix')}</div>
            <p style="margin:0;">${t('旧流式任务在快速重发时覆盖了新任务的取消令牌。引入单调 generation 校验即可彻底避免并发串台。', 'A stale stream task overwrote the newer cancel token during rapid re-send. Guarding removal with a monotonic generation ID prevents stale races.')}</p>
          </div>
        </div>
        <div style="display:flex;align-items:center;gap:3px;">
          <span class="sm-btn-25">${customIcon('copy_squares', 13.5)}</span>
          <span class="sm-btn-25">${customIcon('copy_markdown', 13.5)}</span>
          <span class="sm-btn-25">${customIcon('retry_arc', 13.5)}</span>
          <span class="sm-btn-25">${customIcon('quote_marks', 13.5)}</span>
          <span class="sm-btn-25">${customIcon('speaker_wave', 13.5)}</span>
          <span class="sm-btn-25">${customIcon('pulse_waveform', 14)}</span>
          <span class="sm-btn-25">${customIcon('more_dots', 13.5)}</span>
          <span class="tabular" style="font-size:10.8px;color:var(--sm-text3);margin-left:5px;">17:02</span>
        </div>
      </div>
      <div style="padding:10px 11px;border-radius:9.5px;background:var(--sm-card);border:1.1px solid color-mix(in srgb,var(--sm-warning) 45%,transparent);display:flex;flex-direction:column;gap:8px;">
        <div style="display:flex;align-items:center;gap:6px;">
          <span style="color:var(--sm-warning);display:inline-flex;">${sf('exclamationmark.shield.fill', 13.5)}</span>
          <span style="font-size:12px;font-weight:600;">${t('确认执行 MCP 写入工具', 'Approve Mutating MCP Tool')}</span>
          <span style="padding:2px 6px;border-radius:4.5px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);font-family:var(--font-mono);font-size:10.8px;font-weight:500;">github / create_issue</span>
        </div>
        <pre style="margin:0;padding:7px 9px;border-radius:6.5px;background:var(--sm-control);border:1px solid var(--sm-border-subtle);font-family:var(--font-mono);font-size:10.5px;white-space:pre-wrap;word-break:break-word;overflow:hidden;">{"title": "Guard AI stream cancel by generation", "labels": ["bug"]}</pre>
        <div style="display:flex;align-items:center;gap:6px;">
          <span style="height:24px;padding:0 10px;border-radius:6px;background:color-mix(in srgb,var(--sm-danger) 10%,transparent);color:var(--sm-danger);font-size:11px;font-weight:600;display:inline-flex;align-items:center;">${t('拒绝', 'Deny')}</span>
          <div style="flex:1;"></div>
          <span class="sm-secondary-btn" style="height:24px;border-radius:6px;font-size:11px;">${t('本会话允许', 'Allow Session')}</span>
          <span class="sm-primary-btn" style="height:24px;border-radius:6px;font-size:11px;">${t('允许一次', 'Allow Once')}</span>
        </div>
      </div>`;

    const composerSection = aiView === 'rich' ? `
      <div style="display:flex;flex-direction:column;flex-shrink:0;">
        <div style="margin:0 10px -1px;padding:5px 10px;border-radius:9px 9px 0 0;background:var(--sm-control);border:1px solid var(--sm-border-card);border-bottom:0;display:flex;align-items:center;gap:6px;font-size:11.6px;">
          <span style="color:var(--sm-text2);display:inline-flex;">${sf('arrow.turn.down.right', 10.5)}</span>
          <span style="flex:1;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;">${t('补写一份单元测试用例并总结改动点', 'Draft unit tests and summarize changes')}</span>
          <span style="height:21px;padding:0 7px;border-radius:5px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);font-size:10.8px;font-weight:600;display:inline-flex;align-items:center;gap:3px;">${sf('arrow.turn.down.right', 9.5)} ${t('引导', 'Steer')}</span>
        </div>
        <div class="sm-card-10" style="display:flex;flex-direction:column;gap:6px;border-style:dashed;border-color:var(--sm-accent);">
          <div style="display:flex;flex-wrap:wrap;gap:5px;padding:8px 10px 0;">
            <span style="display:inline-flex;align-items:center;gap:4px;padding:2.5px 7px;border-radius:6px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);font-size:10.6px;font-weight:500;">${sf('doc.text', 10)} AgentLoop.swift ${sf('xmark', 8.5)}</span>
            <span style="display:inline-flex;align-items:center;gap:4px;height:22px;padding:0 7px;border-radius:6px;background:rgba(52,211,153,0.20);color:#10b981;font-size:10.8px;font-weight:500;">${sf('photo', 10.5)} Screenshot.png</span>
          </div>
          <div style="font-size:12.4px;color:var(--sm-text3);min-height:20px;padding:0 12px;">${t('继续输入…（↵ 排队，⇧↵ 换行）', 'Continue typing… (↵ queue, ⇧↵ newline)')}</div>
          <div style="display:flex;justify-content:flex-end;align-items:center;gap:6px;padding:0 10px 8px;">
            <span style="width:28px;height:28px;border-radius:6px;display:inline-flex;align-items:center;justify-content:center;color:var(--sm-text2);">${sf('clipboard', 13.5)}</span>
            <span style="width:28px;height:28px;border-radius:6px;background:var(--sm-accent);color:var(--sm-accent-fg);display:inline-flex;align-items:center;justify-content:center;gap:2.2px;">
              <i style="width:2.2px;height:6px;border-radius:2px;background:currentColor;"></i>
              <i style="width:2.2px;height:13px;border-radius:2px;background:currentColor;"></i>
              <i style="width:2.2px;height:8.5px;border-radius:2px;background:currentColor;"></i>
            </span>
            <span style="width:28px;height:28px;border-radius:6px;background:var(--sm-accent);color:var(--sm-accent-fg);display:inline-flex;align-items:center;justify-content:center;">${sf('stop.fill', 10)}</span>
          </div>
        </div>
      </div>` : `
      <div class="sm-card-10" style="display:flex;flex-direction:column;gap:6px;">
        <div style="font-size:12.6px;color:var(--sm-text3);min-height:26px;padding:9px 12px 0;">${t('继续提问或输入 / 唤起指令…（↵ 发送，⇧↵ 换行）', 'Ask or type / for commands… (↵ send, ⇧↵ newline)')}</div>
        <div style="display:flex;justify-content:flex-end;align-items:center;gap:6px;padding:0 10px 8px;">
          <span style="width:28px;height:28px;border-radius:6px;display:inline-flex;align-items:center;justify-content:center;color:var(--sm-text2);">${sf('clipboard', 13.5)}</span>
          <span style="width:28px;height:28px;border-radius:6px;display:inline-flex;align-items:center;justify-content:center;color:var(--sm-text2);">${sf('mic', 13)}</span>
          <span style="width:28px;height:28px;border-radius:6px;background:var(--sm-control);display:inline-flex;align-items:center;justify-content:center;color:var(--sm-text2);opacity:0.7;">${sf('arrow.up', 12.2)}</span>
        </div>
      </div>`;

    const rightPane = isAI ? `
      <div style="display:flex;flex-direction:column;gap:10px;padding:10px 12px 12px 8px;min-width:0;flex:1;background:var(--sm-pane-bg);">
        <div class="sm-toolbar" style="gap:4px;">
          <span style="height:26px;max-width:154px;padding:0 9px;border-radius:7.5px;background:var(--sm-control);border:1px solid var(--sm-border-card);display:inline-flex;align-items:center;gap:5px;font-size:11.6px;font-weight:500;white-space:nowrap;overflow:hidden;">
            <span style="overflow:hidden;text-overflow:ellipsis;">claude-sonnet-4</span>
            ${sf('chevron.down', 8.5)}
          </span>
          <span class="sm-vdiv"></span>
          <span class="sm-btn-24 is-active">${sf('globe', 12.2)}</span>
          <span class="sm-btn-24 is-active" style="position:relative;">
            ${sf('point.3.connected.trianglepath.dotted', 12.2)}
            <span class="tabular" style="position:absolute;top:-2px;right:-3px;font-size:8.5px;font-weight:700;padding:0 3.5px;border-radius:99px;background:var(--sm-accent);color:var(--sm-accent-fg);line-height:13px;">2</span>
          </span>
          <span class="sm-btn-24">${sf('sparkles', 12.2)}</span>
          <span class="sm-vdiv"></span>
          <span class="sm-btn-24">${sf('list.bullet.rectangle', 12.2)}</span>
          <span class="sm-btn-24">${sf('chevron.left.forwardslash.chevron.right', 12.2)}</span>
          <span class="sm-btn-24">${sf('stethoscope', 12.2)}</span>
          <span class="sm-btn-24">${sf('tablecells', 12.2)}</span>
          <span class="sm-btn-24">${sf('plus.circle', 12.2)}</span>
          <div style="flex:1;"></div>
          <span class="sm-vdiv"></span>
          <div style="display:inline-flex;align-items:center;gap:2px;">
            <span class="sm-btn-24">${sf('clock.arrow.circlepath', 12.2)}</span>
            <span class="sm-btn-24">${customIcon('copy_squares', 13.7)}</span>
            <span class="sm-btn-24">${sf('arrow.clockwise', 12.2)}</span>
            <span class="sm-btn-24">${sf('trash', 12.2)}</span>
          </div>
        </div>
        <div class="sm-card sm-scroll" style="flex:1;min-height:0;padding:13px;display:flex;flex-direction:column;gap:11px;">
          ${aiStreamBody}
        </div>
        ${composerSection}
      </div>` : `
      <div style="display:flex;flex-direction:column;gap:10px;padding:10px 12px 12px 8px;min-width:0;flex:1;background:var(--sm-pane-bg);">
        <div class="sm-toolbar" style="gap:4px;">
          <span class="sm-picker" style="width:84px;">${t('大模型精译', 'AI Pro')} ${sf('chevron.up.chevron.down', 9)}</span>
          <span class="sm-vdiv"></span>
          <span class="sm-picker" style="width:78px;">${t('自动检测', 'Auto')} ${sf('chevron.up.chevron.down', 9)}</span>
          <span style="width:22px;height:22px;border-radius:6px;display:inline-flex;align-items:center;justify-content:center;color:var(--sm-text2);">${sf('arrow.left.arrow.right', 10.5)}</span>
          <span class="sm-picker" style="width:78px;">${t('简体中文', 'Chinese')} ${sf('chevron.up.chevron.down', 9)}</span>
          <span class="sm-vdiv"></span>
          <span class="sm-picker" style="width:82px;">${t('技术文档', 'Technical')} ${sf('chevron.up.chevron.down', 9)}</span>
          <div style="flex:1;"></div>
          <div style="display:inline-flex;align-items:center;gap:3px;">
            <span class="sm-btn-24">${sf('speaker.wave.2', 12.2)}</span>
            <span class="sm-btn-24">${customIcon('copy_squares', 13.7)}</span>
            <span style="width:26px;height:26px;border-radius:7px;background:var(--sm-accent);color:var(--sm-accent-fg);display:inline-flex;align-items:center;justify-content:center;">${sf('arrow.clockwise', 11.8)}</span>
          </div>
        </div>
        <div class="sm-read-sheet" style="flex:1;display:flex;flex-direction:column;justify-content:space-between;overflow:hidden;">
          <div style="padding:14px;font-size:13.4px;line-height:1.62;">
            <p style="margin:0 0 12px;">${t('1:1 双栏翻译对照视图：左侧展示离线 OCR 原文与原始截图，右侧实时流式输出大模型精译，技术术语与代码片段保持精准直白。', '1:1 split translation view: offline OCR text & original image on the left, live AI Pro translation on the right preserving code and technical terminology.')}</p>
            <p style="margin:0;color:var(--sm-read-text2);">${t('支持技术文档 / 地道润色 / 学术严谨 3 种译文风格，内置语音朗读、一键复制译文与随时切换重译。', 'Supports Technical / Natural / Academic styles with built-in speech playback, one-click copy, and instant re-translate.')}</p>
          </div>
          <div class="tabular" style="height:30px;padding:0 12px;border-top:1px solid var(--sm-border-subtle);background:var(--sm-read-footer-bg);display:flex;align-items:center;font-family:var(--font-mono);font-size:11px;color:var(--sm-read-text2);">
            <span>${t('大模型精译 · claude-sonnet-4 · 技术文档 · 精准直白', 'AI Pro · claude-sonnet-4 · Technical · Accurate')}</span>
          </div>
        </div>
      </div>`;

    const html = `
      <div class="sm-win" style="width:1080px;height:668px;display:flex;flex-direction:column;text-align:left;">
        <div class="sm-titlebar">
          <div style="display:flex;align-items:center;gap:10px;">
            <div class="sm-traffic"><span class="sm-tl sm-tl-r"></span><span class="sm-tl sm-tl-y"></span><span class="sm-tl sm-tl-g"></span></div>
            <div style="width:18px;height:18px;border-radius:4.5px;overflow:hidden;">${renderAppIconSVG(site.theme, site.logo, 18, false)}</div>
            <strong style="font-size:13.5px;font-weight:600;">${t('识别结果', 'OCR Result')}</strong>
          </div>
          <div class="sm-seg" style="position:absolute;left:50%;transform:translateX(-50%);width:196px;height:30px;padding:3px;border-radius:9px;">
            <button type="button" class="sm-seg-btn ${isAI ? 'is-active' : ''}" style="flex:1;height:100%;padding:0;border-radius:7px;font-size:12.2px;" data-proto-set="splitTab:ai">${sf('sparkles', 11.5)} ${t('AI 问答', 'AI Chat')}</button>
            <button type="button" class="sm-seg-btn ${!isAI ? 'is-active' : ''}" style="flex:1;height:100%;padding:0;border-radius:7px;font-size:12.2px;" data-proto-set="splitTab:translate">${sf('character.book.closed', 11.5)} ${t('翻译对照', 'Translate')}</button>
          </div>
          <div style="display:flex;align-items:center;gap:6px;">
            <span class="sm-tile-28-r7 is-soft-active">${sf('sidebar.right', 13)}</span>
            <span class="sm-vdiv"></span>
            <span class="sm-tile-28-r7">${sf('gearshape', 13)}</span>
            <span class="sm-tile-28-r7">${sf('pin', 12.5)}</span>
          </div>
        </div>
        <div style="display:flex;flex:1;min-height:0;">
          <div style="flex:1;min-width:0;display:flex;flex-direction:column;gap:10px;padding:10px 8px 12px 12px;background:var(--sm-pane-bg);">
            <div class="sm-toolbar">
              <button type="button" class="sm-btn-24 ${ocrMode === 'plain' ? 'is-active' : ''}" data-proto-set="splitOCRMode:plain" title="${t('纯文本', 'Plain Text')}">${sf('text.alignleft', 12.5)}</button>
              <button type="button" class="sm-btn-24 ${ocrMode === 'markdown' ? 'is-active' : ''}" data-proto-set="splitOCRMode:markdown" title="Markdown">${sf('doc.richtext', 12.5)}</button>
              <button type="button" class="sm-btn-24 ${ocrMode === 'code' ? 'is-active' : ''}" data-proto-set="splitOCRMode:code" title="${t('代码视图', 'Code')}">${sf('chevron.left.forwardslash.chevron.right', 12.5)}</button>
              <span class="sm-vdiv"></span>
              <span class="sm-btn-24">${sf('text.line.first.and.arrowtriangle.forward', 12.5)}</span>
              <span class="sm-btn-24">${sf('wand.and.rays', 12.5)}</span>
              <span class="sm-btn-24">${sf('textformat.size', 12.5)}</span>
              <span class="sm-btn-24">${sf('speaker.wave.2', 12.5)}</span>
              <button type="button" class="sm-btn-24 ${protoState.splitShowFind ? 'is-active' : ''}" data-proto-toggle="splitShowFind" title="${t('查找', 'Find')}">${sf('doc.text.magnifyingglass', 12.5)}</button>
              <span class="sm-vdiv"></span>
              <button type="button" class="sm-btn-24 ${protoState.splitShowImg ? 'is-active' : ''}" data-proto-toggle="splitShowImg" title="${t('原图对照', 'Original Image')}">${sf('photo', 12.5)}</button>
              <span class="sm-btn-24">${sf('viewfinder', 12.5)}</span>
              <span class="sm-vdiv"></span>
              <span class="sm-btn-24">${sf('magnifyingglass', 12.5)}</span>
              <span class="sm-btn-24">${customIcon('copy_squares', 14)}</span>
              <span class="sm-btn-24">${sf('character.book.closed', 12.5)}</span>
              <span class="sm-btn-24">${sf('bubble.left.and.text.bubble.right', 12.5)}</span>
              <span class="sm-btn-24">${sf('square.and.arrow.down', 12.5)}</span>
              <span class="sm-btn-24">${sf('clipboard', 12.5)}</span>
              <div style="flex:1;"></div>
              <span style="width:28px;height:26px;border-radius:7.5px;background:var(--sm-accent);color:var(--sm-accent-fg);display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;">${sf('sparkles', 12.5)}</span>
            </div>

            ${protoState.splitShowFind ? `
              <div class="sm-card" style="padding:6px 10px;border-radius:9px;display:flex;align-items:center;gap:8px;">
                ${sf('magnifyingglass', 11.5)} <span style="flex:1;font-size:12px;">generationID</span>
                <span class="tabular" style="font-family:var(--font-mono);font-size:11px;color:var(--sm-text2);">1 / 3</span>
                <span style="width:20px;height:20px;display:inline-flex;align-items:center;justify-content:center;">${sf('chevron.up', 11)}</span>
                <span style="width:20px;height:20px;display:inline-flex;align-items:center;justify-content:center;">${sf('chevron.down', 11)}</span>
              </div>` : ''}

            ${protoState.splitShowImg ? `
              <div class="sm-card-10" style="padding:9px;display:flex;flex-direction:column;gap:6px;">
                <div style="display:flex;align-items:center;justify-content:space-between;font-size:11px;font-weight:500;color:var(--sm-text2);">
                  <span class="tabular" style="display:inline-flex;align-items:center;gap:5px;">${sf('photo', 11.5)} ${t('原始截图对照（1479 × 692 px）', 'Original Capture (1479 × 692 px)')}</span>
                  <span style="display:inline-flex;gap:4px;">${sf('arrow.up.left.and.arrow.down.right', 10.5)} ${sf('chevron.up', 10.5)}</span>
                </div>
                <div style="height:126px;border-radius:7px;background:linear-gradient(135deg,#0f172a 0%,#1e293b 60%,#132238 100%);border:1px solid var(--sm-border-subtle);position:relative;padding:12px 14px;display:flex;flex-direction:column;justify-content:center;gap:4px;font-family:var(--font-mono);font-size:10.5px;color:#cbd5e1;overflow:hidden;">
                  <div><span style="color:#f87171;">error</span>: Actor-isolated property referenced from sendable closure</div>
                  <div style="color:#94a3b8;">  --> Sources/AIEngine/AgentLoop.swift:142:18</div>
                  <div style="color:#7dd3fc;">  let token = streamStore.register(generation: turnGen)</div>
                  <span style="position:absolute;right:8px;bottom:8px;padding:3px 8px;border-radius:999px;background:color-mix(in srgb,var(--sm-accent) 92%,transparent);color:var(--sm-accent-fg);font-family:var(--font-ui);font-size:10.2px;font-weight:600;display:inline-flex;align-items:center;gap:4px;">${sf('plus.magnifyingglass', 9.5)} ${t('原图编辑 / 放大', 'Edit / Zoom')}</span>
                </div>
              </div>` : ''}

            <div class="sm-read-sheet" style="flex:1;display:flex;flex-direction:column;justify-content:space-between;overflow:hidden;">
              <div class="sm-scroll" style="flex:1;">${ocrBody}</div>
              <div class="tabular" style="height:24px;padding:0 11px;border-top:1px solid var(--sm-border-subtle);background:var(--sm-read-footer-bg);display:flex;align-items:center;justify-content:space-between;font-family:var(--font-mono);font-size:10.5px;color:var(--sm-read-text2);">
                <span>Vision · 431ms &nbsp;·&nbsp; ${t('英 / 中', 'EN / ZH')} &nbsp;·&nbsp; 381 ${t('字符', 'chars')} · 9 ${t('行', 'lines')}</span>
                <span style="width:20px;height:20px;display:inline-flex;align-items:center;justify-content:center;">${sf('arrow.uturn.backward', 11)}</span>
              </div>
            </div>
          </div>
          <div class="sm-split-divider"></div>
          <div style="flex:1;min-width:0;display:flex;flex-direction:column;">${rightPane}</div>
        </div>
      </div>`;

    return wrapScale(1080, 668, html);
  }

  /* ========================================================================
     MODULE 04: ACTIVE WINDOW FLOATING AI CARD (440px)
     ======================================================================== */
  function renderActiveAIProto() {
    const site = getSiteState();
    const isChat = protoState.activeAIMode === 'chat';
    const h = isChat ? 464 : 362;
    const html = `
      <div class="sm-win" style="width:440px;height:${h}px;display:flex;flex-direction:column;text-align:left;">
        <div class="sm-titlebar sm-titlebar-40">
          <div style="display:flex;align-items:center;gap:8px;min-width:0;">
            <div class="sm-traffic"><span class="sm-tl sm-tl-r"></span><span class="sm-tl sm-tl-y"></span><span class="sm-tl sm-tl-g"></span></div>
            <div style="width:16px;height:16px;border-radius:4px;overflow:hidden;flex-shrink:0;">${renderAppIconSVG(site.theme, site.logo, 16, false)}</div>
            <span style="color:var(--sm-accent-ink);display:inline-flex;">${sf('macwindow', 11.5)}</span>
            <strong style="font-size:12.5px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">VS Code — ScreenMind</strong>
          </div>
          <span style="display:inline-flex;align-items:center;gap:3px;padding:4px 8px;border-radius:6.5px;background:var(--sm-control);border:1px solid var(--sm-border-card);font-size:11.2px;font-weight:500;color:var(--sm-text);white-space:nowrap;">
            ${t('展开至双栏问答', 'Split View')} ${sf('arrow.up.right', 9.5)}
          </span>
        </div>

        <div style="padding:9px 12px;border-bottom:1px solid var(--sm-border-subtle);background:var(--sm-pane-bg);display:flex;flex-direction:column;gap:8px;">
          <div style="display:flex;align-items:center;gap:10px;">
            <div style="width:78px;height:48px;border-radius:6px;background:linear-gradient(135deg,#0f172a,#1e293b);border:1px solid var(--sm-border-card);display:flex;align-items:center;justify-content:center;font-family:var(--font-mono);font-size:9px;color:#93c5fd;flex-shrink:0;">3024×1788</div>
            <div style="min-width:0;">
              <div class="tabular" style="font-size:11.2px;font-weight:500;">${t('已静默捕获当前活动窗口（3024 × 1788 px）', 'Silently captured active window (3024 × 1788 px)')}</div>
              <div class="tabular" style="font-size:10.5px;color:var(--sm-text2);margin-top:2px;">${t('离线 OCR 已同步提取 1858 字符辅助理解', 'Offline OCR extracted 1858 chars for context')}</div>
            </div>
          </div>
          <div style="display:flex;gap:6px;overflow:hidden;">
            <span style="display:inline-flex;align-items:center;gap:4px;padding:5px 8px;border-radius:7px;background:var(--sm-card);border:1px solid var(--sm-border-card);font-size:11px;font-weight:500;white-space:nowrap;">${sf('list.bullet.rectangle', 10.5)} ${t('总结要点', 'Summarize')}</span>
            <span style="display:inline-flex;align-items:center;gap:4px;padding:5px 8px;border-radius:7px;background:var(--sm-card);border:1px solid var(--sm-border-card);font-size:11px;font-weight:500;white-space:nowrap;">${sf('chevron.left.forwardslash.chevron.right', 10.5)} ${t('解释代码', 'Explain')}</span>
            <span style="display:inline-flex;align-items:center;gap:4px;padding:5px 8px;border-radius:7px;background:var(--sm-card);border:1px solid var(--sm-border-card);font-size:11px;font-weight:500;white-space:nowrap;">${sf('stethoscope', 10.5)} ${t('诊断报错', 'Diagnose')}</span>
            <span style="display:inline-flex;align-items:center;gap:4px;padding:5px 8px;border-radius:7px;background:var(--sm-card);border:1px solid var(--sm-border-card);font-size:11px;font-weight:500;white-space:nowrap;">${sf('tablecells', 10.5)} ${t('提取表格', 'Table')}</span>
          </div>
        </div>

        ${isChat ? `
          <div class="sm-scroll" style="flex:1;padding:12px;display:flex;flex-direction:column;gap:9px;">
            <div style="align-self:flex-end;max-width:84%;padding:7px 10px;border-radius:9px;background:var(--sm-bubble-user);color:var(--sm-bubble-user-text);border:1px solid var(--sm-bubble-user-border);font-size:12.4px;">${t('解释这个并发警告的根因，并给出一行最小改动方案', 'Explain this concurrency warning and give a minimal 1-line fix')}</div>
            <div style="padding:9px 10px;border-radius:9px;background:var(--sm-bubble-ai);color:var(--sm-read-text);border:1px solid var(--sm-read-border);font-size:12.4px;line-height:1.52;">
              ${t('在 Swift 6 严格并发模式下，该回调跨 Actor 捕获了非 Sendable 的窗口控制器引用。将回调签名标记为 @MainActor，或改传不可变快照结构即可零警告通过。', 'Under Swift 6 strict concurrency, this closure captures a non-Sendable window controller across actors. Annotate the closure @MainActor or pass an immutable snapshot struct.')}
            </div>
          </div>` : `
          <div style="flex:1;padding:28px 14px 12px;font-size:12.2px;line-height:1.6;color:var(--sm-text2);">
            ${t('点击上方快捷指令，或在下方直接提问关于「VS Code — ScreenMind」的任何问题；随时可一键无损展开至双栏深聊。', 'Pick a quick prompt above or ask anything about “VS Code — ScreenMind” below; expand losslessly to Split View anytime.')}
          </div>`}

        <div style="border-top:1px solid var(--sm-border-subtle);background:var(--sm-titlebar-bg);display:flex;flex-direction:column;gap:5px;">
          <div style="font-size:12.4px;color:var(--sm-text3);min-height:24px;padding:7px 10px 0;">${t('针对当前窗口提问…（↵ 发送，⇧↵ 换行）', 'Ask about this window… (↵ send, ⇧↵ newline)')}</div>
          <div style="display:flex;justify-content:flex-end;gap:6px;padding:0 10px 8px;">
            <span class="sm-btn-26" style="opacity:${isChat ? '1' : '0.36'};">${customIcon('copy_squares', 14)}</span>
            <span class="sm-btn-26">${sf('mic', 13)}</span>
            <span class="sm-btn-26" style="background:var(--sm-accent);color:var(--sm-accent-fg);">${sf('arrow.up', 12.2)}</span>
          </div>
        </div>
      </div>`;

    return wrapScale(440, h, html);
  }

  /* ========================================================================
     MODULE 05: SUPER CLIPBOARD (480px <-> 960px)
     ======================================================================== */
  function renderClipboardProto() {
    const site = getSiteState();
    const isSplit = protoState.clipMode === 'split';
    const tab = protoState.clipDetailTab;
    const isMulti = protoState.clipMulti;
    const isRecent = protoState.clipSort === 'recent';

    const filterBtn = (sym, active) => `
      <span style="width:28px;height:24px;border-radius:6.5px;display:inline-flex;align-items:center;justify-content:center;background:${active ? 'var(--sm-accent)' : 'var(--sm-card)'};color:${active ? 'var(--sm-accent-fg)' : 'var(--sm-text)'};border:${active ? '0' : '1px solid var(--sm-border-card)'};flex-shrink:0;">${sf(sym, 12)}</span>`;

    const detailPane = isSplit ? `
      <div style="flex:1;min-width:0;display:flex;flex-direction:column;background:var(--sm-pane-bg);border-left:1px solid var(--sm-border-subtle);">
        <div style="height:40px;padding:0 12px;background:var(--sm-titlebar-bg);border-bottom:1px solid var(--sm-border-subtle);display:flex;align-items:center;justify-content:space-between;gap:8px;">
          <div style="display:flex;align-items:center;gap:8px;">
            <span style="width:18px;height:18px;border-radius:4px;overflow:hidden;">${renderAppIconSVG(site.theme, site.logo, 18, false)}</span>
            <strong style="font-size:12.2px;font-weight:600;">ScreenMind</strong>
            <span style="padding:2px 6px;border-radius:999px;background:var(--sm-control);color:var(--sm-text2);font-size:10.2px;font-weight:500;">${t('图片', 'Image')}</span>
          </div>
          <div style="display:flex;align-items:center;gap:8px;">
            <div style="display:inline-flex;gap:2px;padding:2px;border-radius:7.5px;background:var(--sm-control);">
              <button type="button" style="height:22px;padding:0 8px;border-radius:5.5px;font-size:10.8px;font-weight:${tab === 'image' ? '600' : '500'};background:${tab === 'image' ? 'var(--sm-control-active)' : 'transparent'};color:${tab === 'image' ? 'var(--sm-text)' : 'var(--sm-text2)'};" data-proto-set="clipDetailTab:image">${t('原图', 'Image')}</button>
              <button type="button" style="height:22px;padding:0 8px;border-radius:5.5px;font-size:10.8px;font-weight:${tab === 'ocr' ? '600' : '500'};background:${tab === 'ocr' ? 'var(--sm-control-active)' : 'transparent'};color:${tab === 'ocr' ? 'var(--sm-text)' : 'var(--sm-text2)'};" data-proto-set="clipDetailTab:ocr">${t('图内 OCR 文字', 'Image OCR')}</button>
            </div>
            <span class="sm-btn-24">${sf('square.and.arrow.down', 11.8)}</span>
            <span class="sm-btn-24">${sf('pin', 11.8)}</span>
            <span class="sm-btn-24" style="color:var(--sm-danger);">${sf('trash', 11.8)}</span>
          </div>
        </div>
        <div style="flex:1;padding:12px;display:flex;flex-direction:column;gap:10px;min-height:0;">
          ${tab === 'image' ? `
            <div class="sm-read-sheet" style="flex:1;display:flex;flex-direction:column;overflow:hidden;">
              <div style="flex:1;background:linear-gradient(135deg,#0f172a,#1e293b 55%,#172554);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;position:relative;color:#e2e8f0;">
                <span style="font-family:var(--font-mono);font-size:12px;color:#7dd3fc;font-weight:600;">OAuth 2.1 PKCE · 127.0.0.1 Callback</span>
                <span style="font-family:var(--font-mono);font-size:10.5px;color:#94a3b8;">PNG · 1440 × 820 px · Background OCR Indexed</span>
                <span style="position:absolute;right:10px;bottom:10px;display:inline-flex;align-items:center;gap:4px;padding:4px 8px;border-radius:999px;background:color-mix(in srgb,var(--sm-accent) 92%,transparent);color:var(--sm-accent-fg);font-size:10.5px;font-weight:600;">${sf('plus.magnifyingglass', 10)} ${t('点击放大编辑', 'Zoom & Edit')}</span>
              </div>
              <div class="sm-hdiv"></div>
              <div style="padding:8px 12px;background:var(--sm-read-footer-bg);display:flex;align-items:center;justify-content:space-between;font-size:11.2px;">
                <span style="display:inline-flex;align-items:center;gap:6px;color:var(--sm-read-text2);"><span style="color:var(--sm-read-accent);display:inline-flex;">${sf('text.viewfinder', 11.5)}</span> OAuth 2.1 PKCE callback listener…</span>
                <button type="button" style="color:var(--sm-read-accent);font-size:10.8px;font-weight:600;" data-proto-set="clipDetailTab:ocr">${t('查看完整 OCR', 'Full OCR')}</button>
              </div>
            </div>` : `
            <div class="sm-read-sheet" style="flex:1;display:flex;flex-direction:column;overflow:hidden;">
              <div style="flex:1;padding:14px;font-size:12.6px;line-height:1.6;">
                <div style="font-weight:600;margin-bottom:5px;">OAuth 2.1 PKCE Callback Listener</div>
                <div style="color:var(--sm-read-text2);">127.0.0.1:&lt;port&gt;/callback · S256 challenge · Keychain / Credential Vault silent store</div>
              </div>
              <div class="sm-hdiv"></div>
              <div style="padding:7px 12px;background:var(--sm-read-footer-bg);display:flex;justify-content:space-between;align-items:center;font-size:11px;color:var(--sm-read-text2);">
                <span>${t('后台离线 OCR 识别结果 · 支持直接搜索命中', 'Background Offline OCR · Full-Text Searchable')}</span>
                <span style="height:24px;padding:0 9px;border-radius:6px;background:var(--sm-control);border:1px solid var(--sm-read-border-subtle);color:var(--sm-read-text);font-size:11px;font-weight:500;display:inline-flex;align-items:center;gap:5px;">${customIcon('copy_squares', 12)} ${t('复制 OCR 全文', 'Copy OCR')}</span>
              </div>
            </div>`}
          <div class="sm-card-10" style="padding:0;overflow:hidden;display:flex;flex-direction:column;font-size:11.2px;">
            <div style="height:28px;padding:0 12px;display:flex;justify-content:space-between;align-items:center;">
              <span style="color:var(--sm-text2);">${t('来源应用', 'Source App')}</span>
              <span style="display:inline-flex;align-items:center;gap:5px;">
                <span style="width:14px;height:14px;border-radius:3px;overflow:hidden;display:inline-flex;">${renderAppIconSVG(site.theme, site.logo, 14, false)}</span>
                <span style="font-weight:500;">ScreenMind</span>
                <span class="tabular" style="font-family:var(--font-mono);font-size:10.8px;color:var(--sm-text2);">· PNG 1440×820</span>
              </span>
            </div>
            <div class="sm-hdiv"></div>
            <div style="height:28px;padding:0 12px;display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text2);">${t('首次复制', 'First Copied')}</span><span class="tabular" style="font-family:var(--font-mono);">2026-12-27 14:20</span></div>
            <div class="sm-hdiv"></div>
            <div style="height:28px;padding:0 12px;display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text2);">${t('复制次数', 'Copy Count')}</span><span class="tabular" style="font-family:var(--font-mono);font-weight:600;color:var(--sm-accent-ink);">${t('3 次', '3x')}</span></div>
          </div>
        </div>
        <div style="height:42px;padding:0 12px;background:var(--sm-titlebar-bg);border-top:1px solid var(--sm-border-subtle);display:flex;align-items:center;justify-content:space-between;gap:6px;">
          <div style="display:flex;gap:6px;">
            <span style="height:26px;padding:0 8px;border-radius:6.5px;background:var(--sm-control);border:1px solid var(--sm-border-card);font-size:11px;font-weight:500;display:inline-flex;align-items:center;gap:4px;">${sf('pin', 10.5)} ${t('贴图', 'Pin')}</span>
            <span style="height:26px;padding:0 8px;border-radius:6.5px;background:var(--sm-control);border:1px solid var(--sm-border-card);font-size:11px;font-weight:500;display:inline-flex;align-items:center;gap:4px;">${sf('character.book.closed', 10.5)} ${t('OCR / 翻译', 'OCR')}</span>
            <span style="height:26px;padding:0 8px;border-radius:6.5px;background:var(--sm-control);border:1px solid var(--sm-border-card);font-size:11px;font-weight:500;display:inline-flex;align-items:center;gap:4px;">${sf('sparkles', 10.5)} ${isMulti ? t('送入 AI (2)', 'Ask AI (2)') : t('送入 AI', 'Ask AI')}</span>
          </div>
          <span class="sm-primary-btn" style="height:26px;padding:0 11px;font-size:11.5px;">${sf('return', 10.5)} ${t('直接粘贴', 'Paste')}</span>
        </div>
      </div>` : '';

    const clipW = isSplit ? 960 : 480;
    const html = `
      <div class="sm-win" style="width:${clipW}px;height:560px;display:flex;flex-direction:column;text-align:left;">
        <div class="sm-titlebar sm-titlebar-40" style="padding:0 10px 0 12px;">
          <div style="display:flex;align-items:center;gap:8px;">
            <div class="sm-traffic"><span class="sm-tl sm-tl-r"></span><span class="sm-tl sm-tl-y"></span><span class="sm-tl sm-tl-g"></span></div>
            <div style="width:18px;height:18px;border-radius:4.5px;overflow:hidden;">${renderAppIconSVG(site.theme, site.logo, 18, false)}</div>
            <strong style="font-size:13.2px;font-weight:600;">${t('超级剪贴板', 'Super Clipboard')}</strong>
            <span style="display:inline-flex;align-items:center;gap:4px;padding:3px 7px;border-radius:999px;background:color-mix(in srgb,var(--sm-success) 16%,transparent);color:var(--sm-success);font-size:10.5px;font-weight:500;">
              <span style="width:6px;height:6px;border-radius:50%;background:var(--sm-success);"></span>
              ${t('隐私保护', 'Privacy Guard')}
            </span>
          </div>
          <div style="display:flex;align-items:center;gap:5px;">
            <button type="button" class="sm-btn-26 ${isSplit ? 'is-soft-active' : ''}" data-proto-set="clipMode:${isSplit ? 'compact' : 'split'}" title="${t('切换单栏/双栏', 'Toggle Split')}">${sf('sidebar.right', 13)}</button>
            <span class="sm-vdiv"></span>
            <span class="sm-btn-26">${sf('gearshape', 12.6)}</span>
            <span class="sm-btn-26">${sf('pin', 12.2)}</span>
          </div>
        </div>
        <div style="display:flex;flex:1;min-height:0;">
          <div style="width:${isSplit ? '480px' : '100%'};display:flex;flex-direction:column;background:var(--sm-pane-bg);">
            <div style="padding:10px 12px;display:flex;flex-direction:column;gap:8px;border-bottom:1px solid var(--sm-border-subtle);">
              <div style="height:32px;padding:0 10px;border-radius:8.5px;background:var(--sm-control);border:1px solid var(--sm-border-card);display:flex;align-items:center;gap:7px;color:var(--sm-text3);font-size:12.4px;">
                ${sf('magnifyingglass', 12)} <span>${t('搜索剪贴板历史或图内 OCR 文字…', 'Search clipboard history or image OCR…')}</span>
              </div>
              <div style="display:flex;align-items:center;gap:4px;">
                ${filterBtn('tray.full', true)}
                ${filterBtn('photo', false)}
                ${filterBtn('doc.plaintext', false)}
                ${filterBtn('chevron.left.forwardslash.chevron.right', false)}
                ${filterBtn('pin', false)}
                <span class="sm-vdiv" style="margin:0 2px;"></span>
                <button type="button" data-proto-set="clipSort:${isRecent ? 'added' : 'recent'}" style="height:24px;padding:0 7px;border-radius:6.5px;background:${isRecent ? 'var(--sm-accent-soft)' : 'var(--sm-card)'};border:1px solid ${isRecent ? 'color-mix(in srgb,var(--sm-accent) 45%,transparent)' : 'var(--sm-border-card)'};display:inline-flex;align-items:center;gap:4px;font-size:11px;color:${isRecent ? 'var(--sm-accent-ink)' : 'var(--sm-text)'};white-space:nowrap;">
                  ${sf(isRecent ? 'clock.arrow.circlepath' : 'clock', 11)} ${isRecent ? t('最近使用', 'Recent') : t('加入时间', 'Added')}
                </button>
                <div style="flex:1;"></div>
                <button type="button" data-proto-toggle="clipMulti" style="height:25px;padding:0 7.5px;border-radius:7px;background:${isMulti ? 'var(--sm-accent)' : 'var(--sm-card)'};border:${isMulti ? '0' : '0.9px solid var(--sm-border-strong)'};color:${isMulti ? 'var(--sm-accent-fg)' : 'var(--sm-text)'};font-size:11px;font-weight:${isMulti ? '600' : '500'};display:inline-flex;align-items:center;gap:4px;white-space:nowrap;">${sf(isMulti ? 'checkmark.square.fill' : 'checkmark.square', 11)} ${isMulti ? t('已选 (2)', 'Selected (2)') : t('多选', 'Select')}</button>
              </div>
            </div>
            <div class="sm-scroll" style="flex:1;padding:8px 10px;display:flex;flex-direction:column;gap:5px;">
              <div style="padding:7px 9px;border-radius:9px;background:var(--sm-accent-soft);border:1.2px solid color-mix(in srgb,var(--sm-accent) 60%,transparent);display:flex;align-items:center;gap:8px;">
                ${isMulti ? `<span style="color:var(--sm-accent-ink);display:inline-flex;">${sf('checkmark.square.fill', 12.5)}</span>` : ''}
                <span style="width:20px;height:20px;border-radius:4.5px;overflow:hidden;flex-shrink:0;">${renderAppIconSVG(site.theme, site.logo, 20, false)}</span>
                <div style="width:44px;height:28px;border-radius:5px;background:linear-gradient(135deg,#0f172a,#1e3a5f);border:0.7px solid var(--sm-border-card);display:flex;align-items:center;justify-content:center;font-family:var(--font-mono);font-size:8.5px;color:#7dd3fc;flex-shrink:0;">PNG</div>
                <div style="flex:1;min-width:0;">
                  <div style="display:flex;align-items:center;gap:5px;">
                    <span style="font-size:12.2px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">OAuth 2.1 PKCE callback flow…</span>
                    <span style="padding:1.5px 5px;border-radius:999px;background:var(--sm-accent);color:var(--sm-accent-fg);font-size:9.2px;font-weight:600;flex-shrink:0;">${t('OCR 命中', 'OCR Match')}</span>
                  </div>
                  <div style="font-size:10.2px;color:var(--sm-text2);margin-top:2px;display:flex;align-items:center;gap:5px;">
                    <span>ScreenMind</span><span class="tabular" style="font-family:var(--font-mono);">· PNG 1440×820</span><span>· ${t('刚刚', 'Now')}</span><span class="tabular" style="font-family:var(--font-mono);font-weight:600;color:var(--sm-accent-ink);">×3</span>
                  </div>
                </div>
                <span class="tabular" style="padding:2px 5px;border-radius:4.5px;background:var(--sm-control);font-family:var(--font-mono);font-size:10px;color:var(--sm-text2);">⌥1</span>
              </div>
              <div style="padding:7px 9px;border-radius:9px;background:var(--sm-card);border:0.85px solid var(--sm-border-subtle);display:flex;align-items:center;gap:8px;">
                ${isMulti ? `<span style="color:var(--sm-accent-ink);display:inline-flex;">${sf('checkmark.square.fill', 12.5)}</span>` : ''}
                <span style="width:20px;height:20px;border-radius:4.5px;background:var(--sm-control);display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;">${sf('chevron.left.forwardslash.chevron.right', 11)}</span>
                <div style="flex:1;min-width:0;">
                  <div style="font-family:var(--font-mono);font-size:11.6px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">swift build -c release &amp;&amp; ./scripts/run.sh</div>
                  <div style="font-size:10.2px;color:var(--sm-text2);margin-top:2px;display:flex;align-items:center;gap:5px;"><span>Terminal</span><span>·</span><span style="font-family:var(--font-mono);">42 ${t('字符', 'chars')}</span><span>· ${t('5 分钟前', '5m ago')}</span></div>
                </div>
                <span style="padding:2px 6px;border-radius:999px;background:color-mix(in srgb,var(--sm-success) 14%,transparent);color:var(--sm-success);font-size:10px;font-weight:600;display:inline-flex;align-items:center;gap:3px;flex-shrink:0;">${sf('checkmark', 9)} ${t('已粘贴', 'Pasted')}</span>
                <span class="tabular" style="padding:2px 5px;border-radius:4.5px;background:var(--sm-control);font-family:var(--font-mono);font-size:10px;color:var(--sm-text2);">⌥2</span>
              </div>
              <div style="padding:7px 9px;border-radius:9px;background:var(--sm-card);border:0.85px solid var(--sm-border-subtle);display:flex;align-items:center;gap:8px;">
                ${isMulti ? `<span style="color:var(--sm-text2);display:inline-flex;">${sf('square', 12.5)}</span>` : ''}
                <span style="width:20px;height:20px;border-radius:4.5px;background:var(--sm-control);display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;">${sf('doc.plaintext', 11)}</span>
                <div style="flex:1;min-width:0;">
                  <div style="font-size:12.2px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">${t('发布检查清单：双端单测全绿 + 隐私合规零泄露', 'Release Checklist: macOS & Win11 Tests + Zero Leaks')}</div>
                  <div style="font-size:10.2px;color:var(--sm-text2);margin-top:2px;display:flex;align-items:center;gap:5px;"><span>Notes</span><span>·</span><span style="font-family:var(--font-mono);">28 ${t('字符', 'chars')}</span><span>· ${t('12 分钟前', '12m ago')}</span></div>
                </div>
                <span style="width:20px;height:20px;display:inline-flex;align-items:center;justify-content:center;color:var(--sm-accent-ink);">${sf('pin.fill', 10.5)}</span>
                <span class="tabular" style="padding:2px 5px;border-radius:4.5px;background:var(--sm-control);font-family:var(--font-mono);font-size:10px;color:var(--sm-text2);">⌥3</span>
              </div>
              <div style="padding:7px 9px;border-radius:9px;background:var(--sm-card);border:0.85px solid var(--sm-border-subtle);display:flex;align-items:center;gap:8px;">
                ${isMulti ? `<span style="color:var(--sm-text2);display:inline-flex;">${sf('square', 12.5)}</span>` : ''}
                <span style="width:20px;height:20px;border-radius:4.5px;background:var(--sm-control);display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;">${sf('globe', 11)}</span>
                <div style="flex:1;min-width:0;">
                  <div style="font-family:var(--font-mono);font-size:11.6px;font-weight:500;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;">https://github.com/obolicaca/ScreenMind</div>
                  <div style="font-size:10.2px;color:var(--sm-text2);margin-top:2px;display:flex;align-items:center;gap:5px;"><span>Browser</span><span>·</span><span style="font-family:var(--font-mono);">URL</span><span>· ${t('18 分钟前', '18m ago')}</span></div>
                </div>
                <span class="tabular" style="padding:2px 5px;border-radius:4.5px;background:var(--sm-control);font-family:var(--font-mono);font-size:10px;color:var(--sm-text2);">⌥4</span>
              </div>
            </div>
            <div style="height:36px;padding:0 12px;background:var(--sm-titlebar-bg);border-top:1px solid var(--sm-border-subtle);display:flex;align-items:center;justify-content:space-between;">
              <span class="tabular" style="font-family:var(--font-mono);font-size:10.8px;color:var(--sm-text2);">${isMulti ? t('已勾选 2 / 250 条', '2 / 250 selected') : t('共 250 条 · SQLite FTS5', '250 items · SQLite FTS5')}</span>
              ${isMulti
                ? `<span class="sm-primary-btn" style="height:24px;padding:0 10px;border-radius:6.5px;font-size:11px;">${sf('sparkles', 10.5)} ${t('多选送入 AI (2)', 'Ask AI (2)')}</span>`
                : `<span style="font-size:10.5px;color:var(--sm-text2);">${t('单击直贴不抢焦点 · ⌘I 展开/收起', 'Click to Paste · ⌘I Toggle')}</span>`}
            </div>
          </div>
          ${detailPane}
        </div>
      </div>`;

    return wrapScale(clipW, 560, html);
  }

  /* ========================================================================
     MODULE 06: CAPTURE SELECTION + 20-BTN MARKUP + LOUPE + DESKTOP PIN
     ======================================================================== */
  function renderCaptureProto() {
    const view = protoState.captureView;
    const tool = protoState.captureTool;

    if (view === 'pin') {
      const pinHtml = `
        <div style="width:880px;height:412px;border-radius:12px;background:radial-gradient(circle at 25% 20%,rgba(56,189,248,0.14),transparent 52%),linear-gradient(135deg,#111827 0%,#1f2937 52%,#0f172a 100%);padding:26px 32px;display:flex;align-items:center;justify-content:center;gap:28px;text-align:left;">
          <!-- Borderless Luminous Rim Pin + Exit Click-Through Pill -->
          <div style="display:flex;flex-direction:column;gap:8px;width:430px;">
            <div style="display:flex;justify-content:space-between;align-items:center;">
              <span style="font-size:11px;color:rgba(226,232,240,0.82);font-weight:500;">${t('6 主题微光无边框贴图 · 中心锁定 120Hz 滚轮缩放', '6-Theme Luminous Rim Pin · Fixed-Center Smooth Zoom')}</span>
              <span style="padding:4px 9px;border-radius:999px;background:color-mix(in srgb,var(--sm-accent) 94%,transparent);color:var(--sm-accent-fg);font-size:10.5px;font-weight:600;display:inline-flex;align-items:center;gap:4px;">${sf('cursorarrow.click', 10)} ${t('退出穿透', 'Exit Pass-Through')}</span>
            </div>
            <div style="width:430px;height:252px;border-radius:6px;overflow:hidden;border:1px solid var(--sm-pin-rim-border,rgba(56,189,248,0.58));box-shadow:var(--sm-pin-glow-shadow,0 0 9px rgba(56,189,248,0.32)),0 14px 36px rgba(0,0,0,0.45);position:relative;background:linear-gradient(135deg,#0f172a 0%,#172554 50%,#1e293b 100%);padding:18px;display:flex;flex-direction:column;justify-content:space-between;color:#f1f5f9;">
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <span style="font-family:var(--font-mono);font-size:11px;color:#7dd3fc;">API_SPEC_v2.png · 1440×820</span>
                <span style="padding:2px 7px;border-radius:999px;background:rgba(255,255,255,0.12);font-size:10px;">Space ${t('原地批注', 'Inline Edit')}</span>
              </div>
              <div style="padding:12px 14px;border-radius:8px;background:rgba(255,255,255,0.06);border:1px solid rgba(255,255,255,0.12);font-family:var(--font-mono);font-size:11.5px;line-height:1.58;">
                <div><span style="color:#c084fc;">POST</span> /v1/chat/completions</div>
                <div style="color:#94a3b8;">Authorization: Bearer ••••••••</div>
                <div style="color:#86efac;">stream: true · tools: ["web_search", "mcp"]</div>
              </div>
              <div style="display:flex;justify-content:space-between;align-items:center;font-size:10.5px;color:#94a3b8;">
                <span>${t('双击关闭 · ⌥/⇧+滚轮调透明', 'DblClick Close · Alt/Shift+Wheel Opacity')}</span>
                <span class="tabular" style="padding:3px 10px;border-radius:999px;background:rgba(24,24,27,0.92);border:0.8px solid rgba(255,255,255,0.16);color:#fff;font-family:var(--font-mono);font-weight:600;">115%</span>
              </div>
            </div>
            <!-- Compact Inline Edit Bar under Pin -->
            <div style="display:flex;justify-content:center;">
              <div class="sm-floating-bar" style="transform:scale(0.92);transform-origin:top center;">
                <span class="sm-tile-28 is-active">${sf('arrow.up.right', 13)}</span>
                <span class="sm-tile-28">${sf('square.on.circle', 13)}</span>
                <span class="sm-tile-28">${sf('highlighter', 13)}</span>
                <span class="sm-tile-28">${sf('aqi.medium', 13)}</span>
                <span class="sm-tile-28">${sf('1.circle', 13)}</span>
                <span class="sm-tile-28"><span style="font-family:Georgia,serif;font-size:15px;">T</span></span>
                <span class="sm-tile-28">${sf('eraser', 13)}</span>
                <span class="sm-vdiv-18"></span>
                <span class="sm-tile-28">${sf('text.viewfinder', 12.5)}</span>
                <span class="sm-tile-28">${sf('sparkles', 12.5)}</span>
                <span class="sm-tile-28">${customIcon('save_tray', 14)}</span>
                <span class="sm-tile-30-cta">${sf('checkmark', 12.5)}</span>
              </div>
            </div>
          </div>

          <!-- 5-Group Pin Right-Click Context Menu -->
          <div class="sm-menu" style="width:236px;flex-shrink:0;">
            <div class="sm-menu-item"><span>${t('复制', 'Copy')}</span><span class="sm-kbd">⌘C</span></div>
            <div class="sm-menu-item"><span>${t('保存 / 另存为…', 'Save / Save As…')}</span><span class="sm-kbd">⌘S</span></div>
            <div class="sm-menu-item"><span>${t('OCR / 问 AI', 'OCR / Ask AI')}</span><span class="sm-kbd">▸</span></div>
            <div class="sm-menu-sep"></div>
            <div class="sm-menu-item"><span>${t('标注工具条', 'Annotation Bar')}</span><span class="sm-kbd">Space</span></div>
            <div class="sm-menu-item"><span>${t('阴影与微光边框', 'Shadow & Glow')}</span><span class="sm-kbd">✓</span></div>
            <div class="sm-menu-item"><span>${t('始终置顶', 'Always on Top')}</span><span class="sm-kbd">✓</span></div>
            <div class="sm-menu-item"><span>${t('鼠标穿透', 'Click-Through')}</span><span class="sm-kbd">⌥⌘T</span></div>
            <div class="sm-menu-sep"></div>
            <div class="sm-menu-item"><span>${t('缩放 (115%)', 'Zoom (115%)')}</span><span class="sm-kbd">▸</span></div>
            <div class="sm-menu-item"><span>${t('不透明度 (100%)', 'Opacity (100%)')}</span><span class="sm-kbd">▸</span></div>
            <div class="sm-menu-item"><span>${t('旋转 / 翻转 / 灰度', 'Transform')}</span><span class="sm-kbd">▸</span></div>
            <div class="sm-menu-sep"></div>
            <div class="sm-menu-item"><span>${t('分组管理 (默认分组)', 'Groups (Default)')}</span><span class="sm-kbd">▸</span></div>
            <div class="sm-menu-item is-danger"><span>${t('销毁贴图', 'Destroy Pin')}</span><span class="sm-kbd">⇧⌘W</span></div>
          </div>
        </div>`;
      return wrapScale(880, 412, pinHtml);
    }

    const swatches = ['#E30000', '#EA580C', '#F59E0B', '#248A3D', '#1D1D1F'].map(
      (c, i) => `<span style="width:15px;height:15px;border-radius:50%;background:${c};border:${i === 0 ? '2px solid var(--sm-accent)' : '1px solid var(--sm-border-strong)'};display:inline-block;"></span>`
    ).join('') + '<span style="width:16px;height:16px;border-radius:50%;background:conic-gradient(red,yellow,lime,aqua,blue,magenta,red);display:inline-flex;align-items:center;justify-content:center;border:1px solid var(--sm-border-subtle);"><i style="width:6px;height:6px;border-radius:50%;background:#fff;display:block;"></i></span>';

    const dotIndicator = (dia) => `
      <span style="width:26px;height:26px;border-radius:6px;background:var(--sm-control);border:1px solid var(--sm-border-card);display:inline-flex;align-items:center;justify-content:center;flex-shrink:0;">
        <span style="width:${dia}px;height:${dia}px;border-radius:50%;background:${tool === 'gaussianBlur' || tool === 'eraser' ? 'var(--sm-text)' : '#E30000'};"></span>
      </span>`;

    const opacitySlider = (pct) => {
      const tx = +(Math.min(1, Math.max(0, (pct / 100 - 0.2) / 0.8)) * 48).toFixed(1);
      return `<span style="display:inline-flex;align-items:center;gap:5px;">
        <span style="color:var(--sm-text2);display:inline-flex;">${sf('circle.lefthalf.filled', 10.5)}</span>
        <span style="width:58px;height:22px;display:inline-flex;align-items:center;position:relative;">
          <span style="width:100%;height:3px;border-radius:99px;background:var(--sm-scrubber-track);overflow:hidden;display:block;"><i style="display:block;width:${(tx + 5).toFixed(1)}px;height:100%;background:var(--sm-accent);"></i></span>
          <i style="position:absolute;left:${tx}px;width:10px;height:10px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-accent);box-shadow:0 1px 2px rgba(0,0,0,0.28);"></i>
        </span>
      </span>`;
    };

    let propHTML = '';
    if (tool === 'shape') {
      propHTML = `${dotIndicator(7)}<span class="sm-vdiv-16"></span><div style="display:inline-flex;gap:3px;"><span class="sm-prop-choice is-active">${sf('square', 11.5)}</span><span class="sm-prop-choice">${sf('circle', 11.5)}</span></div><span class="sm-vdiv-16"></span><div style="display:inline-flex;gap:3px;"><span class="sm-prop-choice is-active">${sf('square', 11.5)}</span><span class="sm-prop-choice">${sf('square.dashed', 11.5)}</span><span class="sm-prop-choice">${sf('square.fill', 11.5)}</span></div><span class="sm-vdiv-16"></span>${opacitySlider(100)}<span class="sm-vdiv-16"></span><div style="display:flex;gap:5px;align-items:center;">${swatches}</div>`;
    } else if (tool === 'lineArrow') {
      propHTML = `${dotIndicator(6)}<span class="sm-vdiv-16"></span><div style="display:inline-flex;gap:3px;"><span class="sm-prop-choice is-active">${sf('arrow.up.right', 11.5)}</span><span class="sm-prop-choice">${customIcon('dashed_arrow', 12)}</span><span class="sm-prop-choice">${sf('line.diagonal', 11.5)}</span><span class="sm-prop-choice">${customIcon('dashed_line', 12)}</span><span class="sm-prop-choice">${sf('arrow.up.left.and.arrow.down.right', 11)}</span></div><span class="sm-vdiv-16"></span>${opacitySlider(100)}<span class="sm-vdiv-16"></span><div style="display:flex;gap:5px;align-items:center;">${swatches}</div>`;
    } else if (tool === 'gaussianBlur') {
      propHTML = `<div style="display:inline-flex;gap:3px;"><span class="sm-prop-choice is-active">${sf('square', 11.5)}</span><span class="sm-prop-choice">${sf('circle', 11.5)}</span></div><span class="sm-vdiv-16"></span><div style="display:inline-flex;gap:4px;"><span class="sm-prop-pill">${t('轻度', 'Light')}</span><span class="sm-prop-pill is-active">${t('标准', 'Standard')}</span><span class="sm-prop-pill">${t('强模糊', 'Strong')}</span></div><span class="sm-vdiv-16"></span>${dotIndicator(11)}`;
    } else if (tool === 'stepCounter') {
      propHTML = `<span style="font-size:11px;color:var(--sm-text2);">${t('下一序号', 'Next')}</span><span class="tabular" style="width:22px;height:22px;border-radius:50%;background:#E30000;color:#fff;font-size:11px;font-weight:700;display:inline-flex;align-items:center;justify-content:center;">2</span><span class="sm-vdiv-16"></span><div style="display:inline-flex;gap:3px;"><span class="sm-prop-pill" style="width:24px;padding:0;">${t('小', 'S')}</span><span class="sm-prop-pill is-active" style="width:24px;padding:0;">${t('中', 'M')}</span><span class="sm-prop-pill" style="width:24px;padding:0;">${t('大', 'L')}</span></div><span class="sm-vdiv-16"></span><div style="display:flex;gap:5px;align-items:center;">${swatches}</div>`;
    } else if (tool === 'text') {
      propHTML = `<span style="width:88px;height:24px;padding:0 7px;border-radius:6px;background:var(--sm-control);border:1px solid var(--sm-border-card);display:inline-flex;align-items:center;justify-content:space-between;font-size:11.2px;font-weight:500;"><span>${t('系统默认', 'System')}</span>${sf('chevron.down', 7.5)}</span><span class="sm-vdiv-16"></span><span style="display:inline-flex;align-items:center;height:24px;border-radius:6px;background:var(--sm-control);border:1px solid var(--sm-border-card);"><span style="width:20px;display:inline-flex;justify-content:center;">${sf('minus', 9.5)}</span><span class="tabular" style="width:36px;display:inline-flex;justify-content:center;font-family:var(--font-mono);font-size:11.2px;font-weight:600;">16</span><span style="width:20px;display:inline-flex;justify-content:center;">${sf('plus', 9.5)}</span></span><span class="sm-vdiv-16"></span><div style="display:inline-flex;gap:3px;font-family:Georgia,serif;font-size:12px;"><span class="sm-btn-24 is-active"><strong>B</strong></span><span class="sm-btn-24"><em>I</em></span><span class="sm-btn-24"><u>U</u></span></div><span class="sm-vdiv-16"></span>${opacitySlider(100)}<span class="sm-vdiv-16"></span><div style="display:flex;gap:5px;align-items:center;">${swatches}</div>`;
    } else if (tool === 'eraser') {
      propHTML = `<div style="display:inline-flex;gap:4px;"><span class="sm-prop-pill is-eraser-active" style="padding:0 8px;">${sf('circle', 10)} ${t('局部擦除', 'Partial')}</span><span class="sm-prop-pill" style="padding:0 8px;">${sf('circle.dashed', 10)} ${t('整条擦除', 'Whole')}</span></div><span class="sm-vdiv-16"></span>${dotIndicator(9)}`;
    } else {
      propHTML = `${dotIndicator(tool === 'highlighter' ? 12 : 6)}<span class="sm-vdiv-16"></span>${opacitySlider(tool === 'highlighter' ? 45 : 100)}<span class="sm-vdiv-16"></span><div style="display:flex;gap:5px;align-items:center;">${swatches}</div>`;
    }

    const isHex = protoState.loupeFmt !== 'rgb';
    const magPixels = Array.from({ length: 121 }, (_, idx) => {
      const r = Math.floor(idx / 11);
      const c = idx % 11;
      const isCenter = r === 5 && c === 5;
      const bg = isCenter ? '#0A84FF' : ((r + c) % 2 === 0 ? '#1e293b' : '#38bdf8');
      return `<span style="background:${bg};${isCenter ? 'box-shadow:inset 0 0 0 2.6px #fff, 0 0 0 1.5px #1C1C1F;z-index:2;position:relative;' : 'box-shadow:inset 0 0 0 0.5px rgba(0,0,0,0.08);'}"></span>`;
    }).join('');

    const html = `
      <div style="width:936px;height:392px;border-radius:12px;background:radial-gradient(circle at 18% 20%,rgba(56,189,248,0.12),transparent 48%),rgba(10,14,22,0.88);padding:38px 20px 18px;display:flex;justify-content:center;align-items:flex-start;gap:18px;text-align:left;">
        <div style="display:flex;flex-direction:column;align-items:flex-end;width:710px;">
          <div style="position:relative;width:100%;height:232px;background:rgba(255,255,255,0.06);border:1.8px solid var(--sm-selection);box-shadow:0 0 0 1.4px var(--sm-selection-halo);padding:18px;color:#fff;">
            <div class="tabular" style="position:absolute;top:-28px;left:0;height:22px;padding:0 8px;border-radius:6px;background:var(--sm-tooltip-bg);border:0.8px solid rgba(255,255,255,0.16);color:var(--sm-tooltip-fg);font-family:var(--font-mono);font-size:11px;font-weight:500;display:inline-flex;align-items:center;">923 × 369</div>
            <span style="position:absolute;top:-4px;left:-4px;width:7px;height:7px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-selection);"></span>
            <span style="position:absolute;top:-4px;left:50%;margin-left:-3.5px;width:7px;height:7px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-selection);"></span>
            <span style="position:absolute;top:-4px;right:-4px;width:7px;height:7px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-selection);"></span>
            <span style="position:absolute;top:50%;margin-top:-3.5px;left:-4px;width:7px;height:7px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-selection);"></span>
            <span style="position:absolute;top:50%;margin-top:-3.5px;right:-4px;width:7px;height:7px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-selection);"></span>
            <span style="position:absolute;bottom:-4px;left:-4px;width:7px;height:7px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-selection);"></span>
            <span style="position:absolute;bottom:-4px;left:50%;margin-left:-3.5px;width:7px;height:7px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-selection);"></span>
            <span style="position:absolute;bottom:-4px;right:-4px;width:7px;height:7px;border-radius:50%;background:#fff;border:1.5px solid var(--sm-selection);"></span>

            <div style="display:flex;align-items:center;gap:14px;flex-wrap:wrap;">
              <div style="padding:10px 14px;border:2px solid #E30000;border-radius:6px;font-size:12px;background:rgba(227,0,0,0.08);">
                <span style="display:inline-flex;width:18px;height:18px;border-radius:50%;background:#E30000;color:#fff;align-items:center;justify-content:center;font-size:10.5px;font-weight:700;margin-right:6px;">1</span>
                ${t('矢量框选 + 二次拖拽编辑', 'Vector Markup + Re-editable Handles')}
              </div>
              <div style="padding:8px 13px;border-radius:999px;backdrop-filter:blur(8px);background:rgba(255,255,255,0.20);font-size:11.5px;">${t('毛玻璃隐私打码', 'Frosted Blur Mask')}</div>
            </div>
            <div style="margin-top:22px;display:inline-flex;padding:5px 9px;background:rgba(255,255,255,0.14);border:1px solid var(--sm-accent);border-radius:4px;">
              <span style="color:#F59E0B;font-weight:700;font-size:15px;">${t('原地富文本批注 · 滚轮直调粗细 / 字号', 'Inline Rich Text · Scroll to Adjust Stroke & Font')}</span>
            </div>
          </div>

          <div style="margin-top:8px;display:flex;flex-direction:column;align-items:flex-end;gap:6px;">
            <div class="sm-floating-bar">
              <button type="button" class="sm-tile-28 ${tool === 'shape' ? 'is-active' : ''}" data-proto-set="captureTool:shape" title="${t('形状', 'Shape')}">${sf('square.on.circle', 13)}</button>
              <button type="button" class="sm-tile-28 ${tool === 'lineArrow' ? 'is-active' : ''}" data-proto-set="captureTool:lineArrow" title="${t('箭头', 'Arrow')}">${sf('arrow.up.right', 13)}</button>
              <button type="button" class="sm-tile-28 ${tool === 'pen' ? 'is-active' : ''}" data-proto-set="captureTool:pen" title="${t('画笔', 'Pen')}">${sf('highlighter', 13)}</button>
              <button type="button" class="sm-tile-28 ${tool === 'highlighter' ? 'is-active' : ''}" data-proto-set="captureTool:highlighter" title="${t('荧光笔', 'Marker')}">${sf('pencil.tip', 13)}</button>
              <button type="button" class="sm-tile-28 ${tool === 'gaussianBlur' ? 'is-active' : ''}" data-proto-set="captureTool:gaussianBlur" title="${t('打码', 'Blur')}">${sf('aqi.medium', 13)}</button>
              <button type="button" class="sm-tile-28 ${tool === 'stepCounter' ? 'is-active' : ''}" data-proto-set="captureTool:stepCounter" title="${t('序号', 'Step')}">${sf('1.circle', 13)}</button>
              <button type="button" class="sm-tile-28 ${tool === 'text' ? 'is-active' : ''}" data-proto-set="captureTool:text" title="${t('文字', 'Text')}"><span style="font-family:Georgia,serif;font-size:15.5px;font-weight:${tool === 'text' ? '600' : '400'};">T</span></button>
              <button type="button" class="sm-tile-28 ${tool === 'eraser' ? 'is-active' : ''}" data-proto-set="captureTool:eraser" title="${t('橡皮擦', 'Eraser')}">${sf('eraser', 13)}</button>
              <span class="sm-vdiv-18"></span>
              <span class="sm-tile-28 is-disabled">${sf('arrow.uturn.backward', 12.5)}</span>
              <span class="sm-tile-28 is-disabled">${sf('arrow.uturn.forward', 12.5)}</span>
              <span class="sm-tile-28 is-disabled">${sf('trash', 12.5)}</span>
              <span class="sm-vdiv-18"></span>
              <button type="button" class="sm-tile-28" data-proto-set="captureView:pin" title="${t('贴图', 'Pin')}">${sf('pin', 12.5)}</button>
              <span class="sm-tile-28">${sf('arrow.up.and.down.text.horizontal', 12.5)}</span>
              <span class="sm-tile-28">${sf('record.circle', 12.5)}</span>
              <span class="sm-tile-28">${sf('text.viewfinder', 12.5)}</span>
              <span class="sm-tile-28">${sf('sparkles', 12.5)}</span>
              <span class="sm-vdiv-18"></span>
              <span class="sm-tile-28">${sf('xmark', 12.5)}</span>
              <span class="sm-tile-28">${customIcon('save_tray', 14.5)}</span>
              <span class="sm-tile-28">${customIcon('copy_squares', 14.5)}</span>
              <span class="sm-tile-30-cta">${sf('checkmark', 12.5)}</span>
            </div>
            <div class="sm-prop-bar">${propHTML}</div>
          </div>
        </div>

        <div style="width:168px;height:170px;padding:4px;flex-shrink:0;">
          <button type="button" class="sm-loupe-panel" style="width:160px;height:162px;display:flex;flex-direction:column;padding:0;text-align:left;" data-proto-set="loupeFmt:${isHex ? 'rgb' : 'hex'}" title="${t('点击切换 HEX / RGB', 'Toggle HEX / RGB')}">
            <div style="height:92px;overflow:hidden;display:flex;align-items:center;border-bottom:1px solid var(--sm-border-subtle);width:100%;">
              <div style="width:160px;height:160px;flex-shrink:0;display:grid;grid-template-columns:repeat(11,1fr);grid-template-rows:repeat(11,1fr);">${magPixels}</div>
            </div>
            <div class="tabular" style="flex:1;width:100%;padding:6px 10px 4px;font-family:var(--font-mono);font-size:10.2px;display:flex;flex-direction:column;justify-content:center;gap:3px;">
              <div style="display:flex;justify-content:space-between;"><span style="color:var(--sm-text3);">POS</span><span style="font-weight:600;">912, 438</span></div>
              <div style="display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text3);">${isHex ? 'HEX' : 'RGB'}</span><span style="display:inline-flex;align-items:center;gap:5px;font-weight:600;"><span style="width:10px;height:10px;border-radius:2.8px;background:#0A84FF;display:inline-block;"></span>${isHex ? '#0A84FF' : '10,132,255'}</span></div>
              <div style="font-family:var(--font-ui);font-size:9.2px;color:var(--sm-text3);text-align:center;">${t('按 C 复制 · Tab 切格式', 'C copy · Tab format')}</div>
            </div>
          </button>
        </div>
      </div>`;

    return wrapScale(936, 392, html);
  }

  /* ========================================================================
     MODULE 07: SCROLLING CAPTURE & LONG IMAGE EDIT / SPLIT STUDIO (920×620)
     ======================================================================== */
  function renderScrollProto() {
    const site = getSiteState();
    const st = protoState.scrollStage;

    if (st === 'capturing') {
      const capHtml = `
        <div style="width:760px;height:368px;border-radius:12px;background:radial-gradient(circle at 24% 20%,rgba(56,189,248,0.14),transparent 52%),#0d121c;padding:24px;display:flex;gap:18px;align-items:center;justify-content:center;text-align:left;">
          <div style="display:flex;flex-direction:column;align-items:center;gap:10px;">
            <div style="position:relative;width:490px;height:212px;border:2.5px solid var(--sm-selection);border-radius:3px;background:rgba(255,255,255,0.04);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:6px;color:rgba(255,255,255,0.88);font-size:12.5px;">
              <span style="position:absolute;top:-2.5px;left:-2.5px;width:12px;height:12px;border-top:3.5px solid var(--sm-selection);border-left:3.5px solid var(--sm-selection);border-top-left-radius:3px;"></span>
              <span style="position:absolute;top:-2.5px;right:-2.5px;width:12px;height:12px;border-top:3.5px solid var(--sm-selection);border-right:3.5px solid var(--sm-selection);border-top-right-radius:3px;"></span>
              <span style="position:absolute;bottom:-2.5px;left:-2.5px;width:12px;height:12px;border-bottom:3.5px solid var(--sm-selection);border-left:3.5px solid var(--sm-selection);border-bottom-left-radius:3px;"></span>
              <span style="position:absolute;bottom:-2.5px;right:-2.5px;width:12px;height:12px;border-bottom:3.5px solid var(--sm-selection);border-right:3.5px solid var(--sm-selection);border-bottom-right-radius:3px;"></span>
              <strong style="font-size:13px;">${t('60fps 双向实时拼接 · 自动去重固定顶栏', '60fps Bidirectional Stitch · Sticky-Header Dedup')}</strong>
              <span style="font-size:11.5px;color:#94a3b8;">${t('支持手动滚轮上下回滚，也可一键开启自动滚动', 'Scroll naturally up/down or toggle one-click auto-scroll')}</span>
            </div>
            <div class="sm-floating-bar">
              <span class="sm-tile-28 is-soft-active">${sf('pause.circle', 12.5)}</span>
              <span class="sm-tile-28 is-soft-active">${sf('camera.viewfinder', 12.5)}</span>
              <span class="sm-vdiv-18"></span>
              <span class="sm-tile-28 is-soft-active">${sf('arrow.up.and.down', 12.5)}</span>
              <span class="sm-tile-28">${sf('arrow.left.and.right', 12.5)}</span>
              <span class="sm-vdiv-18"></span>
              <span class="sm-tile-28">${sf('arrow.counterclockwise', 12.5)}</span>
              <button type="button" class="sm-tile-28" data-proto-set="scrollStage:studio_split" title="${t('图像分割', 'Split')}">${sf('rectangle.split.2x1', 12.5)}</button>
              <button type="button" class="sm-tile-28" data-proto-set="scrollStage:studio_edit" title="${t('图像编辑', 'Edit')}">${sf('slider.horizontal.below.rectangle', 12.5)}</button>
              <span class="sm-vdiv-18"></span>
              <span class="sm-tile-28">${sf('xmark', 12.5)}</span>
              <span class="sm-tile-30-cta">${sf('checkmark', 12.5)}</span>
            </div>
          </div>
          <div class="sm-floating-panel" style="width:180px;">
            <div style="padding:8px 10px;border-bottom:1px solid var(--sm-border-subtle);display:flex;flex-direction:column;gap:3px;">
              <div style="display:flex;align-items:center;gap:5px;">
                <span style="width:6.5px;height:6.5px;border-radius:50%;background:var(--sm-accent);"></span>
                <span style="font-size:11px;font-weight:600;">${t('实时拼接预览', 'Live Stitch Preview')}</span>
              </div>
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <span style="font-size:10px;color:var(--sm-text2);">${t('实时采集中', 'Streaming')}</span>
                <span class="tabular" style="font-family:var(--font-mono);font-size:9.8px;color:var(--sm-text2);">1080 × 5420 px</span>
              </div>
            </div>
            <div style="padding:8px;">
              <div style="height:210px;border-radius:5px;background:linear-gradient(180deg,rgba(56,189,248,0.28) 0%,rgba(255,255,255,0.08) 46%,rgba(56,189,248,0.20) 100%);border:1px solid var(--sm-border-subtle);display:flex;flex-direction:column;justify-content:space-between;padding:10px;font-family:var(--font-mono);font-size:9.5px;color:var(--sm-text2);">
                <span>Page 1 · Header</span>
                <span>Page 2 · Body</span>
                <span>Page 3 · Chart</span>
                <span>Page 4 · Footer</span>
              </div>
            </div>
          </div>
        </div>`;
      return wrapScale(760, 368, capHtml);
    }

    const isEdit = st === 'studio_edit';
    const isCrop = protoState.studioCrop;
    const splitDir = protoState.studioSplitDir;
    const splitType = protoState.studioSplitType;
    const isGrid = splitDir === 'grid';
    const isVert = splitDir === 'vertical';
    const tileCount = isGrid ? 4 : 3;

    const segOpt = (label, active, pair) => `
      <button type="button" data-proto-set="${pair}" style="flex:1;height:28px;border-radius:6px;padding:0 4px;font-size:11.6px;font-weight:${active ? '600' : '500'};background:${active ? 'var(--sm-accent)' : 'transparent'};color:${active ? 'var(--sm-accent-fg)' : 'var(--sm-text2)'};white-space:nowrap;">${label}</button>`;

    const splitPreviewTiles = isGrid
      ? `<div style="width:260px;height:336px;border-radius:6px;background:var(--sm-card);border:1px solid var(--sm-border-card);overflow:hidden;display:grid;grid-template-columns:1fr 1fr;grid-template-rows:1fr 1fr;">
          ${[1, 2, 3, 4].map((n, idx) => `<div style="position:relative;${idx % 2 === 0 ? 'border-right:1.8px dashed var(--sm-accent);' : ''}${idx < 2 ? 'border-bottom:1.8px dashed var(--sm-accent);' : ''}display:flex;align-items:flex-start;padding:7px;"><span class="tabular" style="width:22px;height:22px;border-radius:5px;background:rgba(0,0,0,0.62);color:#fff;font-family:var(--font-mono);font-size:11.5px;font-weight:600;display:inline-flex;align-items:center;justify-content:center;">${n}</span></div>`).join('')}
        </div>`
      : (isVert
        ? `<div style="width:320px;height:336px;border-radius:6px;background:var(--sm-card);border:1px solid var(--sm-border-card);overflow:hidden;display:flex;flex-direction:row;">
            ${[1, 2, 3].map((n, idx) => `<div style="flex:1;position:relative;${idx < 2 ? 'border-right:1.8px dashed var(--sm-accent);' : ''}display:flex;align-items:flex-start;padding:7px;"><span class="tabular" style="width:22px;height:22px;border-radius:5px;background:rgba(0,0,0,0.62);color:#fff;font-family:var(--font-mono);font-size:11.5px;font-weight:600;display:inline-flex;align-items:center;justify-content:center;">${n}</span></div>`).join('')}
          </div>`
        : `<div style="width:260px;height:336px;border-radius:6px;background:var(--sm-card);border:1px solid var(--sm-border-card);overflow:hidden;display:flex;flex-direction:column;">
            ${[1, 2, 3].map((n, idx) => `<div style="flex:1;position:relative;${idx < 2 ? 'border-bottom:1.8px dashed var(--sm-accent);' : ''}display:flex;align-items:flex-start;padding:7px;"><span class="tabular" style="width:22px;height:22px;border-radius:5px;background:rgba(0,0,0,0.62);color:#fff;font-family:var(--font-mono);font-size:11.5px;font-weight:600;display:inline-flex;align-items:center;justify-content:center;">${n}</span></div>`).join('')}
          </div>`);

    const studioHtml = `
      <div class="sm-win" style="width:920px;height:600px;display:flex;flex-direction:column;text-align:left;">
        <div class="sm-titlebar" style="padding:0 14px;">
          <div style="display:flex;align-items:center;gap:10px;">
            <div class="sm-traffic"><span class="sm-tl sm-tl-r"></span><span class="sm-tl sm-tl-y"></span><span class="sm-tl sm-tl-g"></span></div>
            <div style="width:18px;height:18px;border-radius:4.5px;overflow:hidden;">${renderAppIconSVG(site.theme, site.logo, 18, false)}</div>
            <strong style="font-size:13px;font-weight:600;">${isEdit ? t('图像编辑', 'Image Editor') : t('图像分割', 'Image Splitter')}</strong>
          </div>
          <div style="position:absolute;left:50%;transform:translateX(-50%);display:inline-flex;gap:3px;padding:3px;border-radius:8px;background:var(--sm-control);border:1px solid var(--sm-border-card);">
            <button type="button" style="height:26px;padding:0 12px;border-radius:6px;font-size:12px;font-weight:${isEdit ? '600' : '500'};display:inline-flex;align-items:center;gap:5px;background:${isEdit ? 'var(--sm-accent)' : 'transparent'};color:${isEdit ? 'var(--sm-accent-fg)' : 'var(--sm-text2)'};" data-proto-set="scrollStage:studio_edit">${sf('slider.horizontal.below.rectangle', 11.5)} ${t('图像编辑', 'Edit')}</button>
            <button type="button" style="height:26px;padding:0 12px;border-radius:6px;font-size:12px;font-weight:${!isEdit ? '600' : '500'};display:inline-flex;align-items:center;gap:5px;background:${!isEdit ? 'var(--sm-accent)' : 'transparent'};color:${!isEdit ? 'var(--sm-accent-fg)' : 'var(--sm-text2)'};" data-proto-set="scrollStage:studio_split">${sf('rectangle.split.2x1', 11.5)} ${t('图像分割', 'Split')}</button>
          </div>
          <div style="display:flex;align-items:center;gap:8px;">
            <span class="tabular" style="padding:3px 8px;border-radius:6px;background:var(--sm-control);font-family:var(--font-mono);font-size:11px;font-weight:500;color:var(--sm-text2);">1080 × 5420 px</span>
            <span class="sm-btn-26">${sf('gearshape', 12.5)}</span>
            <span class="sm-btn-26">${sf('pin', 12)}</span>
          </div>
        </div>

        ${isEdit ? `
          <div class="sm-checker" style="flex:1;display:flex;flex-direction:column;align-items:center;justify-content:space-between;padding:16px 14px 12px;position:relative;">
            <div style="flex:1;display:flex;align-items:center;justify-content:center;width:100%;">
              <div style="width:420px;height:286px;border-radius:6px;background:var(--sm-bg-window);border:${isCrop ? '2px solid var(--sm-accent)' : '1px solid var(--sm-border-strong)'};display:flex;flex-direction:column;justify-content:space-between;padding:18px;position:relative;box-shadow:0 10px 26px rgba(0,0,0,0.16);">
                <div style="display:flex;justify-content:space-between;align-items:center;">
                  <strong style="font-size:13px;">ScreenMind Long Capture</strong>
                  <span style="font-family:var(--font-mono);font-size:10.5px;color:var(--sm-text2);">1080 × 5420</span>
                </div>
                <div style="padding:12px;border-radius:8px;background:var(--sm-control);font-size:12px;color:var(--sm-text2);line-height:1.55;">
                  ${t('滚轮智能分流：浏览态直接缩放画布 · 选中标注工具调粗细 · Ctrl / ⌘ + 滚轮随时强制缩放', 'Smart Wheel Router: Browse = Zoom · Markup = Adjust Size · Ctrl/⌘ + Wheel = Force Zoom')}
                </div>
                <div style="display:flex;gap:8px;">
                  <span style="flex:1;height:44px;border-radius:6px;background:var(--sm-accent-soft);border:1px solid var(--sm-border-card);"></span>
                  <span style="flex:1;height:44px;border-radius:6px;background:var(--sm-control);border:1px solid var(--sm-border-card);"></span>
                </div>
              </div>
            </div>
            <!-- Dual-capsule floating bar: Zero height jump -->
            <div style="display:flex;align-items:center;gap:8px;">
              <div class="sm-floating-bar" style="height:36px;padding:0 10px;border-radius:10px;gap:6px;box-shadow:0 2px 8px rgba(0,0,0,0.22);">
                <button type="button" class="sm-btn-26" style="${isCrop ? 'background:var(--sm-accent);color:var(--sm-accent-fg);' : ''}" data-proto-toggle="studioCrop">${sf('crop', 12)}</button>
                <span class="sm-btn-26">${sf('rotate.left', 12)}</span>
                <span class="sm-btn-26">${sf('rotate.right', 12)}</span>
                <span class="sm-btn-26">${sf('arrow.left.and.right.righttriangle.left.righttriangle.right', 12)}</span>
                <span style="width:1px;height:14px;background:var(--sm-border-subtle);margin:0 2px;"></span>
                <span class="sm-btn-26">${sf('minus.magnifyingglass', 12)}</span>
                <span class="tabular" style="min-width:42px;text-align:center;font-family:var(--font-mono);font-size:11px;font-weight:500;">${t('适配', 'Fit')}</span>
                <span class="sm-btn-26">${sf('plus.magnifyingglass', 12)}</span>
              </div>
            </div>
          </div>
          <div style="padding:10px 14px;border-top:1px solid var(--sm-border-subtle);background:var(--sm-chrome);display:flex;justify-content:center;">
            <div class="sm-floating-bar">
              <span class="sm-tile-28">${sf('square.on.circle', 13)}</span>
              <span class="sm-tile-28">${sf('arrow.up.right', 13)}</span>
              <span class="sm-tile-28">${sf('highlighter', 13)}</span>
              <span class="sm-tile-28">${sf('pencil.tip', 13)}</span>
              <span class="sm-tile-28">${sf('aqi.medium', 13)}</span>
              <span class="sm-tile-28">${sf('1.circle', 13)}</span>
              <span class="sm-tile-28"><span style="font-family:Georgia,serif;font-size:15.5px;">T</span></span>
              <span class="sm-tile-28">${sf('eraser', 13)}</span>
              <span class="sm-vdiv-18"></span>
              <span class="sm-tile-28 is-disabled">${sf('arrow.uturn.backward', 12.5)}</span>
              <span class="sm-tile-28 is-disabled">${sf('arrow.uturn.forward', 12.5)}</span>
              <span class="sm-tile-28 is-disabled">${sf('trash', 12.5)}</span>
              <span class="sm-vdiv-18"></span>
              <span class="sm-tile-28">${sf('pin', 12.5)}</span>
              <span class="sm-tile-28">${sf('text.viewfinder', 12.5)}</span>
              <span class="sm-tile-28">${sf('sparkles', 12.5)}</span>
              <span class="sm-vdiv-18"></span>
              <span class="sm-tile-28">${sf('xmark', 12.5)}</span>
              <span class="sm-tile-28">${customIcon('save_tray', 14.5)}</span>
              <span class="sm-tile-28">${customIcon('copy_squares', 14.5)}</span>
              <span class="sm-tile-30-cta">${sf('checkmark', 12.5)}</span>
            </div>
          </div>` : `
          <div style="flex:1;display:flex;min-height:0;">
            <div style="flex:1;display:flex;flex-direction:column;position:relative;background:var(--sm-pane-bg);">
              <div class="tabular" style="height:28px;padding:0 16px 0 40px;border-bottom:1px solid var(--sm-border-subtle);display:flex;align-items:flex-end;justify-content:space-between;font-family:var(--font-mono);font-size:9.5px;color:var(--sm-text3);">
                ${[0, 200, 400, 600, 800, 1000].map((v) => `<span style="display:inline-flex;flex-direction:column;align-items:center;gap:2px;"><span>${v}</span><i style="width:1px;height:7px;background:var(--sm-border-strong);display:block;"></i></span>`).join('')}
              </div>
              <div style="flex:1;display:flex;min-height:0;position:relative;">
                <div class="tabular" style="width:28px;border-right:1px solid var(--sm-border-subtle);display:flex;flex-direction:column;align-items:flex-end;justify-content:space-between;padding:14px 0 54px;font-family:var(--font-mono);font-size:9px;color:var(--sm-text3);">
                  ${[0, 1000, 2000, 3000, 4000, 5000].map((v) => `<span style="display:inline-flex;align-items:center;gap:2px;"><span>${v === 0 ? '0' : (v / 1000) + 'k'}</span><i style="width:6px;height:1px;background:var(--sm-border-strong);display:block;"></i></span>`).join('')}
                </div>
                <div style="flex:1;display:flex;align-items:center;justify-content:center;padding:12px 16px 52px;">${splitPreviewTiles}</div>
                <div style="position:absolute;bottom:14px;left:50%;transform:translateX(-50%);height:36px;padding:5px 8px;border-radius:8px;background:var(--sm-card);border:1px solid var(--sm-border-card);display:inline-flex;align-items:center;gap:4px;">
                  <span class="sm-btn-26" style="opacity:0.45;">${sf('arrow.uturn.backward', 12)}</span>
                  <span class="sm-btn-26" style="opacity:0.45;">${sf('arrow.uturn.forward', 12)}</span>
                  <span class="sm-btn-26">${sf('arrow.up.left.and.arrow.down.right', 12)}</span>
                  <span class="sm-btn-26">${sf('arrow.clockwise', 12)}</span>
                </div>
              </div>
            </div>
            <div style="width:280px;background:var(--sm-bg-pane-alt);border-left:1px solid var(--sm-border-subtle);padding:18px;display:flex;flex-direction:column;gap:16px;">
              <div>
                <div style="font-size:12.2px;font-weight:600;margin-bottom:7px;">${t('分割方向', 'Split Direction')}</div>
                <div style="width:100%;padding:3px;border-radius:8px;background:var(--sm-control);border:1px solid var(--sm-border-card);display:flex;gap:3px;">
                  ${segOpt(t('垂直', 'Vertical'), splitDir === 'vertical', 'studioSplitDir:vertical')}
                  ${segOpt(t('水平', 'Horizontal'), splitDir === 'horizontal', 'studioSplitDir:horizontal')}
                  ${segOpt(t('网格', 'Grid'), splitDir === 'grid', 'studioSplitDir:grid')}
                </div>
              </div>
              ${!isGrid ? `
                <div>
                  <div style="font-size:12.2px;font-weight:600;margin-bottom:7px;">${t('分割类型', 'Split Mode')}</div>
                  <div style="width:100%;padding:3px;border-radius:8px;background:var(--sm-control);border:1px solid var(--sm-border-card);display:flex;gap:3px;">
                    ${segOpt(t('智能分割', 'Smart'), splitType === 'smart', 'studioSplitType:smart')}
                    ${segOpt(t('均等分割', 'Equal'), splitType === 'equal', 'studioSplitType:equal')}
                    ${segOpt(t('精确像素', 'Exact'), splitType === 'exact', 'studioSplitType:exact')}
                  </div>
                </div>` : ''}
              <div>
                <div style="font-size:12.2px;font-weight:600;margin-bottom:6px;">${isGrid ? t('网格规格', 'Grid Size') : t('切片数量', 'Slice Count')}</div>
                <div style="height:32px;padding:0 10px;border-radius:7px;background:var(--sm-card);border:1px solid var(--sm-border-card);display:flex;align-items:center;justify-content:space-between;">
                  <span class="tabular" style="font-family:var(--font-mono);font-size:12px;font-weight:600;">${isGrid ? '2 × 2' : '3'}</span>
                  <span style="font-size:11px;color:var(--sm-text2);">${t('可拖拽虚线微调', 'Drag cut lines')}</span>
                </div>
              </div>
              <div style="font-size:11px;color:var(--sm-text3);line-height:1.5;">
                ${t('智能避开文字行腰斩，支持一键批量保存为 PNG 或拼接导出为多页 PDF。', 'Smartly avoids slicing across text lines; batch save PNGs or export multi-page PDF.')}
              </div>
            </div>
          </div>
          <div style="height:48px;padding:0 18px;border-top:1px solid var(--sm-border-subtle);background:var(--sm-chrome);display:flex;align-items:center;justify-content:space-between;">
            <span class="tabular" style="font-family:var(--font-mono);font-size:12px;color:var(--sm-text2);">${t(`1080 × 5420 像素 · 共 ${tileCount} 张图像`, `1080 × 5420 px · ${tileCount} images`)}</span>
            <div style="display:flex;gap:10px;">
              <span style="height:30px;padding:0 14px;border-radius:7px;background:var(--sm-control);border:1px solid var(--sm-border-card);font-size:12px;font-weight:500;display:inline-flex;align-items:center;">${t('拼接为 PDF', 'Export PDF')}</span>
              <span class="sm-primary-btn" style="height:30px;padding:0 16px;border-radius:7px;font-size:12px;">${t('全部保存', 'Save All')}</span>
            </div>
          </div>`}
      </div>`;

    return wrapScale(920, 600, studioHtml);
  }

  /* ========================================================================
     MODULE 08: SCREEN RECORDER 3-STAGE STUDIO (1120×680)
     ======================================================================== */
  function renderSimulatedRecordingFrame(opts) {
    const showRipple = !opts || opts.showRipple !== false;
    const showKey = !opts || opts.showKey !== false;
    const showBrush = !!(opts && opts.showBrush);
    const compact = !!(opts && opts.compact);
    return `
      <div style="width:100%;height:100%;position:relative;overflow:hidden;background:radial-gradient(circle at 18% 20%,rgba(56,189,248,0.18),transparent 46%),radial-gradient(circle at 82% 80%,rgba(168,85,247,0.14),transparent 48%),linear-gradient(135deg,#111827 0%,#1e293b 52%,#0f172a 100%);display:flex;flex-direction:column;font-family:var(--font-ui);color:#e2e8f0;text-shadow:none;user-select:none;">
        <div style="height:${compact ? '18px' : '22px'};padding:0 10px;background:rgba(15,23,42,0.78);border-bottom:1px solid rgba(255,255,255,0.08);display:flex;align-items:center;justify-content:space-between;font-size:${compact ? '8.5px' : '9.5px'};color:rgba(226,232,240,0.82);flex-shrink:0;">
          <div style="display:flex;align-items:center;gap:8px;"><strong style="color:#fff;">ScreenMind</strong><span style="opacity:0.7;">Capture</span><span style="opacity:0.7;">Recorder</span></div>
          <div class="tabular" style="font-family:var(--font-mono);opacity:0.8;">60 fps · HEVC</div>
        </div>
        <div style="flex:1;padding:${compact ? '10px 14px' : '14px 18px'};display:flex;align-items:center;justify-content:center;min-height:0;">
          <div style="width:100%;height:100%;border-radius:8px;background:rgba(15,23,42,0.88);border:1px solid rgba(255,255,255,0.12);box-shadow:0 12px 28px rgba(0,0,0,0.45);display:flex;flex-direction:column;overflow:hidden;">
            <div style="height:22px;padding:0 10px;background:rgba(30,41,59,0.9);border-bottom:1px solid rgba(255,255,255,0.08);display:flex;align-items:center;gap:5px;flex-shrink:0;">
              <span style="width:7px;height:7px;border-radius:50%;background:#ff5f57;"></span>
              <span style="width:7px;height:7px;border-radius:50%;background:#febc2e;"></span>
              <span style="width:7px;height:7px;border-radius:50%;background:#28c840;"></span>
              <span style="margin-left:6px;font-family:var(--font-mono);font-size:9.2px;color:#94a3b8;">ClipExporter.swift — ScreenMind</span>
            </div>
            <div style="flex:1;display:grid;grid-template-columns:86px 1fr 104px;min-height:0;">
              <div style="border-right:1px solid rgba(255,255,255,0.06);padding:7px;display:flex;flex-direction:column;gap:3.5px;font-family:var(--font-mono);font-size:8.4px;color:#94a3b8;">
                <div style="padding:2px 5px;border-radius:4px;background:rgba(56,189,248,0.16);color:#e0f2fe;">Recorder/</div>
                <div style="padding:2px 5px;opacity:0.75;">Capture/</div>
                <div style="padding:2px 5px;opacity:0.75;">OCRAISplit/</div>
                <div style="padding:2px 5px;opacity:0.75;">Clipboard/</div>
              </div>
              <div style="padding:7px 9px;font-family:var(--font-mono);font-size:8.3px;line-height:1.52;color:#cbd5e1;overflow:hidden;white-space:nowrap;">
                <div><span style="color:#c084fc;">struct</span> <span style="color:#7dd3fc;">ExportPipeline</span> {</div>
                <div style="padding-left:8px;"><span style="color:#c084fc;">let</span> hw = <span style="color:#34d399;">HardwareEncoder</span>(fps: <span style="color:#fbbf24;">60</span>)</div>
                <div style="padding-left:8px;"><span style="color:#c084fc;">let</span> doc = <span style="color:#7dd3fc;">TimelineDoc</span>(segs: <span style="color:#fbbf24;">3</span>)</div>
                <div style="padding-left:8px;"><span style="color:#c084fc;">func</span> <span style="color:#38bdf8;">export</span>() <span style="color:#c084fc;">async</span> -&gt; <span style="color:#7dd3fc;">URL</span> {</div>
                <div style="padding-left:16px;color:#94a3b8;">// Multi-segment stitch &amp; beautify</div>
                <div style="padding-left:16px;"><span style="color:#c084fc;">return</span> <span style="color:#c084fc;">await</span> hw.render(doc)</div>
                <div style="padding-left:8px;">}</div>
              </div>
              <div style="border-left:1px solid rgba(255,255,255,0.06);padding:7px;display:flex;flex-direction:column;gap:5px;">
                <div style="padding:5px 6px;border-radius:5px;background:rgba(56,189,248,0.12);border:1px solid rgba(56,189,248,0.28);">
                  <div style="font-size:8px;color:#bae6fd;">GPU HW</div>
                  <div class="tabular" style="font-family:var(--font-mono);font-size:10px;font-weight:700;color:#fff;">98.4%</div>
                </div>
                <div style="padding:5px 6px;border-radius:5px;background:rgba(74,222,128,0.10);border:1px solid rgba(74,222,128,0.25);">
                  <div style="font-size:8px;color:#86efac;">Audio Sync</div>
                  <div class="tabular" style="font-family:var(--font-mono);font-size:9.8px;font-weight:600;color:#fff;">0.0 ms</div>
                </div>
              </div>
            </div>
          </div>
        </div>
        ${showBrush ? '<svg style="position:absolute;inset:0;width:100%;height:100%;pointer-events:none;" viewBox="0 0 540 230" preserveAspectRatio="none"><path d="M168 112 C164 82, 315 76, 326 106 C336 132, 180 144, 170 116" fill="none" stroke="var(--sm-selection)" stroke-width="3.6" stroke-linecap="round" opacity="0.92"/></svg>' : ''}
        ${showRipple ? '<div style="position:absolute;right:19%;top:50%;transform:translate(50%,-50%);pointer-events:none;"><span style="position:absolute;left:-19px;top:-19px;width:38px;height:38px;border-radius:50%;border:2px solid var(--sm-selection);opacity:0.42;"></span><span style="position:absolute;left:-10px;top:-10px;width:20px;height:20px;border-radius:50%;border:2.2px solid var(--sm-selection);opacity:0.86;"></span><span style="position:absolute;left:-2.5px;top:-2.5px;width:5px;height:5px;border-radius:50%;background:#fff;"></span></div>' : ''}
        ${showKey ? '<div style="position:absolute;bottom:10px;left:50%;transform:translateX(-50%);padding:4px 11px;border-radius:8px;background:rgba(15,20,28,0.86);border:0.8px solid rgba(255,255,255,0.18);color:#fff;font-family:var(--font-mono);font-size:11px;font-weight:600;">⇧ ⌘ R</div>' : ''}
      </div>`;
  }

  function renderRecorderProto() {
    const site = getSiteState();
    const st = protoState.recStage;

    if (st === 'setup') {
      const preset = protoState.recSetupPreset;
      const presetMap = {
        fullScreen: { dims: '3024 × 1964', w: 740, h: 246 },
        freeform: { dims: '1866 × 796', w: 590, h: 242 },
        ratio16x9: { dims: '1920 × 1080', w: 540, h: 242 },
        ratio9x16: { dims: '1080 × 1920', w: 186, h: 242 },
        ratio4x3: { dims: '1440 × 1080', w: 368, h: 242 },
        ratio1x1: { dims: '1080 × 1080', w: 242, h: 242 }
      };
      const info = presetMap[preset] || presetMap.ratio16x9;
      const presetBtn = (id, label) => `<button type="button" data-proto-set="recSetupPreset:${id}" style="height:24px;padding:0 8px;border-radius:6px;background:${preset === id ? 'var(--sm-accent)' : 'var(--sm-control)'};color:${preset === id ? 'var(--sm-accent-fg)' : 'var(--sm-text)'};font-size:11.2px;font-weight:${preset === id ? '600' : '500'};display:inline-flex;align-items:center;white-space:nowrap;">${label}</button>`;
      const setupHtml = `
        <div class="rec-desktop-frame" style="width:880px;height:434px;background:radial-gradient(circle at 20% 20%,rgba(56,189,248,0.14),transparent 48%),linear-gradient(135deg,#222b38 0%,#2d3a4b 50%,#1f2937 100%);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;padding:34px 24px 18px;text-align:left;">
          <div style="position:absolute;inset:0;background:rgba(0,0,0,0.40);pointer-events:none;"></div>
          <div style="position:relative;z-index:2;width:${info.w}px;height:${info.h}px;border:2px solid var(--sm-selection);box-shadow:0 0 0 1.4px var(--sm-selection-halo),0 10px 28px rgba(0,0,0,0.34);">
            <div style="position:absolute;inset:0;overflow:hidden;">${renderSimulatedRecordingFrame({ showRipple: false, showKey: false, compact: true })}</div>
            <div class="tabular" style="position:absolute;top:-30px;left:0;padding:3.5px 9px;border-radius:6px;background:var(--sm-tooltip-bg);border:0.8px solid rgba(255,255,255,0.16);color:var(--sm-tooltip-fg);font-family:var(--font-mono);font-size:11.2px;font-weight:600;">${preset === 'fullScreen' ? t('全屏 · ', 'Full · ') : ''}${info.dims} px</div>
          </div>
          <div class="sm-floating-panel" style="position:relative;z-index:2;border-radius:9px;padding:8px 10px;display:inline-flex;flex-direction:column;gap:6px;">
            <div style="display:flex;align-items:center;gap:4px;">
              ${presetBtn('fullScreen', t('全屏', 'Full Screen'))}
              ${presetBtn('freeform', t('自由框选', 'Freeform'))}
              ${presetBtn('ratio16x9', '16:9')}
              ${presetBtn('ratio9x16', '9:16')}
              ${presetBtn('ratio4x3', '4:3')}
              ${presetBtn('ratio1x1', '1:1')}
              <div style="flex:1;min-width:12px;"></div>
              <span class="tabular" style="height:24px;padding:0 7px;border-radius:6px;background:var(--sm-control);font-family:var(--font-mono);font-size:10.8px;color:var(--sm-text2);display:inline-flex;align-items:center;">${info.dims} px</span>
            </div>
            <div class="sm-hdiv"></div>
            <div style="display:flex;align-items:center;gap:6px;">
              <span style="width:28px;height:26px;border-radius:6px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);display:inline-flex;align-items:center;justify-content:center;" title="${t('免虚拟声卡系统内录', 'System Audio')}">${sf('speaker.wave.2.fill', 12.5)}</span>
              <span style="width:28px;height:26px;border-radius:6px;background:var(--sm-control);color:var(--sm-text2);display:inline-flex;align-items:center;justify-content:center;">${sf('mic.slash', 12.5)}</span>
              <span class="sm-vdiv-16"></span>
              <span style="width:28px;height:26px;border-radius:6px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);display:inline-flex;align-items:center;justify-content:center;">${sf('cursorarrow.click.2', 12.5)}</span>
              <span style="width:28px;height:26px;border-radius:6px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);display:inline-flex;align-items:center;justify-content:center;">${sf('keyboard.fill', 12.5)}</span>
              <span style="width:28px;height:26px;border-radius:6px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);display:inline-flex;align-items:center;justify-content:center;">${sf('timer', 12.5)}</span>
              <span class="tabular" style="height:26px;padding:0 8px;border-radius:6px;background:var(--sm-control);font-family:var(--font-mono);font-size:11px;font-weight:600;display:inline-flex;align-items:center;">60 fps</span>
              <div style="flex:1;min-width:12px;"></div>
              <span style="height:28px;padding:0 10px;border-radius:6px;background:var(--sm-control);color:var(--sm-text2);font-size:11.6px;display:inline-flex;align-items:center;">${t('取消', 'Cancel')}</span>
              <span class="sm-primary-btn" style="height:28px;padding:0 12px;border-radius:6px;font-size:11.8px;gap:5px;"><span style="width:7px;height:7px;border-radius:50%;background:var(--sm-accent-fg);"></span> ${t('开始录制', 'Start Recording')}</span>
            </div>
          </div>
        </div>`;
      return wrapScale(880, 434, setupHtml);
    }

    if (st === 'active') {
      const paused = protoState.recActivePaused;
      const brushOn = protoState.recActiveBrush;
      const actHtml = `
        <div class="rec-desktop-frame" style="width:880px;height:418px;background:radial-gradient(circle at 22% 24%,rgba(148,163,184,0.22),transparent 50%),linear-gradient(135deg,#212b38 0%,#2d3b4d 50%,#1c2533 100%);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:14px;padding:24px;text-align:left;">
          <div style="display:flex;align-items:center;gap:24px;">
            <div style="display:flex;flex-direction:column;align-items:center;gap:7px;">
              <div style="width:112px;height:112px;border-radius:22px;background:var(--sm-tooltip-bg);border:1.25px solid color-mix(in srgb,var(--sm-accent) 55%,transparent);display:flex;flex-direction:column;align-items:center;justify-content:center;gap:2px;color:var(--sm-tooltip-fg);">
                <strong class="tabular" style="font-size:52px;font-weight:700;line-height:1;">3</strong>
                <span style="font-size:10.5px;opacity:0.72;">${t('Esc 取消', 'Esc Cancel')}</span>
              </div>
              <span style="font-size:10.5px;color:rgba(226,232,240,0.82);">${t('不入画倒计时浮层', 'Excluded Countdown')}</span>
            </div>
            <div style="position:relative;width:540px;height:230px;border:2.4px ${paused ? 'dashed' : 'solid'} ${paused ? 'var(--sm-warning)' : 'var(--sm-selection)'};box-shadow:0 0 0 2px var(--sm-selection-halo);">
              <span class="tabular" style="position:absolute;top:-26px;left:4px;height:22px;padding:0 8px;border-radius:6px;background:var(--sm-tooltip-bg);border:0.8px solid rgba(255,255,255,0.16);color:var(--sm-tooltip-fg);font-family:var(--font-mono);font-size:10.5px;font-weight:600;display:inline-flex;align-items:center;gap:5px;">
                <span style="width:7px;height:7px;border-radius:50%;background:${paused ? 'var(--sm-warning)' : 'var(--sm-live-dot)'};"></span>
                <strong>${paused ? 'PAUSED' : 'REC'}</strong> 00:42
              </span>
              <div style="position:absolute;inset:0;overflow:hidden;">${renderSimulatedRecordingFrame({ showRipple: true, showKey: true, showBrush: brushOn, compact: true })}</div>
            </div>
          </div>
          <div class="sm-floating-panel" style="height:42px;padding:0 10px;border-radius:8px;display:inline-flex;align-items:center;gap:8px;">
            <span style="width:8px;height:8px;border-radius:50%;background:${paused ? 'var(--sm-warning)' : 'var(--sm-accent)'};"></span>
            <strong class="tabular" style="font-family:var(--font-mono);font-size:12.5px;font-weight:600;">00:42</strong>
            <span class="tabular" style="font-family:var(--font-mono);font-size:11px;color:var(--sm-text2);">18.4 MB</span>
            <span style="display:inline-flex;align-items:flex-end;gap:2px;height:16px;padding:0 2px;">
              <i style="width:2.5px;height:5px;border-radius:1px;background:${paused ? 'var(--sm-meter-off)' : 'var(--sm-success)'};"></i>
              <i style="width:2.5px;height:8px;border-radius:1px;background:${paused ? 'var(--sm-meter-off)' : 'var(--sm-success)'};"></i>
              <i style="width:2.5px;height:11px;border-radius:1px;background:${paused ? 'var(--sm-meter-off)' : 'var(--sm-success)'};"></i>
              <i style="width:2.5px;height:14px;border-radius:1px;background:${paused ? 'var(--sm-meter-off)' : 'var(--sm-success)'};"></i>
              <i style="width:2.5px;height:15px;border-radius:1px;background:var(--sm-meter-off);"></i>
            </span>
            <span class="sm-vdiv-18"></span>
            <button type="button" data-proto-toggle="recActivePaused" style="width:28px;height:28px;border-radius:6px;background:${paused ? 'color-mix(in srgb,var(--sm-warning) 20%,transparent)' : 'var(--sm-control)'};display:inline-flex;align-items:center;justify-content:center;color:${paused ? 'var(--sm-warning)' : 'var(--sm-text)'};">${sf(paused ? 'play.fill' : 'pause.fill', 12)}</button>
            <button type="button" data-proto-toggle="recActiveBrush" style="width:28px;height:28px;border-radius:6px;background:${brushOn ? 'var(--sm-accent)' : 'var(--sm-control)'};display:inline-flex;align-items:center;justify-content:center;color:${brushOn ? 'var(--sm-accent-fg)' : 'var(--sm-text)'};">${sf(brushOn ? 'pencil.tip.crop.circle.fill' : 'pencil.tip.crop.circle', 13.5)}</button>
            <span style="width:28px;height:28px;border-radius:6px;background:var(--sm-control);display:inline-flex;align-items:center;justify-content:center;">${sf('eraser.fill', 12)}</span>
            <span style="width:28px;height:28px;border-radius:6px;background:var(--sm-control);display:inline-flex;align-items:center;justify-content:center;color:var(--sm-text2);">${sf('arrow.counterclockwise', 12)}</span>
            <span class="sm-primary-btn" style="height:28px;padding:0 11px;border-radius:6px;font-size:11.8px;gap:5px;"><span style="width:8px;height:8px;border-radius:2px;background:var(--sm-accent-fg);"></span> ${t('停止并导出', 'Stop & Edit')}</span>
          </div>
        </div>`;
      return wrapScale(880, 418, actHtml);
    }

    const isGIF = st === 'studio_gif';
    const backdrop = protoState.recBeautify;
    const effPad = backdrop === 'none' ? 0 : protoState.recPadding;
    const showBeautify = backdrop !== 'none' && effPad > 0;
    const previewPad = showBeautify ? 16 : 0;
    const backdropGrad = {
      none: 'transparent',
      pure: 'linear-gradient(135deg,#F3F4F6,#E5E7EB)',
      obsidian: 'linear-gradient(135deg,#27272A,#111827)',
      apricot: 'linear-gradient(135deg,#FFF4EB,#FDE0CC)'
    }[backdrop] || 'transparent';
    const multi = protoState.recTimelineMulti;
    const stitchedDur = multi ? '00:08.5' : '00:12.3';
    const stitchedSec = multi ? 8.5 : 12.3;
    const vidFmt = protoState.recVideoFormat;
    const fmtMeta = {
      mp4_h264: { label: 'MP4 (H.264)', ext: 'MP4', mul: 1.0 },
      mp4_hevc: { label: 'MP4 (HEVC)', ext: 'MP4', mul: 0.68 },
      mov: { label: 'MOV', ext: 'MOV', mul: 1.32 }
    }[vidFmt] || { label: 'MP4 (H.264)', ext: 'MP4', mul: 1.0 };
    const estMB = isGIF
      ? +(10.4 * (protoState.recGifFps / 10) * Math.pow(protoState.recGifScale / 75, 1.55) * (protoState.recGifColors / 256) * (stitchedSec / 12.3)).toFixed(1)
      : +(14.2 * fmtMeta.mul * (protoState.recVideoFps / 60) * (stitchedSec / 12.3)).toFixed(1);

    const swatchBtn = (id, inner) => `
      <button type="button" data-proto-set="recBeautify:${id}" style="padding:2px;border-radius:7.5px;border:1.6px solid ${backdrop === id ? 'var(--sm-accent)' : 'transparent'};display:inline-flex;align-items:center;justify-content:center;">${inner}</button>`;

    const studioHtml = `
      <div class="sm-win" style="width:1120px;height:664px;display:flex;flex-direction:column;text-align:left;">
        <div class="sm-titlebar">
          <div style="display:flex;align-items:center;gap:10px;">
            <div class="sm-traffic"><span class="sm-tl sm-tl-r"></span><span class="sm-tl sm-tl-y"></span><span class="sm-tl sm-tl-g"></span></div>
            <div style="width:18px;height:18px;border-radius:4.5px;overflow:hidden;">${renderAppIconSVG(site.theme, site.logo, 18, false)}</div>
            <strong style="font-size:13.2px;font-weight:600;">${t('录屏回放与导出', 'Recording Studio')}</strong>
            <span class="tabular" style="font-family:var(--font-mono);font-size:11px;color:var(--sm-text2);">2228×1062 · 60fps</span>
          </div>
          <div style="position:absolute;left:50%;transform:translateX(-50%);width:316px;height:30px;padding:2px;border-radius:8px;background:var(--sm-control);border:1px solid var(--sm-border-card);display:grid;grid-template-columns:1fr 1fr;">
            <button type="button" style="height:100%;border-radius:6px;font-size:11.6px;font-weight:${isGIF ? '600' : '500'};display:inline-flex;align-items:center;justify-content:center;gap:5px;background:${isGIF ? 'var(--sm-control-active)' : 'transparent'};color:${isGIF ? 'var(--sm-text)' : 'var(--sm-text2)'};" data-proto-set="recStage:studio_gif">${sf('photo.on.rectangle', 11)} ${t('转为 GIF 动图', 'Export GIF')}</button>
            <button type="button" style="height:100%;border-radius:6px;font-size:11.6px;font-weight:${!isGIF ? '600' : '500'};display:inline-flex;align-items:center;justify-content:center;gap:5px;background:${!isGIF ? 'var(--sm-control-active)' : 'transparent'};color:${!isGIF ? 'var(--sm-text)' : 'var(--sm-text2)'};" data-proto-set="recStage:studio_video">${sf('video', 11)} ${t('导出视频 (MP4/MOV)', 'Video (MP4/MOV)')}</button>
          </div>
          <div style="display:flex;gap:6px;">
            <span class="sm-tile-28-r7">${sf('gearshape', 13)}</span>
            <span class="sm-tile-28-r7">${sf('pin', 12.5)}</span>
          </div>
        </div>
        <div style="display:flex;flex:1;min-height:0;">
          <div style="flex:1;min-width:0;padding:12px;display:flex;flex-direction:column;gap:10px;background:var(--sm-rec-pane-bg);">
            <div class="sm-card-10" style="flex:1;min-height:0;padding:12px 14px 8px;display:flex;flex-direction:column;justify-content:space-between;gap:6px;">
              <div style="flex:1;min-height:0;display:flex;align-items:center;justify-content:center;overflow:hidden;">
                <div style="width:100%;padding:${previewPad}px;border-radius:${showBeautify ? '10px' : '0'};background:${showBeautify ? backdropGrad : 'transparent'};display:flex;align-items:center;justify-content:center;">
                  <div style="width:100%;aspect-ratio:2228 / 1062;max-height:310px;border-radius:8px;border:1px solid rgba(255,255,255,0.18);overflow:hidden;">
                    ${renderSimulatedRecordingFrame({ showRipple: true, showKey: true })}
                  </div>
                </div>
              </div>
              <div style="height:16px;display:flex;align-items:center;">
                <div style="width:100%;height:4px;border-radius:99px;background:var(--sm-scrubber-track);position:relative;">
                  <span style="position:absolute;left:0;top:0;bottom:0;width:${multi ? '34' : '18'}%;border-radius:99px;background:var(--sm-accent);"></span>
                  <span style="position:absolute;left:calc(${multi ? '34' : '18'}% - 5px);top:-3px;width:10px;height:10px;border-radius:50%;background:#fff;border:1.6px solid var(--sm-accent);"></span>
                </div>
              </div>
            </div>
            <div class="sm-card-10" style="padding:7px 9px;display:flex;align-items:center;justify-content:space-between;gap:6px;">
              <div style="display:flex;align-items:center;gap:6px;">
                <span style="width:26px;height:26px;border-radius:7px;background:var(--sm-accent);color:var(--sm-accent-fg);display:inline-flex;align-items:center;justify-content:center;">${sf('play.fill', 11)}</span>
                <span class="tabular" style="font-family:var(--font-mono);font-size:11.4px;font-weight:600;">00:04.2 <span style="font-weight:400;color:var(--sm-text2);">/ ${stitchedDur}</span></span>
              </div>
              <div style="display:flex;align-items:center;gap:6px;">
                <div style="display:inline-flex;align-items:center;gap:2px;padding:2px;border-radius:7px;background:var(--sm-control);font-family:var(--font-mono);font-size:10.5px;">
                  <span style="height:22px;padding:0 5.5px;border-radius:5px;display:inline-flex;align-items:center;">0.5x</span>
                  <span style="height:22px;padding:0 5.5px;border-radius:5px;display:inline-flex;align-items:center;background:var(--sm-accent);color:var(--sm-accent-fg);font-weight:600;">1x</span>
                  <span style="height:22px;padding:0 5.5px;border-radius:5px;display:inline-flex;align-items:center;">1.5x</span>
                  <span style="height:22px;padding:0 5.5px;border-radius:5px;display:inline-flex;align-items:center;">2x</span>
                  <span style="width:18px;height:22px;display:inline-flex;align-items:center;justify-content:center;color:var(--sm-text2);">${sf('chevron.down', 8.5)}</span>
                </div>
                <div style="display:inline-flex;gap:4px;">
                  <span class="sm-btn-24 is-active">${sf('photo.artframe', 12.2)}</span>
                  <span class="sm-btn-24 is-active">${sf('repeat', 12.2)}</span>
                  <span class="sm-btn-24 is-active">${sf('speaker.wave.2', 12.2)}</span>
                  <span class="sm-btn-24">${sf('arrow.up.left.and.arrow.down.right', 12.2)}</span>
                </div>
              </div>
            </div>
            <div class="sm-card" style="padding:10px 12px;border-radius:8px;display:flex;flex-direction:column;gap:8px;">
              <div style="display:flex;justify-content:space-between;align-items:center;font-size:11.5px;">
                <span style="font-weight:600;">${multi ? t('多段拼接：① → ③', 'Stitch: ① → ③') : t('整段：①', 'Clip: ①')} <span class="tabular" style="font-family:var(--font-mono);font-weight:500;color:var(--sm-text2);">· ${stitchedDur}</span></span>
                <div style="display:flex;gap:5px;">
                  <button type="button" data-proto-toggle="recTimelineMulti" style="height:22px;padding:0 7px;border-radius:5px;background:var(--sm-control);font-size:11px;display:inline-flex;align-items:center;gap:4px;">${sf('scissors', 10.5)} ${t('分割 / 还原', 'Split / Reset')}</button>
                  <span style="height:22px;padding:0 7px;border-radius:5px;background:var(--sm-control);font-size:11px;display:inline-flex;align-items:center;gap:4px;">${sf('eye.slash', 10.5)} ${t('剔除段', 'Exclude')}</span>
                </div>
              </div>
              <div style="height:46px;border-radius:7px;background:var(--sm-control);border:1px solid var(--sm-border-card);padding:3px;position:relative;display:flex;align-items:center;gap:2px;">
                ${!multi ? `
                  <div style="flex:1;height:40px;border-radius:5px;background:var(--sm-accent-soft);border:1.6px solid var(--sm-accent);display:flex;flex-direction:column;align-items:center;justify-content:center;">
                    <span style="font-size:11.5px;font-weight:600;">①</span><span class="tabular" style="font-family:var(--font-mono);font-size:9.5px;color:var(--sm-text2);">12.3s</span>
                  </div>` : `
                  <div style="flex:34;height:40px;border-radius:5px;background:var(--sm-accent-soft);border:1.6px solid var(--sm-accent);display:flex;flex-direction:column;align-items:center;justify-content:center;">
                    <span style="font-size:11.5px;font-weight:600;">①</span><span class="tabular" style="font-family:var(--font-mono);font-size:9.5px;color:var(--sm-text2);">4.2s</span>
                  </div>
                  <div style="flex:31;height:40px;border-radius:5px;background:rgba(128,128,128,0.08);border:1px dashed var(--sm-border-subtle);display:flex;flex-direction:column;align-items:center;justify-content:center;opacity:0.65;">
                    <span style="font-size:11.5px;font-weight:600;text-decoration:line-through;color:var(--sm-text2);">②</span><span class="tabular" style="font-family:var(--font-mono);font-size:9.5px;color:var(--sm-text2);">3.8s</span>
                  </div>
                  <div style="flex:35;height:40px;border-radius:5px;background:var(--sm-control-active);border:1px solid var(--sm-border-strong);display:flex;flex-direction:column;align-items:center;justify-content:center;">
                    <span style="font-size:11.5px;font-weight:600;">③</span><span class="tabular" style="font-family:var(--font-mono);font-size:9.5px;color:var(--sm-text2);">4.3s</span>
                  </div>`}
                <span style="position:absolute;left:${multi ? '34%' : '18%'};top:-3px;display:flex;flex-direction:column;align-items:center;pointer-events:none;"><i style="width:8px;height:6px;border-radius:2px;background:var(--sm-accent-ink);display:block;"></i><i style="width:2px;height:46px;background:var(--sm-accent-ink);display:block;"></i></span>
              </div>
            </div>
          </div>
          <div class="sm-split-divider"></div>
          <div style="flex:1;min-width:0;padding:12px;display:flex;flex-direction:column;gap:10px;background:var(--sm-rec-pane-bg);">
            <div class="sm-toolbar-40">
              <span class="sm-btn-24">${sf('arrow.uturn.backward', 12.2)}</span>
              <span class="sm-btn-24">${sf('camera', 12.2)}</span>
              <span class="sm-btn-24">${sf('pin', 12.2)}</span>
              <span class="sm-vdiv"></span>
              <span class="sm-btn-24">${sf('text.viewfinder', 12.2)}</span>
              <span class="sm-btn-24">${sf('scissors', 12.2)}</span>
              <span class="sm-btn-24">${sf('folder', 12.2)}</span>
              <span class="sm-btn-24" style="color:var(--sm-danger);">${sf('trash', 12.2)}</span>
              <div style="flex:1;"></div>
              <span style="width:28px;height:28px;border-radius:7px;background:var(--sm-accent);color:var(--sm-accent-fg);display:inline-flex;align-items:center;justify-content:center;">${sf('sparkles', 12.5)}</span>
            </div>
            <div class="sm-card-10" style="padding:11px 14px;display:flex;flex-direction:column;gap:8px;font-size:12px;">
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <strong style="font-size:12.6px;font-weight:600;">${isGIF ? t('GIF 参数', 'GIF Settings') : t('视频参数', 'Video Settings')}</strong>
                <span style="font-family:var(--font-mono);font-size:10.8px;color:var(--sm-text2);">${isGIF ? t('原生无损调色板', 'Native Palette') : t('GPU 硬件加速编码', 'GPU HW Encoder')}</span>
              </div>
              ${isGIF ? `
                <div style="display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text2);">${t('输出帧率', 'Frame Rate')}</span><div class="sm-seg-clean">${[10, 15, 24, 30].map((f) => `<button type="button" data-proto-set="recGifFps:${f}" class="sm-seg-btn ${protoState.recGifFps === f ? 'is-active' : ''}">${f} fps</button>`).join('')}</div></div>
                <div style="display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text2);">${t('画面缩放', 'Scale')}</span><div class="sm-seg-clean">${[100, 75, 50].map((s) => `<button type="button" data-proto-set="recGifScale:${s}" class="sm-seg-btn ${protoState.recGifScale === s ? 'is-active' : ''}">${s}%</button>`).join('')}</div></div>
                <div style="display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text2);">${t('去重静止帧', 'Deduplicate Static')}</span><span class="sm-switch is-on"><span class="sm-switch-thumb"></span></span></div>` : `
                <div style="display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text2);">${t('容器编码', 'Format')}</span><div class="sm-seg-clean"><button type="button" data-proto-set="recVideoFormat:mp4_h264" class="sm-seg-btn ${vidFmt === 'mp4_h264' ? 'is-active' : ''}">MP4 H.264</button><button type="button" data-proto-set="recVideoFormat:mp4_hevc" class="sm-seg-btn ${vidFmt === 'mp4_hevc' ? 'is-active' : ''}">HEVC</button><button type="button" data-proto-set="recVideoFormat:mov" class="sm-seg-btn ${vidFmt === 'mov' ? 'is-active' : ''}">MOV</button></div></div>
                <div style="display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text2);">${t('输出帧率', 'Frame Rate')}</span><div class="sm-seg-clean"><button type="button" data-proto-set="recVideoFps:60" class="sm-seg-btn ${protoState.recVideoFps === 60 ? 'is-active' : ''}">60 fps</button><button type="button" data-proto-set="recVideoFps:30" class="sm-seg-btn ${protoState.recVideoFps === 30 ? 'is-active' : ''}">30 fps</button></div></div>
                <div style="display:flex;justify-content:space-between;align-items:center;"><span style="color:var(--sm-text2);">${t('保留系统内录 / 麦克风音轨', 'Include System & Mic Audio')}</span><span class="sm-switch is-on"><span class="sm-switch-thumb"></span></span></div>`}
            </div>
            <div class="sm-card-10" style="padding:11px 14px;display:flex;flex-direction:column;gap:8px;font-size:12px;">
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <strong style="font-size:12.6px;font-weight:600;">${t('画面美化与底框', 'Beautify Backdrop')}</strong>
                <span style="font-size:10.8px;color:var(--sm-text2);">${t('点击切换实时预览', 'Click to preview')}</span>
              </div>
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <span style="color:var(--sm-text2);">${t('背景底框', 'Backdrop')}</span>
                <div style="display:flex;gap:6px;">
                  ${swatchBtn('none', '<span style="width:28px;height:22px;border-radius:5.5px;background:#fff;position:relative;overflow:hidden;border:0.8px solid var(--sm-border-card);display:block;"><i style="position:absolute;inset:0;background:linear-gradient(-35deg,transparent 48%,rgba(0,0,0,0.16) 49%,rgba(0,0,0,0.16) 51%,transparent 52%);"></i></span>')}
                  ${swatchBtn('pure', '<span style="width:28px;height:22px;border-radius:5.5px;background:linear-gradient(135deg,#F3F4F6,#E5E7EB);border:0.8px solid var(--sm-border-card);display:block;"></span>')}
                  ${swatchBtn('obsidian', '<span style="width:28px;height:22px;border-radius:5.5px;background:linear-gradient(135deg,#27272A,#111827);border:0.8px solid var(--sm-border-card);display:block;"></span>')}
                  ${swatchBtn('apricot', '<span style="width:28px;height:22px;border-radius:5.5px;background:linear-gradient(135deg,#FFF4EB,#FDE0CC);border:0.8px solid var(--sm-border-card);display:block;"></span>')}
                </div>
              </div>
              <div style="display:flex;justify-content:space-between;align-items:center;">
                <span style="color:var(--sm-text2);">${t('点击波纹 / 快捷键气泡', 'Ripple / Keystroke HUD')}</span>
                <div style="display:flex;gap:6px;">
                  <span style="height:23px;padding:0 9px;border-radius:6px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);font-size:10.8px;font-weight:600;display:inline-flex;align-items:center;">${t('波纹 已录', 'Ripple On')}</span>
                  <span style="height:23px;padding:0 9px;border-radius:6px;background:var(--sm-accent-soft);color:var(--sm-accent-ink);font-size:10.8px;font-weight:600;display:inline-flex;align-items:center;">${t('按键 已录', 'Keys On')}</span>
                </div>
              </div>
            </div>
            <div class="sm-card-10" style="padding:10px 12px;display:flex;flex-direction:column;gap:8px;margin-top:auto;">
              <div style="padding:9px 12px;border-radius:8px;background:var(--sm-control);display:flex;justify-content:space-between;align-items:baseline;">
                <span style="font-size:11.6px;color:var(--sm-text2);">${t('实时预估体积', 'Estimated Size')}</span>
                <strong class="tabular" style="font-family:var(--font-mono);font-size:16px;font-weight:700;">${estMB} MB</strong>
              </div>
              <div style="display:grid;grid-template-columns:1fr 1fr;gap:8px;">
                <span class="sm-secondary-btn" style="height:34px;font-size:11.8px;font-weight:600;">${customIcon('copy_squares', 13)} ${isGIF ? t('复制 GIF', 'Copy GIF') : t('复制 ' + fmtMeta.ext, 'Copy ' + fmtMeta.ext)}</span>
                <span class="sm-primary-btn" style="height:34px;font-size:12px;">${sf('arrow.down.to.line', 11.5)} ${isGIF ? t('导出 GIF 文件', 'Export GIF') : t('导出 ' + fmtMeta.label, 'Export ' + fmtMeta.label)}</span>
              </div>
            </div>
          </div>
        </div>
      </div>`;

    return wrapScale(1120, 664, studioHtml);
  }

  function renderByKey(key, opts) {
    if (key === 'menubar') return renderMenuBarProto(opts);
    if (key === 'split') return renderSplitProto();
    if (key === 'active-ai') return renderActiveAIProto();
    if (key === 'clipboard') return renderClipboardProto();
    if (key === 'capture') return renderCaptureProto();
    if (key === 'scroll') return renderScrollProto();
    if (key === 'recorder') return renderRecorderProto();
    return renderSplitProto();
  }

  function getSubTabs(key) {
    if (key === 'menubar') {
      return [
        { label: t('常规控制中心', 'Normal'), active: protoState.menuMode === 'normal', set: 'menuMode:normal' },
        { label: t('录屏中 + 穿透贴图态', 'Recording + Pass-Through'), active: protoState.menuMode === 'recording', set: 'menuMode:recording' }
      ];
    }
    if (key === 'split') {
      return [
        { label: t('AI 问答 + MCP 审批', 'AI Chat + MCP'), active: protoState.splitTab === 'ai' && protoState.splitAIView === 'chat', set: 'splitTab:ai,splitAIView:chat' },
        { label: t('思考 / 代码表 / 语音排队', 'Thinking & Voice Queue'), active: protoState.splitTab === 'ai' && protoState.splitAIView === 'rich', set: 'splitTab:ai,splitAIView:rich' },
        { label: t('翻译对照模式', 'Split Translate'), active: protoState.splitTab === 'translate', set: 'splitTab:translate' }
      ];
    }
    if (key === 'active-ai') {
      return [
        { label: t('实时问答展开态', 'Active Chat'), active: protoState.activeAIMode === 'chat', set: 'activeAIMode:chat' },
        { label: t('快捷指令初始态', 'Quick Prompts'), active: protoState.activeAIMode === 'empty', set: 'activeAIMode:empty' }
      ];
    }
    if (key === 'clipboard') {
      return [
        { label: t('双栏预览 (960px)', 'Split View (960px)'), active: protoState.clipMode === 'split', set: 'clipMode:split' },
        { label: t('单栏紧凑 (480px)', 'Compact (480px)'), active: protoState.clipMode === 'compact', set: 'clipMode:compact' }
      ];
    }
    if (key === 'capture') {
      return [
        { label: t('20 键双层标注 + 放大镜', '20-Btn Markup + Loupe'), active: protoState.captureView === 'markup', set: 'captureView:markup' },
        { label: t('微光桌面贴图 + 右键菜单', 'Luminous Pin + Context Menu'), active: protoState.captureView === 'pin', set: 'captureView:pin' }
      ];
    }
    if (key === 'scroll') {
      return [
        { label: t('图像编辑工作台', 'Image Editor'), active: protoState.scrollStage === 'studio_edit', set: 'scrollStage:studio_edit' },
        { label: t('图像智能分割', 'Smart Splitter'), active: protoState.scrollStage === 'studio_split', set: 'scrollStage:studio_split' },
        { label: t('实时滚动拼接 HUD', 'Live Scroll HUD'), active: protoState.scrollStage === 'capturing', set: 'scrollStage:capturing' }
      ];
    }
    if (key === 'recorder') {
      return [
        { label: t('多段剪辑与视频导出', 'Video Studio'), active: protoState.recStage === 'studio_video', set: 'recStage:studio_video' },
        { label: t('GIF 动图导出', 'GIF Export'), active: protoState.recStage === 'studio_gif', set: 'recStage:studio_gif' },
        { label: t('录制中不入画 HUD', 'Active HUD'), active: protoState.recStage === 'active', set: 'recStage:active' },
        { label: t('8 比例录前选区', '8-Preset Setup'), active: protoState.recStage === 'setup', set: 'recStage:setup' }
      ];
    }
    return [];
  }

  function applyStatePatch(expr) {
    if (!expr) return;
    expr.split(',').forEach((part) => {
      const idx = part.indexOf(':');
      if (idx === -1) return;
      const k = part.slice(0, idx).trim();
      const raw = part.slice(idx + 1).trim();
      if (raw === 'true') protoState[k] = true;
      else if (raw === 'false') protoState[k] = false;
      else if (/^\d+$/.test(raw)) protoState[k] = Number(raw);
      else protoState[k] = raw;
    });
  }

  function fitAllStages(root) {
    const scope = root || document;
    scope.querySelectorAll('.proto-scale-slot').forEach((slot) => {
      const inner = slot.querySelector('.proto-scale-inner');
      const host = slot.parentElement;
      if (!inner || !host) return;
      const nativeW = Number(slot.getAttribute('data-native-w')) || inner.offsetWidth || 800;
      const nativeH = Number(slot.getAttribute('data-native-h')) || inner.offsetHeight || 500;
      const style = window.getComputedStyle(host);
      const padX = (parseFloat(style.paddingLeft) || 0) + (parseFloat(style.paddingRight) || 0);
      const availW = Math.max(240, host.clientWidth - padX);
      const scale = Math.min(1, availW / nativeW);
      inner.style.width = nativeW + 'px';
      inner.style.transform = `scale(${scale.toFixed(4)})`;
      slot.style.width = Math.round(nativeW * scale) + 'px';
      slot.style.height = Math.round(nativeH * scale) + 'px';
    });
  }

  /* ========================================================================
     Full-Screen Prototype Inspection Modal
     ======================================================================== */
  let activeModalKey = null;
  let activeModalTitle = '';

  function ensureProtoModal() {
    let modal = document.getElementById('proto-inspect-modal');
    if (modal) return modal;
    modal = document.createElement('div');
    modal.id = 'proto-inspect-modal';
    modal.className = 'proto-modal';
    modal.setAttribute('role', 'dialog');
    modal.setAttribute('aria-modal', 'true');
    modal.innerHTML = '<div class="proto-modal-panel" id="proto-modal-panel"></div>';
    modal.addEventListener('click', (e) => {
      if (e.target === modal) closeProtoModal();
    });
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape' && activeModalKey) closeProtoModal();
    });
    document.body.appendChild(modal);
    return modal;
  }

  function renderProtoModal() {
    if (!activeModalKey) return;
    const modal = ensureProtoModal();
    const panel = document.getElementById('proto-modal-panel');
    if (!panel) return;
    const site = getSiteState();
    const tabs = getSubTabs(activeModalKey);

    panel.innerHTML = `
      <div class="proto-modal-head">
        <div class="proto-modal-title-group">
          <strong>${activeModalTitle}</strong>
          <div class="proto-subtabs">
            ${tabs.map((tb) => `<button type="button" class="proto-subtab ${tb.active ? 'is-active' : ''}" data-proto-set="${tb.set}">${tb.label}</button>`).join('')}
          </div>
        </div>
        <div class="proto-modal-controls">
          <div class="proto-theme-dots" aria-label="${t('切换 6 套主题', 'Switch 6 Themes')}">
            ${THEME_SPECS.map((th) => `
              <button type="button" class="proto-theme-dot-btn ${th.id === site.theme ? 'is-active' : ''}" data-pick-site-theme="${th.id}" title="${t(th.zh, th.en)}" aria-label="${t(th.zh, th.en)}">
                <span style="background:${th.dot};"></span>
              </button>`).join('')}
          </div>
          <button type="button" class="proto-modal-close" id="proto-modal-close" aria-label="${t('关闭放大预览', 'Close Preview')}">
            ${sf('xmark', 12) || '✕'}
          </button>
        </div>
      </div>
      <div class="proto-modal-stage proto-stage">
        ${renderByKey(activeModalKey)}
      </div>
    `;

    bindInteractive(panel, () => {
      renderProtoModal();
      if (typeof window.__smRerenderHomeProtos === 'function') window.__smRerenderHomeProtos();
    });
    const closeBtn = document.getElementById('proto-modal-close');
    if (closeBtn) closeBtn.addEventListener('click', closeProtoModal);

    modal.classList.add('is-open');
    document.body.style.overflow = 'hidden';
    requestAnimationFrame(() => fitAllStages(panel));
  }

  function openProtoModal(key, title) {
    activeModalKey = key;
    activeModalTitle = title || 'ScreenMind';
    renderProtoModal();
  }

  function closeProtoModal() {
    activeModalKey = null;
    const modal = document.getElementById('proto-inspect-modal');
    if (modal) modal.classList.remove('is-open');
    document.body.style.overflow = '';
  }

  function bindInteractive(root, onUpdate) {
    root.querySelectorAll('[data-proto-set]').forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        applyStatePatch(btn.getAttribute('data-proto-set'));
        if (onUpdate) onUpdate();
      });
    });
    root.querySelectorAll('[data-proto-toggle]').forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        const k = btn.getAttribute('data-proto-toggle');
        protoState[k] = !protoState[k];
        if (onUpdate) onUpdate();
      });
    });
    root.querySelectorAll('[data-pick-site-theme]').forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        const id = btn.getAttribute('data-pick-site-theme');
        if (window.ScreenMindSite && window.ScreenMindSite.setTheme) {
          window.ScreenMindSite.setTheme(id);
        }
      });
    });
    root.querySelectorAll('[data-pick-site-logo]').forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        const id = btn.getAttribute('data-pick-site-logo');
        if (window.ScreenMindSite && window.ScreenMindSite.setLogo) {
          window.ScreenMindSite.setLogo(id);
        }
      });
    });
    root.querySelectorAll('[data-open-proto-modal]').forEach((btn) => {
      btn.addEventListener('click', (e) => {
        e.stopPropagation();
        openProtoModal(
          btn.getAttribute('data-open-proto-modal'),
          btn.getAttribute('data-proto-title') || ''
        );
      });
    });
  }

  let resizeTimer = null;
  window.addEventListener('resize', () => {
    clearTimeout(resizeTimer);
    resizeTimer = setTimeout(() => fitAllStages(document), 40);
  });

  window.ScreenMindProtos = {
    THEME_SPECS,
    state: protoState,
    sf,
    customIcon,
    renderAppIconSVG,
    renderMenuBarTemplateSVG,
    renderThemePreviewMini,
    renderByKey,
    getSubTabs,
    fitAllStages,
    bindInteractive,
    openProtoModal,
    refreshModal: renderProtoModal
  };
})();
