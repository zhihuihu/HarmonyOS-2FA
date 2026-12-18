import { getThemePalette, ThemePalette } from '../theme/AppTheme';
import { VaultStore } from '../services/VaultStore';

@Component
export struct LockOverlay {
  private readonly store: VaultStore = VaultStore.getInstance();
  @StorageLink('isDarkMode') isDarkMode: boolean = false;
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
    return getThemePalette(this.isDarkMode);
  }

  private async handleUnlock(): Promise<void> {
    if (this.isAuthenticating || !this.isVaultLocked) {
      return;
    }
    this.isAuthenticating = true;
    this.store.beginExternalSystemFlow();
    try {
      const outcome = await this.store.auth.authenticateDetailed('验证身份以解锁玄匣2FA');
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
      Column({ space: 16 }) {
        Image($r('app.media.app_icon'))
          .width(76)
          .height(76)
          .borderRadius(20)

        Text('玄匣2FA已锁定')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .margin({ top: 4 })

        if (this.isVaultLocked) {
          Button(this.isAuthenticating ? '正在验证…' : '验证身份解锁')
            .width(200)
            .height(48)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().onPrimary)
            .backgroundColor(this.palette().primary)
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
      .backgroundColor(this.palette().pageBg)
      .accessibilityLevel('yes')
      .hitTestBehavior(HitTestMode.Default)
      .onClick(() => {
        // Intercept background touches without blocking the unlock button
      })
    }
  }
}
