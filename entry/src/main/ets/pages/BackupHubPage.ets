import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import {
  encodeGoogleMigrationUris,
  exportAegisPlainJson,
  exportEncryptedTextBackup,
  exportPlainTextBackup,
  exportUriListText
} from '@zerokey/core';
import { LockOverlay } from '../components/LockOverlay';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

type BackupSubPage = 'hub' | 'create_backup' | 'export_other';
type PlainExportFormat = 'zerokey_backup' | 'google_qr' | 'google_text' | 'plain_uri' | 'aegis_json';

@Entry
@Component
struct BackupHubPage {
  private readonly store: VaultStore = VaultStore.getInstance();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('sensitiveClearEpoch') @Watch('clearSensitiveOutputs') sensitiveClearEpoch: number = 0;

  @State subPage: BackupSubPage = 'hub';
  @State activeCount: number = this.store.getActiveAccounts().length;

  @State useEncryptedBackup: boolean = true;
  @State backupPassword: string = '';
  @State backupPasswordConfirm: string = '';
  @State showPass1: boolean = false;
  @State showPass2: boolean = false;
  @State isBusy: boolean = false;

  // Export to Other Authenticators (unified confirmation + system auth)
  @State selectedExportFormat: PlainExportFormat = 'google_qr';
  @State exportSummaryText: string = '';
  @State showConfirmExportSheet: boolean = false;
  @State googleQrUris: string[] = [];
  @State googleQrIndex: number = 0;
  @State googleQrPixelMap: image.PixelMap | null = null;
  @State showGoogleQrPreview: boolean = false;

  private sensitiveActionEpoch: number = 0;

  onPageShow(): void {
    this.activeCount = this.store.getActiveAccounts().length;
  }

  aboutToDisappear(): void {
    this.clearSensitiveOutputs();
  }

  onBackPress(): boolean {
    if (this.isVaultLocked) {
      return true;
    }
    if (this.showGoogleQrPreview) {
      this.clearSensitiveOutputs();
      return true;
    }
    if (this.showConfirmExportSheet) {
      this.showConfirmExportSheet = false;
      return true;
    }
    if (this.subPage !== 'hub') {
      this.clearSensitiveOutputs();
      this.subPage = 'hub';
      return true;
    }
    return false;
  }

  clearSensitiveOutputs(): void {
    this.sensitiveActionEpoch++;
    this.googleQrUris = [];
    this.googleQrIndex = 0;
    this.googleQrPixelMap = null;
    this.showGoogleQrPreview = false;
    this.showConfirmExportSheet = false;
    this.backupPassword = '';
    this.backupPasswordConfirm = '';
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private async authorizeSensitiveAction(title: string, force: boolean = false): Promise<boolean> {
    const outcome = await this.store.authenticateSensitiveAction(title, force);
    if (outcome === 'success') {
      return true;
    }
    if (outcome === 'no_credential') {
      this.toast('请先设置设备解锁方式（锁屏密码、人脸或指纹）');
    } else if (outcome === 'failed') {
      this.toast('身份验证未通过');
    }
    return false;
  }

  private async buildEncryptedBackupContent(): Promise<string | null> {
    const accounts = this.store.getActiveAccounts();
    if (accounts.length === 0) {
      this.toast('当前没有可备份的账号');
      return null;
    }
    const password = this.backupPassword;
    if (password.length < 8) {
      this.toast('请设置至少 8 位独立且难猜的备份口令');
      return null;
    }
    if (password !== this.backupPasswordConfirm) {
      this.toast('两次输入的备份口令不一致');
      return null;
    }
    if (this.store.getSettings().biometricLockEnabled) {
      const authed = await this.authorizeSensitiveAction('验证身份以创建加密备份', true);
      if (!authed) {
        return null;
      }
    }
    if (this.subPage !== 'create_backup' || this.isVaultLocked) {
      return null;
    }
    return exportEncryptedTextBackup(accounts, password, this.store.crypto);
  }

  private async saveBackupFile(content: string, encrypted: boolean): Promise<void> {
    this.store.beginExternalSystemFlow();
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const saved = await this.store.transfer.saveTextFile(
        ctx,
        encrypted ? `zerokey-backup-${Date.now()}.zkbak` : `zerokey-backup-plain-${Date.now()}.json`,
        content
      );
      if (saved) {
        triggerSoftHaptic();
        this.toast(encrypted ? '加密备份文件已保存' : '明文备份文件已保存');
      }
    } finally {
      this.store.endExternalSystemFlow();
    }
  }

  private async handleEncryptedBackup(copy: boolean): Promise<void> {
    if (this.isBusy) {
      return;
    }
    this.isBusy = true;
    try {
      const armored = await this.buildEncryptedBackupContent();
      if (!armored || this.subPage !== 'create_backup' || this.isVaultLocked) {
        return;
      }
      if (copy) {
        const ok = await this.store.transfer.copyText(armored);
        if (ok) {
          triggerSoftHaptic();
        }
        this.toast(ok ? '已复制加密备份文本，请妥善保存口令' : '复制失败，请重试');
      } else {
        await this.saveBackupFile(armored, true);
      }
    } catch {
      this.toast('创建加密备份失败，请重试');
    } finally {
      this.isBusy = false;
    }
  }

  private openPlaintextExportConfirm(format: PlainExportFormat): void {
    if (this.isBusy) {
      return;
    }
    const accounts = this.store.getActiveAccounts();
    if (accounts.length === 0) {
      this.toast('当前没有可导出的账号');
      return;
    }
    this.selectedExportFormat = format;

    if (format === 'google_qr' || format === 'google_text') {
      let compatible = 0;
      let incompatible = 0;
      for (let i = 0; i < accounts.length; i++) {
        if (accounts[i].type === 'STEAM') {
          incompatible++;
        } else {
          compatible++;
        }
      }
      this.exportSummaryText = incompatible > 0
        ? `所选格式可导出 ${compatible} 个账号，另有 ${incompatible} 个 Steam 账号不兼容将跳过。`
        : `所选格式可导出全部 ${compatible} 个账号（回收站账号不参与导出）。`;
    } else if (format === 'zerokey_backup') {
      this.exportSummaryText = '将备份 ' + accounts.length + ' 个账号。恢复时无需输入备份口令。';
    } else {
      this.exportSummaryText = `所选格式可导出全部 ${accounts.length} 个账号（回收站账号不参与导出）。`;
    }
    this.showConfirmExportSheet = true;
  }

  private async executeVerifiedPlaintextExport(): Promise<void> {
    if (this.isBusy || !this.showConfirmExportSheet) {
      return;
    }
    const format = this.selectedExportFormat;
    const sourcePage = this.subPage;
    const epoch = this.sensitiveActionEpoch;
    this.isBusy = true;
    this.showConfirmExportSheet = false;
    try {
      const authed = await this.authorizeSensitiveAction('验证身份以导出账号密钥');
      if (authed && this.subPage === sourcePage && this.sensitiveActionEpoch === epoch && !this.isVaultLocked) {
        await this.exportPlaintext(format, epoch);
      }
    } catch {
      this.toast('导出失败，请重试');
    } finally {
      this.isBusy = false;
    }
  }

  private async exportPlaintext(format: PlainExportFormat, epoch: number): Promise<void> {
    const accounts = this.store.getActiveAccounts();
    if (accounts.length === 0) {
      this.toast('当前没有可导出的账号');
      return;
    }
    if (format === 'zerokey_backup') {
      await this.saveBackupFile(exportPlainTextBackup(accounts), false);
    } else if (format === 'google_qr') {
      const encoded = encodeGoogleMigrationUris(accounts, 10);
      if (encoded.uris.length === 0) {
        this.toast('没有可兼容 Google 迁移协议的账号');
        return;
      }
      const qr = await this.store.scan.createQrPixelMap(encoded.uris[0], 560);
      if (this.sensitiveActionEpoch === epoch && !this.isVaultLocked) {
        this.googleQrUris = encoded.uris;
        this.googleQrIndex = 0;
        this.googleQrPixelMap = qr;
        this.showGoogleQrPreview = true;
      }
    } else if (format === 'google_text') {
      const encoded = encodeGoogleMigrationUris(accounts, 10);
      if (encoded.uris.length === 0) {
        this.toast('没有可兼容 Google 迁移协议的账号');
        return;
      }
      const ok = await this.store.transfer.copyText(encoded.uris.join('\n'), 60);
      this.toast(ok ? '已复制 Google 迁移链接（60秒后尝试清理）' : '复制失败，请重试');
    } else if (format === 'plain_uri') {
      const ok = await this.store.transfer.copyText(exportUriListText(accounts), 60);
      this.toast(ok ? '已复制通用明文链接（60秒后尝试清理）' : '复制失败，请重试');
    } else if (format === 'aegis_json') {
      this.store.beginExternalSystemFlow();
      try {
        const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
        const saved = await this.store.transfer.saveTextFile(
          ctx,
          `zerokey-aegis-${Date.now()}.json`,
          exportAegisPlainJson(accounts)
        );
        if (saved) {
          triggerSoftHaptic();
          this.toast('已保存 Aegis 兼容 JSON 文件');
        }
      } finally {
        this.store.endExternalSystemFlow();
      }
    }
  }

  private plaintextConfirmTitle(): string {
    if (this.selectedExportFormat === 'zerokey_backup') {
      return '保存明文备份';
    }
    if (this.selectedExportFormat === 'google_qr') {
      return '确认导出迁移码';
    }
    return this.selectedExportFormat === 'aegis_json' ? '确认导出明文文件' : '确认复制明文链接';
  }

  @Builder
  PlaintextConfirmSheet() {
    Column({ space: 14 }) {
      SheetHeader({
        title: this.plaintextConfirmTitle(),
        onClose: () => { this.showConfirmExportSheet = false; }
      })

      Column({ space: 6 }) {
        Text('导出内容包含账号密钥')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().warning)
        Text('拿到密钥的人可以生成验证码。请仅在受信任的设备间使用。')
          .fontSize(13)
          .fontColor(this.palette().warning)
          .lineHeight(19)
      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding(14)
      .backgroundColor(this.palette().warningSoft)
      .borderRadius(12)

      Text(this.exportSummaryText)
        .fontSize(13)
        .fontColor(this.palette().textSecondary)
        .width('100%')

      Button(this.store.getSettings().sensitiveAuthEnabled ? '验证身份并继续' : '继续')
        .width('100%')
        .height(48)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onPrimary)
        .backgroundColor(this.palette().primary)
        .borderRadius(12)
        .onClick(() => { this.executeVerifiedPlaintextExport(); })

      Button('取消')
        .width('100%')
        .height(46)
        .fontSize(15)
        .fontColor(this.palette().textPrimary)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(12)
        .onClick(() => { this.showConfirmExportSheet = false; })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
  }

  @Builder
  GoogleQrSheet() {
    Column({ space: 14 }) {
      SheetHeader({
        title: 'Google 迁移码',
        subtitle: `${this.googleQrIndex + 1} / ${this.googleQrUris.length}`,
        onClose: () => { this.clearSensitiveOutputs(); }
      })

      if (this.googleQrPixelMap) {
        Column() {
          Image(this.googleQrPixelMap)
            .width('100%')
            .aspectRatio(1)
            .objectFit(ImageFit.Contain)
        }
        .width('100%')
        .constraintSize({ maxWidth: 260 })
        .padding(12)
        .backgroundColor('#FFFFFF')
        .borderRadius(16)
      }

      if (this.googleQrUris.length > 1) {
        Row({ space: 16 }) {
          Button('上一张')
            .height(48)
            .fontColor(this.palette().textPrimary)
            .backgroundColor(this.palette().subtleSurface)
            .borderRadius(10)
            .enabled(this.googleQrIndex > 0)
            .onClick(async () => {
              this.googleQrIndex--;
              this.googleQrPixelMap = await this.store.scan.createQrPixelMap(this.googleQrUris[this.googleQrIndex], 560);
            })

          Button('下一张')
            .height(48)
            .fontColor(this.palette().textPrimary)
            .backgroundColor(this.palette().subtleSurface)
            .borderRadius(10)
            .enabled(this.googleQrIndex < this.googleQrUris.length - 1)
            .onClick(async () => {
              this.googleQrIndex++;
              this.googleQrPixelMap = await this.store.scan.createQrPixelMap(this.googleQrUris[this.googleQrIndex], 560);
            })
        }
      }

      Text('离开、锁屏或切后台时将自动清除此二维码。')
        .fontSize(12)
        .fontColor(this.palette().warning)

      Button('完成并清除')
        .width('100%')
        .height(44)
        .fontColor(this.palette().textPrimary)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(12)
        .onClick(() => { this.clearSensitiveOutputs(); })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
  }

  @Builder
  BackupModeButton(encrypted: boolean) {
    Button(encrypted ? '加密备份' : '明文备份')
      .layoutWeight(1)
      .height(48)
      .fontSize(14)
      .fontWeight(this.useEncryptedBackup === encrypted ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.useEncryptedBackup === encrypted ? this.palette().onPrimary : this.palette().textPrimary)
      .backgroundColor(this.useEncryptedBackup === encrypted ? this.palette().primary : this.palette().subtleSurface)
      .borderRadius(12)
      .enabled(!this.isBusy)
      .onClick(() => {
        if (this.useEncryptedBackup === encrypted) {
          return;
        }
        this.useEncryptedBackup = encrypted;
        this.backupPassword = '';
        this.backupPasswordConfirm = '';
        this.showPass1 = false;
        this.showPass2 = false;
      })
  }

  build() {
    Stack() {
      Column() {
        // Header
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
            if (this.subPage !== 'hub') {
              this.clearSensitiveOutputs();
              this.subPage = 'hub';
            } else {
              this.getUIContext().getRouter().back();
            }
          })

          Text(
            this.subPage === 'create_backup'
              ? '创建备份'
              : this.subPage === 'export_other'
                ? '导出到其他验证器'
                : '备份与迁移'
          )
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeTopVp + 8, bottom: 10 })

        if (this.subPage === 'hub') {
          Column({ space: 0 }) {
            Row({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                SymbolGlyph($r('sys.symbol.lock_fill')).fontSize(18).fontColor([this.palette().primary])
              }
              Column({ space: 2 }) {
                Text('创建备份').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                Text('本应用备份与恢复，支持加密或明文').fontSize(12).fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
            }
            .width('100%')
            .padding(14)
            .onClick(() => {
              this.activeCount = this.store.getActiveAccounts().length;
              this.useEncryptedBackup = true;
              this.subPage = 'create_backup';
            })

            Divider().color(this.palette().divider).margin({ left: 64 })

            Row({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                SymbolGlyph($r('sys.symbol.square_and_arrow_down')).fontSize(18).fontColor([this.palette().primary])
              }
              Column({ space: 2 }) {
                Text('导入备份').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                Text('从零钥、Google、Aegis 等恢复或迁入').fontSize(12).fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
            }
            .width('100%')
            .padding(14)
            .onClick(() => {
              this.store.setImportSession({ mode: 'source', rawPayload: '', singleEntry: null });
              this.getUIContext().getRouter().pushUrl({ url: 'pages/ImportPage' });
            })

            Divider().color(this.palette().divider).margin({ left: 64 })

            Row({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                SymbolGlyph($r('sys.symbol.qrcode')).fontSize(18).fontColor([this.palette().primary])
              }
              Column({ space: 2 }) {
                Text('导出到其他验证器').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                Text('跨软件迁移：Google 码、明文链接与 Aegis').fontSize(12).fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
            }
            .width('100%')
            .padding(14)
            .onClick(() => {
              this.subPage = 'export_other';
            })
          }
          .backgroundColor(this.palette().cardBg)
          .borderRadius(20)
          .border({ width: 0.5, color: this.palette().cardBorder })
          .shadow({ radius: 10, color: this.palette().cardShadow, offsetY: 2 })
          .margin({ left: 16, right: 16, top: 6 })
        } else if (this.subPage === 'create_backup') {
          Column({ space: 14 }) {
            Scroll() {
              Column({ space: 14 }) {
                Row({ space: 12 }) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row().width(40).height(40).borderRadius(11).backgroundColor(this.palette().primarySoft)
                    SymbolGlyph($r('sys.symbol.lock_fill')).fontSize(20).fontColor([this.palette().primary])
                  }
                  Column({ space: 2 }) {
                    Text(`备份 ${this.activeCount} 个账号`)
                      .fontSize(16)
                      .fontWeight(FontWeight.Bold)
                      .fontColor(this.palette().textPrimary)
                    Text(this.useEncryptedBackup ? '使用口令加密并保存到文件或文本' : '保存为零钥明文 JSON 文件')
                      .fontSize(12)
                      .fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                }
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette().cardBg)
                .borderRadius(20)
                .border({ width: 0.5, color: this.palette().cardBorder })
                .shadow({ radius: 10, color: this.palette().cardShadow, offsetY: 2 })

                Column({ space: 14 }) {
                  Row({ space: 8 }) {
                    this.BackupModeButton(true)
                    this.BackupModeButton(false)
                  }
                  .width('100%')

                  if (this.useEncryptedBackup) {
                    Text('恢复时需要你设置的备份口令。请使用独立且难猜的口令（至少 8 位），并与备份文件分开保存。')
                      .fontSize(12)
                      .fontColor(this.palette().textSecondary)
                      .lineHeight(18)
                      .width('100%')
                      .padding(12)
                      .backgroundColor(this.palette().subtleSurface)
                      .borderRadius(12)

                    Column({ space: 6 }) {
                      Text('备份口令').fontSize(12).fontColor(this.palette().textSecondary)
                      Row() {
                        TextInput({ placeholder: '输入至少 8 位备份口令', text: this.backupPassword })
                          .type(this.showPass1 ? InputType.Normal : InputType.Password)
                          .showPasswordIcon(false)
                          .layoutWeight(1)
                          .height(46)
                          .fontColor(this.palette().textPrimary)
                          .placeholderColor(this.palette().textTertiary)
                          .backgroundColor(Color.Transparent)
                          .onChange((v: string) => { this.backupPassword = v; })

                        Button({ type: ButtonType.Normal }) {
                          SymbolGlyph(this.showPass1 ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                            .fontSize(18)
                            .fontColor([this.palette().textSecondary])
                        }
                        .width(44)
                        .height(44)
                        .backgroundColor(Color.Transparent)
                        .onClick(() => { this.showPass1 = !this.showPass1; })
                      }
                      .width('100%')
                      .backgroundColor(this.palette().subtleSurface)
                      .borderRadius(12)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .width('100%')

                    Column({ space: 6 }) {
                      Text('确认口令').fontSize(12).fontColor(this.palette().textSecondary)
                      Row() {
                        TextInput({ placeholder: '再次输入备份口令', text: this.backupPasswordConfirm })
                          .type(this.showPass2 ? InputType.Normal : InputType.Password)
                          .showPasswordIcon(false)
                          .layoutWeight(1)
                          .height(46)
                          .fontColor(this.palette().textPrimary)
                          .placeholderColor(this.palette().textTertiary)
                          .backgroundColor(Color.Transparent)
                          .onChange((v: string) => { this.backupPasswordConfirm = v; })

                        Button({ type: ButtonType.Normal }) {
                          SymbolGlyph(this.showPass2 ? $r('sys.symbol.eye_slash') : $r('sys.symbol.eye'))
                            .fontSize(18)
                            .fontColor([this.palette().textSecondary])
                        }
                        .width(44)
                        .height(44)
                        .backgroundColor(Color.Transparent)
                        .onClick(() => { this.showPass2 = !this.showPass2; })
                      }
                      .width('100%')
                      .backgroundColor(this.palette().subtleSurface)
                      .borderRadius(12)
                    }
                    .alignItems(HorizontalAlign.Start)
                    .width('100%')
                  } else {
                    Text('明文备份包含账号密钥，导入时无需口令。请保存在你信任的位置。')
                      .fontSize(13)
                      .fontColor(this.palette().warning)
                      .lineHeight(19)
                      .width('100%')
                      .padding(12)
                      .backgroundColor(this.palette().warningSoft)
                      .borderRadius(12)
                  }
                }
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette().cardBg)
                .borderRadius(20)
                .border({ width: 0.5, color: this.palette().cardBorder })
                .shadow({ radius: 10, color: this.palette().cardShadow, offsetY: 2 })
              }
              .width('100%')
            }
            .layoutWeight(1)
            .width('100%')
            .align(Alignment.Top)
            .scrollBar(BarState.Auto)

            Button(this.isBusy ? '正在创建备份…' : this.useEncryptedBackup ? '保存加密文件' : '保存明文文件')
              .width('100%')
              .height(48)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().onPrimary)
              .backgroundColor(this.palette().primary)
              .borderRadius(24)
              .enabled(!this.isBusy && this.activeCount > 0)
              .onClick(() => {
                if (this.useEncryptedBackup) {
                  this.handleEncryptedBackup(false);
                } else {
                  this.openPlaintextExportConfirm('zerokey_backup');
                }
              })

            if (this.useEncryptedBackup) {
              Button('复制加密备份文本')
                .width('100%')
                .height(44)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().primary)
                .backgroundColor(Color.Transparent)
                .enabled(!this.isBusy && this.activeCount > 0)
                .onClick(() => { this.handleEncryptedBackup(true); })
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, top: 6, bottom: this.safeBottomVp + 14 })
        } else {
          // ==================== EXPORT TO OTHER AUTHENTICATORS (04-backup.png right) ====================
          Column({ space: 0 }) {
            Row({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                SymbolGlyph($r('sys.symbol.line_viewfinder')).fontSize(18).fontColor([this.palette().primary])
              }
              Column({ space: 2 }) {
                Text('Google 迁移二维码').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                Text('使用兼容的验证器扫描').fontSize(12).fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
            }
            .width('100%')
            .padding(14)
            .onClick(() => { this.openPlaintextExportConfirm('google_qr'); })

            Divider().color(this.palette().divider).margin({ left: 64 })

            Row({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                SymbolGlyph($r('sys.symbol.doc_text_on_doc_text')).fontSize(18).fontColor([this.palette().primary])
              }
              Column({ space: 2 }) {
                Text('Google 迁移链接文本').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                Text('复制 otpauth-migration:// 文本').fontSize(12).fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
            }
            .width('100%')
            .padding(14)
            .onClick(() => { this.openPlaintextExportConfirm('google_text'); })

            Divider().color(this.palette().divider).margin({ left: 64 })

            Row({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                SymbolGlyph($r('sys.symbol.doc_text_on_doc_text')).fontSize(18).fontColor([this.palette().primary])
              }
              Column({ space: 2 }) {
                Text('通用明文链接').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                Text('复制包含密钥的 otpauth:// 链接').fontSize(12).fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
            }
            .width('100%')
            .padding(14)
            .onClick(() => { this.openPlaintextExportConfirm('plain_uri'); })

            Divider().color(this.palette().divider).margin({ left: 64 })

            Row({ space: 14 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row().width(36).height(36).borderRadius(10).backgroundColor(this.palette().primarySoft)
                SymbolGlyph($r('sys.symbol.doc_text')).fontSize(18).fontColor([this.palette().primary])
              }
              Column({ space: 2 }) {
                Text('Aegis 兼容文件').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                Text('保存为明文 JSON').fontSize(12).fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
              SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
            }
            .width('100%')
            .padding(14)
            .onClick(() => { this.openPlaintextExportConfirm('aegis_json'); })
          }
          .backgroundColor(this.palette().cardBg)
          .borderRadius(20)
          .border({ width: 0.5, color: this.palette().cardBorder })
          .shadow({ radius: 10, color: this.palette().cardShadow, offsetY: 2 })
          .margin({ left: 16, right: 16, top: 6 })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().pageBg)
      .bindSheet($$this.showConfirmExportSheet, this.PlaintextConfirmSheet(),
        contentSheetOptions(this.palette().cardBg))

      LockOverlay()
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showGoogleQrPreview, this.GoogleQrSheet(),
      contentSheetOptions(this.palette().cardBg, SheetSize.FIT_CONTENT, () => {
        this.googleQrPixelMap = null;
        this.googleQrUris = [];
      }))
  }
}
