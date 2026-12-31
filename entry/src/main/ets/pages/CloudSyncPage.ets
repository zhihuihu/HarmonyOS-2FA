import { common } from '@kit.AbilityKit';
import { MIN_CLOUD_SYNC_PASSPHRASE_LENGTH } from '@zerokey/core';
import type { CloudSyncEncMode } from '@zerokey/core';
import { LockOverlay } from '../components/LockOverlay';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { CloudSyncConfigState } from '../services/CloudSyncService';
import { HuaweiAccountProfile } from '../services/HuaweiAccountService';
import { VaultStore } from '../services/VaultStore';
import { getBadgeColors, getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

@Entry
@Component
struct CloudSyncPage {
  private readonly store: VaultStore = VaultStore.getInstance();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('uiStyle') uiStyle: string = 'classic';
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('vaultRevision') @Watch('syncState') vaultRevision: number = 0;
  @StorageLink('cloudSyncRevision') @Watch('syncState') cloudSyncRevision: number = 0;

  @State profile: HuaweiAccountProfile = this.store.getHuaweiAccountProfile();
  @State cloudState: CloudSyncConfigState = this.store.getCloudSyncState();
  @State selectedMode: CloudSyncEncMode = this.store.getCloudSyncState().encMode;
  @State accountCount: number = this.store.getActiveAccounts().length;
  @State groupCount: number = this.store.getAllGroups().length;

  @State isBusy: boolean = false;
  @State isSigningIn: boolean = false;
  @State showPassSetupSheet: boolean = false;
  @State passSetupAction: 'enable' | 'switch' | 'change' = 'enable';
  @State passInput: string = '';
  @State passConfirmInput: string = '';
  @State showPassPlain: boolean = false;
  @State passErrorText: string = '';

  @State showUnlockSheet: boolean = false;
  @State unlockPassInput: string = '';
  @State unlockErrorText: string = '';

  @State showDisableSheet: boolean = false;
  @State showResetCloudSheet: boolean = false;

  onPageShow(): void {
    this.syncState();
    this.store.refreshHuaweiAccountSilently(this.getAbilityContext()).then(() => {
      this.syncState();
      if (this.cloudState.enabled && this.cloudState.health === 'system_disabled') {
        this.handleManualSync();
      }
    }).catch(() => {});
  }

  onBackPress(): boolean {
    if (this.isVaultLocked) {
      return true;
    }
    if (this.showPassSetupSheet) {
      this.showPassSetupSheet = false;
      return true;
    }
    if (this.showUnlockSheet) {
      this.showUnlockSheet = false;
      return true;
    }
    if (this.showDisableSheet) {
      this.showDisableSheet = false;
      return true;
    }
    if (this.showResetCloudSheet) {
      this.showResetCloudSheet = false;
      return true;
    }
    return false;
  }

  private getAbilityContext(): common.UIAbilityContext | undefined {
    try {
      return this.getUIContext().getHostContext() as common.UIAbilityContext;
    } catch {
      return undefined;
    }
  }

  syncState(): void {
    this.profile = this.store.getHuaweiAccountProfile();
    this.cloudState = this.store.getCloudSyncState();
    if (this.cloudState.enabled) {
      this.selectedMode = this.cloudState.encMode;
    }
    this.accountCount = this.store.getActiveAccounts().length;
    this.groupCount = this.store.getAllGroups().length;
    if (this.cloudState.health === 'needs_passphrase' && !this.showUnlockSheet && !this.showResetCloudSheet) {
      this.unlockPassInput = '';
      this.unlockErrorText = this.cloudState.lastError;
      this.showUnlockSheet = true;
    }
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode, this.uiStyle);
  }

  private isLuminous(): boolean {
    return this.uiStyle === 'luminous';
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private formatSyncTime(ts: number): string {
    if (ts <= 0) {
      return '尚未同步';
    }
    const diffSec = Math.floor((Date.now() - ts) / 1000);
    if (diffSec < 60) {
      return '刚刚';
    }
    if (diffSec < 3600) {
      return `${Math.floor(diffSec / 60)} 分钟前`;
    }
    const d = new Date(ts);
    const pad = (n: number): string => (n < 10 ? `0${n}` : `${n}`);
    return `${d.getMonth() + 1}月${d.getDate()}日 ${pad(d.getHours())}:${pad(d.getMinutes())}`;
  }

  private avatarInitial(): string {
    const name = this.profile.nickName.trim();
    if (name.length > 0) {
      return name.charAt(0).toUpperCase();
    }
    return '华';
  }

  private async handleTapAccountCard(): Promise<void> {
    if (this.profile.loggedIn || this.isBusy || this.isSigningIn) {
      return;
    }
    triggerSoftHaptic();
    this.isBusy = true;
    this.isSigningIn = true;
    try {
      const res = await this.store.signInHuaweiAccount(this.getAbilityContext());
      this.syncState();
      if (!res.cancelled) {
        if (res.errorMessage) {
          this.toast(res.errorMessage);
        } else {
          triggerSoftHaptic();
          this.toast(`已登录华为账号：${res.profile.nickName}`);
        }
      }
    } finally {
      this.isSigningIn = false;
      this.isBusy = false;
    }
  }

  private async handleToggleCloudSync(isOn: boolean): Promise<void> {
    if (this.isBusy || this.cloudState.enabled === isOn) {
      return;
    }
    if (!isOn) {
      this.showDisableSheet = true;
      return;
    }

    // Attempt silent profile refresh when enabling
    if (!this.profile.loggedIn) {
      await this.store.refreshHuaweiAccountSilently(this.getAbilityContext());
      this.syncState();
    }

    if (this.selectedMode === 'passphrase_e2ee') {
      this.passSetupAction = 'enable';
      this.passInput = '';
      this.passConfirmInput = '';
      this.passErrorText = '';
      this.showPassPlain = false;
      this.showPassSetupSheet = true;
      return;
    }

    this.isBusy = true;
    try {
      const health = await this.store.enableCloudSync('cloud_auto');
      this.syncState();
      this.reportSyncOutcome(health, '已开启华为云同步');
    } finally {
      this.isBusy = false;
    }
  }

  private async handleSelectEncMode(mode: CloudSyncEncMode): Promise<void> {
    if (this.isBusy || this.selectedMode === mode) {
      return;
    }
    if (!this.cloudState.enabled) {
      this.selectedMode = mode;
      await this.store.switchCloudEncMode(mode);
      triggerSoftHaptic();
      return;
    }
    if (mode === 'passphrase_e2ee') {
      this.passSetupAction = 'switch';
      this.passInput = '';
      this.passConfirmInput = '';
      this.passErrorText = '';
      this.showPassPlain = false;
      this.showPassSetupSheet = true;
      return;
    }
    this.isBusy = true;
    try {
      const health = await this.store.switchCloudEncMode('cloud_auto');
      this.syncState();
      this.reportSyncOutcome(health, '已切换为免口令自动同步');
    } finally {
      this.isBusy = false;
    }
  }

  private async handleConfirmPassSetup(): Promise<void> {
    if (this.isBusy) {
      return;
    }
    if (this.passInput.length < MIN_CLOUD_SYNC_PASSPHRASE_LENGTH) {
      this.passErrorText = `同步口令至少需要 ${MIN_CLOUD_SYNC_PASSPHRASE_LENGTH} 位`;
      return;
    }
    if (this.passInput !== this.passConfirmInput) {
      this.passErrorText = '两次输入的同步口令不一致';
      return;
    }
    this.passErrorText = '';
    this.isBusy = true;
    try {
      let health = this.cloudState.health;
      if (this.passSetupAction === 'enable') {
        health = await this.store.enableCloudSync('passphrase_e2ee', this.passInput);
      } else if (this.passSetupAction === 'change') {
        health = await this.store.changeCloudPassphrase(this.passInput);
      } else {
        health = await this.store.switchCloudEncMode('passphrase_e2ee', this.passInput);
      }
      this.passInput = '';
      this.passConfirmInput = '';
      this.showPassSetupSheet = false;
      this.syncState();
      const okMsg =
        this.passSetupAction === 'change' ? '已更新同步口令并重新加密云端数据' : '已开启独立同步口令加密';
      this.reportSyncOutcome(health, okMsg);
    } finally {
      this.isBusy = false;
    }
  }

  private async handleConfirmUnlock(): Promise<void> {
    if (this.isBusy) {
      return;
    }
    if (!this.unlockPassInput) {
      this.unlockErrorText = '请输入同步口令';
      return;
    }
    this.unlockErrorText = '';
    this.isBusy = true;
    try {
      const health = await this.store.unlockRemoteCloudVault(this.unlockPassInput);
      this.syncState();
      if (health === 'synced') {
        this.unlockPassInput = '';
        this.showUnlockSheet = false;
        triggerSoftHaptic();
        this.toast('云端数据已解锁并合并到本机');
      } else if (health === 'needs_passphrase') {
        this.unlockErrorText = '同步口令不正确，请重试';
      } else {
        this.showUnlockSheet = false;
        this.reportSyncOutcome(health, '');
      }
    } finally {
      this.isBusy = false;
    }
  }

  private async handleResetCloudWithLocal(): Promise<void> {
    if (this.isBusy) {
      return;
    }
    this.isBusy = true;
    try {
      const health = await this.store.overwriteRemoteWithLocal('cloud_auto');
      this.showResetCloudSheet = false;
      this.showUnlockSheet = false;
      this.syncState();
      this.reportSyncOutcome(health, '已用本机数据重置云端（免口令自动同步）');
    } finally {
      this.isBusy = false;
    }
  }

  private async handleManualSync(): Promise<void> {
    if (this.isBusy) {
      return;
    }
    this.isBusy = true;
    try {
      const health = await this.store.syncWithHuaweiCloud(true);
      this.syncState();
      this.reportSyncOutcome(health, '同步完成');
    } finally {
      this.isBusy = false;
    }
  }

  private async handleDisableSync(clearCloudCopy: boolean): Promise<void> {
    if (this.isBusy) {
      return;
    }
    this.isBusy = true;
    try {
      await this.store.disableCloudSync(clearCloudCopy);
      this.showDisableSheet = false;
      this.syncState();
      triggerSoftHaptic();
      this.toast(clearCloudCopy ? '已关闭同步并清除云端副本' : '已停止本机云同步');
    } finally {
      this.isBusy = false;
    }
  }

  private async handleOpenSystemSettings(): Promise<void> {
    const ctx = this.getAbilityContext();
    if (!ctx) {
      this.toast('请手动前往系统「设置 → 华为账号 → 云空间」开启');
      return;
    }
    this.store.beginExternalSystemFlow();
    try {
      const opened = await this.store.cloudSync.openSystemCloudSettings(ctx);
      if (!opened) {
        this.toast('请手动前往系统「设置 → 华为账号 → 云空间」开启');
      }
    } finally {
      this.store.endExternalSystemFlow();
    }
  }

  private reportSyncOutcome(health: string, successToast: string): void {
    if (health === 'synced') {
      triggerSoftHaptic();
      if (successToast) {
        this.toast(successToast);
      }
    } else if (health === 'needs_passphrase') {
      this.unlockPassInput = '';
      this.unlockErrorText = '';
      this.showUnlockSheet = true;
    } else if (health === 'system_disabled') {
      this.toast('请在系统「华为账号 → 云空间」中开启知护2FA');
    } else if (health === 'unsupported') {
      this.toast('当前系统版本暂不支持华为云同步');
    } else if (health === 'error') {
      this.toast(this.cloudState.lastError || '同步失败，请稍后重试');
    }
  }

  @Builder
  TopProfileCard() {
    Row({ space: 14 }) {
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
          .backgroundColor(this.palette().primary)
        } else {
          Image($r('app.media.brand_huawei'))
            .width(52)
            .height(52)
            .borderRadius(26)
        }

        if (this.profile.loggedIn) {
          Image($r('app.media.brand_huawei'))
            .width(18)
            .height(18)
            .borderRadius(9)
            .border({ width: 2, color: this.palette().cardBg })
        }
      }
      .width(52)
      .height(52)

      Column({ space: 3 }) {
        Text(
          this.isSigningIn
            ? '正在连接华为账号…'
            : this.profile.loggedIn
              ? (this.profile.nickName || '华为账号')
              : '登录华为账号'
        )
          .fontSize(17.5)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Text(
          this.isSigningIn
            ? '正在唤起华为账号授权页，请稍候…'
            : !this.profile.loggedIn
              ? '登录后可将验证码加密同步至云空间'
              : this.cloudState.health === 'needs_passphrase'
                ? `云端发现 ${this.cloudState.remoteAccountCount} 个端到端加密账号`
                : this.cloudState.enabled
                  ? `华为账号 · ${this.accountCount} 个账号 · ${this.groupCount} 个分组`
                  : '华为账号 · 已登录'
        )
          .fontSize(12.5)
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.isSigningIn) {
        LoadingProgress().width(20).height(20).color(this.palette().primary)
      } else if (!this.profile.loggedIn) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(16)
          .fontColor([this.palette().textTertiary])
      } else if (this.cloudState.health === 'needs_passphrase') {
        Row({ space: 4 }) {
          Row().width(7).height(7).borderRadius(4).backgroundColor(this.palette().warning)
          Text('待解锁').fontSize(this.isLuminous() ? 11 : 12).fontWeight(FontWeight.Medium).fontColor(this.palette().warning)
        }
        .padding(this.isLuminous() ? { left: 8, right: 8, top: 3, bottom: 3 } : 0)
        .backgroundColor(this.isLuminous() ? this.palette().warningSoft : Color.Transparent)
        .borderRadius(this.isLuminous() ? 999 : 0)
      } else if (this.cloudState.enabled && this.cloudState.health === 'synced') {
        Row({ space: 4 }) {
          Row().width(7).height(7).borderRadius(4).backgroundColor(this.palette().success)
          Text('已同步').fontSize(this.isLuminous() ? 11 : 12).fontWeight(FontWeight.Medium).fontColor(this.palette().success)
        }
        .padding(this.isLuminous() ? { left: 8, right: 8, top: 3, bottom: 3 } : 0)
        .backgroundColor(this.isLuminous() ? this.palette().successSoft : Color.Transparent)
        .borderRadius(this.isLuminous() ? 999 : 0)
      } else if (this.cloudState.health === 'syncing') {
        LoadingProgress().width(18).height(18).color(this.palette().primary)
      } else if (this.cloudState.enabled) {
        Text('已开启')
          .fontSize(12)
          .fontColor(this.palette().textTertiary)
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: this.isLuminous() ? 15 : 14, bottom: this.isLuminous() ? 15 : 14 })
    .backgroundColor(this.palette().cardBg)
    .linearGradient(
      this.isLuminous()
        ? {
            angle: 125,
            colors: [
              [this.isDarkMode ? '#245C93FF' : '#120A59F7', 0.0],
              ['#00000000', 0.58]
            ]
          }
        : undefined
    )
    .borderRadius(this.isLuminous() ? 22 : 18)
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
    .opacity(this.isSigningIn ? 0.86 : 1)
    .animation({ duration: 150, curve: Curve.EaseOut })
    .enabled(!this.isSigningIn)
    .onClick(() => { this.handleTapAccountCard(); })
  }

  @Builder
  RadioCircle(checked: boolean) {
    Stack({ alignContent: Alignment.Center }) {
      Row()
        .width(20)
        .height(20)
        .borderRadius(10)
        .backgroundColor(checked ? this.palette().primary : Color.Transparent)
        .border({
          width: 1.6,
          color: checked ? this.palette().primary : this.palette().divider
        })
      if (checked) {
        Row()
          .width(7)
          .height(7)
          .borderRadius(4)
          .backgroundColor(this.palette().onPrimary)
      }
    }
    .width(20)
    .height(20)
  }

  @Builder
  PassSetupSheet() {
    Column({ space: 14 }) {
      SheetHeader({
        title: this.passSetupAction === 'change' ? '修改同步口令' : '设置同步口令',
        subtitle: '用于端到端加密云端数据',
        onClose: () => { this.showPassSetupSheet = false; }
      })

      Column({ space: 6 }) {
        Text(`同步口令（至少 ${MIN_CLOUD_SYNC_PASSPHRASE_LENGTH} 位）`)
          .fontSize(12)
          .fontColor(this.palette().textSecondary)
        TextInput({ text: this.passInput, placeholder: '输入同步口令' })
          .type(this.showPassPlain ? InputType.Normal : InputType.Password)
          .height(46)
          .borderRadius(12)
          .backgroundColor(this.palette().subtleSurface)
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .onChange((val: string) => {
            this.passInput = val;
            this.passErrorText = '';
          })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      Column({ space: 6 }) {
        Text('确认同步口令')
          .fontSize(12)
          .fontColor(this.palette().textSecondary)
        TextInput({ text: this.passConfirmInput, placeholder: '再次输入同步口令' })
          .type(this.showPassPlain ? InputType.Normal : InputType.Password)
          .height(46)
          .borderRadius(12)
          .backgroundColor(this.palette().subtleSurface)
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .onChange((val: string) => {
            this.passConfirmInput = val;
            this.passErrorText = '';
          })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      if (this.passErrorText) {
        Text(this.passErrorText)
          .fontSize(12.5)
          .fontColor(this.palette().danger)
          .width('100%')
      }

      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
          .fontSize(15)
          .fontColor([this.palette().warning])
          .margin({ top: 2 })
        Text('口令仅保存在本机安全芯片，不会上传云端。请务必牢记，遗忘后将无法解密云端历史数据。')
          .fontSize(12)
          .fontColor(this.palette().textSecondary)
          .lineHeight(18)
          .layoutWeight(1)
      }
      .alignItems(VerticalAlign.Top)
      .width('100%')

      Row({ space: 10 }) {
        Button('取消')
          .layoutWeight(1)
          .height(42)
          .fontSize(14.5)
          .fontColor(this.palette().textPrimary)
          .backgroundColor(this.palette().subtleSurface)
          .borderRadius(21)
          .onClick(() => { this.showPassSetupSheet = false; })

        Button(this.isBusy ? '加密同步中…' : '确认')
          .layoutWeight(1)
          .height(42)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
          .backgroundColor(this.palette().primary)
          .borderRadius(21)
          .enabled(!this.isBusy)
          .onClick(() => { this.handleConfirmPassSetup(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 22 })
  }

  @Builder
  UnlockSheet() {
    Column({ space: 14 }) {
      SheetHeader({
        title: '输入同步口令',
        subtitle: `解锁云端 ${this.cloudState.remoteAccountCount} 个加密账号并合并到本机`,
        onClose: () => { this.showUnlockSheet = false; }
      })

      Column({ space: 6 }) {
        Text('同步口令')
          .fontSize(12)
          .fontColor(this.palette().textSecondary)
        TextInput({ text: this.unlockPassInput, placeholder: '请输入其他设备设置的同步口令' })
          .type(InputType.Password)
          .height(46)
          .borderRadius(12)
          .backgroundColor(this.palette().subtleSurface)
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .onChange((val: string) => {
            this.unlockPassInput = val;
            this.unlockErrorText = '';
          })
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')

      if (this.unlockErrorText) {
        Text(this.unlockErrorText)
          .fontSize(12.5)
          .fontColor(this.palette().danger)
          .width('100%')
      }

      Row({ space: 10 }) {
        Button('取消')
          .layoutWeight(1)
          .height(42)
          .fontSize(14.5)
          .fontColor(this.palette().textPrimary)
          .backgroundColor(this.palette().subtleSurface)
          .borderRadius(21)
          .onClick(() => { this.showUnlockSheet = false; })

        Button(this.isBusy ? '解锁中…' : '解锁并同步')
          .layoutWeight(1)
          .height(42)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
          .backgroundColor(this.palette().primary)
          .borderRadius(21)
          .enabled(!this.isBusy)
          .onClick(() => { this.handleConfirmUnlock(); })
      }
      .width('100%')

      Button('忘记口令？用本机数据重置云端')
        .width('100%')
        .height(36)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().danger)
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          this.showUnlockSheet = false;
          this.showResetCloudSheet = true;
        })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 20 })
  }

  @Builder
  ResetCloudConfirmSheet() {
    Column({ space: 14 }) {
      SheetHeader({
        title: '用本机数据重置云端',
        onClose: () => { this.showResetCloudSheet = false; }
      })

      Text('重置后将覆盖云空间内无法解密的历史副本，并切换为免口令自动同步。本机现有账号不会丢失。')
        .fontSize(13)
        .fontColor(this.palette().danger)
        .lineHeight(20)
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette().dangerSoft)
        .borderRadius(12)

      Row({ space: 10 }) {
        Button('取消')
          .layoutWeight(1)
          .height(42)
          .fontSize(14.5)
          .fontColor(this.palette().textPrimary)
          .backgroundColor(this.palette().subtleSurface)
          .borderRadius(21)
          .onClick(() => { this.showResetCloudSheet = false; })

        Button(this.isBusy ? '正在重置…' : '确认重置')
          .layoutWeight(1)
          .height(42)
          .fontSize(14.5)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onDanger)
          .backgroundColor(this.palette().danger)
          .borderRadius(21)
          .enabled(!this.isBusy)
          .onClick(() => { this.handleResetCloudWithLocal(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 20 })
  }

  @Builder
  DisableSyncSheet() {
    Column({ space: 12 }) {
      SheetHeader({
        title: '关闭华为云同步',
        subtitle: '本机账号与分组不会受任何影响',
        onClose: () => { this.showDisableSheet = false; }
      })

      Text('你可以仅停止本机同步（保留云端历史副本），或关闭的同时清除华为云空间内的同步副本。')
        .fontSize(12.5)
        .fontColor(this.palette().textSecondary)
        .lineHeight(19)
        .width('100%')
        .padding(12)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(12)

      Button('仅停止本机同步')
        .width('100%')
        .height(44)
        .fontSize(14.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onPrimary)
        .backgroundColor(this.palette().primary)
        .borderRadius(22)
        .enabled(!this.isBusy)
        .onClick(() => { this.handleDisableSync(false); })

      Button('关闭并清除云端副本')
        .width('100%')
        .height(44)
        .fontSize(14.5)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onDanger)
        .backgroundColor(this.palette().danger)
        .borderRadius(22)
        .enabled(!this.isBusy)
        .onClick(() => { this.handleDisableSync(true); })

      Button('取消')
        .width('100%')
        .height(42)
        .fontSize(14.5)
        .fontColor(this.palette().textPrimary)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(21)
        .onClick(() => { this.showDisableSheet = false; })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 20 })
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
              [this.palette().ambientCloudTop, 0.0],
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

          Text('华为云同步')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 16, top: this.safeTopVp + 6, bottom: 8 })

        if (!this.cloudState.supported) {
          Column({ space: 12 }) {
            Stack({ alignContent: Alignment.Center }) {
              Row()
                .width(64)
                .height(64)
                .borderRadius(20)
                .backgroundColor(this.palette().subtleSurface)
              SymbolGlyph($r('sys.symbol.cloud'))
                .fontSize(30)
                .fontColor([this.palette().textTertiary])
            }
            Text('当前系统暂不支持华为云同步')
              .fontSize(17)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.palette().textPrimary)
              .margin({ top: 4 })
            Text('华为云空间同步需升级至 HarmonyOS 6.1.0 及以上，且云空间版本不低于 6.3.0。本地全部功能均可正常离线使用。')
              .fontSize(13)
              .fontColor(this.palette().textSecondary)
              .textAlign(TextAlign.Center)
              .lineHeight(20)
              .padding({ left: 28, right: 28 })
            Button('使用备份与迁移文件')
              .height(40)
              .padding({ left: 22, right: 22 })
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .backgroundColor(this.palette().primarySoft)
              .borderRadius(20)
              .margin({ top: 8 })
              .onClick(() => {
                this.getUIContext().getRouter().pushUrl({ url: 'pages/BackupHubPage' });
              })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: this.safeBottomVp + 72 })
        } else {
          Scroll() {
            Column({ space: 16 }) {
              this.TopProfileCard()

              if (this.cloudState.health === 'system_disabled') {
                Column({ space: 12 }) {
                  Row({ space: 12 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      Row()
                        .width(38)
                        .height(38)
                        .borderRadius(11)
                        .backgroundColor(this.palette().warningSoft)
                      SymbolGlyph($r('sys.symbol.exclamationmark_triangle'))
                        .fontSize(20)
                        .fontColor([this.palette().warning])
                    }
                    Column({ space: 4 }) {
                      Text('系统云空间同步未开启')
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette().textPrimary)
                      Text('请先登录华为账号，并在系统「设置 → 华为账号 → 云空间」中打开「知护2FA」开关。')
                        .fontSize(12)
                        .fontColor(this.palette().textSecondary)
                        .lineHeight(18)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                  }
                  .alignItems(VerticalAlign.Top)
                  .width('100%')

                  Row({ space: 10 }) {
                    Button('重新检测')
                      .layoutWeight(1)
                      .height(40)
                      .fontSize(14)
                      .fontColor(this.palette().textPrimary)
                      .backgroundColor(this.palette().subtleSurface)
                      .borderRadius(20)
                      .enabled(!this.isBusy)
                      .onClick(() => { this.handleManualSync(); })

                    Button('前往设置')
                      .layoutWeight(1)
                      .height(40)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().onPrimary)
                      .backgroundColor(this.palette().primary)
                      .borderRadius(20)
                      .onClick(() => { this.handleOpenSystemSettings(); })
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette().cardBg)
                .borderRadius(16)
              }

              // Primary Cloud Sync Toggle + Immediate Sync Action Card
              Column({ space: 0 }) {
                Row({ space: 12 }) {
                  Column({ space: 2 }) {
                    Text('云同步')
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().textPrimary)
                    Text(
                      this.cloudState.health === 'needs_passphrase'
                        ? '云端数据已加密，点击下方验证同步口令'
                        : this.cloudState.enabled
                          ? `上次同步：${this.formatSyncTime(this.cloudState.lastSyncAt)} · 数据变更自动同步`
                          : '未开启 · 开启后加密同步至华为云空间'
                    )
                      .fontSize(12)
                      .fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Stack() {
                    Toggle({ type: ToggleType.Switch, isOn: this.cloudState.enabled })
                      .selectedColor(this.palette().primary)
                      .hitTestBehavior(HitTestMode.None)
                  }
                  .enabled(!this.isBusy)
                  .accessibilityText(this.cloudState.enabled ? '关闭云同步' : '开启云同步')
                  .onClick(() => { this.handleToggleCloudSync(!this.cloudState.enabled); })
                }
                .width('100%')
                .padding({ left: 16, right: 16, top: 13, bottom: 13 })

                if (this.cloudState.enabled) {
                  Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 16, right: 16 })

                  Row({ space: 6 }) {
                    if (this.isBusy || this.cloudState.health === 'syncing') {
                      LoadingProgress().width(16).height(16).color(this.palette().primary)
                      Text('正在同步…')
                        .fontSize(14.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette().primary)
                    } else if (this.cloudState.health === 'needs_passphrase') {
                      SymbolGlyph($r('sys.symbol.lock_fill'))
                        .fontSize(15)
                        .fontColor([this.palette().primary])
                      Text('输入同步口令解锁')
                        .fontSize(14.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette().primary)
                    } else {
                      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                        .fontSize(15)
                        .fontColor([this.palette().primary])
                      Text('立即同步')
                        .fontSize(14.5)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette().primary)
                    }
                  }
                  .width('100%')
                  .justifyContent(FlexAlign.Center)
                  .padding({ top: 13, bottom: 13 })
                  .onClick(() => {
                    if (this.cloudState.health === 'needs_passphrase') {
                      this.unlockPassInput = '';
                      this.unlockErrorText = '';
                      this.showUnlockSheet = true;
                    } else {
                      this.handleManualSync();
                    }
                  })
                }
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

              // Pure 2-option Radio card for Encryption Mode
              Column({ space: 8 }) {
                Text('加密方式')
                  .fontSize(13)
                  .fontColor(this.palette().textSecondary)
                  .padding({ left: 4 })

                Column({ space: 0 }) {
                  Row({ space: 12 }) {
                    Column({ space: 2 }) {
                      Text('免口令自动同步')
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette().textPrimary)
                      Text('由华为云空间自动加密，换机登录同一华为账号即可恢复')
                        .fontSize(12)
                        .fontColor(this.palette().textSecondary)
                        .lineHeight(17)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    this.RadioCircle(this.selectedMode === 'cloud_auto')
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  .onClick(() => { this.handleSelectEncMode('cloud_auto'); })

                  Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 16, right: 16 })

                  Row({ space: 12 }) {
                    Column({ space: 2 }) {
                      Text('独立同步口令')
                        .fontSize(15)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette().textPrimary)
                      Text('叠加端到端加密，仅凭口令可解开，换机需验证口令')
                        .fontSize(12)
                        .fontColor(this.palette().textSecondary)
                        .lineHeight(17)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)
                    this.RadioCircle(this.selectedMode === 'passphrase_e2ee')
                  }
                  .width('100%')
                  .padding({ left: 16, right: 16, top: 12, bottom: 12 })
                  .onClick(() => { this.handleSelectEncMode('passphrase_e2ee'); })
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

              // Independent card for changing passphrase (only when enabled & in E2EE mode)
              if (this.cloudState.enabled && this.selectedMode === 'passphrase_e2ee') {
                Row({ space: 13 }) {
                  if (this.isLuminous()) {
                    Stack({ alignContent: Alignment.Center }) {
                      Row()
                        .width(32)
                        .height(32)
                        .borderRadius(10)
                        .backgroundColor(getBadgeColors('blue', this.isDarkMode).bg)
                      SymbolGlyph($r('sys.symbol.key'))
                        .fontSize(17)
                        .fontColor([getBadgeColors('blue', this.isDarkMode).fg])
                    }
                  } else {
                    SymbolGlyph($r('sys.symbol.key'))
                      .fontSize(20)
                      .fontColor([this.palette().textPrimary])
                      .width(24)
                  }
                  Column({ space: 2 }) {
                    Text('修改同步口令')
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().textPrimary)
                    Text('更换后将用新口令重新加密云端数据')
                      .fontSize(12)
                      .fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(16)
                    .fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 15, right: 14, top: 13, bottom: 13 })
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
                  this.passSetupAction = 'change';
                  this.passInput = '';
                  this.passConfirmInput = '';
                  this.passErrorText = '';
                  this.showPassPlain = false;
                  this.showPassSetupSheet = true;
                })
              }

              Text(
                this.cloudState.enabled
                  ? '关闭云同步开关时，可选择仅停止本机同步或同时清除云端副本，本机数据不受影响。'
                  : '数据保存在你本人的华为云空间，无第三方服务器。开启前请确保系统「设置 → 华为账号 → 云空间」中「知护2FA」已打开。'
              )
                .fontSize(11.5)
                .fontColor(this.palette().textTertiary)
                .lineHeight(18)
                .padding({ left: 6, right: 6 })
                .width('100%')
            }
            .padding({ left: 16, right: 16, top: 6, bottom: this.safeBottomVp + 24 })
          }
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .layoutWeight(1)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Color.Transparent)
      .bindSheet($$this.showPassSetupSheet, this.PassSetupSheet(), contentSheetOptions(this.palette().cardBg))

      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.showUnlockSheet, this.UnlockSheet(), contentSheetOptions(this.palette().cardBg))

      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.showDisableSheet, this.DisableSyncSheet(), contentSheetOptions(this.palette().cardBg))

      Row()
        .width(0)
        .height(0)
        .bindSheet($$this.showResetCloudSheet, this.ResetCloudConfirmSheet(), contentSheetOptions(this.palette().cardBg))

      LockOverlay()
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().pageBg)
  }
}
