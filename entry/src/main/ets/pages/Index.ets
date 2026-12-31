import { common } from '@kit.AbilityKit';
import { SymbolGlyphModifier } from '@kit.ArkUI';
import { parseOtpAuthUri } from '@zerokey/core';
import type { OtpAccount } from '@zerokey/core';
import { GroupManagerView, groupManagerSheetOptions } from '../components/GroupManagerView';
import { LockOverlay } from '../components/LockOverlay';
import { OtpCard } from '../components/OtpCard';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { VaultStore } from '../services/VaultStore';
import { BadgeTone, getBadgeColors, getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

const ALL_GROUP_FILTER = '__ZEROKEY_ALL_GROUPS__';

@Entry
@Component
struct Index {
  private readonly store: VaultStore = VaultStore.getInstance();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('uiStyle') uiStyle: string = 'classic';
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('vaultLoadState') vaultLoadState: string = 'loading';
  @StorageLink('vaultLoadError') vaultLoadError: string = '';
  @StorageLink('vaultRevision') @Watch('onVaultChanged') vaultRevision: number = 0;

  @State accounts: OtpAccount[] = [];
  @State filteredAccounts: OtpAccount[] = [];
  @State customGroups: string[] = [];
  @State selectedGroup: string = ALL_GROUP_FILTER;
  @State searchKeyword: string = '';
  @State nowMs: number = Date.now();

  @State showAddSheet: boolean = false;
  @State showGroupManagerSheet: boolean = false;
  @State contextMenuAccountId: string = '';
  @State undoAccountId: string = '';
  @State undoAccountLabel: string = '';
  @State hiddenNewAccountTip: boolean = false;
  @State headerHeightVp: number = 204;
  @State headerBlurProgress: number = 0;

  private tickerId: number = -1;
  private undoTimerId: number = -1;
  private scrollSyncTimerId: number = -1;
  private listScroller: ListScroller = new ListScroller();

  private updateHeaderBlurFromOffset(): void {
    if (this.filteredAccounts.length === 0) {
      if (this.headerBlurProgress !== 0) {
        this.headerBlurProgress = 0;
      }
      return;
    }
    try {
      const y = this.listScroller.currentOffset().yOffset;
      const clamped = Math.max(0, Math.min(1, y / 28));
      const next = clamped < 0.02 ? 0 : clamped > 0.98 ? 1 : Math.round(clamped * 25) / 25;
      if (next !== this.headerBlurProgress) {
        this.headerBlurProgress = next;
      }
    } catch {}
  }

  private getHeaderGlassEffect(): BackgroundEffectOptions {
    const p = this.headerBlurProgress;
    if (p <= 0.01) {
      return {
        radius: 0,
        saturation: 1,
        brightness: 1,
        color: 'rgba(0, 0, 0, 0)'
      };
    }
    if (this.isDarkMode) {
      return {
        radius: 26 * p,
        saturation: 1.8,
        brightness: 0.96,
        color: `rgba(14, 16, 20, ${(0.52 * p).toFixed(3)})`
      };
    }
    return {
      radius: 26 * p,
      saturation: 1.8,
      brightness: 1.04,
      color: `rgba(241, 243, 245, ${(0.54 * p).toFixed(3)})`
    };
  }

  private isLuminous(): boolean {
    return this.uiStyle === 'luminous';
  }

  private getSearchSurfaceBg(): string {
    if (this.isLuminous()) {
      return this.palette().glassPillBg;
    }
    if (this.headerBlurProgress <= 0.15) {
      return this.palette().cardBg;
    }
    return this.isDarkMode ? 'rgba(46, 48, 54, 0.78)' : 'rgba(255, 255, 255, 0.86)';
  }

  private getInactiveChipBg(): string {
    if (this.isLuminous()) {
      return this.palette().glassPillBg;
    }
    if (this.headerBlurProgress <= 0.15) {
      return this.palette().cardBg;
    }
    return this.isDarkMode ? 'rgba(46, 48, 54, 0.72)' : 'rgba(255, 255, 255, 0.82)';
  }

  private getGlassPillBorder(): string {
    if (this.isLuminous()) {
      return this.palette().glassPillBorder;
    }
    if (this.headerBlurProgress <= 0.15) {
      return 'rgba(0, 0, 0, 0)';
    }
    return this.isDarkMode ? 'rgba(255, 255, 255, 0.10)' : 'rgba(0, 0, 0, 0.06)';
  }

  private closeSwipeActions(): void {
    try {
      this.listScroller.closeAllSwipeActions();
    } catch {}
  }

  aboutToAppear(): void {
    this.syncFromStore();
    this.tickerId = setInterval(() => {
      this.nowMs = Date.now();
    }, 1000);
  }

  aboutToDisappear(): void {
    if (this.tickerId !== -1) {
      clearInterval(this.tickerId);
      this.tickerId = -1;
    }
    if (this.undoTimerId !== -1) {
      clearTimeout(this.undoTimerId);
      this.undoTimerId = -1;
    }
    if (this.scrollSyncTimerId !== -1) {
      clearTimeout(this.scrollSyncTimerId);
      this.scrollSyncTimerId = -1;
    }
  }

  onPageShow(): void {
    this.contextMenuAccountId = '';
    this.closeSwipeActions();
    this.syncFromStore();
    const addedId = this.store.consumeLastAddedAccountId();
    if (addedId) {
      this.handleLocateNewAccount(addedId);
    }
  }

  onPageHide(): void {
    this.contextMenuAccountId = '';
  }

  onBackPress(): boolean {
    if (this.isVaultLocked) {
      return true;
    }
    if (this.contextMenuAccountId !== '') {
      this.contextMenuAccountId = '';
      return true;
    }
    if (this.showAddSheet) {
      this.showAddSheet = false;
      return true;
    }
    if (this.showGroupManagerSheet) {
      this.showGroupManagerSheet = false;
      return true;
    }
    return false;
  }

  onVaultChanged(): void {
    this.syncFromStore();
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode, this.uiStyle);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private scrollListToTop(): void {
    try {
      this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
      this.listScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false });
    } catch {}
    this.updateHeaderBlurFromOffset();
    if (this.scrollSyncTimerId !== -1) {
      clearTimeout(this.scrollSyncTimerId);
    }
    // Re-apply after List finishes re-laying out updated ForEach items so offset & glass state stay exact
    this.scrollSyncTimerId = setTimeout(() => {
      this.scrollSyncTimerId = -1;
      try {
        this.listScroller.scrollToIndex(0, false, ScrollAlign.START);
        this.listScroller.scrollTo({ xOffset: 0, yOffset: 0, animation: false });
      } catch {}
      this.updateHeaderBlurFromOffset();
    }, 36);
  }

  private rebuildFilteredAccounts(): void {
    const kw = this.searchKeyword.trim().toLowerCase();
    const out: OtpAccount[] = [];
    for (let i = 0; i < this.accounts.length; i++) {
      const a = this.accounts[i];
      const accGroup = (a.groupName || '').trim();
      if (this.selectedGroup !== ALL_GROUP_FILTER && accGroup !== this.selectedGroup) {
        continue;
      }
      if (kw) {
        const match =
          a.issuer.toLowerCase().includes(kw) ||
          a.accountName.toLowerCase().includes(kw) ||
          a.note.toLowerCase().includes(kw) ||
          accGroup.toLowerCase().includes(kw);
        if (!match) {
          continue;
        }
      }
      out.push(a);
    }
    this.filteredAccounts = out;
  }

  private selectGroupFilter(nextGroup: string): void {
    if (this.selectedGroup === nextGroup) {
      this.scrollListToTop();
      return;
    }
    this.selectedGroup = nextGroup;
    this.hiddenNewAccountTip = false;
    this.rebuildFilteredAccounts();
    this.scrollListToTop();
  }

  private syncFromStore(): void {
    const active = this.store.getActiveAccounts();
    this.accounts = active;
    const allGroups = this.store.getAllGroups();
    this.customGroups = allGroups;

    const renamed = this.store.consumeLastGroupRename();
    if (renamed && this.selectedGroup === renamed[0] && allGroups.indexOf(renamed[1]) >= 0) {
      this.selectedGroup = renamed[1];
    } else if (this.selectedGroup !== ALL_GROUP_FILTER && allGroups.indexOf(this.selectedGroup) < 0) {
      this.selectedGroup = ALL_GROUP_FILTER;
    }

    const prevCount = this.filteredAccounts.length;
    this.rebuildFilteredAccounts();
    if (this.filteredAccounts.length <= 2 || prevCount !== this.filteredAccounts.length) {
      this.scrollListToTop();
    }
  }

  private handleLocateNewAccount(accountId: string): void {
    let foundIdx = -1;
    for (let i = 0; i < this.filteredAccounts.length; i++) {
      if (this.filteredAccounts[i].id === accountId) {
        foundIdx = i;
        break;
      }
    }
    if (foundIdx >= 0) {
      this.hiddenNewAccountTip = false;
      try {
        if (foundIdx === 0) {
          this.scrollListToTop();
        } else {
          // Index 0 is the top header spacer ListItem; center so the card never hides behind the floating header
          this.listScroller.scrollToIndex(foundIdx + 1, true, ScrollAlign.CENTER);
        }
      } catch {}
    } else if (this.searchKeyword.trim().length > 0 || this.selectedGroup !== ALL_GROUP_FILTER) {
      this.hiddenNewAccountTip = true;
    }
  }

  private async handleScanQr(): Promise<void> {
    this.showAddSheet = false;
    this.store.beginExternalSystemFlow();
    try {
      const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const raw = await this.store.scan.scanSingleQr(ctx);
      if (!raw) {
        return;
      }
      this.routeScannedPayload(raw);
    } finally {
      this.store.endExternalSystemFlow();
    }
  }

  private async handleAlbumQr(): Promise<void> {
    this.showAddSheet = false;
    this.store.beginExternalSystemFlow();
    try {
      const values = await this.store.scan.decodeQrFromAlbum();
      if (values.length === 0) {
        this.toast('未在图片中识别到二维码');
        return;
      }
      this.routeScannedPayload(values.join('\n'));
    } catch {
      this.toast('相册图片识别失败，请重试');
    } finally {
      this.store.endExternalSystemFlow();
    }
  }

  private routeScannedPayload(payload: string): void {
    const trimmed = payload.trim();
    const lower = trimmed.toLowerCase();
    if (lower.startsWith('otpauth://') && !trimmed.includes('\n')) {
      try {
        const parsed = parseOtpAuthUri(trimmed);
        this.store.setImportSession({
          mode: 'single_confirm',
          rawPayload: '',
          singleEntry: parsed
        });
        this.getUIContext().getRouter().pushUrl({ url: 'pages/ImportPage' });
        return;
      } catch (err) {
        this.toast(`二维码无效：${(err as Error).message}`);
        return;
      }
    }

    this.store.setImportSession({
      mode: 'batch_preview',
      rawPayload: trimmed,
      singleEntry: null
    });
    this.getUIContext().getRouter().pushUrl({ url: 'pages/ImportPage' });
  }

  private openImportSource(): void {
    this.showAddSheet = false;
    this.store.setImportSession({
      mode: 'source',
      rawPayload: '',
      singleEntry: null
    });
    this.getUIContext().getRouter().pushUrl({ url: 'pages/ImportPage' });
  }

  private async moveAccountToTrashWithUndo(account: OtpAccount): Promise<void> {
    await this.store.moveToTrash(account.id);
    this.undoAccountId = account.id;
    this.undoAccountLabel = account.issuer || account.accountName || '该账号';
    if (this.undoTimerId !== -1) {
      clearTimeout(this.undoTimerId);
    }
    this.undoTimerId = setTimeout(() => {
      this.undoAccountId = '';
      this.undoTimerId = -1;
    }, 5000);
  }

  private async handleUndoTrash(): Promise<void> {
    if (!this.undoAccountId) {
      return;
    }
    const id = this.undoAccountId;
    this.undoAccountId = '';
    if (this.undoTimerId !== -1) {
      clearTimeout(this.undoTimerId);
      this.undoTimerId = -1;
    }
    await this.store.restoreFromTrash(id);
    triggerSoftHaptic();
    this.toast('已撤销删除');
  }

  @Builder
  AddSheetIcon(symbol: Resource, tone: BadgeTone) {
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
        .fontSize(21)
        .fontColor([this.palette().textPrimary])
        .width(24)
    }
  }

  @Builder
  AddAccountSheet() {
    Column({ space: 12 }) {
      SheetHeader({ title: '添加账号', onClose: () => { this.showAddSheet = false; } })

      Column({ space: 0 }) {
        Row({ space: 13 }) {
          this.AddSheetIcon($r('sys.symbol.line_viewfinder'), 'blue')
          Column({ space: 2 }) {
            Text('扫描二维码').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
            Text('支持标准码与 Google 迁移码').fontSize(12).fontColor(this.palette().textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 14, bottom: 14 })
        .onClick(() => {
          triggerSoftHaptic();
          this.handleScanQr();
        })

        Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: this.isLuminous() ? 59 : 52, right: 14 })

        Row({ space: 13 }) {
          this.AddSheetIcon($r('sys.symbol.picture'), 'teal')
          Text('从相册识别二维码')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 15, bottom: 15 })
        .onClick(() => {
          triggerSoftHaptic();
          this.handleAlbumQr();
        })

        Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: this.isLuminous() ? 59 : 52, right: 14 })

        Row({ space: 13 }) {
          this.AddSheetIcon($r('sys.symbol.keyboard'), 'indigo')
          Text('手动输入密钥')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 15, bottom: 15 })
        .onClick(() => {
          triggerSoftHaptic();
          this.showAddSheet = false;
          this.getUIContext().getRouter().pushUrl({ url: 'pages/AccountEditPage' });
        })

        Divider().strokeWidth(0.5).color(this.palette().divider).margin({ left: this.isLuminous() ? 59 : 52, right: 14 })

        Row({ space: 13 }) {
          this.AddSheetIcon($r('sys.symbol.square_and_arrow_down'), 'orange')
          Column({ space: 2 }) {
            Text('导入备份').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
            Text('从文件、文本或其他验证器导入').fontSize(12).fontColor(this.palette().textSecondary)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
        }
        .width('100%')
        .padding({ left: 14, right: 14, top: 14, bottom: 14 })
        .onClick(() => {
          triggerSoftHaptic();
          this.openImportSource();
        })
      }
      .width('100%')
      .backgroundColor(this.palette().subtleSurface)
      .borderRadius(this.isLuminous() ? 18 : 16)
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
  }

  @Builder
  GroupManagerSheetBuilder() {
    GroupManagerView({ onClose: () => { this.showGroupManagerSheet = false; } })
  }

  @Builder
  MoveGroupSubMenu(acc: OtpAccount) {
    Menu() {
      MenuItem({
        content: '未分组',
        symbolEndIcon: (acc.groupName || '').trim() === ''
          ? new SymbolGlyphModifier($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.palette().primary])
          : undefined
      })
        .onClick(async () => {
          this.contextMenuAccountId = '';
          await this.store.moveAccountToGroup(acc, '');
          this.toast('已移出分组');
        })

      ForEach(this.customGroups, (g: string) => {
        MenuItem({
          content: g,
          symbolEndIcon: (acc.groupName || '').trim() === g
            ? new SymbolGlyphModifier($r('sys.symbol.checkmark')).fontSize(16).fontColor([this.palette().primary])
            : undefined
        })
          .onClick(async () => {
            this.contextMenuAccountId = '';
            await this.store.moveAccountToGroup(acc, g);
            this.toast(`已移动到「${g}」`);
          })
      }, (g: string) => g)
    }
  }

  @Builder
  AccountContextMenu(acc: OtpAccount) {
    Menu() {
      MenuItemGroup() {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier(
            acc.isPinned ? $r('sys.symbol.pin_fill') : $r('sys.symbol.pin')
          ).fontSize(18).fontColor([this.palette().textPrimary]),
          content: acc.isPinned ? '取消置顶' : '置顶到顶部'
        })
          .onClick(async () => {
            this.contextMenuAccountId = '';
            await this.store.togglePin(acc);
          })

        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.folder'))
            .fontSize(18).fontColor([this.palette().textPrimary]),
          content: '移动分组',
          builder: () => { this.MoveGroupSubMenu(acc); }
        })

        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.square_and_pencil'))
            .fontSize(18).fontColor([this.palette().textPrimary]),
          content: '编辑账号'
        })
          .onClick(() => {
            this.contextMenuAccountId = '';
            this.getUIContext().getRouter().pushUrl({
              url: 'pages/AccountEditPage',
              params: { accountId: acc.id }
            });
          })
      }

      MenuItemGroup() {
        MenuItem({
          symbolStartIcon: new SymbolGlyphModifier($r('sys.symbol.trash'))
            .fontSize(18).fontColor([this.palette().danger]),
          content: '移入回收站'
        })
          .contentFontColor(this.palette().danger)
          .onClick(async () => {
            this.contextMenuAccountId = '';
            await this.moveAccountToTrashWithUndo(acc);
          })
      }
    }
  }

  @Builder
  SwipeEndActions(acc: OtpAccount) {
    Row({ space: 8 }) {
      Button({ type: ButtonType.Circle }) {
        SymbolGlyph(acc.isPinned ? $r('sys.symbol.pin_fill') : $r('sys.symbol.pin'))
          .fontSize(18)
          .fontColor(['#FFFFFF'])
      }
      .width(44)
      .height(44)
      .backgroundColor(this.palette().primary)
      .onClick(async () => {
        triggerSoftHaptic();
        this.closeSwipeActions();
        await this.store.togglePin(acc);
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.square_and_pencil'))
          .fontSize(18)
          .fontColor(['#FFFFFF'])
      }
      .width(44)
      .height(44)
      .backgroundColor('#64748B')
      .onClick(() => {
        triggerSoftHaptic();
        this.closeSwipeActions();
        this.getUIContext().getRouter().pushUrl({
          url: 'pages/AccountEditPage',
          params: { accountId: acc.id }
        });
      })

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(18)
          .fontColor([this.palette().onDanger])
      }
      .width(44)
      .height(44)
      .backgroundColor(this.palette().danger)
      .onClick(async () => {
        this.closeSwipeActions();
        await this.moveAccountToTrashWithUndo(acc);
      })
    }
    .padding({ left: 10, right: 4 })
    .height('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  TopTitleBar() {
    Row() {
      Row({ space: 9 }) {
        Image($r('app.media.app_icon'))
          .width(28)
          .height(28)
          .borderRadius(8)
          .shadow({
            radius: this.isLuminous() ? 10 : 6,
            color: this.isLuminous() ? this.palette().primaryShadow : '#240A59F7',
            offsetX: 0,
            offsetY: this.isLuminous() ? 3 : 2
          })
        Text('2FA')
          .fontSize(this.isLuminous() ? 24 : 26)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(this.isLuminous() ? 0 : 0.4)
          .fontColor(this.palette().textPrimary)

        if (this.vaultLoadState === 'ready' && this.accounts.length > 0) {
          Text(`${this.accounts.length} 令牌`)
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primary)
            .padding({ left: 8, right: 8, top: 2.5, bottom: 2.5 })
            .backgroundColor(this.palette().primarySoft)
            .border({ width: 0.5, color: this.isDarkMode ? '#3D5C93FF' : '#240A59F7' })
            .borderRadius(999)
        }
      }
      .alignItems(VerticalAlign.Center)
      .layoutWeight(1)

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
            .shadow(
              this.isLuminous()
                ? { radius: 10, color: this.palette().cardShadow, offsetX: 0, offsetY: 3 }
                : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
            )
          SymbolGlyph($r('sys.symbol.gearshape'))
            .fontSize(20)
            .fontColor([this.palette().textPrimary])
        }
      }
      .width(48)
      .height(48)
      .padding(0)
      .backgroundColor(Color.Transparent)
      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
      .accessibilityText('设置')
      .onClick(() => {
        triggerSoftHaptic();
        this.getUIContext().getRouter().pushUrl({ url: 'pages/SettingsPage' });
      })
    }
    .width('100%')
    .padding({ left: 16, right: 12, top: this.safeTopVp + 6, bottom: 10 })
  }

  @Builder
  AmbientHorizonGlow() {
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
  }

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      if (this.vaultLoadState === 'ready' && this.accounts.length > 0) {
        Stack({ alignContent: Alignment.Top }) {
          this.AmbientHorizonGlow()

          // Bottom layer: full-bleed scrollable account list gliding behind the frosted glass header
          if (this.filteredAccounts.length === 0) {
            Column({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(32)
                .fontColor([this.palette().textTertiary])
              Text('没有匹配的账号')
                .fontSize(16)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textPrimary)
              Text('试试其他关键词，或切换分组')
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
              if (this.searchKeyword.trim().length > 0) {
                Button('清除搜索')
                  .height(36)
                  .fontSize(13)
                  .fontColor(this.palette().primary)
                  .backgroundColor(this.palette().primarySoft)
                  .borderRadius(18)
                  .padding({ left: 18, right: 18 })
                  .margin({ top: 4 })
                  .onClick(() => {
                    this.searchKeyword = '';
                    this.rebuildFilteredAccounts();
                    this.scrollListToTop();
                  })
              } else {
                Button('查看全部')
                  .height(36)
                  .fontSize(13)
                  .fontColor(this.palette().primary)
                  .backgroundColor(this.palette().primarySoft)
                  .borderRadius(18)
                  .padding({ left: 18, right: 18 })
                  .margin({ top: 4 })
                  .onClick(() => {
                    this.selectGroupFilter(ALL_GROUP_FILTER);
                  })
              }
            }
            .width('100%')
            .height('100%')
            .padding({ top: this.headerHeightVp, bottom: this.safeBottomVp + 72 })
            .justifyContent(FlexAlign.Center)
          } else {
            List({ space: this.isLuminous() ? 10 : 8, scroller: this.listScroller }) {
              // Top spacer matching the floating frosted-glass header height
              ListItem() {
                Row().height(Math.max(0, this.headerHeightVp - 6))
              }

              ForEach(this.filteredAccounts, (acc: OtpAccount) => {
                ListItem() {
                  Column() {
                    OtpCard({
                      account: acc,
                      nowMs: this.nowMs,
                      onCopyRequest: async (code: string, _label: string): Promise<boolean> => {
                        const ok = await this.store.transfer.copyText(code);
                        if (!ok) {
                          this.toast('复制失败，请重试');
                        }
                        return ok;
                      },
                      onStepHotp: async (target: OtpAccount): Promise<boolean> => {
                        try {
                          await this.store.stepHotp(target);
                          return true;
                        } catch {
                          this.toast('推进计数器失败');
                          return false;
                        }
                      }
                    })
                  }
                  .width('100%')
                  .priorityGesture(
                    LongPressGesture({ repeat: false, duration: 280 })
                      .onAction(() => {
                        this.closeSwipeActions();
                        this.contextMenuAccountId = acc.id;
                      })
                  )
                  .bindContextMenu(this.contextMenuAccountId === acc.id, this.AccountContextMenu(acc), {
                    preview: MenuPreviewMode.IMAGE,
                    previewBorderRadius: 16,
                    onDisappear: () => {
                      if (this.contextMenuAccountId === acc.id) {
                        this.contextMenuAccountId = '';
                      }
                    }
                  })
                }
                .swipeAction({ end: this.SwipeEndActions(acc) })
              }, (acc: OtpAccount) => `${acc.id}-${acc.updatedAt}-${acc.groupName}-${acc.issuer}-${acc.accountName}-${acc.iconKey}-${acc.isPinned}-${acc.counter}`)

              ListItem() {
                Row().height(this.safeBottomVp + 84)
              }
            }
            .width('100%')
            .height('100%')
            .padding({ left: 16, right: 16 })
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .onDidScroll(() => {
              this.updateHeaderBlurFromOffset();
            })
            .onScrollStop(() => {
              this.updateHeaderBlurFromOffset();
            })
            .onReachStart(() => {
              this.updateHeaderBlurFromOffset();
            })
          }

          // Top layer: HarmonyOS frosted-glass floating header (title + search + group pills)
          Column() {
            this.TopTitleBar()

            Column({ space: 10 }) {
              Row({ space: 8 }) {
                SymbolGlyph($r('sys.symbol.magnifyingglass'))
                  .fontSize(17)
                  .fontColor([this.palette().textTertiary])
                TextInput({ placeholder: '搜索服务或账号', text: this.searchKeyword })
                  .layoutWeight(1)
                  .height(48)
                  .fontSize(14)
                  .fontColor(this.palette().textPrimary)
                  .placeholderColor(this.palette().textTertiary)
                  .backgroundColor(Color.Transparent)
                  .padding({ left: 0, right: 0 })
                  .onChange((val: string) => {
                    this.searchKeyword = val;
                    this.hiddenNewAccountTip = false;
                    this.rebuildFilteredAccounts();
                    this.scrollListToTop();
                  })
                if (this.searchKeyword.length > 0) {
                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(12)
                      .fontColor([this.palette().textSecondary])
                  }
                  .width(44)
                  .height(44)
                  .backgroundColor(this.palette().subtleSurface)
                  .accessibilityText('清除搜索')
                  .onClick(() => {
                    this.searchKeyword = '';
                    this.rebuildFilteredAccounts();
                    this.scrollListToTop();
                  })
                }
              }
              .width('100%')
              .height(44)
              .padding({ left: 14, right: 6 })
              .backgroundColor(this.getSearchSurfaceBg())
              .border({ width: this.isLuminous() ? 0.8 : 0.5, color: this.getGlassPillBorder() })
              .borderRadius(22)
              .shadow(
                this.isLuminous()
                  ? { radius: 12, color: this.palette().cardShadow, offsetX: 0, offsetY: 3 }
                  : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
              )
              .animation({ duration: 180, curve: Curve.EaseOut })

              // Horizontal Group Filter Strip + Quick Group Manager pill
              Scroll() {
                Row({ space: 8 }) {
                  Text('全部')
                    .fontSize(this.isLuminous() ? 12.5 : 13)
                    .fontWeight(this.selectedGroup === ALL_GROUP_FILTER ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.selectedGroup === ALL_GROUP_FILTER ? this.palette().onPrimary : this.palette().textSecondary)
                    .backgroundColor(this.selectedGroup === ALL_GROUP_FILTER ? this.palette().primary : this.getInactiveChipBg())
                    .linearGradient(
                      this.isLuminous() && this.selectedGroup === ALL_GROUP_FILTER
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
                      this.isLuminous() && this.selectedGroup === ALL_GROUP_FILTER
                        ? { radius: 10, color: this.palette().primaryShadow, offsetX: 0, offsetY: 3 }
                        : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
                    )
                    .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                    .border({ width: this.isLuminous() ? 0.8 : 0.5, color: this.selectedGroup === ALL_GROUP_FILTER ? 'rgba(0,0,0,0)' : this.getGlassPillBorder() })
                    .borderRadius(this.isLuminous() ? 18 : 16)
                    .animation({ duration: 160, curve: Curve.EaseOut })
                    .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                    .onClick(() => {
                      this.selectGroupFilter(ALL_GROUP_FILTER);
                    })

                  ForEach(this.customGroups, (group: string) => {
                    Text(group)
                      .fontSize(this.isLuminous() ? 12.5 : 13)
                      .fontWeight(this.selectedGroup === group ? FontWeight.Medium : FontWeight.Normal)
                      .fontColor(this.selectedGroup === group ? this.palette().onPrimary : this.palette().textSecondary)
                      .backgroundColor(this.selectedGroup === group ? this.palette().primary : this.getInactiveChipBg())
                      .linearGradient(
                        this.isLuminous() && this.selectedGroup === group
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
                        this.isLuminous() && this.selectedGroup === group
                          ? { radius: 10, color: this.palette().primaryShadow, offsetX: 0, offsetY: 3 }
                          : { radius: 0, color: '#00000000', offsetX: 0, offsetY: 0 }
                      )
                      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                      .border({ width: this.isLuminous() ? 0.8 : 0.5, color: this.selectedGroup === group ? 'rgba(0,0,0,0)' : this.getGlassPillBorder() })
                      .borderRadius(this.isLuminous() ? 18 : 16)
                      .animation({ duration: 160, curve: Curve.EaseOut })
                      .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                      .onClick(() => {
                        this.selectGroupFilter(group);
                      })
                  }, (g: string) => g)

                  Row({ space: 4 }) {
                    SymbolGlyph($r('sys.symbol.plus'))
                      .fontSize(12)
                      .fontColor([this.palette().primary])
                    Text('管理分组')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().primary)
                  }
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .backgroundColor(this.palette().primarySoft)
                  .borderRadius(16)
                  .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.94 })
                  .onClick(() => {
                    this.showGroupManagerSheet = true;
                  })
                  .bindSheet($$this.showGroupManagerSheet, this.GroupManagerSheetBuilder(),
                    groupManagerSheetOptions(this.palette().pageBg))
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBar(BarState.Off)
              .align(Alignment.Start)
              .width('100%')

              if (this.hiddenNewAccountTip) {
                Row() {
                  Text('新账号已保存，当前筛选未显示')
                    .fontSize(12)
                    .fontColor(this.palette().textPrimary)
                    .layoutWeight(1)
                  Button('查看新账号')
                    .height(30)
                    .fontSize(12)
                    .fontColor(this.palette().primary)
                    .backgroundColor(this.palette().primarySoft)
                    .borderRadius(15)
                    .onClick(() => {
                      this.searchKeyword = '';
                      this.selectGroupFilter(ALL_GROUP_FILTER);
                    })
                }
                .width('100%')
                .padding({ left: 14, right: 10, top: 8, bottom: 8 })
                .backgroundColor(this.getSearchSurfaceBg())
                .borderRadius(14)
              }
            }
            .width('100%')
            .padding({ left: 16, right: 16, bottom: 10 })

            // Subtle glass bottom edge hairline that fades in on scroll
            Row()
              .width('100%')
              .height(0.5)
              .backgroundColor(this.isDarkMode ? 'rgba(255, 255, 255, 0.14)' : 'rgba(0, 0, 0, 0.08)')
              .opacity(this.headerBlurProgress)
          }
          .width('100%')
          .backgroundColor(!this.isLuminous() && this.headerBlurProgress <= 0.01 ? this.palette().pageBg : Color.Transparent)
          .backgroundEffect(this.getHeaderGlassEffect())
          .shadow(
            this.headerBlurProgress > 0.1
              ? {
                  radius: 14 * this.headerBlurProgress,
                  color: this.isDarkMode ? 'rgba(0, 0, 0, 0.32)' : 'rgba(0, 0, 0, 0.06)',
                  offsetX: 0,
                  offsetY: 4
                }
              : { radius: 0, color: 'rgba(0, 0, 0, 0)', offsetX: 0, offsetY: 0 }
          )
          .onAreaChange((_oldVal: Area, newVal: Area) => {
            const h = Number(newVal.height);
            if (h > 40 && Math.abs(h - this.headerHeightVp) > 0.5) {
              this.headerHeightVp = h;
            }
          })
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette().pageBg)
      } else {
        Stack({ alignContent: Alignment.Top }) {
          this.AmbientHorizonGlow()

          Column() {
            this.TopTitleBar()

            if (this.vaultLoadState === 'loading') {
              Column({ space: 12 }) {
                LoadingProgress().width(36).height(36).color(this.palette().primary)
                Text('正在加载…').fontSize(13).fontColor(this.palette().textSecondary)
              }
              .layoutWeight(1)
              .width('100%')
              .justifyContent(FlexAlign.Center)
            } else if (this.vaultLoadState === 'error') {
              Column({ space: 12 }) {
                if (this.isLuminous()) {
                  Stack({ alignContent: Alignment.Center }) {
                    Row()
                      .width(120)
                      .height(120)
                      .borderRadius(60)
                      .radialGradient({
                        center: ['50%', '50%'],
                        radius: 60,
                        colors: [
                          [this.isDarkMode ? '#3D5C93FF' : '#290A59F7', 0.0],
                          ['#00000000', 1.0]
                        ]
                      })
                    Image($r('app.media.app_icon'))
                      .width(72)
                      .height(72)
                      .borderRadius(20)
                  }
                }
                Text('无法读取本地密钥库')
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette().textPrimary)
                Text(this.vaultLoadError || '请重试，已有数据不会被清除。')
                  .fontSize(13)
                  .fontColor(this.palette().textSecondary)
                  .textAlign(TextAlign.Center)
                  .padding({ left: 32, right: 32 })
                Button('重试')
                  .height(44)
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
                  .borderRadius(22)
                  .padding({ left: 28, right: 28 })
                  .onClick(() => { this.store.retryInit(); })
              }
              .layoutWeight(1)
              .width('100%')
              .justifyContent(FlexAlign.Center)
            } else {
              // Clean Empty State (No bottom FAB rendered here -> zero overlap!)
              Column({ space: 14 }) {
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
                } else {
                  Image($r('app.media.app_icon'))
                    .width(76)
                    .height(76)
                    .borderRadius(20)
                }

                Text('还没有验证码')
                  .fontSize(19)
                  .fontWeight(FontWeight.Bold)
                  .fontColor(this.palette().textPrimary)
                  .margin({ top: 4 })

                Text('扫描二维码、手动输入密钥，或导入其他验证器备份')
                  .fontSize(13)
                  .fontColor(this.palette().textSecondary)
                  .textAlign(TextAlign.Center)
                  .padding({ left: 32, right: 32 })

                Button() {
                  Row({ space: 6 }) {
                    SymbolGlyph($r('sys.symbol.plus')).fontSize(16).fontColor([this.palette().onPrimary])
                    Text('添加账号').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().onPrimary)
                  }
                  .padding({ left: 26, right: 28 })
                }
                .height(48)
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
                .margin({ top: 10 })
                .onClick(() => {
                  triggerSoftHaptic();
                  this.showAddSheet = true;
                })
              }
              .layoutWeight(1)
              .width('100%')
              .padding({ bottom: this.safeBottomVp + 48 })
              .justifyContent(FlexAlign.Center)
            }
          }
          .width('100%')
          .height('100%')
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette().pageBg)
      }

      if (this.vaultLoadState === 'ready' && this.accounts.length > 0) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(24)
            .fontColor([this.palette().onPrimary])
        }
        .width(56)
        .height(56)
        .backgroundColor(this.palette().primary)
        .linearGradient(
          this.isLuminous()
            ? {
                angle: 145,
                colors: [
                  [this.palette().primaryGradStart, 0.0],
                  [this.palette().primaryGradEnd, 1.0]
                ]
              }
            : undefined
        )
        .border(
          this.isLuminous()
            ? { width: 1, color: '#3DFFFFFF' }
            : { width: 0, color: '#00000000' }
        )
        .shadow({
          radius: this.isLuminous() ? 22 : 16,
          color: this.palette().primaryShadow,
          offsetX: 0,
          offsetY: this.isLuminous() ? 8 : 6
        })
        .clickEffect({ level: ClickEffectLevel.LIGHT, scale: 0.92 })
        .margin({ right: 20, bottom: this.safeBottomVp + 20 })
        .accessibilityText('添加账号')
        .onClick(() => {
          triggerSoftHaptic();
          this.showAddSheet = true;
        })
      }

      // Undo Delete Floating Bar
      if (this.undoAccountId.length > 0) {
        Row({ space: 12 }) {
          Text(`已移入回收站：${this.undoAccountLabel}`)
            .fontSize(13)
            .fontColor('#FFFFFF')
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Button('撤销')
            .height(30)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor('#7EABFF')
            .backgroundColor(Color.Transparent)
            .onClick(() => { this.handleUndoTrash(); })
        }
        .width('90%')
        .padding({ left: 16, right: 10, top: 10, bottom: 10 })
        .backgroundColor('#E61C1C1E')
        .borderRadius(14)
        .position({ left: '5%', bottom: this.safeBottomVp + 88 })
      }

      // Global Lock Overlay
      LockOverlay()
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showAddSheet, this.AddAccountSheet(), contentSheetOptions(this.palette().cardBg))
  }
}
