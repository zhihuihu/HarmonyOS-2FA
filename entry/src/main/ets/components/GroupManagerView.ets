import { DEFAULT_GROUP_NAME, VaultStore } from '../services/VaultStore';
import { getThemePalette, ThemePalette, triggerSoftHaptic } from '../theme/AppTheme';
import { SheetHeader } from './SheetHeader';

const QUICK_GROUP_PRESETS: string[] = ['工作', '个人', '开发', '金融', '游戏'];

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

  private getAvailablePresets(): string[] {
    const out: string[] = [];
    for (let i = 0; i < QUICK_GROUP_PRESETS.length; i++) {
      if (this.groups.indexOf(QUICK_GROUP_PRESETS[i]) < 0) {
        out.push(QUICK_GROUP_PRESETS[i]);
      }
    }
    return out;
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
      this.toast(`已创建分组「${cleaned}」`);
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
    const ok = await this.store.renameGroup(this.renamingTarget, next);
    if (ok) {
      triggerSoftHaptic();
      this.renamingTarget = '';
      this.renameInput = '';
      this.syncGroups();
      this.toast(`已重命名为「${next}」`);
    } else {
      this.toast('重命名失败，请检查名称是否重复');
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
      this.toast(`已删除「${groupName}」，账号已移回默认分组`);
    }
  }

  @Builder
  GroupEditor() {
    Column({ space: 14 }) {
      // Unified Pill Create Group Input Bar
      Row({ space: 8 }) {
        TextInput({ placeholder: '输入新分组名称...', text: this.newGroupInput })
          .layoutWeight(1)
          .height(44)
          .fontSize(14)
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textTertiary)
          .backgroundColor(Color.Transparent)
          .padding({ left: 4, right: 4 })
          .onChange((v: string) => { this.newGroupInput = v; })
          .onSubmit(() => { this.handleCreateGroup(this.newGroupInput); })

        Button('新建')
          .height(44)
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
          .backgroundColor(this.palette().primary)
          .borderRadius(17)
          .padding({ left: 16, right: 16 })
          .onClick(() => { this.handleCreateGroup(this.newGroupInput); })
      }
      .width('100%')
      .padding({ left: 12, right: 6, top: 5, bottom: 5 })
      .backgroundColor(this.palette().cardBg)
      .borderRadius(22)
      .border({ width: 0.5, color: this.palette().cardBorder })

      // Conditional 1-Tap Quick Preset Group Suggestions (Zero empty gap when all added!)
      if (this.getAvailablePresets().length > 0) {
        Column({ space: 6 }) {
          Text('快速添加')
            .fontSize(12)
            .fontColor(this.palette().textSecondary)
            .padding({ left: 4 })
            .width('100%')

          Scroll() {
            Row({ space: 8 }) {
              ForEach(this.getAvailablePresets(), (preset: string) => {
                Text(`+ ${preset}`)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().primary)
                  .backgroundColor(this.palette().cardBg)
                  .border({ width: 0.5, color: this.palette().cardBorder })
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .borderRadius(15)
                  .onClick(() => { this.handleCreateGroup(preset); })
              }, (preset: string) => preset)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .align(Alignment.Start)
          .width('100%')
        }
        .width('100%')
      }
    }
    .width('100%')
  }

  @Builder
  GroupList() {
    Column({ space: 0 }) {
      ForEach(this.groups, (group: string, idx: number) => {
        Column({ space: 0 }) {
          if (idx > 0) {
            Divider()
              .color(this.palette().divider)
              .margin({ left: 56, right: 14 })
          }

          Column({ space: 10 }) {
            Row({ space: 12 }) {
              Stack({ alignContent: Alignment.Center }) {
                Row()
                  .width(34)
                  .height(34)
                  .borderRadius(10)
                  .backgroundColor(
                    group === DEFAULT_GROUP_NAME ? this.palette().subtleSurface : this.palette().primarySoft
                  )
                SymbolGlyph($r('sys.symbol.folder'))
                  .fontSize(17)
                  .fontColor([
                    group === DEFAULT_GROUP_NAME ? this.palette().textSecondary : this.palette().primary
                  ])
              }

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

              if (group !== DEFAULT_GROUP_NAME) {
                Row({ space: 0 }) {
                  Button({ type: ButtonType.Circle }) {
                    Stack({ alignContent: Alignment.Center }) {
                      Row()
                        .width(34)
                        .height(34)
                        .borderRadius(17)
                        .backgroundColor(this.palette().primarySoft)
                      SymbolGlyph($r('sys.symbol.square_and_pencil'))
                        .fontSize(15)
                        .fontColor([this.palette().primary])
                    }
                  }
                  .width(44)
                  .height(44)
                  .padding(0)
                  .backgroundColor(Color.Transparent)
                  .accessibilityText(`重命名${group}`)
                  .onClick(() => {
                    triggerSoftHaptic();
                    this.confirmDeleteTarget = '';
                    if (this.renamingTarget === group) {
                      this.renamingTarget = '';
                    } else {
                      this.renamingTarget = group;
                      this.renameInput = group;
                    }
                  })

                  Button({ type: ButtonType.Circle }) {
                    Stack({ alignContent: Alignment.Center }) {
                      Row()
                        .width(34)
                        .height(34)
                        .borderRadius(17)
                        .backgroundColor(this.palette().dangerSoft)
                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(15)
                        .fontColor([this.palette().danger])
                    }
                  }
                  .width(44)
                  .height(44)
                  .padding(0)
                  .backgroundColor(Color.Transparent)
                  .accessibilityText(`删除${group}`)
                  .onClick(() => {
                    if (this.store.getGroupAccountCount(group) > 0) {
                      triggerSoftHaptic();
                      this.renamingTarget = '';
                      this.confirmDeleteTarget = this.confirmDeleteTarget === group ? '' : group;
                    } else {
                      this.handleDeleteGroup(group);
                    }
                  })
                }
              } else {
                Text('系统默认')
                  .fontSize(12)
                  .fontColor(this.palette().textTertiary)
                  .padding({ left: 8, right: 8, top: 3, bottom: 3 })
                  .backgroundColor(this.palette().subtleSurface)
                  .borderRadius(8)
              }
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.renamingTarget === group) {
              Row({ space: 8 }) {
                TextInput({ placeholder: '输入新分组名称', text: this.renameInput })
                  .layoutWeight(1)
                  .height(44)
                  .fontSize(14)
                  .fontColor(this.palette().textPrimary)
                  .placeholderColor(this.palette().textTertiary)
                  .backgroundColor(this.palette().subtleSurface)
                  .borderRadius(10)
                  .padding({ left: 10, right: 10 })
                  .onChange((v: string) => { this.renameInput = v; })
                  .onSubmit(() => { this.handleConfirmRename(); })

                Button('保存')
                  .height(44)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().onPrimary)
                  .backgroundColor(this.palette().primary)
                  .borderRadius(10)
                  .padding({ left: 14, right: 14 })
                  .onClick(() => { this.handleConfirmRename(); })

                Button('取消')
                  .height(44)
                  .fontSize(13)
                  .fontColor(this.palette().textSecondary)
                  .backgroundColor(this.palette().subtleSurface)
                  .borderRadius(10)
                  .padding({ left: 12, right: 12 })
                  .onClick(() => { this.renamingTarget = ''; })
              }
              .width('100%')
            }

            if (this.confirmDeleteTarget === group) {
              Row({ space: 8 }) {
                Text(`删除后 ${this.store.getGroupAccountCount(group)} 个账号将移回默认分组`)
                  .fontSize(12)
                  .fontColor(this.palette().danger)
                  .layoutWeight(1)

                Button('确认删除')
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
          .padding({ left: 14, right: 10, top: 10, bottom: 10 })
        }
      }, (g: string) => `${g}-${this.store.getGroupAccountCount(g)}-${this.renamingTarget === g ? 1 : 0}-${this.confirmDeleteTarget === g ? 1 : 0}`)
    }
    .width('100%')
    .backgroundColor(this.palette().cardBg)
    .borderRadius(18)
    .border({ width: 0.5, color: this.palette().cardBorder })
    .margin({ bottom: 8 })
  }

  build() {
    Column({ space: 14 }) {
      SheetHeader({
        title: '分组管理',
        subtitle: `${this.groups.length} 个分组`,
        onClose: () => { this.onClose(); }
      })

      Scroll() {
        Column({ space: 14 }) {
          this.GroupEditor()
          this.GroupList()
        }
        .width('100%')
      }
      .align(Alignment.Top)
      .scrollBar(BarState.Auto)
      .layoutWeight(1)
      .width('100%')
    }
    .width('100%')
    .height('100%')
    .padding({ left: 16, right: 16, top: 14, bottom: this.safeBottomVp + 12 })
  }
}
