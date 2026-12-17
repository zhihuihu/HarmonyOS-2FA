import { curves } from '@kit.ArkUI';
import { VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';
import { SheetHeader } from './SheetHeader';

export function groupManagerSheetOptions(backgroundColor: ResourceColor): SheetOptions {
  return {
    height: SheetSize.MEDIUM,
    preferType: SheetType.BOTTOM,
    dragBar: false,
    showClose: false,
    backgroundColor
  };
}

@Component
export struct GroupManagerView {
  private readonly store: VaultStore = VaultStore.getInstance();

  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @StorageLink('safeBottomVp') safeBottomVp: number = 24;
  @StorageLink('vaultRevision') @Watch('syncGroups') vaultRevision: number = 0;

  @State groups: string[] = [];
  @State newGroupInput: string = '';
  @State renamingTarget: string = '';
  @State renameInput: string = '';
  @State confirmDeleteTarget: string = '';

  onClose: () => void = () => {};

  aboutToAppear(): void {
    this.syncGroups();
  }

  syncGroups(): void {
    this.groups = this.store.getAllGroups();
  }

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  private toast(message: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message });
    } catch {}
  }

  private async handleCreateGroup(rawName: string): Promise<void> {
    const cleaned = rawName.trim();
    if (!cleaned) {
      this.toast('请输入分组名称');
      return;
    }
    const ok = await this.store.createGroup(cleaned);
    if (ok) {
      triggerSoftHaptic();
      this.newGroupInput = '';
      this.syncGroups();
      this.toast(`已新建「${cleaned}」`);
    } else {
      this.toast('该分组已存在');
    }
  }

  private async handleConfirmRename(): Promise<void> {
    if (!this.renamingTarget) {
      return;
    }
    const next = this.renameInput.trim();
    if (!next) {
      this.toast('分组名不能为空');
      return;
    }
    if (next === this.renamingTarget) {
      this.renamingTarget = '';
      this.renameInput = '';
      return;
    }
    const ok = await this.store.renameGroup(this.renamingTarget, next);
    if (ok) {
      triggerSoftHaptic();
      this.renamingTarget = '';
      this.renameInput = '';
      this.syncGroups();
      this.toast(`已改名为「${next}」`);
    } else {
      this.toast('名称重复或无效');
    }
  }

  private async handleDeleteGroup(groupName: string): Promise<void> {
    const ok = await this.store.deleteGroup(groupName);
    if (ok) {
      triggerSoftHaptic();
      if (this.renamingTarget === groupName) {
        this.renamingTarget = '';
      }
      if (this.confirmDeleteTarget === groupName) {
        this.confirmDeleteTarget = '';
      }
      this.syncGroups();
      this.toast(`已删除「${groupName}」`);
    }
  }

  private startRename(group: string): void {
    this.getUIContext().animateTo({ curve: curves.springMotion() }, () => {
      this.confirmDeleteTarget = '';
      this.renamingTarget = group;
      this.renameInput = group;
    });
    setTimeout(() => {
      try {
        this.getUIContext().getFocusController().requestFocus('group_inline_rename_input');
      } catch {}
    }, 60);
  }

  @Builder
  GroupEditor() {
    Row({ space: 8 }) {
      TextInput({ placeholder: '新建分组名称', text: this.newGroupInput })
        .layoutWeight(1)
        .height(42)
        .fontSize(14)
        .fontColor(this.palette().textPrimary)
        .placeholderColor(this.palette().textTertiary)
        .backgroundColor(Color.Transparent)
        .padding({ left: 6, right: 4 })
        .onChange((v: string) => { this.newGroupInput = v; })
        .onSubmit(() => { this.handleCreateGroup(this.newGroupInput); })

      Button('新建')
        .height(34)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().onPrimary)
        .backgroundColor(this.palette().primary)
        .borderRadius(17)
        .padding({ left: 16, right: 16 })
        .onClick(() => { this.handleCreateGroup(this.newGroupInput); })
    }
    .width('100%')
    .padding({ left: 10, right: 6, top: 4, bottom: 4 })
    .backgroundColor(this.palette().cardBg)
    .borderRadius(21)
  }

  private getDeleteHintText(group: string): string {
    const count = this.store.getGroupAccountCount(group);
    const fallback = this.store.getDeleteFallbackGroup(group);
    if (fallback) {
      return `删除后 ${count} 个账号移回「${fallback}」`;
    }
    return `删除后 ${count} 个账号变为未分组，仍在「全部」中保留`;
  }

  @Builder
  GroupList() {
    if (this.groups.length === 0) {
      Column({ space: 6 }) {
        Text('暂无分组')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
        Text('可在上方输入名称随时新建分组')
          .fontSize(12)
          .fontColor(this.palette().textTertiary)
      }
      .width('100%')
      .padding({ top: 28, bottom: 28 })
      .backgroundColor(this.palette().cardBg)
      .borderRadius(16)
      .margin({ bottom: 8 })
    } else {
      Column({ space: 0 }) {
        ForEach(this.groups, (group: string, idx: number) => {
          Column({ space: 0 }) {
            if (idx > 0) {
              Divider()
                .strokeWidth(0.5)
                .color(this.palette().divider)
                .margin({ left: 48, right: 14 })
            }

            Column({ space: 8 }) {
              if (this.renamingTarget === group) {
                // In-place inline rename row (replaces display row seamlessly)
                Row({ space: 8 }) {
                  SymbolGlyph($r('sys.symbol.folder'))
                    .fontSize(20)
                    .fontColor([this.palette().primary])
                    .width(22)

                  TextInput({ placeholder: '分组名称', text: this.renameInput })
                    .id('group_inline_rename_input')
                    .layoutWeight(1)
                    .height(38)
                    .fontSize(15)
                    .fontColor(this.palette().textPrimary)
                    .placeholderColor(this.palette().textTertiary)
                    .backgroundColor(this.palette().subtleSurface)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onChange((v: string) => { this.renameInput = v; })
                    .onSubmit(() => { this.handleConfirmRename(); })

                  Button({ type: ButtonType.Circle }) {
                    Stack({ alignContent: Alignment.Center }) {
                      Row()
                        .width(32)
                        .height(32)
                        .borderRadius(16)
                        .backgroundColor(this.palette().primary)
                      SymbolGlyph($r('sys.symbol.checkmark'))
                        .fontSize(15)
                        .fontColor([this.palette().onPrimary])
                    }
                  }
                  .width(42)
                  .height(42)
                  .padding(0)
                  .backgroundColor(Color.Transparent)
                  .accessibilityText('保存分组名')
                  .onClick(() => { this.handleConfirmRename(); })

                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph($r('sys.symbol.xmark'))
                      .fontSize(16)
                      .fontColor([this.palette().textSecondary])
                  }
                  .width(40)
                  .height(40)
                  .padding(0)
                  .backgroundColor(Color.Transparent)
                  .accessibilityText('取消重命名')
                  .onClick(() => {
                    this.renamingTarget = '';
                    this.renameInput = '';
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: 44 })
                .alignItems(VerticalAlign.Center)
              } else {
                Row({ space: 12 }) {
                  SymbolGlyph($r('sys.symbol.folder'))
                    .fontSize(20)
                    .fontColor([this.palette().textPrimary])
                    .width(22)

                  Column({ space: 2 }) {
                    Text(group)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().textPrimary)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Text(`${this.store.getGroupAccountCount(group)} 个账号`)
                      .fontSize(12)
                      .fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Row({ space: 0 }) {
                    Button({ type: ButtonType.Circle }) {
                      SymbolGlyph($r('sys.symbol.square_and_pencil'))
                        .fontSize(17)
                        .fontColor([this.palette().textSecondary])
                    }
                    .width(42)
                    .height(42)
                    .padding(0)
                    .backgroundColor(Color.Transparent)
                    .accessibilityText(`重命名${group}`)
                    .onClick(() => { this.startRename(group); })

                    Button({ type: ButtonType.Circle }) {
                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(17)
                        .fontColor([this.palette().danger])
                    }
                    .width(42)
                    .height(42)
                    .padding(0)
                    .backgroundColor(Color.Transparent)
                    .accessibilityText(`删除${group}`)
                    .onClick(() => {
                      if (this.store.getGroupAccountCount(group) > 0) {
                        this.getUIContext().animateTo({ curve: curves.springMotion() }, () => {
                          this.renamingTarget = '';
                          this.confirmDeleteTarget = this.confirmDeleteTarget === group ? '' : group;
                        });
                      } else {
                        this.handleDeleteGroup(group);
                      }
                    })
                  }
                }
                .width('100%')
                .constraintSize({ minHeight: 44 })
                .alignItems(VerticalAlign.Center)
              }

              if (this.confirmDeleteTarget === group) {
                Row({ space: 8 }) {
                  Text(this.getDeleteHintText(group))
                    .fontSize(12)
                    .fontColor(this.palette().danger)
                    .layoutWeight(1)

                  Button('删除')
                    .height(34)
                    .fontSize(12)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.palette().onDanger)
                    .backgroundColor(this.palette().danger)
                    .borderRadius(10)
                    .padding({ left: 12, right: 12 })
                    .onClick(() => { this.handleDeleteGroup(group); })

                  Button('取消')
                    .height(34)
                    .fontSize(12)
                    .fontColor(this.palette().textSecondary)
                    .backgroundColor(this.palette().subtleSurface)
                    .borderRadius(10)
                    .padding({ left: 10, right: 10 })
                    .onClick(() => { this.confirmDeleteTarget = ''; })
                }
                .width('100%')
                .padding({ left: 10, right: 8, top: 8, bottom: 8 })
                .backgroundColor(this.palette().dangerSoft)
                .borderRadius(12)
              }
            }
            .width('100%')
            .padding({ left: 14, right: 8, top: 10, bottom: 10 })
          }
        }, (g: string) => `${g}-${this.store.getGroupAccountCount(g)}-${this.renamingTarget === g ? 1 : 0}-${this.confirmDeleteTarget === g ? 1 : 0}`)
      }
      .width('100%')
      .backgroundColor(this.palette().cardBg)
      .borderRadius(16)
      .margin({ bottom: 8 })
    }
  }

  build() {
    Column({ space: 12 }) {
      SheetHeader({
        title: '分组管理',
        subtitle: `${this.groups.length} 个分组`,
        onClose: () => { this.onClose(); }
      })

      // Fixed top create bar (always visible while scrolling groups)
      this.GroupEditor()

      Scroll() {
        this.GroupList()
      }
      .align(Alignment.Top)
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: this.safeBottomVp + 12 })
  }
}
