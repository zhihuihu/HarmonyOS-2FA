import { resolveBrandVisual } from '@zerokey/core';
import type { OtpAccount } from '@zerokey/core';
import { resolveBrandIconResource } from '../components/BrandIconResolver';
import { LockOverlay } from '../components/LockOverlay';
import { contentSheetOptions, SheetHeader } from '../components/SheetHeader';
import { VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';

const THIRTY_DAYS_MS = 30 * 24 * 60 * 60 * 1000;

@Entry
@Component
struct RecycleBinPage {
  private readonly store: VaultStore = VaultStore.getInstance();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('safeTopVp') safeTopVp: number = 38;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('isVaultLocked') isVaultLocked: boolean = false;

  @State trashItems: OtpAccount[] = [];
  @State pendingPurgeItem: OtpAccount | null = null;
  @State showPurgeConfirm: boolean = false;

  aboutToAppear(): void {
    this.loadTrash();
  }

  onBackPress(): boolean {
    if (this.isVaultLocked) {
      return true;
    }
    if (this.showPurgeConfirm) {
      this.closePurgeConfirm();
      return true;
    }
    return false;
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private loadTrash(): void {
    this.trashItems = this.store.getTrashAccounts();
  }

  private closePurgeConfirm(): void {
    this.showPurgeConfirm = false;
    this.pendingPurgeItem = null;
  }

  private getItemIcon(item: OtpAccount): Resource | null {
    const key = item.iconKey && item.iconKey !== 'default'
      ? item.iconKey
      : resolveBrandVisual(item.issuer, item.accountName).iconKey;
    return resolveBrandIconResource(key);
  }

  private remainingDays(deletedAt: number | null): number {
    if (!deletedAt) {
      return 30;
    }
    const leftMs = THIRTY_DAYS_MS - (Date.now() - deletedAt);
    return Math.max(1, Math.ceil(leftMs / (24 * 60 * 60 * 1000)));
  }

  @Builder
  PurgeConfirmSheet() {
    Column({ space: 14 }) {
      SheetHeader({ title: '确认永久删除', onClose: () => { this.closePurgeConfirm(); } })

      Text(`永久删除「${this.pendingPurgeItem ? (this.pendingPurgeItem.issuer || this.pendingPurgeItem.accountName) : ''}」后将无法恢复，请确保不再需要该令牌或已做好备份。`)
        .fontSize(13)
        .fontColor(this.palette().textSecondary)
        .lineHeight(19)
        .width('100%')

      Button('永久删除')
        .width('100%')
        .height(46)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onDanger)
        .backgroundColor(this.palette().danger)
        .borderRadius(12)
        .onClick(async () => {
          const target = this.pendingPurgeItem;
          this.closePurgeConfirm();
          if (target) {
            triggerSoftHaptic();
            await this.store.deleteForever(target.id);
            this.loadTrash();
            this.toast('已永久删除');
          }
        })

      Button('取消')
        .width('100%')
        .height(44)
        .fontSize(15)
        .fontColor(this.palette().textPrimary)
        .backgroundColor(this.palette().subtleSurface)
        .borderRadius(12)
        .onClick(() => { this.closePurgeConfirm(); })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 14, bottom: this.safeBottomVp + 18 })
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

          Text('回收站')
            .fontSize(20)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 16, top: this.safeTopVp + 6, bottom: 8 })

        Text('已删除账号保留 30 天，到期后自动清除')
          .fontSize(13)
          .fontColor(this.palette().textSecondary)
          .width('100%')
          .padding({ left: 20, right: 16, bottom: 12 })

        if (this.trashItems.length === 0) {
          Column({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.trash')).fontSize(32).fontColor([this.palette().textTertiary])
            Text('回收站为空').fontSize(16).fontWeight(FontWeight.Medium).fontColor(this.palette().textPrimary)
            Text('移除的账号会暂存于此').fontSize(13).fontColor(this.palette().textSecondary)
          }
          .layoutWeight(1)
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({ bottom: this.safeBottomVp + 40 })
        } else {
          List({ space: 8 }) {
            ForEach(this.trashItems, (item: OtpAccount) => {
              ListItem() {
                Row({ space: 12 }) {
                  if (this.getItemIcon(item) !== null) {
                    Image(this.getItemIcon(item) as Resource)
                      .width(36)
                      .height(36)
                      .borderRadius(10)
                      .clip(true)
                      .objectFit(ImageFit.Cover)
                  } else {
                    Stack({ alignContent: Alignment.Center }) {
                      Row().width(38).height(38).borderRadius(11).backgroundColor(resolveBrandVisual(item.issuer, item.accountName).accentColor)
                      Text(resolveBrandVisual(item.issuer, item.accountName).badgeText)
                        .fontSize(14)
                        .fontWeight(FontWeight.Bold)
                        .fontColor('#FFFFFF')
                    }
                  }

                  Column({ space: 2 }) {
                    Text(item.issuer || '未命名服务')
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().textPrimary)
                    Text(`${item.accountName || item.groupName} · 剩余 ${this.remainingDays(item.deletedAt)} 天`)
                      .fontSize(12)
                      .fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Button('恢复')
                    .height(44)
                    .constraintSize({ minWidth: 44 })
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .backgroundColor(this.palette().primarySoft)
                    .fontColor(this.palette().primary)
                    .borderRadius(10)
                    .onClick(async () => {
                      triggerSoftHaptic();
                      await this.store.restoreFromTrash(item.id);
                      this.loadTrash();
                      this.toast('已恢复到首页');
                    })

                  Button('删除')
                    .height(44)
                    .constraintSize({ minWidth: 44 })
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .backgroundColor(this.palette().dangerSoft)
                    .fontColor(this.palette().danger)
                    .borderRadius(10)
                    .onClick(() => {
                      this.pendingPurgeItem = item;
                      this.showPurgeConfirm = true;
                    })
                }
                .width('100%')
                .padding(14)
                .backgroundColor(this.palette().cardBg)
                .borderRadius(16)
              }
            }, (item: OtpAccount) => item.id)
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: this.safeBottomVp + 20 })
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .bindSheet($$this.showPurgeConfirm, this.PurgeConfirmSheet(),
            contentSheetOptions(this.palette().cardBg))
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
