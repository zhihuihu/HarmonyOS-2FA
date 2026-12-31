import { bundleManager } from '@kit.AbilityKit';
import { GroupManagerView, groupManagerSheetOptions } from '../components/GroupManagerView';
import { LockOverlay } from '../components/LockOverlay';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { CloudSyncConfigState } from '../services/CloudSyncService';
import { HuaweiAccountProfile } from '../services/HuaweiAccountService';
import { AppSettings, VaultStore } from '../services/VaultStore';
import {
  BadgeTone,
  getBadgeColors,
  getThemePalette,
  ThemePalette,
  triggerSoftHaptic,
  UiStyle
} from '../theme/AppTheme';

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
  @StorageLink('uiStyle') uiStyle: string = 'classic';
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('vaultRevision') @Watch('syncState') vaultRevision: number = 0;
  @StorageLink('cloudSyncRevision') @Watch('syncState') cloudSyncRevision: number = 0;

  @State settings: AppSettings = this.store.getSettings();
  @State activeAccountCount: number = this.store.getActiveAccounts().length;
  @State trashCount: number = this.store.getTrashAccounts().length;
  @State groupCount: number = this.store.getAllGroups().length;
  @State profile: HuaweiAccountProfile = this.store.getHuaweiAccountProfile();
  @State cloudState: CloudSyncConfigState = this.store.getCloudSyncState();
  @State cloudSyncSummary: string = this.store.getCloudSyncSummaryText();
  @State showGroupManagerSheet: boolean = false;
  @State showUiStyleSheet: boolean = false;
  @State showAppLockSheet: boolean = false;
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
    if (this.showUiStyleSheet) {
      this.showUiStyleSheet = false;
      return true;
    }
    if (this.showAppLockSheet) {
      this.showAppLockSheet = false;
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
    this.activeAccountCount = this.store.getActiveAccounts().length;
    this.trashCount = this.store.getTrashAccounts().length;
    this.groupCount = this.store.getAllGroups().length;
    this.profile = this.store.getHuaweiAccountProfile();
    this.cloudState = this.store.getCloudSyncState();
    this.cloudSyncSummary = this.store.getCloudSyncSummaryText();
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode, this.uiStyle);
  }

  private isLuminous(): boolean {
    return this.uiStyle === 'luminous';
  }

  private uiStyleLabel(): string {
    return this.isLuminous() ? '鸿蒙光感' : '经典极简';
  }

  private avatarInitial(): string {
    const name = this.profile.nickName.trim();
    return name.length > 0 ? name.charAt(0).toUpperCase() : '华';
  }

  private async handleSelectUiStyle(style: UiStyle): Promise<void> {
    if (this.settings.uiStyle === style) {
      this.showUiStyleSheet = false;
      return;
    }
    const next = this.store.getSettings();
    next.uiStyle = style;
    if (await this.saveSettings(next)) {
      triggerSoftHaptic();
      this.showUiStyleSheet = false;
      this.toast(style === 'luminous' ? '已切换为「鸿蒙光感」主题' : '已切换为「经典极简」主题');
    }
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
  SettingsRowIcon(symbol: Resource, tone: BadgeTone, isDanger: boolean = false) {
    if (this.isLuminous()) {
      Stack({ alignContent: Alignment.Center }) {
        Row()
          .width(32)
          .height(32)
          .borderRadius(10)
          .backgroundColor(getBadgeColors(tone, this.isDarkMode).bg)
        SymbolGlyph(symbol)
          .fontSize(17)
          .fontColor([getBadgeColors(tone, this.isDarkMode).fg])
      }
    } else {
      SymbolGlyph(symbol)
        .fontSize(20)
        .fontColor([isDanger ? this.palette().danger : this.palette().textPrimary])
        .width(24)
    }
  }

  @Builder
  SettingsFlagshipHeroCard() {
    Row({ space: 13 }) {
      Stack({ alignContent: Alignment.BottomEnd }) {
        if (this.profile.loggedIn && this.profile.avatarUri) {
          Image(this.profile.avatarUri)
            .width(52)
            .height(52)
            .borderRadius(26)
            .objectFit(ImageFit.Cover)
        } else if (this.profile.loggedIn) {
          Column() {
            Text(this.avatarInitial())
              .fontSize(20)
              .fontWeight(FontWeight.Bold)
              .fontColor('#FFFFFF')
          }
          .width(52)
          .height(52)
          .borderRadius(26)
          .justifyContent(FlexAlign.Center)
          .linearGradient({
            angle: 135,
            colors: [
              [this.palette().primaryGradStart, 0.0],
              [this.palette().primaryGradEnd, 1.0]
            ]
          })
          .shadow({ radius: 14, color: this.palette().primaryShadow, offsetX: 0, offsetY: 5 })
        } else {
          Image($r('app.media.brand_huawei'))
            .width(52)
            .height(52)
            .borderRadius(26)
        }

        if (this.profile.loggedIn) {
          Image($r('app.media.brand_huawei'))
            .width(19)
            .height(19)
            .borderRadius(10)
            .border({ width: 2, color: this.palette().cardBg })
        }
      }
      .width(52)
      .height(52)

      Column({ space: 3 }) {
        Text(this.profile.loggedIn ? (this.profile.nickName || '华为账号') : '华为云同步')
          .fontSize(17.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(this.profile.loggedIn ? '华为账号 · 硬件安全芯片保护' : '登录华为账号开启多端加密同步')
          .fontSize(12)
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row({ space: 6 }) {
          if (this.cloudState.enabled && this.cloudState.health === 'synced') {
            Row({ space: 4 }) {
              Row().width(5.5).height(5.5).borderRadius(3).backgroundColor(this.palette().success)
              Text('华为云已同步')
                .fontSize(10.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().success)
            }
            .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
            .backgroundColor(this.palette().successSoft)
            .borderRadius(999)
          } else {
            Text(`华为云 · ${this.cloudSyncSummary}`)
              .fontSize(10.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
              .backgroundColor(this.palette().primarySoft)
              .borderRadius(999)
          }

          Text(`${this.activeAccountCount} 个令牌已加密`)
            .fontSize(10.5)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textSecondary)
            .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
            .backgroundColor(this.palette().subtleSurface)
            .borderRadius(999)
        }
        .margin({ top: 3 })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([this.palette().textTertiary])
    }
    .width('100%')
    .padding({ left: 16, right: 15, top: 15, bottom: 15 })
    .backgroundColor(this.palette().cardBg)
    .linearGradient({
      angle: 125,
      colors: [
        [this.isDarkMode ? '#295C93FF' : '#140A59F7', 0.0],
        [this.isDarkMode ? '#0D3882FF' : '#063898FF', 0.45],
        ['#00000000', 0.76]
      ]
    })
    .borderRadius(22)
    .border({ width: 0.8, color: this.palette().cardBorder })
    .shadow({ radius: 16, color: this.palette().cardShadow, offsetX: 0, offsetY: 4 })
    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.985 })
    .onClick(() => {
      this.getUIContext().getRouter().pushUrl({ url: 'pages/CloudSyncPage' });
    })
  }

  @Builder
  UiStyleSheet() {
    Column({ space: 14 }) {
      SheetHeader({
        title: '界面风格',
        subtitle: '随时切换，均同步适配浅色与深色模式',
        onClose: () => { this.showUiStyleSheet = false; }
      })

      Row({ space: 12 }) {
        // Option 1: Classic Minimal (default)
        Column({ space: 9 }) {
          Column({ space: 6 }) {
            Row() {
              Row().width(32).height(7).borderRadius(4).backgroundColor(this.palette().textPrimary).opacity(0.82)
              Blank()
              Row().width(10).height(7).borderRadius(4).backgroundColor(this.palette().textTertiary).opacity(0.5)
            }
            .width('100%')

            Column({ space: 4 }) {
              Row().width('40%').height(4).borderRadius(2).backgroundColor(this.palette().textTertiary)
              Row().width('64%').height(8).borderRadius(4).backgroundColor(this.palette().textPrimary).opacity(0.82)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(7)
            .backgroundColor(this.isDarkMode ? '#1C1C1E' : '#FFFFFF')
            .borderRadius(8)

            Column({ space: 4 }) {
              Row().width('48%').height(4).borderRadius(2).backgroundColor(this.palette().textTertiary)
              Row().width('54%').height(8).borderRadius(4).backgroundColor(this.palette().textPrimary).opacity(0.82)
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(7)
            .backgroundColor(this.isDarkMode ? '#1C1C1E' : '#FFFFFF')
            .borderRadius(8)
          }
          .width('100%')
          .height(106)
          .padding(8)
          .backgroundColor(this.isDarkMode ? '#000000' : '#F1F3F5')
          .borderRadius(12)
          .border({ width: 0.5, color: this.palette().divider })

          Row() {
            Text('经典极简')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
            Blank()
            Text('默认')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textSecondary)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.palette().subtleSurface)
              .borderRadius(6)
          }
          .width('100%')

          Text('纯净扁平、高信息密度，保留原版熟悉体验')
            .fontSize(11)
            .fontColor(this.palette().textSecondary)
            .lineHeight(15)
            .width('100%')
        }
        .layoutWeight(1)
        .padding({ left: 10, right: 10, top: 10, bottom: 12 })
        .backgroundColor(this.settings.uiStyle === 'classic' ? this.palette().primarySoft : this.palette().subtleSurface)
        .border({
          width: 1.8,
          color: this.settings.uiStyle === 'classic' ? this.palette().primary : Color.Transparent
        })
        .borderRadius(18)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.handleSelectUiStyle('classic'); })

        // Option 2: HarmonyOS Luminous (new)
        Column({ space: 9 }) {
          Column({ space: 6 }) {
            Row() {
              Row().width(42).height(7).borderRadius(4).backgroundColor(this.palette().textPrimary).opacity(0.85)
              Blank()
              Row().width(16).height(7).borderRadius(4).backgroundColor(this.palette().primary)
            }
            .width('100%')

            Column({ space: 4 }) {
              Row().width('40%').height(4).borderRadius(2).backgroundColor(this.palette().textTertiary)
              Row().width('64%').height(8).borderRadius(4).backgroundColor(this.palette().textPrimary).opacity(0.85)
              Row().width('68%').height(2).borderRadius(1).backgroundColor(this.palette().primary).margin({ top: 1 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(7)
            .backgroundColor(this.isDarkMode ? '#16181E' : '#FFFFFF')
            .linearGradient({
              angle: 125,
              colors: [
                [this.isDarkMode ? '#245C93FF' : '#140A59F7', 0.0],
                ['#00000000', 0.6]
              ]
            })
            .borderRadius(10)

            Column({ space: 4 }) {
              Row().width('48%').height(4).borderRadius(2).backgroundColor(this.palette().textTertiary)
              Row().width('54%').height(8).borderRadius(4).backgroundColor(this.palette().textPrimary).opacity(0.85)
              Row().width('42%').height(2).borderRadius(1).backgroundColor(this.palette().primary).margin({ top: 1 })
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)
            .padding(7)
            .backgroundColor(this.isDarkMode ? '#16181E' : '#FFFFFF')
            .borderRadius(10)
          }
          .width('100%')
          .height(106)
          .padding(8)
          .backgroundColor(this.isDarkMode ? '#050608' : '#F2F4F8')
          .linearGradient({
            angle: 180,
            colors: [
              [this.isDarkMode ? '#455C93FF' : '#2E0A59F7', 0.0],
              ['#00000000', 0.65]
            ]
          })
          .borderRadius(12)
          .border({ width: 0.5, color: this.palette().divider })

          Row() {
            Text('鸿蒙光感')
              .fontSize(14)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
            Blank()
            Text('新主题')
              .fontSize(10)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .padding({ left: 6, right: 6, top: 2, bottom: 2 })
              .backgroundColor(this.palette().primarySoft)
              .borderRadius(6)
          }
          .width('100%')

          Text('极光顶晕、品牌微光大圆角卡与柔彩图标徽章')
            .fontSize(11)
            .fontColor(this.palette().textSecondary)
            .lineHeight(15)
            .width('100%')
        }
        .layoutWeight(1)
        .padding({ left: 10, right: 10, top: 10, bottom: 12 })
        .backgroundColor(this.settings.uiStyle === 'luminous' ? this.palette().primarySoft : this.palette().subtleSurface)
        .border({
          width: 1.8,
          color: this.settings.uiStyle === 'luminous' ? this.palette().primary : Color.Transparent
        })
        .borderRadius(18)
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.97 })
        .onClick(() => { this.handleSelectUiStyle('luminous'); })
      }
      .width('100%')
      .alignItems(VerticalAlign.Top)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 24 })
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
  AboutSheet() {
    Column({ space: 10 }) {
      SheetHeader({ title: '关于', onClose: () => { this.showAboutSheet = false; } })

      Image($r('app.media.app_icon'))
        .width(64)
        .height(64)
        .borderRadius(16)
        .margin({ top: 4 })

      Text('知护2FA')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette().textPrimary)

      Text(`版本 ${this.appVersionName}`)
        .fontSize(12)
        .fontColor(this.palette().textSecondary)

      Text('本地优先的两步验证器，数据采用硬件加密保护，支持通过系统华为云空间安全同步。')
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
    Stack({ alignContent: Alignment.Top }) {
      if (this.isLuminous()) {
        Row()
          .width('100%')
          .height(260)
          .linearGradient({
            angle: 180,
            colors: [
              [this.palette().ambientTop, 0.0],
              [this.palette().ambientMid, 0.45],
              ['#00000000', 1.0]
            ]
          })
          .hitTestBehavior(HitTestMode.None)
      }

      Column() {
        Row({ space: 8 }) {
          Button({ type: ButtonType.Circle }) {
            Stack({ alignContent: Alignment.Center }) {
              Row()
                .width(40)
                .height(40)
                .borderRadius(20)
                .backgroundColor(this.isLuminous() ? this.palette().glassPillBg : this.palette().subtleSurface)
                .border(
                  this.isLuminous()
                    ? { width: 0.8, color: this.palette().cardBorder }
                    : { width: 0, color: '#00000000' }
                )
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
            if (this.isLuminous()) {
              this.SettingsFlagshipHeroCard()
            }

            Column({ space: 8 }) {
              Text('账号与数据')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Column({ space: 0 }) {
                if (!this.isLuminous()) {
                  Row({ space: 14 }) {
                    this.SettingsRowIcon($r('sys.symbol.cloud'), 'blue')
                    Column({ space: 2 }) {
                      Text('华为云同步').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                      Text('跨设备加密同步，存于华为云空间').fontSize(12).fontColor(this.palette().textSecondary)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    Text(this.cloudSyncSummary)
                      .fontSize(13)
                      .fontColor(this.palette().textSecondary)
                      .margin({ right: 2 })
                    SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                  }
                  .width('100%')
                  .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                  .onClick(() => {
                    this.getUIContext().getRouter().pushUrl({ url: 'pages/CloudSyncPage' });
                  })

                  Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })
                }

                Row({ space: this.isLuminous() ? 13 : 14 }) {
                  this.SettingsRowIcon($r('sys.symbol.doc_text'), 'indigo')
                  Column({ space: 2 }) {
                    Text('备份与迁移').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('备份、恢复和转移账号').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: this.isLuminous() ? 15 : 16, right: 14, top: this.isLuminous() ? 13 : 14, bottom: this.isLuminous() ? 13 : 14 })
                .onClick(() => {
                  this.getUIContext().getRouter().pushUrl({ url: 'pages/BackupHubPage' });
                })

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: this.isLuminous() ? 60 : 54, right: 14 })

                Row({ space: this.isLuminous() ? 13 : 14 }) {
                  this.SettingsRowIcon($r('sys.symbol.folder'), 'teal')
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
                .padding({ left: this.isLuminous() ? 15 : 16, right: 14, top: this.isLuminous() ? 13 : 14, bottom: this.isLuminous() ? 13 : 14 })
                .onClick(() => { this.showGroupManagerSheet = true; })
                .bindSheet($$this.showGroupManagerSheet, this.GroupManagerSheetBuilder(),
                  groupManagerSheetOptions(this.palette().pageBg))

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: this.isLuminous() ? 60 : 54, right: 14 })

                Row({ space: this.isLuminous() ? 13 : 14 }) {
                  this.SettingsRowIcon($r('sys.symbol.trash'), 'orange')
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
                .padding({ left: this.isLuminous() ? 15 : 16, right: 14, top: this.isLuminous() ? 13 : 14, bottom: this.isLuminous() ? 13 : 14 })
                .onClick(() => {
                  this.getUIContext().getRouter().pushUrl({ url: 'pages/RecycleBinPage' });
                })
              }
              .width('100%')
              .backgroundColor(this.palette().cardBg)
              .borderRadius(this.palette().cardRadius)
              .border(
                this.isLuminous()
                  ? { width: 0.8, color: this.palette().cardBorder }
                  : { width: 0, color: '#00000000' }
              )
              .shadow(
                this.isLuminous()
                  ? { radius: 16, color: this.palette().cardShadow, offsetX: 0, offsetY: 4 }
                  : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
              )
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 8 }) {
              Text('外观与隐私')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Column({ space: 0 }) {
                Row({ space: this.isLuminous() ? 13 : 14 }) {
                  this.SettingsRowIcon($r('sys.symbol.paintpalette'), 'blue')
                  Column({ space: 2 }) {
                    Text('界面风格').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('默认经典极简，可随时切换鸿蒙光感').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  Text(this.uiStyleLabel())
                    .fontSize(13)
                    .fontColor(this.palette().textSecondary)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: this.isLuminous() ? 15 : 16, right: 14, top: this.isLuminous() ? 13 : 14, bottom: this.isLuminous() ? 13 : 14 })
                .onClick(() => { this.showUiStyleSheet = true; })
                .bindSheet($$this.showUiStyleSheet, this.UiStyleSheet(),
                  contentSheetOptions(this.palette().cardBg))

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: this.isLuminous() ? 60 : 54, right: 14 })

                Row({ space: this.isLuminous() ? 13 : 14 }) {
                  this.SettingsRowIcon($r('sys.symbol.lock_fill'), 'indigo')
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
                .padding({ left: this.isLuminous() ? 15 : 16, right: 14, top: this.isLuminous() ? 13 : 14, bottom: this.isLuminous() ? 13 : 14 })
                .onClick(() => { this.showAppLockSheet = true; })
                .bindSheet($$this.showAppLockSheet, this.AppLockSheet(),
                  contentSheetOptions(this.palette().cardBg))

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: this.isLuminous() ? 60 : 54, right: 14 })

                Row({ space: this.isLuminous() ? 13 : 14 }) {
                  this.SettingsRowIcon($r('sys.symbol.eye_slash'), 'purple')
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
                .padding({ left: this.isLuminous() ? 15 : 16, right: 14, top: this.isLuminous() ? 13 : 14, bottom: this.isLuminous() ? 13 : 14 })
              }
              .width('100%')
              .backgroundColor(this.palette().cardBg)
              .borderRadius(this.palette().cardRadius)
              .border(
                this.isLuminous()
                  ? { width: 0.8, color: this.palette().cardBorder }
                  : { width: 0, color: '#00000000' }
              )
              .shadow(
                this.isLuminous()
                  ? { radius: 16, color: this.palette().cardShadow, offsetX: 0, offsetY: 4 }
                  : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
              )
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')

            Column({ space: 8 }) {
              Text('数据重置')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })

              Row({ space: this.isLuminous() ? 13 : 14 }) {
                this.SettingsRowIcon($r('sys.symbol.trash'), 'red', true)
                Column({ space: 2 }) {
                  Text('清空本地数据').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().danger)
                  Text('永久删除全部账号、回收站与分组').fontSize(12).fontColor(this.palette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
              }
              .width('100%')
              .padding({ left: this.isLuminous() ? 15 : 16, right: 14, top: this.isLuminous() ? 13 : 14, bottom: this.isLuminous() ? 13 : 14 })
              .backgroundColor(this.palette().cardBg)
              .borderRadius(this.palette().cardRadius)
              .border(
                this.isLuminous()
                  ? { width: 0.8, color: this.palette().cardBorder }
                  : { width: 0, color: '#00000000' }
              )
              .shadow(
                this.isLuminous()
                  ? { radius: 16, color: this.palette().cardShadow, offsetX: 0, offsetY: 4 }
                  : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
              )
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

              Row({ space: this.isLuminous() ? 13 : 14 }) {
                this.SettingsRowIcon($r('sys.symbol.info_circle'), 'slate')
                Column({ space: 2 }) {
                  Text('关于知护2FA').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                  Text(`版本 ${this.appVersionName}`).fontSize(12).fontColor(this.palette().textSecondary)
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)
                SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
              }
              .width('100%')
              .padding({ left: this.isLuminous() ? 15 : 16, right: 14, top: this.isLuminous() ? 13 : 14, bottom: this.isLuminous() ? 13 : 14 })
              .backgroundColor(this.palette().cardBg)
              .borderRadius(this.palette().cardRadius)
              .border(
                this.isLuminous()
                  ? { width: 0.8, color: this.palette().cardBorder }
                  : { width: 0, color: '#00000000' }
              )
              .shadow(
                this.isLuminous()
                  ? { radius: 16, color: this.palette().cardShadow, offsetX: 0, offsetY: 4 }
                  : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
              )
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
      .backgroundColor(Color.Transparent)

      LockOverlay()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().pageBg)
  }
}
