/**
 * Built-in brand matcher for 2FA issuer visual identity (color + short badge + icon key).
 * Keeps offline bundle lightweight while covering major domestic and international services.
 */

export interface BrandVisual {
  iconKey: string;
  displayName: string;
  accentColor: string;
  badgeText: string;
}

interface BrandRule {
  keywords: string[];
  visual: BrandVisual;
}

const BRAND_RULES: BrandRule[] = [
  { keywords: ['github'], visual: { iconKey: 'github', displayName: 'GitHub', accentColor: '#24292F', badgeText: 'GH' } },
  { keywords: ['gitlab'], visual: { iconKey: 'gitlab', displayName: 'GitLab', accentColor: '#FC6D26', badgeText: 'GL' } },
  { keywords: ['gitee', '码云'], visual: { iconKey: 'gitee', displayName: 'Gitee', accentColor: '#C71D23', badgeText: '码' } },
  { keywords: ['google', 'gmail'], visual: { iconKey: 'google', displayName: 'Google', accentColor: '#4285F4', badgeText: 'G' } },
  { keywords: ['microsoft', 'outlook', 'azure', 'live.com', '微软'], visual: { iconKey: 'microsoft', displayName: 'Microsoft', accentColor: '#0078D4', badgeText: 'MS' } },
  { keywords: ['apple', 'icloud'], visual: { iconKey: 'apple', displayName: 'Apple', accentColor: '#1D1D1F', badgeText: 'AP' } },
  { keywords: ['huawei', '华为'], visual: { iconKey: 'huawei', displayName: '华为', accentColor: '#CF0A2C', badgeText: '华' } },
  { keywords: ['aliyun', 'alibaba', '阿里云', '淘宝', '支付宝', 'alipay'], visual: { iconKey: 'aliyun', displayName: '阿里云', accentColor: '#FF6A00', badgeText: '阿' } },
  { keywords: ['tencent', 'qcloud', 'qq', 'wechat', 'weixin', '腾讯', '微信'], visual: { iconKey: 'tencent', displayName: '腾讯', accentColor: '#0052D9', badgeText: '腾' } },
  { keywords: ['bytedance', 'feishu', 'lark', 'volcengine', '飞书', '火山', '抖音'], visual: { iconKey: 'bytedance', displayName: '字节/飞书', accentColor: '#3370FF', badgeText: '飞' } },
  { keywords: ['baidu', '百度'], visual: { iconKey: 'baidu', displayName: '百度', accentColor: '#2932E1', badgeText: '度' } },
  { keywords: ['jd', 'jingdong', '京东'], visual: { iconKey: 'jd', displayName: '京东', accentColor: '#E1251B', badgeText: '京' } },
  { keywords: ['xiaomi', 'mi.com', '小米'], visual: { iconKey: 'xiaomi', displayName: '小米', accentColor: '#FF6900', badgeText: '米' } },
  { keywords: ['bilibili', 'b站', '哔哩'], visual: { iconKey: 'bilibili', displayName: 'Bilibili', accentColor: '#FB7299', badgeText: 'B' } },
  { keywords: ['steam', 'valve'], visual: { iconKey: 'steam', displayName: 'Steam', accentColor: '#1B2838', badgeText: 'ST' } },
  { keywords: ['cloudflare'], visual: { iconKey: 'cloudflare', displayName: 'Cloudflare', accentColor: '#F38020', badgeText: 'CF' } },
  { keywords: ['amazon', 'aws'], visual: { iconKey: 'aws', displayName: 'AWS', accentColor: '#FF9900', badgeText: 'AWS' } },
  { keywords: ['openai', 'chatgpt'], visual: { iconKey: 'openai', displayName: 'OpenAI', accentColor: '#10A37F', badgeText: 'AI' } },
  { keywords: ['claude', 'anthropic'], visual: { iconKey: 'anthropic', displayName: 'Anthropic', accentColor: '#D97757', badgeText: 'CL' } },
  { keywords: ['discord'], visual: { iconKey: 'discord', displayName: 'Discord', accentColor: '#5865F2', badgeText: 'DC' } },
  { keywords: ['telegram'], visual: { iconKey: 'telegram', displayName: 'Telegram', accentColor: '#229ED9', badgeText: 'TG' } },
  { keywords: ['twitter', 'x.com'], visual: { iconKey: 'x', displayName: 'X', accentColor: '#111111', badgeText: 'X' } },
  { keywords: ['facebook', 'meta', 'instagram'], visual: { iconKey: 'meta', displayName: 'Meta', accentColor: '#0668E1', badgeText: 'M' } },
  { keywords: ['reddit'], visual: { iconKey: 'reddit', displayName: 'Reddit', accentColor: '#FF4500', badgeText: 'RD' } },
  { keywords: ['slack'], visual: { iconKey: 'slack', displayName: 'Slack', accentColor: '#4A154B', badgeText: 'SL' } },
  { keywords: ['notion'], visual: { iconKey: 'notion', displayName: 'Notion', accentColor: '#191919', badgeText: 'N' } },
  { keywords: ['figma'], visual: { iconKey: 'figma', displayName: 'Figma', accentColor: '#A259FF', badgeText: 'FG' } },
  { keywords: ['npm', 'npmjs'], visual: { iconKey: 'npm', displayName: 'npm', accentColor: '#CB3837', badgeText: 'npm' } },
  { keywords: ['docker'], visual: { iconKey: 'docker', displayName: 'Docker', accentColor: '#2496ED', badgeText: 'DK' } },
  { keywords: ['vercel'], visual: { iconKey: 'vercel', displayName: 'Vercel', accentColor: '#111111', badgeText: '▲' } },
  { keywords: ['binance', '币安'], visual: { iconKey: 'binance', displayName: 'Binance', accentColor: '#F0B90B', badgeText: 'BN' } },
  { keywords: ['okx', '欧易'], visual: { iconKey: 'okx', displayName: 'OKX', accentColor: '#121212', badgeText: 'OK' } },
  { keywords: ['coinbase'], visual: { iconKey: 'coinbase', displayName: 'Coinbase', accentColor: '#0052FF', badgeText: 'CB' } },
  { keywords: ['paypal'], visual: { iconKey: 'paypal', displayName: 'PayPal', accentColor: '#003087', badgeText: 'PP' } },
  { keywords: ['stripe'], visual: { iconKey: 'stripe', displayName: 'Stripe', accentColor: '#635BFF', badgeText: 'S' } },
  { keywords: ['bitwarden', 'vaultwarden'], visual: { iconKey: 'bitwarden', displayName: 'Bitwarden', accentColor: '#175DDC', badgeText: 'BW' } },
  { keywords: ['1password'], visual: { iconKey: '1password', displayName: '1Password', accentColor: '#0094F5', badgeText: '1P' } },
  { keywords: ['proton'], visual: { iconKey: 'proton', displayName: 'Proton', accentColor: '#6D4AFF', badgeText: 'PR' } },
  { keywords: ['synology', '群晖'], visual: { iconKey: 'synology', displayName: '群晖', accentColor: '#0073E6', badgeText: '群' } },
  { keywords: ['epic', 'epicgames'], visual: { iconKey: 'epic', displayName: 'Epic', accentColor: '#313131', badgeText: 'EP' } },
  { keywords: ['nintendo', '任天堂'], visual: { iconKey: 'nintendo', displayName: 'Nintendo', accentColor: '#E60012', badgeText: 'NS' } },
  { keywords: ['playstation', 'sony', 'psn'], visual: { iconKey: 'playstation', displayName: 'PlayStation', accentColor: '#003791', badgeText: 'PS' } },
  { keywords: ['dropbox'], visual: { iconKey: 'dropbox', displayName: 'Dropbox', accentColor: '#0061FF', badgeText: 'DB' } },
  { keywords: ['tailscale'], visual: { iconKey: 'tailscale', displayName: 'Tailscale', accentColor: '#242424', badgeText: 'TS' } }
];

const FALLBACK_COLORS: string[] = [
  '#2563EB',
  '#0891B2',
  '#059669',
  '#7C3AED',
  '#DB2777',
  '#D97706',
  '#4F46E5',
  '#0D9488'
];

export function resolveBrandVisual(issuer: string, accountName: string): BrandVisual {
  // Match strictly on normalized service name (issuer); never substitute account email domain for issuer.
  const serviceKey = issuer.toLowerCase().trim();
  if (serviceKey.length > 0) {
    for (let i = 0; i < BRAND_RULES.length; i++) {
      const rule = BRAND_RULES[i];
      for (let j = 0; j < rule.keywords.length; j++) {
        if (serviceKey.includes(rule.keywords[j])) {
          return rule.visual;
        }
      }
    }
  }

  const label = (issuer || accountName || '?').trim();
  let hash = 0;
  for (let i = 0; i < label.length; i++) {
    hash = ((hash << 5) - hash + label.charCodeAt(i)) | 0;
  }
  const colorIndex = Math.abs(hash) % FALLBACK_COLORS.length;
  const badgeText = label.length > 0 ? label.slice(0, 1).toUpperCase() : '?';

  return {
    iconKey: 'default',
    displayName: label,
    accentColor: FALLBACK_COLORS[colorIndex],
    badgeText
  };
}
