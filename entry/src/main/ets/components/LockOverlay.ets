import { getThemePalette, ThemePalette } from '../theme/AppTheme';
import { VaultStore } from '../services/VaultStore';

@Component
export struct LockOverlay {
  private readonly store: VaultStore = VaultStore.getInstance();
  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('uiStyle') uiStyle: string = 'classic';
  @StorageLink('isVaultLocked') @Watch('onLockVisualStateChanged') isVaultLocked: boolean = false;
  @StorageLink('isBackgroundBlur') @Watch('onLockVisualStateChanged') isBackgroundBlur: boolean = false;

  @State private isAuthenticating: boolean = false;
  private autoPromptTimerId: number = -1;

  aboutToAppear(): void {
    this.scheduleAutoUnlockIfNeeded();
  }

  aboutToDisappear(): void {
    if (this.autoPromptTimerId !== -1) {
      clearTimeout(this.autoPromptTimerId);
      this.autoPromptTimerId = -1;
    }
  }

  onLockVisualStateChanged(): void {
    this.scheduleAutoUnlockIfNeeded();
  }

  private scheduleAutoUnlockIfNeeded(): void {
    if (!this.isVaultLocked || this.isBackgroundBlur || this.isAuthenticating) {
      return;
    }
    if (!this.store.tryClaimAutoUnlockPrompt()) {
      return;
    }
    if (this.autoPromptTimerId !== -1) {
      clearTimeout(this.autoPromptTimerId);
    }
    this.autoPromptTimerId = setTimeout(() => {
      this.autoPromptTimerId = -1;
      if (this.isVaultLocked && !this.isBackgroundBlur && !this.isAuthenticating) {
        this.handleUnlock();
      }
    }, 220);
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode, this.uiStyle);
  }

  private isLuminous(): boolean {
    return this.uiStyle === 'luminous';
  }

  private async handleUnlock(): Promise<void> {
    if (this.isAuthenticating || !this.isVaultLocked) {
      return;
    }
    this.isAuthenticating = true;
    this.store.beginExternalSystemFlow();
    try {
      const outcome = await this.store.auth.authenticateDetailed('验证身份以解锁知护2FA');
      if (outcome === 'success') {
        AppStorage.setOrCreate<boolean>('isVaultLocked', false);
      } else if (outcome === 'no_credential') {
        try {
          this.getUIContext().getPromptAction().showToast({ message: '请先在系统设置中设置设备解锁方式' });
        } catch {}
      } else if (outcome === 'failed') {
        try {
          this.getUIContext().getPromptAction().showToast({ message: '身份验证未通过，请重试' });
        } catch {}
      }
    } finally {
      this.isAuthenticating = false;
      this.store.endExternalSystemFlow();
    }
  }

  build() {
    if (this.isVaultLocked || this.isBackgroundBlur) {
      Stack({ alignContent: Alignment.Top }) {
        if (this.isLuminous()) {
          Row()
            .width('100%')
            .height(280)
            .linearGradient({
              angle: 180,
              colors: [
                [this.palette().ambientCloudTop, 0.0],
                [this.palette().ambientMid, 0.45],
                ['#00000000', 1.0]
              ]
            })
            .hitTestBehavior(HitTestMode.None)
        }

        Column({ space: this.isLuminous() ? 12 : 16 }) {
          if (this.isLuminous()) {
            Stack({ alignContent: Alignment.Center }) {
              Row()
                .width(128)
                .height(128)
                .borderRadius(64)
                .radialGradient({
                  center: ['50%', '50%'],
                  radius: 64,
                  colors: [
                    [this.isDarkMode ? '#425C93FF' : '#2E0A59F7', 0.0],
                    [this.isDarkMode ? '#145C93FF' : '#0D0A59F7', 0.56],
                    ['#00000000', 1.0]
                  ]
                })
              Row()
                .width(100)
                .height(100)
                .borderRadius(50)
                .border({
                  width: 1,
                  color: this.isDarkMode ? '#335C93FF' : '#1F0A59F7'
                })
              Image($r('app.media.app_icon'))
                .width(76)
                .height(76)
                .borderRadius(22)
                .shadow({ radius: 24, color: this.palette().primaryShadow, offsetX: 0, offsetY: 10 })
            }
            .width(128)
            .height(128)
          } else {
            Image($r('app.media.app_icon'))
              .width(76)
              .height(76)
              .borderRadius(20)
          }

          Text('知护2FA已锁定')
            .fontSize(this.isLuminous() ? 21 : 20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .margin({ top: this.isLuminous() ? 2 : 4 })

          if (this.isLuminous()) {
            Text('硬件安全芯片保护中 · 验证身份查看验证码')
              .fontSize(12.5)
              .fontColor(this.palette().textSecondary)
              .textAlign(TextAlign.Center)
          }

          if (this.isVaultLocked) {
            Button(this.isAuthenticating ? '正在验证…' : '验证身份解锁')
              .width(this.isLuminous() ? 210 : 200)
              .height(48)
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().onPrimary)
              .backgroundColor(this.palette().primary)
              .linearGradient(
                this.isLuminous()
                  ? {
                      angle: 135,
                      colors: [
                        [this.palette().primaryGradStart, 0.0],
                        [this.palette().primaryGradEnd, 1.0]
                      ]
                    }
                  : undefined
              )
              .shadow(
                this.isLuminous()
                  ? { radius: 16, color: this.palette().primaryShadow, offsetX: 0, offsetY: 6 }
                  : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
              )
              .borderRadius(24)
              .margin({ top: 12 })
              .enabled(!this.isAuthenticating)
              .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.96 })
              .onClick(() => {
                this.handleUnlock();
              })
          }
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().pageBg)
      .accessibilityLevel('yes')
      .hitTestBehavior(HitTestMode.Default)
      .onClick(() => {
        // Intercept background touches without blocking the unlock button
      })
    }
  }
}
