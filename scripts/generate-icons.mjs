import { mkdirSync, writeFileSync } from 'node:fs';
import path from 'node:path';

const appScopeMedia = path.resolve('AppScope/resources/base/media');
const entryMedia = path.resolve('entry/src/main/resources/base/media');

mkdirSync(appScopeMedia, { recursive: true });
mkdirSync(entryMedia, { recursive: true });

// Note: Desktop layered icon (layered_image.json + icon_foreground.png + icon_background.png + icon_preview.png)
// is maintained directly from design/zerokey-redesign-v1-refined and must not be overwritten by this script.

// 2. Crisp 24x24 UI Vector Icons (stroke-based, tintable via fillColor/stroke)
const uiIcons = {
  ic_scan: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#0F172A" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 8V6a2 2 0 0 1 2-2h2"/><path d="M16 4h2a2 2 0 0 1 2 2v2"/><path d="M20 16v2a2 2 0 0 1-2 2h-2"/><path d="M8 20H6a2 2 0 0 1-2-2v-2"/><line x1="5" y1="12" x2="19" y2="12"/></svg>`,
  ic_add: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#FFFFFF" stroke-width="2.4" stroke-linecap="round"><line x1="12" y1="5" x2="12" y2="19"/><line x1="5" y1="12" x2="19" y2="12"/></svg>`,
  ic_search: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#64748B" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="7"/><line x1="20" y1="20" x2="16.2" y2="16.2"/></svg>`,
  ic_vault: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#64748B" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="16" rx="3"/><circle cx="9.5" cy="12" r="2.5"/><path d="M12 12h6"/><path d="M16 12v2"/></svg>`,
  ic_vault_active: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#2563EB" stroke="#2563EB" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="16" rx="3"/><circle cx="9.5" cy="12" r="2.4" fill="#FFFFFF" stroke="#FFFFFF"/><path d="M12 12h6" stroke="#FFFFFF" stroke-width="2"/><path d="M16 12v2.2" stroke="#FFFFFF" stroke-width="2"/></svg>`,
  ic_transfer: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#64748B" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M7 16V4m0 0L3 8m4-4 4 4"/><path d="M17 8v12m0 0 4-4m-4 4-4-4"/></svg>`,
  ic_transfer_active: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#2563EB" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M7 16V4m0 0L3 8m4-4 4 4"/><path d="M17 8v12m0 0 4-4m-4 4-4-4"/></svg>`,
  ic_shield: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#64748B" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3 4 6.5v5.3c0 4.8 3.4 8.2 8 9.2 4.6-1 8-4.4 8-9.2V6.5L12 3z"/><path d="M9 12.2l2 2 4-4.2"/></svg>`,
  ic_shield_active: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#2563EB" stroke="#2563EB" stroke-width="1.5" stroke-linejoin="round"><path d="M12 3 4 6.5v5.3c0 4.8 3.4 8.2 8 9.2 4.6-1 8-4.4 8-9.2V6.5L12 3z"/><path d="M9 12.2l2 2 4-4.2" fill="none" stroke="#FFFFFF" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
  ic_copy: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#64748B" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="9" y="9" width="11" height="11" rx="2"/><path d="M5 15H4a2 2 0 0 1-2-2V4a2 2 0 0 1 2-2h9a2 2 0 0 1 2 2v1"/></svg>`,
  ic_check: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#10B981" stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round"><polyline points="20 6 9 17 4 12"/></svg>`,
  ic_pin: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#94A3B8" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M12 17v5"/><path d="M9 3h6l-1 6 3 3v2H7v-2l3-3-1-6z"/></svg>`,
  ic_pin_filled: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#2563EB" stroke="#2563EB" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"><path d="M12 17v5"/><path d="M9 3h6l-1 6 3 3v2H7v-2l3-3-1-6z"/></svg>`,
  ic_more: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="#64748B"><circle cx="5" cy="12" r="1.8"/><circle cx="12" cy="12" r="1.8"/><circle cx="19" cy="12" r="1.8"/></svg>`,
  ic_qr: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#0F172A" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="3" width="7" height="7" rx="1.2"/><rect x="14" y="3" width="7" height="7" rx="1.2"/><rect x="3" y="14" width="7" height="7" rx="1.2"/><path d="M14 14h3v3h-3zM20 14v3M14 20h6"/></svg>`,
  ic_photo: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#2563EB" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="3" y="4" width="18" height="16" rx="2.5"/><circle cx="8.5" cy="9.5" r="1.5"/><path d="M21 15l-5-5L5 20"/></svg>`,
  ic_keyboard: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#7C3AED" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="2" y="5" width="20" height="14" rx="2.5"/><path d="M6 9h.01M10 9h.01M14 9h.01M18 9h.01M6 13h.01M18 13h.01M9 15h6"/></svg>`,
  ic_paste: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#059669" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="8" y="2" width="8" height="4" rx="1"/><path d="M16 4h2a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2h2"/><line x1="9" y1="12" x2="15" y2="12"/><line x1="9" y1="16" x2="13" y2="16"/></svg>`,
  ic_file: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#0F172A" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z"/><polyline points="14 2 14 8 20 8"/></svg>`,
  ic_lock: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#2563EB" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><rect x="4" y="11" width="16" height="10" rx="2.5"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/></svg>`,
  ic_trash: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#DC2626" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><polyline points="3 6 5 6 21 6"/><path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/><path d="M10 11v6M14 11v6"/><path d="M9 6V4a1 1 0 0 1 1-1h4a1 1 0 0 1 1 1v2"/></svg>`,
  ic_back: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#0F172A" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><polyline points="15 18 9 12 15 6"/></svg>`,
  ic_refresh: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#6D28D9" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-2.64-6.36"/><polyline points="21 3 21 9 15 9"/></svg>`,
  ic_chevron_right: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#94A3B8" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><polyline points="9 18 15 12 9 6"/></svg>`,
  ic_eye_off: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#64748B" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M17.94 17.94A10.94 10.94 0 0 1 12 20c-7 0-11-8-11-8a21.8 21.8 0 0 1 5.06-5.94"/><path d="M9.9 4.24A9.12 9.12 0 0 1 12 4c7 0 11 8 11 8a21.8 21.8 0 0 1-2.16 3.19"/><line x1="1" y1="1" x2="23" y2="23"/></svg>`,
  ic_edit: `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" fill="none" stroke="#475569" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"><path d="M11 4H4a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2v-7"/><path d="M18.5 2.5a2.12 2.12 0 0 1 3 3L12 15l-4 1 1-4 9.5-9.5z"/></svg>`
};

for (const [name, svg] of Object.entries(uiIcons)) {
  writeFileSync(path.join(entryMedia, `${name}.svg`), svg, 'utf8');
}

// 3. Built-in 48x48 Brand Icon Library (rounded-square tile + crisp recognizable vector glyph)
function brandTile(bg, innerSvg, bgEnd = null) {
  const fillDef = bgEnd
    ? `<defs><linearGradient id="g" x1="0%" y1="0%" x2="100%" y2="100%"><stop offset="0%" stop-color="${bg}"/><stop offset="100%" stop-color="${bgEnd}"/></linearGradient></defs><rect width="48" height="48" rx="13" fill="url(#g)"/>`
    : `<rect width="48" height="48" rx="13" fill="${bg}"/>`;
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">${fillDef}${innerSvg}</svg>`;
}

const brandIcons = {
  brand_github: brandTile('#161B22', `<path fill="#FFFFFF" d="M24 10c-7.73 0-14 6.27-14 14 0 6.19 4.01 11.43 9.58 13.28.7.13.95-.3.95-.67v-2.36c-3.9.85-4.72-1.88-4.72-1.88-.64-1.62-1.55-2.05-1.55-2.05-1.27-.87.1-.85.1-.85 1.4.1 2.14 1.44 2.14 1.44 1.25 2.14 3.27 1.52 4.07 1.16.13-.9.49-1.52.89-1.87-3.11-.35-6.38-1.56-6.38-6.93 0-1.53.55-2.78 1.44-3.76-.14-.35-.62-1.78.14-3.71 0 0 1.18-.38 3.85 1.44a13.4 13.4 0 0 1 7.01 0c2.67-1.82 3.85-1.44 3.85-1.44.76 1.93.28 3.36.14 3.71.9.98 1.44 2.23 1.44 3.76 0 5.39-3.28 6.57-6.4 6.92.5.43.95 1.29.95 2.6v3.85c0 .37.25.81.96.67C33.99 35.43 38 30.19 38 24c0-7.73-6.27-14-14-14z"/>`),

  brand_gitlab: brandTile('#292961', `<path fill="#E24329" d="M24 37l5.2-16H18.8L24 37z"/><path fill="#FC6D26" d="M24 37l-5.2-16h-7.3L24 37zM24 37l5.2-16h7.3L24 37z"/><path fill="#FCA326" d="M11.5 21l-1.6 4.9c-.15.46.01.96.4 1.25L24 37 11.5 21zM36.5 21l1.6 4.9c.15.46-.01.96-.4 1.25L24 37 36.5 21z"/><path fill="#E24329" d="M11.5 21h7.3l-3.14-9.65c-.16-.5-.86-.5-1.02 0L11.5 21zM36.5 21h-7.3l3.14-9.65c.16-.5.86-.5 1.02 0L36.5 21z"/>`),

  brand_gitee: brandTile('#C71D23', `<path fill="none" stroke="#FFFFFF" stroke-width="4.2" stroke-linecap="round" stroke-linejoin="round" d="M33.5 16.5H19.5a5 5 0 0 0-5 5v9a3 3 0 0 0 3 3h13a3 3 0 0 0 3-3V25h-9"/>`),

  brand_google: brandTile('#FFFFFF', `<path fill="#4285F4" d="M35.5 24.3c0-.9-.1-1.7-.2-2.5H24v4.7h6.5c-.3 1.5-1.1 2.8-2.4 3.6v3h3.9c2.3-2.1 3.5-5.2 3.5-8.8z"/><path fill="#34A853" d="M24 36c3.2 0 6-1.1 8-2.9l-3.9-3c-1.1.7-2.5 1.2-4.1 1.2-3.1 0-5.8-2.1-6.7-5h-4v3.1C15.3 33.3 19.3 36 24 36z"/><path fill="#FBBC05" d="M17.3 26.3c-.2-.7-.4-1.5-.4-2.3s.1-1.6.4-2.3v-3.1h-4A12 12 0 0 0 12 24c0 1.9.5 3.8 1.3 5.4l4-3.1z"/><path fill="#EA4335" d="M24 16.7c1.8 0 3.3.6 4.6 1.8l3.4-3.4C29.9 13.1 27.2 12 24 12c-4.7 0-8.7 2.7-10.7 6.6l4 3.1c.9-2.9 3.6-5 6.7-5z"/>`),

  brand_microsoft: brandTile('#F3F4F6', `<rect x="12" y="12" width="11" height="11" rx="1.5" fill="#F25022"/><rect x="25" y="12" width="11" height="11" rx="1.5" fill="#7FBA00"/><rect x="12" y="25" width="11" height="11" rx="1.5" fill="#00A4EF"/><rect x="25" y="25" width="11" height="11" rx="1.5" fill="#FFB900"/>`),

  brand_apple: brandTile('#18181B', `<path fill="#FFFFFF" d="M31.6 25.1c0-3.1 2.5-4.6 2.6-4.7-1.4-2.1-3.7-2.4-4.5-2.4-1.9-.2-3.7 1.1-4.7 1.1s-2.5-1.1-4.1-1.1c-2.1 0-4 1.2-5.1 3.1-2.2 3.8-.6 9.4 1.5 12.5 1 1.5 2.3 3.2 3.9 3.1 1.6-.1 2.2-1 4.1-1 1.9 0 2.4 1 4.1 1 1.7 0 2.8-1.5 3.8-3 1.2-1.7 1.7-3.4 1.7-3.5-.1 0-3.3-1.3-3.3-5zM28.4 15.8c.9-1.1 1.5-2.5 1.3-4-1.3.1-2.8.8-3.7 1.9-.8.9-1.5 2.4-1.3 3.9 1.4.1 2.8-.7 3.7-1.8z"/>`),

  brand_huawei: brandTile('#CF0A2C', `<path fill="#FFFFFF" d="M24 27c-1.5-4.4-1.3-10 0-13.5 1.3 3.5 1.5 9.1 0 13.5z"/><path fill="#FFFFFF" d="M21.5 28c-3.8-2.5-6.8-6.6-7.2-10.2 3.2 1.8 6 5.8 7.2 10.2z"/><path fill="#FFFFFF" d="M26.5 28c3.8-2.5 6.8-6.6 7.2-10.2-3.2 1.8-6 5.8-7.2 10.2z"/><path fill="#FFFFFF" d="M20.5 30.2c-4.2-.6-8.2-2.7-9.8-5.4 3.6.3 7.2 2.2 9.8 5.4z"/><path fill="#FFFFFF" d="M27.5 30.2c4.2-.6 8.2-2.7 9.8-5.4-3.6.3-7.2 2.2-9.8 5.4z"/>`),

  brand_aliyun: brandTile('#FF6A00', `<path fill="none" stroke="#FFFFFF" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round" d="M16 17h-3a4 4 0 0 0-4 4v6a4 4 0 0 0 4 4h3M32 17h3a4 4 0 0 1 4 4v6a4 4 0 0 1-4 4h-3M19 24h10"/>`),

  brand_tencent: brandTile('#0052D9', `<path fill="#FFFFFF" d="M13 17h22l-2.2 4.5H26l-3.4 13h-5.2l3.4-13h-7.8L13 17z"/>`, '#2563EB'),

  brand_bytedance: brandTile('#3370FF', `<path fill="#FFFFFF" d="M14 14l14 7.5-6.5 3.5L14 21v-7zm0 11l11 5.5 9-5.5-5.5 9.5L14 33v-8z"/>`, '#00D6B9'),

  brand_baidu: brandTile('#2932E1', `<circle cx="17" cy="18" r="2.6" fill="#FFFFFF"/><circle cx="24" cy="15" r="2.6" fill="#FFFFFF"/><circle cx="31" cy="18" r="2.6" fill="#FFFFFF"/><circle cx="34" cy="24" r="2.4" fill="#FFFFFF"/><path fill="#FFFFFF" d="M16.5 27.5c0-3.4 3.4-6 7.5-6s7.5 2.6 7.5 6c0 3-2.5 5.5-7.5 5.5s-7.5-2.5-7.5-5.5z"/>`),

  brand_jd: brandTile('#E1251B', `<path fill="#FFFFFF" d="M18.5 16v11c0 3-2 4.8-4.8 4.8-1.2 0-2.2-.3-2.9-.8l1.1-2.8c.5.3 1 .5 1.5.5 1 0 1.6-.6 1.6-1.8V16h3.5zm4.5 0h5c4.6 0 7.5 3 7.5 7.9S32.6 31.8 28 31.8h-5V16zm3.5 3v9.8h1.5c2.5 0 4-1.8 4-4.9S30.5 19 28 19h-1.5z"/>`),

  brand_xiaomi: brandTile('#FF6900', `<path fill="#FFFFFF" d="M13 16h12.5c3.5 0 5.5 2 5.5 5.5V32h-4V22c0-1.4-.8-2.2-2.2-2.2H17V32h-4V16zm7 7.5h4V32h-4v-8.5zM33 16h4v16h-4V16z"/>`),

  brand_bilibili: brandTile('#FB7299', `<path fill="none" stroke="#FFFFFF" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" d="M17 12l4 4m10-4-4 4"/><rect x="11" y="16" width="26" height="19" rx="4.5" fill="none" stroke="#FFFFFF" stroke-width="2.8"/><path stroke="#FFFFFF" stroke-width="2.8" stroke-linecap="round" d="M18 23.5v3M30 23.5v3"/>`),

  brand_steam: brandTile('#171A21', `<circle cx="29" cy="19" r="6" fill="none" stroke="#FFFFFF" stroke-width="2.8"/><circle cx="29" cy="19" r="2.3" fill="#FFFFFF"/><circle cx="17" cy="30" r="4.5" fill="none" stroke="#FFFFFF" stroke-width="2.6"/><path fill="none" stroke="#FFFFFF" stroke-width="3" stroke-linecap="round" d="M24.2 22.8L19.8 27.2"/><path fill="none" stroke="#FFFFFF" stroke-width="3" stroke-linecap="round" d="M10.5 27.2L15.2 29.3"/>`, '#1B2838'),

  brand_cloudflare: brandTile('#F38020', `<path fill="#FFFFFF" d="M33.2 29.8H14.5c-2.8 0-5-2.1-5-4.8 0-2.4 1.8-4.4 4.2-4.7.8-3.4 3.9-5.8 7.5-5.8 3.8 0 7 2.8 7.6 6.4.6-.2 1.2-.3 1.9-.3 3.2 0 5.8 2.1 5.8 4.8 0 2.4-1.5 4.4-3.3 4.4z"/>`, '#FBAE40'),

  brand_aws: brandTile('#232F3E', `<path fill="none" stroke="#FFFFFF" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round" d="M10 23.5L13.5 14 17 23.5M11.3 20.5h4.4M19.5 14l2 9.5L24 16.5l2.5 7 2-9.5M37 15.8c-.8-1.3-2.2-1.8-3.6-1.8-1.6 0-2.6.9-2.6 2.3 0 1.5 1.2 2.1 3.2 2.5 2.2.5 3.3 1.2 3.3 2.8 0 1.4-1.3 2.3-3.3 2.3-1.7 0-2.9-.7-3.5-1.9"/><path fill="none" stroke="#FF9900" stroke-width="3" stroke-linecap="round" d="M12 29.5c6.5 4.2 17.5 4.2 24 0"/><path fill="none" stroke="#FF9900" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round" d="M33 27.5l3.5 1.8-1.3 3.5"/>`),

  brand_openai: brandTile('#10A37F', `<circle cx="24" cy="24" r="10.5" fill="none" stroke="#FFFFFF" stroke-width="2.4"/><circle cx="24" cy="24" r="4.2" fill="none" stroke="#FFFFFF" stroke-width="2.4"/><path fill="none" stroke="#FFFFFF" stroke-width="2.2" stroke-linecap="round" d="M24 13.5V19.8M24 28.2V34.5M14.8 18.8L20.3 22M27.7 26L33.2 29.2M33.2 18.8L27.7 22M20.3 26L14.8 29.2"/>`),

  brand_anthropic: brandTile('#D97757', `<path fill="#FFFFFF" d="M21 14h4l7 20h-4.2l-1.4-4.2h-6.8L18.2 34H14l7-20zm-.3 12.2h4.6L23 19.2l-2.3 7z"/>`),

  brand_discord: brandTile('#5865F2', `<path fill="#FFFFFF" d="M33.4 16.2a20 20 0 0 0-5-1.6l-.7 1.4a18 18 0 0 0-7.4 0l-.7-1.4a20 20 0 0 0-5 1.6C11.4 21 10.5 25.7 11 30.3a20 20 0 0 0 6.1 3.1l1.3-2.1a13 13 0 0 1-2-.9l.5-.4a14 14 0 0 0 14.2 0l.5.4a13 13 0 0 1-2 .9l1.3 2.1a20 20 0 0 0 6.1-3.1c.6-5.3-.9-10-3.6-14.1zM19.5 27.5c-1.2 0-2.1-1.1-2.1-2.4s.9-2.4 2.1-2.4 2.1 1.1 2.1 2.4-.9 2.4-2.1 2.4zm9 0c-1.2 0-2.1-1.1-2.1-2.4s.9-2.4 2.1-2.4 2.1 1.1 2.1 2.4-.9 2.4-2.1 2.4z"/>`),

  brand_telegram: brandTile('#229ED9', `<path fill="#FFFFFF" d="M35.5 14.2L11.8 23.4c-1.2.5-1.2 1.5-.2 1.8l6 1.9 14-8.8c.7-.4 1.3-.2.8.3l-11.3 10.2-.4 6c.6 0 .9-.3 1.2-.6l3-2.9 6.2 4.6c1.1.6 2 .3 2.3-1.1l4.1-19.3c.4-1.6-.6-2.4-2-1.3z"/>`, '#2AABEE'),

  brand_x: brandTile('#09090B', `<path fill="#FFFFFF" d="M26.4 22.3L35 12.5h-2.1l-7.5 8.6-6-8.6H12l9.1 13-9.1 10.4h2.1l8-9.1 6.4 9.1h7.4l-9.5-13.6zm-2.8 3.2l-.9-1.3-7.4-10.3h3.2l6 8.3.9 1.3 7.8 10.8h-3.2l-6.4-8.8z"/>`),

  brand_meta: brandTile('#0668E1', `<path fill="none" stroke="#FFFFFF" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round" d="M12.5 26.5c0-4.6 2.5-8.5 5.4-8.5 2.7 0 4.5 3 6.1 6 1.6 3 3.4 6 6.1 6 2.9 0 5.4-3.9 5.4-8.5s-2.5-8.5-5.4-8.5c-2.7 0-4.5 3-6.1 6-1.6 3-3.4 6-6.1 6-2.9 0-5.4-3.9-5.4 0z"/>`, '#0082FB'),

  brand_reddit: brandTile('#FF4500', `<circle cx="24" cy="27" r="9" fill="#FFFFFF"/><circle cx="20.5" cy="26.5" r="1.6" fill="#FF4500"/><circle cx="27.5" cy="26.5" r="1.6" fill="#FF4500"/><path fill="none" stroke="#FF4500" stroke-width="1.8" stroke-linecap="round" d="M20.5 30.5c1.8 1.4 5.2 1.4 7 0"/><path fill="none" stroke="#FFFFFF" stroke-width="2" stroke-linecap="round" d="M24 18l2-5 5 1"/><circle cx="32.5" cy="14.5" r="2" fill="#FFFFFF"/>`),

  brand_slack: brandTile('#4A154B', `<rect x="13" y="20" width="9" height="4" rx="2" fill="#36C5F0"/><rect x="20" y="13" width="4" height="9" rx="2" fill="#2EB67D"/><rect x="26" y="24" width="9" height="4" rx="2" fill="#E01E5A"/><rect x="24" y="26" width="4" height="9" rx="2" fill="#ECB22E"/>`),

  brand_notion: brandTile('#18181B', `<rect x="12" y="12" width="24" height="24" rx="4" fill="#FFFFFF"/><path fill="#18181B" d="M18 30V18h3l6 8.5V18h3v12h-3l-6-8.5V30h-3z"/>`),

  brand_figma: brandTile('#1E1E1E', `<circle cx="27" cy="24" r="4" fill="#1ABCFE"/><path fill="#0ACF83" d="M17 32a4 4 0 0 1 4-4h2v4a4 4 0 0 1-6 0z"/><path fill="#FF7262" d="M23 12h4a4 4 0 0 1 0 8h-4v-8z"/><path fill="#F24E1E" d="M17 16a4 4 0 0 1 4-4h2v8h-2a4 4 0 0 1-4-4z"/><path fill="#A259FF" d="M17 24a4 4 0 0 1 4-4h2v8h-2a4 4 0 0 1-4-4z"/>`),

  brand_npm: brandTile('#CB3837', `<path fill="#FFFFFF" d="M12 16h24v16h-6V20h-4v12H12V16zm4 4v8h4v-8h-4z"/>`),

  brand_docker: brandTile('#2496ED', `<g fill="#FFFFFF"><rect x="15" y="19" width="4" height="3.5" rx="0.6"/><rect x="20" y="19" width="4" height="3.5" rx="0.6"/><rect x="25" y="19" width="4" height="3.5" rx="0.6"/><rect x="20" y="14.5" width="4" height="3.5" rx="0.6"/><path d="M11 24.5h22c1.5 0 3.2-.6 4-1.8.8 1.2.6 3.1-.4 4.3-1.8 4.4-6.3 6.5-12.5 6.5-7.6 0-12.5-3.4-13.1-9z"/></g>`),

  brand_vercel: brandTile('#09090B', `<polygon points="24,13 36,33 12,33" fill="#FFFFFF"/>`),

  brand_binance: brandTile('#181A20', `<g fill="#F0B90B"><polygon points="24,11 29.5,16.5 24,22 18.5,16.5"/><polygon points="14.5,20.5 18,24 14.5,27.5 11,24"/><polygon points="33.5,20.5 37,24 33.5,27.5 30,24"/><polygon points="24,26 29.5,31.5 24,37 18.5,31.5"/><polygon points="24,20.5 27.5,24 24,27.5 20.5,24"/></g>`),

  brand_okx: brandTile('#09090B', `<g fill="#FFFFFF"><rect x="13" y="13" width="7" height="7" rx="1.2"/><rect x="28" y="13" width="7" height="7" rx="1.2"/><rect x="20.5" y="20.5" width="7" height="7" rx="1.2"/><rect x="13" y="28" width="7" height="7" rx="1.2"/><rect x="28" y="28" width="7" height="7" rx="1.2"/></g>`),

  brand_coinbase: brandTile('#0052FF', `<circle cx="24" cy="24" r="11" fill="#FFFFFF"/><circle cx="24" cy="24" r="6" fill="#0052FF"/><rect x="25" y="21.5" width="10" height="5" fill="#0052FF"/>`),

  brand_paypal: brandTile('#003087', `<path fill="#FFFFFF" d="M18 34l3-19h7.5c4 0 6.5 2 5.8 6-.7 4.2-3.8 6.2-7.8 6.2H23l-1.1 6.8H18z"/><path fill="#38BDF8" d="M22.5 24l1.1-6.5h4.2c1.8 0 2.8.8 2.5 2.5-.3 1.8-1.5 2.8-3.4 2.8h-4.4z"/>`),

  brand_stripe: brandTile('#635BFF', `<path fill="#FFFFFF" d="M23.5 18.8c0-1.1.9-1.5 2.4-1.5 2.1 0 4.8.7 6.9 1.8v-6.5c-2.3-.9-4.6-1.3-6.9-1.3-5.6 0-9.4 2.9-9.4 7.9 0 7.7 10.6 6.4 10.6 9.8 0 1.3-1.1 1.7-2.7 1.7-2.4 0-5.4-1-7.8-2.3v6.6c2.6 1.1 5.3 1.6 7.8 1.6 5.8 0 9.8-2.8 9.8-7.9 0-8.3-10.7-6.8-10.7-9.9z"/>`),

  brand_bitwarden: brandTile('#175DDC', `<path fill="#FFFFFF" d="M24 11l11 4.2v8.8c0 6.8-4.7 11.4-11 13.5-6.3-2.1-11-6.7-11-13.5v-8.8L24 11zm0 4.2v18.2c4.2-1.6 7-5 7-9.4v-6l-7-2.8z"/>`),

  brand_1password: brandTile('#0094F5', `<circle cx="24" cy="24" r="12" fill="#FFFFFF"/><circle cx="24" cy="24" r="8.5" fill="none" stroke="#0094F5" stroke-width="2.5"/><rect x="22" y="17" width="4" height="14" rx="2" fill="#0F172A"/>`),

  brand_proton: brandTile('#6D4AFF', `<path fill="#FFFFFF" d="M14 16l10 8.5L34 16v16H14V16z"/><path fill="#C4B5FD" d="M14 16l10 8.5L24 32H14V16z"/>`, '#9333EA'),

  brand_synology: brandTile('#0073E6', `<path fill="none" stroke="#FFFFFF" stroke-width="3.4" stroke-linecap="round" d="M30 16.5c-2.5-2.2-8.5-2.2-11 0-2.5 2.2-1.8 5.2 2 6.2l6 1.6c3.8 1 4.5 4.2 1.8 6.4-2.8 2.2-8.8 2.2-11.5 0"/>`),

  brand_epic: brandTile('#262626', `<path fill="#FFFFFF" d="M14 11h20v20l-10 6-10-6V11zm5 6v10h10v-2.5h-6.5V23h5.5v-2.4h-5.5v-1.2H29V17H19z"/>`),

  brand_nintendo: brandTile('#E60012', `<rect x="13" y="13" width="9" height="22" rx="4.5" fill="none" stroke="#FFFFFF" stroke-width="2.6"/><circle cx="17.5" cy="19.5" r="2" fill="#FFFFFF"/><rect x="26" y="13" width="9" height="22" rx="4.5" fill="#FFFFFF"/><circle cx="30.5" cy="27" r="2.2" fill="#E60012"/>`),

  brand_playstation: brandTile('#003791', `<path fill="#FFFFFF" d="M22 13v22l4.5 1.5V19.5c0-1.8 1.5-2.2 2.7-1.6 1.3.6 1.8 2 1.8 4.2v6.4l4-1.3v-6c0-4.2-2.2-7-6.2-8.2L22 13zM12 28.5c-1.8.8-1.5 2.8.8 3.6 2.4.8 5.4.5 7.7-.4v-3.2l-3.6 1.2c-1 .3-1.8.1-1.8-.4 0-.4.6-.8 1.4-1l4-1.4v-3.2L12 28.5z"/>`),

  brand_dropbox: brandTile('#0061FF', `<g fill="#FFFFFF"><polygon points="18,14 11,18.5 18,23 24,18.5"/><polygon points="30,14 24,18.5 30,23 37,18.5"/><polygon points="11,27.5 18,32 24,27.5 18,23"/><polygon points="30,23 24,27.5 30,32 37,27.5"/></g>`),

  brand_tailscale: brandTile('#1E293B', `<g fill="#94A3B8"><circle cx="16" cy="16" r="2.6"/><circle cx="24" cy="16" r="2.6"/><circle cx="32" cy="16" r="2.6"/><circle cx="16" cy="32" r="2.6"/><circle cx="32" cy="32" r="2.6"/></g><g fill="#FFFFFF"><circle cx="16" cy="24" r="2.8"/><circle cx="24" cy="24" r="2.8"/><circle cx="32" cy="24" r="2.8"/><circle cx="24" cy="32" r="2.8"/></g>`)
};

for (const [name, svg] of Object.entries(brandIcons)) {
  writeFileSync(path.join(entryMedia, `${name}.svg`), svg, 'utf8');
}

console.log(`Generated app_icon + ${Object.keys(uiIcons).length} UI icons + ${Object.keys(brandIcons).length} brand icons!`);
