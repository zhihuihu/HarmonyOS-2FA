import { getThemePalette, ThemePalette } from '../theme/AppTheme';
import { VaultStore } from '../services/VaultStore';

@Component
export struct LockOverlay {
  private readonly store: VaultStore = VaultStore.getInstance();
  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('isBackgroundBlur') isBackgroundBlur: boolean = false;

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private async handleUnlock(): Promise<void> {
    this.store.beginExternalSystemFlow();
    try {
      const outcome = await this.store.auth.authenticateDetailed('验证身份以解锁2FA密钥');
      if (outcome === 'success') {
        AppStorage.setOrCreate<boolean>('isVaultLocked', false);
      } else if (outcome === 'no_credential') {
        try {
          this.getUIContext().getPromptAction().showToast({ message: '请先在系统设置中设置设备解锁方式' });
        } catch {}
      } else if (outcome === 'failed') {
        try {
          this.getUIContext().getPromptAction().showToast({ message: '身份验证未通过' });
        } catch {}
      }
    } finally {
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

        Text('2FA密钥已锁定')
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .margin({ top: 4 })

        if (this.isVaultLocked) {
          Button('验证身份解锁')
            .width(200)
            .height(48)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().onPrimary)
            .backgroundColor(this.palette().primary)
            .borderRadius(24)
            .margin({ top: 12 })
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
      .hitTestBehavior(HitTestMode.Block)
    }
  }
}
