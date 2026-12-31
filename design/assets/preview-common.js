// Shared shell, theme management, zero-scrollbar auto-fit engine, and HarmonyOS UI render helpers.
window.DEMO_ACCOUNTS = [
  { id: '1', type: 'TOTP', issuer: 'Discord', accountName: 'alex#2026', digits: 6, period: 30, groupName: '娱乐', iconKey: 'discord', isPinned: true, code: '532030', nextCode: '849217' },
  { id: '2', type: 'TOTP', issuer: 'OpenAI', accountName: 'ai@example.com', digits: 6, period: 30, groupName: '开发', iconKey: 'openai', isPinned: false, code: '076327', nextCode: '419805' },
  { id: '3', type: 'STEAM', issuer: 'Steam', accountName: 'player_2026', digits: 5, period: 30, groupName: '娱乐', iconKey: 'steam', isPinned: false, code: 'DFF6T', nextCode: 'K9P2M' },
  { id: '4', type: 'TOTP', issuer: 'Microsoft', accountName: 'alex@outlook.com', digits: 8, period: 30, groupName: '工作', iconKey: 'microsoft', isPinned: false, code: '82650419', nextCode: '30917482' },
  { id: '5', type: 'TOTP', issuer: 'Cloudflare', accountName: 'dns@example.com', digits: 6, period: 30, groupName: '开发', iconKey: 'cloudflare', isPinned: false, code: '382303', nextCode: '774102' },
  { id: '6', type: 'TOTP', issuer: 'GitHub', accountName: 'dev@example.com', digits: 6, period: 30, groupName: '开发', iconKey: 'github', isPinned: false, code: '482619', nextCode: '913048' },
  { id: '7', type: 'HOTP', issuer: '公司 VPN', accountName: 'ops@company.cn', digits: 6, period: 30, counter: 12, groupName: '工作', iconKey: '', badge: '司', accent: '#0A59F7', isPinned: false, code: '706128', nextCode: '351904' },
  { id: '8', type: 'TOTP', issuer: '阿里云', accountName: 'ops@company.cn', digits: 6, period: 30, groupName: '工作', iconKey: 'aliyun', isPinned: false, code: '619480', nextCode: '205731' },
  { id: '9', type: 'TOTP', issuer: 'Apple', accountName: 'alex@icloud.com', digits: 6, period: 30, groupName: '个人', iconKey: 'apple', isPinned: false, code: '194820', nextCode: '562901' }
];

window.DEMO_TRASH = [
  { id: 't1', issuer: 'Notion', accountName: 'notes@example.com', iconKey: 'notion', daysLeft: 28 },
  { id: 't2', issuer: 'Vercel', accountName: 'deploy@example.com', iconKey: 'vercel', daysLeft: 15 }
];

window.PREVIEW_PAGES = [
  { id: 'home', label: '1 首页', rootHref: 'ui-preview.html', subHref: '../ui-preview.html' },
  { id: 'add-groups', label: '2 添加/分组', rootHref: 'pages/add-groups.html', subHref: 'add-groups.html' },
  { id: 'account-edit', label: '3 添加/编辑', rootHref: 'pages/account-edit.html', subHref: 'account-edit.html' },
  { id: 'import', label: '4 导入备份', rootHref: 'pages/import.html', subHref: 'import.html' },
  { id: 'settings', label: '5 设置', rootHref: 'pages/settings.html', subHref: 'settings.html' },
  { id: 'cloud-sync', label: '6 华为云同步', rootHref: 'pages/cloud-sync.html', subHref: 'cloud-sync.html' },
  { id: 'backup', label: '7 备份迁移', rootHref: 'pages/backup.html', subHref: 'backup.html' },
  { id: 'recycle-lock', label: '8 回收站/锁屏', rootHref: 'pages/recycle-lock.html', subHref: 'recycle-lock.html' },
  { id: 'design-system', label: '9 视觉规范', rootHref: 'pages/design-system.html', subHref: 'design-system.html' },
  { id: 'prototype', label: '▶ 交互原型', rootHref: 'pages/prototype.html', subHref: 'prototype.html', isProto: true }
];

window.escapeHtml = function (s) {
  return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
};
window.ic = function (name, cls = '') {
  return '<svg class="ic ' + cls + '" aria-hidden="true"><use href="#i-' + name + '"/></svg>';
};
window.appIconSvg = function (size = 76) {
  return '<svg viewBox="0 0 1024 1024" width="' + size + '" height="' + size + '" style="display:block"><use href="#app-icon"/></svg>';
};
window.brandSvg = function (key, cls = '', fallbackText = 'A', accent = '#0A59F7') {
  const known = (window.BRAND_CATALOG || []).some((b) => b.key === key);
  if (known) {
    return '<span class="brand-icon ' + cls + '"><svg viewBox="0 0 48 48"><use href="#brand-' + key + '"/></svg></span>';
  }
  return '<span class="brand-icon ' + cls + '" style="background:' + accent + '">' + escapeHtml(fallbackText) + '</span>';
};
window.formatCode = function (raw) {
  if (!raw) return '000  000';
  if (raw.length === 6) return raw.slice(0, 3) + '  ' + raw.slice(3);
  if (raw.length === 8) return raw.slice(0, 4) + '  ' + raw.slice(4);
  return raw;
};
window.maskCode = function (acc) {
  if (acc.type === 'STEAM' || acc.digits === 5) return '• • • • •';
  if (acc.digits === 8) return '••••  ••••';
  return '•••  •••';
};
window.sysBar = function () {
  return '<div class="sysbar"><span>09:41</span><span class="sys-icons">' + ic('signal') + ic('wifi') + ic('battery') + '</span></div>';
};
window.phoneWrap = function (inner, cls = '', overlay = '') {
  return '<div class="phone ' + cls + '">' + sysBar() + '<div class="screen-body">' + inner + '</div>' + overlay + '<div class="gesture-bar"></div></div>';
};
window.fig = function (markup, title, desc) {
  return '<div class="frame-card">' + markup + '<div class="frame-caption"><strong>' + escapeHtml(title) + '</strong><span>' + escapeHtml(desc) + '</span></div></div>';
};
window.subHeader = function (title, backAction = '') {
  return '<div class="top-bar sub"><button type="button" class="circle-btn" ' + (backAction ? 'onclick="' + backAction + '"' : '') + ' aria-label="返回">' + ic('back') + '</button><div class="title-sub">' + escapeHtml(title) + '</div></div>';
};
window.sheetHeader = function (title, subtitle = '', closeAction = '') {
  return '<div class="sheet-head"><div class="sheet-head-copy"><h3>' + escapeHtml(title) + '</h3>' + (subtitle ? '<p>' + escapeHtml(subtitle) + '</p>' : '') + '</div><button type="button" class="sheet-close" ' + (closeAction ? 'onclick="' + closeAction + '"' : '') + ' aria-label="关闭">' + ic('x') + '</button></div>';
};
window.listRow = function (iconName, title, sub = '', trailing = ic('right', 'chev'), opts = {}) {
  const dangerCls = opts.danger ? ' danger' : '';
  return '<div class="list-row' + (opts.onClick ? ' clickable' : '') + '" ' + (opts.onClick ? 'onclick="' + opts.onClick + '"' : '') + '>' +
    '<span class="row-ic' + dangerCls + '">' + ic(iconName) + '</span>' +
    '<div class="row-copy"><div class="row-title' + dangerCls + '">' + escapeHtml(title) + '</div>' + (sub ? '<div class="row-sub">' + escapeHtml(sub) + '</div>' : '') + '</div>' +
    (opts.value ? '<span class="row-val">' + escapeHtml(opts.value) + '</span>' : '') +
    trailing +
  '</div>';
};
window.switchUi = function (isOn, onClick = '') {
  return '<button type="button" class="switch' + (isOn ? ' on' : '') + '" role="switch" aria-checked="' + isOn + '" ' + (onClick ? 'onclick="' + onClick + '"' : '') + '><span class="switch-knob"></span></button>';
};
window.homeHeader = function (frosted = false, kw = '', activeGroup = '全部', showHiddenTip = false) {
  return '<div class="floating-header' + (frosted ? ' frosted' : '') + '">' +
    '<div class="top-bar"><div class="title-home">2FA</div><button type="button" class="circle-btn" aria-label="设置">' + ic('gear') + '</button></div>' +
    '<div class="header-controls">' +
      '<div class="search-pill">' + ic('search') + (kw ? '<span class="search-typed">' + escapeHtml(kw) + '</span><button type="button" class="clear-mini">' + ic('x') + '</button>' : '<span class="search-placeholder">搜索服务或账号</span>') + '</div>' +
      '<div class="chips-strip">' +
        ['全部', '默认分组', '工作', '娱乐', '开发'].map((g) => '<span class="g-chip' + (g === activeGroup ? ' active' : '') + '">' + g + '</span>').join('') +
        '<span class="g-chip manage">' + ic('plus') + '管理分组</span>' +
      '</div>' +
      (showHiddenTip ? '<div class="tip-banner"><span>新账号已保存，当前筛选未显示</span><button type="button">查看新账号</button></div>' : '') +
    '</div>' +
  '</div>';
};
window.renderOtpCard = function (acc, opts = {}) {
  const rem = opts.rem ?? 13;
  const period = acc.period || 30;
  const hidden = !!opts.hidden;
  const revealed = !!opts.revealed;
  const copied = !!opts.copied;
  const urgent = acc.type !== 'HOTP' && rem <= 5;
  const warn = acc.type !== 'HOTP' && rem > 5 && rem <= 10;
  const ringColor = urgent ? 'var(--danger)' : warn ? 'var(--warning)' : 'var(--primary)';
  const r = 11.5;
  const circ = 2 * Math.PI * r;
  const dashOffset = circ * (1 - rem / period);

  let rightWidget = '';
  if (acc.type === 'HOTP') {
    rightWidget = !hidden
      ? '<button type="button" class="hotp-btn" ' + (opts.hotpClick ? 'onclick="' + opts.hotpClick + '"' : '') + ' aria-label="生成下一码">' + ic('refresh') + '</button>'
      : '';
  } else {
    rightWidget = '<div class="ring-wrap"><svg viewBox="0 0 28 28">' +
      '<circle class="ring-bg" cx="14" cy="14" r="' + r + '"/>' +
      '<circle class="ring-fg" cx="14" cy="14" r="' + r + '" stroke="' + ringColor + '" stroke-dasharray="' + circ.toFixed(2) + '" stroke-dashoffset="' + dashOffset.toFixed(2) + '"/>' +
      '</svg><span class="ring-num" style="color:' + ringColor + '">' + rem + '</span></div>';
  }

  let badge = '';
  if (copied) {
    badge = '<span class="status-pill copied">' + ic('check') + '已复制</span>';
  } else if (hidden) {
    badge = '<span class="status-pill reveal">' + ic('eye') + '轻触查看</span>';
  } else if (urgent) {
    badge = '<span class="status-pill next"><span>下一码</span><b>' + formatCode(acc.nextCode || '619842') + '</b></span>';
  } else if (revealed) {
    badge = '<span class="re-tap">再点复制</span>';
  }

  const codeText = hidden ? maskCode(acc) : formatCode(acc.code);
  const codeCls = 'otp-code' + (acc.digits >= 8 ? ' long' : '') + (!hidden && urgent ? ' urgent' : '');

  return '<div class="otp-card' + (opts.cardClick ? ' clickable' : '') + '" ' + (opts.cardClick ? 'onclick="' + opts.cardClick + '"' : '') + '>' +
    '<div class="otp-top">' +
      brandSvg(acc.iconKey, '', acc.badge || (acc.issuer || '?')[0], acc.accent || '#0A59F7') +
      '<div class="otp-meta">' +
        '<div class="otp-issuer-row"><span class="otp-issuer">' + escapeHtml(acc.issuer) + '</span>' + (acc.isPinned ? '<span class="pin-dot" title="已置顶"></span>' : '') + '</div>' +
        '<div class="otp-acc">' + escapeHtml(acc.accountName || acc.groupName || '未分组') + '</div>' +
      '</div>' +
      rightWidget +
    '</div>' +
    '<div class="otp-bottom"><span class="' + codeCls + '">' + codeText + '</span>' + badge + '</div>' +
  '</div>';
};
window.qrMockSvg = function () {
  const pattern = [
    '111111101010101111111','100000100110001000001','101110101001101011101',
    '101110100101001011101','101110101110101011101','100000100010001000001',
    '111111101010101111111','000000001101000000000','101101110010110101101',
    '010010011101001010010','110111101011101101110','001001010100100110001',
    '101110111011011010110','000000001001100101001','111111101110101011101',
    '100000100010011000100','101110101101101110111','101110100110010010010',
    '101110101001111011101','100000101100100100010','111111100111011011111'
  ];
  let rects = '';
  for (let r = 0; r < pattern.length; r++) {
    for (let c = 0; c < pattern[r].length; c++) {
      if (pattern[r][c] === '1') rects += '<rect x="' + c + '" y="' + r + '" width="1" height="1"/>';
    }
  }
  return '<div class="qr-box"><svg viewBox="0 0 21 21" width="182" height="182" fill="#111827">' + rects + '</svg></div>';
};

/* Theme & Shell Bootstrap */
window.PreviewShell = (function () {
  let themeMode = 'system';
  let activeSubTab = 0;
  let config = null;

  function isResolvedDark() {
    if (themeMode === 'dark') return true;
    if (themeMode === 'light') return false;
    return window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
  }

  function applyTheme(mode) {
    themeMode = mode;
    const meta = document.querySelector('meta[name="color-scheme"]');
    if (meta) meta.content = mode === 'system' ? 'light dark' : mode;
    try {
      if (mode === 'system') localStorage.removeItem('zhihu2fa-ui-color-scheme');
      else localStorage.setItem('zhihu2fa-ui-color-scheme', mode);
    } catch {}
    ['light', 'dark', 'system'].forEach((k) => {
      const btn = document.getElementById('theme-' + k);
      if (btn) btn.classList.toggle('active', k === mode);
    });
    renderStage();
  }

  function fitStage() {
    const frame = document.getElementById('stage-frame') || document.getElementById('stage');
    const canvas = document.getElementById('stage-canvas');
    if (!frame || !canvas) return;
    canvas.style.transform = 'none';
    const w = canvas.scrollWidth || canvas.offsetWidth;
    const h = canvas.scrollHeight || canvas.offsetHeight;
    if (!w || !h) return;
    const availW = Math.max(120, frame.clientWidth - 40);
    const availH = Math.max(120, frame.clientHeight - 28);
    const maxCap = config && config.maxScale ? config.maxScale : 0.90;
    const scale = Math.min(maxCap, availW / w, availH / h);
    canvas.style.transform = 'scale(' + scale.toFixed(4) + ')';
  }

  function selectSubTab(idx) {
    activeSubTab = idx;
    document.querySelectorAll('.sub-pill[data-subtab]').forEach((el) => {
      el.classList.toggle('active', Number(el.dataset.subtab) === idx);
    });
    renderStage();
  }

  function renderStage() {
    if (!config || !config.render) return;
    const canvas = document.getElementById('stage-canvas');
    if (!canvas) return;
    const dark = isResolvedDark();
    config.render(canvas, dark, activeSubTab);
    requestAnimationFrame(fitStage);
  }

  function mount(pageConfig) {
    config = pageConfig;
    const isRoot = !!pageConfig.isRoot;
    const homeHref = isRoot ? 'ui-preview.html' : '../ui-preview.html';

    try {
      const saved = localStorage.getItem('zhihu2fa-ui-color-scheme');
      if (saved === 'light' || saved === 'dark') themeMode = saved;
    } catch {}

    const navLinks = window.PREVIEW_PAGES.map((p) => {
      const href = isRoot ? p.rootHref : p.subHref;
      const cls = 'page-tab' + (p.id === pageConfig.pageId ? ' active' : '') + (p.isProto ? ' proto-tab' : '');
      return '<a class="' + cls + '" href="' + href + '">' + p.label + '</a>';
    }).join('');

    let row2Inner = '';
    if (pageConfig.subTabs && pageConfig.subTabs.length > 0) {
      row2Inner = pageConfig.subTabs.map((t, i) =>
        '<button type="button" class="sub-pill' + (i === 0 ? ' active' : '') + '" data-subtab="' + i + '" onclick="PreviewShell.selectSubTab(' + i + ')">' + escapeHtml(t) + '</button>'
      ).join('');
    } else if (pageConfig.customRow2Html) {
      row2Inner = pageConfig.customRow2Html;
    } else {
      row2Inner = '<span class="sub-label">' + escapeHtml(pageConfig.subtitle || '') + '</span>';
    }

    const headerEl = document.getElementById('topbar');
    headerEl.innerHTML =
      '<div class="topbar-row1-wrap"><div class="topbar-row1">' +
        '<a class="brand-compact" href="' + homeHref + '">' +
          '<span class="app-logo">' + appIconSvg(26) + '</span>' +
          '<strong>知护2FA</strong><span class="ver">v1.1.0</span>' +
        '</a>' +
        '<nav class="page-tabs" aria-label="页面切换">' + navLinks + '</nav>' +
        '<div class="seg" role="group" aria-label="主题切换">' +
          '<button id="theme-light" type="button" onclick="PreviewShell.setTheme(\'light\')">浅色</button>' +
          '<button id="theme-dark" type="button" onclick="PreviewShell.setTheme(\'dark\')">深色</button>' +
          '<button id="theme-system" type="button" onclick="PreviewShell.setTheme(\'system\')">系统</button>' +
        '</div>' +
      '</div></div>' +
      '<div class="topbar-row2-wrap"><div class="topbar-row2">' +
        '<div id="sub-controls" class="sub-controls">' + row2Inner + '</div>' +
        (pageConfig.sourceFile ? '<span class="file-chip">' + escapeHtml(pageConfig.sourceFile) + '</span>' : '') +
      '</div></div>';

    // Automatically wrap #stage-canvas inside bounded .stage-frame if not already wrapped
    const stageEl = document.getElementById('stage');
    const canvasEl = document.getElementById('stage-canvas');
    if (stageEl && canvasEl && !document.getElementById('stage-frame')) {
      const frame = document.createElement('div');
      frame.id = 'stage-frame';
      frame.className = 'stage-frame' + (pageConfig.compactFrame ? ' compact-frame' : '');
      stageEl.appendChild(frame);
      frame.appendChild(canvasEl);
    }

    window.addEventListener('resize', fitStage);
    if (window.matchMedia) {
      window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', () => {
        if (themeMode === 'system') renderStage();
      });
    }
    applyTheme(themeMode);
  }

  return {
    mount,
    setTheme: applyTheme,
    selectSubTab,
    fitStage,
    isResolvedDark,
    rerender: renderStage
  };
})();
