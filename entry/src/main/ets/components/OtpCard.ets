import { curves } from '@kit.ArkUI';
import { generateOtpSnapshot, resolveBrandVisual } from '@zerokey/core';
import type { BrandVisual, OtpAccount, OtpCodeSnapshot } from '@zerokey/core';
import { getThemePalette, supportsNumericFlip, ThemePalette } from '../theme/AppTheme';
import { resolveBrandIconResource } from './BrandIconResolver';

/**
 * Compact OTP account card.
 * Tap to copy (or reveal when masked); swipe left or long-press for actions.
 */
@Component
export struct OtpCard {
  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('hideSessionEpoch') @Watch('onHideEpochChanged') hideSessionEpoch: number = 0;

  @Prop account: OtpAccount;
  @Prop @Watch('onNowMsChanged') nowMs: number = Date.now();
  @Prop hideByDefault: boolean = false;

  @State private revealed: boolean = false;
  @State private justCopied: boolean = false;
  @State private justRotated: boolean = false;
  @State private codeSlideX: number = 0;
  @State private codeScale: number = 1;
  @State private hotpStepping: boolean = false;
  @State private copyBounceTrigger: number = 0;
  @State private hotpBounceTrigger: number = 0;

  private revealTimerId: number = -1;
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

  onHideEpochChanged(): void {
    this.clearReveal();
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
      if (!this.isHidden()) {
        this.triggerCodeHandoverMotion();
      }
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
    if (this.revealTimerId !== -1) {
      clearTimeout(this.revealTimerId);
      this.revealTimerId = -1;
    }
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

  private isImminent(): boolean {
    return this.account.type !== 'HOTP' && this.getSnapshot().remainingSeconds <= 2;
  }

  private getMainCodeColor(): string {
    const p = this.palette();
    if (this.isHidden()) {
      return p.textPrimary;
    }
    if (this.justRotated) {
      return p.primary;
    }
    if (this.isUrgent()) {
      return p.danger;
    }
    return p.textPrimary;
  }

  private handleCardTap(): void {
    if (this.isHidden()) {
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
    Column({ space: 6 }) {
      Row({ space: 10 }) {
        if (this.getIconResource() !== null) {
          Image(this.getIconResource() as Resource)
            .width(36)
            .height(36)
            .borderRadius(10)
            .clip(true)
            .objectFit(ImageFit.Cover)
        } else {
          Stack({ alignContent: Alignment.Center }) {
            Row()
              .width(36)
              .height(36)
              .borderRadius(10)
              .backgroundColor(this.getVisual().accentColor)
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

          Text(this.account.accountName || this.account.groupName || '未分组')
            .fontSize(11.5)
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        if (this.account.type === 'HOTP') {
          if (!this.isHidden()) {
            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(15)
                .fontColor([this.palette().primary])
                .symbolEffect(
                  new BounceSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
                  this.hotpBounceTrigger
                )
            }
            .width(32)
            .height(32)
            .backgroundColor(this.palette().primarySoft)
            .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.9 })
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
              .style({ strokeWidth: 2.5, enableSmoothEffect: true })
            Text(`${this.getSnapshot().remainingSeconds}`)
              .fontSize(10)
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
        Text(this.isHidden() ? this.getMaskedCode() : this.getSpacedCode())
          .fontSize(this.account.digits >= 8 ? 23 : 27)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.getMainCodeColor())
          .opacity(!this.isHidden() && !this.justRotated && this.isImminent() ? 0.78 : 1)
          .animation({ duration: 420, curve: Curve.EaseOut })
          .letterSpacing(1.4)
          .fontFeature('"tnum" on')
          .translate({ x: this.codeSlideX })
          .scale({ x: this.codeScale, y: this.codeScale, centerX: 0 })
          .contentTransition(
            this.numericFlipEnabled && !this.isHidden() && this.account.type !== 'STEAM'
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
          .padding({ left: 8, right: 9, top: 4, bottom: 4 })
          .backgroundColor(this.palette().successSoft)
          .borderRadius(12)
          .transition(
            TransitionEffect.asymmetric(
              TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.85, y: 0.85 })),
              TransitionEffect.OPACITY
            ).animation({ curve: curves.springMotion() })
          )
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
          .borderRadius(10)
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
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
    .onClick(() => {
      this.handleCardTap();
    })
  }
}
