import { common } from '@kit.AbilityKit';
import { parseOtpAuthUri } from '@zerokey/core';
import type { OtpAccount } from '@zerokey/core';
import { GroupManagerView, groupManagerSheetOptions } from '../components/GroupManagerView';
import { LockOverlay } from '../components/LockOverlay';
import { OtpCard } from '../components/OtpCard';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

const ALL_GROUP_FILTER = '__ZEROKEY_ALL_GROUPS__';

@Entry
@Component
struct Index {
  private readonly store: VaultStore = VaultStore.getInstance();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;
  @StorageLink('vaultLoadState') vaultLoadState: string = 'loading';
  @StorageLink('vaultLoadError') vaultLoadError: string = '';
  @StorageLink('vaultRevision') @Watch('onVaultChanged') vaultRevision: number = 0;

  @State accounts: OtpAccount[] = [];
  @State customGroups: string[] = [];
  @State selectedGroup: string = ALL_GROUP_FILTER;
  @State searchKeyword: string = '';
  @State nowMs: number = Date.now();
  @State hideCodesByDefault: boolean = false;

  @State showAddSheet: boolean = false;
  @State showGroupManagerSheet: boolean = false;
  @State moreTargetAccount: OtpAccount | null = null;
  @State showMoreSheet: boolean = false;
  @State showMoveGroupPicker: boolean = false;
  @State undoAccountId: string = '';
  @State undoAccountLabel: string = '';
  @State hiddenNewAccountTip: boolean = false;

  private tickerId: number = -1;
  private undoTimerId: number = -1;
  private listScroller: ListScroller = new ListScroller();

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
  }

  onPageShow(): void {
    this.closeSwipeActions();
    this.syncFromStore();
    const addedId = this.store.consumeLastAddedAccountId();
    if (addedId) {
      this.handleLocateNewAccount(addedId);
    }
  }

  onBackPress(): boolean {
    if (this.isVaultLocked) {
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
    if (this.showMoreSheet) {
      this.showMoreSheet = false;
      this.showMoveGroupPicker = false;
      return true;
    }
    return false;
  }

  onVaultChanged(): void {
    this.syncFromStore();
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private syncFromStore(): void {
    const active = this.store.getActiveAccounts();
    this.accounts = active;
    this.hideCodesByDefault = this.store.getSettings().hideCodesByDefault;
    const allGroups = this.store.getAllGroups();
    this.customGroups = allGroups;

    if (this.selectedGroup !== ALL_GROUP_FILTER && allGroups.indexOf(this.selectedGroup) < 0) {
      this.selectedGroup = ALL_GROUP_FILTER;
    }
  }

  private getFilteredAccounts(): OtpAccount[] {
    const kw = this.searchKeyword.trim().toLowerCase();
    const out: OtpAccount[] = [];
    for (let i = 0; i < this.accounts.length; i++) {
      const a = this.accounts[i];
      if (this.selectedGroup !== ALL_GROUP_FILTER && a.groupName !== this.selectedGroup) {
        continue;
      }
      if (kw) {
        const match =
          a.issuer.toLowerCase().includes(kw) ||
          a.accountName.toLowerCase().includes(kw) ||
          a.note.toLowerCase().includes(kw) ||
          a.groupName.toLowerCase().includes(kw);
        if (!match) {
          continue;
        }
      }
      out.push(a);
    }
    return out;
  }

  private handleLocateNewAccount(accountId: string): void {
    const filtered = this.getFilteredAccounts();
    let foundIdx = -1;
    for (let i = 0; i < filtered.length; i++) {
      if (filtered[i].id === accountId) {
        foundIdx = i;
        break;
      }
    }
    if (foundIdx >= 0) {
      this.hiddenNewAccountTip = false;
      try {
        this.listScroller.scrollToIndex(foundIdx, true);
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
    this.showMoreSheet = false;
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

  // Single unified 4-option Add Sheet (zero overlap anywhere on screen!)
  @Builder
  AddAccountSheet() {
    Column({ space: 12 }) {
      SheetHeader({ title: '添加账号', onClose: () => { this.showAddSheet = false; } })
        .margin({ bottom: 4 })

      Row({ space: 14 }) {
        Stack({ alignContent: Alignment.Center }) {
          Row().width(40).height(40).borderRadius(12).backgroundColor(this.palette().primarySoft)
          SymbolGlyph($r('sys.symbol.line_viewfinder')).fontSize(20).fontColor([this.palette().primary])
        }
        Column({ space: 2 }) {
          Text('扫描二维码').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
          Text('支持标准码与 Google 迁移码').fontSize(12).fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.palette().subtleSurface)
      .borderRadius(16)
      .onClick(() => {
        triggerSoftHaptic();
        this.handleScanQr();
      })

      Row({ space: 14 }) {
        Stack({ alignContent: Alignment.Center }) {
          Row().width(40).height(40).borderRadius(12).backgroundColor(this.palette().primarySoft)
          SymbolGlyph($r('sys.symbol.picture')).fontSize(20).fontColor([this.palette().primary])
        }
        Column({ space: 2 }) {
          Text('相册识别二维码').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
          Text('从手机截图读取二维码').fontSize(12).fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.palette().subtleSurface)
      .borderRadius(16)
      .onClick(() => {
        triggerSoftHaptic();
        this.handleAlbumQr();
      })

      Row({ space: 14 }) {
        Stack({ alignContent: Alignment.Center }) {
          Row().width(40).height(40).borderRadius(12).backgroundColor(this.palette().primarySoft)
          SymbolGlyph($r('sys.symbol.keyboard')).fontSize(20).fontColor([this.palette().primary])
        }
        Column({ space: 2 }) {
          Text('手动输入密钥').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
          Text('自定义账号信息与品牌图标').fontSize(12).fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.palette().subtleSurface)
      .borderRadius(16)
      .onClick(() => {
        triggerSoftHaptic();
        this.showAddSheet = false;
        this.getUIContext().getRouter().pushUrl({ url: 'pages/AccountEditPage' });
      })

      Row({ space: 14 }) {
        Stack({ alignContent: Alignment.Center }) {
          Row().width(40).height(40).borderRadius(12).backgroundColor(this.palette().primarySoft)
          SymbolGlyph($r('sys.symbol.square_and_arrow_down')).fontSize(20).fontColor([this.palette().primary])
        }
        Column({ space: 2 }) {
          Text('从其他验证器导入').fontSize(15).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
          Text('兼容 Google / Aegis / 2FAS / Bitwarden').fontSize(12).fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right')).fontSize(16).fontColor([this.palette().textTertiary])
      }
      .width('100%')
      .padding(14)
      .backgroundColor(this.palette().subtleSurface)
      .borderRadius(16)
      .onClick(() => {
        triggerSoftHaptic();
        this.openImportSource();
      })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
  }

  @Builder
  GroupManagerSheetBuilder() {
    GroupManagerView({ onClose: () => { this.showGroupManagerSheet = false; } })
  }

  @Builder
  AccountMoreSheet() {
    Column({ space: 10 }) {
      if (this.moreTargetAccount) {
        SheetHeader({
          title: this.moreTargetAccount.issuer || '未命名服务',
          subtitle: this.moreTargetAccount.accountName || this.moreTargetAccount.groupName,
          onClose: () => { this.showMoreSheet = false; }
        })
          .margin({ bottom: 4 })

        Row({ space: 12 }) {
          SymbolGlyph(this.moreTargetAccount.isPinned ? $r('sys.symbol.pin_fill') : $r('sys.symbol.pin'))
            .fontSize(19)
            .fontColor([this.palette().primary])
          Text(this.moreTargetAccount.isPinned ? '取消置顶' : '置顶到顶部')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(14)
        .onClick(async () => {
          const target = this.moreTargetAccount;
          this.showMoreSheet = false;
          if (target) {
            triggerSoftHaptic();
            await this.store.togglePin(target);
          }
        })

        Row({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.folder'))
            .fontSize(19)
            .fontColor([this.palette().primary])
          Text(`移动分组（当前：${this.moreTargetAccount.groupName || '默认分组'}）`)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
          SymbolGlyph(this.showMoveGroupPicker ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_right'))
            .fontSize(15)
            .fontColor([this.palette().textTertiary])
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(14)
        .onClick(() => {
          this.showMoveGroupPicker = !this.showMoveGroupPicker;
        })

        if (this.showMoveGroupPicker) {
          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.customGroups, (g: string) => {
                Text(g)
                  .fontSize(13)
                  .fontWeight(this.moreTargetAccount && this.moreTargetAccount.groupName === g ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.moreTargetAccount && this.moreTargetAccount.groupName === g ? this.palette().onPrimary : this.palette().textPrimary)
                  .backgroundColor(this.moreTargetAccount && this.moreTargetAccount.groupName === g ? this.palette().primary : this.palette().subtleSurface)
                  .padding({ left: 14, right: 14, top: 8, bottom: 8 })
                  .borderRadius(16)
                  .onClick(async () => {
                    const target = this.moreTargetAccount;
                    this.showMoveGroupPicker = false;
                    this.showMoreSheet = false;
                    if (target) {
                      triggerSoftHaptic();
                      await this.store.moveAccountToGroup(target, g);
                      this.toast(`已移动到「${g}」`);
                    }
                  })
              }, (g: string) => g)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .align(Alignment.Start)
          .width('100%')
        }

        Row({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.square_and_pencil'))
            .fontSize(19)
            .fontColor([this.palette().textPrimary])
          Text('编辑账号、更换图标与导出')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(14)
        .onClick(() => {
          const target = this.moreTargetAccount;
          this.showMoreSheet = false;
          if (target) {
            this.getUIContext().getRouter().pushUrl({
              url: 'pages/AccountEditPage',
              params: { accountId: target.id }
            });
          }
        })

        Row({ space: 12 }) {
          SymbolGlyph($r('sys.symbol.trash'))
            .fontSize(19)
            .fontColor([this.palette().danger])
          Text('移入回收站')
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().danger)
            .layoutWeight(1)
        }
        .width('100%')
        .padding(14)
        .backgroundColor(this.palette().dangerSoft)
        .borderRadius(14)
        .onClick(async () => {
          const target = this.moreTargetAccount;
          if (target) {
            await this.moveAccountToTrashWithUndo(target);
          }
        })
      }
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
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

  build() {
    Stack({ alignContent: Alignment.BottomEnd }) {
      // Seamless Normal-Flow Column (Zero Header Seam, Zero Magic Pixel Offsets!)
      Column() {
        // 1. Clean Seamless HarmonyOS Title Bar
        Row() {
          Text('2FA')
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .letterSpacing(0.4)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)

          Button({ type: ButtonType.Circle }) {
            SymbolGlyph($r('sys.symbol.gearshape'))
              .fontSize(20)
              .fontColor([this.palette().textPrimary])
          }
          .width(48)
          .height(48)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 0.5, color: this.palette().cardBorder })
          .accessibilityText('设置')
          .onClick(() => {
            triggerSoftHaptic();
            this.getUIContext().getRouter().pushUrl({ url: 'pages/SettingsPage' });
          })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: this.safeTopVp + 8, bottom: 12 })

        // 2. Main Body States
        if (this.vaultLoadState === 'loading') {
          Column({ space: 12 }) {
            LoadingProgress().width(36).height(36).color(this.palette().primary)
            Text('正在加载...').fontSize(13).fontColor(this.palette().textSecondary)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.vaultLoadState === 'error') {
          Column({ space: 12 }) {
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
              .borderRadius(22)
              .padding({ left: 28, right: 28 })
              .onClick(() => { this.store.retryInit(); })
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else if (this.accounts.length === 0) {
          // Clean Empty State (No bottom FAB rendered here -> zero overlap!)
          Column({ space: 14 }) {
            Image($r('app.media.app_icon'))
              .width(76)
              .height(76)
              .borderRadius(20)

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
        } else {
          // Search Bar & Group Filter Chips (always mounted outside empty-filter branch)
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
                .onClick(() => { this.searchKeyword = ''; })
              }
            }
            .width('100%')
            .height(48)
            .padding({ left: 14, right: 8 })
            .backgroundColor(this.palette().cardBg)
            .borderRadius(21)
            .border({ width: 0.5, color: this.palette().cardBorder })

            // Always-visible Horizontal Group Filter Strip + Quick Group Manager pill
            Scroll() {
              Row({ space: 8 }) {
                Text('全部')
                  .fontSize(13)
                  .fontWeight(this.selectedGroup === ALL_GROUP_FILTER ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedGroup === ALL_GROUP_FILTER ? this.palette().onPrimary : this.palette().textSecondary)
                  .backgroundColor(this.selectedGroup === ALL_GROUP_FILTER ? this.palette().primary : this.palette().cardBg)
                  .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                  .borderRadius(16)
                  .onClick(() => {
                    triggerSoftHaptic();
                    this.selectedGroup = ALL_GROUP_FILTER;
                    this.hiddenNewAccountTip = false;
                  })

                ForEach(this.customGroups, (group: string) => {
                  Text(group)
                    .fontSize(13)
                    .fontWeight(this.selectedGroup === group ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(this.selectedGroup === group ? this.palette().onPrimary : this.palette().textSecondary)
                    .backgroundColor(this.selectedGroup === group ? this.palette().primary : this.palette().cardBg)
                    .padding({ left: 14, right: 14, top: 6, bottom: 6 })
                    .borderRadius(16)
                    .onClick(() => {
                      triggerSoftHaptic();
                      this.selectedGroup = group;
                      this.hiddenNewAccountTip = false;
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
                .onClick(() => {
                  triggerSoftHaptic();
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
                    this.selectedGroup = ALL_GROUP_FILTER;
                    this.hiddenNewAccountTip = false;
                  })
              }
              .width('100%')
              .padding({ left: 14, right: 10, top: 8, bottom: 8 })
              .backgroundColor(this.palette().cardBg)
              .borderRadius(14)
            }
          }
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 12 })

          if (this.getFilteredAccounts().length === 0) {
            Column({ space: 10 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row().width(48).height(48).borderRadius(14).backgroundColor(this.palette().primarySoft)
                SymbolGlyph($r('sys.symbol.magnifyingglass')).fontSize(20).fontColor([this.palette().primary])
              }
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
                  .onClick(() => { this.searchKeyword = ''; })
              } else {
                Button('查看全部')
                  .height(36)
                  .fontSize(13)
                  .fontColor(this.palette().primary)
                  .backgroundColor(this.palette().primarySoft)
                  .borderRadius(18)
                  .padding({ left: 18, right: 18 })
                  .margin({ top: 4 })
                  .onClick(() => { this.selectedGroup = ALL_GROUP_FILTER; })
              }
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ bottom: this.safeBottomVp + 72 })
            .justifyContent(FlexAlign.Center)
          } else {
            List({ space: 8, scroller: this.listScroller }) {
              ForEach(this.getFilteredAccounts(), (acc: OtpAccount) => {
                ListItem() {
                  OtpCard({
                    account: acc,
                    nowMs: this.nowMs,
                    hideByDefault: this.hideCodesByDefault,
                    onCopyRequest: async (code: string, label: string): Promise<boolean> => {
                      const clearSec = this.store.getSettings().clipboardAutoClearSeconds;
                      const ok = await this.store.transfer.copyText(code, clearSec);
                      if (!ok) {
                        this.toast('复制失败，请重试');
                      } else if (clearSec > 0) {
                        this.toast(`已复制 ${label}（${clearSec}s 后自动清理）`);
                      }
                      return ok;
                    },
                    onMoreClick: (target: OtpAccount) => {
                      this.moreTargetAccount = target;
                      this.showMoveGroupPicker = false;
                      this.showMoreSheet = true;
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
                .swipeAction({ end: this.SwipeEndActions(acc) })
              }, (acc: OtpAccount) => `${acc.id}-${acc.updatedAt}-${acc.iconKey}-${acc.isPinned}-${acc.counter}`)

              ListItem() {
                Text('轻触卡片复制 · 左滑或长按管理')
                  .fontSize(11)
                  .fontColor(this.palette().textTertiary)
                  .width('100%')
                  .textAlign(TextAlign.Center)
                  .padding({ top: 6, bottom: this.safeBottomVp + 88 })
              }
            }
            .layoutWeight(1)
            .width('100%')
            .padding({ left: 16, right: 16 })
            .scrollBar(BarState.Off)
          }
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().pageBg)
      .bindSheet($$this.showMoreSheet, this.AccountMoreSheet(), contentSheetOptions(this.palette().cardBg))

      // Single Iconic HarmonyOS Circular "+" FAB (ONLY shown when vault has accounts -> zero overlap!)
      if (this.vaultLoadState === 'ready' && this.accounts.length > 0) {
        Button({ type: ButtonType.Circle }) {
          SymbolGlyph($r('sys.symbol.plus'))
            .fontSize(24)
            .fontColor([this.palette().onPrimary])
        }
        .width(56)
        .height(56)
        .backgroundColor(this.palette().primary)
        .shadow({ radius: 16, color: this.palette().primaryShadow, offsetX: 0, offsetY: 6 })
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
