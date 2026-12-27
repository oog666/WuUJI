import { ThemePalette } from '../common/ThemeCatalog';
import { ExpiryLevel } from '../common/Types';
import { AppColors } from '../common/Constants';

@Component
export struct ExpiryBadge {
  @StorageProp('themeRev') themeRev: number = 0;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  @Prop level: number = ExpiryLevel.NONE;
  @Prop labelText: string = '';

  private bg(): string {
    if (this.level === ExpiryLevel.EXPIRED) {
      return this.colors().BRICK_SOFT;
    }
    if (this.level === ExpiryLevel.SOON) {
      return this.colors().AMBER_SOFT;
    }
    if (this.level === ExpiryLevel.SAFE) {
      return this.colors().GREEN_SOFT;
    }
    return this.colors().CHIP_BG;
  }

  private fg(): string {
    if (this.level === ExpiryLevel.EXPIRED) {
      return this.colors().BRICK;
    }
    if (this.level === ExpiryLevel.SOON) {
      return this.colors().AMBER;
    }
    if (this.level === ExpiryLevel.SAFE) {
      return this.colors().GREEN;
    }
    return this.colors().TEXT_AUX;
  }

  private text(): string {
    if (this.labelText.length > 0) {
      return this.labelText;
    }
    if (this.level === ExpiryLevel.EXPIRED) {
      return '已过期';
    }
    if (this.level === ExpiryLevel.SOON) {
      return '临期';
    }
    if (this.level === ExpiryLevel.SAFE) {
      return '安心';
    }
    return '长期';
  }

  build() {
    Text(this.themeRev < 0 ? '' : this.text())
      .fontSize(11)
      .fontColor(this.fg())
      .backgroundColor(this.bg())
      .borderRadius(999)
      .padding({ left: 8, right: 8, top: 3, bottom: 3 })
      .maxLines(1)
  }
}
