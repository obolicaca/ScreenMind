(function () {
  'use strict';

  const THEMES = [
    { id: 'citrus_frost', zh: '柑橘冰霜', en: 'Citrus Frost', dot: '#ea580c', iconBg: ['#fff3e0', '#ffe0b2'], iconRim: '#f4c790', flame: ['#f97316', '#ea580c'], stroke: '#ffffff' },
    { id: 'apple_monochrome', zh: '苹果黑白灰', en: 'Monochrome', dot: '#1d1d1f', iconBg: ['#ffffff', '#ededf0'], iconRim: '#d4d4d8', flame: ['#2c2c2e', '#141416'], stroke: '#ffffff' },
    { id: 'mist_frosted', zh: '云雾亮玻璃', en: 'Mist Frosted', dot: '#0a84ff', iconBg: ['#f4f8fb', '#dde8f2'], iconRim: '#bfd4e8', flame: ['#38bdf8', '#0a84ff'], stroke: '#ffffff' },
    { id: 'liquid_crystal', zh: '液态冰晶玻璃', en: 'Liquid Crystal', dot: '#38bdf8', iconBg: ['#2f4750', '#1d2f36'], iconRim: 'none', flame: ['#7dd3fc', '#0ea5e9'], stroke: '#ffffff' },
    { id: 'obsidian_smoked', zh: '深邃烟熏玻璃', en: 'Obsidian Smoked', dot: '#181d27', iconBg: ['#232833', '#13161d'], iconRim: '#3a4252', flame: ['#7dd3fc', '#38bdf8'], stroke: '#0c131d' },
    { id: 'sakura_mist', zh: '樱雾粉玻璃', en: 'Sakura Mist', dot: '#e11d74', iconBg: ['#fff1f6', '#fcdce8'], iconRim: '#f3bad0', flame: ['#f472b6', '#e11d74'], stroke: '#ffffff' }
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
    const bgId = 'sm-bg-' + uid;
    const flId = 'sm-fl-' + uid;
    const rim = t.iconRim === 'none' ? '' : `<rect x="1" y="1" width="62" height="62" rx="15" fill="none" stroke="${t.iconRim}" stroke-width="1.6"/>`;

    if (logoId === 'capture_flame') {
      return `
        <svg viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
          <defs>
            <linearGradient id="${bgId}" x1="0" y1="0" x2="0" y2="1">
              <stop offset="0%" stop-color="${t.iconBg[0]}"/>
              <stop offset="100%" stop-color="${t.iconBg[1]}"/>
            </linearGradient>
            <linearGradient id="${flId}" x1="0.2" y1="0" x2="0.8" y2="1">
              <stop offset="0%" stop-color="${t.flame[0]}"/>
              <stop offset="100%" stop-color="${t.flame[1]}"/>
            </linearGradient>
          </defs>
          <rect width="64" height="64" rx="16" fill="url(#${bgId})"/>
          ${rim}
          <path d="M13 24V15.5C13 14.1 14.1 13 15.5 13H24M51 40V48.5C51 49.9 49.9 51 48.5 51H40" fill="none" stroke="${t.flame[1]}" stroke-width="3" stroke-linecap="round" opacity="0.55"/>
          <path d="M33.2 14.8C33.2 14.8 45.8 25.4 45.8 36.4C45.8 44.3 39.7 50.2 32 50.2C24.3 50.2 18.2 44.3 18.2 36.4C18.2 31.1 21 26.6 24.4 23.4C24.1 26.9 25.6 29.2 27.6 30.2C27.2 24.2 30.2 18.4 33.2 14.8Z" fill="url(#${flId})"/>
          <path d="M32.4 30.6C35.8 33.8 37.6 37.2 37.6 40.6C37.6 43.9 35.1 46.2 32 46.2C28.9 46.2 26.5 43.9 26.5 40.7C26.5 37.7 28.6 34.4 32.4 30.6Z" fill="${t.stroke}" opacity="0.82"/>
        </svg>`;
    }

    return `
      <svg viewBox="0 0 64 64" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
        <defs>
          <linearGradient id="${bgId}" x1="0" y1="0" x2="0" y2="1">
            <stop offset="0%" stop-color="${t.iconBg[0]}"/>
            <stop offset="100%" stop-color="${t.iconBg[1]}"/>
          </linearGradient>
          <linearGradient id="${flId}" x1="0.2" y1="0" x2="0.8" y2="1">
            <stop offset="0%" stop-color="${t.flame[0]}"/>
            <stop offset="100%" stop-color="${t.flame[1]}"/>
          </linearGradient>
        </defs>
        <rect width="64" height="64" rx="16" fill="url(#${bgId})"/>
        ${rim}
        <path d="M33.6 11.8C33.6 11.8 48 24.2 48 37C48 46.1 40.9 52.8 32 52.8C23.1 52.8 16 46.1 16 37C16 30.9 19.3 25.7 23.2 22.1C22.8 26.1 24.5 28.7 26.8 29.9C26.4 22.8 29.8 16 33.6 11.8Z" fill="url(#${flId})"/>
        <path d="M36.5 26.8C33.2 24.6 28.1 26.1 27.6 29.9C27.1 33.5 31.6 34.4 34.8 36.1C37.9 37.8 38.4 42.3 34.6 44.5C31.5 46.3 27.5 45.4 25.6 43.2" fill="none" stroke="${t.stroke}" stroke-width="3.6" stroke-linecap="round"/>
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
      <div class="popover-label">${isZH ? '6 套原生内置主题' : '6 Built-in Native Themes'}</div>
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
      <div class="popover-label">${isZH ? '2 套应用 Logo' : '2 Brand Logos'}</div>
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
      btn.addEventListener('click', () => {
        state.theme = btn.getAttribute('data-pick-theme');
        saveStored(STORAGE.theme, state.theme);
        applyThemeVisuals();
      });
    });

    pop.querySelectorAll('[data-pick-logo]').forEach((btn) => {
      btn.addEventListener('click', () => {
        state.logo = btn.getAttribute('data-pick-logo');
        saveStored(STORAGE.logo, state.logo);
        applyThemeVisuals();
      });
    });
  }

  const listeners = [];
  function onLangChange(fn) {
    listeners.push(fn);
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
                <a href="./docs.html" class="nav-link ${activePage === 'docs' ? 'is-active' : ''}">${isZH ? '文档' : 'Docs'}</a>
                <a href="./changelog.html" class="nav-link ${activePage === 'changelog' ? 'is-active' : ''}">${isZH ? '更新日志' : 'Changelog'}</a>
                <a href="https://github.com/obolicaca/ScreenMind" target="_blank" rel="noopener noreferrer" class="nav-link">GitHub</a>
              </nav>
            </div>
            <div class="nav-right">
              <button type="button" id="theme-popover-toggle" class="nav-icon-btn" aria-haspopup="true" aria-expanded="false" aria-label="${isZH ? '切换主题与 Logo' : 'Switch Theme & Logo'}">
                <span class="nav-theme-dot" id="nav-current-theme-dot"></span>
                <span>${isZH ? '外观' : 'Theme'}</span>
              </button>
              <button type="button" id="lang-toggle-btn" class="nav-icon-btn" aria-label="${isZH ? '切换语言' : 'Switch Language'}">
                <span>${isZH ? '简体 / EN' : 'EN / 中文'}</span>
              </button>
              <a href="./index.html#download" class="nav-cta-btn">${isZH ? '下载 macOS 版' : 'Download'}</a>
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
          <a href="./docs.html" class="nav-link ${activePage === 'docs' ? 'is-active' : ''}">${isZH ? '文档' : 'Docs'}</a>
          <a href="./changelog.html" class="nav-link ${activePage === 'changelog' ? 'is-active' : ''}">${isZH ? '更新日志' : 'Changelog'}</a>
          <a href="./index.html#download" class="nav-link">${isZH ? '下载 macOS 版' : 'Download for macOS'}</a>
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
                  ? 'ScreenMind · macOS 14+ 原生菜单栏 AI 效率套件（纯 Swift 6 + SwiftUI + AppKit）'
                  : 'ScreenMind · Native macOS 14+ Menu Bar AI Efficiency Suite (Pure Swift 6 + SwiftUI + AppKit)'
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
        listeners.forEach((fn) => fn(state.lang));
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
    onLangChange,
    openLightbox,
    showToast,
    copyText,
    renderBrandIconSVG
  };
})();
