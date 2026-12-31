import { curves } from '@kit.ArkUI';
import { generateOtpSnapshot, resolveBrandVisual } from '@zerokey/core';
import type { BrandVisual, OtpAccount, OtpCodeSnapshot } from '@zerokey/core';
import {
  getBrandTintColor,
  getThemePalette,
  supportsNumericFlip,
  ThemePalette
} from '../theme/AppTheme';
import { resolveBrandIconResource } from './BrandIconResolver';

/**
 * Compact OTP account card.
 * Tap to copy; swipe left or long-press for actions.
 */
@Component
export struct OtpCard {
  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('uiStyle') uiStyle: string = 'classic';

  @Prop account: OtpAccount;
  @Prop @Watch('onNowMsChanged') nowMs: number = Date.now();

  @State private justCopied: boolean = false;
  @State private justRotated: boolean = false;
  @State private codeSlideX: number = 0;
  @State private codeScale: number = 1;
  @State private hotpStepping: boolean = false;
  @State private copyBounceTrigger: number = 0;
  @State private hotpBounceTrigger: number = 0;

  private copyTimerId: number = -1;
  private rotateTimerId: number = -1;
  private rotateAnimFrameId: number = -1;
  private lastTrackedCode: string = '';
  private lastTrackedAccountId: string = '';
  private readonly numericFlipEnabled: boolean = supportsNumericFlip();

  onCopyRequest: (code: string, label: string) => Promise<boolean> = async () => false;
  onStepHotp: (account: OtpAccount) => Promise<boolean> = async () => false;

  aboutToAppear(): void {
    this.lastTrackedAccountId = this.account.id;
    this.lastTrackedCode = this.getSnapshot().code;
  }

  aboutToDisappear(): void {
    this.clearTimers();
  }

  onNowMsChanged(): void {
    const snap = this.getSnapshot();
    if (this.lastTrackedAccountId !== this.account.id) {
      this.lastTrackedAccountId = this.account.id;
      this.lastTrackedCode = snap.code;
      return;
    }
    if (this.lastTrackedCode.length > 0 && snap.code !== this.lastTrackedCode) {
      this.lastTrackedCode = snap.code;
      this.triggerCodeHandoverMotion();
    } else if (this.lastTrackedCode.length === 0) {
      this.lastTrackedCode = snap.code;
    }
  }

  private triggerCodeHandoverMotion(): void {
    if (this.rotateTimerId !== -1) {
      clearTimeout(this.rotateTimerId);
      this.rotateTimerId = -1;
    }
    if (this.rotateAnimFrameId !== -1) {
      clearTimeout(this.rotateAnimFrameId);
      this.rotateAnimFrameId = -1;
    }
    this.justRotated = true;
    this.codeSlideX = 18;
    this.codeScale = 0.94;
    this.rotateAnimFrameId = setTimeout(() => {
      this.rotateAnimFrameId = -1;
      try {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.36, 0.82) }, () => {
          this.codeSlideX = 0;
          this.codeScale = 1;
        });
      } catch {
        this.codeSlideX = 0;
        this.codeScale = 1;
      }
    }, 16);
    this.rotateTimerId = setTimeout(() => {
      this.justRotated = false;
      this.rotateTimerId = -1;
    }, 680);
  }

  private clearTimers(): void {
    if (this.copyTimerId !== -1) {
      clearTimeout(this.copyTimerId);
      this.copyTimerId = -1;
    }
    if (this.rotateTimerId !== -1) {
      clearTimeout(this.rotateTimerId);
      this.rotateTimerId = -1;
    }
    if (this.rotateAnimFrameId !== -1) {
      clearTimeout(this.rotateAnimFrameId);
      this.rotateAnimFrameId = -1;
    }
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode, this.uiStyle);
  }

  private isLuminous(): boolean {
    return this.uiStyle === 'luminous';
  }

  private getCardBorderColor(): string {
    const p = this.palette();
    if (!p.isLuminous) {
      return '#00000000';
    }
    if (this.isUrgent()) {
      return p.urgentBorder;
    }
    if (this.account.isPinned) {
      return p.pinnedBorder;
    }
    return p.cardBorder;
  }

  private getProgressPercent(): string {
    const snap = this.getSnapshot();
    const total = snap.period > 0 ? snap.period : 30;
    const pct = Math.max(0, Math.min(100, (snap.remainingSeconds / total) * 100));
    return `${pct.toFixed(1)}%`;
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

  private isImminent(): boolean {
    return this.account.type !== 'HOTP' && this.getSnapshot().remainingSeconds <= 2;
  }

  private getMainCodeColor(): string {
    const p = this.palette();
    if (this.justRotated) {
      return p.primary;
    }
    if (this.isUrgent()) {
      return p.danger;
    }
    return p.textPrimary;
  }

  private handleCardTap(): void {
    this.handleCopy();
  }

  private async handleCopy(): Promise<void> {
    const liveSnap = generateOtpSnapshot(this.account, Date.now());
    const label = this.account.issuer || this.account.accountName || '验证码';
    const ok = await this.onCopyRequest(liveSnap.code, label);
    if (ok) {
      this.justCopied = true;
      this.copyBounceTrigger++;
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
        this.hotpBounceTrigger++;
      }
    } finally {
      this.hotpStepping = false;
    }
  }

  build() {
    Stack({ alignContent: Alignment.BottomStart }) {
      Column({ space: this.isLuminous() ? 9 : 6 }) {
        Row({ space: this.isLuminous() ? 11 : 10 }) {
          if (this.getIconResource() !== null) {
            Image(this.getIconResource() as Resource)
              .width(this.isLuminous() ? 40 : 36)
              .height(this.isLuminous() ? 40 : 36)
              .borderRadius(this.isLuminous() ? 12 : 10)
              .clip(true)
              .objectFit(ImageFit.Cover)
              .shadow(
                this.isLuminous()
                  ? { radius: 8, color: '#1A0F172A', offsetX: 0, offsetY: 3 }
                  : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
              )
          } else {
            Stack({ alignContent: Alignment.Center }) {
              Row()
                .width(this.isLuminous() ? 40 : 36)
                .height(this.isLuminous() ? 40 : 36)
                .borderRadius(this.isLuminous() ? 12 : 10)
                .backgroundColor(this.getVisual().accentColor)
              Text(this.getVisual().badgeText)
                .fontSize(this.getVisual().badgeText.length > 2 ? 11 : 15)
                .fontWeight(FontWeight.Bold)
                .fontColor('#FFFFFF')
            }
            .shadow(
              this.isLuminous()
                ? { radius: 8, color: '#1A0F172A', offsetX: 0, offsetY: 3 }
                : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
            )
          }

          Column({ space: this.isLuminous() ? 2 : 1 }) {
            Row({ space: this.isLuminous() ? 6 : 5 }) {
              Text(this.account.issuer || '未命名服务')
                .fontSize(15)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette().textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .constraintSize({ maxWidth: '76%' })

              if (this.account.isPinned) {
                if (this.isLuminous()) {
                  Row({ space: 2 }) {
                    SymbolGlyph($r('sys.symbol.pin_fill'))
                      .fontSize(9)
                      .fontColor([this.palette().primary])
                    Text('置顶')
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().primary)
                  }
                  .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                  .backgroundColor(this.palette().primarySoft)
                  .borderRadius(6)
                } else {
                  Row()
                    .width(6)
                    .height(6)
                    .borderRadius(3)
                    .backgroundColor(this.palette().primary)
                }
              }
            }
            .alignItems(VerticalAlign.Center)

            Text(this.account.accountName || this.account.groupName || '未分组')
              .fontSize(this.isLuminous() ? 12 : 11.5)
              .fontColor(this.palette().textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          if (this.account.type === 'HOTP') {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(15)
                .fontColor([this.palette().primary])
                .symbolEffect(
                  new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
                  this.hotpBounceTrigger
                )
            }
            .width(this.isLuminous() ? 34 : 32)
            .height(this.isLuminous() ? 34 : 32)
            .backgroundColor(this.palette().primarySoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
            .enabled(!this.hotpStepping)
            .accessibilityText(`生成下一码，${this.account.issuer || this.account.accountName}`)
            .onClick(() => {
              this.handleHotpNext();
            })
          } else {
            Stack({ alignContent: Alignment.Center }) {
              Progress({
                value: this.getSnapshot().remainingSeconds,
                total: this.getSnapshot().period,
                type: ProgressType.Ring
              })
                .width(this.isLuminous() ? 32 : 28)
                .height(this.isLuminous() ? 32 : 28)
                .color(this.getTimerColor())
                .backgroundColor(this.palette().subtleSurface)
                .style({ strokeWidth: this.isLuminous() ? 2.8 : 2.5, enableSmoothEffect: true })
              Text(`${this.getSnapshot().remainingSeconds}`)
                .fontSize(this.isLuminous() ? 10.5 : 10)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.getTimerColor())
                .contentTransition(
                  this.numericFlipEnabled
                    ? new NumericTextTransition({ flipDirection: FlipDirection.DOWN, enableBlur: false })
                    : undefined
                )
            }
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row() {
          Text(this.getSpacedCode())
            .fontSize(
              this.isLuminous()
                ? (this.account.digits >= 8 ? 25 : 30)
                : (this.account.digits >= 8 ? 23 : 27)
            )
            .fontWeight(FontWeight.Bold)
            .fontColor(this.getMainCodeColor())
            .opacity(!this.justRotated && this.isImminent() ? 0.78 : 1)
            .animation({ duration: 420, curve: Curve.EaseOut })
            .letterSpacing(this.isLuminous() ? 1.6 : 1.4)
            .fontFeature('"tnum" on')
            .translate({ x: this.codeSlideX })
            .scale({ x: this.codeScale, y: this.codeScale, centerX: 0 })
            .contentTransition(
              this.numericFlipEnabled && this.account.type !== 'STEAM'
                ? new NumericTextTransition({ flipDirection: FlipDirection.UP, enableBlur: true })
                : undefined
            )
            .layoutWeight(1)

          if (this.justCopied) {
            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.checkmark'))
                .fontSize(12)
                .fontColor([this.palette().success])
                .symbolEffect(
                  new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
                  this.copyBounceTrigger
                )
              Text('已复制')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().success)
            }
            .padding({ left: 8, right: 10, top: 4, bottom: 4 })
            .backgroundColor(this.palette().successSoft)
            .borderRadius(12)
            .transition(
              TransitionEffect.asymmetric(
                TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.85, y: 0.85 })),
                TransitionEffect.OPACITY
              ).animation({ curve: curves.springMotion() })
            )
          } else if (this.isUrgent()) {
            Row({ space: 5 }) {
              Text('下一码')
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().primary)
                .opacity(0.85)
              Text(this.getSnapshot().formattedNextCode)
                .fontSize(12.5)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette().primary)
                .fontFeature('"tnum" on')
            }
            .padding({ left: 8, right: 9, top: 4, bottom: 4 })
            .backgroundColor(this.palette().primarySoft)
            .borderRadius(11)
            .alignItems(VerticalAlign.Center)
            .scale({ x: this.isImminent() ? 1.04 : 1, y: this.isImminent() ? 1.04 : 1 })
            .animation({ curve: curves.springMotion(0.36, 0.82) })
            .transition(
              TransitionEffect.asymmetric(
                TransitionEffect.OPACITY
                  .combine(TransitionEffect.translate({ x: 16 }))
                  .combine(TransitionEffect.scale({ x: 0.9, y: 0.9 })),
                TransitionEffect.OPACITY
                  .combine(TransitionEffect.translate({ x: -44 }))
                  .combine(TransitionEffect.scale({ x: 1.06, y: 1.06 }))
              ).animation({ curve: curves.springMotion(0.36, 0.84) })
            )
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({
        left: this.isLuminous() ? 15 : 14,
        right: this.isLuminous() ? 15 : 14,
        top: this.isLuminous() ? 13 : 10,
        bottom: this.isLuminous() ? 12 : 10
      })

      if (this.isLuminous() && this.account.type !== 'HOTP') {
        Row()
          .width(this.getProgressPercent())
          .height(2.5)
          .backgroundColor(this.getTimerColor())
          .opacity(0.72)
          .borderRadius({ topRight: 2, bottomRight: 2 })
          .animation({ duration: 350, curve: Curve.Linear })
      }
    }
    .width('100%')
    .backgroundColor(this.palette().cardBg)
    .linearGradient(
      this.isLuminous()
        ? {
            angle: 128,
            colors: [
              [getBrandTintColor(this.getVisual().accentColor, this.isDarkMode), 0.0],
              ['#00000000', 0.56]
            ]
          }
        : undefined
    )
    .borderRadius(this.palette().cardRadius)
    .clip(true)
    .border(
      this.isLuminous()
        ? { width: 0.8, color: this.getCardBorderColor() }
        : { width: 0, color: '#00000000' }
    )
    .shadow(
      this.isLuminous()
        ? { radius: 16, color: this.palette().cardShadow, offsetX: 0, offsetY: 4 }
        : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
    )
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.975 })
    .onClick(() => {
      this.handleCardTap();
    })
  }
}
