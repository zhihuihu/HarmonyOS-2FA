import { image } from '@kit.ImageKit';
import { curves } from '@kit.ArkUI';
import {
  buildOtpAuthUri,
  isValidBase32,
  normalizeBase32,
  resolveBrandVisual
} from '@zerokey/core';
import type { OtpAccount, OtpAlgorithm, OtpEntryInput, OtpType } from '@zerokey/core';
import {
  BrandIconOption,
  BUILTIN_BRAND_OPTIONS,
  resolveBrandIconResource
} from '../components/BrandIconResolver';
import { LockOverlay } from '../components/LockOverlay';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

interface EditPageParams {
  accountId?: string;
}

@Entry
@Component
struct AccountEditPage {
  private readonly store: VaultStore = VaultStore.getInstance();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('sensitiveClearEpoch') @Watch('clearSensitiveOutputs') sensitiveClearEpoch: number = 0;

  @State editingAccount: OtpAccount | null = null;
  @State issuer: string = '';
  @State accountName: string = '';
  @State secretInput: string = '';
  @State secretVisible: boolean = false;
  @State existingSecretUnlocked: boolean = false;
  @State replacingSecret: boolean = false;

  @State showAdvanced: boolean = false;
  @State type: OtpType = 'TOTP';
  @State algorithm: OtpAlgorithm = 'SHA1';
  @State digits: number = 6;
  @State period: number = 30;
  @State counter: number = 0;
  @State groupName: string = '';
  @State availableGroups: string[] = [];
  @State showInlineNewGroup: boolean = false;
  @State inlineNewGroupName: string = '';
  @State note: string = '';
  @State selectedIconKey: string = 'auto';
  @State showIconPicker: boolean = false;
  @State iconSearchKeyword: string = '';

  @State pendingExportKind: '' | 'qr' | 'uri' = '';
  @State showExportConfirmSheet: boolean = false;
  @State qrPixelMap: image.PixelMap | null = null;
  @State showQrSheet: boolean = false;
  @State isSaving: boolean = false;
  @State isHandlingSensitiveAction: boolean = false;

  private sensitiveActionEpoch: number = 0;
  private autoFilledIssuer: string = '';

  aboutToAppear(): void {
    this.availableGroups = this.store.getAllGroups();
    this.groupName = this.store.getDefaultGroupForNewAccount();
    const params = this.getUIContext().getRouter().getParams() as EditPageParams | undefined;
    if (params && params.accountId) {
      const found = this.store.findById(params.accountId);
      if (found) {
        this.editingAccount = found;
        this.issuer = found.issuer;
        this.accountName = found.accountName;
        this.type = found.type;
        this.algorithm = found.algorithm;
        this.digits = found.digits;
        this.period = found.period;
        this.counter = found.counter;
        this.groupName = found.groupName;
        this.note = found.note;
        this.selectedIconKey = found.iconKey && found.iconKey !== 'default' ? found.iconKey : 'auto';
      }
    }
  }

  aboutToDisappear(): void {
    this.clearSensitiveOutputs();
  }

  onBackPress(): boolean {
    if (this.isVaultLocked) {
      return true;
    }
    if (this.showQrSheet) {
      this.clearSensitiveOutputs();
      return true;
    }
    if (this.showExportConfirmSheet) {
      this.showExportConfirmSheet = false;
      return true;
    }
    if (this.showIconPicker) {
      this.showIconPicker = false;
      return true;
    }
    return false;
  }

  clearSensitiveOutputs(): void {
    this.sensitiveActionEpoch++;
    this.qrPixelMap = null;
    this.showQrSheet = false;
    this.showExportConfirmSheet = false;
    this.existingSecretUnlocked = false;
    this.secretVisible = false;
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private applyBrandIconSelection(opt: BrandIconOption): void {
    this.selectedIconKey = opt.key;
    if (!this.issuer.trim() || (this.autoFilledIssuer.length > 0 && this.issuer === this.autoFilledIssuer)) {
      this.issuer = opt.label;
      this.autoFilledIssuer = opt.label;
    }
  }

  private applyAutoIconSelection(): void {
    this.selectedIconKey = 'auto';
    if (this.autoFilledIssuer.length > 0 && this.issuer === this.autoFilledIssuer) {
      this.issuer = '';
      this.autoFilledIssuer = '';
    }
  }

  private getEffectiveIconKey(): string {
    if (this.selectedIconKey !== 'auto') {
      return this.selectedIconKey;
    }
    return resolveBrandVisual(this.issuer, this.accountName).iconKey;
  }

  private getEffectiveIconResource(): Resource | null {
    return resolveBrandIconResource(this.getEffectiveIconKey());
  }

  private getSelectedIconLabel(): string {
    if (this.selectedIconKey === 'auto') {
      return '自动匹配';
    }
    for (let i = 0; i < BUILTIN_BRAND_OPTIONS.length; i++) {
      if (BUILTIN_BRAND_OPTIONS[i].key === this.selectedIconKey) {
        return BUILTIN_BRAND_OPTIONS[i].label;
      }
    }
    return '自定义图标';
  }

  private getQuickPickIcons(): BrandIconOption[] {
    return BUILTIN_BRAND_OPTIONS.slice(0, 12);
  }

  private getFilteredBrandIcons(): BrandIconOption[] {
    const kw = this.iconSearchKeyword.trim().toLowerCase();
    if (!kw) {
      return BUILTIN_BRAND_OPTIONS;
    }
    const out: BrandIconOption[] = [];
    for (let i = 0; i < BUILTIN_BRAND_OPTIONS.length; i++) {
      const opt = BUILTIN_BRAND_OPTIONS[i];
      if (opt.label.toLowerCase().includes(kw) || opt.key.toLowerCase().includes(kw)) {
        out.push(opt);
      }
    }
    return out;
  }

  private getAdvancedSummary(): string {
    const typeText = this.type === 'HOTP' ? 'HOTP' : this.type === 'STEAM' ? 'Steam' : 'TOTP';
    if (this.type === 'STEAM') {
      return `${typeText} · 5 位 · 30 秒`;
    }
    if (this.type === 'HOTP') {
      return `${typeText} · ${this.digits} 位 · ${this.algorithm}`;
    }
    return `${typeText} · ${this.digits} 位 · ${this.period} 秒 · ${this.algorithm}`;
  }

  private async authorizeSensitiveAction(title: string): Promise<boolean> {
    const outcome = await this.store.authenticateSensitiveAction(title);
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

  private async handleRevealExistingSecret(): Promise<void> {
    if (!this.editingAccount || this.isHandlingSensitiveAction) {
      return;
    }
    if (this.existingSecretUnlocked) {
      this.existingSecretUnlocked = false;
      return;
    }
    const epoch = this.sensitiveActionEpoch;
    this.isHandlingSensitiveAction = true;
    try {
      const ok = await this.authorizeSensitiveAction('验证身份以查看原始密钥');
      if (ok && this.sensitiveActionEpoch === epoch && !this.isVaultLocked) {
        this.existingSecretUnlocked = true;
      }
    } finally {
      this.isHandlingSensitiveAction = false;
    }
  }

  private async handleSave(): Promise<void> {
    if (this.isSaving) {
      return;
    }
    if (!this.issuer.trim() && !this.accountName.trim()) {
      this.toast('请至少填写服务名称或账号名称');
      return;
    }

    const needSecretValidation = !this.editingAccount || this.replacingSecret;
    let finalSecret = this.editingAccount ? this.editingAccount.secret : '';
    if (needSecretValidation) {
      const cleaned = normalizeBase32(this.secretInput);
      if (!isValidBase32(cleaned)) {
        this.toast('密钥格式无效，请输入有效的 Base32 密钥');
        return;
      }
      finalSecret = cleaned;
    }

    this.isSaving = true;
    try {
      if (this.editingAccount) {
        const updated: OtpAccount = {
          id: this.editingAccount.id,
          type: this.type,
          issuer: this.issuer.trim(),
          accountName: this.accountName.trim(),
          secret: finalSecret,
          algorithm: this.type === 'STEAM' ? 'SHA1' : this.algorithm,
          digits: this.type === 'STEAM' ? 5 : this.digits,
          period: this.period > 0 ? this.period : 30,
          counter: this.counter >= 0 ? this.counter : 0,
          groupName: this.groupName.trim(),
          note: this.note.trim(),
          iconKey: this.getEffectiveIconKey(),
          isPinned: this.editingAccount.isPinned,
          sortOrder: this.editingAccount.sortOrder,
          createdAt: this.editingAccount.createdAt,
          updatedAt: Date.now(),
          deletedAt: null
        };
        await this.store.saveAccount(updated, this.replacingSecret);
        this.toast('已保存修改');
      } else {
        const entry: OtpEntryInput = {
          type: this.type,
          issuer: this.issuer.trim(),
          accountName: this.accountName.trim(),
          secret: finalSecret,
          algorithm: this.type === 'STEAM' ? 'SHA1' : this.algorithm,
          digits: this.type === 'STEAM' ? 5 : this.digits,
          period: this.period > 0 ? this.period : 30,
          counter: this.counter >= 0 ? this.counter : 0,
          groupName: this.groupName.trim(),
          note: this.note.trim(),
          iconKey: this.getEffectiveIconKey()
        };
        const created = await this.store.addAccount(entry);
        this.store.setLastAddedAccountId(created.id);
        this.toast('已添加账号');
      }
      triggerSoftHaptic();
      this.getUIContext().getRouter().back();
    } catch (err) {
      this.toast(`保存失败：${(err as Error).message}`);
    } finally {
      this.isSaving = false;
    }
  }

  private async handleConfirmPlaintextExport(): Promise<void> {
    const account = this.editingAccount;
    const kind = this.pendingExportKind;
    if (!account || !kind || !this.showExportConfirmSheet || this.isHandlingSensitiveAction) {
      return;
    }
    const epoch = this.sensitiveActionEpoch;
    const sheetClosedAt = Date.now();
    this.isHandlingSensitiveAction = true;
    this.showExportConfirmSheet = false;

    try {
      const authed = await this.authorizeSensitiveAction('验证身份以导出账号密钥');
      if (!authed || this.sensitiveActionEpoch !== epoch || this.isVaultLocked) {
        return;
      }
      const uri = buildOtpAuthUri(account);
      if (kind === 'qr') {
        let qr: image.PixelMap | null = null;
        try {
          qr = await this.store.scan.createQrPixelMap(uri, 560);
        } catch {
          qr = null;
        }
        const remain = 220 - (Date.now() - sheetClosedAt);
        if (remain > 0) {
          await new Promise<void>((resolve: () => void) => {
            setTimeout(() => { resolve(); }, remain);
          });
        }
        if (this.sensitiveActionEpoch === epoch && !this.isVaultLocked) {
          this.qrPixelMap = qr;
          this.showQrSheet = true;
        }
      } else {
        const ok = await this.store.transfer.copyText(uri, 60);
        this.toast(ok ? '已复制单账号明文链接（60秒后尝试清理）' : '复制失败，请重试');
      }
    } catch {
      this.toast(kind === 'qr' ? '二维码生成失败' : '复制失败，请重试');
    } finally {
      this.isHandlingSensitiveAction = false;
    }
  }

  @Builder
  PlaintextExportConfirmSheet() {
    Column({ space: 14 }) {
      SheetHeader({
        title: this.pendingExportKind === 'qr' ? '确认展示账号二维码' : '确认复制账号密钥链接',
        onClose: () => { this.showExportConfirmSheet = false; }
      })

      Text('导出内容包含账号密钥，请勿分享给他人。')
        .fontSize(13)
        .fontColor(this.palette().warning)
        .lineHeight(19)
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette().warningSoft)
        .borderRadius(12)

      Button(this.store.getSettings().sensitiveAuthEnabled
        ? '验证身份并继续'
        : this.pendingExportKind === 'qr' ? '显示二维码' : '复制链接')
        .width('100%')
        .height(48)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onPrimary)
        .backgroundColor(this.palette().primary)
        .borderRadius(24)
        .onClick(() => { this.handleConfirmPlaintextExport(); })

      Button('取消')
        .width('100%')
        .height(44)
        .fontSize(15)
        .fontColor(this.palette().textPrimary)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(14)
        .onClick(() => { this.showExportConfirmSheet = false; })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
  }

  @Builder
  QrPreviewSheet() {
    Column({ space: 14 }) {
      SheetHeader({
        title: '账号二维码',
        subtitle: this.editingAccount ? (this.editingAccount.issuer || this.editingAccount.accountName) : '',
        onClose: () => { this.clearSensitiveOutputs(); }
      })

      if (this.editingAccount) {
        Column() {
          if (this.qrPixelMap) {
            Image(this.qrPixelMap)
              .width('100%')
              .aspectRatio(1)
              .objectFit(ImageFit.Contain)
          } else {
            QRCode(buildOtpAuthUri(this.editingAccount))
              .width('100%')
              .aspectRatio(1)
              .color('#000000')
              .backgroundColor('#FFFFFF')
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 254 })
        .padding(12)
        .backgroundColor('#FFFFFF')
        .borderRadius(16)
      }

      Text('离开本页、锁屏或切后台时将自动清除此二维码。')
        .fontSize(12)
        .fontColor(this.palette().warning)
        .textAlign(TextAlign.Center)

      Button('关闭并清除')
        .width('100%')
        .height(44)
        .fontSize(14)
        .fontColor(this.palette().textPrimary)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(14)
        .onClick(() => { this.clearSensitiveOutputs(); })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
  }

  @Builder
  IconPickerSheet() {
    Column({ space: 12 }) {
      SheetHeader({
        title: '选择账号图标',
        subtitle: BUILTIN_BRAND_OPTIONS.length + ' 个内置图标',
        onClose: () => { this.showIconPicker = false; }
      })

      Row({ space: 8 }) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(16)
            .fontColor([this.palette().textSecondary])
          TextInput({ placeholder: '搜索品牌', text: this.iconSearchKeyword })
            .layoutWeight(1)
            .height(48)
            .fontSize(14)
            .fontColor(this.palette().textPrimary)
            .placeholderColor(this.palette().textSecondary)
            .backgroundColor(Color.Transparent)
            .padding({ left: 0, right: 0 })
            .onChange((v: string) => { this.iconSearchKeyword = v; })
        }
        .layoutWeight(1)
        .height(48)
        .padding({ left: 12, right: 8 })
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(20)

        Button('恢复自动')
          .height(48)
          .fontSize(13)
          .fontColor(this.palette().primary)
          .backgroundColor(this.palette().primarySoft)
          .borderRadius(16)
          .onClick(() => {
            triggerSoftHaptic();
            this.applyAutoIconSelection();
            this.showIconPicker = false;
          })
      }
      .width('100%')

      if (this.getFilteredBrandIcons().length === 0) {
        Text('没有匹配的图标')
          .fontSize(15)
          .fontColor(this.palette().textSecondary)
          .textAlign(TextAlign.Center)
          .padding({ top: 20 })
          .width('100%')
      }

      Grid() {
        ForEach(this.getFilteredBrandIcons(), (opt: BrandIconOption) => {
          GridItem() {
            Column({ space: 6 }) {
              Stack({ alignContent: Alignment.Center }) {
                Image(opt.resource)
                  .width(44)
                  .height(44)
                  .borderRadius(12)
                  .clip(true)
                  .objectFit(ImageFit.Cover)
              }
              .width(50)
              .height(50)
              .borderRadius(14)
              .border({
                width: 2,
                color: this.getEffectiveIconKey() === opt.key ? this.palette().primary : Color.Transparent
              })
              Text(opt.label)
                .fontSize(11)
                .fontColor(this.getEffectiveIconKey() === opt.key ? this.palette().primary : this.palette().textSecondary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
            }
            .width('100%')
            .padding({ top: 6, bottom: 6 })
            .borderRadius(12)
            .backgroundColor(this.getEffectiveIconKey() === opt.key ? this.palette().primarySoft : Color.Transparent)
            .onClick(() => {
              triggerSoftHaptic();
              this.applyBrandIconSelection(opt);
              this.showIconPicker = false;
            })
          }
        }, (opt: BrandIconOption) => opt.key)
      }
      .columnsTemplate('1fr 1fr 1fr 1fr')
      .rowsGap(10)
      .columnsGap(8)
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 18, right: 18, top: 14, bottom: this.safeBottomVp + 16 })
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
          .onClick(() => { this.getUIContext().getRouter().back(); })

          Text(this.editingAccount ? '编辑账号' : '手动添加')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 16, top: this.safeTopVp + 6, bottom: 8 })

        Scroll() {
          Column({ space: 12 }) {
            Column({ space: 10 }) {
              Row({ space: 12 }) {
                if (this.getEffectiveIconResource() !== null) {
                  Image(this.getEffectiveIconResource() as Resource)
                    .width(40)
                    .height(40)
                    .borderRadius(11)
                    .clip(true)
                    .objectFit(ImageFit.Cover)
                } else if (!this.issuer.trim() && !this.accountName.trim()) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row()
                      .width(40)
                      .height(40)
                      .borderRadius(11)
                      .backgroundColor(this.palette().subtleSurface)
                    SymbolGlyph($r('sys.symbol.key_fill'))
                      .fontSize(19)
                      .fontColor([this.palette().textSecondary])
                  }
                } else {
                  Stack({ alignContent: Alignment.Center }) {
                    Row()
                      .width(40)
                      .height(40)
                      .borderRadius(11)
                      .backgroundColor(resolveBrandVisual(this.issuer, this.accountName).accentColor)
                    Text(resolveBrandVisual(this.issuer, this.accountName).badgeText)
                      .fontSize(17)
                      .fontWeight(FontWeight.Bold)
                      .fontColor('#FFFFFF')
                  }
                }

                Text(this.getSelectedIconLabel())
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)

                Row({ space: 2 }) {
                  Text('全部图标')
                    .fontSize(13)
                    .fontColor(this.palette().textSecondary)
                  SymbolGlyph($r('sys.symbol.chevron_right'))
                    .fontSize(14)
                    .fontColor([this.palette().textTertiary])
                }
                .padding({ left: 8, right: 2, top: 8, bottom: 8 })
                .onClick(() => {
                  this.iconSearchKeyword = '';
                  this.showIconPicker = true;
                })
              }
              .width('100%')
              .alignItems(VerticalAlign.Center)

              Scroll() {
                Row({ space: 8 }) {
                  Column({ space: 4 }) {
                    Stack({ alignContent: Alignment.Center }) {
                      Row()
                        .width(38)
                        .height(38)
                        .borderRadius(10)
                        .backgroundColor(this.selectedIconKey === 'auto' ? this.palette().primarySoft : this.palette().subtleSurface)
                      Text('自动')
                        .fontSize(12)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.selectedIconKey === 'auto' ? this.palette().primary : this.palette().textSecondary)
                    }
                    .width(44)
                    .height(44)
                    .borderRadius(12)
                    .border({
                      width: 2,
                      color: this.selectedIconKey === 'auto' ? this.palette().primary : Color.Transparent
                    })
                    Text('默认')
                      .fontSize(10)
                      .fontColor(this.selectedIconKey === 'auto' ? this.palette().primary : this.palette().textTertiary)
                  }
                  .width(48)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.applyAutoIconSelection();
                  })

                  ForEach(this.getQuickPickIcons(), (opt: BrandIconOption) => {
                    Column({ space: 4 }) {
                      Stack({ alignContent: Alignment.Center }) {
                        Image(opt.resource)
                          .width(38)
                          .height(38)
                          .borderRadius(10)
                          .clip(true)
                          .objectFit(ImageFit.Cover)
                      }
                      .width(44)
                      .height(44)
                      .borderRadius(12)
                      .border({
                        width: 2,
                        color: this.selectedIconKey === opt.key ? this.palette().primary : Color.Transparent
                      })
                      Text(opt.label)
                        .fontSize(10)
                        .fontColor(this.selectedIconKey === opt.key ? this.palette().primary : this.palette().textSecondary)
                        .maxLines(1)
                        .constraintSize({ maxWidth: 48 })
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .width(48)
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.applyBrandIconSelection(opt);
                    })
                  }, (opt: BrandIconOption) => opt.key)
                }
                .padding({ top: 2, bottom: 2 })
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .align(Alignment.Start)
              .width('100%')
            }
            .width('100%')
            .padding({ left: 14, right: 14, top: 12, bottom: 12 })
            .backgroundColor(this.palette().cardBg)
            .borderRadius(16)
            .bindSheet($$this.showIconPicker, this.IconPickerSheet(),
              contentSheetOptions(this.palette().cardBg, SheetSize.LARGE))

            Column({ space: 12 }) {
              Column({ space: 6 }) {
                Text('服务名称').fontSize(12).fontColor(this.palette().textSecondary)
                TextInput({ placeholder: '如 GitHub、阿里云', text: this.issuer })
                  .height(46)
                  .fontSize(15)
                  .fontColor(this.palette().textPrimary)
                  .placeholderColor(this.palette().textTertiary)
                  .backgroundColor(this.palette().subtleSurface)
                  .borderRadius(12)
                  .onChange((v: string) => {
                    this.issuer = v;
                    if (v !== this.autoFilledIssuer) {
                      this.autoFilledIssuer = '';
                    }
                  })
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')

              Column({ space: 6 }) {
                Text('账号名称').fontSize(12).fontColor(this.palette().textSecondary)
                TextInput({ placeholder: '用户名或邮箱', text: this.accountName })
                  .height(46)
                  .fontSize(15)
                  .fontColor(this.palette().textPrimary)
                  .placeholderColor(this.palette().textTertiary)
                  .backgroundColor(this.palette().subtleSurface)
                  .borderRadius(12)
                  .onChange((v: string) => { this.accountName = v; })
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')

              Column({ space: 6 }) {
                Row() {
                  Text('密钥').fontSize(12).fontColor(this.palette().textSecondary).layoutWeight(1)
                  if (!this.editingAccount || this.replacingSecret) {
                    PasteButton({ text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
                      .height(30)
                      .fontSize(12)
                      .fontColor(this.palette().onPrimary)
                      .backgroundColor(this.palette().primary)
                      .padding({ left: 12, right: 12, top: 4, bottom: 4 })
                      .onClick(async (_event: ClickEvent, result: PasteButtonOnClickResult) => {
                        if (result === PasteButtonOnClickResult.SUCCESS) {
                          const clip = await this.store.transfer.readClipboardText();
                          if (clip && clip.trim()) {
                            this.secretInput = clip.trim();
                            this.toast('已从剪贴板粘贴');
                          } else {
                            this.toast('剪贴板为空');
                          }
                        } else {
                          this.toast('请长按输入框手动粘贴');
                        }
                      })
                  } else {
                    Button('更换密钥')
                      .height(26)
                      .fontSize(12)
                      .fontColor(this.palette().primary)
                      .backgroundColor(Color.Transparent)
                      .padding({ left: 4, right: 0 })
                      .onClick(() => {
                        this.replacingSecret = true;
                        this.secretInput = '';
                      })
                  }
                }
                .width('100%')

                if (!this.editingAccount || this.replacingSecret) {
                  TextInput({ placeholder: '输入或粘贴密钥', text: this.secretInput })
                    .type(InputType.Normal)
                    .width('100%')
                    .height(46)
                    .fontSize(15)
                    .fontColor(this.palette().textPrimary)
                    .placeholderColor(this.palette().textTertiary)
                    .backgroundColor(this.palette().subtleSurface)
                    .borderRadius(12)
                    .onChange((v: string) => { this.secretInput = v; })
                } else {
                  Row({ space: 8 }) {
                    Text(this.existingSecretUnlocked && this.editingAccount ? this.editingAccount.secret : '•••• •••• •••• ••••')
                      .fontSize(14)
                      .fontColor(this.palette().textPrimary)
                      .layoutWeight(1)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })

                    Button(this.existingSecretUnlocked ? '隐藏' : '查看密钥')
                      .height(32)
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().primary)
                      .backgroundColor(this.palette().primarySoft)
                      .borderRadius(10)
                      .padding({ left: 12, right: 12 })
                      .enabled(!this.isHandlingSensitiveAction)
                      .onClick(() => { this.handleRevealExistingSecret(); })
                  }
                  .width('100%')
                  .height(46)
                  .padding({ left: 14, right: 8 })
                  .backgroundColor(this.palette().subtleSurface)
                  .borderRadius(12)
                  .alignItems(VerticalAlign.Center)
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')

              // External 1-Tap Group Picker (moved outside Advanced Options!)
              Column({ space: 8 }) {
                Text('所属分组').fontSize(12).fontColor(this.palette().textSecondary)

                Scroll() {
                  Row({ space: 8 }) {
                    Text('未分组')
                      .fontSize(13)
                      .fontWeight(this.groupName === '' ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.groupName === '' ? this.palette().onPrimary : this.palette().textSecondary)
                      .backgroundColor(this.groupName === '' ? this.palette().primary : this.palette().subtleSurface)
                      .padding({ left: 13, right: 13, top: 7, bottom: 7 })
                      .borderRadius(15)
                      .onClick(() => {
                        triggerSoftHaptic();
                        this.groupName = '';
                      })

                    ForEach(this.availableGroups, (g: string) => {
                      Text(g)
                        .fontSize(13)
                        .fontWeight(this.groupName === g ? FontWeight.Medium : FontWeight.Normal)
                        .fontColor(this.groupName === g ? this.palette().onPrimary : this.palette().textSecondary)
                        .backgroundColor(this.groupName === g ? this.palette().primary : this.palette().subtleSurface)
                        .padding({ left: 13, right: 13, top: 7, bottom: 7 })
                        .borderRadius(15)
                        .onClick(() => {
                          triggerSoftHaptic();
                          this.groupName = g;
                        })
                    }, (g: string) => g)

                    Row({ space: 4 }) {
                      SymbolGlyph($r('sys.symbol.plus')).fontSize(12).fontColor([this.palette().primary])
                      Text('新建').fontSize(12).fontWeight(FontWeight.Medium).fontColor(this.palette().primary)
                    }
                    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                    .backgroundColor(this.palette().primarySoft)
                    .borderRadius(15)
                    .onClick(() => {
                      this.showInlineNewGroup = !this.showInlineNewGroup;
                    })
                  }
                }
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .align(Alignment.Start)
                .width('100%')

                if (this.showInlineNewGroup) {
                  Row({ space: 8 }) {
                    TextInput({ placeholder: '输入新分组名称', text: this.inlineNewGroupName })
                      .layoutWeight(1)
                      .height(40)
                      .fontSize(14)
                      .fontColor(this.palette().textPrimary)
                      .placeholderColor(this.palette().textTertiary)
                      .backgroundColor(this.palette().subtleSurface)
                      .borderRadius(10)
                      .onChange((v: string) => { this.inlineNewGroupName = v; })

                    Button('添加')
                      .height(40)
                      .fontSize(13)
                      .fontColor(this.palette().onPrimary)
                      .backgroundColor(this.palette().primary)
                      .borderRadius(10)
                      .onClick(async () => {
                        const cleaned = this.inlineNewGroupName.trim();
                        if (!cleaned) {
                          return;
                        }
                        await this.store.createGroup(cleaned);
                        this.availableGroups = this.store.getAllGroups();
                        this.groupName = cleaned;
                        this.inlineNewGroupName = '';
                        this.showInlineNewGroup = false;
                        triggerSoftHaptic();
                      })
                  }
                  .width('100%')
                }
              }
              .alignItems(HorizontalAlign.Start)
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor(this.palette().cardBg)
            .borderRadius(16)

            Column({ space: 12 }) {
              Row({ space: 12 }) {
                SymbolGlyph($r('sys.symbol.gearshape'))
                  .fontSize(20)
                  .fontColor([this.palette().textPrimary])
                  .width(22)
                Column({ space: 2 }) {
                  Text('高级选项')
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette().textPrimary)
                  Text(this.getAdvancedSummary())
                    .fontSize(12)
                    .fontColor(this.palette().textSecondary)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                SymbolGlyph(this.showAdvanced ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
                  .fontSize(16)
                  .fontColor([this.palette().textTertiary])
              }
              .width('100%')
              .onClick(() => {
                this.getUIContext().animateTo({ curve: curves.springMotion() }, () => {
                  this.showAdvanced = !this.showAdvanced;
                });
              })

              if (this.showAdvanced) {
                Divider().strokeWidth(0.5).color(this.palette().divider)

                // Row 1: Type (3 equal columns, unified selected style)
                Column({ space: 6 }) {
                  Text('令牌类型').fontSize(12).fontColor(this.palette().textSecondary)
                  Row({ space: 8 }) {
                    ForEach(['TOTP', 'HOTP', 'STEAM'] as OtpType[], (t: OtpType) => {
                      Button(t)
                        .layoutWeight(1)
                        .height(36)
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.type === t ? this.palette().primary : this.palette().textSecondary)
                        .backgroundColor(this.type === t ? this.palette().primarySoft : this.palette().subtleSurface)
                        .border({
                          width: this.type === t ? 1.2 : 0,
                          color: this.palette().primary
                        })
                        .borderRadius(10)
                        .onClick(() => {
                          this.type = t;
                          if (t === 'STEAM') {
                            this.digits = 5;
                            this.period = 30;
                            this.algorithm = 'SHA1';
                          } else if (this.digits === 5) {
                            this.digits = 6;
                          }
                        })
                    })
                  }
                  .width('100%')
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')

                if (this.type !== 'STEAM') {
                  // Row 2: Hash Algorithm (own full-width row!)
                  Column({ space: 6 }) {
                    Text('哈希算法').fontSize(12).fontColor(this.palette().textSecondary)
                    Row({ space: 8 }) {
                      ForEach(['SHA1', 'SHA256', 'SHA512'] as OtpAlgorithm[], (alg: OtpAlgorithm) => {
                        Button(alg)
                          .layoutWeight(1)
                          .height(34)
                          .fontSize(12)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.algorithm === alg ? this.palette().primary : this.palette().textSecondary)
                          .backgroundColor(this.algorithm === alg ? this.palette().primarySoft : this.palette().subtleSurface)
                          .border({
                            width: this.algorithm === alg ? 1.2 : 0,
                            color: this.palette().primary
                          })
                          .borderRadius(10)
                          .onClick(() => { this.algorithm = alg; })
                      })
                    }
                    .width('100%')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')

                  // Row 3: Digits (own full-width row — NEVER crammed with Period!)
                  Column({ space: 6 }) {
                    Text('验证码位数').fontSize(12).fontColor(this.palette().textSecondary)
                    Row({ space: 8 }) {
                      ForEach([6, 8], (d: number) => {
                        Button(`${d} 位`)
                          .layoutWeight(1)
                          .height(34)
                          .fontSize(13)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.digits === d ? this.palette().primary : this.palette().textSecondary)
                          .backgroundColor(this.digits === d ? this.palette().primarySoft : this.palette().subtleSurface)
                          .border({
                            width: this.digits === d ? 1.2 : 0,
                            color: this.palette().primary
                          })
                          .borderRadius(10)
                          .onClick(() => { this.digits = d; })
                      })
                    }
                    .width('100%')
                  }
                  .alignItems(HorizontalAlign.Start)
                  .width('100%')

                  // Row 4: Period (own full-width row when TOTP!)
                  if (this.type === 'TOTP') {
                    Column({ space: 6 }) {
                      Text('刷新周期').fontSize(12).fontColor(this.palette().textSecondary)
                      Row({ space: 8 }) {
                        ForEach([30, 60], (p: number) => {
                          Button(`${p} 秒`)
                            .layoutWeight(1)
                            .height(34)
                            .fontSize(13)
                            .fontWeight(FontWeight.Medium)
                            .fontColor(this.period === p ? this.palette().primary : this.palette().textSecondary)
                            .backgroundColor(this.period === p ? this.palette().primarySoft : this.palette().subtleSurface)
                            .border({
                              width: this.period === p ? 1.2 : 0,
                              color: this.palette().primary
                            })
                            .borderRadius(10)
                            .onClick(() => { this.period = p; })
                        })
                      }
                      .width('100%')
                    }
                    .alignItems(HorizontalAlign.Start)
                    .width('100%')
                  }
                }

                Column({ space: 6 }) {
                  Text('备注').fontSize(12).fontColor(this.palette().textSecondary)
                  TextInput({ placeholder: '备注（选填）', text: this.note })
                    .width('100%')
                    .height(42)
                    .fontSize(14)
                    .fontColor(this.palette().textPrimary)
                    .placeholderColor(this.palette().textTertiary)
                    .backgroundColor(this.palette().subtleSurface)
                    .borderRadius(10)
                    .onChange((v: string) => { this.note = v; })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
              }
            }
            .alignItems(HorizontalAlign.Start)
            .width('100%')
            .padding(16)
            .backgroundColor(this.palette().cardBg)
            .borderRadius(16)

            if (this.editingAccount) {
              Row({ space: 10 }) {
                Button() {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.qrcode')).fontSize(16).fontColor([this.palette().primary])
                    Text('展示二维码').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette().primary)
                  }
                }
                .layoutWeight(1)
                .height(44)
                .backgroundColor(this.palette().cardBg)
                .borderRadius(14)
                .onClick(() => {
                  this.pendingExportKind = 'qr';
                  this.showExportConfirmSheet = true;
                })

                Button() {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.doc_text_on_doc_text')).fontSize(16).fontColor([this.palette().primary])
                    Text('复制链接').fontSize(14).fontWeight(FontWeight.Medium).fontColor(this.palette().primary)
                  }
                }
                .layoutWeight(1)
                .height(44)
                .backgroundColor(this.palette().cardBg)
                .borderRadius(14)
                .onClick(() => {
                  this.pendingExportKind = 'uri';
                  this.showExportConfirmSheet = true;
                })
              }
              .width('100%')
              .bindSheet($$this.showExportConfirmSheet, this.PlaintextExportConfirmSheet(),
                contentSheetOptions(this.palette().cardBg))
            }
          }
          .padding({ left: 16, right: 16, top: 4, bottom: 20 })
        }
        .align(Alignment.Top)
        .scrollBar(BarState.Off)
        .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        .layoutWeight(1)
        .bindSheet($$this.showQrSheet, this.QrPreviewSheet(),
          contentSheetOptions(this.palette().cardBg, SheetSize.FIT_CONTENT, () => {
            this.qrPixelMap = null;
          }))

        Column() {
          Button(this.isSaving ? '保存中…' : (this.editingAccount ? '保存修改' : '添加账号'))
            .width('100%')
            .height(48)
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().onPrimary)
            .backgroundColor(this.palette().primary)
            .borderRadius(24)
            .enabled(!this.isSaving)
            .onClick(() => { this.handleSave(); })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 10, bottom: this.safeBottomVp + 14 })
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
