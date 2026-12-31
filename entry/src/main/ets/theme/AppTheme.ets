import { deviceInfo } from '@kit.BasicServicesKit';

export type UiStyle = 'classic' | 'luminous';

export type BadgeTone = 'blue' | 'indigo' | 'teal' | 'orange' | 'purple' | 'red' | 'slate';

export interface BadgeColors {
  bg: string;
  fg: string;
}

/**
 * Dual-theme HarmonyOS visual token system:
 * - 'classic' (default): Pure flat HarmonyOS minimal aesthetic (v1.1.0 original)
 * - 'luminous': HarmonyOS NEXT light-sensing aesthetic (ambient horizon, 20vp cards,
 *   brand ambient tint, gradient blue controls, and colored icon badges)
 */
export interface ThemePalette {
  isLuminous: boolean;
  pageBg: string;
  ambientTop: string;
  ambientMid: string;
  ambientCloudTop: string;
  cardBg: string;
  cardBorder: string;
  cardShadow: string;
  cardRadius: number;
  subtleSurface: string;
  divider: string;
  textPrimary: string;
  textSecondary: string;
  textTertiary: string;
  primary: string;
  primaryGradStart: string;
  primaryGradEnd: string;
  onPrimary: string;
  primarySoft: string;
  primaryShadow: string;
  warning: string;
  warningSoft: string;
  success: string;
  successSoft: string;
  danger: string;
  onDanger: string;
  dangerSoft: string;
  glassPillBg: string;
  glassPillBorder: string;
  pinnedBorder: string;
  urgentBorder: string;
}

const CLASSIC_LIGHT: ThemePalette = {
  isLuminous: false,
  pageBg: '#F1F3F5',
  ambientTop: '#00000000',
  ambientMid: '#00000000',
  ambientCloudTop: '#00000000',
  cardBg: '#FFFFFF',
  cardBorder: '#08000000',
  cardShadow: '#00000000',
  cardRadius: 16,
  subtleSurface: '#0A000000',
  divider: '#26000000',
  textPrimary: '#E6000000',
  textSecondary: '#99000000',
  textTertiary: '#73000000',
  primary: '#0A59F7',
  primaryGradStart: '#0A59F7',
  primaryGradEnd: '#0A59F7',
  onPrimary: '#FFFFFF',
  primarySoft: '#140A59F7',
  primaryShadow: '#330A59F7',
  warning: '#9A4F08',
  warningSoft: '#18ED6F21',
  success: '#087449',
  successSoft: '#1600A870',
  danger: '#BD3026',
  onDanger: '#FFFFFF',
  dangerSoft: '#16E84026',
  glassPillBg: '#FFFFFF',
  glassPillBorder: '#00000000',
  pinnedBorder: '#00000000',
  urgentBorder: '#00000000'
};

const CLASSIC_DARK: ThemePalette = {
  isLuminous: false,
  pageBg: '#000000',
  ambientTop: '#00000000',
  ambientMid: '#00000000',
  ambientCloudTop: '#00000000',
  cardBg: '#1C1C1E',
  cardBorder: '#14FFFFFF',
  cardShadow: '#00000000',
  cardRadius: 16,
  subtleSurface: '#14FFFFFF',
  divider: '#29FFFFFF',
  textPrimary: '#E6FFFFFF',
  textSecondary: '#99FFFFFF',
  textTertiary: '#73FFFFFF',
  primary: '#5C93FF',
  primaryGradStart: '#5C93FF',
  primaryGradEnd: '#5C93FF',
  onPrimary: '#101114',
  primarySoft: '#24317AF7',
  primaryShadow: '#40317AF7',
  warning: '#FF9838',
  warningSoft: '#24FF9838',
  success: '#26C281',
  successSoft: '#2426C281',
  danger: '#FF5A45',
  onDanger: '#101114',
  dangerSoft: '#24FF5A45',
  glassPillBg: '#1C1C1E',
  glassPillBorder: '#00000000',
  pinnedBorder: '#00000000',
  urgentBorder: '#00000000'
};

const LUMINOUS_LIGHT: ThemePalette = {
  isLuminous: true,
  pageBg: '#F2F4F8',
  ambientTop: '#1D0A59F7',
  ambientMid: '#0C3898FF',
  ambientCloudTop: '#240A59F7',
  cardBg: '#FFFFFF',
  cardBorder: '#0E0F172A',
  cardShadow: '#0D0F172A',
  cardRadius: 20,
  subtleSurface: '#0B0F172A',
  divider: '#140F172A',
  textPrimary: '#EB0F172A',
  textSecondary: '#940F172A',
  textTertiary: '#660F172A',
  primary: '#0A59F7',
  primaryGradStart: '#2E7DFF',
  primaryGradEnd: '#0848CC',
  onPrimary: '#FFFFFF',
  primarySoft: '#180A59F7',
  primaryShadow: '#4D0A59F7',
  warning: '#B45309',
  warningSoft: '#1FF59E0B',
  success: '#058055',
  successSoft: '#1C00A870',
  danger: '#C82D24',
  onDanger: '#FFFFFF',
  dangerSoft: '#1AE84026',
  glassPillBg: '#DBFFFFFF',
  glassPillBorder: '#120F172A',
  pinnedBorder: '#380A59F7',
  urgentBorder: '#3DC82D24'
};

const LUMINOUS_DARK: ThemePalette = {
  isLuminous: true,
  pageBg: '#050608',
  ambientTop: '#2E3A82FF',
  ambientMid: '#121C56D2',
  ambientCloudTop: '#383A82FF',
  cardBg: '#16181E',
  cardBorder: '#16FFFFFF',
  cardShadow: '#66000000',
  cardRadius: 20,
  subtleSurface: '#14FFFFFF',
  divider: '#1AFFFFFF',
  textPrimary: '#EDFFFFFF',
  textSecondary: '#99FFFFFF',
  textTertiary: '#6BFFFFFF',
  primary: '#5C93FF',
  primaryGradStart: '#6BA0FF',
  primaryGradEnd: '#2864E6',
  onPrimary: '#FFFFFF',
  primarySoft: '#2B5C93FF',
  primaryShadow: '#5C3A7AFF',
  warning: '#FFA347',
  warningSoft: '#29FFA347',
  success: '#2CD38E',
  successSoft: '#292CD38E',
  danger: '#FF6452',
  onDanger: '#FFFFFF',
  dangerSoft: '#29FF6452',
  glassPillBg: '#CC222630',
  glassPillBorder: '#1CFFFFFF',
  pinnedBorder: '#4D5C93FF',
  urgentBorder: '#52FF6452'
};

export function normalizeUiStyle(raw: string): UiStyle {
  return raw === 'luminous' ? 'luminous' : 'classic';
}

export function getThemePalette(isDark: boolean, uiStyle: string = 'classic'): ThemePalette {
  if (uiStyle === 'luminous') {
    return isDark ? LUMINOUS_DARK : LUMINOUS_LIGHT;
  }
  return isDark ? CLASSIC_DARK : CLASSIC_LIGHT;
}

export function getBadgeColors(tone: BadgeTone, isDark: boolean): BadgeColors {
  if (isDark) {
    switch (tone) {
      case 'blue':
        return { bg: '#2E5C93FF', fg: '#7AABFF' };
      case 'indigo':
        return { bg: '#2E818CF8', fg: '#A5B4FC' };
      case 'teal':
        return { bg: '#2B2DD4BF', fg: '#5EEAD4' };
      case 'orange':
        return { bg: '#2EFB923C', fg: '#FDBA74' };
      case 'purple':
        return { bg: '#2EA78BFA', fg: '#C4B5FD' };
      case 'red':
        return { bg: '#2EFF6452', fg: '#FF7B6B' };
      default:
        return { bg: '#2994A3B8', fg: '#CBD5E1' };
    }
  }
  switch (tone) {
    case 'blue':
      return { bg: '#1C0A59F7', fg: '#0A59F7' };
    case 'indigo':
      return { bg: '#1C4F46E5', fg: '#4F46E5' };
    case 'teal':
      return { bg: '#1C0D9488', fg: '#0D9488' };
    case 'orange':
      return { bg: '#1CEA580C', fg: '#EA580C' };
    case 'purple':
      return { bg: '#1C7C3AED', fg: '#7C3AED' };
    case 'red':
      return { bg: '#1ADC2626', fg: '#DC2626' };
    default:
      return { bg: '#1A475569', fg: '#475569' };
  }
}

/**
 * Converts a 6-digit hex accent color (e.g. '#5865F2') into a subtle HarmonyOS ambient tint
 * in ARGB hex format for Luminous cards.
 */
export function getBrandTintColor(hexAccent: string, isDark: boolean): string {
  const cleaned = (hexAccent || '').trim();
  const alphaHex = isDark ? '1C' : '0E';
  if (/^#[0-9a-fA-F]{6}$/.test(cleaned)) {
    return `#${alphaHex}${cleaned.slice(1)}`;
  }
  return isDark ? '#1C5C93FF' : '#0E0A59F7';
}

export function supportsNumericFlip(): boolean {
  try {
    return deviceInfo.sdkApiVersion >= 20;
  } catch {
    return false;
  }
}

export function triggerSoftHaptic(): void {
  // Vibration intentionally disabled per user preference.
}
