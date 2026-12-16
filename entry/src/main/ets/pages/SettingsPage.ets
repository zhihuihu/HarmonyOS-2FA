import { GroupManagerView, groupManagerSheetOptions } from '../components/GroupManagerView';
import { LockOverlay } from '../components/LockOverlay';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { AppSettings, VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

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
    if (this.settings.biometricLockEnabled === targetState) {
      return;
    }
    if (targetState && !this.store.auth.canUseDeviceAuth()) {
      this.toast('请先在系统设置中设置设备解锁方式（密码、人脸或指纹）');
      this.syncState();
      return;
    }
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
          .enabled(!this.isSavingSettings)
          .onChange((isOn: boolean) => { this.handleToggleAppLock(isOn); })
      }
      .width('100%')

      Divider().color(this.palette().divider)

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
      SheetHeader({ title: '清空全部本地数据？', onClose: () => { this.showWipeConfirmSheet = false; } })

      Column({ space: 6 }) {
        Text('• 永久删除全部验证账号（包含回收站中的账号）')
          .fontSize(13)
          .fontColor(this.palette().textPrimary)
        Text('• 清除所有自定义分组与应用安全偏好设置')
          .fontSize(13)
          .fontColor(this.palette().textPrimary)
        Text('• 重置本地硬件封装主密钥，操作后无法恢复')
          .fontSize(13)
          .fontColor(this.palette().danger)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(14)
      .backgroundColor(this.palette().dangerSoft)
      .borderRadius(14)

      Button(this.isWiping ? '正在清空...' : '确认清空全部数据')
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

      Divider().color(this.palette().divider)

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
    Column({ space: 12 }) {
      SheetHeader({ title: '关于零钥', onClose: () => { this.showAboutSheet = false; } })

      Image($r('app.media.app_icon'))
        .width(68)
        .height(68)
        .borderRadius(18)

      Text('零钥 2FA')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette().textPrimary)

      Text('v1.0.0 · io.github.zhihuihu.zerokey')
        .fontSize(12)
        .fontColor(this.palette().textSecondary)

      Column({ space: 6 }) {
        Text('• 未申请网络权限（零联网），密钥仅保存在本机。')
          .fontSize(13)
          .fontColor(this.palette().textPrimary)
        Text('• HUKS 硬件主密钥 + AES-256-GCM + S4 加密本地库。')
          .fontSize(13)
          .fontColor(this.palette().textPrimary)
        Text('• 兼容 Google 迁移码、Aegis、2FAS、Bitwarden、1Password。')
          .fontSize(13)
          .fontColor(this.palette().textPrimary)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(14)
      .backgroundColor(this.palette().subtleSurface)
      .borderRadius(12)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 22 })
  }

  build() {
    Stack() {
      Column() {
        // Header matching 04-backup.png left screen
        Row({ space: 12 }) {
          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.chevron_left'))
              .fontSize(20)
              .fontColor([this.palette().textPrimary])
          }
          .width(48)
          .height(48)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 0.5, color: this.palette().cardBorder })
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
        .padding({ left: 16, right: 16, top: this.safeTopVp + 8, bottom: 10 })

        Scroll() {
          Column({ space: 18 }) {
            // Section 1: 账号与数据
            Column({ space: 8 }) {
              Text('账号与数据')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Column({ space: 0 }) {
                Row({ space: 14 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                    SymbolGlyph($r('sys.symbol.doc_text')).fontSize(18).fontColor([this.palette().primary])
                  }
                  Column({ space: 2 }) {
                    Text('备份与迁移').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('备份、恢复和转移账号').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding(14)
                .onClick(() => {
                  this.getUIContext().getRouter().pushUrl({ url: 'pages/BackupHubPage' });
                })

                Divider().color(this.palette().divider).margin({ left: 64 })

                Row({ space: 14 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                    SymbolGlyph($r('sys.symbol.folder')).fontSize(18).fontColor([this.palette().primary])
                  }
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
                .padding(14)
                .onClick(() => { this.showGroupManagerSheet = true; })
                .bindSheet($$this.showGroupManagerSheet, this.GroupManagerSheetBuilder(),
                  groupManagerSheetOptions(this.palette().pageBg))

                Divider().color(this.palette().divider).margin({ left: 64 })

                Row({ space: 14 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                    SymbolGlyph($r('sys.symbol.trash')).fontSize(18).fontColor([this.palette().primary])
                  }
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
                .padding(14)
                .onClick(() => {
                  this.getUIContext().getRouter().pushUrl({ url: 'pages/RecycleBinPage' });
                })
              }
              .width('100%')
              .backgroundColor(this.palette().cardBg)
              .borderRadius(20)
              .border({ width: 0.5, color: this.palette().cardBorder })
              .shadow({ radius: 10, color: this.palette().cardShadow, offsetY: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            // Section 2: 隐私与安全
            Column({ space: 8 }) {
              Text('隐私与安全')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Column({ space: 0 }) {
                Row({ space: 14 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                    SymbolGlyph($r('sys.symbol.lock_fill')).fontSize(18).fontColor([this.palette().primary])
                  }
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
                .padding(14)
                .onClick(() => { this.showAppLockSheet = true; })
                .bindSheet($$this.showAppLockSheet, this.AppLockSheet(),
                  contentSheetOptions(this.palette().cardBg))

                Divider().color(this.palette().divider).margin({ left: 64 })

                Row({ space: 14 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                    SymbolGlyph($r('sys.symbol.key_shield_fill')).fontSize(18).fontColor([this.palette().primary])
                  }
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
                .padding(14)

                Divider().color(this.palette().divider).margin({ left: 64 })

                Row({ space: 14 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                    SymbolGlyph($r('sys.symbol.eye')).fontSize(18).fontColor([this.palette().primary])
                  }
                  Column({ space: 2 }) {
                    Text('验证码与剪贴板').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('隐藏验证码、清理剪贴板').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding(14)
                .onClick(() => { this.showCodeClipboardSheet = true; })
                .bindSheet($$this.showCodeClipboardSheet, this.CodeClipboardSheet(),
                  contentSheetOptions(this.palette().cardBg))

                Divider().color(this.palette().divider).margin({ left: 64 })

                Row({ space: 14 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                    SymbolGlyph($r('sys.symbol.eye_slash')).fontSize(18).fontColor([this.palette().primary])
                  }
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
                .padding(14)
              }
              .width('100%')
              .backgroundColor(this.palette().cardBg)
              .borderRadius(20)
              .border({ width: 0.5, color: this.palette().cardBorder })
              .shadow({ radius: 10, color: this.palette().cardShadow, offsetY: 2 })
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            // Section 3: 危险操作（物理隔离防误触）
            Column({ space: 8 }) {
              Text('数据重置')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Row({ space: 14 }) {
                Stack({ alignContent: Alignment.Center }) {
                  Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().dangerSoft)
                  SymbolGlyph($r('sys.symbol.trash')).fontSize(18).fontColor([this.palette().danger])
                }
                Column({ space: 2 }) {
                  Text('清空本地数据').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().danger)
                  Text('永久删除全部账号、回收站与分组').fontSize(12).fontColor(this.palette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
              }
              .width('100%')
              .padding(14)
              .backgroundColor(this.palette().cardBg)
              .borderRadius(20)
              .border({ width: 0.5, color: this.palette().cardBorder })
              .shadow({ radius: 10, color: this.palette().cardShadow, offsetY: 2 })
              .onClick(() => {
                triggerSoftHaptic();
                this.showWipeConfirmSheet = true;
              })
              .bindSheet($$this.showWipeConfirmSheet, this.WipeDataConfirmSheet(),
                contentSheetOptions(this.palette().cardBg))
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            // Section 3: 关于
            Column({ space: 8 }) {
              Text('关于')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Row({ space: 14 }) {
                Stack({ alignContent: Alignment.Center }) {
                  Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                  SymbolGlyph($r('sys.symbol.info_circle')).fontSize(18).fontColor([this.palette().primary])
                }
                Column({ space: 2 }) {
                  Text('关于零钥').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                  Text('离线两步验证器').fontSize(12).fontColor(this.palette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
              }
              .width('100%')
              .padding(14)
              .backgroundColor(this.palette().cardBg)
              .borderRadius(20)
              .border({ width: 0.5, color: this.palette().cardBorder })
              .shadow({ radius: 10, color: this.palette().cardShadow, offsetY: 2 })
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
