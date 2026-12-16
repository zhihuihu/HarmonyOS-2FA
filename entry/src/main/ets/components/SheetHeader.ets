import { getThemePalette, ThemePalette } from '../theme/AppTheme';

export function contentSheetOptions(
  backgroundColor: ResourceColor,
  height: SheetSize = SheetSize.FIT_CONTENT,
  onDisappear?: () => void
): SheetOptions {
  return {
    height,
    showClose: false,
    dragBar: false,
    backgroundColor,
    onDisappear
  };
}

@Component
export struct SheetHeader {
  @StorageLink('isDarkMode') isDarkMode: boolean = false;
  @Prop title: string = '';
  @Prop subtitle: string = '';

  onClose: () => void = () => {};

  private palette(): ThemePalette {
    return getThemePalette(this.isDarkMode);
  }

  build() {
    Row({ space: 12 }) {
      Column({ space: 4 }) {
        Text(this.title)
          .fontSize(20)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        if (this.subtitle.length > 0) {
          Text(this.subtitle)
            .fontSize(13)
            .fontColor(this.palette().textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Button({ type: ButtonType.Circle }) {
        Stack({ alignContent: Alignment.Center }) {
          Row()
            .width(32)
            .height(32)
            .borderRadius(16)
            .backgroundColor(this.palette().subtleSurface)
          SymbolGlyph($r('sys.symbol.xmark'))
            .fontSize(15)
            .fontColor([this.palette().textSecondary])
        }
      }
      .width(48)
      .height(48)
      .padding(0)
      .backgroundColor(Color.Transparent)
      .accessibilityText('关闭' + this.title)
      .onClick(() => { this.onClose(); })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }
}
