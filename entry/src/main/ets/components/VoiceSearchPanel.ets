import { Context } from '@kit.AbilityKit';
import { AppColors } from '../common/Constants';
import { DateUtil } from '../common/DateUtil';
import { Motion } from '../common/Motion';
import { ThemePalette } from '../common/ThemeCatalog';
import { ExpiryLevel, SpaceEntity } from '../common/Types';
import {
  VoiceBoxMatch,
  VoiceCommandEvaluation,
  VoiceIntentKind,
  VoiceInventoryOp,
  VoiceItemMatch,
  VoiceReadHit,
  VoiceReadResult,
  VoiceWritePlan,
  VoiceWriteResolution
} from '../common/VoiceCommandRules';
import {
  VoiceCommandService,
  VoiceExecutionOutcome,
  VoiceUndoSnapshot,
  VoiceWriteOverrides
} from '../services/VoiceCommandService';

/**
 * 内嵌于「搜索」Tab 的端侧语音指令结果与确认面板。
 * - 只读结果卡（找物 / 查效期）：点击直达收纳盒；
 * - 受控写确认卡（放物 / 移物 / 改库存 / 借还）：四态消歧 + 一键确认；
 * - 执行成功卡：支持打开所在盒与真实撤销回滚。
 */
@Component
export struct VoiceSearchPanel {
  @StorageProp('themeRev') themeRev: number = 0;

  @Prop @Watch('onEvaluationChanged') evaluation: VoiceCommandEvaluation | null = null;
  @Prop @Watch('onOutcomePropChanged') outcome: VoiceExecutionOutcome | null = null;

  onOpenBox: (boxId: string) => void = (_boxId: string) => {};
  onDataChanged: (boxId: string) => void = (_boxId: string) => {};
  onExecuted: (outcome: VoiceExecutionOutcome) => void = (_outcome: VoiceExecutionOutcome) => {};
  onDismiss: () => void = () => {};

  @State executing: boolean = false;
  @State errorText: string = '';
  @State selectedBoxId: string = '';
  @State selectedItemId: string = '';
  @State editItemName: string = '';
  @State editQuantity: number = 1;
  @State createNewBox: boolean = false;
  @State newBoxName: string = '';
  @State newBoxSpaceId: string = '';

  private ctx: Context | null = null;
  private alive: boolean = false;

  private colors(): ThemePalette {
    return AppColors.forRevision(this.themeRev);
  }

  aboutToAppear(): void {
    this.alive = true;
    const host: Context | undefined = this.getUIContext().getHostContext();
    this.ctx = host !== undefined ? host : null;
    this.syncWriteDraft(this.evaluation !== null ? this.evaluation.writePlan : null);
  }

  aboutToDisappear(): void {
    this.alive = false;
  }

  private onEvaluationChanged(): void {
    this.errorText = '';
    this.syncWriteDraft(this.evaluation !== null ? this.evaluation.writePlan : null);
  }

  private onOutcomePropChanged(): void {
    this.errorText = '';
  }

  private dismissKeyboard(): void {
    try {
      this.getUIContext().getFocusController().clearFocus();
    } catch {
      // 忽略失焦异常
    }
  }

  private syncWriteDraft(plan: VoiceWritePlan | null): void {
    if (plan === null) {
      this.selectedBoxId = '';
      this.selectedItemId = '';
      this.editItemName = '';
      this.editQuantity = 1;
      this.createNewBox = false;
      this.newBoxName = '';
      this.newBoxSpaceId = '';
      return;
    }
    this.selectedBoxId = plan.selectedBox !== null ? plan.selectedBox.box.id : '';
    this.selectedItemId = plan.selectedItem !== null ? plan.selectedItem.item.id : '';
    this.editItemName = plan.itemName;
    if (plan.resolution === VoiceWriteResolution.CREATE_READY ||
        plan.resolution === VoiceWriteResolution.AMBIGUOUS_BOX ||
        plan.resolution === VoiceWriteResolution.MISSING_BOX) {
      this.editQuantity = Math.max(1, plan.quantity);
    } else if (plan.resolution === VoiceWriteResolution.UPDATE_READY && plan.inventoryOp === VoiceInventoryOp.DELTA) {
      this.editQuantity = Math.max(0, plan.targetQuantity);
    } else {
      this.editQuantity = Math.max(1, plan.quantity);
    }
    this.createNewBox = false;
    this.newBoxName = plan.suggestedNewBoxName;
    this.newBoxSpaceId = plan.availableSpaces.length > 0 ? plan.availableSpaces[0].id : '';
  }

  private showCreateEditors(): boolean {
    const plan: VoiceWritePlan | null = this.evaluation !== null ? this.evaluation.writePlan : null;
    if (plan === null) {
      return false;
    }
    if (plan.resolution === VoiceWriteResolution.CREATE_READY) {
      return true;
    }
    if ((plan.resolution === VoiceWriteResolution.AMBIGUOUS_BOX ||
         plan.resolution === VoiceWriteResolution.MISSING_BOX) &&
        this.selectedItemId.length === 0 && plan.intent === VoiceIntentKind.PLACE_OR_MOVE) {
      return true;
    }
    return false;
  }

  private canConfirmWrite(): boolean {
    const plan: VoiceWritePlan | null = this.evaluation !== null ? this.evaluation.writePlan : null;
    if (plan === null || this.executing) {
      return false;
    }
    if (plan.resolution === VoiceWriteResolution.ALREADY_IN_BOX ||
        plan.resolution === VoiceWriteResolution.NOT_FOUND) {
      return false;
    }
    if (plan.resolution === VoiceWriteResolution.MOVE_READY) {
      return this.selectedItemId.length > 0 && this.selectedBoxId.length > 0;
    }
    if (plan.resolution === VoiceWriteResolution.CREATE_READY) {
      return this.editItemName.trim().length > 0 && this.selectedBoxId.length > 0;
    }
    if (plan.resolution === VoiceWriteResolution.AMBIGUOUS_BOX) {
      return this.selectedBoxId.length > 0 && (this.selectedItemId.length > 0 || this.editItemName.trim().length > 0);
    }
    if (plan.resolution === VoiceWriteResolution.MISSING_BOX) {
      if (this.createNewBox) {
        return this.newBoxName.trim().length > 0 && this.newBoxSpaceId.length > 0 &&
          (this.selectedItemId.length > 0 || this.editItemName.trim().length > 0);
      }
      return this.selectedBoxId.length > 0 && (this.selectedItemId.length > 0 || this.editItemName.trim().length > 0);
    }
    if (plan.resolution === VoiceWriteResolution.AMBIGUOUS_ITEM) {
      if (plan.intent === VoiceIntentKind.PLACE_OR_MOVE) {
        return this.selectedItemId.length > 0 && this.selectedBoxId.length > 0;
      }
      return this.selectedItemId.length > 0;
    }
    if (plan.resolution === VoiceWriteResolution.UPDATE_READY) {
      return this.selectedItemId.length > 0;
    }
    return false;
  }

  private confirmButtonLabel(): string {
    const plan: VoiceWritePlan | null = this.evaluation !== null ? this.evaluation.writePlan : null;
    if (plan === null) {
      return '确认';
    }
    if (this.executing) {
      return '处理中…';
    }
    if (plan.resolution === VoiceWriteResolution.MOVE_READY) {
      return '确认移动';
    }
    if (plan.resolution === VoiceWriteResolution.CREATE_READY) {
      return '确认放入';
    }
    if (plan.resolution === VoiceWriteResolution.MISSING_BOX && this.createNewBox) {
      return this.selectedItemId.length > 0 ? '新建盒并移动' : '新建盒并放入';
    }
    if (plan.intent === VoiceIntentKind.PLACE_OR_MOVE && this.selectedItemId.length > 0) {
      return '确认移动';
    }
    if (plan.intent === VoiceIntentKind.PLACE_OR_MOVE) {
      return '确认放入';
    }
    if (plan.inventoryOp === VoiceInventoryOp.LEND) {
      return '确认借出';
    }
    if (plan.inventoryOp === VoiceInventoryOp.RETURN) {
      return '确认归还';
    }
    if (plan.inventoryOp === VoiceInventoryOp.SET_ZERO) {
      return '确认用完';
    }
    return '确认更新';
  }

  private async confirmWrite(): Promise<void> {
    const plan: VoiceWritePlan | null = this.evaluation !== null ? this.evaluation.writePlan : null;
    if (this.ctx === null || plan === null || !this.canConfirmWrite()) {
      return;
    }
    this.dismissKeyboard();
    this.executing = true;
    this.errorText = '';
    try {
      const overrides: VoiceWriteOverrides = {
        selectedItemId: this.selectedItemId,
        selectedBoxId: this.selectedBoxId,
        itemName: this.editItemName.trim(),
        quantity: this.showCreateEditors() ? this.editQuantity : undefined,
        expiryDate: plan.expiryDate,
        category: plan.category,
        remindDays: plan.remindDays,
        loanTo: plan.loanTo,
        loanDueAt: plan.loanDueAt,
        createNewBox: this.createNewBox,
        newBoxName: this.newBoxName.trim(),
        newBoxSpaceId: this.newBoxSpaceId
      };
      const result: VoiceExecutionOutcome = await VoiceCommandService.executeWritePlan(this.ctx, plan, overrides);
      if (!this.alive) {
        return;
      }
      if (!result.success) {
        this.errorText = result.message;
        return;
      }
      this.onExecuted(result);
      this.onDataChanged(result.boxId);
    } catch {
      if (this.alive) {
        this.errorText = '操作失败，请稍后重试';
      }
    } finally {
      if (this.alive) {
        this.executing = false;
      }
    }
  }

  private async performUndo(): Promise<void> {
    const token: VoiceUndoSnapshot | undefined = this.outcome?.undoToken;
    if (this.ctx === null || token === undefined || this.executing) {
      return;
    }
    this.executing = true;
    this.errorText = '';
    try {
      const result: VoiceExecutionOutcome = await VoiceCommandService.undoAction(this.ctx, token);
      if (!this.alive) {
        return;
      }
      if (!result.success) {
        this.errorText = result.message;
        return;
      }
      this.onExecuted(result);
      this.onDataChanged(result.boxId);
    } catch {
      if (this.alive) {
        this.errorText = '撤销失败，请重试';
      }
    } finally {
      if (this.alive) {
        this.executing = false;
      }
    }
  }

  private expiryBg(level: ExpiryLevel): string {
    const c: ThemePalette = this.colors();
    if (level === ExpiryLevel.EXPIRED) {
      return c.BRICK_SOFT;
    }
    if (level === ExpiryLevel.SOON) {
      return c.AMBER_SOFT;
    }
    return c.GREEN_SOFT;
  }

  private expiryFg(level: ExpiryLevel): string {
    const c: ThemePalette = this.colors();
    if (level === ExpiryLevel.EXPIRED) {
      return c.BRICK;
    }
    if (level === ExpiryLevel.SOON) {
      return c.AMBER;
    }
    return c.GREEN;
  }

  @Builder
  private PanelHeader(label: string) {
    Row({ space: 8 }) {
      Text(label)
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.colors().PRIMARY_DEEP)
        .layoutWeight(1)
      Text('收起')
        .fontSize(12)
        .fontColor(this.colors().TEXT_AUX)
        .padding({ left: 8, right: 4, top: 2, bottom: 2 })
        .flexShrink(0)
        .onClick(() => {
          this.onDismiss();
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
  }

  @Builder
  private ReadResultBlock() {
    Column({ space: 10 }) {
      if (this.evaluation !== null && this.evaluation.readResult !== null) {
        Column({ space: 6 }) {
          Row({ space: 8 }) {
            Text(this.evaluation.readResult.title)
              .fontSize(15)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.colors().TEXT_MAIN)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .wordBreak(WordBreak.BREAK_ALL)
              .layoutWeight(1)
            Text('清除')
              .fontSize(12)
              .fontColor(this.colors().TEXT_SUB)
              .padding({ left: 8, right: 2, top: 2, bottom: 2 })
              .flexShrink(0)
              .onClick(() => {
                this.onDismiss();
              })
          }
          .width('100%')
          Text(this.evaluation.readResult.summary)
            .fontSize(13)
            .lineHeight(19)
            .fontColor(this.colors().TEXT_SUB)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .width('100%')
        }
        .width('100%')
        .padding(14)
        .borderRadius(16)
        .backgroundColor(this.colors().PRIMARY_SOFT)
        .border({ width: 1, color: this.colors().PRIMARY_BORDER })
        .alignItems(HorizontalAlign.Start)

        if (this.evaluation.readResult.hits.length > 0) {
          Column({ space: 8 }) {
            ForEach(this.evaluation.readResult.hits, (hit: VoiceReadHit, idx: number) => {
              Row({ space: 10 }) {
                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(hit.itemName)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.colors().TEXT_MAIN)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .wordBreak(WordBreak.BREAK_ALL)
                      .layoutWeight(1)
                    if (hit.quantity !== 1) {
                      Text(`×${hit.quantity}`)
                        .fontSize(11.5)
                        .fontColor(this.colors().TEXT_SUB)
                        .flexShrink(0)
                    }
                  }
                  .width('100%')
                  Text(`${hit.spaceName} → ${hit.boxName}${hit.boxCode.length > 0 ? ' · ' + hit.boxCode : ''}`)
                    .fontSize(12)
                    .fontColor(this.colors().TEXT_SUB)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .wordBreak(WordBreak.BREAK_ALL)
                    .width('100%')
                  if (hit.loanStatus === 2) {
                    Text(`借出${hit.loanTo.length > 0 ? '给' + hit.loanTo : ''}${hit.loanDueAt > 0 ? ' · ' + DateUtil.formatDate(hit.loanDueAt) + '归还' : ''}`)
                      .fontSize(11.5)
                      .fontColor(this.colors().AMBER)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .wordBreak(WordBreak.BREAK_ALL)
                      .width('100%')
                  } else if (hit.loanStatus === 1) {
                    Text('临时取出')
                      .fontSize(11.5)
                      .fontColor(this.colors().AMBER)
                  }
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Text(hit.daysLabel)
                  .fontSize(11.5)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.expiryFg(hit.expiryLevel))
                  .padding({ left: 8, right: 8, top: 4, bottom: 4 })
                  .borderRadius(10)
                  .backgroundColor(this.expiryBg(hit.expiryLevel))
                  .flexShrink(0)
              }
              .width('100%')
              .padding({ left: 12, right: 12, top: 10, bottom: 10 })
              .borderRadius(16)
              .backgroundColor(this.colors().CARD_BG)
              .border({ width: 1, color: this.colors().CARD_STROKE })
              .hoverEffect(HoverEffect.Highlight)
              .clickEffect(Motion.pressEffect())
              .onClick(() => {
                this.onOpenBox(hit.boxId);
              })
            }, (hit: VoiceReadHit, idx: number): string =>
              `${this.themeRev}_vhit_${idx}_${hit.itemId}_${hit.boxId}_${hit.quantity}_${hit.daysLabel}_${hit.loanStatus}`)
          }
          .width('100%')
        } else if (this.evaluation.readResult.isBoxListing && this.evaluation.readResult.boxId.length > 0) {
          Button('打开该收纳盒')
            .width('100%')
            .height(40)
            .fontSize(13.5)
            .borderRadius(14)
            .backgroundColor(this.colors().INPUT_BG)
            .fontColor(this.colors().TEXT_MAIN)
            .onClick(() => {
              const targetId: string = (this.evaluation?.readResult as VoiceReadResult).boxId;
              this.onOpenBox(targetId);
            })
        }
      }
    }
    .width('100%')
  }

  @Builder
  private WritePlanBlock() {
    Column({ space: 12 }) {
      if (this.evaluation !== null && this.evaluation.writePlan !== null) {
        Row({ space: 8 }) {
          Text(this.evaluation.writePlan.title)
            .fontSize(15.5)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.colors().TEXT_MAIN)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .layoutWeight(1)
          Text('取消')
            .fontSize(12.5)
            .fontColor(this.colors().TEXT_AUX)
            .padding({ left: 8, right: 2, top: 2, bottom: 2 })
            .flexShrink(0)
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')
        Text(this.evaluation.writePlan.description)
          .fontSize(13)
          .lineHeight(19)
          .fontColor(this.colors().TEXT_SUB)
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .wordBreak(WordBreak.BREAK_ALL)
          .width('100%')

        if (this.evaluation.writePlan.resolution === VoiceWriteResolution.AMBIGUOUS_BOX ||
            (this.evaluation.writePlan.resolution === VoiceWriteResolution.MISSING_BOX &&
             !this.createNewBox && this.evaluation.writePlan.candidateBoxes.length > 0)) {
          Column({ space: 6 }) {
            Text(this.evaluation.writePlan.resolution === VoiceWriteResolution.MISSING_BOX
              ? '选择收纳盒'
              : '候选收纳盒')
              .fontSize(12)
              .fontColor(this.colors().TEXT_AUX)
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.evaluation.writePlan.candidateBoxes, (cand: VoiceBoxMatch) => {
                Text(`${cand.space.name} · ${cand.box.name}`)
                  .fontSize(12.5)
                  .fontWeight(this.selectedBoxId === cand.box.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedBoxId === cand.box.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
                  .backgroundColor(this.selectedBoxId === cand.box.id ? this.colors().PRIMARY : this.colors().INPUT_BG)
                  .borderRadius(14)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 6, bottom: 6 })
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(0)
                  .onClick(() => {
                    this.selectedBoxId = cand.box.id;
                    this.createNewBox = false;
                  })
              }, (cand: VoiceBoxMatch): string =>
                `${this.themeRev}_vcb_${cand.box.id}_${cand.box.updatedAt}_${this.selectedBoxId === cand.box.id}`)
            }
            .width('100%')
          }
          .width('100%')
        }

        if (this.evaluation.writePlan.resolution === VoiceWriteResolution.MISSING_BOX) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Toggle({ type: ToggleType.Checkbox, isOn: this.createNewBox })
                .selectedColor(this.colors().PRIMARY)
                .onChange((checked: boolean) => {
                  this.createNewBox = checked;
                })
              Text('顺便新建此收纳盒')
                .fontSize(13.5)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().TEXT_MAIN)
                .layoutWeight(1)
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.createNewBox) {
              TextInput({ text: this.newBoxName, placeholder: '输入新收纳盒名称' })
                .width('100%')
                .height(38)
                .fontSize(13.5)
                .fontColor(this.colors().TEXT_MAIN)
                .backgroundColor(this.colors().INPUT_BG)
                .borderRadius(12)
                .padding({ left: 12, right: 12 })
                .onChange((val: string) => {
                  this.newBoxName = val;
                })

              if (this.evaluation.writePlan.availableSpaces.length > 0) {
                Text('归属收纳处')
                  .fontSize(12)
                  .fontColor(this.colors().TEXT_AUX)
                  .width('100%')
                Flex({ wrap: FlexWrap.Wrap }) {
                  ForEach(this.evaluation.writePlan.availableSpaces, (sp: SpaceEntity) => {
                    Text(sp.name)
                      .fontSize(12.5)
                      .fontColor(this.newBoxSpaceId === sp.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
                      .backgroundColor(this.newBoxSpaceId === sp.id ? this.colors().PRIMARY : this.colors().INPUT_BG)
                      .borderRadius(14)
                      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                      .margin({ right: 6, bottom: 6 })
                      .flexShrink(0)
                      .onClick(() => {
                        this.newBoxSpaceId = sp.id;
                      })
                  }, (sp: SpaceEntity): string =>
                    `${this.themeRev}_vsp_${sp.id}_${sp.name}_${this.newBoxSpaceId === sp.id}`)
                }
                .width('100%')
              } else {
                Text('请先新建收纳处')
                  .fontSize(12)
                  .fontColor(this.colors().BRICK)
                  .width('100%')
              }
            }
          }
          .width('100%')
          .padding(10)
          .borderRadius(12)
          .backgroundColor(this.colors().SURFACE_SOFT)
        }

        if (this.evaluation.writePlan.resolution === VoiceWriteResolution.AMBIGUOUS_ITEM &&
            this.evaluation.writePlan.candidateItems.length > 0) {
          Column({ space: 6 }) {
            Text('候选物品')
              .fontSize(12)
              .fontColor(this.colors().TEXT_AUX)
              .width('100%')
            Flex({ wrap: FlexWrap.Wrap }) {
              ForEach(this.evaluation.writePlan.candidateItems, (cand: VoiceItemMatch) => {
                Text(`${cand.item.name}（${cand.box.name}）`)
                  .fontSize(12.5)
                  .fontColor(this.selectedItemId === cand.item.id ? this.colors().ON_PRIMARY : this.colors().TEXT_MAIN)
                  .backgroundColor(this.selectedItemId === cand.item.id ? this.colors().PRIMARY : this.colors().INPUT_BG)
                  .borderRadius(14)
                  .padding({ left: 12, right: 12, top: 7, bottom: 7 })
                  .margin({ right: 6, bottom: 6 })
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .flexShrink(0)
                  .onClick(() => {
                    this.selectedItemId = cand.item.id;
                    this.editItemName = cand.item.name;
                  })
              }, (cand: VoiceItemMatch): string =>
                `${this.themeRev}_vci_${cand.item.id}_${cand.item.updatedAt}_${this.selectedItemId === cand.item.id}`)
            }
            .width('100%')
          }
          .width('100%')
        }

        if (this.showCreateEditors()) {
          Column({ space: 8 }) {
            Row({ space: 8 }) {
              Text('物品名称')
                .fontSize(12.5)
                .fontColor(this.colors().TEXT_SUB)
                .flexShrink(0)
              TextInput({ text: this.editItemName, placeholder: '请输入物品名称' })
                .layoutWeight(1)
                .height(38)
                .fontSize(13.5)
                .fontColor(this.colors().TEXT_MAIN)
                .backgroundColor(this.colors().INPUT_BG)
                .borderRadius(12)
                .padding({ left: 10, right: 10 })
                .onChange((val: string) => {
                  this.editItemName = val;
                })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            Row({ space: 8 }) {
              Text('放入数量')
                .fontSize(12.5)
                .fontColor(this.colors().TEXT_SUB)
                .layoutWeight(1)
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.minus'))
                  .fontSize(14)
                  .fontColor([this.colors().TEXT_MAIN])
              }
              .width(34)
              .height(34)
              .borderRadius(10)
              .backgroundColor(this.colors().INPUT_BG)
              .flexShrink(0)
              .onClick(() => {
                if (this.editQuantity > 1) {
                  this.editQuantity--;
                }
              })
              Text(`${this.editQuantity}`)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.colors().TEXT_MAIN)
                .width(36)
                .textAlign(TextAlign.Center)
                .flexShrink(0)
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph($r('sys.symbol.plus'))
                  .fontSize(14)
                  .fontColor([this.colors().TEXT_MAIN])
              }
              .width(34)
              .height(34)
              .borderRadius(10)
              .backgroundColor(this.colors().INPUT_BG)
              .flexShrink(0)
              .onClick(() => {
                if (this.editQuantity < 9999) {
                  this.editQuantity++;
                }
              })
            }
            .width('100%')
            .alignItems(VerticalAlign.Center)

            if (this.evaluation.writePlan.expiryDate > 0) {
              Row({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.clock'))
                  .fontSize(14)
                  .fontColor([this.colors().AMBER])
                Text(`有效期：${DateUtil.formatDate(this.evaluation.writePlan.expiryDate)}`)
                  .fontSize(12.5)
                  .fontColor(this.colors().AMBER)
                  .layoutWeight(1)
              }
              .width('100%')
            }
          }
          .width('100%')
        }

        if (this.evaluation.writePlan.resolution !== VoiceWriteResolution.ALREADY_IN_BOX &&
            this.evaluation.writePlan.resolution !== VoiceWriteResolution.NOT_FOUND) {
          Button(this.confirmButtonLabel())
            .width('100%')
            .height(44)
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .borderRadius(14)
            .backgroundColor(this.canConfirmWrite() ? this.colors().PRIMARY : this.colors().CHIP_BG)
            .fontColor(this.canConfirmWrite() ? this.colors().ON_PRIMARY : this.colors().TEXT_AUX)
            .enabled(this.canConfirmWrite())
            .onClick(() => {
              this.confirmWrite();
            })
        }
      }
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .backgroundColor(this.colors().CARD_BG)
    .border({ width: 1, color: this.colors().PRIMARY_BORDER })
  }

  @Builder
  private OutcomeBlock() {
    Column({ space: 12 }) {
      if (this.outcome !== null) {
        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle_fill'))
            .fontSize(20)
            .fontColor([this.colors().GREEN])
            .flexShrink(0)
          Text(this.outcome.message)
            .fontSize(14)
            .lineHeight(20)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.colors().TEXT_MAIN)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .layoutWeight(1)
          Text('关闭')
            .fontSize(12)
            .fontColor(this.colors().TEXT_SUB)
            .flexShrink(0)
            .onClick(() => {
              this.onDismiss();
            })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)

        Row({ space: 10 }) {
          if (this.outcome.boxId.length > 0) {
            Button('打开所在盒')
              .layoutWeight(1)
              .height(40)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .borderRadius(12)
              .backgroundColor(this.colors().PRIMARY)
              .fontColor(this.colors().ON_PRIMARY)
              .onClick(() => {
                const targetBoxId: string = this.outcome !== null ? this.outcome.boxId : '';
                if (targetBoxId.length > 0) {
                  this.onOpenBox(targetBoxId);
                }
              })
          }
          if (this.outcome.undoToken !== undefined) {
            Button(this.executing ? '撤销中…' : '撤销')
              .height(40)
              .fontSize(13.5)
              .fontWeight(FontWeight.Medium)
              .padding({ left: 18, right: 18 })
              .borderRadius(12)
              .backgroundColor(this.colors().CARD_BG)
              .fontColor(this.colors().TEXT_SUB)
              .flexShrink(0)
              .enabled(!this.executing)
              .onClick(() => {
                this.performUndo();
              })
          }
        }
        .width('100%')
      }
    }
    .width('100%')
    .padding(14)
    .borderRadius(16)
    .backgroundColor(this.colors().GREEN_SOFT)
    .border({ width: 1, color: this.colors().SUCCESS_BORDER })
  }

  build() {
    Column({ space: 10 }) {
      if (this.themeRev < 0) {
        Blank().width(0).height(0)
      }
      if (this.errorText.length > 0) {
        Row({ space: 6 }) {
          SymbolGlyph($r('sys.symbol.exclamationmark_circle'))
            .fontSize(15)
            .fontColor([this.colors().BRICK])
            .flexShrink(0)
          Text(this.errorText)
            .fontSize(12.5)
            .lineHeight(18)
            .fontColor(this.colors().BRICK)
            .maxLines(3)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .wordBreak(WordBreak.BREAK_ALL)
            .layoutWeight(1)
        }
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .borderRadius(12)
        .backgroundColor(this.colors().BRICK_SOFT)
      }

      if (this.outcome !== null) {
        this.OutcomeBlock()
      } else if (this.evaluation !== null && this.evaluation.readResult !== null) {
        this.ReadResultBlock()
      } else if (this.evaluation !== null && this.evaluation.writePlan !== null) {
        this.WritePlanBlock()
      }
    }
    .width('100%')
  }
}
