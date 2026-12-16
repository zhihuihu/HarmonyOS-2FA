/**
 * Maps canonical @zerokey/core brand iconKey values to built-in SVG Resource icons,
 * and exposes the curated brand icon catalog for manual icon selection.
 */

export interface BrandIconOption {
  key: string;
  label: string;
  resource: Resource;
}

export const BUILTIN_BRAND_OPTIONS: BrandIconOption[] = [
  { key: 'github', label: 'GitHub', resource: $r('app.media.brand_github') },
  { key: 'google', label: 'Google', resource: $r('app.media.brand_google') },
  { key: 'microsoft', label: 'Microsoft', resource: $r('app.media.brand_microsoft') },
  { key: 'apple', label: 'Apple', resource: $r('app.media.brand_apple') },
  { key: 'huawei', label: '华为', resource: $r('app.media.brand_huawei') },
  { key: 'aliyun', label: '阿里云', resource: $r('app.media.brand_aliyun') },
  { key: 'tencent', label: '腾讯', resource: $r('app.media.brand_tencent') },
  { key: 'bytedance', label: '字节/飞书', resource: $r('app.media.brand_bytedance') },
  { key: 'steam', label: 'Steam', resource: $r('app.media.brand_steam') },
  { key: 'cloudflare', label: 'Cloudflare', resource: $r('app.media.brand_cloudflare') },
  { key: 'aws', label: 'AWS', resource: $r('app.media.brand_aws') },
  { key: 'openai', label: 'OpenAI', resource: $r('app.media.brand_openai') },
  { key: 'anthropic', label: 'Claude', resource: $r('app.media.brand_anthropic') },
  { key: 'gitlab', label: 'GitLab', resource: $r('app.media.brand_gitlab') },
  { key: 'gitee', label: 'Gitee', resource: $r('app.media.brand_gitee') },
  { key: 'discord', label: 'Discord', resource: $r('app.media.brand_discord') },
  { key: 'telegram', label: 'Telegram', resource: $r('app.media.brand_telegram') },
  { key: 'x', label: 'X', resource: $r('app.media.brand_x') },
  { key: 'meta', label: 'Meta', resource: $r('app.media.brand_meta') },
  { key: 'reddit', label: 'Reddit', resource: $r('app.media.brand_reddit') },
  { key: 'slack', label: 'Slack', resource: $r('app.media.brand_slack') },
  { key: 'notion', label: 'Notion', resource: $r('app.media.brand_notion') },
  { key: 'figma', label: 'Figma', resource: $r('app.media.brand_figma') },
  { key: 'docker', label: 'Docker', resource: $r('app.media.brand_docker') },
  { key: 'npm', label: 'npm', resource: $r('app.media.brand_npm') },
  { key: 'vercel', label: 'Vercel', resource: $r('app.media.brand_vercel') },
  { key: 'bilibili', label: 'Bilibili', resource: $r('app.media.brand_bilibili') },
  { key: 'xiaomi', label: '小米', resource: $r('app.media.brand_xiaomi') },
  { key: 'baidu', label: '百度', resource: $r('app.media.brand_baidu') },
  { key: 'jd', label: '京东', resource: $r('app.media.brand_jd') },
  { key: 'synology', label: '群晖', resource: $r('app.media.brand_synology') },
  { key: 'binance', label: 'Binance', resource: $r('app.media.brand_binance') },
  { key: 'okx', label: 'OKX', resource: $r('app.media.brand_okx') },
  { key: 'coinbase', label: 'Coinbase', resource: $r('app.media.brand_coinbase') },
  { key: 'paypal', label: 'PayPal', resource: $r('app.media.brand_paypal') },
  { key: 'stripe', label: 'Stripe', resource: $r('app.media.brand_stripe') },
  { key: 'bitwarden', label: 'Bitwarden', resource: $r('app.media.brand_bitwarden') },
  { key: '1password', label: '1Password', resource: $r('app.media.brand_1password') },
  { key: 'proton', label: 'Proton', resource: $r('app.media.brand_proton') },
  { key: 'epic', label: 'Epic', resource: $r('app.media.brand_epic') },
  { key: 'nintendo', label: 'Nintendo', resource: $r('app.media.brand_nintendo') },
  { key: 'playstation', label: 'PlayStation', resource: $r('app.media.brand_playstation') },
  { key: 'dropbox', label: 'Dropbox', resource: $r('app.media.brand_dropbox') },
  { key: 'tailscale', label: 'Tailscale', resource: $r('app.media.brand_tailscale') }
];

export function resolveBrandIconResource(iconKey: string): Resource | null {
  for (let i = 0; i < BUILTIN_BRAND_OPTIONS.length; i++) {
    if (BUILTIN_BRAND_OPTIONS[i].key === iconKey) {
      return BUILTIN_BRAND_OPTIONS[i].resource;
    }
  }
  return null;
}
