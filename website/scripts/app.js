(function () {
  'use strict';

  const DATA = window.ScreenMindSiteData;
  const PREVIEWS = window.ScreenMindSitePreviews;

  const STORAGE_KEYS = {
    theme: 'screenmind.site.theme',
    logo: 'screenmind.site.logo',
    lang: 'screenmind.site.lang'
  };

  const state = {
    theme: loadStored(STORAGE_KEYS.theme, 'mist_frosted', DATA.THEMES.map((t) => t.id)),
    logo: loadStored(STORAGE_KEYS.logo, 's_flow_flame', DATA.LOGOS.map((l) => l.id)),
    lang: loadStored(STORAGE_KEYS.lang, 'zh', ['zh', 'en']),
    heroTab: 'split',
    wallpaper: 'alpine',
    shortcutCat: 'all',
    shortcutQuery: '',
    openFaqIdx: 0
  };

  let toastTimer = null;

  function loadStored(key, fallback, allowed) {
    try {
      const val = window.localStorage.getItem(key);
      if (val && allowed.includes(val)) return val;
    } catch (_) {}
    return fallback;
  }

  function saveStored(key, value) {
    try {
      window.localStorage.setItem(key, value);
    } catch (_) {}
  }

  function showToast(message) {
    const el = document.getElementById('site-toast');
    if (!el) return;
    el.textContent = message;
    el.classList.add('is-visible');
    if (toastTimer) clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('is-visible'), 2000);
  }

  function copyText(text, toastMsg) {
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(
        () => showToast(toastMsg),
        () => fallbackCopy(text, toastMsg)
      );
    } else {
      fallbackCopy(text, toastMsg);
    }
  }

  function fallbackCopy(text, toastMsg) {
    const ta = document.createElement('textarea');
    ta.value = text;
    ta.style.position = 'fixed';
    ta.style.opacity = '0';
    document.body.appendChild(ta);
    ta.select();
    try {
      document.execCommand('copy');
      showToast(toastMsg);
    } catch (_) {}
    document.body.removeChild(ta);
  }

  function applyThemeAndFavicon() {
    document.documentElement.setAttribute('data-theme', state.theme);
    document.documentElement.setAttribute('lang', state.lang === 'zh' ? 'zh-Hans' : 'en');
    document.title =
      state.lang === 'zh'
        ? 'ScreenMind — 所见即所捕获，所捕获即所问答'
        : 'ScreenMind — Capture What You See, Ask What You Capture';

    const svg = DATA.renderBrandIconSVG(state.theme, state.logo, 'fav');
    const favicon = document.getElementById('dynamic-favicon');
    if (favicon) {
      favicon.setAttribute('href', 'data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg));
    }

    const navLogo = document.getElementById('nav-logo-toggle');
    if (navLogo) {
      navLogo.innerHTML = DATA.renderBrandIconSVG(state.theme, state.logo, 'nav');
      navLogo.title =
        state.lang === 'zh'
          ? '点击切换 Logo（灵流 S 焰 / 取景灵焰）'
          : 'Click to toggle Logo (S-Flow Flame / Capture Flame)';
    }

    const footerLogo = document.getElementById('footer-logo-slot');
    if (footerLogo) {
      footerLogo.innerHTML = DATA.renderBrandIconSVG(state.theme, state.logo, 'footer');
    }
  }

  function applyI18nStatic() {
    const dict = DATA.I18N[state.lang];
    document.querySelectorAll('[data-i18n]').forEach((el) => {
      const key = el.getAttribute('data-i18n');
      if (key && dict[key]) {
        el.textContent = dict[key];
      }
    });

    const langLabel = document.getElementById('lang-toggle-label');
    if (langLabel) {
      langLabel.textContent = state.lang === 'zh' ? 'EN' : '中文';
    }

    const searchInput = document.getElementById('shortcut-search');
    if (searchInput) {
      searchInput.placeholder = state.lang === 'zh' ? '搜索功能或快捷键…' : 'Search shortcuts or actions…';
    }
  }

  function renderNavThemePills() {
    const host = document.getElementById('nav-theme-pills');
    if (!host) return;
    host.innerHTML = DATA.THEMES.map((t) => {
      const active = t.id === state.theme ? 'is-active' : '';
      return `
        <button
          type="button"
          class="nav-theme-dot ${active}"
          data-theme-pick="${t.id}"
          style="background:${t.swatch};"
          title="${t.name[state.lang]}"
          aria-label="${t.name[state.lang]}"
          aria-pressed="${t.id === state.theme}"
        ></button>
      `;
    }).join('');
  }

  function renderHeroSection() {
    const tabsHost = document.getElementById('hero-stage-tabs');
    if (tabsHost) {
      tabsHost.innerHTML = DATA.HERO_TABS.map((tab) => {
        const active = tab.id === state.heroTab ? 'is-active' : '';
        return `
          <button
            type="button"
            role="tab"
            class="hero-tab-btn ${active}"
            data-hero-tab="${tab.id}"
            aria-selected="${tab.id === state.heroTab}"
          >${tab.label[state.lang]}</button>
        `;
      }).join('');
    }

    const previewHost = document.getElementById('hero-preview-shell');
    if (previewHost) {
      previewHost.innerHTML = PREVIEWS.renderHeroPreview(state.heroTab, state);
    }
  }

  function renderThemeLab() {
    const grid = document.getElementById('theme-cards-grid');
    if (grid) {
      grid.innerHTML = DATA.THEMES.map((t) => {
        const active = t.id === state.theme ? 'is-active' : '';
        return `
          <button type="button" class="theme-card ${active}" data-theme-pick="${t.id}" aria-pressed="${t.id === state.theme}">
            <div class="theme-mini-mock" style="background:${t.mini.bg};">
              <div class="theme-mini-top">
                <span class="theme-mini-dots">
                  <span style="background:#ff5f57;"></span>
                  <span style="background:#febc2e;"></span>
                  <span style="background:#28c840;"></span>
                </span>
                <span class="theme-mini-tag" style="background:${t.mini.tagBg};color:${t.mini.tagFg};">${t.tag[state.lang]}</span>
              </div>
              <div class="theme-mini-bar" style="background:${t.mini.bar};">
                <span class="theme-mini-accent" style="background:${t.mini.accent};"></span>
              </div>
            </div>
            <div>
              <div class="theme-card-name">${t.name[state.lang]}</div>
              <div class="theme-card-sub">${t.sub[state.lang]}</div>
            </div>
          </button>
        `;
      }).join('');
    }

    const logoRow = document.getElementById('logo-selector-row');
    if (logoRow) {
      logoRow.innerHTML = DATA.LOGOS.map((l) => {
        const active = l.id === state.logo ? 'is-active' : '';
        return `
          <button type="button" class="logo-card ${active}" data-logo-pick="${l.id}" aria-pressed="${l.id === state.logo}">
            ${DATA.renderBrandIconSVG(state.theme, l.id, 'logo-card-' + l.id)}
            <div>
              <div class="theme-card-name">${l.name[state.lang]}</div>
              <div class="theme-card-sub">${l.sub[state.lang]}</div>
            </div>
          </button>
        `;
      }).join('');
    }

    const lab = document.getElementById('refraction-lab');
    const wp = DATA.WALLPAPERS.find((w) => w.id === state.wallpaper) || DATA.WALLPAPERS[0];
    if (lab) {
      lab.style.background = wp.css;
    }

    const caption = document.getElementById('lab-theme-caption');
    if (caption) {
      caption.textContent = state.lang === 'zh' ? '壁纸折射透底实验室' : 'Live Wallpaper Refraction Lab';
    }

    const wpHost = document.getElementById('wallpaper-pills');
    if (wpHost) {
      wpHost.innerHTML = DATA.WALLPAPERS.map((w) => {
        const active = w.id === state.wallpaper ? 'is-active' : '';
        return `<button type="button" class="wallpaper-pill ${active}" data-wp-pick="${w.id}">${w.label[state.lang]}</button>`;
      }).join('');
    }

    const labCard = document.getElementById('refraction-floating-card');
    if (labCard) {
      labCard.innerHTML = PREVIEWS.renderGlassLabCard(state);
    }
  }

  function renderFeatureStories() {
    const host = document.getElementById('feature-stories');
    if (host) {
      host.innerHTML = DATA.FEATURE_STORIES.map((f, idx) => {
        const reversed = idx % 2 === 1 ? 'is-reversed' : '';
        return `
          <article class="feature-row ${reversed}">
            <div class="feature-copy">
              <div class="feature-badge-row">
                <span class="feature-kbd-badge">${f.kbd}</span>
              </div>
              <h3 class="feature-title">${f.title[state.lang]}</h3>
              <p class="feature-desc">${f.desc[state.lang]}</p>
              <ul class="feature-points">
                ${f.points[state.lang]
                  .map(
                    (pt) => `
                  <li>
                    <span class="feature-point-dot" aria-hidden="true">✓</span>
                    <span>${pt}</span>
                  </li>
                `
                  )
                  .join('')}
              </ul>
            </div>
            <div class="feature-visual">
              <div class="feature-visual-card">
                ${PREVIEWS.renderFeatureVisual(f.id, state.lang)}
              </div>
            </div>
          </article>
        `;
      }).join('');
    }

    const privacyHost = document.getElementById('privacy-grid');
    if (privacyHost) {
      const iconPaths = {
        cpu: '<rect x="5" y="5" width="14" height="14" rx="2"/><path d="M9 1v4M15 1v4M9 19v4M15 19v4M1 9h4M1 15h4M19 9h4M19 15h4"/>',
        key: '<circle cx="8" cy="14" r="4"/><path d="m11 11 9-9M16 6l3 3M19 3l2 2"/>',
        'wifi-off': '<path d="M2 2 22 22M8.5 16.5a5 5 0 0 1 7 0M5 13a10 10 0 0 1 5.2-2.7M16.5 11.4A10 10 0 0 1 19 13M12 20h.01"/>',
        shield: '<path d="M12 2 20 5.5v5.8c0 5-3.4 9.1-8 10.7-4.6-1.6-8-5.7-8-10.7V5.5L12 2Z"/><path d="m9 12 2 2 4-4"/>'
      };
      privacyHost.innerHTML = DATA.PRIVACY_CARDS.map((card) => `
        <div class="bento-card">
          <span class="bento-icon">
            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round">
              ${iconPaths[card.icon] || iconPaths.shield}
            </svg>
          </span>
          <h3 class="bento-title">${card.title[state.lang]}</h3>
          <p class="bento-desc">${card.desc[state.lang]}</p>
        </div>
      `).join('');
    }
  }

  function renderGuideAndShortcuts() {
    const stepsHost = document.getElementById('steps-grid');
    if (stepsHost) {
      stepsHost.innerHTML = DATA.QUICK_STEPS.map(
        (s) => `
        <div class="step-card">
          <span class="step-num">${s.num}</span>
          <h3>${s.title[state.lang]}</h3>
          <p>${s.desc[state.lang]}</p>
        </div>
      `
      ).join('');
    }

    const filtersHost = document.getElementById('shortcut-filters');
    if (filtersHost) {
      filtersHost.innerHTML = DATA.SHORTCUT_CATEGORIES.map((c) => {
        const active = c.id === state.shortcutCat ? 'is-active' : '';
        return `<button type="button" class="filter-pill ${active}" data-sc-cat="${c.id}">${c.label[state.lang]}</button>`;
      }).join('');
    }

    const gridHost = document.getElementById('shortcuts-grid');
    if (gridHost) {
      const q = state.shortcutQuery.trim().toLowerCase();
      const filtered = DATA.SHORTCUTS.filter((item) => {
        if (state.shortcutCat !== 'all' && item.cat !== state.shortcutCat) return false;
        if (!q) return true;
        return (
          item.kbd.toLowerCase().includes(q) ||
          item.label.zh.toLowerCase().includes(q) ||
          item.label.en.toLowerCase().includes(q) ||
          item.sub.zh.toLowerCase().includes(q) ||
          item.sub.en.toLowerCase().includes(q)
        );
      });

      if (!filtered.length) {
        gridHost.innerHTML = `<div style="grid-column:1/-1;text-align:center;padding:24px;color:var(--text-tertiary);font-size:13.5px;">${
          state.lang === 'zh' ? '没有匹配的快捷键' : 'No matching shortcuts'
        }</div>`;
      } else {
        gridHost.innerHTML = filtered
          .map(
            (item) => `
          <button type="button" class="shortcut-item" data-copy-kbd="${item.kbd}" data-copy-label="${item.label[state.lang]}">
            <div>
              <div class="shortcut-label">${item.label[state.lang]}</div>
              <div class="shortcut-sub">${item.sub[state.lang]}</div>
            </div>
            <kbd class="kbd-cap">${item.kbd}</kbd>
          </button>
        `
          )
          .join('');
      }
    }
  }

  function renderChangelogAndFaq() {
    const clHost = document.getElementById('changelog-list');
    if (clHost) {
      clHost.innerHTML = DATA.CHANGELOG.map(
        (entry) => `
        <article class="changelog-card">
          <div class="changelog-meta">
            <span class="changelog-ver">${entry.ver}</span>
            <span class="changelog-date">${entry.date}</span>
          </div>
          <h3>${entry.title[state.lang]}</h3>
          <p>${entry.desc[state.lang]}</p>
        </article>
      `
      ).join('');
    }

    const faqHost = document.getElementById('faq-list');
    if (faqHost) {
      faqHost.innerHTML = DATA.FAQS.map((item, idx) => {
        const open = idx === state.openFaqIdx ? 'is-open' : '';
        return `
          <div class="faq-item ${open}">
            <button type="button" class="faq-trigger" data-faq-idx="${idx}" aria-expanded="${idx === state.openFaqIdx}">
              <span>${item.q[state.lang]}</span>
              <svg class="faq-chevron" width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.6" stroke-linecap="round">
                <path d="m4 6 4 4 4-4" />
              </svg>
            </button>
            <div class="faq-answer">${item.a[state.lang]}</div>
          </div>
        `;
      }).join('');
    }
  }

  function renderAll() {
    applyThemeAndFavicon();
    applyI18nStatic();
    renderNavThemePills();
    renderHeroSection();
    renderThemeLab();
    renderFeatureStories();
    renderGuideAndShortcuts();
    renderChangelogAndFaq();
  }

  function bindEvents() {
    document.addEventListener('click', (event) => {
      const target = event.target instanceof Element ? event.target : null;
      if (!target) return;

      const themeBtn = target.closest('[data-theme-pick]');
      if (themeBtn) {
        state.theme = themeBtn.getAttribute('data-theme-pick') || state.theme;
        saveStored(STORAGE_KEYS.theme, state.theme);
        renderAll();
        return;
      }

      const logoBtn = target.closest('[data-logo-pick]');
      if (logoBtn) {
        state.logo = logoBtn.getAttribute('data-logo-pick') || state.logo;
        saveStored(STORAGE_KEYS.logo, state.logo);
        renderAll();
        return;
      }

      const heroTab = target.closest('[data-hero-tab]');
      if (heroTab) {
        state.heroTab = heroTab.getAttribute('data-hero-tab') || 'split';
        renderHeroSection();
        return;
      }

      const wpBtn = target.closest('[data-wp-pick]');
      if (wpBtn) {
        state.wallpaper = wpBtn.getAttribute('data-wp-pick') || 'alpine';
        renderThemeLab();
        return;
      }

      const scCat = target.closest('[data-sc-cat]');
      if (scCat) {
        state.shortcutCat = scCat.getAttribute('data-sc-cat') || 'all';
        renderGuideAndShortcuts();
        return;
      }

      const copyKbd = target.closest('[data-copy-kbd]');
      if (copyKbd) {
        const kbd = copyKbd.getAttribute('data-copy-kbd') || '';
        const label = copyKbd.getAttribute('data-copy-label') || '';
        copyText(
          `${label}: ${kbd}`,
          state.lang === 'zh' ? `已复制快捷键 ${kbd}` : `Copied shortcut ${kbd}`
        );
        return;
      }

      const faqBtn = target.closest('[data-faq-idx]');
      if (faqBtn) {
        const idx = Number(faqBtn.getAttribute('data-faq-idx'));
        state.openFaqIdx = state.openFaqIdx === idx ? -1 : idx;
        renderChangelogAndFaq();
        return;
      }
    });

    const navLogoToggle = document.getElementById('nav-logo-toggle');
    if (navLogoToggle) {
      navLogoToggle.addEventListener('click', () => {
        state.logo = state.logo === 's_flow_flame' ? 'capture_flame' : 's_flow_flame';
        saveStored(STORAGE_KEYS.logo, state.logo);
        renderAll();
        const activeLogo = DATA.LOGOS.find((l) => l.id === state.logo);
        if (activeLogo) {
          showToast(
            state.lang === 'zh'
              ? `已切换 Logo：${activeLogo.name.zh}`
              : `Switched Logo: ${activeLogo.name.en}`
          );
        }
      });
    }

    const langBtn = document.getElementById('lang-toggle-btn');
    if (langBtn) {
      langBtn.addEventListener('click', () => {
        state.lang = state.lang === 'zh' ? 'en' : 'zh';
        saveStored(STORAGE_KEYS.lang, state.lang);
        renderAll();
      });
    }

    const searchInput = document.getElementById('shortcut-search');
    if (searchInput) {
      searchInput.addEventListener('input', (e) => {
        state.shortcutQuery = e.target.value || '';
        renderGuideAndShortcuts();
      });
    }

    const copyBuildBtn = document.getElementById('copy-build-cmd-btn');
    if (copyBuildBtn) {
      copyBuildBtn.addEventListener('click', () => {
        copyText(
          './scripts/run.sh',
          state.lang === 'zh' ? '已复制构建命令：./scripts/run.sh' : 'Copied: ./scripts/run.sh'
        );
      });
    }

    const mobileBtn = document.getElementById('mobile-menu-btn');
    const mobileDrawer = document.getElementById('mobile-drawer');
    if (mobileBtn && mobileDrawer) {
      mobileBtn.addEventListener('click', () => {
        mobileDrawer.classList.toggle('is-open');
      });
      mobileDrawer.addEventListener('click', (e) => {
        if (e.target instanceof HTMLAnchorElement) {
          mobileDrawer.classList.remove('is-open');
        }
      });
    }
  }

  document.addEventListener('DOMContentLoaded', () => {
    renderAll();
    bindEvents();
  });
})();
