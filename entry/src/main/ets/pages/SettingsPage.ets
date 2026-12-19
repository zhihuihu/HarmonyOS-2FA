import { bundleManager } from '@kit.AbilityKit';
import { GroupManagerView, groupManagerSheetOptions } from '../components/GroupManagerView';
import { LockOverlay } from '../components/LockOverlay';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { AppSettings, VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

function resolveAppVersionName(): string {
  try {
    const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
    return info.versionName || '1.1.0';
  } catch {
    return '1.1.0';
  }
}

@Entry
@Component
struct SettingsPage {
  private readonly store: VaultStore = VaultStore.getInstance();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('vaultRevision') @Watch('syncState') vaultRevision: number = 0;

  @State settings: AppSettings = this.store.getSettings();
  @State trashCount: number = this.store.getTrashAccounts().length;
  @State groupCount: number = this.store.getAllGroups().length;
  @State showGroupManagerSheet: boolean = false;
  @State showAppLockSheet: boolean = false;
  @State showCodeClipboardSheet: boolean = false;
  @State showAboutSheet: boolean = false;
  @State showWipeConfirmSheet: boolean = false;
  @State isWiping: boolean = false;
  @State isSavingSettings: boolean = false;
  @State isTogglingAppLock: boolean = false;
  private readonly appVersionName: string = resolveAppVersionName();

  onPageShow(): void {
    this.syncState();
  }

  onBackPress(): boolean {
    if (this.isVaultLocked) {
      return true;
    }
    if (this.showGroupManagerSheet) {
      this.showGroupManagerSheet = false;
      return true;
    }
    if (this.showAppLockSheet) {
      this.showAppLockSheet = false;
      return true;
    }
    if (this.showCodeClipboardSheet) {
      this.showCodeClipboardSheet = false;
      return true;
    }
    if (this.showAboutSheet) {
      this.showAboutSheet = false;
      return true;
    }
    if (this.showWipeConfirmSheet) {
      this.showWipeConfirmSheet = false;
      return true;
    }
    return false;
  }

  syncState(): void {
    this.settings = this.store.getSettings();
    this.trashCount = this.store.getTrashAccounts().length;
    this.groupCount = this.store.getAllGroups().length;
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private async saveSettings(next: AppSettings): Promise<boolean> {
    if (this.isSavingSettings) {
      return false;
    }
    this.isSavingSettings = true;
    try {
      await this.store.updateSettings(next);
      this.syncState();
      return true;
    } catch {
      this.syncState();
      this.toast('设置保存失败，请重试');
      return false;
    } finally {
      this.isSavingSettings = false;
    }
  }

  private formatLockTimeout(sec: number): string {
    if (sec <= 0) {
      return '立即';
    }
    if (sec < 60) {
      return `${sec} 秒`;
    }
    return `${Math.round(sec / 60)} 分钟`;
  }

  private async handleToggleAppLock(targetState: boolean): Promise<void> {
    if (this.isTogglingAppLock || this.settings.biometricLockEnabled === targetState) {
      return;
    }
    if (targetState && !this.store.auth.canUseDeviceAuth()) {
      this.toast('请先在系统设置中设置设备解锁方式（密码、人脸或指纹）');
      this.syncState();
      return;
    }
    this.isTogglingAppLock = true;
    this.store.beginExternalSystemFlow();
    try {
      const outcome = await this.store.auth.authenticateDetailed(
        targetState ? '验证身份以开启应用锁' : '验证身份以关闭应用锁'
      );
      if (outcome !== 'success') {
        if (outcome === 'failed') {
          this.toast('身份验证未通过');
        }
        this.syncState();
        return;
      }
      triggerSoftHaptic();
      const next = this.store.getSettings();
      next.biometricLockEnabled = targetState;
      if (await this.saveSettings(next)) {
        this.toast(targetState ? '已开启应用锁' : '已关闭应用锁');
      }
    } finally {
      this.isTogglingAppLock = false;
      this.store.endExternalSystemFlow();
    }
  }

  private async handleSelectLockTimeout(seconds: number): Promise<void> {
    if (this.settings.lockTimeoutSeconds === seconds) {
      return;
    }
    const next = this.store.getSettings();
    next.lockTimeoutSeconds = seconds;
    if (await this.saveSettings(next)) {
      triggerSoftHaptic();
    }
  }

  @Builder
  AppLockSheet() {
    Column({ space: 16 }) {
      SheetHeader({ title: '应用锁', onClose: () => { this.showAppLockSheet = false; } })

      Row() {
        Column({ space: 2 }) {
          Text('开启应用锁').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
          Text('使用锁屏密码、人脸或指纹验证身份').fontSize(12).fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.settings.biometricLockEnabled })
          .selectedColor(this.palette().primary)
          .enabled(!this.isSavingSettings && !this.isTogglingAppLock)
          .onChange((isOn: boolean) => { this.handleToggleAppLock(isOn); })
      }
      .width('100%')

      Divider().strokeWidth(0.5).color(this.palette().divider)

      Column({ space: 10 }) {
        Column({ space: 2 }) {
          Text('切后台自动锁定').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
          Text('应用退到后台超过设定时长后需要重新解锁').fontSize(12).fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')

        Row({ space: 8 }) {
          ForEach([0, 30, 60, 300], (sec: number) => {
            Button(this.formatLockTimeout(sec))
              .layoutWeight(1)
              .height(38)
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.settings.lockTimeoutSeconds === sec ? this.palette().primary : this.palette().textSecondary)
              .backgroundColor(this.settings.lockTimeoutSeconds === sec ? this.palette().primarySoft : this.palette().subtleSurface)
              .border({
                width: this.settings.lockTimeoutSeconds === sec ? 1.2 : 0,
                color: this.palette().primary
              })
              .borderRadius(10)
              .padding({ left: 4, right: 4 })
              .enabled(!this.isSavingSettings)
              .onClick(() => { this.handleSelectLockTimeout(sec); })
          }, (sec: number) => `${sec}`)
        }
        .width('100%')
      }
      .width('100%')
      .opacity(this.settings.biometricLockEnabled ? 1 : 0.5)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 24 })
  }

  private async handleTogglePrivacyScreen(isOn: boolean): Promise<void> {
    if (this.settings.privacyModeEnabled === isOn) {
      return;
    }
    const next = this.store.getSettings();
    next.privacyModeEnabled = isOn;
    if (await this.saveSettings(next)) {
      triggerSoftHaptic();
    }
  }

  private async handleConfirmWipeAll(): Promise<void> {
    if (this.isWiping) {
      return;
    }
    if (this.store.auth.canUseDeviceAuth()) {
      this.store.beginExternalSystemFlow();
      try {
        const outcome = await this.store.auth.authenticateDetailed('验证身份以清空全部本地数据');
        if (outcome !== 'success') {
          if (outcome === 'failed') {
            this.toast('身份验证未通过');
          }
          return;
        }
      } finally {
        this.store.endExternalSystemFlow();
      }
    }
    this.isWiping = true;
    try {
      await this.store.wipeAllLocalData();
      triggerSoftHaptic();
      this.showWipeConfirmSheet = false;
      this.syncState();
      this.toast('已清空全部本地数据');
      this.getUIContext().getRouter().back();
    } catch {
      this.toast('清空本地数据失败，请重试');
    } finally {
      this.isWiping = false;
    }
  }

  @Builder
  WipeDataConfirmSheet() {
    Column({ space: 14 }) {
      SheetHeader({ title: '清空本地数据', onClose: () => { this.showWipeConfirmSheet = false; } })

      Text('清空后将永久删除全部账号、回收站记录、分组及本地设置，操作无法撤销。')
        .fontSize(13)
        .fontColor(this.palette().danger)
        .lineHeight(20)
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette().dangerSoft)
        .borderRadius(12)

      Button(this.isWiping ? '正在清空…' : '确认清空')
        .width('100%')
        .height(46)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onDanger)
        .backgroundColor(this.palette().danger)
        .borderRadius(23)
        .enabled(!this.isWiping)
        .onClick(() => { this.handleConfirmWipeAll(); })

      Button('取消')
        .width('100%')
        .height(44)
        .fontSize(15)
        .fontColor(this.palette().textPrimary)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(22)
        .onClick(() => { this.showWipeConfirmSheet = false; })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 20 })
  }

  @Builder
  GroupManagerSheetBuilder() {
    GroupManagerView({ onClose: () => { this.showGroupManagerSheet = false; } })
  }

  @Builder
  CodeClipboardSheet() {
    Column({ space: 16 }) {
      SheetHeader({ title: '验证码与剪贴板', onClose: () => { this.showCodeClipboardSheet = false; } })

      Row() {
        Column({ space: 2 }) {
          Text('默认隐藏验证码').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
          Text('以掩码隐藏数字，轻触卡片后临时显示 10 秒').fontSize(12).fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.settings.hideCodesByDefault })
          .selectedColor(this.palette().primary)
          .enabled(!this.isSavingSettings)
          .onChange(async (isOn: boolean) => {
            triggerSoftHaptic();
            const next = this.store.getSettings();
            next.hideCodesByDefault = isOn;
            await this.saveSettings(next);
          })
      }
      .width('100%')

      Divider().strokeWidth(0.5).color(this.palette().divider)

      Row() {
        Column({ space: 2 }) {
          Text('自动清理剪贴板（30 秒）').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
          Text('仅在剪贴板仍是本应用写入的验证码时清理').fontSize(12).fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.settings.clipboardAutoClearSeconds > 0 })
          .selectedColor(this.palette().primary)
          .enabled(!this.isSavingSettings)
          .onChange(async (isOn: boolean) => {
            triggerSoftHaptic();
            const next = this.store.getSettings();
            next.clipboardAutoClearSeconds = isOn ? 30 : 0;
            await this.saveSettings(next);
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 24 })
  }

  @Builder
  AboutSheet() {
    Column({ space: 10 }) {
      SheetHeader({ title: '关于', onClose: () => { this.showAboutSheet = false; } })

      Image($r('app.media.app_icon'))
        .width(64)
        .height(64)
        .borderRadius(16)
        .margin({ top: 4 })

      Text('玄匣2FA')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette().textPrimary)

      Text(`版本 ${this.appVersionName}`)
        .fontSize(12)
        .fontColor(this.palette().textSecondary)

      Text('纯本地两步验证器，无网络权限，所有密钥仅保存在本机。')
        .fontSize(13)
        .fontColor(this.palette().textSecondary)
        .textAlign(TextAlign.Center)
        .lineHeight(20)
        .padding({ left: 12, right: 12, top: 4, bottom: 4 })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 24 })
  }

  build() {
    Stack() {
      Column() {
        Row({ space: 8 }) {
          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.Center }) {
              Row()
                .width(40)
                .height(40)
                .borderRadius(20)
                .backgroundColor(this.palette().subtleSurface)
              SymbolGlyph($r('sys.symbol.chevron_left'))
                .fontSize(20)
                .fontColor([this.palette().textPrimary])
            }
          }
          .width(48)
          .height(48)
          .padding(0)
          .backgroundColor(Color.Transparent)
          .accessibilityText('返回')
          .onClick(() => {
            this.getUIContext().getRouter().back();
          })

          Text('设置')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 16, top: this.safeTopVp + 6, bottom: 8 })

        Scroll() {
          Column({ space: 18 }) {
            Column({ space: 8 }) {
              Text('账号与数据')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Column({ space: 0 }) {
                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.doc_text'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('备份与迁移').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('备份、恢复和转移账号').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => {
                  this.getUIContext().getRouter().pushUrl({ url: 'pages/BackupHubPage' });
                })

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })

                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.folder'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('分组管理').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('新建、重命名或删除账号分组').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  Text(`${this.groupCount}`)
                    .fontSize(12)
                    .fontColor(this.palette().textSecondary)
                    .margin({ right: 4 })
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => { this.showGroupManagerSheet = true; })
                .bindSheet($$this.showGroupManagerSheet, this.GroupManagerSheetBuilder(),
                  groupManagerSheetOptions(this.palette().pageBg))

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })

                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.trash'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('回收站').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('已删除账号保留 30 天').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  if (this.trashCount > 0) {
                    Text(`${this.trashCount}`)
                      .fontSize(12)
                      .fontColor(this.palette().textSecondary)
                      .margin({ right: 4 })
                  }
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => {
                  this.getUIContext().getRouter().pushUrl({ url: 'pages/RecycleBinPage' });
                })
              }
              .width('100%')
              .backgroundColor(this.palette().cardBg)
              .borderRadius(16)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 8 }) {
              Text('隐私与安全')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Column({ space: 0 }) {
                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.lock_fill'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('应用锁').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('使用设备的解锁方式验证身份').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  Text(this.settings.biometricLockEnabled ? this.formatLockTimeout(this.settings.lockTimeoutSeconds) : '未开启')
                    .fontSize(13)
                    .fontColor(this.palette().textSecondary)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => { this.showAppLockSheet = true; })
                .bindSheet($$this.showAppLockSheet, this.AppLockSheet(),
                  contentSheetOptions(this.palette().cardBg))

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })

                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.key_shield_fill'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('敏感操作验证').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('查看密钥、二维码或明文导出前验证')
                      .fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.settings.sensitiveAuthEnabled })
                    .selectedColor(this.palette().primary)
                    .accessibilityText('敏感操作验证')
                    .enabled(!this.isSavingSettings)
                    .onChange(async (isOn: boolean) => {
                      const next = this.store.getSettings();
                      next.sensitiveAuthEnabled = isOn;
                      if (await this.saveSettings(next)) {
                        triggerSoftHaptic();
                      }
                    })
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })

                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.eye'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('验证码与剪贴板').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('隐藏验证码、清理剪贴板').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => { this.showCodeClipboardSheet = true; })
                .bindSheet($$this.showCodeClipboardSheet, this.CodeClipboardSheet(),
                  contentSheetOptions(this.palette().cardBg))

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })

                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.eye_slash'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('屏幕保护').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('开启后禁止截图和录屏').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  Toggle({ type: ToggleType.Switch, isOn: this.settings.privacyModeEnabled })
                    .selectedColor(this.palette().primary)
                    .accessibilityText('屏幕保护')
                    .enabled(!this.isSavingSettings)
                    .onChange((isOn: boolean) => { this.handleTogglePrivacyScreen(isOn); })
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
              }
              .width('100%')
              .backgroundColor(this.palette().cardBg)
              .borderRadius(16)
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 8 }) {
              Text('数据重置')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Row({ space: 14 }) {
                SymbolGlyph($r('sys.symbol.trash'))
                  .fontSize(20)
                  .fontColor([this.palette().danger])
                  .width(24)
                Column({ space: 2 }) {
                  Text('清空本地数据').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().danger)
                  Text('永久删除全部账号、回收站与分组').fontSize(12).fontColor(this.palette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
              }
              .width('100%')
              .padding({ left: 16, right: 14, top: 14, bottom: 14 })
              .backgroundColor(this.palette().cardBg)
              .borderRadius(16)
              .onClick(() => {
                triggerSoftHaptic();
                this.showWipeConfirmSheet = true;
              })
              .bindSheet($$this.showWipeConfirmSheet, this.WipeDataConfirmSheet(),
                contentSheetOptions(this.palette().cardBg))
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 8 }) {
              Text('关于')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Row({ space: 14 }) {
                SymbolGlyph($r('sys.symbol.info_circle'))
                  .fontSize(20)
                  .fontColor([this.palette().textPrimary])
                  .width(24)
                Column({ space: 2 }) {
                  Text('关于玄匣2FA').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                  Text(`版本 ${this.appVersionName}`).fontSize(12).fontColor(this.palette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
              }
              .width('100%')
              .padding({ left: 16, right: 14, top: 14, bottom: 14 })
              .backgroundColor(this.palette().cardBg)
              .borderRadius(16)
              .onClick(() => { this.showAboutSheet = true; })
              .bindSheet($$this.showAboutSheet, this.AboutSheet(), contentSheetOptions(this.palette().cardBg))
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
          }
          .padding({ left: 16, right: 16, top: 6, bottom: this.safeBottomVp + 24 })
        }
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .layoutWeight(1)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().pageBg)

      LockOverlay()
    }
    .width('100%')
    .height('100%')
  }
}
