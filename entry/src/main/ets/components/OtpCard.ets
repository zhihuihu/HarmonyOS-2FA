import { generateOtpSnapshot, resolveBrandVisual } from '@zerokey/core';
import type { BrandVisual, OtpAccount, OtpCodeSnapshot } from '@zerokey/core';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';
import { resolveBrandIconResource } from './BrandIconResolver';

/**
 * 2FAS + Ente Auth + HarmonyOS 7 flagship OTP token card:
 * - Vibrant 46x46 brand logo tile
 * - Zero cluttered row buttons (full-card tap to copy, left-swipe / long-press for actions)
 * - Sculptural 34fp spaced monospace digits + sleek circular ring timer + Ente-style last-5s next-code whisper
 */
@Component
export struct OtpCard {
  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('hideSessionEpoch') @Watch('onHideEpochChanged') hideSessionEpoch: number = 0;

  @Prop account: OtpAccount;
  @Prop nowMs: number = Date.now();
  @Prop hideByDefault: boolean = false;

  @State private revealed: boolean = false;
  @State private justCopied: boolean = false;
  @State private isPressed: boolean = false;
  @State private hotpStepping: boolean = false;

  private revealTimerId: number = -1;
  private copyTimerId: number = -1;

  onCopyRequest: (code: string, label: string) => Promise<boolean> = async () => false;
  onMoreClick: (account: OtpAccount) => void = () => {};
  onStepHotp: (account: OtpAccount) => Promise<boolean> = async () => false;

  aboutToDisappear(): void {
    this.clearTimers();
  }

  onHideEpochChanged(): void {
    this.clearReveal();
  }

  private clearTimers(): void {
    if (this.revealTimerId !== -1) {
      clearTimeout(this.revealTimerId);
      this.revealTimerId = -1;
    }
    if (this.copyTimerId !== -1) {
      clearTimeout(this.copyTimerId);
      this.copyTimerId = -1;
    }
  }

  private clearReveal(): void {
    if (this.revealTimerId !== -1) {
      clearTimeout(this.revealTimerId);
      this.revealTimerId = -1;
    }
    this.revealed = false;
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private getVisual(): BrandVisual {
    return resolveBrandVisual(this.account.issuer, this.account.accountName);
  }

  private getIconResource(): Resource | null {
    const direct = resolveBrandIconResource(this.account.iconKey);
    if (direct !== null) {
      return direct;
    }
    return resolveBrandIconResource(this.getVisual().iconKey);
  }

  private getSnapshot(): OtpCodeSnapshot {
    return generateOtpSnapshot(this.account, this.nowMs);
  }

  private isHidden(): boolean {
    return this.hideByDefault && !this.revealed;
  }

  private getMaskedCode(): string {
    if (this.account.type === 'STEAM' || this.account.digits === 5) {
      return '• • • • •';
    }
    if (this.account.digits === 8) {
      return '••••  ••••';
    }
    return '•••  •••';
  }

  private getSpacedCode(): string {
    const raw = this.getSnapshot().code;
    if (raw.length === 6) {
      return `${raw.slice(0, 3)}  ${raw.slice(3)}`;
    }
    if (raw.length === 8) {
      return `${raw.slice(0, 4)}  ${raw.slice(4)}`;
    }
    return raw;
  }

  private getTimerColor(): string {
    const p = this.palette();
    if (this.account.type === 'HOTP') {
      return p.primary;
    }
    const rem = this.getSnapshot().remainingSeconds;
    if (rem <= 5) {
      return p.danger;
    }
    if (rem <= 10) {
      return p.warning;
    }
    return p.primary;
  }

  private isUrgent(): boolean {
    return this.account.type !== 'HOTP' && this.getSnapshot().remainingSeconds <= 5;
  }

  private handleCardTap(): void {
    if (this.isHidden()) {
      // Reveal for 10s WITHOUT touching clipboard (second tap copies)
      triggerSoftHaptic();
      this.revealed = true;
      if (this.revealTimerId !== -1) {
        clearTimeout(this.revealTimerId);
      }
      this.revealTimerId = setTimeout(() => {
        this.revealed = false;
        this.revealTimerId = -1;
      }, 10000);
      return;
    }
    this.handleCopy();
  }

  private async handleCopy(): Promise<void> {
    const liveSnap = generateOtpSnapshot(this.account, Date.now());
    const label = this.account.issuer || this.account.accountName || '验证码';
    const ok = await this.onCopyRequest(liveSnap.code, label);
    if (ok) {
      triggerSoftHaptic();
      this.justCopied = true;
      if (this.copyTimerId !== -1) {
        clearTimeout(this.copyTimerId);
      }
      this.copyTimerId = setTimeout(() => {
        this.justCopied = false;
        this.copyTimerId = -1;
      }, 1500);
    }
  }

  private async handleHotpNext(): Promise<void> {
    if (this.hotpStepping) {
      return;
    }
    this.hotpStepping = true;
    try {
      const ok = await this.onStepHotp(this.account);
      if (ok) {
        triggerSoftHaptic();
      }
    } finally {
      this.hotpStepping = false;
    }
  }

  build() {
    Column({ space: 6 }) {
      // Row 1: Compact 36x36 Brand Tile + Issuer/Account + Sleek Ring Timer (or HOTP Refresh)
      Row({ space: 10 }) {
        if (this.getIconResource() !== null) {
          Image(this.getIconResource() as Resource)
            .width(36)
            .height(36)
            .borderRadius(10)
            .objectFit(ImageFit.Cover)
            .shadow({ radius: 6, color: '#140F172A', offsetY: 2 })
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(36)
              .height(36)
              .borderRadius(10)
              .backgroundColor(this.getVisual().accentColor)
              .shadow({ radius: 6, color: '#1A0F172A', offsetY: 2 })
            Text(this.getVisual().badgeText)
              .fontSize(this.getVisual().badgeText.length > 2 ? 11 : 15)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
          }
        }

        Column({ space: 1 }) {
          Row({ space: 5 }) {
            Text(this.account.issuer || '未命名服务')
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .constraintSize({ maxWidth: '80%' })

            if (this.account.isPinned) {
              Row()
                .width(6)
                .height(6)
                .borderRadius(3)
                .backgroundColor(this.palette().primary)
            }
          }
          .alignItems(VerticalAlign.Center)

          Text(this.account.accountName || this.account.groupName)
            .fontSize(11.5)
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        // Right-aligned Ring Countdown or HOTP Next Circle
        if (this.account.type === 'HOTP') {
          if (!this.isHidden()) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(15)
                .fontColor([this.palette().primary])
            }
            .width(30)
            .height(30)
            .backgroundColor(this.palette().primarySoft)
            .enabled(!this.hotpStepping)
            .accessibilityText(`生成下一码，${this.account.issuer || this.account.accountName}`)
            .onClick(() => {
              this.handleHotpNext();
            })
          }
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Progress({
              value: this.getSnapshot().remainingSeconds,
              total: this.getSnapshot().period,
              type: ProgressType.Ring
            })
              .width(28)
              .height(28)
              .color(this.getTimerColor())
              .backgroundColor(this.palette().subtleSurface)
              .style({ strokeWidth: 2.5 })
            Text(`${this.getSnapshot().remainingSeconds}`)
              .fontSize(10)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.getTimerColor())
          }
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      // Row 2: Compact Crisp Monospace Digits + Instant Copy Pill / Next-Code Whisper
      Row() {
        Text(this.isHidden() ? this.getMaskedCode() : this.getSpacedCode())
          .fontSize(this.account.digits >= 8 ? 23 : 27)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.isUrgent() && !this.isHidden() ? this.palette().danger : this.palette().textPrimary)
          .letterSpacing(1.4)
          .fontFeature('"tnum" on')
          .layoutWeight(1)

        if (this.justCopied) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.checkmark'))
              .fontSize(12)
              .fontColor([this.palette().success])
            Text('已复制')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().success)
          }
          .padding({ left: 8, right: 9, top: 4, bottom: 4 })
          .backgroundColor(this.palette().successSoft)
          .borderRadius(12)
          .transition(TransitionEffect.OPACITY.animation({ duration: 160 }))
        } else if (this.isHidden()) {
          Row({ space: 4 }) {
            SymbolGlyph($r('sys.symbol.eye'))
              .fontSize(12)
              .fontColor([this.palette().primary])
            Text('轻触查看')
              .fontSize(11)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
          }
          .padding({ left: 8, right: 9, top: 3, bottom: 3 })
          .backgroundColor(this.palette().primarySoft)
          .borderRadius(11)
        } else if (this.isUrgent()) {
          Row({ space: 4 }) {
            Text('下一码')
              .fontSize(10)
              .fontColor(this.palette().textTertiary)
            Text(this.getSnapshot().formattedNextCode)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().warning)
              .fontFeature('"tnum" on')
          }
          .alignItems(VerticalAlign.Center)
        } else if (this.hideByDefault && this.revealed) {
          Text('再点复制')
            .fontSize(11)
            .fontColor(this.palette().textTertiary)
        }
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .padding({ left: 14, right: 14, top: 10, bottom: 10 })
    .backgroundColor(this.palette().cardBg)
    .borderRadius(16)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .shadow({ radius: 8, color: this.palette().cardShadow, offsetX: 0, offsetY: 2 })
    .scale({ x: this.isPressed ? 0.975 : 1, y: this.isPressed ? 0.975 : 1 })
    .animation({ duration: 130, curve: Curve.FastOutSlowIn })
    .onTouch((event: TouchEvent) => {
      if (event.type === TouchType.Down) {
        this.isPressed = true;
      } else if (event.type === TouchType.Up || event.type === TouchType.Cancel) {
        this.isPressed = false;
      }
    })
    .onClick(() => {
      this.handleCardTap();
    })
    .gesture(
      LongPressGesture({ repeat: false, duration: 420 })
        .onAction(() => {
          triggerSoftHaptic();
          this.onMoreClick(this.account);
        })
    )
  }
}
