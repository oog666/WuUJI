import { ItemEntity, BoxEntity } from '../common/Types';
import { AppColors, BackupLimits } from '../common/Constants';
import { ThemePalette } from '../common/ThemeCatalog';
import { DateUtil } from '../common/DateUtil';
import { AuditDraft, InventoryChange, auditChanges, auditDrafts, auditSummary,
  effectiveExpiryDate } from '../common/InventoryRules';

@Component
export struct InventoryAuditSheet {
  @StorageProp('themeRev') themeRev: number = 0;
  @StorageProp('safeTopVp') top: number = 0;
  @StorageProp('safeBottomVp') bottom: number = 0;
  @Prop items: ItemEntity[] = [];
  @Prop targets: BoxEntity[] = [];
  @Prop filesDir: string = '';
  @Prop busy: boolean = false;
  @State drafts: AuditDraft[] = [];
  @State index: number = 0;
  @State moving: boolean = false;
  onCancel: () => void = () => {};
  onDetail: (item: ItemEntity) => void = () => {};
  onApply: (changes: InventoryChange[]) => void = () => {};

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    this.drafts = auditDrafts(this.items);
  }

  private quantity(n: number): void {
    const row = this.drafts[this.index];
    row.quantity = Math.max(0, Math.min(BackupLimits.MAX_QUANTITY, n));
    row.checked = true;
    this.drafts = this.drafts.slice();
  }

  private next(present: boolean): void {
    if (present) {
      this.drafts[this.index].loanStatus = 0;
      this.drafts[this.index].targetBoxId = '';
      this.drafts[this.index].checked = true;
    }
    this.moving = false;
    this.index++;
  }

  private location(): string {
    const id = this.drafts[this.index].targetBoxId;
    return this.targets.find((b: BoxEntity) => b.id === id)?.name ?? '移去别盒';
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('换季盘点 · ' + Math.min(this.index + 1, this.items.length) + ' / ' + this.items.length)
          .fontSize(20).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN).layoutWeight(1)
        Button('取消').fontColor(this.colors().TEXT_SUB).backgroundColor(this.colors().CHIP_BG)
          .onClick(() => this.onCancel())
      }
      Progress({ value: this.index, total: Math.max(1, this.items.length) }).color(this.colors().PRIMARY)
      Scroll() {
        Column({ space: 14 }) {
          if (this.index < this.items.length && this.index < this.drafts.length) {
            if (this.items[this.index].stickerPath) {
              Image('file://' + this.filesDir + '/' + this.items[this.index].stickerPath)
                .width('85%').height(210).objectFit(ImageFit.Contain)
            }
            Text(this.items[this.index].name).fontSize(24).fontWeight(FontWeight.Bold).fontColor(this.colors().TEXT_MAIN)
              .maxLines(3).textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
              .gesture(LongPressGesture().onAction(() => this.onDetail(this.items[this.index])))
            Text(effectiveExpiryDate(this.items[this.index]) ?
              '效期 ' + DateUtil.formatDate(effectiveExpiryDate(this.items[this.index])) : '长期有效')
              .fontColor(this.colors().TEXT_SUB)
            Row({ space: 16 }) {
              Button('−1').fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
                .onClick(() => this.quantity((this.drafts[this.index].quantity ?? 0) - 1))
              Text('数量 ' + this.drafts[this.index].quantity).fontColor(this.colors().TEXT_MAIN)
              Button('+1').fontColor(this.colors().PRIMARY_DEEP).backgroundColor(this.colors().PRIMARY_SOFT)
                .onClick(() => this.quantity((this.drafts[this.index].quantity ?? 0) + 1))
            }
            Button('在位 · 下一件').width('100%').backgroundColor(this.colors().PRIMARY).fontColor(this.colors().ON_PRIMARY)
              .onClick(() => this.next(true))
            Row({ space: 8 }) {
              Button('已用完').layoutWeight(1).backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
                .onClick(() => { this.quantity(0); this.next(false); })
              Button(this.location()).layoutWeight(1).backgroundColor(this.colors().CHIP_BG).fontColor(this.colors().TEXT_MAIN)
                .onClick(() => { this.moving = !this.moving; })
            }
            if (this.moving) {
              if (!this.targets.length) {
                Text('暂无其他未锁定收纳盒').fontColor(this.colors().TEXT_SUB)
              }
              ForEach(this.targets, (b: BoxEntity) => {
                Text(b.codeLabel + ' · ' + b.name).width('100%').padding(12).fontColor(this.colors().PRIMARY_DEEP)
                  .maxLines(2).textOverflow({ overflow: TextOverflow.Ellipsis }).wordBreak(WordBreak.BREAK_ALL)
                  .onClick(() => {
                    this.drafts[this.index].targetBoxId = b.id;
                    this.drafts[this.index].checked = true;
                    this.next(false);
                  })
              }, (b: BoxEntity) => b.id + b.name + b.codeLabel + b.updatedAt + '_' + this.themeRev)
            }
          } else {
            Text('本次变更 ' + auditChanges(this.drafts).length + ' 件').fontSize(24).fontColor(this.colors().TEXT_MAIN)
            Text(auditSummary(this.drafts)).fontColor(this.colors().TEXT_SUB)
            Button('应用盘点结果').fontColor(this.colors().ON_PRIMARY).backgroundColor(this.colors().PRIMARY)
              .onClick(() => this.onApply(auditChanges(this.drafts)))
          }
        }.width('100%').padding(16).borderRadius(24).backgroundColor(this.colors().CARD_BG)
      }.layoutWeight(1).align(Alignment.Top)
      Row({ space: 10 }) {
        Button('上一件').enabled(this.index > 0).fontColor(this.colors().TEXT_SUB).backgroundColor(this.colors().CHIP_BG)
          .onClick(() => { this.moving = false; this.index--; })
        if (this.index < this.items.length) {
          Button(this.drafts[this.index]?.checked ? '下一件' : '跳过').fontColor(this.colors().PRIMARY_DEEP)
            .backgroundColor(this.colors().PRIMARY_SOFT).onClick(() => this.next(false))
        }
      }
    }.width('100%').height('100%').padding({ left: 18, right: 18, top: this.top + 14, bottom: this.bottom + 14 })
      .backgroundColor(this.colors().PAGE_BG).hitTestBehavior(HitTestMode.Block).enabled(!this.busy)
  }
}
