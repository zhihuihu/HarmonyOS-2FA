import { vibrator } from '@kit.SensorServiceKit';

/**
 * Official HarmonyOS Design System unified visual tokens (Light + OLED Dark).
 * Seamless single-tone page canvas eliminates header/status-bar color seams.
 */
export interface ThemePalette {
  pageBg: string;
  cardBg: string;
  cardBorder: string;
  cardShadow: string;
  subtleSurface: string;
  divider: string;
  textPrimary: string;
  textSecondary: string;
  textTertiary: string;
  primary: string;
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
}

const LIGHT_PALETTE: ThemePalette = {
  pageBg: '#F1F3F5',
  cardBg: '#FFFFFF',
  cardBorder: '#08000000',
  cardShadow: '#0A000000',
  subtleSurface: '#0A000000',
  divider: '#0D000000',
  textPrimary: '#E6000000',
  textSecondary: '#99000000',
  textTertiary: '#73000000',
  primary: '#0A59F7',
  onPrimary: '#FFFFFF',
  primarySoft: '#140A59F7',
  primaryShadow: '#330A59F7',
  warning: '#9A4F08',
  warningSoft: '#18ED6F21',
  success: '#087449',
  successSoft: '#1600A870',
  danger: '#BD3026',
  onDanger: '#FFFFFF',
  dangerSoft: '#16E84026'
};

const DARK_PALETTE: ThemePalette = {
  pageBg: '#000000',
  cardBg: '#1C1C1E',
  cardBorder: '#14FFFFFF',
  cardShadow: '#00000000',
  subtleSurface: '#14FFFFFF',
  divider: '#14FFFFFF',
  textPrimary: '#E6FFFFFF',
  textSecondary: '#99FFFFFF',
  textTertiary: '#73FFFFFF',
  primary: '#5C93FF',
  onPrimary: '#101114',
  primarySoft: '#24317AF7',
  primaryShadow: '#40317AF7',
  warning: '#FF9838',
  warningSoft: '#24FF9838',
  success: '#26C281',
  successSoft: '#2426C281',
  danger: '#FF5A45',
  onDanger: '#101114',
  dangerSoft: '#24FF5A45'
};

export function getThemePalette(isDark: boolean): ThemePalette {
  return isDark ? DARK_PALETTE : LIGHT_PALETTE;
}

export function triggerSoftHaptic(): void {
  try {
    vibrator.startVibration(
      { type: 'preset', effectId: 'haptic.effect.soft', count: 1 },
      { id: 0, usage: 'touch' }
    );
  } catch {
    // Ignore on devices without preset haptic motor
  }
}
