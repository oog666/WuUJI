import { Context } from '@kit.AbilityKit';
import { EntityType, textProcessing } from '@kit.NaturalLanguageKit';
import { BackupLimits } from '../common/Constants';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { DateUtil } from '../common/DateUtil';
import { IdUtil } from '../common/IdUtil';
import { InventoryChange } from '../common/InventoryRules';
import { isBoxEffectivelyLocked, isSpaceLocked } from '../common/PrivacyLockRules';
import { BoxEntity, CategoryEntity, ItemEntity, MoveOutcome, SpaceEntity } from '../common/Types';
import {
  evaluateVoiceCommand,
  filterPublicVoiceSnapshot,
  parseRelativeDateFromText,
  parseVoiceCommand,
  ParsedVoiceCommand,
  VoiceCommandEvaluation,
  VoiceIntentKind,
  VoiceInventoryOp,
  VoicePublicSnapshot,
  VoiceWritePlan,
  VoiceWriteResolution
} from '../common/VoiceCommandRules';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { ExpirySyncCoordinator } from './ExpirySyncCoordinator';

export interface VoiceWriteOverrides {
  selectedItemId?: string;
  selectedBoxId?: string;
  itemName?: string;
  quantity?: number;
  expiryDate?: number;
  category?: string;
  remindDays?: number;
  loanTo?: string;
  loanDueAt?: number;
  createNewBox?: boolean;
  newBoxName?: string;
  newBoxSpaceId?: string;
}

export interface VoiceUndoSnapshot {
  actionCode: string;
  itemId: string;
  itemName: string;
  boxId: string;
  fromBoxId: string;
  createdBoxId: string;
  prevQuantity: number;
  prevLoanStatus: number;
  prevLoanTo: string;
  prevLoanDueAt: number;
}

export interface VoiceExecutionOutcome {
  success: boolean;
  code: string;
  message: string;
  speakText: string;
  itemId: string;
  boxId: string;
  createdBoxId: string;
  undoSupported: boolean;
  undoToken?: VoiceUndoSnapshot;
}

interface NlpDateTimePayload {
  timestamp?: number;
  beginTime?: number;
  startTime?: number;
  date?: string;
  value?: string;
}

const DEFAULT_BOX_COLOR: string = '#5E8A6E';

/**
 * 端侧离线语音指令编排服务：
 * - 可选调用 NaturalLanguageKit 离线提取 DATETIME 实体，失败静默回退规则解析。
 * - 读取仓储时强制经 filterPublicVoiceSnapshot 双级私密锁过滤。
 * - 写入前二次校验源盒、目标盒与目标空间均未上锁，成功后同步刷新 DataChangeSignal 与 ExpirySyncCoordinator。
 */
export class VoiceCommandService {
  static isNlpSupported(): boolean {
    try {
      return canIUse('SystemCapability.AI.NaturalLanguage.TextProcessing');
    } catch {
      return false;
    }
  }

  static async extractDateWithNlp(rawText: string, nowMs: number): Promise<number> {
    const clean: string = rawText.trim();
    if (clean.length === 0 || !VoiceCommandService.isNlpSupported()) {
      return 0;
    }
    try {
      const entities: Array<textProcessing.Entity> = await textProcessing.getEntity(clean, {
        entityTypes: [EntityType.DATETIME],
        timestamp: Math.floor(nowMs)
      });
      for (let i = 0; i < entities.length; i++) {
        const entity: textProcessing.Entity = entities[i];
        const parsedTs: number = VoiceCommandService.parseEntityTimestamp(entity);
        if (parsedTs > 0) {
          return DateUtil.startOfDay(parsedTs);
        }
      }
      return 0;
    } catch {
      return 0;
    } finally {
      try {
        await textProcessing.release();
      } catch {
        // 忽略释放异常
      }
    }
  }

  static async evaluateText(
    ctx: Context,
    rawText: string,
    nowMs: number = Date.now()
  ): Promise<VoiceCommandEvaluation> {
    const ruleDateMs: number = parseRelativeDateFromText(rawText, nowMs);
    let nlpDateMs: number = 0;
    if (ruleDateMs === 0 && VoiceCommandService.hasDateTimeHint(rawText)) {
      nlpDateMs = await VoiceCommandService.extractDateWithNlp(rawText, nowMs);
    }
    const parsed: ParsedVoiceCommand = parseVoiceCommand(rawText, nowMs, nlpDateMs);
    const snapshot: VoicePublicSnapshot = await VoiceCommandService.loadPublicSnapshot(ctx);
    return evaluateVoiceCommand(parsed, snapshot, nowMs);
  }

  private static hasDateTimeHint(rawText: string): boolean {
    if (/(在哪|哪里|哪儿|什么地方|有什么|有哪些|有没有)/.test(rawText)) {
      return false;
    }
    return /[今明后昨周星期月年日号天末底前下]/.test(rawText);
  }

  static async loadPublicSnapshot(ctx: Context): Promise<VoicePublicSnapshot> {
    const spaces: Array<SpaceEntity> = await SpotBoxRepository.listSpaces(ctx);
    const boxes: Array<BoxEntity> = await SpotBoxRepository.allBoxes(ctx);
    const items: Array<ItemEntity> = await SpotBoxRepository.allItems(ctx);
    const categories: Array<CategoryEntity> = await SpotBoxRepository.listCategories(ctx);
    return filterPublicVoiceSnapshot(spaces, boxes, items, categories);
  }

  /** 提取公开收纳处/盒/物品名称作为端侧离线识别热词（严禁含私密项）。 */
  static async collectPublicHotwords(ctx: Context): Promise<Array<string>> {
    try {
      const snapshot: VoicePublicSnapshot = await VoiceCommandService.loadPublicSnapshot(ctx);
      const words: Array<string> = [];
      for (let i = 0; i < snapshot.items.length; i++) {
        words.push(snapshot.items[i].name);
      }
      for (let i = 0; i < snapshot.boxes.length; i++) {
        words.push(snapshot.boxes[i].name);
      }
      for (let i = 0; i < snapshot.spaces.length; i++) {
        words.push(snapshot.spaces[i].name);
      }
      return words;
    } catch {
      return [];
    }
  }

  static async executeWritePlan(
    ctx: Context,
    plan: VoiceWritePlan,
    overrides?: VoiceWriteOverrides
  ): Promise<VoiceExecutionOutcome> {
    const spaces: Array<SpaceEntity> = await SpotBoxRepository.listSpaces(ctx);
    const boxes: Array<BoxEntity> = await SpotBoxRepository.allBoxes(ctx);
    const items: Array<ItemEntity> = await SpotBoxRepository.allItems(ctx);
    const spaceMap: Map<string, SpaceEntity> = new Map<string, SpaceEntity>();
    const boxMap: Map<string, BoxEntity> = new Map<string, BoxEntity>();
    const itemMap: Map<string, ItemEntity> = new Map<string, ItemEntity>();
    for (let i = 0; i < spaces.length; i++) {
      spaceMap.set(spaces[i].id, spaces[i]);
    }
    for (let i = 0; i < boxes.length; i++) {
      boxMap.set(boxes[i].id, boxes[i]);
    }
    for (let i = 0; i < items.length; i++) {
      itemMap.set(items[i].id, items[i]);
    }

    const createNewBox: boolean = overrides?.createNewBox === true;
    const selectedItemId: string = overrides?.selectedItemId !== undefined
      ? overrides.selectedItemId
      : (plan.selectedItem !== null ? plan.selectedItem.item.id : '');
    const selectedBoxId: string = overrides?.selectedBoxId !== undefined
      ? overrides.selectedBoxId
      : (plan.selectedBox !== null ? plan.selectedBox.box.id : '');

    // 1. 解析并二次校验目标盒/新建盒（仅允许公开空间与公开盒）
    let targetBoxId: string = selectedBoxId;
    let createdBoxId: string = '';

    const needsTargetBox: boolean =
      plan.resolution === VoiceWriteResolution.MOVE_READY ||
      plan.resolution === VoiceWriteResolution.CREATE_READY ||
      plan.resolution === VoiceWriteResolution.AMBIGUOUS_BOX ||
      plan.resolution === VoiceWriteResolution.MISSING_BOX ||
      (plan.resolution === VoiceWriteResolution.AMBIGUOUS_ITEM && plan.intent === VoiceIntentKind.PLACE_OR_MOVE);

    if (needsTargetBox) {
      if (createNewBox) {
        const newName: string = (overrides?.newBoxName !== undefined ? overrides.newBoxName : plan.suggestedNewBoxName).trim();
        const newSpaceId: string = overrides?.newBoxSpaceId !== undefined ? overrides.newBoxSpaceId : '';
        const targetSpace: SpaceEntity | undefined = spaceMap.get(newSpaceId);
        if (newName.length === 0 || targetSpace === undefined) {
          return VoiceCommandService.fail('invalid_new_box', '请先选择收纳处并填写新收纳盒名称');
        }
        if (isSpaceLocked(targetSpace)) {
          return VoiceCommandService.fail('locked_space', '目标收纳处已锁定，无法通过语音创建收纳盒');
        }
        const now: number = Date.now();
        const newBox: BoxEntity = {
          id: IdUtil.uuid(),
          spaceId: targetSpace.id,
          name: newName.substring(0, 64),
          codeLabel: '',
          colorTag: targetSpace.accentColor.length > 0 ? targetSpace.accentColor : DEFAULT_BOX_COLOR,
          locationNote: '',
          nfcUid: '',
          nfcBoundAt: 0,
          isLocked: 0,
          sortOrder: 0,
          createdAt: now,
          updatedAt: now
        };
        await SpotBoxRepository.insertBox(ctx, newBox);
        DataChangeSignal.markBoxSaved();
        boxMap.set(newBox.id, newBox);
        targetBoxId = newBox.id;
        createdBoxId = newBox.id;
      } else {
        const targetBox: BoxEntity | undefined = boxMap.get(targetBoxId);
        if (targetBox === undefined) {
          return VoiceCommandService.fail('missing_box', '未找到目标收纳盒，请重新选择');
        }
        if (isBoxEffectivelyLocked(targetBox, spaces)) {
          return VoiceCommandService.fail('locked_box', '目标位置已锁定，无法通过语音写入');
        }
      }
    }

    // 2. 分派具体写操作
    try {
      if (selectedItemId.length > 0 && needsTargetBox) {
        const item: ItemEntity | undefined = itemMap.get(selectedItemId);
        if (item === undefined) {
          return VoiceCommandService.fail('missing_item', '物品不存在或已被删除');
        }
        const sourceBox: BoxEntity | undefined = boxMap.get(item.boxId);
        if (sourceBox === undefined || isBoxEffectivelyLocked(sourceBox, spaces)) {
          return VoiceCommandService.fail('locked_source', '原收纳位置已锁定，无法通过语音移动');
        }
        if (item.boxId === targetBoxId) {
          return VoiceCommandService.fail('same_box', '该物品已在目标收纳盒中');
        }
        const moveOutcome: MoveOutcome = await SpotBoxRepository.moveItemToBox(
          ctx,
          item.id,
          targetBoxId,
          true,
          item.boxId
        );
        if (!moveOutcome.success) {
          return VoiceCommandService.fail(moveOutcome.code, moveOutcome.message);
        }
        DataChangeSignal.markItemMoved(item.boxId, targetBoxId);
        await ExpirySyncCoordinator.syncAll(ctx);
        const destBox: BoxEntity | undefined = boxMap.get(targetBoxId);
        const destName: string = destBox !== undefined ? destBox.name : '目标收纳盒';
        return {
          success: true,
          code: 'moved',
          message: `已将「${item.name}」移到「${destName}」`,
          speakText: `已把${item.name}移到${destName}`,
          itemId: item.id,
          boxId: targetBoxId,
          createdBoxId: createdBoxId,
          undoSupported: true,
          undoToken: {
            actionCode: 'moved',
            itemId: item.id,
            itemName: item.name,
            boxId: targetBoxId,
            fromBoxId: item.boxId,
            createdBoxId: createdBoxId,
            prevQuantity: item.quantity,
            prevLoanStatus: item.loanStatus ?? 0,
            prevLoanTo: item.loanTo ?? '',
            prevLoanDueAt: item.loanDueAt ?? 0
          }
        };
      }

      if (needsTargetBox) {
        const itemName: string = (overrides?.itemName !== undefined ? overrides.itemName : plan.itemName).trim();
        if (itemName.length === 0) {
          return VoiceCommandService.fail('invalid_item', '物品名称不能为空');
        }
        const rawQty: number = overrides?.quantity !== undefined ? overrides.quantity : plan.quantity;
        const qty: number = Math.max(1, Math.min(BackupLimits.MAX_QUANTITY, Math.floor(rawQty)));
        const expiryDate: number = overrides?.expiryDate !== undefined ? overrides.expiryDate : plan.expiryDate;
        const category: string = (overrides?.category !== undefined ? overrides.category : plan.category).trim() || '其他';
        const remindDays: number = overrides?.remindDays !== undefined && overrides.remindDays > 0
          ? overrides.remindDays
          : (plan.remindDays > 0 ? plan.remindDays : 30);
        const now: number = Date.now();
        const entity: ItemEntity = {
          id: IdUtil.uuid(),
          boxId: targetBoxId,
          name: itemName.substring(0, 80),
          category: category,
          quantity: qty,
          stickerPath: '',
          isFallbackSticker: 1,
          minQuantity: 0,
          loanStatus: 0,
          loanTo: '',
          loanDueAt: 0,
          expiryDate: expiryDate > 0 ? DateUtil.startOfDay(expiryDate) : 0,
          remindDays: remindDays,
          note: '',
          sortOrder: 0,
          createdAt: now,
          updatedAt: now
        };
        await SpotBoxRepository.insertItem(ctx, entity);
        DataChangeSignal.markItemSaved(targetBoxId, entity.id);
        await ExpirySyncCoordinator.syncAll(ctx);
        const destBox: BoxEntity | undefined = boxMap.get(targetBoxId);
        const destName: string = destBox !== undefined ? destBox.name : '目标收纳盒';
        return {
          success: true,
          code: 'created',
          message: `已将「${entity.name}」×${qty} 放入「${destName}」`,
          speakText: `已把${qty}件${entity.name}放入${destName}`,
          itemId: entity.id,
          boxId: targetBoxId,
          createdBoxId: createdBoxId,
          undoSupported: true,
          undoToken: {
            actionCode: 'created',
            itemId: entity.id,
            itemName: entity.name,
            boxId: targetBoxId,
            fromBoxId: '',
            createdBoxId: createdBoxId,
            prevQuantity: 0,
            prevLoanStatus: 0,
            prevLoanTo: '',
            prevLoanDueAt: 0
          }
        };
      }

      if (plan.resolution === VoiceWriteResolution.UPDATE_READY ||
          plan.resolution === VoiceWriteResolution.AMBIGUOUS_ITEM) {
        const item: ItemEntity | undefined = itemMap.get(selectedItemId);
        if (item === undefined) {
          return VoiceCommandService.fail('missing_item', '物品不存在或已被删除');
        }
        const sourceBox: BoxEntity | undefined = boxMap.get(item.boxId);
        if (sourceBox === undefined || isBoxEffectivelyLocked(sourceBox, spaces)) {
          return VoiceCommandService.fail('locked_source', '该物品所在位置已锁定，无法通过语音修改');
        }
        if (plan.inventoryOp === VoiceInventoryOp.SET_ZERO) {
          const op: InventoryChange = new InventoryChange(item.id);
          op.quantity = 0;
          op.publicOnly = true;
          op.sourceId = item.boxId;
          op.expectedTime = item.updatedAt;
          await SpotBoxRepository.applyInventory(ctx, [op]);
          await ExpirySyncCoordinator.syncAll(ctx);
          return {
            success: true,
            code: 'set_zero',
            message: `已将「${item.name}」标记为用完（0）`,
            speakText: `已把${item.name}标记为用完`,
            itemId: item.id,
            boxId: item.boxId,
            createdBoxId: '',
            undoSupported: true,
            undoToken: {
              actionCode: 'set_zero',
              itemId: item.id,
              itemName: item.name,
              boxId: item.boxId,
              fromBoxId: item.boxId,
              createdBoxId: '',
              prevQuantity: item.quantity,
              prevLoanStatus: item.loanStatus ?? 0,
              prevLoanTo: item.loanTo ?? '',
              prevLoanDueAt: item.loanDueAt ?? 0
            }
          };
        }
        if (plan.inventoryOp === VoiceInventoryOp.DELTA) {
          const targetQty: number = overrides?.quantity !== undefined
            ? Math.max(0, Math.min(BackupLimits.MAX_QUANTITY, Math.floor(overrides.quantity)))
            : Math.max(0, Math.min(BackupLimits.MAX_QUANTITY, item.quantity + plan.delta));
          const op: InventoryChange = new InventoryChange(item.id);
          op.quantity = targetQty;
          op.publicOnly = true;
          op.sourceId = item.boxId;
          op.expectedTime = item.updatedAt;
          await SpotBoxRepository.applyInventory(ctx, [op]);
          await ExpirySyncCoordinator.syncAll(ctx);
          return {
            success: true,
            code: 'adjusted',
            message: `已将「${item.name}」数量更新为 ${targetQty}`,
            speakText: `已将${item.name}数量更新为${targetQty}`,
            itemId: item.id,
            boxId: item.boxId,
            createdBoxId: '',
            undoSupported: true,
            undoToken: {
              actionCode: 'adjusted',
              itemId: item.id,
              itemName: item.name,
              boxId: item.boxId,
              fromBoxId: item.boxId,
              createdBoxId: '',
              prevQuantity: item.quantity,
              prevLoanStatus: item.loanStatus ?? 0,
              prevLoanTo: item.loanTo ?? '',
              prevLoanDueAt: item.loanDueAt ?? 0
            }
          };
        }
        if (plan.inventoryOp === VoiceInventoryOp.LEND) {
          const loanTo: string = (overrides?.loanTo !== undefined ? overrides.loanTo : plan.loanTo).trim().substring(0, 64);
          const loanDueAt: number = overrides?.loanDueAt !== undefined ? overrides.loanDueAt : plan.loanDueAt;
          await SpotBoxRepository.updateItemLoan(ctx, item.id, 2, loanTo, loanDueAt > 0 ? DateUtil.startOfDay(loanDueAt) : 0, true);
          await ExpirySyncCoordinator.syncAll(ctx);
          const who: string = loanTo.length > 0 ? `给${loanTo}` : '';
          return {
            success: true,
            code: 'lent',
            message: `已登记「${item.name}」借出${who}`,
            speakText: `已登记${item.name}借出${who}`,
            itemId: item.id,
            boxId: item.boxId,
            createdBoxId: '',
            undoSupported: true,
            undoToken: {
              actionCode: 'lent',
              itemId: item.id,
              itemName: item.name,
              boxId: item.boxId,
              fromBoxId: item.boxId,
              createdBoxId: '',
              prevQuantity: item.quantity,
              prevLoanStatus: item.loanStatus ?? 0,
              prevLoanTo: item.loanTo ?? '',
              prevLoanDueAt: item.loanDueAt ?? 0
            }
          };
        }
        if (plan.inventoryOp === VoiceInventoryOp.RETURN) {
          await SpotBoxRepository.updateItemLoan(ctx, item.id, 0, '', 0, true);
          await ExpirySyncCoordinator.syncAll(ctx);
          return {
            success: true,
            code: 'returned',
            message: `已登记「${item.name}」归还`,
            speakText: `已登记${item.name}归还`,
            itemId: item.id,
            boxId: item.boxId,
            createdBoxId: '',
            undoSupported: true,
            undoToken: {
              actionCode: 'returned',
              itemId: item.id,
              itemName: item.name,
              boxId: item.boxId,
              fromBoxId: item.boxId,
              createdBoxId: '',
              prevQuantity: item.quantity,
              prevLoanStatus: item.loanStatus ?? 0,
              prevLoanTo: item.loanTo ?? '',
              prevLoanDueAt: item.loanDueAt ?? 0
            }
          };
        }
      }

      return VoiceCommandService.fail('unsupported_plan', '当前指令无需写入或无法执行');
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : '操作未完成，请重试';
      return VoiceCommandService.fail('execution_failed', msg);
    }
  }

  static async undoAction(ctx: Context, token: VoiceUndoSnapshot): Promise<VoiceExecutionOutcome> {
    try {
      const spaces: Array<SpaceEntity> = await SpotBoxRepository.listSpaces(ctx);
      const boxes: Array<BoxEntity> = await SpotBoxRepository.allBoxes(ctx);
      const items: Array<ItemEntity> = await SpotBoxRepository.allItems(ctx);
      const boxMap: Map<string, BoxEntity> = new Map<string, BoxEntity>();
      const itemMap: Map<string, ItemEntity> = new Map<string, ItemEntity>();
      for (let i = 0; i < boxes.length; i++) {
        boxMap.set(boxes[i].id, boxes[i]);
      }
      for (let i = 0; i < items.length; i++) {
        itemMap.set(items[i].id, items[i]);
      }

      const item: ItemEntity | undefined = itemMap.get(token.itemId);
      if (item === undefined) {
        return VoiceCommandService.fail('undo_missing_item', '物品已不存在，无法撤销');
      }
      const currentBox: BoxEntity | undefined = boxMap.get(item.boxId);
      if (currentBox === undefined || isBoxEffectivelyLocked(currentBox, spaces)) {
        return VoiceCommandService.fail('undo_locked', '物品当前位置已锁定，无法通过语音撤销');
      }

      if (token.actionCode === 'moved') {
        const originBox: BoxEntity | undefined = boxMap.get(token.fromBoxId);
        if (originBox === undefined) {
          return VoiceCommandService.fail('undo_missing_origin', '原收纳盒已不存在，无法撤销移动');
        }
        if (isBoxEffectivelyLocked(originBox, spaces)) {
          return VoiceCommandService.fail('undo_locked_origin', '原收纳盒已锁定，无法通过语音撤销');
        }
        const moveOutcome: MoveOutcome = await SpotBoxRepository.moveItemToBox(
          ctx,
          item.id,
          token.fromBoxId,
          true,
          item.boxId
        );
        if (!moveOutcome.success) {
          return VoiceCommandService.fail(moveOutcome.code, moveOutcome.message);
        }
        DataChangeSignal.markItemMoved(item.boxId, token.fromBoxId);
        await VoiceCommandService.cleanupCreatedEmptyBox(ctx, token.createdBoxId, spaces);
        await ExpirySyncCoordinator.syncAll(ctx);
        return {
          success: true,
          code: 'undone_move',
          message: `已撤销，将「${item.name}」移回「${originBox.name}」`,
          speakText: `已将${item.name}移回${originBox.name}`,
          itemId: item.id,
          boxId: token.fromBoxId,
          createdBoxId: '',
          undoSupported: false
        };
      }

      if (token.actionCode === 'created') {
        const preview = await SpotBoxRepository.getItemDeletePreview(ctx, item.id);
        if (preview === null) {
          return VoiceCommandService.fail('undo_missing_item', '新增物品已不存在，无法撤销');
        }
        const delResult = await SpotBoxRepository.deleteItem(ctx, item.id, preview.signature);
        if (delResult.reason !== 'ok') {
          return VoiceCommandService.fail(delResult.reason, delResult.message || '撤销入盒失败');
        }
        DataChangeSignal.markItemDeleted(item.boxId, item.id);
        await VoiceCommandService.cleanupCreatedEmptyBox(ctx, token.createdBoxId, spaces);
        await ExpirySyncCoordinator.syncAll(ctx);
        return {
          success: true,
          code: 'undone_create',
          message: `已撤销放入「${token.itemName}」`,
          speakText: `已撤销放入${token.itemName}`,
          itemId: '',
          boxId: '',
          createdBoxId: '',
          undoSupported: false
        };
      }

      if (token.actionCode === 'set_zero' || token.actionCode === 'adjusted') {
        const op: InventoryChange = new InventoryChange(item.id);
        op.quantity = Math.max(0, Math.min(BackupLimits.MAX_QUANTITY, token.prevQuantity));
        op.publicOnly = true;
        op.sourceId = item.boxId;
        op.expectedTime = item.updatedAt;
        await SpotBoxRepository.applyInventory(ctx, [op]);
        DataChangeSignal.markItemSaved(item.boxId, item.id);
        await ExpirySyncCoordinator.syncAll(ctx);
        return {
          success: true,
          code: 'undone_qty',
          message: `已撤销，将「${item.name}」数量恢复为 ${op.quantity}`,
          speakText: `已将${item.name}数量恢复为${op.quantity}`,
          itemId: item.id,
          boxId: item.boxId,
          createdBoxId: '',
          undoSupported: false
        };
      }

      if (token.actionCode === 'lent' || token.actionCode === 'returned') {
        await SpotBoxRepository.updateItemLoan(
          ctx,
          item.id,
          token.prevLoanStatus,
          token.prevLoanTo,
          token.prevLoanDueAt,
          true
        );
        DataChangeSignal.markItemSaved(item.boxId, item.id);
        await ExpirySyncCoordinator.syncAll(ctx);
        return {
          success: true,
          code: 'undone_loan',
          message: `已撤销「${item.name}」的借还变更`,
          speakText: `已撤销${item.name}的借还变更`,
          itemId: item.id,
          boxId: item.boxId,
          createdBoxId: '',
          undoSupported: false
        };
      }

      return VoiceCommandService.fail('undo_unsupported', '该操作暂不支持撤销');
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : '撤销失败，请重试';
      return VoiceCommandService.fail('undo_failed', msg);
    }
  }

  private static async cleanupCreatedEmptyBox(
    ctx: Context,
    createdBoxId: string,
    spaces: Array<SpaceEntity>
  ): Promise<void> {
    if (createdBoxId.length === 0) {
      return;
    }
    try {
      const boxList: Array<BoxEntity> = await SpotBoxRepository.allBoxes(ctx);
      const target: BoxEntity | undefined = boxList.find((b: BoxEntity) => b.id === createdBoxId);
      if (target === undefined || isBoxEffectivelyLocked(target, spaces)) {
        return;
      }
      const remaining: Array<ItemEntity> = await SpotBoxRepository.listItemsByBox(ctx, createdBoxId);
      if (remaining.length > 0) {
        return;
      }
      const boxPreview = await SpotBoxRepository.getBoxDeletePreview(ctx, createdBoxId);
      if (boxPreview !== null) {
        const res = await SpotBoxRepository.deleteBoxCascade(ctx, createdBoxId, boxPreview.signature);
        if (res.reason === 'ok') {
          DataChangeSignal.markBoxDeleted();
        }
      }
    } catch {
      // 新建空盒清理失败不阻断主撤销结果
    }
  }

  private static parseEntityTimestamp(entity: textProcessing.Entity): number {
    if (entity.jsonObject && entity.jsonObject.length > 0) {
      try {
        const payload: NlpDateTimePayload = JSON.parse(entity.jsonObject) as NlpDateTimePayload;
        if (typeof payload.timestamp === 'number' && Number.isFinite(payload.timestamp) && payload.timestamp > 0) {
          return payload.timestamp;
        }
        if (typeof payload.beginTime === 'number' && Number.isFinite(payload.beginTime) && payload.beginTime > 0) {
          return payload.beginTime;
        }
        if (typeof payload.startTime === 'number' && Number.isFinite(payload.startTime) && payload.startTime > 0) {
          return payload.startTime;
        }
        if (typeof payload.date === 'string' && payload.date.length > 0) {
          const ts: number = DateUtil.extractExpiryTimestamp(payload.date);
          if (ts > 0) {
            return ts;
          }
        }
        if (typeof payload.value === 'string' && payload.value.length > 0) {
          const ts: number = DateUtil.extractExpiryTimestamp(payload.value);
          if (ts > 0) {
            return ts;
          }
        }
      } catch {
        // 回退文本日期提取
      }
    }
    if (entity.text && entity.text.length > 0) {
      return DateUtil.extractExpiryTimestamp(entity.text);
    }
    return 0;
  }

  private static fail(code: string, message: string): VoiceExecutionOutcome {
    return {
      success: false,
      code: code,
      message: message,
      speakText: message,
      itemId: '',
      boxId: '',
      createdBoxId: '',
      undoSupported: false
    };
  }
}
