import { common } from '@kit.AbilityKit';
import {
  autoImportText,
  buildImportApplyPlan,
  diffImportEntries,
  GoogleMigrationBatchCollector,
  resolveBrandVisual
} from '@zerokey/core';
import type { ConflictResolution, ImportPreviewItem, OtpEntryInput } from '@zerokey/core';
import { resolveBrandIconResource } from '../components/BrandIconResolver';
import { LockOverlay } from '../components/LockOverlay';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

type ImportViewStage = 'source' | 'single_confirm' | 'batch_preview';

@Entry
@Component
struct ImportPage {
  private readonly store: VaultStore = VaultStore.getInstance();
  private readonly googleCollector: GoogleMigrationBatchCollector = new GoogleMigrationBatchCollector();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('sensitiveClearEpoch') @Watch('clearMemorySecrets') sensitiveClearEpoch: number = 0;

  @State stage: ImportViewStage = 'source';
  @State showPasteBox: boolean = false;
  @State rawText: string = '';
  @State needsPassword: boolean = false;
  @State decryptPassword: string = '';
  @State passwordError: string = '';
  @State batchStatusText: string = '';
  @State hasPartialGoogleBatch: boolean = false;

  // Single confirmation state
  @State singleEntry: OtpEntryInput | null = null;
  @State singlePreviewItem: ImportPreviewItem | null = null;

  // Batch preview state
  @State previewItems: ImportPreviewItem[] = [];
  @State newCount: number = 0;
  @State duplicateCount: number = 0;
  @State conflictCount: number = 0;

  // Conflict detail sheet
  @State conflictItemIdx: number = -1;
  @State showConflictSheet: boolean = false;

  @State isBusy: boolean = false;

  aboutToAppear(): void {
    const session = this.store.consumeImportSession();
    if (!session) {
      this.stage = 'source';
      return;
    }
    if (session.mode === 'single_confirm' && session.singleEntry) {
      this.openSingleConfirm(session.singleEntry);
    } else if (session.mode === 'batch_preview' && session.rawPayload) {
      this.handleIncomingPayload(session.rawPayload);
    } else {
      this.stage = 'source';
    }
  }

  aboutToDisappear(): void {
    this.clearMemorySecrets();
  }

  onBackPress(): boolean {
    if (this.isVaultLocked) {
      return true;
    }
    if (this.showConflictSheet) {
      this.showConflictSheet = false;
      return true;
    }
    if (this.stage === 'batch_preview' && this.hasPartialGoogleBatch) {
      this.googleCollector.reset();
      this.hasPartialGoogleBatch = false;
    }
    return false;
  }

  clearMemorySecrets(): void {
    this.rawText = '';
    this.decryptPassword = '';
    this.googleCollector.reset();
    this.store.clearImportSession();
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private getIconRes(entry: OtpEntryInput): Resource | null {
    const key = entry.iconKey && entry.iconKey !== 'default'
      ? entry.iconKey
      : resolveBrandVisual(entry.issuer, entry.accountName).iconKey;
    return resolveBrandIconResource(key);
  }

  private openSingleConfirm(entry: OtpEntryInput): void {
    this.singleEntry = entry;
    const diff = diffImportEntries([entry], this.store.getActiveAccounts());
    this.singlePreviewItem = diff.items.length > 0 ? diff.items[0] : null;
    this.stage = 'single_confirm';
  }

  private async handleIncomingPayload(payload: string): Promise<void> {
    const trimmed = payload.trim();
    if (!trimmed) {
      return;
    }

    if (trimmed.toLowerCase().startsWith('otpauth-migration://') && !trimmed.includes('\n')) {
      this.handleGoogleMigrationChunk(trimmed);
      return;
    }

    this.rawText = trimmed;
    await this.parseCurrentRawText();
  }

  private handleGoogleMigrationChunk(uri: string): void {
    try {
      const progress = this.googleCollector.addUri(uri);
      if (progress.isDuplicateChunk) {
        this.toast(`第 ${progress.scannedCount}/${progress.batchSize} 张已扫过，请扫描下一张`);
      }
      if (progress.isComplete) {
        const all = this.googleCollector.getAllEntries();
        this.googleCollector.reset();
        this.hasPartialGoogleBatch = false;
        this.batchStatusText = '';
        this.enterBatchPreview(all);
      } else {
        this.hasPartialGoogleBatch = true;
        this.batchStatusText = `已扫描 ${progress.scannedCount} / ${progress.batchSize} 张迁移码，请继续扫描下一张`;
        this.stage = 'source';
      }
    } catch (err) {
      this.toast(`迁移码解析失败：${(err as Error).message}`);
    }
  }

  private async parseCurrentRawText(): Promise<void> {
    if (!this.rawText.trim()) {
      this.toast('请先粘贴文本或选择文件');
      return;
    }
    this.isBusy = true;
    this.passwordError = '';
    try {
      const res = await autoImportText(
        this.rawText,
        this.store.crypto,
        this.decryptPassword || undefined
      );

      if (res.requiresPassword) {
        this.needsPassword = true;
        this.stage = 'source';
        return;
      }

      if (res.entries.length === 0) {
        this.toast(res.warnings.length > 0 ? res.warnings[0] : '未识别出有效账号');
        return;
      }

      this.needsPassword = false;
      this.decryptPassword = '';
      if (res.entries.length === 1 && res.format === 'otpauth-uri') {
        this.openSingleConfirm(res.entries[0]);
      } else {
        this.enterBatchPreview(res.entries);
      }
    } catch (err) {
      const msg = (err as Error).message;
      if (this.needsPassword) {
        this.passwordError = msg;
      } else {
        this.toast(msg);
      }
    } finally {
      this.isBusy = false;
    }
  }

  private enterBatchPreview(entries: OtpEntryInput[]): void {
    const diff = diffImportEntries(entries, this.store.getActiveAccounts());
    this.previewItems = diff.items;
    this.newCount = diff.newCount;
    this.duplicateCount = diff.duplicateCount;
    this.conflictCount = diff.conflictCount;
    this.stage = 'batch_preview';
  }

  private getSelectedCount(): number {
    let count = 0;
    for (let i = 0; i < this.previewItems.length; i++) {
      if (this.previewItems[i].selected && this.previewItems[i].resolution !== 'skip') {
        count++;
      }
    }
    return count;
  }

  private toggleNormalItem(index: number): void {
    const item = this.previewItems[index];
    if (item.status === 'exact_duplicate') {
      return;
    }
    if (item.status === 'metadata_conflict' || item.status === 'name_conflict') {
      this.conflictItemIdx = index;
      this.showConflictSheet = true;
      return;
    }
    const next = this.previewItems.slice();
    next[index].selected = !next[index].selected;
    this.previewItems = next;
  }

  private applyConflictChoice(resolution: ConflictResolution): void {
    if (this.conflictItemIdx < 0 || this.conflictItemIdx >= this.previewItems.length) {
      this.showConflictSheet = false;
      return;
    }
    const next = this.previewItems.slice();
    next[this.conflictItemIdx].resolution = resolution;
    next[this.conflictItemIdx].selected = resolution !== 'skip';
    this.previewItems = next;
    this.showConflictSheet = false;
  }

  private async handleConfirmSingle(): Promise<void> {
    if (!this.singleEntry || this.isBusy) {
      return;
    }
    if (this.singlePreviewItem && this.singlePreviewItem.status === 'exact_duplicate') {
      this.toast('该账号已存在，无需重复添加');
      this.getUIContext().getRouter().back();
      return;
    }
    this.isBusy = true;
    try {
      const created = await this.store.addAccount(this.singleEntry);
      this.store.setLastAddedAccountId(created.id);
      triggerSoftHaptic();
      this.toast(`已添加 ${created.issuer || created.accountName}`);
      this.getUIContext().getRouter().back();
    } catch (err) {
      this.toast(`添加失败：${(err as Error).message}`);
    } finally {
      this.isBusy = false;
    }
  }

  private async handleConfirmBatch(): Promise<void> {
    if (this.isBusy || this.getSelectedCount() === 0) {
      return;
    }
    this.isBusy = true;
    let added = 0;
    let updated = 0;
    let failed = 0;
    let lastAddedId = '';

    try {
      const plan = buildImportApplyPlan(this.previewItems);
      for (let i = 0; i < plan.toInsert.length; i++) {
        try {
          const acc = await this.store.addAccount(plan.toInsert[i]);
          lastAddedId = acc.id;
          added++;
        } catch {
          failed++;
        }
      }
      for (let i = 0; i < plan.toUpdate.length; i++) {
        try {
          const target = plan.toUpdate[i];
          await this.store.saveAccount(target, true);
          updated++;
        } catch {
          failed++;
        }
      }

      if (lastAddedId) {
        this.store.setLastAddedAccountId(lastAddedId);
      }
      triggerSoftHaptic();
      if (failed > 0) {
        this.toast(`新增 ${added}、更新 ${updated}，失败 ${failed} 条`);
      } else {
        this.toast(`导入完成：新增 ${added}，更新 ${updated}，跳过 ${plan.skippedCount}`);
      }
      this.clearMemorySecrets();
      this.getUIContext().getRouter().back();
    } finally {
      this.isBusy = false;
    }
  }

  private async handlePickFile(): Promise<void> {
    this.store.beginExternalSystemFlow();
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const content = await this.store.transfer.pickAndReadTextFile(ctx);
      if (!content) {
        return;
      }
      await this.handleIncomingPayload(content);
    } catch {
      this.toast('无法读取所选文件');
    } finally {
      this.store.endExternalSystemFlow();
    }
  }

  private handlePasteOnce(): void {
    this.showPasteBox = !this.showPasteBox;
  }

  private async handleScanMigrationQr(): Promise<void> {
    this.store.beginExternalSystemFlow();
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const raw = await this.store.scan.scanSingleQr(ctx);
      if (!raw) {
        return;
      }
      await this.handleIncomingPayload(raw);
    } finally {
      this.store.endExternalSystemFlow();
    }
  }

  private async handleAlbumQr(): Promise<void> {
    this.store.beginExternalSystemFlow();
    try {
      const values = await this.store.scan.decodeQrFromAlbum();
      if (values.length === 0) {
        this.toast('未在图片中识别到二维码');
        return;
      }
      await this.handleIncomingPayload(values.join('\n'));
    } catch {
      this.toast('相册读取二维码失败');
    } finally {
      this.store.endExternalSystemFlow();
    }
  }

  private getConflictItem(): ImportPreviewItem | null {
    if (this.conflictItemIdx >= 0 && this.conflictItemIdx < this.previewItems.length) {
      return this.previewItems[this.conflictItemIdx];
    }
    return null;
  }

  @Builder
  ConflictDetailSheet() {
    Column({ space: 12 }) {
      if (this.getConflictItem() !== null) {
        SheetHeader({
          title: (this.getConflictItem() as ImportPreviewItem).status === 'name_conflict'
            ? '同名不同密钥'
            : '相同密钥但资料有差异',
          subtitle: (this.getConflictItem() as ImportPreviewItem).status === 'name_conflict'
            ? '可能是重新绑定的账号'
            : '',
          onClose: () => { this.showConflictSheet = false; }
        })

        Column({ space: 6 }) {
          Text(`导入项：${(this.getConflictItem() as ImportPreviewItem).incoming.issuer || '未命名'} / ${(this.getConflictItem() as ImportPreviewItem).incoming.accountName || '-'}`)
            .fontSize(13)
            .fontColor(this.palette().textPrimary)
          if ((this.getConflictItem() as ImportPreviewItem).existingAccount) {
            Text(`现有项：${(this.getConflictItem() as ImportPreviewItem).existingAccount?.issuer || '未命名'} / ${(this.getConflictItem() as ImportPreviewItem).existingAccount?.accountName || '-'}`)
              .fontSize(13)
              .fontColor(this.palette().textSecondary)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .width('100%')
        .padding(12)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(12)

        if ((this.getConflictItem() as ImportPreviewItem).status === 'metadata_conflict') {
          Button('更新资料（保留原密钥与 HOTP 计数）')
            .width('100%')
            .height(44)
            .fontColor(this.palette().onPrimary)
            .backgroundColor(this.palette().primary)
            .borderRadius(12)
            .onClick(() => { this.applyConflictChoice('overwrite'); })

          Button('同时保留两个账号')
            .width('100%')
            .height(44)
            .fontColor(this.palette().textPrimary)
            .backgroundColor(this.palette().subtleSurface)
            .borderRadius(12)
            .onClick(() => { this.applyConflictChoice('keep_both'); })
        } else {
          Button('作为新账号添加')
            .width('100%')
            .height(44)
            .fontColor(this.palette().onPrimary)
            .backgroundColor(this.palette().primary)
            .borderRadius(12)
            .onClick(() => { this.applyConflictChoice('keep_both'); })

          Button('替换原有账号的密钥')
            .width('100%')
            .height(44)
            .fontColor(this.palette().danger)
            .backgroundColor(this.palette().dangerSoft)
            .borderRadius(12)
            .onClick(() => { this.applyConflictChoice('replace_secret'); })
        }

        Button('跳过（保留现有账号）')
          .width('100%')
          .height(44)
          .fontColor(this.palette().textSecondary)
          .backgroundColor(Color.Transparent)
          .onClick(() => { this.applyConflictChoice('skip'); })
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
  }

  build() {
    Stack() {
      Column() {
        // Top Nav Header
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
            if (!this.onBackPress()) {
              this.getUIContext().getRouter().back();
            }
          })

          Text(
            this.stage === 'single_confirm'
              ? '确认添加'
              : this.stage === 'batch_preview'
                ? '确认导入'
                : '导入备份'
          )
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 16, top: this.safeTopVp + 6, bottom: 8 })

        if (this.stage === 'source') {
          Scroll() {
            Column({ space: 12 }) {
              Text('选择旧验证器导出的文件、文本或二维码')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
                .padding({ left: 4 })
                .width('100%')

              if (this.hasPartialGoogleBatch) {
                Row({ space: 10 }) {
                  Column({ space: 2 }) {
                    Text(this.batchStatusText)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().primary)
                    Text('重复扫描同一张不会增加进度')
                      .fontSize(11)
                      .fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Button('继续扫描')
                    .height(34)
                    .fontSize(13)
                    .fontColor(this.palette().onPrimary)
                    .backgroundColor(this.palette().primary)
                    .borderRadius(10)
                    .onClick(() => { this.handleScanMigrationQr(); })
                }
                .width('100%')
                .padding(14)
                .backgroundColor(this.palette().primarySoft)
                .borderRadius(16)
              }

              Column({ space: 0 }) {
                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.doc_text'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('选择备份文件').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('支持本应用、Aegis、2FAS、Bitwarden 及通用 JSON').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => { this.handlePickFile(); })

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })

                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.doc_text_on_doc_text'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('粘贴备份文本').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('从剪贴板读取或手动粘贴').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => { this.handlePasteOnce(); })

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })

                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.line_viewfinder'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('扫描迁移二维码').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('支持多张 Google 迁移码连续扫描').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => { this.handleScanMigrationQr(); })

                Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54, right: 14 })

                Row({ space: 14 }) {
                  SymbolGlyph($r('sys.symbol.picture'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(24)
                  Column({ space: 2 }) {
                    Text('从相册读取二维码').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
                    Text('选择保存的迁移二维码图片').fontSize(12).fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)
                  SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
                }
                .width('100%')
                .padding({ left: 16, right: 14, top: 14, bottom: 14 })
                .onClick(() => { this.handleAlbumQr(); })
              }
              .width('100%')
              .backgroundColor(this.palette().cardBg)
              .borderRadius(16)

              if (this.needsPassword) {
                Column({ space: 10 }) {
                  Text('输入备份口令以解锁')
                    .fontSize(15)
                    .fontWeight(FontWeight.Bold)
                    .fontColor(this.palette().textPrimary)
                  TextInput({ placeholder: '输入创建该备份时设置的口令', text: this.decryptPassword })
                    .type(InputType.Password)
                    .height(44)
                    .fontColor(this.palette().textPrimary)
                    .backgroundColor(this.palette().subtleSurface)
                    .borderRadius(12)
                    .onChange((v: string) => {
                      this.decryptPassword = v;
                      this.passwordError = '';
                    })
                  if (this.passwordError) {
                    Text(this.passwordError)
                      .fontSize(12)
                      .fontColor(this.palette().danger)
                  }
                  Button(this.isBusy ? '正在解密…' : '解锁并预览')
                    .width('100%')
                    .height(44)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette().onPrimary)
                    .backgroundColor(this.palette().primary)
                    .borderRadius(12)
                    .enabled(!this.isBusy)
                    .onClick(() => { this.parseCurrentRawText(); })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette().cardBg)
                .borderRadius(16)
              }

              if (this.showPasteBox) {
                Column({ space: 10 }) {
                  TextArea({ placeholder: '粘贴备份文本、JSON 或 otpauth:// 链接', text: this.rawText })
                    .height(110)
                    .fontColor(this.palette().textPrimary)
                    .backgroundColor(this.palette().subtleSurface)
                    .borderRadius(12)
                    .onChange((v: string) => { this.rawText = v; })
                  Row({ space: 10 }) {
                    PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Normal })
                      .height(44)
                      .borderRadius(12)
                      .fontSize(14)
                      .iconSize(16)
                      .fontColor(this.palette().primary)
                      .iconColor(this.palette().primary)
                      .backgroundColor(this.palette().primarySoft)
                      .padding({ left: 16, right: 16 })
                      .onClick(async (_event: ClickEvent, result: PasteButtonOnClickResult) => {
                        if (result === PasteButtonOnClickResult.SUCCESS) {
                          const clip = await this.store.transfer.readClipboardText();
                          if (clip && clip.trim()) {
                            await this.handleIncomingPayload(clip);
                          } else {
                            this.toast('剪贴板为空');
                          }
                        } else {
                          this.toast('请长按上方输入框手动粘贴');
                        }
                      })

                    Button('解析内容')
                      .layoutWeight(1)
                      .height(44)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().onPrimary)
                      .backgroundColor(this.palette().primary)
                      .borderRadius(12)
                      .onClick(() => { this.parseCurrentRawText(); })
                  }
                  .width('100%')
                }
                .width('100%')
                .padding(16)
                .backgroundColor(this.palette().cardBg)
                .borderRadius(16)
              }
            }
            .padding({ left: 16, right: 16, top: 4, bottom: this.safeBottomVp + 24 })
          }
          .align(Alignment.Top)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .layoutWeight(1)
        } else if (this.stage === 'single_confirm' && this.singleEntry) {
          Column({ space: 14 }) {
            Row({ space: 14 }) {
              if (this.getIconRes(this.singleEntry) !== null) {
                Image(this.getIconRes(this.singleEntry) as Resource)
                  .width(44)
                  .height(44)
                  .borderRadius(11)
                  .clip(true)
                  .objectFit(ImageFit.Cover)
              } else {
                Stack({ alignContent: Alignment.Center }) {
                  Row().width(44).height(44).borderRadius(12).backgroundColor(resolveBrandVisual(this.singleEntry.issuer, this.singleEntry.accountName).accentColor)
                  Text(resolveBrandVisual(this.singleEntry.issuer, this.singleEntry.accountName).badgeText)
                    .fontSize(16)
                    .fontWeight(FontWeight.Bold)
                    .fontColor('#FFFFFF')
                }
              }
              Column({ space: 3 }) {
                Text(this.singleEntry.issuer || '未命名服务')
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette().textPrimary)
                Text(this.singleEntry.accountName || '未指定账号')
                  .fontSize(13)
                  .fontColor(this.palette().textSecondary)
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)
            }
            .width('100%')
            .padding(16)
            .backgroundColor(this.palette().cardBg)
            .borderRadius(16)

            Column({ space: 14 }) {
              Row() {
                Text('类型').fontSize(14).fontColor(this.palette().textSecondary).layoutWeight(1)
                Text(
                  this.singleEntry.type === 'HOTP'
                    ? '计数型验证码'
                    : this.singleEntry.type === 'STEAM'
                      ? 'Steam 令牌'
                      : '时间型验证码'
                )
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
              }
              .width('100%')

              Divider().strokeWidth(0.5).color(this.palette().divider)

              Row() {
                Text('位数').fontSize(14).fontColor(this.palette().textSecondary).layoutWeight(1)
                Text(`${this.singleEntry.digits} 位`)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
              }
              .width('100%')

              Divider().strokeWidth(0.5).color(this.palette().divider)

              Row() {
                Text(this.singleEntry.type === 'HOTP' ? '初始计数' : '更新周期')
                  .fontSize(14)
                  .fontColor(this.palette().textSecondary)
                  .layoutWeight(1)
                Text(this.singleEntry.type === 'HOTP' ? `${this.singleEntry.counter}` : `${this.singleEntry.period} 秒`)
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textPrimary)
              }
              .width('100%')
            }
            .width('100%')
            .padding(16)
            .backgroundColor(this.palette().cardBg)
            .borderRadius(16)

            if (this.singlePreviewItem && this.singlePreviewItem.status !== 'new') {
              Text(
                this.singlePreviewItem.status === 'exact_duplicate'
                  ? '本地库中已存在完全相同的账号，不会重复写入。'
                  : '本地库中存在相近账号，确认添加将作为独立条目保存。'
              )
                .fontSize(13)
                .fontColor(this.palette().warning)
                .width('100%')
                .padding(12)
                .backgroundColor(this.palette().warningSoft)
                .borderRadius(12)
            }

            Blank().layoutWeight(1)

            Button(
              this.singlePreviewItem && this.singlePreviewItem.status === 'exact_duplicate'
                ? '已存在，返回首页'
                : '确认添加'
            )
              .width('100%')
              .height(48)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().onPrimary)
              .backgroundColor(this.palette().primary)
              .borderRadius(24)
              .enabled(!this.isBusy)
              .onClick(() => { this.handleConfirmSingle(); })
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, top: 6, bottom: this.safeBottomVp + 14 })
        } else {
          Column({ space: 12 }) {
            // Summary Pills Row
            Row({ space: 8 }) {
              Text(`新增 ${this.newCount} 项`)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().success)
                .backgroundColor(this.palette().successSoft)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(10)

              Text(`重复 ${this.duplicateCount} 项`)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textSecondary)
                .backgroundColor(this.palette().subtleSurface)
                .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                .borderRadius(10)

              if (this.conflictCount > 0) {
                Text(`待处理 ${this.conflictCount} 项`)
                  .fontSize(12)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().warning)
                  .backgroundColor(this.palette().warningSoft)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .borderRadius(10)
              }
            }
            .width('100%')

            List({ space: 0 }) {
              ForEach(this.previewItems, (item: ImportPreviewItem, idx: number) => {
                ListItem() {
                  Column() {
                    Row({ space: 10 }) {
                      Checkbox()
                        .select(item.selected)
                        .selectedColor(this.palette().primary)
                        .enabled(item.status !== 'exact_duplicate')
                        .onChange(() => { this.toggleNormalItem(idx); })

                      if (this.getIconRes(item.incoming) !== null) {
                        Image(this.getIconRes(item.incoming) as Resource)
                          .width(34)
                          .height(34)
                          .borderRadius(9)
                          .clip(true)
                          .objectFit(ImageFit.Cover)
                      } else {
                        Stack({ alignContent: Alignment.Center }) {
                          Row().width(34).height(34).borderRadius(9).backgroundColor(resolveBrandVisual(item.incoming.issuer, item.incoming.accountName).accentColor)
                          Text(resolveBrandVisual(item.incoming.issuer, item.incoming.accountName).badgeText)
                            .fontSize(12)
                            .fontWeight(FontWeight.Bold)
                            .fontColor('#FFFFFF')
                        }
                      }

                      Column({ space: 2 }) {
                        Text(item.incoming.issuer || item.incoming.accountName || '未命名')
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette().textPrimary)
                          .maxLines(1)
                        Text(item.incoming.accountName || item.incoming.groupName)
                          .fontSize(12)
                          .fontColor(this.palette().textSecondary)
                          .maxLines(1)
                      }
                      .alignItems(HorizontalAlign.Start)
                      .layoutWeight(1)

                      if (item.status === 'new') {
                        Text('新增')
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette().success)
                          .backgroundColor(this.palette().successSoft)
                          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                          .borderRadius(8)
                      } else if (item.status === 'exact_duplicate') {
                        Text('已存在')
                          .fontSize(11)
                          .fontColor(this.palette().textSecondary)
                          .backgroundColor(this.palette().subtleSurface)
                          .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                          .borderRadius(8)
                      } else {
                        Button(
                          item.resolution === 'skip'
                            ? '查看差异 ›'
                            : item.resolution === 'overwrite'
                              ? '更新资料'
                              : item.resolution === 'replace_secret'
                                ? '替换密钥'
                                : '同时保留'
                        )
                          .height(28)
                          .fontSize(11)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette().warning)
                          .backgroundColor(this.palette().warningSoft)
                          .borderRadius(8)
                          .onClick(() => {
                            this.conflictItemIdx = idx;
                            this.showConflictSheet = true;
                          })
                      }
                    }
                    .width('100%')
                    .padding({ left: 12, right: 12, top: 12, bottom: 12 })

                    if (idx < this.previewItems.length - 1) {
                      Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: 54 })
                    }
                  }
                }
              })
            }
            .width('100%')
            .backgroundColor(this.palette().cardBg)
            .borderRadius(16)
            .layoutWeight(1)
            .bindSheet($$this.showConflictSheet, this.ConflictDetailSheet(),
              contentSheetOptions(this.palette().cardBg))

            Text('重复账号会自动跳过；待处理项可点击「查看差异」选择处理方式。')
              .fontSize(12)
              .fontColor(this.palette().textSecondary)
              .width('100%')
              .padding(12)
              .backgroundColor(this.palette().subtleSurface)
              .borderRadius(12)

            Button(this.isBusy ? '正在导入…' : `导入 ${this.getSelectedCount()} 个账号`)
              .width('100%')
              .height(48)
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().onPrimary)
              .backgroundColor(this.palette().primary)
              .borderRadius(24)
              .enabled(!this.isBusy && this.getSelectedCount() > 0)
              .opacity(this.getSelectedCount() > 0 ? 1 : 0.45)
              .onClick(() => { this.handleConfirmBatch(); })
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, top: 4, bottom: this.safeBottomVp + 14 })
        }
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
