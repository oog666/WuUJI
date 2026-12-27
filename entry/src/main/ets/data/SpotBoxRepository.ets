import { IntakeDraft, validBatch, draftName, IntakeSession } from '../common/BatchIntakeRules';
import { PathConstants, BackupLimits } from '../common/Constants';
import { DataChangeSignal } from '../common/DataChangeSignal';
import { StickerPipelineService } from '../services/StickerPipelineService';
import { PrivacyLockPrefsService } from '../services/PrivacyLockPrefsService';
import { effectiveExpiryDate, matchesInventoryVersion, validInventoryFields, InventoryChange, RestockUpdate, sortRestockItems, sortLoanItems, publicInventoryAllowed } from '../common/InventoryRules';
import { BoxPeekState, buildBoxPeekState, normalizeFormName } from '../common/FormMatrixRules';
import { isBoxEffectivelyLocked } from '../common/PrivacyLockRules';
import { hasValidPin } from '../common/SpaceMapRules';
import { CategoryEntity } from '../common/Types';
import { TagCount, decodeTagsJson, categoryName, normalizeTags, validDays } from '../common/CategoryTagRules';
import { collectStickerPaths } from '../services/DeletionRules';
import { relationalStore } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import {
  BoxEntity,
  BoxSummary,
  DeleteAttemptReasons,
  DeleteAttemptResult,
  DeleteKinds,
  DeletePreview,
  DeletedPayload,
  DeletedRecordEntity,
  DeletedRestoreOutcome,
  ExpiryLevel,
  ExpiryStat,
  FormBindingEntity,
  ItemEntity,
  MoveOutcome,
  NfcBindOutcome,
  PermanentDeleteDependent,
  PermanentDeleteOutcome,
  RestoreJobEntity,
  RestoreProgress,
  RestoreValidation,
  SearchHitItem,
  SpaceEntity,
  SpaceWithBoxes,
  StickerCleanupResult,
  TagTargetType
} from '../common/Types';
import { DateUtil } from '../common/DateUtil';
import { IdUtil } from '../common/IdUtil';
import { RdbHelper } from './RdbHelper';
import { ExpiryReminderRules } from '../services/ExpiryReminderRules';
import { OperationGate } from './OperationGate';
import { SortOrderRules } from '../common/SortOrderRules';
import { decodeStringArray, encodeStringArray, isMapRelPath, isManagedMediaRelPath } from '../services/BackupRules';
import {
  buildBoxDeletePreview,
  buildDeletedRecordData,
  buildItemDeletePreview,
  buildSpaceDeletePreview,
  collectPendingRestoreStickerPaths,
  computeBoxDeleteSignature,
  computeItemDeleteSignature,
  computeSpaceDeleteSignature,
  decodeDeletedRecord,
  findPermanentDeleteDependents,
  isEntityInDeletedRecord,
  validateDeletedRestore
} from '../services/DeletionRules';

export interface HomeSnapshot {
  spaces: Array<SpaceWithBoxes>;
  allBoxes: Array<BoxSummary>;
}

interface BoxStatRow {
  itemCount: number;
  alertCount: number;
}

export class SpotBoxRepository {
  private static rowString(rs: relationalStore.ResultSet, column: string): string {
    const idx: number = rs.getColumnIndex(column);
    if (idx < 0) {
      return '';
    }
    return rs.getString(idx);
  }

  private static rowDouble(rs: relationalStore.ResultSet, column: string, fallback: number): number {
    const index = rs.getColumnIndex(column);
    return index < 0 || rs.isColumnNull(index) ? fallback : rs.getDouble(index);
  }

  private static rowLong(rs: relationalStore.ResultSet, column: string): number {
    const idx: number = rs.getColumnIndex(column);
    if (idx < 0) {
      return 0;
    }
    return rs.getLong(idx);
  }

  private static readSpace(rs: relationalStore.ResultSet): SpaceEntity {
    const entity: SpaceEntity = {
      id: SpotBoxRepository.rowString(rs, 'id'),
      name: SpotBoxRepository.rowString(rs, 'name'),
      isLocked: SpotBoxRepository.rowLong(rs, 'is_locked'),
      mapImagePath: SpotBoxRepository.rowString(rs, 'map_image_path'),
      iconKey: SpotBoxRepository.rowString(rs, 'icon_key'),
      accentColor: SpotBoxRepository.rowString(rs, 'accent_color'),
      sortOrder: SpotBoxRepository.rowLong(rs, 'sort_order'),
      nfcUid: SpotBoxRepository.rowString(rs, 'nfc_uid'),
      nfcBoundAt: SpotBoxRepository.rowLong(rs, 'nfc_bound_at'),
      createdAt: SpotBoxRepository.rowLong(rs, 'created_at'),
      updatedAt: SpotBoxRepository.rowLong(rs, 'updated_at')
    };
    return entity;
  }

  private static readBox(rs: relationalStore.ResultSet): BoxEntity {
    const entity: BoxEntity = {
      id: SpotBoxRepository.rowString(rs, 'id'),
      spaceId: SpotBoxRepository.rowString(rs, 'space_id'),
      name: SpotBoxRepository.rowString(rs, 'name'),
      iconKey: SpotBoxRepository.rowString(rs, 'icon_key') || 'box',
      isLocked: SpotBoxRepository.rowLong(rs, 'is_locked'),
      mapX: SpotBoxRepository.rowDouble(rs, 'map_x', -1),
      mapY: SpotBoxRepository.rowDouble(rs, 'map_y', -1),
      codeLabel: SpotBoxRepository.rowString(rs, 'code_label'),
      colorTag: SpotBoxRepository.rowString(rs, 'color_tag'),
      locationNote: SpotBoxRepository.rowString(rs, 'location_note'),
      nfcUid: SpotBoxRepository.rowString(rs, 'nfc_uid'),
      nfcBoundAt: SpotBoxRepository.rowLong(rs, 'nfc_bound_at'),
      sortOrder: SpotBoxRepository.rowLong(rs, 'sort_order'),
      createdAt: SpotBoxRepository.rowLong(rs, 'created_at'),
      updatedAt: SpotBoxRepository.rowLong(rs, 'updated_at')
    };
    return entity;
  }

  private static readItem(rs: relationalStore.ResultSet): ItemEntity {
    const entity: ItemEntity = {
      id: SpotBoxRepository.rowString(rs, 'id'),
      boxId: SpotBoxRepository.rowString(rs, 'box_id'),
      name: SpotBoxRepository.rowString(rs, 'name'),
      tagsJson: SpotBoxRepository.rowString(rs, 'tags_json'),
      attachmentsJson: SpotBoxRepository.rowString(rs, 'attachments_json'),
      stickerSourcePath: SpotBoxRepository.rowString(rs, 'sticker_source_path'),
      stickerStyleJson: SpotBoxRepository.rowString(rs, 'sticker_style_json'),
      category: SpotBoxRepository.rowString(rs, 'category'),
      quantity: SpotBoxRepository.rowLong(rs, 'quantity'),
      stickerPath: SpotBoxRepository.rowString(rs, 'sticker_path'),
      isFallbackSticker: SpotBoxRepository.rowLong(rs, 'is_fallback_sticker'),
      minQuantity: SpotBoxRepository.rowLong(rs, 'min_quantity'),
      paoMonths: SpotBoxRepository.rowLong(rs, 'pao_months'),
      openedAt: SpotBoxRepository.rowLong(rs, 'opened_at'),
      loanStatus: SpotBoxRepository.rowLong(rs, 'loan_status'),
      loanTo: SpotBoxRepository.rowString(rs, 'loan_to'),
      loanDueAt: SpotBoxRepository.rowLong(rs, 'loan_due_at'),
      expiryDate: SpotBoxRepository.rowLong(rs, 'expiry_date'),
      remindDays: SpotBoxRepository.rowLong(rs, 'remind_days'),
      note: SpotBoxRepository.rowString(rs, 'note'),
      sortOrder: SpotBoxRepository.rowLong(rs, 'sort_order'),
      createdAt: SpotBoxRepository.rowLong(rs, 'created_at'),
      updatedAt: SpotBoxRepository.rowLong(rs, 'updated_at')
    };
    return entity;
  }

  static async listSpaces(context: Context): Promise<Array<SpaceEntity>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM spaces ORDER BY sort_order ASC, created_at ASC, id ASC');
    const list: Array<SpaceEntity> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.readSpace(rs));
    }
    rs.close();
    return list;
  }

  static async getSpace(context: Context, id: string): Promise<SpaceEntity | null> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql('SELECT * FROM spaces WHERE id = ?', [id]);
    let result: SpaceEntity | null = null;
    if (rs.goToNextRow()) {
      result = SpotBoxRepository.readSpace(rs);
    }
    rs.close();
    return result;
  }

  private static async querySpaceById(store: relationalStore.RdbStore, id: string): Promise<SpaceEntity | null> {
    const rs: relationalStore.ResultSet = await store.querySql('SELECT * FROM spaces WHERE id = ?', [id]);
    let result: SpaceEntity | null = null;
    if (rs.goToNextRow()) {
      result = SpotBoxRepository.readSpace(rs);
    }
    rs.close();
    return result;
  }

  private static async queryBoxById(store: relationalStore.RdbStore, id: string): Promise<BoxEntity | null> {
    const rs: relationalStore.ResultSet = await store.querySql('SELECT * FROM boxes WHERE id = ?', [id]);
    let result: BoxEntity | null = null;
    if (rs.goToNextRow()) {
      result = SpotBoxRepository.readBox(rs);
    }
    rs.close();
    return result;
  }

  private static async queryItemById(store: relationalStore.RdbStore, id: string): Promise<ItemEntity | null> {
    const rs: relationalStore.ResultSet = await store.querySql('SELECT * FROM items WHERE id = ?', [id]);
    let result: ItemEntity | null = null;
    if (rs.goToNextRow()) {
      result = SpotBoxRepository.readItem(rs);
    }
    rs.close();
    return result;
  }

  private static async queryBoxesBySpace(store: relationalStore.RdbStore, spaceId: string): Promise<Array<BoxEntity>> {
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM boxes WHERE space_id = ? ORDER BY sort_order ASC, created_at ASC, id ASC', [spaceId]);
    const list: Array<BoxEntity> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.readBox(rs));
    }
    rs.close();
    return list;
  }

  private static async queryItemsBySpace(store: relationalStore.RdbStore, spaceId: string): Promise<Array<ItemEntity>> {
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT i.* FROM items i JOIN boxes b ON b.id = i.box_id WHERE b.space_id = ? ' +
      'ORDER BY b.sort_order ASC, b.created_at ASC, b.id ASC, i.sort_order ASC, i.created_at ASC, i.id ASC',
      [spaceId]);
    const list: Array<ItemEntity> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.readItem(rs));
    }
    rs.close();
    return list;
  }

  private static async queryItemsByBox(store: relationalStore.RdbStore, boxId: string): Promise<Array<ItemEntity>> {
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM items WHERE box_id = ? ORDER BY sort_order ASC, created_at ASC, id ASC', [boxId]);
    const list: Array<ItemEntity> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.readItem(rs));
    }
    rs.close();
    return list;
  }

  private static async insertSpaceRow(store: relationalStore.RdbStore, s: SpaceEntity): Promise<void> {
    const sv: relationalStore.ValuesBucket = {
      'is_locked': s.isLocked ?? 0, 'map_image_path': s.mapImagePath ?? '', 'id': s.id, 'name': s.name, 'icon_key': s.iconKey !== undefined ? s.iconKey : 'home',
      'accent_color': s.accentColor !== undefined ? s.accentColor : '#D97742',
      'sort_order': s.sortOrder !== undefined ? s.sortOrder : 0,
      'nfc_uid': s.nfcUid !== undefined ? s.nfcUid : '',
      'nfc_bound_at': s.nfcBoundAt !== undefined ? s.nfcBoundAt : 0,
      'created_at': s.createdAt !== undefined ? s.createdAt : 0,
      'updated_at': s.updatedAt !== undefined ? s.updatedAt : (s.createdAt !== undefined ? s.createdAt : 0)
    };
    await store.insert('spaces', sv);
  }

  private static async insertBoxRow(store: relationalStore.RdbStore, b: BoxEntity): Promise<void> {
    const bv: relationalStore.ValuesBucket = {
      'is_locked': b.isLocked ?? 0, 'icon_key': b.iconKey ?? 'box', 'map_x': b.mapX ?? -1, 'map_y': b.mapY ?? -1,
      'id': b.id, 'space_id': b.spaceId, 'name': b.name,
      'code_label': b.codeLabel !== undefined ? b.codeLabel : 'B-01',
      'color_tag': b.colorTag !== undefined ? b.colorTag : '#D97742',
      'location_note': b.locationNote !== undefined ? b.locationNote : '',
      'nfc_uid': b.nfcUid !== undefined ? b.nfcUid : '',
      'nfc_bound_at': b.nfcBoundAt !== undefined ? b.nfcBoundAt : 0,
      'sort_order': b.sortOrder !== undefined ? b.sortOrder : 0,
      'created_at': b.createdAt !== undefined ? b.createdAt : 0,
      'updated_at': b.updatedAt !== undefined ? b.updatedAt : (b.createdAt !== undefined ? b.createdAt : 0)
    };
    await store.insert('boxes', bv);
  }

  private static validateInventory(it: ItemEntity): void {
    if (!validInventoryFields(it)) {
      throw new Error('库存、开封日期或借出信息无效');
    }
  }

  private static async insertItemRow(store: relationalStore.RdbStore, it: ItemEntity): Promise<void> {
    SpotBoxRepository.validateInventory(it);
    const iv: relationalStore.ValuesBucket = {
      'tags_json': it.tagsJson ?? '[]', 'attachments_json': it.attachmentsJson ?? '[]',
      'sticker_source_path': it.stickerSourcePath ?? '', 'sticker_style_json': it.stickerStyleJson ?? '',
      'id': it.id, 'box_id': it.boxId, 'name': it.name,
      'category': it.category !== undefined ? it.category : '其他',
      'quantity': it.quantity !== undefined ? it.quantity : 1,
      'sticker_path': it.stickerPath !== undefined ? it.stickerPath : '',
      'is_fallback_sticker': it.isFallbackSticker !== undefined ? it.isFallbackSticker : 0,
      'min_quantity': it.minQuantity ?? 0,
      'pao_months': it.paoMonths ?? 0,
      'opened_at': it.openedAt ?? 0,
      'loan_status': it.loanStatus ?? 0,
      'loan_to': it.loanTo ?? '',
      'loan_due_at': it.loanDueAt ?? 0,
      'expiry_date': it.expiryDate !== undefined ? it.expiryDate : 0,
      'remind_days': it.remindDays !== undefined ? it.remindDays : 30,
      'note': it.note !== undefined ? it.note : '',
      'sort_order': it.sortOrder !== undefined ? it.sortOrder : 0,
      'created_at': it.createdAt !== undefined ? it.createdAt : 0,
      'updated_at': it.updatedAt !== undefined ? it.updatedAt : (it.createdAt !== undefined ? it.createdAt : 0)
    };
    if (await store.insert('items', iv) < 0) throw new Error('物品写入失败');
  }

  private static async writeAllRows(store: relationalStore.RdbStore, spaces: Array<SpaceEntity>,
    boxes: Array<BoxEntity>, items: Array<ItemEntity>): Promise<void> {
    await store.executeSql('DELETE FROM items');
    await store.executeSql('DELETE FROM boxes');
    await store.executeSql('DELETE FROM spaces');
    for (let i = 0; i < spaces.length; i++) {
      await SpotBoxRepository.insertSpaceRow(store, spaces[i]);
    }
    for (let i = 0; i < boxes.length; i++) {
      await SpotBoxRepository.insertBoxRow(store, boxes[i]);
    }
    for (let i = 0; i < items.length; i++) {
      await SpotBoxRepository.insertItemRow(store, items[i]);
    }
  }

  static async createSpace(context: Context, entity: SpaceEntity): Promise<void> {
    return SpotBoxRepository.insertSpace(context, entity);
  }

  static async createBox(context: Context, entity: BoxEntity): Promise<void> {
    return SpotBoxRepository.insertBox(context, entity);
  }

  static async createItem(context: Context, entity: ItemEntity): Promise<void> {
    return SpotBoxRepository.insertItem(context, entity);
  }

  static async insertSpace(context: Context, entity: SpaceEntity): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      const nextOrder: number = await SpotBoxRepository.nextSortOrder(store, 'spaces', '', '');
      const values: relationalStore.ValuesBucket = {
        'id': entity.id,
        'name': entity.name,
        'is_locked': entity.isLocked ?? 0, 'icon_key': entity.iconKey, 'map_image_path': entity.mapImagePath ?? '',
        'accent_color': entity.accentColor,
        'sort_order': nextOrder,
        'nfc_uid': entity.nfcUid,
        'nfc_bound_at': entity.nfcBoundAt,
        'created_at': entity.createdAt,
        'updated_at': entity.updatedAt
      };
      await store.insert('spaces', values);
    });
  }

  /** 计算某个父级集合（空间 / 收纳盒 / 物品）的下一个追加序号：MAX(sort_order) + 1 */
  private static async nextSortOrder(store: relationalStore.RdbStore, table: string, parentColumn: string,
    parentId: string): Promise<number> {
    let sql: string = `SELECT COALESCE(MAX(sort_order), -1) + 1 AS next_order FROM ${table}`;
    if (parentColumn.length > 0) {
      sql += ` WHERE ${parentColumn} = ?`;
    }
    const rs: relationalStore.ResultSet = parentColumn.length > 0
      ? await store.querySql(sql, [parentId])
      : await store.querySql(sql);
    let next: number = 0;
    try {
      if (rs.goToNextRow()) {
        next = SpotBoxRepository.rowLong(rs, 'next_order');
      }
    } finally {
      rs.close();
    }
    return next;
  }

  static async updateSpaceMapImage(context: Context, spaceId: string, path: string): Promise<string> {
    if (path && !isMapRelPath(path)) throw new Error('实景图路径无效');
    return OperationGate.runMutation(async (): Promise<string> => {
      const store = await RdbHelper.getStore(context);
      let started = false;
      try {
        store.beginTransaction();
        started = true;
        const space = await SpotBoxRepository.querySpaceById(store, spaceId);
        if (!space) throw new Error('收纳处不存在');
        const now = Date.now();
        await store.executeSql('UPDATE spaces SET map_image_path=?, updated_at=? WHERE id=?', [path, now, spaceId]);
        if (!path) {
          await store.executeSql('UPDATE boxes SET map_x=-1, map_y=-1, updated_at=? WHERE space_id=?', [now, spaceId]);
        }
        store.commit();
        return space.mapImagePath ?? '';
      } catch {
        if (started) {
          try { store.rollBack(); } catch {}
        }
        throw new Error('无法更改实景图');
      }
    });
  }

  static async updateBoxMapPin(context: Context, spaceId: string, boxId: string, x: number, y: number): Promise<void> {
    if (!hasValidPin(x, y) && !(x === -1 && y === -1)) throw new Error('位置越界');
    await OperationGate.runMutation(async () => {
      const store = await RdbHelper.getStore(context);
      let started = false;
      try {
        store.beginTransaction();
        started = true;
        const box = await SpotBoxRepository.queryBoxById(store, boxId);
        const space = await SpotBoxRepository.querySpaceById(store, spaceId);
        if (!box || box.spaceId !== spaceId || !space?.mapImagePath) throw new Error('地图已变化');
        await store.executeSql('UPDATE boxes SET map_x=?, map_y=?, updated_at=? WHERE id=? AND space_id=?',
          [x, y, Date.now(), boxId, spaceId]);
        store.commit();
      } catch {
        if (started) {
          try { store.rollBack(); } catch {}
        }
        throw new Error('保存位置失败，请确认收纳盒仍在此处');
      }
    });
  }

  static async clearBoxMapPin(context: Context, spaceId: string, boxId: string): Promise<void> {
    await SpotBoxRepository.updateBoxMapPin(context, spaceId, boxId, -1, -1);
  }

  static async updateSpace(context: Context, entity: SpaceEntity): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      await store.executeSql(
        'UPDATE spaces SET is_locked = ?, map_image_path = COALESCE(?, map_image_path), ' +
        'name = ?, icon_key = ?, accent_color = ?, sort_order = ?, ' +
        'nfc_uid = ?, nfc_bound_at = ?, updated_at = ? WHERE id = ?',
        [entity.isLocked ?? 0, entity.mapImagePath ?? null,
          entity.name, entity.iconKey, entity.accentColor, entity.sortOrder,
          entity.nfcUid, entity.nfcBoundAt, entity.updatedAt, entity.id]);
    });
  }

  /**
   * 删除收纳处：同一 SQLite 事务内写入最近删除记录并删除活跃数据。
   * 贴纸文件不会在此处删除，用于撤销 / 最近删除恢复。
   */
  static async deleteSpaceCascade(context: Context, spaceId: string,
    expectedSignature: string): Promise<DeleteAttemptResult> {
    return OperationGate.runMutation(async (): Promise<DeleteAttemptResult> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      store.beginTransaction();
      try {
        const space: SpaceEntity | null = await SpotBoxRepository.querySpaceById(store, spaceId);
        if (space === null) {
          store.rollBack();
          return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.NOT_FOUND, '收纳处不存在或已被删除', null, null);
        }
        const boxes: Array<BoxEntity> = await SpotBoxRepository.queryBoxesBySpace(store, spaceId);
        const items: Array<ItemEntity> = await SpotBoxRepository.queryItemsBySpace(store, spaceId);
        const latestPreview: DeletePreview = buildSpaceDeletePreview(space, boxes, items);
        const latestSignature: string = computeSpaceDeleteSignature(space, boxes, items);
        if (latestSignature !== expectedSignature) {
          store.rollBack();
          return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.SIGNATURE_MISMATCH,
            '确认期间数据已发生变化，已更新删除影响范围，请核对后再次确认', null, latestPreview);
        }
        const payload: DeletedPayload = { spaces: [space], boxes: boxes, items: items };
        const record: DeletedRecordEntity | null = buildDeletedRecordData(
          IdUtil.uuid(), DeleteKinds.SPACE, payload, Date.now());
        if (record === null) {
          throw new Error('生成删除记录失败');
        }
        await SpotBoxRepository.insertDeletedRecordRow(store, record);
        await store.executeSql('DELETE FROM items WHERE box_id IN (SELECT id FROM boxes WHERE space_id = ?)', [spaceId]);
        await store.executeSql('DELETE FROM boxes WHERE space_id = ?', [spaceId]);
        await store.executeSql('DELETE FROM spaces WHERE id = ?', [spaceId]);
        await SpotBoxRepository.normalizeScopeOrder(store, 'space', '');
        store.commit();
        return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.OK, '', record, null);
      } catch (err) {
        try {
          store.rollBack();
        } catch (rollbackErr) {
          // 保留原始错误
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(message);
      }
    });
  }

  private static deleteAttempt(reason: string, message: string, record: DeletedRecordEntity | null,
    preview: DeletePreview | null): DeleteAttemptResult {
    const result: DeleteAttemptResult = {
      success: reason === DeleteAttemptReasons.OK,
      reason: reason,
      message: message,
      record: record,
      preview: preview
    };
    return result;
  }

  static async getSpaceDeletePreview(context: Context, spaceId: string): Promise<DeletePreview | null> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const space: SpaceEntity | null = await SpotBoxRepository.querySpaceById(store, spaceId);
    if (space === null) {
      return null;
    }
    const boxes: Array<BoxEntity> = await SpotBoxRepository.queryBoxesBySpace(store, spaceId);
    const items: Array<ItemEntity> = await SpotBoxRepository.queryItemsBySpace(store, spaceId);
    return buildSpaceDeletePreview(space, boxes, items);
  }

  static async getBoxDeletePreview(context: Context, boxId: string): Promise<DeletePreview | null> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const box: BoxEntity | null = await SpotBoxRepository.queryBoxById(store, boxId);
    if (box === null) {
      return null;
    }
    const space: SpaceEntity | null = await SpotBoxRepository.querySpaceById(store, box.spaceId);
    const items: Array<ItemEntity> = await SpotBoxRepository.queryItemsByBox(store, boxId);
    return buildBoxDeletePreview(box, space, items);
  }

  static async getItemDeletePreview(context: Context, itemId: string): Promise<DeletePreview | null> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const item: ItemEntity | null = await SpotBoxRepository.queryItemById(store, itemId);
    if (item === null) {
      return null;
    }
    const box: BoxEntity | null = await SpotBoxRepository.queryBoxById(store, item.boxId);
    let space: SpaceEntity | null = null;
    if (box !== null) {
      space = await SpotBoxRepository.querySpaceById(store, box.spaceId);
    }
    return buildItemDeletePreview(item, box, space);
  }

  static async listBoxesBySpace(context: Context, spaceId: string): Promise<Array<BoxSummary>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT b.*, s.name AS space_name FROM boxes b LEFT JOIN spaces s ON s.id = b.space_id ' +
      'WHERE b.space_id = ? ORDER BY b.sort_order ASC, b.created_at ASC, b.id ASC', [spaceId]);
    const baseBoxes: Array<BoxEntity> = [];
    const spaceNames: Array<string> = [];
    while (rs.goToNextRow()) {
      baseBoxes.push(SpotBoxRepository.readBox(rs));
      spaceNames.push(SpotBoxRepository.rowString(rs, 'space_name'));
    }
    rs.close();
    if (baseBoxes.length === 0) {
      return [];
    }
    const stats: Map<string, BoxStatRow> = await SpotBoxRepository.statsForSpaceBoxes(store, spaceId);
    const previews: Map<string, Array<string>> = await SpotBoxRepository.previewsForSpaceBoxes(store, spaceId);
    const result: Array<BoxSummary> = [];
    for (let i = 0; i < baseBoxes.length; i++) {
      result.push(SpotBoxRepository.composeBoxSummary(baseBoxes[i], spaceNames[i], stats, previews));
    }
    return result;
  }

  /** 批量统计一个收纳处下所有收纳盒的物品数 / 临期提醒数（1 条 SQL 取代 N+1） */
  private static async statsForSpaceBoxes(store: relationalStore.RdbStore,
    spaceId: string = '', boxId: string = ''): Promise<Map<string, BoxStatRow>> {
    const map = new Map<string, BoxStatRow>();
    const today = DateUtil.todayStart();
    const filter = boxId ? ' WHERE box_id = ?' :
      spaceId ? ' WHERE box_id IN (SELECT id FROM boxes WHERE space_id = ?)' : '';
    // 一次分组查询，不读取媒体或备注。复用临期列表的本地日历规则，兼容旧库非零点日期。
    const rs = await store.querySql('SELECT box_id, expiry_date, opened_at, pao_months, remind_days, COUNT(*) AS cnt ' +
      'FROM items' + filter + ' GROUP BY box_id, expiry_date, opened_at, pao_months, remind_days',
      filter ? [boxId || spaceId] : []);
    try {
      while (rs.goToNextRow()) {
        const id = rs.getString(0);
        const row: BoxStatRow = map.get(id) ?? { itemCount: 0, alertCount: 0 };
        const count = rs.getLong(5);
        row.itemCount += count;
        if (DateUtil.isAlert({ expiryDate: rs.getLong(1), openedAt: rs.getLong(2), paoMonths: rs.getLong(3) },
          rs.getLong(4), today)) row.alertCount += count;
        map.set(id, row);
      }
    } finally { rs.close(); }
    return map;
  }

  static async listBoxPreviewStickers(context: Context, boxId: string, limit: number = 4): Promise<Array<string>> {
    const previews = await SpotBoxRepository.listBoxesPreviewStickers(context, [boxId], limit);
    return previews.get(boxId) ?? [];
  }

  static async listBoxesPreviewStickers(context: Context, boxIds: Array<string>,
    limit: number = 4): Promise<Map<string, Array<string>>> {
    const result = new Map<string, Array<string>>();
    if (boxIds.length === 0) {
      return result;
    }
    const ids = Array.from(new Set<string>(boxIds));
    const cap = Number.isNaN(limit) ? 4 : Math.max(1, Math.min(12, Math.floor(limit)));
    const store = await RdbHelper.getStore(context);
    const batchSize = 400;
    for (let start = 0; start < ids.length; start += batchSize) {
      const batch = ids.slice(start, start + batchSize);
      const placeholders = batch.map((): string => '?').join(',');
      const sql = 'SELECT box_id, sticker_path FROM items WHERE box_id IN (' + placeholders +
        ") AND TRIM(sticker_path) <> '' ORDER BY box_id ASC, sort_order ASC, created_at ASC, id ASC" +
        (batch.length === 1 ? ' LIMIT ' + cap : '');
      const rs = await store.querySql(sql, batch);
      try {
        while (rs.goToNextRow()) {
          const id = SpotBoxRepository.rowString(rs, 'box_id');
          const paths = result.get(id);
          if (paths === undefined) {
            result.set(id, [SpotBoxRepository.rowString(rs, 'sticker_path')]);
          } else if (paths.length < cap) {
            paths.push(SpotBoxRepository.rowString(rs, 'sticker_path'));
          }
        }
      } finally {
        rs.close();
      }
    }
    return result;
  }

  /** 批量读取一个收纳处下每个收纳盒前 3 张贴纸预览（按用户排序顺序取） */
  private static async previewsForSpaceBoxes(store: relationalStore.RdbStore,
    spaceId: string): Promise<Map<string, Array<string>>> {
    const map: Map<string, Array<string>> = new Map<string, Array<string>>();
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT box_id, sticker_path FROM items WHERE box_id IN (SELECT id FROM boxes WHERE space_id = ?) ' +
      'AND sticker_path != \'\' ORDER BY box_id ASC, sort_order ASC, created_at ASC, id ASC', [spaceId]);
    try {
      while (rs.goToNextRow()) {
        const boxId: string = SpotBoxRepository.rowString(rs, 'box_id');
        const existing: Array<string> | undefined = map.get(boxId);
        if (existing === undefined) {
          const list: Array<string> = [SpotBoxRepository.rowString(rs, 'sticker_path')];
          map.set(boxId, list);
        } else if (existing.length < 3) {
          existing.push(SpotBoxRepository.rowString(rs, 'sticker_path'));
        }
      }
    } finally {
      rs.close();
    }
    return map;
  }

  private static composeBoxSummary(box: BoxEntity, spaceName: string, stats: Map<string, BoxStatRow>,
    previews: Map<string, Array<string>>): BoxSummary {
    const stat: BoxStatRow | undefined = stats.get(box.id);
    const stickers: Array<string> | undefined = previews.get(box.id);
    const summary: BoxSummary = {
      id: box.id,
      spaceId: box.spaceId,
      name: box.name,
      codeLabel: box.codeLabel, isLocked: box.isLocked, iconKey: box.iconKey, mapX: box.mapX, mapY: box.mapY,
      colorTag: box.colorTag,
      locationNote: box.locationNote,
      nfcUid: box.nfcUid,
      nfcBoundAt: box.nfcBoundAt,
      sortOrder: box.sortOrder,
      createdAt: box.createdAt,
      updatedAt: box.updatedAt,
      spaceName: spaceName,
      itemCount: stat === undefined ? 0 : stat.itemCount,
      alertCount: stat === undefined ? 0 : stat.alertCount,
      previewStickers: stickers === undefined ? [] : stickers
    };
    return summary;
  }

  static async listAllBoxes(context: Context): Promise<Array<BoxSummary>> {
    const snapshot: HomeSnapshot = await SpotBoxRepository.loadHomeSnapshot(context);
    return snapshot.allBoxes;
  }

  static async listSpacesWithBoxes(context: Context): Promise<Array<SpaceWithBoxes>> {
    const snapshot: HomeSnapshot = await SpotBoxRepository.loadHomeSnapshot(context);
    return snapshot.spaces;
  }

  /**
   * 首页一次加载所需的全部结构数据：固定 4 条 SQL（收纳处、收纳盒、统计、贴纸预览），
   * 取代此前「每个收纳处 × 每个收纳盒 × 3 次查询」的 N+1 查询，供首页刷新与返回时使用。
   */
  static async loadHomeSnapshot(context: Context): Promise<HomeSnapshot> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const spaces: Array<SpaceEntity> = await SpotBoxRepository.listSpaces(context);
    const rsBoxes: relationalStore.ResultSet = await store.querySql(
      'SELECT b.*, s.name AS space_name FROM boxes b LEFT JOIN spaces s ON s.id = b.space_id ' +
      'ORDER BY b.space_id ASC, b.sort_order ASC, b.created_at ASC, b.id ASC');
    const boxesBySpace: Map<string, Array<BoxEntity>> = new Map<string, Array<BoxEntity>>();
    const spaceNameByBox: Map<string, string> = new Map<string, string>();
    while (rsBoxes.goToNextRow()) {
      const box: BoxEntity = SpotBoxRepository.readBox(rsBoxes);
      spaceNameByBox.set(box.id, SpotBoxRepository.rowString(rsBoxes, 'space_name'));
      const group: Array<BoxEntity> | undefined = boxesBySpace.get(box.spaceId);
      if (group === undefined) {
        boxesBySpace.set(box.spaceId, [box]);
      } else {
        group.push(box);
      }
    }
    rsBoxes.close();

    const stats = await SpotBoxRepository.statsForSpaceBoxes(store);

    const previews: Map<string, Array<string>> = new Map<string, Array<string>>();
    const rsPreview: relationalStore.ResultSet = await store.querySql(
      'SELECT box_id, sticker_path FROM items WHERE sticker_path != \'\' ' +
      'ORDER BY box_id ASC, sort_order ASC, created_at ASC, id ASC');
    try {
      while (rsPreview.goToNextRow()) {
        const boxId: string = SpotBoxRepository.rowString(rsPreview, 'box_id');
        const existing: Array<string> | undefined = previews.get(boxId);
        if (existing === undefined) {
          const list: Array<string> = [SpotBoxRepository.rowString(rsPreview, 'sticker_path')];
          previews.set(boxId, list);
        } else if (existing.length < 3) {
          existing.push(SpotBoxRepository.rowString(rsPreview, 'sticker_path'));
        }
      }
    } finally {
      rsPreview.close();
    }

    const groups: Array<SpaceWithBoxes> = [];
    const allBoxes: Array<BoxSummary> = [];
    for (let i = 0; i < spaces.length; i++) {
      const space: SpaceEntity = spaces[i];
      const baseBoxes: Array<BoxEntity> | undefined = boxesBySpace.get(space.id);
      const summaries: Array<BoxSummary> = [];
      let total: number = 0;
      if (baseBoxes !== undefined) {
        for (let j = 0; j < baseBoxes.length; j++) {
          const box: BoxEntity = baseBoxes[j];
          const spaceName: string | undefined = spaceNameByBox.get(box.id);
          const summary: BoxSummary = SpotBoxRepository.composeBoxSummary(box,
            spaceName === undefined ? space.name : spaceName, stats, previews);
          summaries.push(summary);
          allBoxes.push(summary);
          total += summary.itemCount;
        }
      }
      const group: SpaceWithBoxes = {
        id: space.id,
        name: space.name,
        isLocked: space.isLocked, iconKey: space.iconKey, mapImagePath: space.mapImagePath,
        accentColor: space.accentColor,
        sortOrder: space.sortOrder,
        nfcUid: space.nfcUid,
        nfcBoundAt: space.nfcBoundAt,
        createdAt: space.createdAt,
        updatedAt: space.updatedAt,
        boxes: summaries,
        totalItems: total
      };
      groups.push(group);
    }
    const snapshot: HomeSnapshot = { spaces: groups, allBoxes: allBoxes };
    return snapshot;
  }

  static async getSpaceWithBoxes(context: Context, spaceId: string): Promise<SpaceWithBoxes | null> {
    const space: SpaceEntity | null = await SpotBoxRepository.getSpace(context, spaceId);
    if (space === null) {
      return null;
    }
    const boxes: Array<BoxSummary> = await SpotBoxRepository.listBoxesBySpace(context, space.id);
    let total: number = 0;
    for (let j = 0; j < boxes.length; j++) {
      total += boxes[j].itemCount;
    }
    const group: SpaceWithBoxes = {
      id: space.id,
      name: space.name,
      isLocked: space.isLocked, iconKey: space.iconKey, mapImagePath: space.mapImagePath,
      accentColor: space.accentColor,
      sortOrder: space.sortOrder,
      nfcUid: space.nfcUid,
      nfcBoundAt: space.nfcBoundAt,
      createdAt: space.createdAt,
      updatedAt: space.updatedAt,
      boxes: boxes,
      totalItems: total
    };
    return group;
  }

  static async getBox(context: Context, id: string): Promise<BoxSummary | null> {
    if (!id) return null;
    const store = await RdbHelper.getStore(context);
    const rs = await store.querySql('SELECT b.*, s.name AS space_name ' +
      'FROM boxes b LEFT JOIN spaces s ON s.id = b.space_id WHERE b.id = ?', [id]);
    let box: BoxEntity | null = null;
    let spaceName: string = '';
    try {
      if (rs.goToNextRow()) {
        box = SpotBoxRepository.readBox(rs);
        spaceName = SpotBoxRepository.rowString(rs, 'space_name');
      }
    } finally {
      rs.close();
    }
    if (box === null) {
      return null;
    }
    const rsPreview: relationalStore.ResultSet = await store.querySql(
      'SELECT sticker_path FROM items WHERE box_id = ? AND sticker_path != \'\' ' +
      'ORDER BY sort_order ASC, created_at ASC, id ASC LIMIT 3', [id]);
    const stickers: Array<string> = [];
    try {
      while (rsPreview.goToNextRow()) {
        stickers.push(SpotBoxRepository.rowString(rsPreview, 'sticker_path'));
      }
    } finally {
      rsPreview.close();
    }
    const counts = (await SpotBoxRepository.statsForSpaceBoxes(store, '', id)).get(id);
    const summary: BoxSummary = {
      id: box.id,
      spaceId: box.spaceId,
      name: box.name,
      codeLabel: box.codeLabel, isLocked: box.isLocked, iconKey: box.iconKey, mapX: box.mapX, mapY: box.mapY,
      colorTag: box.colorTag,
      locationNote: box.locationNote,
      nfcUid: box.nfcUid,
      nfcBoundAt: box.nfcBoundAt,
      sortOrder: box.sortOrder,
      createdAt: box.createdAt,
      updatedAt: box.updatedAt,
      spaceName: spaceName,
      itemCount: counts?.itemCount ?? 0,
      alertCount: counts?.alertCount ?? 0,
      previewStickers: stickers
    };
    return summary;
  }

  static async insertBox(context: Context, entity: BoxEntity): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let txStarted: boolean = false;
      try {
        store.beginTransaction();
        txStarted = true;
        const parentSpace: SpaceEntity | null = await SpotBoxRepository.querySpaceById(store, entity.spaceId);
        if (parentSpace === null) {
          throw new Error('所属收纳处不存在或已被删除，无法添加收纳盒');
        }
        const nextOrder: number = await SpotBoxRepository.nextSortOrder(store, 'boxes', 'space_id', entity.spaceId);
        const ordered: BoxEntity = {
          id: entity.id,
          spaceId: entity.spaceId,
          name: entity.name,
          isLocked: entity.isLocked, iconKey: entity.iconKey, mapX: entity.mapX, mapY: entity.mapY, codeLabel: entity.codeLabel,
          colorTag: entity.colorTag,
          locationNote: entity.locationNote,
          nfcUid: entity.nfcUid,
          nfcBoundAt: entity.nfcBoundAt,
          sortOrder: nextOrder,
          createdAt: entity.createdAt,
          updatedAt: entity.updatedAt
        };
        await SpotBoxRepository.insertBoxRow(store, ordered);
        store.commit();
        txStarted = false;
      } catch (err) {
        if (txStarted) {
          try {
            store.rollBack();
          } catch (rollbackErr) {
            // 保留原始错误
          }
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(message);
      }
    });
  }

  static async updateBox(context: Context, entity: BoxEntity): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      await store.executeSql(
        'UPDATE boxes SET is_locked = ?, icon_key = COALESCE(?, icon_key), map_x = COALESCE(?, map_x), map_y = COALESCE(?, map_y), ' +
        'space_id = ?, name = ?, code_label = ?, color_tag = ?, location_note = ?, ' +
        'nfc_uid = ?, nfc_bound_at = ?, updated_at = ? WHERE id = ?',
        [entity.isLocked ?? 0, entity.iconKey ?? null, entity.mapX ?? null, entity.mapY ?? null,
          entity.spaceId, entity.name, entity.codeLabel, entity.colorTag, entity.locationNote,
          entity.nfcUid, entity.nfcBoundAt, entity.updatedAt, entity.id]);
    });
  }

  static async bindTargetNfc(context: Context, targetType: TagTargetType, targetId: string,
    uid: string, boundAt: number): Promise<NfcBindOutcome> {
    return OperationGate.runMutation(async () => {
      return SpotBoxRepository.bindTargetNfcInternal(context, targetType, targetId, uid, boundAt);
    });
  }

  private static async bindTargetNfcInternal(context: Context, targetType: TagTargetType, targetId: string,
    uid: string, boundAt: number): Promise<NfcBindOutcome> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const now: number = Date.now();
    let migratedFromName: string = '';
    let migratedFromType: number = -1;

    if (uid.length > 0) {
      const rsSpace: relationalStore.ResultSet = await store.querySql(
        'SELECT id, name FROM spaces WHERE nfc_uid = ?', [uid]);
      try {
        while (rsSpace.goToNextRow()) {
          const foundId: string = SpotBoxRepository.rowString(rsSpace, 'id');
          if (!(targetType === TagTargetType.SPACE && foundId === targetId)) {
            migratedFromName = SpotBoxRepository.rowString(rsSpace, 'name');
            migratedFromType = TagTargetType.SPACE;
          }
        }
      } finally {
        rsSpace.close();
      }
      if (migratedFromName.length === 0) {
        const rsBox: relationalStore.ResultSet = await store.querySql(
          'SELECT id, name FROM boxes WHERE nfc_uid = ?', [uid]);
        try {
          while (rsBox.goToNextRow()) {
            const foundId: string = SpotBoxRepository.rowString(rsBox, 'id');
            if (!(targetType === TagTargetType.BOX && foundId === targetId)) {
              migratedFromName = SpotBoxRepository.rowString(rsBox, 'name');
              migratedFromType = TagTargetType.BOX;
            }
          }
        } finally {
          rsBox.close();
        }
      }
    }

    store.beginTransaction();
    try {
      if (uid.length > 0) {
        await store.executeSql(
          'UPDATE spaces SET nfc_uid = \'\', nfc_bound_at = 0, updated_at = ? WHERE nfc_uid = ?',
          [now, uid]);
        await store.executeSql(
          'UPDATE boxes SET nfc_uid = \'\', nfc_bound_at = 0, updated_at = ? WHERE nfc_uid = ?',
          [now, uid]);
      }
      if (targetType === TagTargetType.SPACE) {
        await store.executeSql(
          'UPDATE spaces SET nfc_uid = ?, nfc_bound_at = ?, updated_at = ? WHERE id = ?',
          [uid, boundAt, now, targetId]);
      } else {
        await store.executeSql(
          'UPDATE boxes SET nfc_uid = ?, nfc_bound_at = ?, updated_at = ? WHERE id = ?',
          [uid, boundAt, now, targetId]);
      }
      store.commit();
    } catch (err) {
      store.rollBack();
      const message: string = err instanceof Error ? err.message : '数据库事务失败';
      throw new Error(message);
    }

    const outcome: NfcBindOutcome = {
      migratedFromName: migratedFromName,
      migratedFromType: migratedFromType
    };
    return outcome;
  }

  static async unbindTargetNfc(context: Context, targetType: TagTargetType, targetId: string): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      const now: number = Date.now();
      if (targetType === TagTargetType.SPACE) {
        await store.executeSql(
          'UPDATE spaces SET nfc_uid = \'\', nfc_bound_at = 0, updated_at = ? WHERE id = ?',
          [now, targetId]);
      } else {
        await store.executeSql(
          'UPDATE boxes SET nfc_uid = \'\', nfc_bound_at = 0, updated_at = ? WHERE id = ?',
          [now, targetId]);
      }
    });
  }

  static async updateBoxNfc(context: Context, boxId: string, uid: string, boundAt: number): Promise<NfcBindOutcome> {
    return SpotBoxRepository.bindTargetNfc(context, TagTargetType.BOX, boxId, uid, boundAt);
  }

  /**
   * 删除收纳盒：同一 SQLite 事务内写入最近删除记录并删除活跃数据，保留原收纳处 ID 供恢复校验。
   */
  static async deleteBoxCascade(context: Context, boxId: string,
    expectedSignature: string): Promise<DeleteAttemptResult> {
    return OperationGate.runMutation(async (): Promise<DeleteAttemptResult> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      store.beginTransaction();
      try {
        const box: BoxEntity | null = await SpotBoxRepository.queryBoxById(store, boxId);
        if (box === null) {
          store.rollBack();
          return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.NOT_FOUND, '收纳盒不存在或已被删除', null, null);
        }
        const space: SpaceEntity | null = await SpotBoxRepository.querySpaceById(store, box.spaceId);
        const items: Array<ItemEntity> = await SpotBoxRepository.queryItemsByBox(store, boxId);
        const latestPreview: DeletePreview = buildBoxDeletePreview(box, space, items);
        const latestSignature: string = computeBoxDeleteSignature(box, space, items);
        if (latestSignature !== expectedSignature) {
          store.rollBack();
          return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.SIGNATURE_MISMATCH,
            '确认期间数据已发生变化，已更新删除影响范围，请核对后再次确认', null, latestPreview);
        }
        const payload: DeletedPayload = { spaces: [], boxes: [box], items: items };
        const record: DeletedRecordEntity | null = buildDeletedRecordData(
          IdUtil.uuid(), DeleteKinds.BOX, payload, Date.now());
        if (record === null) {
          throw new Error('生成删除记录失败');
        }
        await SpotBoxRepository.insertDeletedRecordRow(store, record);
        await store.executeSql('DELETE FROM items WHERE box_id = ?', [boxId]);
        await store.executeSql('DELETE FROM boxes WHERE id = ?', [boxId]);
        await SpotBoxRepository.normalizeScopeOrder(store, 'box', box.spaceId);
        store.commit();
        return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.OK, '', record, null);
      } catch (err) {
        try {
          store.rollBack();
        } catch (rollbackErr) {
          // 保留原始错误
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(message);
      }
    });
  }

  static async listItemsByBox(context: Context, boxId: string): Promise<Array<ItemEntity>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM items WHERE box_id = ? ORDER BY sort_order ASC, created_at ASC, id ASC', [boxId]);
    const list: Array<ItemEntity> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.readItem(rs));
    }
    rs.close();
    return list;
  }

  static async getItem(context: Context, id: string): Promise<ItemEntity | null> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql('SELECT * FROM items WHERE id = ?', [id]);
    let result: ItemEntity | null = null;
    if (rs.goToNextRow()) {
      result = SpotBoxRepository.readItem(rs);
    }
    rs.close();
    return result;
  }

  static async canIntake(context: Context, id: string): Promise<boolean> {
    const store = await RdbHelper.getStore(context);
    const box = await SpotBoxRepository.queryBoxById(store, id);
    if (!box) return false;
    const space = await SpotBoxRepository.querySpaceById(store, box.spaceId);
    return !!space && (box.isLocked !== 1 || PrivacyLockPrefsService.unlocked('box:' + id)) &&
      (space.isLocked !== 1 || PrivacyLockPrefsService.unlocked('space:' + box.spaceId));
  }

  static async insertItemsBatch(context: Context, boxId: string, drafts: IntakeDraft[],
    session: IntakeSession = new IntakeSession()): Promise<void> {
    if (!validBatch(drafts)) throw new Error('请检查待入库队列');
    const rows: IntakeDraft[] = JSON.parse(JSON.stringify(drafts)) as IntakeDraft[];
    await OperationGate.runMutation(async (): Promise<void> => {
      session.check();
      const store = await RdbHelper.getStore(context);
      if (!await SpotBoxRepository.canIntake(context, boxId)) throw new Error('收纳盒已删除或锁定');
      const tokens: string[] = [];
      const paths: string[] = [];
      const created: string[] = [];
      for (const row of rows) {
        session.check();
        if (await SpotBoxRepository.queryItemById(store, row.id)) throw new Error('物品已入库，请返回核对');
        const token = IdUtil.uuid();
        tokens.push(token);
        paths.push(StickerPipelineService.plannedPath(context, token, false),
          StickerPipelineService.plannedPath(context, token, true));
      }
      // 在复制前持久化回收意图。中断或磁盘写满时，启动维护仍可按引用安全回收。
      const slots = paths.map((_p: string) => '(?, ' + Date.now() + ')').join(',');
      await store.executeSql('INSERT INTO sticker_cleanup_queue (rel_path, created_at) VALUES ' + slots, paths);
      let started = false;
      try {
        store.beginTransaction();
        started = true;
        const order = await SpotBoxRepository.nextSortOrder(store, 'items', 'box_id', boxId);
        const now = Date.now();
        for (let i = 0; i < rows.length; i++) {
          const row = rows[i];
          session.check();
          const name = draftName(row, i);
          const category = categoryName(row.category);
          if (!category || name.length > BackupLimits.MAX_NAME_LENGTH || !Number.isInteger(row.quantity) ||
            row.quantity < 1 || row.quantity > BackupLimits.MAX_QUANTITY) throw new Error('请检查名称、分类和数量');
          const item: ItemEntity = {
            id: row.id, name: name, boxId: boxId, category: category, quantity: row.quantity,
            stickerPath: StickerPipelineService.commitStagedMedia(context, row.png,
              PathConstants.STICKER_DIR, 'item_', '.png', created, tokens[i]),
            stickerSourcePath: StickerPipelineService.commitStagedMedia(context, row.jpeg,
              PathConstants.STICKER_SOURCE_DIR, 'src_', '.jpg', created, tokens[i]),
            stickerStyleJson: row.style, isFallbackSticker: row.fallback, expiryDate: row.expiryDate,
            remindDays: 30, note: '', sortOrder: order + i, createdAt: now, updatedAt: now
          };
          await SpotBoxRepository.insertItemRow(store, item);
        }
        await store.executeSql('DELETE FROM sticker_cleanup_queue WHERE rel_path IN (' +
          paths.map((_p: string) => '?').join(',') + ')', paths);
        if (!await SpotBoxRepository.canIntake(context, boxId)) throw new Error('收纳盒已锁定');
        session.check();
        store.commit();
      } catch (err) {
        let rolledBack = !started;
        if (started) {
          try { store.rollBack(); rolledBack = true; } catch {}
        }
        // 同一连接可能仍可读到未提交行。不能把它当作成功，也不能在此时删除正式文件。
        if (!rolledBack) {
          session.markUncertain();
          throw new Error('无法确认入库结果，已暂停重试。退出将清除草稿，请重启后核对收纳盒');
        }
        try { await SpotBoxRepository.processStickerCleanupQueueInternal(context); } catch {
          console.warn('批量入库媒体将在下次启动时重试清理');
        }
        throw new Error(err instanceof Error ? err.message : '批量入库失败，请重试');
      }
      for (const row of rows) DataChangeSignal.markItemSaved(boxId, row.id);
    });
  }

  static async insertItem(context: Context, entity: ItemEntity): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let txStarted: boolean = false;
      try {
        store.beginTransaction();
        txStarted = true;
        const parentBox: BoxEntity | null = await SpotBoxRepository.queryBoxById(store, entity.boxId);
        if (parentBox === null) {
          throw new Error('所属收纳盒不存在或已被删除，无法添加物品');
        }
        const nextOrder: number = await SpotBoxRepository.nextSortOrder(store, 'items', 'box_id', entity.boxId);
        const ordered: ItemEntity = {
          id: entity.id,
          boxId: entity.boxId,
          name: entity.name,
          tagsJson: entity.tagsJson, attachmentsJson: entity.attachmentsJson,
          stickerStyleJson: entity.stickerStyleJson, stickerSourcePath: entity.stickerSourcePath,
          category: entity.category,
          quantity: entity.quantity,
          stickerPath: entity.stickerPath,
          isFallbackSticker: entity.isFallbackSticker,
          minQuantity: entity.minQuantity,
          paoMonths: entity.paoMonths,
          openedAt: entity.openedAt,
          loanStatus: entity.loanStatus,
          loanTo: entity.loanTo,
          loanDueAt: entity.loanDueAt,
          expiryDate: entity.expiryDate,
          remindDays: entity.remindDays,
          note: entity.note,
          sortOrder: nextOrder,
          createdAt: entity.createdAt,
          updatedAt: entity.updatedAt
        };
        await SpotBoxRepository.insertItemRow(store, ordered);
        if (!await SpotBoxRepository.canIntake(context, entity.boxId)) throw new Error('请重新解锁收纳盒');
        store.commit();
        txStarted = false;
      } catch (err) {
        if (txStarted) {
          try {
            store.rollBack();
          } catch (rollbackErr) {
            // 保留原始错误
          }
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(message);
      }
    });
  }

  static async batchUpdateCategoryRemindDays(context: Context, category: string, remindDays: number): Promise<number> {
    return OperationGate.runMutation(async (): Promise<number> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      store.beginTransaction();
      try {
        const values: relationalStore.ValuesBucket = {
          'remind_days': ExpiryReminderRules.clampRemindDays(remindDays),
          'updated_at': Date.now()
        };
        const filter = new relationalStore.RdbPredicates('items').equalTo('category', category);
        const count: number = await store.update(values, filter);
        store.commit();
        return count;
      } catch (err) {
        store.rollBack();
        throw new Error(err instanceof Error ? err.message : '更新分类提醒失败');
      }
    });
  }

  static async updateItem(context: Context, entity: ItemEntity, expectedTime?: number): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      SpotBoxRepository.validateInventory(entity);
      const current = await SpotBoxRepository.queryItemById(store, entity.id);
      if (!current) throw new Error('物品已删除，请重新打开');
      if (!matchesInventoryVersion(current, entity.boxId, expectedTime)) throw new Error('物品已变更，请重新打开核对');
      if (!await SpotBoxRepository.canIntake(context, current.boxId)) throw new Error('请重新解锁收纳盒');
      await store.executeSql(
        'UPDATE items SET tags_json = COALESCE(?, tags_json), attachments_json = COALESCE(?, attachments_json), sticker_source_path = COALESCE(?, sticker_source_path), sticker_style_json = COALESCE(?, sticker_style_json), ' +
        'name = ?, category = ?, quantity = ?, sticker_path = ?, is_fallback_sticker = ?, ' +
        'min_quantity = ?, pao_months = ?, opened_at = ?, loan_status = ?, loan_to = ?, loan_due_at = ?, ' +
        'expiry_date = ?, remind_days = ?, note = ?, updated_at = ? WHERE id = ?',
        [entity.tagsJson ?? null, entity.attachmentsJson ?? null, entity.stickerSourcePath ?? null, entity.stickerStyleJson ?? null,
          entity.name, entity.category, entity.quantity, entity.stickerPath, entity.isFallbackSticker,
          entity.minQuantity ?? current.minQuantity ?? 0,
          entity.paoMonths ?? current.paoMonths ?? 0,
          entity.openedAt ?? current.openedAt ?? 0,
          entity.loanStatus ?? current.loanStatus ?? 0,
          entity.loanTo ?? current.loanTo ?? '',
          entity.loanDueAt ?? current.loanDueAt ?? 0,
          entity.expiryDate, entity.remindDays, entity.note, entity.updatedAt, entity.id]);
    });
  }

  /**
   * 删除单个物品：同一 SQLite 事务内写入最近删除记录并删除活跃数据，贴纸文件保留。
   */
  static async deleteItem(context: Context, id: string, expectedSignature: string): Promise<DeleteAttemptResult> {
    return OperationGate.runMutation(async (): Promise<DeleteAttemptResult> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      store.beginTransaction();
      try {
        const item: ItemEntity | null = await SpotBoxRepository.queryItemById(store, id);
        if (item === null) {
          store.rollBack();
          return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.NOT_FOUND, '物品不存在或已被删除', null, null);
        }
        const box: BoxEntity | null = await SpotBoxRepository.queryBoxById(store, item.boxId);
        let space: SpaceEntity | null = null;
        if (box !== null) {
          space = await SpotBoxRepository.querySpaceById(store, box.spaceId);
        }
        const latestPreview: DeletePreview = buildItemDeletePreview(item, box, space);
        const latestSignature: string = computeItemDeleteSignature(item, box, space);
        if (latestSignature !== expectedSignature) {
          store.rollBack();
          return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.SIGNATURE_MISMATCH,
            '确认期间数据已发生变化，已更新删除影响范围，请核对后再次确认', null, latestPreview);
        }
        const payload: DeletedPayload = { spaces: [], boxes: [], items: [item] };
        const record: DeletedRecordEntity | null = buildDeletedRecordData(
          IdUtil.uuid(), DeleteKinds.ITEM, payload, Date.now());
        if (record === null) {
          throw new Error('生成删除记录失败');
        }
        await SpotBoxRepository.insertDeletedRecordRow(store, record);
        await store.executeSql('DELETE FROM items WHERE id = ?', [id]);
        await SpotBoxRepository.normalizeScopeOrder(store, 'item', item.boxId);
        store.commit();
        return SpotBoxRepository.deleteAttempt(DeleteAttemptReasons.OK, '', record, null);
      } catch (err) {
        try {
          store.rollBack();
        } catch (rollbackErr) {
          // 保留原始错误
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(message);
      }
    });
  }

  // -------------------------------------------------------------------------
  // 持久化排序与移动位置（全部通过 OperationGate + 单个 SQLite 事务）
  // -------------------------------------------------------------------------

  private static moveOutcome(success: boolean, code: string, message: string): MoveOutcome {
    const outcome: MoveOutcome = { success: success, code: code, message: message };
    return outcome;
  }

  private static sameIdOrder(left: Array<string>, right: Array<string>): boolean {
    if (left.length !== right.length) {
      return false;
    }
    for (let i = 0; i < left.length; i++) {
      if (left[i] !== right[i]) {
        return false;
      }
    }
    return true;
  }

  private static async scopeIds(store: relationalStore.RdbStore, scope: string,
    parentId: string): Promise<Array<string>> {
    let sql: string = '';
    if (scope === 'space') {
      sql = 'SELECT id FROM spaces ORDER BY sort_order ASC, created_at ASC, id ASC';
    } else if (scope === 'box') {
      sql = 'SELECT id FROM boxes WHERE space_id = ? ORDER BY sort_order ASC, created_at ASC, id ASC';
    } else {
      sql = 'SELECT id FROM items WHERE box_id = ? ORDER BY sort_order ASC, created_at ASC, id ASC';
    }
    const rs: relationalStore.ResultSet = scope === 'space'
      ? await store.querySql(sql)
      : await store.querySql(sql, [parentId]);
    const ids: Array<string> = [];
    try {
      while (rs.goToNextRow()) {
        ids.push(SpotBoxRepository.rowString(rs, 'id'));
      }
    } finally {
      rs.close();
    }
    return ids;
  }

  private static async writeScopeOrder(store: relationalStore.RdbStore, scope: string,
    ids: Array<string>): Promise<void> {
    let sql: string = '';
    if (scope === 'space') {
      sql = 'UPDATE spaces SET sort_order = ? WHERE id = ?';
    } else if (scope === 'box') {
      sql = 'UPDATE boxes SET sort_order = ? WHERE id = ?';
    } else {
      sql = 'UPDATE items SET sort_order = ? WHERE id = ?';
    }
    for (let i = 0; i < ids.length; i++) {
      await store.executeSql(sql, [i, ids[i]]);
    }
  }

  /** 将某个父级集合的 sort_order 重新写为连续的 0..n-1（保持当前排序顺序） */
  private static async normalizeScopeOrder(store: relationalStore.RdbStore, scope: string,
    parentId: string): Promise<void> {
    const ids: Array<string> = await SpotBoxRepository.scopeIds(store, scope, parentId);
    await SpotBoxRepository.writeScopeOrder(store, scope, ids);
  }

  static async reorderSpaces(context: Context, orderedIds: Array<string>): Promise<MoveOutcome> {
    return SpotBoxRepository.reorderScope(context, 'space', '', orderedIds);
  }

  static async reorderBoxes(context: Context, spaceId: string,
    orderedIds: Array<string>): Promise<MoveOutcome> {
    return SpotBoxRepository.reorderScope(context, 'box', spaceId, orderedIds);
  }

  static async reorderItems(context: Context, boxId: string,
    orderedIds: Array<string>): Promise<MoveOutcome> {
    return SpotBoxRepository.reorderScope(context, 'item', boxId, orderedIds);
  }

  private static async reorderScope(context: Context, scope: string, parentId: string,
    orderedIds: Array<string>): Promise<MoveOutcome> {
    return OperationGate.runMutation(async (): Promise<MoveOutcome> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let txStarted: boolean = false;
      try {
        store.beginTransaction();
        txStarted = true;
        if (scope !== 'space') {
          const parentExists: boolean = await SpotBoxRepository.scopeParentExists(store, scope, parentId);
          if (!parentExists) {
            store.rollBack();
            txStarted = false;
            return SpotBoxRepository.moveOutcome(false, 'parent_missing', '所属位置不存在或已被删除，无法保存排序');
          }
        }
        const activeIds: Array<string> = await SpotBoxRepository.scopeIds(store, scope, parentId);
        if (!SortOrderRules.isCompleteOrder(activeIds, orderedIds)) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'invalid_order', '数据已发生变化，请重新调整排序');
        }
        if (!SpotBoxRepository.sameIdOrder(activeIds, orderedIds)) {
          await SpotBoxRepository.writeScopeOrder(store, scope, orderedIds);
        }
        store.commit();
        txStarted = false;
        return SpotBoxRepository.moveOutcome(true, 'ok', '排序已保存');
      } catch (err) {
        if (txStarted) {
          try {
            store.rollBack();
          } catch (rollbackErr) {
            // 保留原始异常
          }
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        return SpotBoxRepository.moveOutcome(false, 'transaction_failed', `保存排序失败：${message}`);
      }
    });
  }

  private static async scopeParentExists(store: relationalStore.RdbStore, scope: string,
    parentId: string): Promise<boolean> {
    let sql: string = '';
    if (scope === 'box') {
      sql = 'SELECT id FROM spaces WHERE id = ?';
    } else {
      sql = 'SELECT id FROM boxes WHERE id = ?';
    }
    const rs: relationalStore.ResultSet = await store.querySql(sql, [parentId]);
    let exists: boolean = false;
    try {
      exists = rs.goToNextRow();
    } finally {
      rs.close();
    }
    return exists;
  }

  static async moveSpaceToEdge(context: Context, spaceId: string, toTop: boolean): Promise<MoveOutcome> {
    return SpotBoxRepository.moveInScope(context, 'space', '', spaceId, toTop);
  }

  static async moveBoxToEdge(context: Context, spaceId: string, boxId: string,
    toTop: boolean): Promise<MoveOutcome> {
    return SpotBoxRepository.moveInScope(context, 'box', spaceId, boxId, toTop);
  }

  static async moveItemToEdge(context: Context, boxId: string, itemId: string,
    toTop: boolean): Promise<MoveOutcome> {
    return SpotBoxRepository.moveInScope(context, 'item', boxId, itemId, toTop);
  }

  static async moveSpaceStep(context: Context, spaceId: string, delta: number): Promise<MoveOutcome> {
    return SpotBoxRepository.moveInScopeStep(context, 'space', '', spaceId, delta);
  }

  static async moveBoxStep(context: Context, spaceId: string, boxId: string, delta: number): Promise<MoveOutcome> {
    return SpotBoxRepository.moveInScopeStep(context, 'box', spaceId, boxId, delta);
  }

  static async moveItemStep(context: Context, boxId: string, itemId: string, delta: number): Promise<MoveOutcome> {
    return SpotBoxRepository.moveInScopeStep(context, 'item', boxId, itemId, delta);
  }

  private static async moveInScope(context: Context, scope: string, parentId: string, targetId: string,
    toTop: boolean): Promise<MoveOutcome> {
    return OperationGate.runMutation(async (): Promise<MoveOutcome> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let txStarted: boolean = false;
      try {
        store.beginTransaction();
        txStarted = true;
        const ids: Array<string> = await SpotBoxRepository.scopeIds(store, scope, parentId);
        if (ids.indexOf(targetId) < 0) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'not_found', '目标不存在或已被删除，请刷新后重试');
        }
        const next: Array<string> = toTop
          ? SortOrderRules.moveTop(ids, targetId)
          : SortOrderRules.moveBottom(ids, targetId);
        if (!SpotBoxRepository.sameIdOrder(ids, next)) {
          await SpotBoxRepository.writeScopeOrder(store, scope, next);
        }
        store.commit();
        txStarted = false;
        return SpotBoxRepository.moveOutcome(true, 'ok', toTop ? '已移到顶部' : '已移到底部');
      } catch (err) {
        if (txStarted) {
          try {
            store.rollBack();
          } catch (rollbackErr) {
            // 保留原始异常
          }
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        return SpotBoxRepository.moveOutcome(false, 'transaction_failed', `移动失败：${message}`);
      }
    });
  }

  private static async moveInScopeStep(context: Context, scope: string, parentId: string, targetId: string,
    delta: number): Promise<MoveOutcome> {
    return OperationGate.runMutation(async (): Promise<MoveOutcome> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let txStarted: boolean = false;
      try {
        store.beginTransaction();
        txStarted = true;
        const ids: Array<string> = await SpotBoxRepository.scopeIds(store, scope, parentId);
        if (ids.indexOf(targetId) < 0) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'not_found', '目标不存在或已被删除，请刷新后重试');
        }
        const next: Array<string> = SortOrderRules.moveStep(ids, targetId, delta);
        if (!SpotBoxRepository.sameIdOrder(ids, next)) {
          await SpotBoxRepository.writeScopeOrder(store, scope, next);
        }
        store.commit();
        txStarted = false;
        return SpotBoxRepository.moveOutcome(true, 'ok', delta < 0 ? '已上移' : '已下移');
      } catch (err) {
        if (txStarted) {
          try {
            store.rollBack();
          } catch (rollbackErr) {
            // 保留原始异常
          }
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        return SpotBoxRepository.moveOutcome(false, 'transaction_failed', `移动失败：${message}`);
      }
    });
  }

  /**
   * 移动收纳盒到另一个收纳处：保留原 ID、贴纸、物品与 NFC 绑定，只更新 space_id 与排序；
   * 源收纳处与目标收纳处的 sort_order 在同一事务内重新编号。
   */
  static async moveBoxToSpace(context: Context, boxId: string, targetSpaceId: string): Promise<MoveOutcome> {
    return OperationGate.runMutation(async (): Promise<MoveOutcome> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let txStarted: boolean = false;
      try {
        store.beginTransaction();
        txStarted = true;
        const box: BoxEntity | null = await SpotBoxRepository.queryBoxById(store, boxId);
        if (box === null) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'not_found', '收纳盒不存在或已被删除');
        }
        if (box.spaceId === targetSpaceId) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'same_parent', '该收纳盒已在这个收纳处');
        }
        const targetSpace: SpaceEntity | null = await SpotBoxRepository.querySpaceById(store, targetSpaceId);
        if (targetSpace === null) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'target_missing', '目标收纳处不存在或已被删除，请重新选择');
        }
        const sourceIds: Array<string> = await SpotBoxRepository.scopeIds(store, 'box', box.spaceId);
        const remaining: Array<string> = [];
        for (let i = 0; i < sourceIds.length; i++) {
          if (sourceIds[i] !== boxId) {
            remaining.push(sourceIds[i]);
          }
        }
        await SpotBoxRepository.writeScopeOrder(store, 'box', remaining);
        const targetIds: Array<string> = await SpotBoxRepository.scopeIds(store, 'box', targetSpaceId);
        await SpotBoxRepository.writeScopeOrder(store, 'box', targetIds);
        const now: number = Date.now();
        await store.executeSql(
          'UPDATE boxes SET space_id = ?, map_x = -1, map_y = -1, sort_order = ?, updated_at = ? WHERE id = ?',
          [targetSpaceId, targetIds.length, now, boxId]);
        store.commit();
        txStarted = false;
        return SpotBoxRepository.moveOutcome(true, 'ok', `已将「${box.name}」移动到「${targetSpace.name}」`);
      } catch (err) {
        if (txStarted) {
          try {
            store.rollBack();
          } catch (rollbackErr) {
            // 保留原始异常
          }
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        return SpotBoxRepository.moveOutcome(false, 'transaction_failed', `移动失败：${message}`);
      }
    });
  }

  /**
   * 移动物品到另一个收纳盒：保留原 ID、数量、图片、备注、分类、有效期与 NFC 标签，只更新 box_id 与排序；
   * 源收纳盒与目标收纳盒的 sort_order 在同一事务内重新编号。
   */
  static async moveItemToBox(context: Context, itemId: string, targetBoxId: string,
    requireUnlocked: boolean = false, expectedSourceId: string = ''): Promise<MoveOutcome> {
    return OperationGate.runMutation(async (): Promise<MoveOutcome> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let txStarted: boolean = false;
      try {
        store.beginTransaction();
        txStarted = true;
        const item: ItemEntity | null = await SpotBoxRepository.queryItemById(store, itemId);
        if (item === null) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'not_found', '物品不存在或已被删除');
        }
        if (item.boxId === targetBoxId) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'same_parent', '该物品已在这个收纳盒');
        }
        const targetBox: BoxEntity | null = await SpotBoxRepository.queryBoxById(store, targetBoxId);
        if (targetBox === null) {
          store.rollBack();
          txStarted = false;
          return SpotBoxRepository.moveOutcome(false, 'target_missing', '目标收纳盒不存在或已被删除，请重新选择');
        }
        if (requireUnlocked) {
          const rs = await store.querySql('SELECT COUNT(*) FROM boxes b JOIN spaces s ON s.id=b.space_id ' +
            'WHERE b.id IN (?, ?) AND b.is_locked=0 AND s.is_locked=0', [item.boxId, targetBoxId]);
          let allowed = false;
          try {
            allowed = rs.goToNextRow() && rs.getLong(0) === 2 && (!expectedSourceId || item.boxId === expectedSourceId);
          } finally {
            rs.close();
          }
          if (!allowed) {
            store.rollBack();
            txStarted = false;
            return SpotBoxRepository.moveOutcome(false, 'locked', '收纳位置已变化或锁定，无法拖放');
          }
        }
        const sourceIds: Array<string> = await SpotBoxRepository.scopeIds(store, 'item', item.boxId);
        const remaining: Array<string> = [];
        for (let i = 0; i < sourceIds.length; i++) {
          if (sourceIds[i] !== itemId) {
            remaining.push(sourceIds[i]);
          }
        }
        await SpotBoxRepository.writeScopeOrder(store, 'item', remaining);
        const targetIds: Array<string> = await SpotBoxRepository.scopeIds(store, 'item', targetBoxId);
        await SpotBoxRepository.writeScopeOrder(store, 'item', targetIds);
        const now: number = Date.now();
        await store.executeSql(
          'UPDATE items SET box_id = ?, sort_order = ?, updated_at = ? WHERE id = ?',
          [targetBoxId, targetIds.length, now, itemId]);
        store.commit();
        txStarted = false;
        return SpotBoxRepository.moveOutcome(true, 'ok', `已将「${item.name}」移动到「${targetBox.name}」`);
      } catch (err) {
        if (txStarted) {
          try {
            store.rollBack();
          } catch (rollbackErr) {
            // 保留原始异常
          }
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        return SpotBoxRepository.moveOutcome(false, 'transaction_failed', `移动失败：${message}`);
      }
    });
  }

  static async countItems(context: Context, boxId: string): Promise<number> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT COUNT(*) AS cnt FROM items WHERE box_id = ?', [boxId]);
    let count: number = 0;
    if (rs.goToNextRow()) {
      count = SpotBoxRepository.rowLong(rs, 'cnt');
    }
    rs.close();
    return count;
  }

  static async countAlerts(context: Context, boxId: string): Promise<number> {
    if (!boxId) return 0;
    const store = await RdbHelper.getStore(context);
    return (await SpotBoxRepository.statsForSpaceBoxes(store, '', boxId)).get(boxId)?.alertCount ?? 0;
  }

  static async previewStickers(context: Context, boxId: string): Promise<Array<string>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT sticker_path FROM items WHERE box_id = ? AND sticker_path != \'\' ORDER BY sort_order ASC, created_at ASC, id ASC LIMIT 3',
      [boxId]);
    const list: Array<string> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.rowString(rs, 'sticker_path'));
    }
    rs.close();
    return list;
  }

  static async listCategories(context: Context): Promise<CategoryEntity[]> {
    const store = await RdbHelper.getStore(context);
    const rs = await store.querySql('SELECT * FROM categories ORDER BY sort_order, name');
    const list: CategoryEntity[] = [];
    try {
      while (rs.goToNextRow()) {
        list.push({ id: rs.getString(0), name: rs.getString(1), color: rs.getString(2), iconKey: rs.getString(3),
          defaultRemindDays: rs.getLong(4), isBuiltin: rs.getLong(5), sortOrder: rs.getLong(6),
          createdAt: rs.getLong(7), updatedAt: rs.getLong(8) });
      }
    } finally {
      rs.close();
    }
    return list;
  }

  private static async insertCategory(store: relationalStore.RdbStore, c: CategoryEntity): Promise<void> {
    await store.executeSql('INSERT INTO categories VALUES (?,?,?,?,?,?,?,?,?)',
      [c.id, c.name, c.color, c.iconKey, c.defaultRemindDays, c.isBuiltin, c.sortOrder, c.createdAt, c.updatedAt]);
  }

  static async createCategory(context: Context, c: CategoryEntity): Promise<void> {
    await OperationGate.runMutation(async () => {
      if (!categoryName(c.name) || !validDays(c.defaultRemindDays) || c.isBuiltin !== 0 ||
        !/^#[a-fA-F0-9]{6}$/.test(c.color) || !c.id || !c.iconKey) throw new Error('分类无效');
      c.name = categoryName(c.name);
      await SpotBoxRepository.insertCategory(await RdbHelper.getStore(context), c);
    });
  }

  static async updateCategory(context: Context, c: CategoryEntity): Promise<string[]> {
    return SpotBoxRepository.changeCategory(context, c.id, categoryName(c.name), c);
  }

  static async deleteCategory(context: Context, id: string, target: string = '其他'): Promise<string[]> {
    return SpotBoxRepository.changeCategory(context, id, target);
  }

  private static async changeCategory(context: Context, id: string, name: string, edit?: CategoryEntity): Promise<string[]> {
    return OperationGate.runMutation(async (): Promise<string[]> => {
      const store = await RdbHelper.getStore(context);
      store.beginTransaction();
      try {
        const list = await SpotBoxRepository.listCategories(context);
        const old = list.find((c: CategoryEntity) => c.id === id);
        if (!old || !name) throw new Error('分类不存在');
        if (edit) {
          if (old.isBuiltin === 1 && name !== old.name) throw new Error('内置分类名称不可修改');
          if (!validDays(edit.defaultRemindDays) || !/^#[a-fA-F0-9]{6}$/.test(edit.color) || !edit.iconKey) throw new Error('提醒天数无效');
          await store.executeSql('UPDATE categories SET name=?, color=?, icon_key=?, default_remind_days=?, updated_at=? WHERE id=?',
            [name, edit.color, edit.iconKey, edit.defaultRemindDays, Date.now(), id]);
        } else if (old.isBuiltin || !list.some((c: CategoryEntity) => c.id !== id && c.name === name)) {
          throw new Error('无法迁移分类');
        }
        if (name !== old.name) {
          await store.executeSql('UPDATE items SET category=?, updated_at=? WHERE category=?', [name, Date.now(), old.name]);
        }
        if (!edit) await store.executeSql('DELETE FROM categories WHERE id=?', [id]);
        store.commit();
        return [old.name, name];
      } catch (err) {
        store.rollBack();
        throw new Error('分类修改失败，请检查名称和目标');
      }
    });
  }

  static async listAllTags(context: Context): Promise<TagCount[]> {
    const store = await RdbHelper.getStore(context);
    const rs = await store.querySql('SELECT i.tags_json FROM items i JOIN boxes b ON b.id=i.box_id '+
      'JOIN spaces s ON s.id=b.space_id WHERE b.is_locked=0 AND s.is_locked=0');
    const counts = new Map<string, number>();
    try {
      while (rs.goToNextRow()) {
        for (const tag of decodeTagsJson(rs.getString(0))) counts.set(tag, (counts.get(tag) ?? 0) + 1);
      }
    } finally {
      rs.close();
    }
    const result: TagCount[] = [];
    counts.forEach((count: number, tag: string) => { result.push({ tag: tag, count: count }); });
    return result.sort((a: TagCount, b: TagCount) => b.count - a.count || a.tag.localeCompare(b.tag));
  }

  static async searchItems(context: Context, keyword: string): Promise<Array<SearchHitItem>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const exact = keyword.startsWith('#');
    const tag = normalizeTags([keyword])[0] ?? '';
    if (exact && !tag) return [];
    const escaped: string = (exact ? JSON.stringify(tag) : keyword).replace(/\\/g, '\\\\').replace(/%/g, '\\%').replace(/_/g, '\\_');
    const like: string = `%${escaped}%`;
    const fields = ['i.name', 'i.category', 'i.note', 'b.name', 'b.location_note', 's.name'];
    const match = fields.map((field: string) => field + " LIKE ? ESCAPE '\\'").join(' OR ');
    const rs = await store.querySql(
      'SELECT * FROM (SELECT i.*, b.name AS box_name, b.code_label AS box_code, b.space_id AS space_id, ' +
      's.name AS space_name, (' + match + ') AS field_match FROM items i JOIN boxes b ON b.id = i.box_id ' +
      "JOIN spaces s ON s.id = b.space_id WHERE b.is_locked=0 AND s.is_locked=0) WHERE field_match OR tags_json LIKE ? ESCAPE '\\' ORDER BY name ASC",
      [like, like, like, like, like, like, like]);
    const hits: Array<SearchHitItem> = [];
    try {
      while (rs.goToNextRow()) {
        const item: ItemEntity = SpotBoxRepository.readItem(rs);
        if (exact || !SpotBoxRepository.rowLong(rs, 'field_match')) {
          const tags = decodeTagsJson(item.tagsJson);
          if (exact ? !tags.includes(tag) : !tags.some((value: string) => value.includes(keyword.toLowerCase()))) continue;
        }
        const hit: SearchHitItem = {
          item: item,
          boxId: SpotBoxRepository.rowString(rs, 'box_id'),
          boxName: SpotBoxRepository.rowString(rs, 'box_name'),
          boxCode: SpotBoxRepository.rowString(rs, 'box_code'),
          spaceId: SpotBoxRepository.rowString(rs, 'space_id'),
          spaceName: SpotBoxRepository.rowString(rs, 'space_name'),
          expiryLevel: DateUtil.levelOf(effectiveExpiryDate(item), item.remindDays),
          daysLeft: DateUtil.daysLeft(effectiveExpiryDate(item))
        };
        hits.push(hit);
      }
    } finally { rs.close(); }
    return hits;
  }

  static async adjustItemQuantity(context: Context, itemId: string, delta: number): Promise<void> {
    const op = new InventoryChange(itemId);
    op.delta = delta;
    await SpotBoxRepository.applyInventory(context, [op]);
  }

  static async updateItemLoan(context: Context, itemId: string, loanStatus: number, loanTo: string,
    loanDueAt: number, publicOnly: boolean = false): Promise<void> {
    const op = new InventoryChange(itemId);
    op.loanStatus = loanStatus;
    op.loanTo = loanTo;
    op.loanDueAt = loanDueAt;
    op.publicOnly = publicOnly;
    await SpotBoxRepository.applyInventory(context, [op]);
  }

  static async batchRestockItems(context: Context, updates: RestockUpdate[]): Promise<void> {
    await SpotBoxRepository.applyInventory(context, updates.map((u: RestockUpdate) => {
      if (!(u.addQuantity > 0)) throw new Error('补货数量无效');
      const op = new InventoryChange(u.itemId);
      op.delta = u.addQuantity;
      op.publicOnly = true;
      return op;
    }));
  }

  static async batchMoveItems(context: Context, itemIds: string[], targetBoxId: string): Promise<void> {
    if (!targetBoxId) throw new Error('请选择目标收纳盒');
    await SpotBoxRepository.applyInventory(context, itemIds.map((id: string) => {
      const op = new InventoryChange(id);
      op.targetBoxId = targetBoxId;
      return op;
    }));
  }

  static async batchUpdateItemsCategory(context: Context, itemIds: string[], category: string): Promise<void> {
    await SpotBoxRepository.applyInventory(context, itemIds.map((id: string) => {
      const op = new InventoryChange(id);
      op.category = category;
      return op;
    }));
  }

  static async batchUpdateItemsExpiry(context: Context, itemIds: string[], expiryDate: number,
    remindDays: number): Promise<void> {
    await SpotBoxRepository.applyInventory(context, itemIds.map((id: string) => {
      const op = new InventoryChange(id);
      op.expiryDate = expiryDate;
      op.remindDays = remindDays;
      return op;
    }));
  }

  static async batchDeleteItems(context: Context, itemIds: string[], signatures: string[]): Promise<void> {
    if (itemIds.length !== signatures.length || signatures.some((s: string) => !s)) throw new Error('请重新核对删除件数');
    await SpotBoxRepository.applyInventory(context, itemIds.map((id: string, i: number) => {
      const op = new InventoryChange(id);
      op.deleteSignature = signatures[i];
      return op;
    }));
  }

  private static async applyChange(store: relationalStore.RdbStore, item: ItemEntity, op: InventoryChange,
    normalize: Set<string>): Promise<void> {
    const box = await SpotBoxRepository.queryBoxById(store, item.boxId);
    const space = box ? await SpotBoxRepository.querySpaceById(store, box.spaceId) : null;
    if (!box || !space || (op.publicOnly && !publicInventoryAllowed(box.isLocked ?? 0, space.isLocked ?? 0)) ||
      (box.isLocked === 1 && !PrivacyLockPrefsService.unlocked('box:' + box.id)) ||
      (space.isLocked === 1 && !PrivacyLockPrefsService.unlocked('space:' + space.id))) {
      throw new Error('请重新解锁收纳盒');
    }
    if (op.deleteSignature !== undefined) {
      if (computeItemDeleteSignature(item, box, space) !== op.deleteSignature) throw new Error('signature_mismatch');
      const payload: DeletedPayload = { spaces: [], boxes: [], items: [item] };
      const record = buildDeletedRecordData(IdUtil.uuid(), DeleteKinds.ITEM, payload, Date.now());
      if (!record) throw new Error('无法保存删除记录');
      await SpotBoxRepository.insertDeletedRecordRow(store, record);
      await store.executeSql('DELETE FROM items WHERE id = ?', [item.id]);
      normalize.add(item.boxId);
      return;
    }
    const values: relationalStore.ValuesBucket = { updated_at: Math.max(Date.now(), item.updatedAt + 1) };
    if (op.quantity !== undefined || op.delta !== undefined) {
      const n = op.quantity ?? (item.quantity + (op.delta ?? 0));
      if (!Number.isSafeInteger(n)) throw new Error('数量无效');
      values['quantity'] = Math.max(0, Math.min(BackupLimits.MAX_QUANTITY, n));
    }
    if (op.category !== undefined) {
      const category = categoryName(op.category);
      if (!category) throw new Error('分类名称无效');
      values['category'] = category;
    }
    if (op.expiryDate !== undefined) {
      if (!Number.isInteger(op.expiryDate) || op.expiryDate < 0 || op.expiryDate > BackupLimits.MAX_TIMESTAMP) {
        throw new Error('到期日无效');
      }
      values['expiry_date'] = op.expiryDate;
      values['remind_days'] = ExpiryReminderRules.clampRemindDays(op.remindDays ?? item.remindDays);
    }
    if (op.loanStatus !== undefined) {
      const due = op.loanDueAt ?? 0;
      if (![0, 1, 2].includes(op.loanStatus) || (op.loanTo ?? '').length > 64 ||
        !Number.isInteger(due) || due < 0 || due > BackupLimits.MAX_TIMESTAMP) throw new Error('借出信息无效');
      values['loan_status'] = op.loanStatus;
      values['loan_to'] = op.loanStatus ? (op.loanTo ?? '').trim() : '';
      values['loan_due_at'] = op.loanStatus && due ? DateUtil.startOfDay(due) : 0;
    }
    if (op.targetBoxId && op.targetBoxId !== item.boxId) {
      const target = await SpotBoxRepository.queryBoxById(store, op.targetBoxId);
      const parent = target ? await SpotBoxRepository.querySpaceById(store, target.spaceId) : null;
      if (!target || !parent || target.isLocked || parent.isLocked) throw new Error('目标盒已删除或锁定');
      values['box_id'] = target.id;
      values['sort_order'] = await SpotBoxRepository.nextSortOrder(store, 'items', 'box_id', target.id);
      normalize.add(item.boxId);
    }
    const changed = await store.update(values, new relationalStore.RdbPredicates('items').equalTo('id', item.id));
    if (changed !== 1) throw new Error('物品已变更，请重新核对');
  }

  static async applyInventory(context: Context, changes: InventoryChange[]): Promise<void> {
    if (!changes.length) return;
    await OperationGate.runMutation(async (): Promise<void> => {
      const store = await RdbHelper.getStore(context);
      const sources = new Map<string, string>();
      const normalize = new Set<string>();
      store.beginTransaction();
      try {
        for (const op of changes) {
          const item = await SpotBoxRepository.queryItemById(store, op.itemId);
          if (!item || sources.has(op.itemId) || !matchesInventoryVersion(item, op.sourceId, op.expectedTime)) {
            throw new Error('物品已变更，请重新核对');
          }
          sources.set(item.id, item.boxId);
          await SpotBoxRepository.applyChange(store, item, op, normalize);
        }
        for (const id of normalize) await SpotBoxRepository.normalizeScopeOrder(store, 'item', id);
        for (const source of new Set<string>(Array.from(sources.values()))) {
          if (!await SpotBoxRepository.canIntake(context, source)) throw new Error('收纳盒已锁定');
        }
        store.commit();
      } catch (err) {
        try { store.rollBack(); } catch {}
        throw new Error(err instanceof Error ? err.message : '变更未保存');
      }
      for (const op of changes) {
        const source = sources.get(op.itemId) ?? '';
        if (op.deleteSignature !== undefined) DataChangeSignal.markItemDeleted(source, op.itemId);
        else if (op.targetBoxId) DataChangeSignal.markItemMoved(source, op.targetBoxId);
        else DataChangeSignal.markItemSaved(source, op.itemId);
      }
    });
  }

  static async listPublicRestockItems(context: Context): Promise<SearchHitItem[]> {
    return sortRestockItems(await SpotBoxRepository.publicHits(context,
      '(i.quantity = 0 OR (i.min_quantity > 0 AND i.quantity <= i.min_quantity))'));
  }

  static async listPublicLoanItems(context: Context): Promise<SearchHitItem[]> {
    return sortLoanItems(await SpotBoxRepository.publicHits(context, 'i.loan_status IN (1,2)'));
  }

  static async listExpiryItems(context: Context): Promise<Array<SearchHitItem>> {
    const hits = await SpotBoxRepository.publicHits(context,
      '(i.expiry_date > 0 OR (i.opened_at > 0 AND i.pao_months > 0))');
    return hits.sort((a: SearchHitItem, b: SearchHitItem) =>
      effectiveExpiryDate(a.item) - effectiveExpiryDate(b.item) || a.item.id.localeCompare(b.item.id));
  }

  private static async publicHits(context: Context, condition: string): Promise<SearchHitItem[]> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT i.*, b.name AS box_name, b.code_label AS box_code, b.space_id AS space_id, ' +
      's.name AS space_name FROM items i JOIN boxes b ON b.id = i.box_id ' +
      'LEFT JOIN spaces s ON s.id = b.space_id WHERE b.is_locked=0 AND s.is_locked=0 AND ' + condition);
    const list: Array<SearchHitItem> = [];
    try {
      while (rs.goToNextRow()) {
        const item: ItemEntity = SpotBoxRepository.readItem(rs);
        const hit: SearchHitItem = {
          item: item,
          boxId: SpotBoxRepository.rowString(rs, 'box_id'),
          boxName: SpotBoxRepository.rowString(rs, 'box_name'),
          boxCode: SpotBoxRepository.rowString(rs, 'box_code'),
          spaceId: SpotBoxRepository.rowString(rs, 'space_id'),
          spaceName: SpotBoxRepository.rowString(rs, 'space_name'),
          expiryLevel: DateUtil.levelOf(effectiveExpiryDate(item), item.remindDays),
          daysLeft: DateUtil.daysLeft(effectiveExpiryDate(item))
        };
        list.push(hit);
      }
    } finally { rs.close(); }
    return list;
  }

  static async expiryStat(context: Context): Promise<ExpiryStat> {
    const items: Array<SearchHitItem> = await SpotBoxRepository.listExpiryItems(context);
    let expired: number = 0;
    let soon: number = 0;
    let safe: number = 0;
    for (let i = 0; i < items.length; i++) {
      const level: ExpiryLevel = items[i].expiryLevel;
      if (level === ExpiryLevel.EXPIRED) {
        expired++;
      } else if (level === ExpiryLevel.SOON) {
        soon++;
      } else {
        safe++;
      }
    }
    const stat: ExpiryStat = {
      expiredCount: expired,
      soonCount: soon,
      safeCount: safe,
      noneCount: 0,
      totalTracked: items.length
    };
    return stat;
  }

  static async allSpaces(context: Context): Promise<Array<SpaceEntity>> {
    return SpotBoxRepository.listSpaces(context);
  }

  static async allBoxes(context: Context): Promise<Array<BoxEntity>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM boxes ORDER BY space_id ASC, sort_order ASC, created_at ASC, id ASC');
    const list: Array<BoxEntity> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.readBox(rs));
    }
    rs.close();
    return list;
  }

  static async allItems(context: Context): Promise<Array<ItemEntity>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM items ORDER BY box_id ASC, sort_order ASC, created_at ASC, id ASC');
    const list: Array<ItemEntity> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.readItem(rs));
    }
    rs.close();
    return list;
  }

  static async replaceAll(context: Context, spaces: Array<SpaceEntity>, boxes: Array<BoxEntity>,
    items: Array<ItemEntity>): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      store.beginTransaction();
      try {
        await SpotBoxRepository.writeAllRows(store, spaces, boxes, items);
        store.commit();
      } catch (err) {
        store.rollBack();
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(message);
      }
    });
  }

  /**
   * 仅供备份恢复引擎在持有 OperationGate 备份独占锁时调用：
   * 在同一 SQLite 事务内替换业务数据并将持久化恢复记录推进到 DB_COMMITTED，
   * 使“数据是否已提交”与恢复记录状态严格原子一致。
   */
  static async replaceAllForRestore(context: Context, spaces: Array<SpaceEntity>, boxes: Array<BoxEntity>,
    items: Array<ItemEntity>, taskId: string, categories?: CategoryEntity[]): Promise<void> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    store.beginTransaction();
    try {
      await SpotBoxRepository.writeAllRows(store, spaces, boxes, items);
      if (categories) {
        await store.executeSql('DELETE FROM categories');
        for (const c of categories) await SpotBoxRepository.insertCategory(store, c);
      }
      await store.executeSql(
        'UPDATE restore_jobs SET progress = ?, updated_at = ?, error_message = \'\' WHERE task_id = ?',
        [RestoreProgress.DB_COMMITTED, Date.now(), taskId]);
      store.commit();
    } catch (err) {
      store.rollBack();
      const message: string = err instanceof Error ? err.message : '数据库事务失败';
      throw new Error(message);
    }
  }

  static async clearAll(context: Context): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      store.beginTransaction();
      try {
        await store.executeSql('DELETE FROM items');
        await store.executeSql('DELETE FROM boxes');
        await store.executeSql('DELETE FROM spaces');
        store.commit();
      } catch (err) {
        store.rollBack();
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(message);
      }
    });
  }

  static async saveFormBinding(context: Context, formId: string, dimension: string,
    formName: string = 'expiry_guard_widget', targetBoxId: string = '', targetSpaceId: string = ''): Promise<void> {
    const name = normalizeFormName(formName);
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      const rs: relationalStore.ResultSet = await store.querySql(
        'SELECT form_id FROM form_bindings WHERE form_id = ?', [formId]);
      const exists: boolean = rs.goToNextRow();
      rs.close();
      if (exists) {
        await store.executeSql('UPDATE form_bindings SET dimension = ?, form_name = ?, ' +
          "target_box_id = CASE WHEN form_name = ? AND ? = '' THEN target_box_id ELSE ? END, " +
          "target_space_id = CASE WHEN form_name = ? AND ? = '' THEN target_space_id ELSE ? END, " +
          'updated_at = ? WHERE form_id = ?',
          [dimension, name, name, targetBoxId, targetBoxId, name, targetBoxId, targetSpaceId, Date.now(), formId]);
      } else {
        const values: relationalStore.ValuesBucket = {
          'form_id': formId,
          'form_name': name, 'target_box_id': targetBoxId, 'target_space_id': targetSpaceId,
          'dimension': dimension,
          'updated_at': Date.now()
        };
        await store.insert('form_bindings', values);
      }
    });
  }

  static async updateFormBindingTarget(context: Context, formId: string, targetBoxId: string,
    targetSpaceId: string): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store = await RdbHelper.getStore(context);
      if (targetBoxId) {
        const box = await SpotBoxRepository.queryBoxById(store, targetBoxId);
        const space = await SpotBoxRepository.querySpaceById(store, targetSpaceId);
        if (!box || !space || box.spaceId !== space.id || isBoxEffectivelyLocked(box, [space])) {
          throw new Error('收纳盒已锁定或已删除');
        }
      }
      const values: relationalStore.ValuesBucket = {
        'target_box_id': targetBoxId,
        'target_space_id': targetBoxId ? targetSpaceId : '',
        'updated_at': Date.now()
      };
      const filter = new relationalStore.RdbPredicates('form_bindings')
        .equalTo('form_id', formId).equalTo('form_name', 'box_peek_widget');
      if (await store.update(values, filter) === 0) {
        throw new Error('卡片已移除');
      }
    });
  }

  static async listUnlockedBoxes(context: Context): Promise<BoxEntity[]> {
    const spaces = await SpotBoxRepository.listSpaces(context);
    const boxes = await SpotBoxRepository.allBoxes(context);
    return boxes.filter((box: BoxEntity) => spaces.some((s: SpaceEntity) => s.id === box.spaceId) &&
      !isBoxEffectivelyLocked(box, spaces));
  }

  static async boxPeek(context: Context, boxId: string): Promise<BoxPeekState> {
    if (!boxId) return buildBoxPeekState(null, false);
    const store = await RdbHelper.getStore(context);
    const box = await SpotBoxRepository.queryBoxById(store, boxId);
    if (!box) return buildBoxPeekState(null, false);
    const space = await SpotBoxRepository.querySpaceById(store, box.spaceId);
    if (!space || isBoxEffectivelyLocked(box, [space])) return buildBoxPeekState(box, true);
    return buildBoxPeekState(box, false, await SpotBoxRepository.listBoxPreviewStickers(context, box.id, 4));
  }

  static async removeFormBinding(context: Context, formId: string): Promise<void> {
    await OperationGate.runMutation(async () => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      await store.executeSql('DELETE FROM form_bindings WHERE form_id = ?', [formId]);
    });
  }

  // -------------------------------------------------------------------------
  // 持久化恢复记录（restore_jobs）：只在备份恢复引擎持有独占锁时读写
  // -------------------------------------------------------------------------

  private static readRestoreJob(rs: relationalStore.ResultSet): RestoreJobEntity {
    const job: RestoreJobEntity = {
      taskId: SpotBoxRepository.rowString(rs, 'task_id'),
      createdAt: SpotBoxRepository.rowLong(rs, 'created_at'),
      updatedAt: SpotBoxRepository.rowLong(rs, 'updated_at'),
      snapshotDir: SpotBoxRepository.rowString(rs, 'snapshot_dir'),
      sourceLabel: SpotBoxRepository.rowString(rs, 'source_label'),
      newStickerPaths: decodeStringArray(SpotBoxRepository.rowString(rs, 'new_sticker_paths')),
      cleanupCandidates: decodeStringArray(SpotBoxRepository.rowString(rs, 'cleanup_candidates')),
      progress: SpotBoxRepository.rowLong(rs, 'progress'),
      errorMessage: SpotBoxRepository.rowString(rs, 'error_message')
    };
    return job;
  }

  static async saveRestoreJob(context: Context, job: RestoreJobEntity): Promise<void> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const values: relationalStore.ValuesBucket = {
      'task_id': job.taskId,
      'created_at': job.createdAt,
      'updated_at': job.updatedAt,
      'snapshot_dir': job.snapshotDir,
      'source_label': job.sourceLabel,
      'new_sticker_paths': encodeStringArray(job.newStickerPaths),
      'cleanup_candidates': encodeStringArray(job.cleanupCandidates),
      'progress': job.progress,
      'error_message': job.errorMessage
    };
    await store.insert('restore_jobs', values);
  }

  static async updateRestoreJobProgress(context: Context, taskId: string, progress: number,
    errorMessage: string): Promise<void> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    await store.executeSql(
      'UPDATE restore_jobs SET progress = ?, updated_at = ?, error_message = ? WHERE task_id = ?',
      [progress, Date.now(), errorMessage, taskId]);
  }

  /**
   * 仅当任务仍处于未提交阶段（PREPARING / STICKERS_READY）时才允许改成 ABORTED / PREPARING，
   * 防止提交状态不确定时把已经 DB_COMMITTED 的记录降级。
   */
  static async updateRestoreJobProgressIfUncommitted(context: Context, taskId: string, progress: number,
    errorMessage: string): Promise<void> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    await store.executeSql(
      'UPDATE restore_jobs SET progress = ?, updated_at = ?, error_message = ? ' +
      'WHERE task_id = ? AND progress IN (?, ?)',
      [progress, Date.now(), errorMessage, taskId, RestoreProgress.PREPARING, RestoreProgress.STICKERS_READY]);
  }

  static async setRestoreJobErrorIfUncommitted(context: Context, taskId: string,
    errorMessage: string): Promise<void> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    await store.executeSql(
      'UPDATE restore_jobs SET updated_at = ?, error_message = ? WHERE task_id = ? AND progress IN (?, ?)',
      [Date.now(), errorMessage, taskId, RestoreProgress.PREPARING, RestoreProgress.STICKERS_READY]);
  }

  static async getRestoreJob(context: Context, taskId: string): Promise<RestoreJobEntity | null> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM restore_jobs WHERE task_id = ?', [taskId]);
    let job: RestoreJobEntity | null = null;
    if (rs.goToNextRow()) {
      job = SpotBoxRepository.readRestoreJob(rs);
    }
    rs.close();
    return job;
  }

  static async listRestoreJobs(context: Context): Promise<Array<RestoreJobEntity>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM restore_jobs ORDER BY created_at DESC');
    const list: Array<RestoreJobEntity> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.readRestoreJob(rs));
    }
    rs.close();
    return list;
  }

  static async deleteRestoreJob(context: Context, taskId: string): Promise<void> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    await store.executeSql('DELETE FROM restore_jobs WHERE task_id = ?', [taskId]);
  }

  static async pruneRestoreJobs(context: Context, keepTaskId: string): Promise<void> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    await store.executeSql(
      'DELETE FROM restore_jobs WHERE task_id != ? AND progress NOT IN (?, ?, ?)',
      [keepTaskId, RestoreProgress.PREPARING, RestoreProgress.STICKERS_READY, RestoreProgress.DB_COMMITTED]);
  }

  static async allStickerPaths(context: Context): Promise<string[]> {
    return collectStickerPaths(await SpotBoxRepository.allItems(context), await SpotBoxRepository.allSpaces(context));
  }

  /**
   * 最近删除记录中引用的所有贴纸路径（已去重）。
   */
  static async allDeletedStickerPaths(context: Context): Promise<Array<string>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql('SELECT sticker_paths_json FROM deleted_records');
    const all: Array<string> = [];
    try {
      while (rs.goToNextRow()) {
        const decoded: Array<string> = decodeStringArray(SpotBoxRepository.rowString(rs, 'sticker_paths_json'));
        for (let i = 0; i < decoded.length; i++) {
          if (decoded[i].length > 0) {
            all.push(decoded[i]);
          }
        }
      }
    } finally {
      rs.close();
    }
    return SpotBoxRepository.uniquePaths(all);
  }

  private static uniquePaths(paths: Array<string>): Array<string> {
    const seen: Set<string> = new Set<string>();
    const result: Array<string> = [];
    for (let i = 0; i < paths.length; i++) {
      const rel: string = paths[i];
      if (rel.length === 0 || seen.has(rel)) {
        continue;
      }
      seen.add(rel);
      result.push(rel);
    }
    return result;
  }

  private static async queuedStickerPaths(context: Context): Promise<Array<string>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql('SELECT rel_path FROM sticker_cleanup_queue');
    const list: Array<string> = [];
    try {
      while (rs.goToNextRow()) {
        list.push(SpotBoxRepository.rowString(rs, 'rel_path'));
      }
    } finally {
      rs.close();
    }
    return list;
  }

  /**
   * 备份恢复清理旧贴纸时必须保留的引用集合：活跃数据 + 最近删除记录。
   */
  static async allBackupRetainedStickerPaths(context: Context, ownTaskId: string = ''): Promise<Array<string>> {
    const active: Array<string> = await SpotBoxRepository.allStickerPaths(context);
    const deleted: Array<string> = await SpotBoxRepository.allDeletedStickerPaths(context);
    const jobs = await SpotBoxRepository.listRestoreJobs(context);
    const pending = collectPendingRestoreStickerPaths(jobs.filter((job: RestoreJobEntity) => job.taskId !== ownTaskId));
    const queued = await SpotBoxRepository.queuedStickerPaths(context);
    return SpotBoxRepository.uniquePaths(active.concat(deleted).concat(pending).concat(queued));
  }

  /**
   * 规划备份恢复新贴纸唯一路径时需要避开的全部既有路径：
   * 活跃数据 + 最近删除记录 + 未完成恢复任务 + 待清理队列。
   */
  static async allReservedStickerPaths(context: Context): Promise<Array<string>> {
    return SpotBoxRepository.allBackupRetainedStickerPaths(context);
  }

  // -------------------------------------------------------------------------
  // 最近删除记录（deleted_records）
  // -------------------------------------------------------------------------

  private static decodeDeletedRow(rs: relationalStore.ResultSet): DeletedRecordEntity | null {
    const stickerPaths: Array<string> = decodeStringArray(SpotBoxRepository.rowString(rs, 'sticker_paths_json'));
    return decodeDeletedRecord(
      SpotBoxRepository.rowString(rs, 'payload_json'),
      SpotBoxRepository.rowString(rs, 'id'),
      SpotBoxRepository.rowString(rs, 'delete_type'),
      SpotBoxRepository.rowString(rs, 'target_id'),
      SpotBoxRepository.rowString(rs, 'target_name'),
      SpotBoxRepository.rowString(rs, 'parent_space_id'),
      SpotBoxRepository.rowString(rs, 'parent_box_id'),
      SpotBoxRepository.rowLong(rs, 'deleted_at'),
      SpotBoxRepository.rowLong(rs, 'box_count'),
      SpotBoxRepository.rowLong(rs, 'item_count'),
      SpotBoxRepository.rowLong(rs, 'quantity_total'),
      stickerPaths);
  }

  private static async insertDeletedRecordRow(store: relationalStore.RdbStore,
    record: DeletedRecordEntity): Promise<void> {
    const values: relationalStore.ValuesBucket = {
      'id': record.id,
      'delete_type': record.deleteType,
      'target_id': record.targetId,
      'target_name': record.targetName,
      'parent_space_id': record.parentSpaceId,
      'parent_box_id': record.parentBoxId,
      'deleted_at': record.deletedAt,
      'box_count': record.boxCount,
      'item_count': record.itemCount,
      'quantity_total': record.quantityTotal,
      'sticker_paths_json': encodeStringArray(record.stickerPaths),
      'payload_json': JSON.stringify(record.payload)
    };
    if (await store.insert('deleted_records', values) < 0) throw new Error('删除快照写入失败');
  }

  static async listDeletedRecords(context: Context): Promise<Array<DeletedRecordEntity>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM deleted_records ORDER BY deleted_at DESC, id DESC');
    const list: Array<DeletedRecordEntity> = [];
    try {
      while (rs.goToNextRow()) {
        const record: DeletedRecordEntity | null = SpotBoxRepository.decodeDeletedRow(rs);
        if (record !== null) {
          list.push(record);
        }
      }
    } finally {
      rs.close();
    }
    return list;
  }

  private static async getDeletedRecordByStore(store: relationalStore.RdbStore,
    recordId: string): Promise<DeletedRecordEntity | null> {
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM deleted_records WHERE id = ?', [recordId]);
    let record: DeletedRecordEntity | null = null;
    try {
      if (rs.goToNextRow()) {
        record = SpotBoxRepository.decodeDeletedRow(rs);
      }
    } finally {
      rs.close();
    }
    return record;
  }

  static async getDeletedRecord(context: Context, recordId: string): Promise<DeletedRecordEntity | null> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    return SpotBoxRepository.getDeletedRecordByStore(store, recordId);
  }

  static async isTargetRecentlyDeleted(context: Context, deleteType: string, targetId: string): Promise<boolean> {
    const records: Array<DeletedRecordEntity> = await SpotBoxRepository.listDeletedRecords(context);
    for (let i = 0; i < records.length; i++) {
      if (isEntityInDeletedRecord(records[i], deleteType, targetId)) {
        return true;
      }
    }
    return false;
  }

  private static findUnreadableStickerPaths(context: Context, paths: Array<string>): Array<string> {
    const bad: Array<string> = [];
    const unique: Array<string> = SpotBoxRepository.uniquePaths(paths);
    for (let i = 0; i < unique.length; i++) {
      const rel: string = unique[i];
      const full: string = `${context.filesDir}/${rel}`;
      let ok: boolean = false;
      let opened: fileIo.File | null = null;
      try {
        if (isManagedMediaRelPath(rel) && fileIo.accessSync(full)) {
          const stat: fileIo.Stat = fileIo.statSync(full);
          if (stat.size > 0) {
            opened = fileIo.openSync(full, fileIo.OpenMode.READ_ONLY);
            ok = true;
          }
        }
      } catch (err) {
        ok = false;
      } finally {
        if (opened !== null) {
          try {
            fileIo.closeSync(opened);
          } catch (closeErr) {
            // 关闭失败不影响可读性结论
          }
        }
      }
      if (!ok) {
        bad.push(rel);
      }
    }
    return bad;
  }

  /**
   * 从最近删除恢复：开启 SQLite 事务后执行全部校验（父级、ID 冲突、NFC 冲突、贴纸可读），
   * 保持原始 ID、全部字段与 NFC，成功后在同一事务内移除最近删除记录；
   * 任一校验或写入失败均回滚，最近删除记录保持不变。
   */
  static async restoreDeletedRecord(context: Context, recordId: string): Promise<DeletedRestoreOutcome> {
    return OperationGate.runMutation(async (): Promise<DeletedRestoreOutcome> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let txStarted: boolean = false;
      try {
        store.beginTransaction();
        txStarted = true;
        const record: DeletedRecordEntity | null = await SpotBoxRepository.getDeletedRecordByStore(store, recordId);
        if (record === null) {
          store.rollBack();
          txStarted = false;
          return { success: false, code: 'not_found', message: '该删除记录不存在或已恢复', recordId: recordId };
        }
        const activeSpaces: Array<SpaceEntity> = await SpotBoxRepository.listSpaces(context);
        const activeBoxes: Array<BoxEntity> = await SpotBoxRepository.allBoxes(context);
        const activeItems: Array<ItemEntity> = await SpotBoxRepository.allItems(context);
        const unreadable: Array<string> = SpotBoxRepository.findUnreadableStickerPaths(context, record.stickerPaths);
        const validation: RestoreValidation = validateDeletedRestore(
          record, activeSpaces, activeBoxes, activeItems, unreadable);
        if (!validation.ok) {
          store.rollBack();
          txStarted = false;
          return { success: false, code: validation.code, message: validation.message, recordId: recordId };
        }
        const payload: DeletedPayload = record.payload;
        // 在插入恢复行之前记录目标同级当前顺序，随后按删除前 sortOrder 精确插回并顺延其他卡片
        const preSpaceIds: Array<string> = payload.spaces.length > 0
          ? await SpotBoxRepository.scopeIds(store, 'space', '')
          : [];
        let preBoxIds: Array<string> = [];
        if (record.deleteType === DeleteKinds.BOX && payload.boxes.length === 1) {
          preBoxIds = await SpotBoxRepository.scopeIds(store, 'box', payload.boxes[0].spaceId);
        }
        let preItemIds: Array<string> = [];
        if (record.deleteType === DeleteKinds.ITEM && payload.items.length === 1) {
          preItemIds = await SpotBoxRepository.scopeIds(store, 'item', payload.items[0].boxId);
        }
        for (let i = 0; i < payload.spaces.length; i++) {
          await SpotBoxRepository.insertSpaceRow(store, payload.spaces[i]);
        }
        for (let i = 0; i < payload.boxes.length; i++) {
          await SpotBoxRepository.insertBoxRow(store, payload.boxes[i]);
        }
        for (let i = 0; i < payload.items.length; i++) {
          await SpotBoxRepository.insertItemRow(store, payload.items[i]);
        }
        // 恢复插入位置并同步调整其他卡片：同级排序值重写为连续、唯一的 0..n-1
        if (record.deleteType === DeleteKinds.SPACE && payload.spaces.length === 1) {
          const restoredSpace: SpaceEntity = payload.spaces[0];
          const mergedSpaces: Array<string> = SortOrderRules.mergeRestoredOrder(
            preSpaceIds, restoredSpace.id, restoredSpace.sortOrder);
          await SpotBoxRepository.writeScopeOrder(store, 'space', mergedSpaces);
          // 恢复出的收纳处内部：收纳盒 / 物品按删除前相对顺序压紧（原有 sortOrder 已随 payload 保留）
          await SpotBoxRepository.normalizeScopeOrder(store, 'box', restoredSpace.id);
          for (let i = 0; i < payload.boxes.length; i++) {
            await SpotBoxRepository.normalizeScopeOrder(store, 'item', payload.boxes[i].id);
          }
        } else if (record.deleteType === DeleteKinds.BOX && payload.boxes.length === 1) {
          const restoredBox: BoxEntity = payload.boxes[0];
          const mergedBoxes: Array<string> = SortOrderRules.mergeRestoredOrder(
            preBoxIds, restoredBox.id, restoredBox.sortOrder);
          await SpotBoxRepository.writeScopeOrder(store, 'box', mergedBoxes);
          await SpotBoxRepository.normalizeScopeOrder(store, 'item', restoredBox.id);
        } else if (record.deleteType === DeleteKinds.ITEM && payload.items.length === 1) {
          const restoredItem: ItemEntity = payload.items[0];
          const mergedItems: Array<string> = SortOrderRules.mergeRestoredOrder(
            preItemIds, restoredItem.id, restoredItem.sortOrder);
          await SpotBoxRepository.writeScopeOrder(store, 'item', mergedItems);
        }
        await store.executeSql('DELETE FROM deleted_records WHERE id = ?', [recordId]);
        for (let i = 0; i < record.stickerPaths.length; i++) {
          await store.executeSql('DELETE FROM sticker_cleanup_queue WHERE rel_path = ?', [record.stickerPaths[i]]);
        }
        store.commit();
        txStarted = false;
        return { success: true, code: 'ok', message: `已恢复「${record.targetName}」`, recordId: recordId };
      } catch (err) {
        if (txStarted) {
          try {
            store.rollBack();
          } catch (rollbackErr) {
            // 回滚异常时保留原始错误信息
          }
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        return {
          success: false,
          code: 'transaction_failed',
          message: `恢复失败：${message}；最近删除记录已保留`,
          recordId: recordId
        };
      }
    });
  }

  /**
   * 永久删除最近删除记录：记录删除与待清理贴纸入显式队列在同一事务内完成，
   * 提交后再按统一引用检查（活跃数据 + 剩余最近删除记录 + 未完成恢复任务）清理文件；
   * 清理失败的文件保留在队列中，下次启动或下次调用时重试，重复执行幂等。
   */
  static async permanentlyDeleteRecord(context: Context, recordId: string): Promise<PermanentDeleteOutcome> {
    return OperationGate.runMutation(async (): Promise<PermanentDeleteOutcome> => {
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      let record: DeletedRecordEntity | null = null;
      let blockedDependents: Array<PermanentDeleteDependent> = [];
      store.beginTransaction();
      try {
        record = await SpotBoxRepository.getDeletedRecordByStore(store, recordId);
        if (record !== null) {
          const others: Array<DeletedRecordEntity> = await SpotBoxRepository.listDeletedRecordsByStore(store);
          blockedDependents = findPermanentDeleteDependents(record, others);
          if (blockedDependents.length === 0) {
            const now: number = Date.now();
            await store.executeSql('DELETE FROM deleted_records WHERE id = ?', [recordId]);
            for (let i = 0; i < record.stickerPaths.length; i++) {
              const rel: string = record.stickerPaths[i];
              if (isManagedMediaRelPath(rel)) {
                await store.executeSql(
                  'INSERT OR IGNORE INTO sticker_cleanup_queue (rel_path, created_at) VALUES (?, ?)', [rel, now]);
              }
            }
          }
        }
        if (blockedDependents.length > 0) {
          store.rollBack();
        } else {
          store.commit();
        }
      } catch (err) {
        try {
          store.rollBack();
        } catch (rollbackErr) {
          // 保留原始错误
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(`永久删除失败：${message}`);
      }
      if (record !== null && blockedDependents.length > 0) {
        let names: string = '';
        const max: number = Math.min(3, blockedDependents.length);
        for (let i = 0; i < max; i++) {
          if (i > 0) {
            names += '、';
          }
          const dep: PermanentDeleteDependent = blockedDependents[i];
          names += `${dep.deleteType === DeleteKinds.SPACE ? '收纳处' : (dep.deleteType === DeleteKinds.BOX ? '收纳盒' : '物品')}「${dep.targetName}」`;
        }
        const more: string = blockedDependents.length > max ? ` 等共 ${blockedDependents.length} 条` : '';
        const blockedOutcome: PermanentDeleteOutcome = {
          success: false,
          recordExisted: true,
          deletedRecord: false,
          cleanedFiles: 0,
          keptReferencedFiles: 0,
          failedFiles: 0,
          blocked: true,
          dependents: blockedDependents,
          message: `无法永久删除「${record.targetName}」：最近删除中仍有 ${names}${more}依赖该父级。请先恢复它，或先永久删除这些子级记录后再试。`
        };
        return blockedOutcome;
      }
      const cleanup: StickerCleanupResult = await SpotBoxRepository.processStickerCleanupQueueInternal(context);
      const existed: boolean = record !== null;
      let message: string = '该删除记录已不存在，无需重复删除';
      if (record !== null) {
        if (cleanup.failed > 0) {
          message = `已永久删除「${record.targetName}」，但有 ${cleanup.failed} 张贴纸文件暂未清理，将在下次启动时自动重试`;
        } else {
          message = `已永久删除「${record.targetName}」，清理 ${cleanup.cleaned} 张贴纸文件`;
        }
      }
      const outcome: PermanentDeleteOutcome = {
        success: true,
        recordExisted: existed,
        deletedRecord: existed,
        cleanedFiles: cleanup.cleaned,
        keptReferencedFiles: cleanup.keptReferenced,
        failedFiles: cleanup.failed,
        blocked: false,
        dependents: [],
        message: message
      };
      return outcome;
    });
  }

  private static async listDeletedRecordsByStore(store: relationalStore.RdbStore): Promise<Array<DeletedRecordEntity>> {
    const rs: relationalStore.ResultSet = await store.querySql(
      'SELECT * FROM deleted_records ORDER BY deleted_at DESC, id DESC');
    const list: Array<DeletedRecordEntity> = [];
    try {
      while (rs.goToNextRow()) {
        const record: DeletedRecordEntity | null = SpotBoxRepository.decodeDeletedRow(rs);
        if (record !== null) {
          list.push(record);
        }
      }
    } finally {
      rs.close();
    }
    return list;
  }

  private static async removeQueueRow(context: Context, relPath: string): Promise<void> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    await store.executeSql('DELETE FROM sticker_cleanup_queue WHERE rel_path = ?', [relPath]);
  }

  /**
   * 处理待清理贴纸队列：逐条按统一引用检查判断，仍被任何活跃数据、最近删除记录或
   * 未完成备份恢复任务引用时只移出队列、不删除文件。
   */
  private static async processStickerCleanupQueueInternal(context: Context): Promise<StickerCleanupResult> {
    const result: StickerCleanupResult = { cleaned: 0, keptReferenced: 0, failed: 0 };
    const queued: Array<string> = SpotBoxRepository.uniquePaths(await SpotBoxRepository.queuedStickerPaths(context));
    if (queued.length === 0) {
      return result;
    }
    const active: Array<string> = await SpotBoxRepository.allStickerPaths(context);
    const deleted: Array<string> = await SpotBoxRepository.allDeletedStickerPaths(context);
    const jobs: Array<RestoreJobEntity> = await SpotBoxRepository.listRestoreJobs(context);
    const pending: Array<string> = collectPendingRestoreStickerPaths(jobs);
    for (let i = 0; i < queued.length; i++) {
      const rel: string = queued[i];
      if (!isManagedMediaRelPath(rel)) {
        await SpotBoxRepository.removeQueueRow(context, rel);
        continue;
      }
      if (pending.includes(rel)) {
        result.keptReferenced++;
        continue;
      }
      if (active.includes(rel) || deleted.includes(rel)) {
        await SpotBoxRepository.removeQueueRow(context, rel);
        result.keptReferenced++;
        continue;
      }
      const full: string = `${context.filesDir}/${rel}`;
      let removed: boolean = false;
      try {
        if (!fileIo.accessSync(full)) {
          removed = true;
        } else {
          fileIo.unlinkSync(full);
          removed = true;
        }
      } catch (err) {
        removed = false;
      }
      if (removed) {
        await SpotBoxRepository.removeQueueRow(context, rel);
        result.cleaned++;
      } else {
        result.failed++;
      }
    }
    return result;
  }

  static async processStickerCleanupQueue(context: Context): Promise<StickerCleanupResult> {
    return OperationGate.runMutation(async (): Promise<StickerCleanupResult> => {
      return SpotBoxRepository.processStickerCleanupQueueInternal(context);
    });
  }

  /**
   * 替换物品贴纸 / 删除后释放贴纸：统一入队并执行引用检查，不再直接 unlink。
   */
  static async releaseStickerIfUnreferenced(context: Context, relPath: string): Promise<StickerCleanupResult> {
    return OperationGate.runMutation(async (): Promise<StickerCleanupResult> => {
      const result: StickerCleanupResult = { cleaned: 0, keptReferenced: 0, failed: 0 };
      if (!isManagedMediaRelPath(relPath)) {
        return result;
      }
      const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
      store.beginTransaction();
      try {
        await store.executeSql(
          'INSERT OR IGNORE INTO sticker_cleanup_queue (rel_path, created_at) VALUES (?, ?)',
          [relPath, Date.now()]);
        store.commit();
      } catch (err) {
        try {
          store.rollBack();
        } catch (rollbackErr) {
          // 保留原始错误
        }
        const message: string = err instanceof Error ? err.message : '数据库事务失败';
        throw new Error(message);
      }
      return SpotBoxRepository.processStickerCleanupQueueInternal(context);
    });
  }

  static async listFormBindings(context: Context): Promise<Array<string>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql('SELECT form_id FROM form_bindings');
    const list: Array<string> = [];
    while (rs.goToNextRow()) {
      list.push(SpotBoxRepository.rowString(rs, 'form_id'));
    }
    rs.close();
    return list;
  }

  static async listFormBindingEntities(context: Context): Promise<Array<FormBindingEntity>> {
    const store: relationalStore.RdbStore = await RdbHelper.getStore(context);
    const rs: relationalStore.ResultSet = await store.querySql('SELECT * FROM form_bindings');
    const list: Array<FormBindingEntity> = [];
    while (rs.goToNextRow()) {
      const entity: FormBindingEntity = {
        formId: SpotBoxRepository.rowString(rs, 'form_id'),
        formName: normalizeFormName(SpotBoxRepository.rowString(rs, 'form_name')),
        targetBoxId: SpotBoxRepository.rowString(rs, 'target_box_id'),
        targetSpaceId: SpotBoxRepository.rowString(rs, 'target_space_id'),
        dimension: SpotBoxRepository.rowString(rs, 'dimension'),
        updatedAt: SpotBoxRepository.rowLong(rs, 'updated_at')
      };
      list.push(entity);
    }
    rs.close();
    return list;
  }

  }
