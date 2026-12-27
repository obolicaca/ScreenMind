(function () {
  'use strict';

  const OUTER_FLAME_64 = 'M33.4 9.5 C33.4 9.5 48.2 21.8 49.4 35.6 C50.3 46.2 42.6 54.6 32.0 54.6 C21.4 54.6 14.2 46.8 14.2 37.0 C14.2 30.8 16.9 25.0 20.5 21.1 C21.0 24.4 22.3 26.8 24.1 28.0 C23.6 20.2 27.6 13.8 33.4 9.5 Z';
  const INNER_FLAME_64 = 'M32.6 25.2 C32.6 25.2 42.4 33.4 42.8 41.6 C43.1 47.9 38.4 52.2 32.1 52.2 C25.8 52.2 21.6 48.0 21.6 42.0 C21.6 35.8 26.8 29.8 32.6 25.2 Z';
  const S_WISP_64 = 'M36.6 23.4 C30.8 25.6 28.2 29.2 30.8 32.8 C33.4 36.2 40.2 37.2 39.8 43.2 C39.4 47.8 33.8 50.8 26.8 49.4 C31.2 47.8 33.8 45.4 33.6 42.4 C33.4 39.2 26.6 37.8 24.8 33.6 C23.0 29.2 28.2 23.6 36.6 23.4 Z';

  const THEMES = [
    {
      id: 'citrus_frost', zh: '柑橘冰霜', en: 'Citrus Frost', dot: '#ea580c',
      iconBg: ['#FFFFFF', '#FFFDFB', '#FFF5EE'], flameOuter: ['#FF7B29', '#FF4D14', '#E02805'],
      flameInner: ['#FFBE7B', '#FF8E47'], frameStroke: '#FF5A1F', rim: 'rgba(234,88,12,0.16)', rimW: 1.3, isDarkIcon: false
    },
    {
      id: 'apple_monochrome', zh: '苹果黑白灰', en: 'Monochrome', dot: '#1d1d1f',
      iconBg: ['#FFFFFF', '#FAFAFC', '#F1F2F6'], flameOuter: ['#3A3B42', '#1F2024', '#0E0F12'],
      flameInner: ['#B8BCC6', '#7A7F8C'], frameStroke: '#1D1D1F', rim: 'rgba(29,29,31,0.14)', rimW: 1.3, isDarkIcon: false
    },
    {
      id: 'mist_frosted', zh: '云雾亮玻璃', en: 'Mist Frosted', dot: '#0a84ff',
      iconBg: ['#FFFFFF', '#F5FAFF', '#E6F2FF'], flameOuter: ['#47AEFF', '#0A84FF', '#0056CC'],
      flameInner: ['#C2E6FF', '#73C2FF'], frameStroke: '#0A84FF', rim: 'rgba(10,132,255,0.18)', rimW: 1.3, isDarkIcon: false
    },
    {
      id: 'liquid_crystal', zh: '液态冰晶玻璃', en: 'Liquid Crystal', dot: '#38bdf8',
      iconBg: ['#6B8D87', '#334E53', '#192B32'], flameOuter: ['#67E8F9', '#0EA5E9', '#0369A1'],
      flameInner: ['#BAE6FD', '#38BDF8'], frameStroke: '#E0F2FE', rim: 'none', rimW: 0, isDarkIcon: true
    },
    {
      id: 'obsidian_smoked', zh: '深邃烟熏玻璃', en: 'Obsidian Smoked', dot: '#181d27',
      iconBg: ['#222F44', '#121A27', '#090D15'], flameOuter: ['#60D5FA', '#0EA5E9', '#0369A1'],
      flameInner: ['#BAE6FD', '#38BDF8'], frameStroke: '#7DD3FC', rim: 'rgba(125,211,252,0.32)', rimW: 1.4, isDarkIcon: true
    },
    {
      id: 'sakura_mist', zh: '樱雾粉玻璃', en: 'Sakura Mist', dot: '#e11d74',
      iconBg: ['#FFFFFF', '#FFF6FA', '#FFE6F0'], flameOuter: ['#FB98BE', '#EA5B93', '#C42E68'],
      flameInner: ['#FFE0EC', '#FBA8C8'], frameStroke: '#EA5B93', rim: 'rgba(232,106,152,0.22)', rimW: 1.35, isDarkIcon: false
    }
  ];

  const LOGOS = [
    { id: 's_flow_flame', zh: '灵流 S 焰', en: 'S-Flow Flame' },
    { id: 'capture_flame', zh: '取景灵焰', en: 'Capture Flame' }
  ];

  const STORAGE = {
    theme: 'screenmind.site.theme',
    logo: 'screenmind.site.logo',
    lang: 'screenmind.site.lang'
  };

  function loadStored(key, fallback, allowed) {
    try {
      const v = window.localStorage.getItem(key);
      if (v && allowed.includes(v)) return v;
    } catch (_) {}
    return fallback;
  }

  function saveStored(key, val) {
    try {
      window.localStorage.setItem(key, val);
    } catch (_) {}
  }

  const state = {
    theme: loadStored(STORAGE.theme, 'citrus_frost', THEMES.map((t) => t.id)),
    logo: loadStored(STORAGE.logo, 's_flow_flame', LOGOS.map((l) => l.id)),
    lang: loadStored(STORAGE.lang, 'zh', ['zh', 'en'])
  };

  function renderBrandIconSVG(themeId, logoId, uid) {
    const t = THEMES.find((x) => x.id === themeId) || THEMES[0];
    const id = 'sm-' + uid;
    const rim = t.rimW > 0
      ? `<rect x="0.85" y="0.85" width="62.3" height="62.3" rx="14.15" fill="none" stroke="${t.rim}" stroke-width="${t.rimW}"/>`
      : '';
    const mark = logoId === 'capture_flame'
      ? `<g opacity="${t.isDarkIcon ? 0.72 : 0.42}" stroke="${t.frameStroke}" stroke-width="3.6" stroke-linecap="round" stroke-linejoin="round" fill="none">
          <path d="M10.5 23.5 L10.5 15.8 C10.5 12.87 12.87 10.5 15.8 10.5 L23.5 10.5"/>
          <path d="M53.5 40.5 L53.5 48.2 C53.5 51.13 51.13 53.5 48.2 53.5 L40.5 53.5"/>
        </g>
        <g transform="translate(32 32) scale(0.84) translate(-32 -32)">
          <path d="${OUTER_FLAME_64}" fill="url(#${id}-fo)"/>
          <path d="${INNER_FLAME_64}" fill="url(#${id}-fi)"/>
        </g>`
      : `<path d="${OUTER_FLAME_64}" fill="url(#${id}-fo)"/>
         <path d="${INNER_FLAME_64}" fill="url(#${id}-fi)" opacity="0.68"/>
         <path d="${S_WISP_64}" fill="rgba(255,255,255,0.96)"/>`;

    return `
      <svg viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
        <defs>
          <linearGradient id="${id}-bg" gradientUnits="userSpaceOnUse" x1="10" y1="4" x2="54" y2="60">
            <stop offset="0%" stop-color="${t.iconBg[0]}"/>
            <stop offset="55%" stop-color="${t.iconBg[1]}"/>
            <stop offset="100%" stop-color="${t.iconBg[2]}"/>
          </linearGradient>
          <linearGradient id="${id}-fo" gradientUnits="userSpaceOnUse" x1="32" y1="9" x2="32" y2="55">
            <stop offset="0%" stop-color="${t.flameOuter[0]}"/>
            <stop offset="52%" stop-color="${t.flameOuter[1]}"/>
            <stop offset="100%" stop-color="${t.flameOuter[2]}"/>
          </linearGradient>
          <linearGradient id="${id}-fi" gradientUnits="userSpaceOnUse" x1="32" y1="24" x2="32" y2="53">
            <stop offset="0%" stop-color="${t.flameInner[0]}"/>
            <stop offset="100%" stop-color="${t.flameInner[1]}"/>
          </linearGradient>
          <linearGradient id="${id}-sh" gradientUnits="userSpaceOnUse" x1="32" y1="0" x2="32" y2="26">
            <stop offset="0%" stop-color="#FFFFFF" stop-opacity="${t.isDarkIcon ? 0.28 : 0.55}"/>
            <stop offset="100%" stop-color="#FFFFFF" stop-opacity="0"/>
          </linearGradient>
          <clipPath id="${id}-sq"><rect width="64" height="64" rx="15"/></clipPath>
        </defs>
        <g clip-path="url(#${id}-sq)">
          <rect width="64" height="64" fill="url(#${id}-bg)"/>
          <ellipse cx="32" cy="6" rx="34" ry="16" fill="url(#${id}-sh)"/>
          ${mark}
        </g>
        ${rim}
      </svg>`;
  }

  let toastTimer = null;
  function showToast(msg) {
    let el = document.getElementById('site-toast');
    if (!el) {
      el = document.createElement('div');
      el.id = 'site-toast';
      el.className = 'site-toast';
      el.setAttribute('role', 'status');
      document.body.appendChild(el);
    }
    el.textContent = msg;
    el.classList.add('is-visible');
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('is-visible'), 2000);
  }

  function copyText(text, msg) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(
        () => showToast(msg),
        () => fallbackCopy(text, msg)
      );
    } else {
      fallbackCopy(text, msg);
    }
  }

  function fallbackCopy(text, msg) {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    try {
      document.execCommand('copy');
      showToast(msg);
    } catch (_) {}
    document.body.removeChild(ta);
  }

  function ensureLightbox() {
    let lb = document.getElementById('site-lightbox');
    if (lb) return lb;
    lb = document.createElement('div');
    lb.id = 'site-lightbox';
    lb.className = 'lightbox';
    lb.innerHTML = `
      <div class="lightbox-inner">
        <img id="lightbox-img" src="" alt="" />
        <div class="lightbox-caption" id="lightbox-caption"></div>
      </div>
    `;
    lb.addEventListener('click', (e) => {
      if (e.target === lb) lb.classList.remove('is-open');
    });
    document.addEventListener('keydown', (e) => {
      if (e.key === 'Escape') lb.classList.remove('is-open');
    });
    document.body.appendChild(lb);
    return lb;
  }

  function openLightbox(src, caption) {
    const lb = ensureLightbox();
    const img = document.getElementById('lightbox-img');
    const cap = document.getElementById('lightbox-caption');
    if (img) {
      img.src = src;
      img.alt = caption || 'ScreenMind Screenshot';
    }
    if (cap) cap.textContent = caption || '';
    lb.classList.add('is-open');
  }

  const langListeners = [];
  const themeListeners = [];

  function onLangChange(fn) {
    langListeners.push(fn);
  }

  function onThemeChange(fn) {
    themeListeners.push(fn);
  }

  function setTheme(themeId) {
    if (!THEMES.some((t) => t.id === themeId)) return;
    state.theme = themeId;
    saveStored(STORAGE.theme, state.theme);
    applyThemeVisuals();
    themeListeners.forEach((fn) => fn(state.theme, state.logo));
  }

  function setLogo(logoId) {
    if (!LOGOS.some((l) => l.id === logoId)) return;
    state.logo = logoId;
    saveStored(STORAGE.logo, state.logo);
    applyThemeVisuals();
    themeListeners.forEach((fn) => fn(state.theme, state.logo));
  }

  function applyThemeVisuals() {
    document.documentElement.setAttribute('data-theme', state.theme);
    document.documentElement.setAttribute('lang', state.lang === 'zh' ? 'zh-Hans' : 'en');

    const fav = document.getElementById('dynamic-favicon');
    if (fav) {
      fav.href = 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(renderBrandIconSVG(state.theme, state.logo, 'fav'));
    }

    document.querySelectorAll('[data-brand-logo]').forEach((slot, idx) => {
      slot.innerHTML = renderBrandIconSVG(state.theme, state.logo, 'slot' + idx);
    });

    const curTheme = THEMES.find((t) => t.id === state.theme) || THEMES[0];
    const dot = document.getElementById('nav-current-theme-dot');
    if (dot) dot.style.background = curTheme.dot;

    renderThemePopover();
  }

  function renderThemePopover() {
    const pop = document.getElementById('theme-popover');
    if (!pop) return;
    const isZH = state.lang === 'zh';
    pop.innerHTML = `
      <div class="popover-label">${isZH ? '6 套原生内置主题（实时联动全站与原型）' : '6 Built-in Themes (Live Sync)'}</div>
      <div class="popover-theme-grid">
        ${THEMES.map(
          (t) => `
          <button type="button" class="popover-theme-btn ${t.id === state.theme ? 'is-active' : ''}" data-pick-theme="${t.id}">
            <span class="nav-theme-dot" style="background:${t.dot};"></span>
            <span>${isZH ? t.zh : t.en}</span>
          </button>
        `
        ).join('')}
      </div>
      <div class="popover-label">${isZH ? '2 套灵焰 Logo' : '2 Brand Logos'}</div>
      <div class="popover-logo-row">
        ${LOGOS.map(
          (l) => `
          <button type="button" class="popover-logo-btn ${l.id === state.logo ? 'is-active' : ''}" data-pick-logo="${l.id}">
            ${renderBrandIconSVG(state.theme, l.id, 'pop-' + l.id)}
            <span>${isZH ? l.zh : l.en}</span>
          </button>
        `
        ).join('')}
      </div>
    `;

    pop.querySelectorAll('[data-pick-theme]').forEach((btn) => {
      btn.addEventListener('click', () => setTheme(btn.getAttribute('data-pick-theme')));
    });

    pop.querySelectorAll('[data-pick-logo]').forEach((btn) => {
      btn.addEventListener('click', () => setLogo(btn.getAttribute('data-pick-logo')));
    });
  }

  function mountShell(activePage) {
    const isZH = state.lang === 'zh';
    const header = document.getElementById('site-header-mount');
    if (header) {
      header.innerHTML = `
        <header class="site-header">
          <div class="container nav-inner">
            <div class="nav-left">
              <a href="./index.html" class="brand-link">
                <span class="brand-icon-slot" data-brand-logo></span>
                <span>ScreenMind</span>
              </a>
              <nav class="nav-links" aria-label="${isZH ? '主导航' : 'Primary Navigation'}">
                <a href="./index.html" class="nav-link ${activePage === 'home' ? 'is-active' : ''}">${isZH ? '首页' : 'Home'}</a>
                <a href="./index.html#themes-showcase" class="nav-link">${isZH ? '6 套主题' : 'Themes'}</a>
                <a href="./index.html#modules" class="nav-link">${isZH ? '核心功能' : 'Features'}</a>
                <a href="./docs.html" class="nav-link ${activePage === 'docs' ? 'is-active' : ''}">${isZH ? '文档' : 'Docs'}</a>
                <a href="./changelog.html" class="nav-link ${activePage === 'changelog' ? 'is-active' : ''}">${isZH ? '更新日志' : 'Changelog'}</a>
                <a href="https://github.com/obolicaca/ScreenMind" target="_blank" rel="noopener noreferrer" class="nav-link">GitHub</a>
              </nav>
            </div>
            <div class="nav-right">
              <button type="button" id="theme-popover-toggle" class="nav-icon-btn" aria-haspopup="true" aria-expanded="false" aria-label="${isZH ? '切换主题与 Logo' : 'Switch Theme & Logo'}">
                <span class="nav-theme-dot" id="nav-current-theme-dot"></span>
                <span>${isZH ? '6 套主题' : 'Themes'}</span>
              </button>
              <button type="button" id="lang-toggle-btn" class="nav-icon-btn" aria-label="${isZH ? '切换语言' : 'Switch Language'}">
                <span>${isZH ? '中 / EN' : 'EN / 中文'}</span>
              </button>
              <a href="./index.html#download" class="nav-cta-btn">${isZH ? '下载客户端' : 'Download'}</a>
              <button type="button" id="mobile-menu-btn" class="mobile-menu-btn" aria-label="${isZH ? '展开菜单' : 'Open Menu'}">
                <svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round">
                  <path d="M2.5 4.5h11M2.5 8h11M2.5 11.5h11"/>
                </svg>
              </button>
              <div class="theme-popover" id="theme-popover" role="dialog" aria-label="${isZH ? '外观主题切换' : 'Theme Switcher'}"></div>
            </div>
          </div>
        </header>
        <div class="mobile-drawer" id="mobile-drawer">
          <a href="./index.html" class="nav-link ${activePage === 'home' ? 'is-active' : ''}">${isZH ? '首页' : 'Home'}</a>
          <a href="./index.html#themes-showcase" class="nav-link">${isZH ? '6 套主题' : 'Themes'}</a>
          <a href="./index.html#modules" class="nav-link">${isZH ? '核心功能' : 'Features'}</a>
          <a href="./docs.html" class="nav-link ${activePage === 'docs' ? 'is-active' : ''}">${isZH ? '文档' : 'Docs'}</a>
          <a href="./changelog.html" class="nav-link ${activePage === 'changelog' ? 'is-active' : ''}">${isZH ? '更新日志' : 'Changelog'}</a>
          <a href="./index.html#download" class="nav-link">${isZH ? '下载 macOS / Windows 版' : 'Download macOS & Windows'}</a>
        </div>
      `;
    }

    const footer = document.getElementById('site-footer-mount');
    if (footer) {
      footer.innerHTML = `
        <footer class="site-footer">
          <div class="container footer-inner">
            <div style="display:flex;align-items:center;gap:10px;">
              <span class="brand-icon-slot" style="width:22px;height:22px;border-radius:6px;" data-brand-logo></span>
              <span>${
                isZH
                  ? 'ScreenMind · macOS 原生 Swift 6 & Windows 11 原生 Rust 跨平台 AI 效率套件'
                  : 'ScreenMind · Native macOS (Swift 6) & Windows 11 (Rust + Tauri 2) AI Efficiency Suite'
              }</span>
            </div>
            <div class="footer-links">
              <a href="./index.html">${isZH ? '首页' : 'Home'}</a>
              <a href="./docs.html">${isZH ? '产品文档' : 'Docs'}</a>
              <a href="./changelog.html">${isZH ? '更新日志' : 'Changelog'}</a>
              <a href="https://github.com/obolicaca/ScreenMind" target="_blank" rel="noopener noreferrer">GitHub</a>
            </div>
          </div>
        </footer>
      `;
    }

    const popToggle = document.getElementById('theme-popover-toggle');
    const pop = document.getElementById('theme-popover');
    if (popToggle && pop) {
      popToggle.addEventListener('click', (e) => {
        e.stopPropagation();
        const open = pop.classList.toggle('is-open');
        popToggle.setAttribute('aria-expanded', open ? 'true' : 'false');
      });
      pop.addEventListener('click', (e) => e.stopPropagation());
    }

    const langBtn = document.getElementById('lang-toggle-btn');
    if (langBtn) {
      langBtn.addEventListener('click', () => {
        state.lang = state.lang === 'zh' ? 'en' : 'zh';
        saveStored(STORAGE.lang, state.lang);
        mountShell(activePage);
        langListeners.forEach((fn) => fn(state.lang));
      });
    }

    const mobBtn = document.getElementById('mobile-menu-btn');
    const drawer = document.getElementById('mobile-drawer');
    if (mobBtn && drawer) {
      mobBtn.addEventListener('click', () => drawer.classList.toggle('is-open'));
    }

    applyThemeVisuals();
  }

  document.addEventListener('click', () => {
    const pop = document.getElementById('theme-popover');
    const popToggle = document.getElementById('theme-popover-toggle');
    if (pop) pop.classList.remove('is-open');
    if (popToggle) popToggle.setAttribute('aria-expanded', 'false');
  });

  window.ScreenMindSite = {
    state,
    THEMES,
    LOGOS,
    mountShell,
    setTheme,
    setLogo,
    onLangChange,
    onThemeChange,
    openLightbox,
    showToast,
    copyText,
    renderBrandIconSVG
  };
})();
