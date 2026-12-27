import { AttachmentMeta } from '../common/Types';
import { isStickerRelPath, isAttachmentRelPath, isMapRelPath, isStickerSourceRelPath, isManagedMediaRelPath } from './BackupRules';
import {
  BoxEntity,
  DeleteKinds,
  DeletePreview,
  DeletedPayload,
  DeletedRecordEntity,
  ItemEntity,
  PermanentDeleteDependent,
  RestoreJobEntity,
  RestoreProgress,
  RestoreValidation,
  SpaceEntity
} from '../common/Types';

/**
 * P0-2 删除数据保护纯规则（不依赖任何平台 API，可在本地单元测试中直接验证）：
 * - 删除确认弹窗的影响范围文案与签名（用于确认期间数据变化后重新校验）
 * - 删除快照构造（保持原始 ID 与全部字段）
 * - 恢复前校验：父级存在、业务 ID 冲突、NFC UID 冲突、必要贴纸可读
 * - 统一贴纸引用保护：活跃数据 + 最近删除记录 + 未完成备份恢复任务
 */

export function deleteKindLabel(kind: string): string {
  if (kind === DeleteKinds.SPACE) {
    return '收纳处';
  }
  if (kind === DeleteKinds.BOX) {
    return '收纳盒';
  }
  if (kind === DeleteKinds.ITEM) {
    return '物品';
  }
  return '对象';
}

export function uniqueNonEmptyPaths(paths: Array<string>): Array<string> {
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

export function sumItemQuantities(items: Array<ItemEntity>): number {
  let total: number = 0;
  for (let i = 0; i < items.length; i++) {
    total += items[i].quantity;
  }
  return total;
}

// Deletion tolerates damaged historical metadata. Archive validation remains strict.
export function collectStickerPaths(items: ItemEntity[], spaces: SpaceEntity[] = []): string[] {
  const paths = new Set<string>();
  for (const space of spaces) {
    const map = space.mapImagePath ?? '';
    if (isMapRelPath(map)) paths.add(map);
  }
  for (const item of items) {
    if (typeof item.stickerPath === 'string' && isStickerRelPath(item.stickerPath)) paths.add(item.stickerPath);
    const source = item.stickerSourcePath ?? '';
    if (isStickerSourceRelPath(source)) paths.add(source);
    if (!item.attachmentsJson) continue;
    try {
      const entries = JSON.parse(item.attachmentsJson) as AttachmentMeta[];
      if (!Array.isArray(entries)) continue;
      for (const entry of entries) {
        if (entry && isAttachmentRelPath(entry.path)) paths.add(entry.path);
      }
    } catch {
      continue;
    }
  }
  return Array.from(paths);
}

export function previewSignature(preview: DeletePreview): string {
  return `${preview.kind}|${preview.targetId}|${preview.targetName}|${preview.lines.join('|')}`;
}

function sortedById<T>(list: Array<T>, idOf: (item: T) => string): Array<T> {
  const copy: Array<T> = list.slice();
  copy.sort((a: T, b: T): number => {
    const ia: string = idOf(a);
    const ib: string = idOf(b);
    return ia < ib ? -1 : (ia > ib ? 1 : 0);
  });
  return copy;
}

function sortedIds(list: Array<string>): Array<string> {
  const copy: Array<string> = list.slice();
  copy.sort((a: string, b: string): number => a < b ? -1 : (a > b ? 1 : 0));
  return copy;
}

function spaceSig(s: SpaceEntity): string {
  return ['S', String(s.isLocked ?? 0), s.mapImagePath ?? '', s.id, s.name, `${s.iconKey}`, `${s.accentColor}`, `${s.sortOrder}`, s.nfcUid,
    `${s.nfcBoundAt}`, `${s.createdAt}`, `${s.updatedAt}`].join('\u001F');
}

function boxSig(b: BoxEntity): string {
  return ['B', String(b.isLocked ?? 0), b.iconKey ?? 'box', String(b.mapX ?? -1), String(b.mapY ?? -1), b.id, b.spaceId, b.name, b.codeLabel, b.colorTag, b.locationNote, b.nfcUid,
    `${b.nfcBoundAt}`, `${b.sortOrder}`, `${b.createdAt}`, `${b.updatedAt}`].join('\u001F');
}

function itemSig(it: ItemEntity): string {
  return ['I', it.tagsJson ?? '[]', it.attachmentsJson ?? '[]', it.stickerStyleJson ?? '',
    it.stickerSourcePath ?? '', it.id, it.boxId, it.name, it.category, `${it.quantity}`, it.stickerPath,
    `${it.isFallbackSticker}`, `${it.expiryDate}`, `${it.remindDays}`, it.note,
    String(it.minQuantity ?? 0), String(it.paoMonths ?? 0), String(it.openedAt ?? 0), String(it.loanStatus ?? 0), String(it.loanTo ?? ''), String(it.loanDueAt ?? 0),
    `${it.sortOrder}`, `${it.createdAt}`, `${it.updatedAt}`].join('\u001F');
}

export function computeSpaceDeleteSignature(space: SpaceEntity, allBoxes: Array<BoxEntity>,
  allItems: Array<ItemEntity>): string {
  const boxes: Array<BoxEntity> = [];
  const boxIds: Set<string> = new Set<string>();
  for (let i = 0; i < allBoxes.length; i++) {
    if (allBoxes[i].spaceId === space.id) {
      boxes.push(allBoxes[i]);
      boxIds.add(allBoxes[i].id);
    }
  }
  const items: Array<ItemEntity> = [];
  for (let i = 0; i < allItems.length; i++) {
    if (boxIds.has(allItems[i].boxId)) {
      items.push(allItems[i]);
    }
  }
  const parts: Array<string> = ['DELETE|space', spaceSig(space)];
  const sortedBoxes: Array<BoxEntity> = sortedById(boxes, (b: BoxEntity): string => b.id);
  for (let i = 0; i < sortedBoxes.length; i++) {
    parts.push(boxSig(sortedBoxes[i]));
  }
  const sortedItems: Array<ItemEntity> = sortedById(items, (it: ItemEntity): string => it.id);
  for (let i = 0; i < sortedItems.length; i++) {
    parts.push(itemSig(sortedItems[i]));
  }
  return parts.join('\u001E');
}

export function computeBoxDeleteSignature(box: BoxEntity, space: SpaceEntity | null,
  items: Array<ItemEntity>): string {
  const parts: Array<string> = ['DELETE|box', boxSig(box), space !== null ? spaceSig(space) : 'NO_PARENT_SPACE'];
  const sortedItems: Array<ItemEntity> = sortedById(items, (it: ItemEntity): string => it.id);
  for (let i = 0; i < sortedItems.length; i++) {
    parts.push(itemSig(sortedItems[i]));
  }
  return parts.join('\u001E');
}

export function computeItemDeleteSignature(item: ItemEntity, box: BoxEntity | null,
  space: SpaceEntity | null): string {
  const parts: Array<string> = ['DELETE|item', itemSig(item),
    box !== null ? boxSig(box) : 'NO_PARENT_BOX', space !== null ? spaceSig(space) : 'NO_PARENT_SPACE'];
  return parts.join('\u001E');
}

export function buildSpaceDeletePreview(space: SpaceEntity, allBoxes: Array<BoxEntity>,
  allItems: Array<ItemEntity>): DeletePreview {
  const boxes: Array<BoxEntity> = [];
  const boxIds: Set<string> = new Set<string>();
  for (let i = 0; i < allBoxes.length; i++) {
    if (allBoxes[i].spaceId === space.id) {
      boxes.push(allBoxes[i]);
      boxIds.add(allBoxes[i].id);
    }
  }
  const items: Array<ItemEntity> = [];
  for (let i = 0; i < allItems.length; i++) {
    if (boxIds.has(allItems[i].boxId)) {
      items.push(allItems[i]);
    }
  }
  const lines: Array<string> = [
    '该操作将移除：',
    `· ${boxes.length} 个收纳盒`,
    `· ${items.length} 种物品，共 ${sumItemQuantities(items)} 件`
  ];
  const preview: DeletePreview = {
    kind: DeleteKinds.SPACE,
    targetId: space.id,
    title: '删除收纳处',
    targetName: space.name,
    lines: lines,
    signature: computeSpaceDeleteSignature(space, boxes, items)
  };
  return preview;
}

export function buildBoxDeletePreview(box: BoxEntity, space: SpaceEntity | null,
  items: Array<ItemEntity>): DeletePreview {
  const spaceName: string = space !== null ? space.name : '';
  const lines: Array<string> = [
    `所属收纳处：${spaceName.length > 0 ? spaceName : '未知收纳处'}`,
    `包含 ${items.length} 种物品，共 ${sumItemQuantities(items)} 件`
  ];
  const preview: DeletePreview = {
    kind: DeleteKinds.BOX,
    targetId: box.id,
    title: '删除收纳盒',
    targetName: box.name,
    lines: lines,
    signature: computeBoxDeleteSignature(box, space, items)
  };
  return preview;
}

export function buildItemDeletePreview(item: ItemEntity, box: BoxEntity | null,
  space: SpaceEntity | null): DeletePreview {
  const boxName: string = box !== null ? box.name : '';
  const spaceName: string = space !== null ? space.name : '';
  const lines: Array<string> = [
    `数量：×${item.quantity}`,
    `所属收纳处：${spaceName.length > 0 ? spaceName : '未知收纳处'}`,
    `所属收纳盒：${boxName.length > 0 ? boxName : '未知收纳盒'}`
  ];
  const preview: DeletePreview = {
    kind: DeleteKinds.ITEM,
    targetId: item.id,
    title: '删除物品',
    targetName: item.name,
    lines: lines,
    signature: computeItemDeleteSignature(item, box, space)
  };
  return preview;
}

export function buildDeletedRecordData(recordId: string, deleteType: string, payload: DeletedPayload,
  deletedAt: number): DeletedRecordEntity | null {
  if (recordId.length === 0) {
    return null;
  }
  let targetId: string = '';
  let targetName: string = '';
  let parentSpaceId: string = '';
  let parentBoxId: string = '';
  let boxCount: number = payload.boxes.length;
  let itemCount: number = payload.items.length;
  let quantityTotal: number = sumItemQuantities(payload.items);
  if (deleteType === DeleteKinds.SPACE) {
    if (payload.spaces.length !== 1) {
      return null;
    }
    const space: SpaceEntity = payload.spaces[0];
    targetId = space.id;
    targetName = space.name;
    if (payload.boxes.length > 0 && payload.boxes[0].spaceId !== space.id) {
      return null;
    }
  } else if (deleteType === DeleteKinds.BOX) {
    if (payload.boxes.length !== 1) {
      return null;
    }
    const box: BoxEntity = payload.boxes[0];
    targetId = box.id;
    targetName = box.name;
    parentSpaceId = box.spaceId;
    boxCount = 1;
    for (let i = 0; i < payload.items.length; i++) {
      if (payload.items[i].boxId !== box.id) {
        return null;
      }
    }
  } else if (deleteType === DeleteKinds.ITEM) {
    if (payload.items.length !== 1) {
      return null;
    }
    const item: ItemEntity = payload.items[0];
    targetId = item.id;
    targetName = item.name;
    parentBoxId = item.boxId;
    boxCount = 0;
    itemCount = 1;
    quantityTotal = item.quantity;
  } else {
    return null;
  }
  const record: DeletedRecordEntity = {
    id: recordId,
    deleteType: deleteType,
    targetId: targetId,
    targetName: targetName,
    parentSpaceId: parentSpaceId,
    parentBoxId: parentBoxId,
    deletedAt: deletedAt,
    boxCount: boxCount,
    itemCount: itemCount,
    quantityTotal: quantityTotal,
    stickerPaths: collectStickerPaths(payload.items, payload.spaces),
    payload: payload
  };
  return record;
}

export function encodeDeletedRecord(record: DeletedRecordEntity): string {
  return JSON.stringify(record);
}

/**
 * 解析 recently-deleted 记录；字段缺失或类型异常时返回 null（不抛异常，避免一条坏记录拖垮整个列表）。
 */
function hasValidSortOrder(value: number | undefined): boolean {
  return typeof value === 'number' && Number.isFinite(value) && value >= 0;
}

function fillMissingSortOrders<T>(group: Array<T>, getOrder: (item: T) => number | undefined,
  getCreatedAt: (item: T) => number, getId: (item: T) => string, setOrder: (item: T, order: number) => void): void {
  const missing: Array<T> = [];
  let maxExisting: number = -1;
  for (let i = 0; i < group.length; i++) {
    const order: number | undefined = getOrder(group[i]);
    if (hasValidSortOrder(order)) {
      const value: number = order as number;
      if (value > maxExisting) {
        maxExisting = value;
      }
    } else {
      missing.push(group[i]);
    }
  }
  if (missing.length === 0) {
    return;
  }
  missing.sort((a: T, b: T): number => {
    const ca: number = getCreatedAt(a);
    const cb: number = getCreatedAt(b);
    if (ca !== cb) {
      return ca < cb ? -1 : 1;
    }
    const ia: string = getId(a);
    const ib: string = getId(b);
    return ia < ib ? -1 : (ia > ib ? 1 : 0);
  });
  for (let i = 0; i < missing.length; i++) {
    setOrder(missing[i], maxExisting + 1 + i);
  }
}

/** 兼容升级前的最近删除 payload：只为缺失 sortOrder 的实体按创建时间回填（已有序号保持原样） */
function normalizePayloadSortOrders(payload: DeletedPayload): void {
  fillMissingSortOrders<SpaceEntity>(payload.spaces,
    (s: SpaceEntity): number | undefined => s.sortOrder,
    (s: SpaceEntity): number => s.createdAt,
    (s: SpaceEntity): string => s.id,
    (s: SpaceEntity, order: number): void => {
      s.sortOrder = order;
    });
  const boxGroups: Map<string, Array<BoxEntity>> = new Map<string, Array<BoxEntity>>();
  for (let i = 0; i < payload.boxes.length; i++) {
    const box: BoxEntity = payload.boxes[i];
    const group: Array<BoxEntity> | undefined = boxGroups.get(box.spaceId);
    if (group === undefined) {
      boxGroups.set(box.spaceId, [box]);
    } else {
      group.push(box);
    }
  }
  boxGroups.forEach((group: Array<BoxEntity>) => {
    fillMissingSortOrders<BoxEntity>(group,
      (b: BoxEntity): number | undefined => b.sortOrder,
      (b: BoxEntity): number => b.createdAt,
      (b: BoxEntity): string => b.id,
      (b: BoxEntity, order: number): void => {
        b.sortOrder = order;
      });
  });
  const itemGroups: Map<string, Array<ItemEntity>> = new Map<string, Array<ItemEntity>>();
  for (let i = 0; i < payload.items.length; i++) {
    const item: ItemEntity = payload.items[i];
    const group: Array<ItemEntity> | undefined = itemGroups.get(item.boxId);
    if (group === undefined) {
      itemGroups.set(item.boxId, [item]);
    } else {
      group.push(item);
    }
  }
  itemGroups.forEach((group: Array<ItemEntity>) => {
    fillMissingSortOrders<ItemEntity>(group,
      (it: ItemEntity): number | undefined => it.sortOrder,
      (it: ItemEntity): number => it.createdAt,
      (it: ItemEntity): string => it.id,
      (it: ItemEntity, order: number): void => {
        it.sortOrder = order;
      });
  });
}

export function decodeDeletedRecord(json: string, recordId: string, deleteType: string, targetId: string,
  targetName: string, parentSpaceId: string, parentBoxId: string, deletedAt: number, boxCount: number,
  itemCount: number, quantityTotal: number, stickerPaths: Array<string>): DeletedRecordEntity | null {
  let payload: DeletedPayload | null = null;
  try {
    const parsed: DeletedPayload = JSON.parse(json) as DeletedPayload;
    if (parsed !== null && parsed !== undefined && Array.isArray(parsed.spaces) &&
      Array.isArray(parsed.boxes) && Array.isArray(parsed.items)) {
      payload = parsed;
    }
  } catch (err) {
    payload = null;
  }
  if (payload === null) {
    return null;
  }
  // 兼容升级前写入的最近删除记录：payload 中没有 sortOrder 时按创建时间回填稳定顺序
  normalizePayloadSortOrders(payload);
  for (const space of payload.spaces) space.mapImagePath = space.mapImagePath ?? '';
  for (const box of payload.boxes) {
    box.iconKey = box.iconKey ?? 'box';
    box.mapX = box.mapX ?? -1;
    box.mapY = box.mapY ?? -1;
  }
  for (const item of payload.items) {
    item.minQuantity = item.minQuantity ?? 0;
    item.paoMonths = item.paoMonths ?? 0;
    item.openedAt = item.openedAt ?? 0;
    item.loanStatus = item.loanStatus ?? 0;
    item.loanTo = item.loanTo ?? '';
    item.loanDueAt = item.loanDueAt ?? 0;
    item.tagsJson = item.tagsJson ?? '[]';
    item.attachmentsJson = item.attachmentsJson ?? '[]';
    item.stickerStyleJson = item.stickerStyleJson ?? '';
    item.stickerSourcePath = item.stickerSourcePath ?? '';
  }
  const record: DeletedRecordEntity = {
    id: recordId,
    deleteType: deleteType,
    targetId: targetId,
    targetName: targetName,
    parentSpaceId: parentSpaceId,
    parentBoxId: parentBoxId,
    deletedAt: deletedAt,
    boxCount: boxCount,
    itemCount: itemCount,
    quantityTotal: quantityTotal,
    stickerPaths: uniqueNonEmptyPaths(stickerPaths),
    payload: payload
  };
  return record;
}

function validationResult(ok: boolean, code: string, message: string): RestoreValidation {
  const result: RestoreValidation = { ok: ok, code: code, message: message };
  return result;
}

function containsId(list: Array<string>, id: string): boolean {
  for (let i = 0; i < list.length; i++) {
    if (list[i] === id) {
      return true;
    }
  }
  return false;
}

/**
 * 恢复前纯校验。按“记录完整性 → 父级存在 → 业务 ID 冲突 → NFC UID 冲突 → 贴纸可读”的顺序返回首个阻止原因。
 * unreadableStickerPaths 为调用方通过文件系统探测得到的不可读贴纸相对路径列表。
 */
export function validateDeletedRestore(record: DeletedRecordEntity, activeSpaces: Array<SpaceEntity>,
  activeBoxes: Array<BoxEntity>, activeItems: Array<ItemEntity>,
  unreadableStickerPaths: Array<string>): RestoreValidation {
  const payload: DeletedPayload = record.payload;
  if (record.deleteType === DeleteKinds.SPACE) {
    if (payload.spaces.length !== 1 || payload.spaces[0].id !== record.targetId) {
      return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
    }
    const spaceId: string = payload.spaces[0].id;
    const payloadBoxIds: Array<string> = [];
    for (let i = 0; i < payload.boxes.length; i++) {
      const box: BoxEntity = payload.boxes[i];
      if (box.spaceId !== spaceId) {
        return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
      }
      payloadBoxIds.push(box.id);
    }
    for (let i = 0; i < payload.items.length; i++) {
      if (!containsId(payloadBoxIds, payload.items[i].boxId)) {
        return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
      }
    }
  } else if (record.deleteType === DeleteKinds.BOX) {
    if (payload.boxes.length !== 1 || payload.boxes[0].id !== record.targetId) {
      return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
    }
    if (payload.boxes[0].spaceId !== record.parentSpaceId) {
      return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
    }
    for (let i = 0; i < payload.items.length; i++) {
      if (payload.items[i].boxId !== record.targetId) {
        return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
      }
    }
  } else if (record.deleteType === DeleteKinds.ITEM) {
    if (payload.items.length !== 1 || payload.items[0].id !== record.targetId) {
      return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
    }
    if (payload.items[0].boxId !== record.parentBoxId) {
      return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
    }
  } else {
    return validationResult(false, 'invalid_record', '删除记录内容异常，无法恢复');
  }

  // 1. 父级存在
  if (record.deleteType === DeleteKinds.BOX) {
    let parentFound: boolean = false;
    for (let i = 0; i < activeSpaces.length; i++) {
      if (activeSpaces[i].id === record.parentSpaceId) {
        parentFound = true;
        break;
      }
    }
    if (!parentFound) {
      return validationResult(false, 'parent_missing', '原所属收纳处已被删除或不存在，请先恢复原收纳处');
    }
  } else if (record.deleteType === DeleteKinds.ITEM) {
    let parentFound: boolean = false;
    for (let i = 0; i < activeBoxes.length; i++) {
      if (activeBoxes[i].id === record.parentBoxId) {
        parentFound = true;
        break;
      }
    }
    if (!parentFound) {
      return validationResult(false, 'parent_missing', '原所属收纳盒已被删除或不存在，请先恢复原收纳盒');
    }
  }

  // 2. 业务 ID 冲突
  for (let i = 0; i < payload.spaces.length; i++) {
    const space: SpaceEntity = payload.spaces[i];
    for (let j = 0; j < activeSpaces.length; j++) {
      if (activeSpaces[j].id === space.id) {
        return validationResult(false, 'id_conflict', `已存在相同 ID 的收纳处「${space.name}」，无法恢复`);
      }
    }
  }
  for (let i = 0; i < payload.boxes.length; i++) {
    const box: BoxEntity = payload.boxes[i];
    for (let j = 0; j < activeBoxes.length; j++) {
      if (activeBoxes[j].id === box.id) {
        return validationResult(false, 'id_conflict', `已存在相同 ID 的收纳盒「${box.name}」，无法恢复`);
      }
    }
  }
  for (let i = 0; i < payload.items.length; i++) {
    const item: ItemEntity = payload.items[i];
    for (let j = 0; j < activeItems.length; j++) {
      if (activeItems[j].id === item.id) {
        return validationResult(false, 'id_conflict', `已存在相同 ID 的物品「${item.name}」，无法恢复`);
      }
    }
  }

  // 3. NFC UID 冲突（活跃收纳处 / 收纳盒中使用同一 UID 的其他对象）
  for (let i = 0; i < payload.spaces.length; i++) {
    const space: SpaceEntity = payload.spaces[i];
    if (space.nfcUid.length === 0) {
      continue;
    }
    for (let j = 0; j < activeSpaces.length; j++) {
      if (activeSpaces[j].nfcUid === space.nfcUid && activeSpaces[j].id !== space.id) {
        return validationResult(false, 'nfc_conflict',
          `NFC 标签已被收纳处「${activeSpaces[j].name}」占用，请先解绑后再恢复`);
      }
    }
    for (let j = 0; j < activeBoxes.length; j++) {
      if (activeBoxes[j].nfcUid === space.nfcUid && activeBoxes[j].id !== space.id) {
        return validationResult(false, 'nfc_conflict',
          `NFC 标签已被收纳盒「${activeBoxes[j].name}」占用，请先解绑后再恢复`);
      }
    }
  }
  for (let i = 0; i < payload.boxes.length; i++) {
    const box: BoxEntity = payload.boxes[i];
    if (box.nfcUid.length === 0) {
      continue;
    }
    for (let j = 0; j < activeBoxes.length; j++) {
      if (activeBoxes[j].nfcUid === box.nfcUid && activeBoxes[j].id !== box.id) {
        return validationResult(false, 'nfc_conflict',
          `NFC 标签已被收纳盒「${activeBoxes[j].name}」占用，请先解绑后再恢复`);
      }
    }
    for (let j = 0; j < activeSpaces.length; j++) {
      if (activeSpaces[j].nfcUid === box.nfcUid && activeSpaces[j].id !== box.id) {
        return validationResult(false, 'nfc_conflict',
          `NFC 标签已被收纳处「${activeSpaces[j].name}」占用，请先解绑后再恢复`);
      }
    }
  }

  for (const path of collectStickerPaths(payload.items, payload.spaces)) {
    if (containsId(unreadableStickerPaths, path)) return validationResult(false, 'sticker_missing', '媒体文件缺失或不可读');
  }
  return validationResult(true, 'ok', '');
}

export function isPendingRestoreProgress(progress: number): boolean {
  return progress === RestoreProgress.PREPARING || progress === RestoreProgress.STICKERS_READY ||
    progress === RestoreProgress.DB_COMMITTED;
}

/**
 * 未完成备份恢复任务仍持有的贴纸路径（新写入/待清理候选均保守保护，避免被手动删除流程误删）。
 */
export function collectPendingRestoreStickerPaths(jobs: Array<RestoreJobEntity>): Array<string> {
  const paths: Array<string> = [];
  for (let i = 0; i < jobs.length; i++) {
    const job: RestoreJobEntity = jobs[i];
    if (!isPendingRestoreProgress(job.progress)) {
      continue;
    }
    for (let j = 0; j < job.newStickerPaths.length; j++) {
      paths.push(job.newStickerPaths[j]);
    }
    for (let j = 0; j < job.cleanupCandidates.length; j++) {
      paths.push(job.cleanupCandidates[j]);
    }
  }
  return uniqueNonEmptyPaths(paths);
}

export function isStickerProtected(relPath: string, activePaths: Array<string>, deletedPaths: Array<string>,
  pendingRestorePaths: Array<string>): boolean {
  if (relPath.length === 0) {
    return true;
  }
  return activePaths.indexOf(relPath) >= 0 || deletedPaths.indexOf(relPath) >= 0 ||
    pendingRestorePaths.indexOf(relPath) >= 0;
}

/**
 * 统一贴纸引用检查：从候选路径中筛出“不再被任何活跃数据、最近删除记录或未完成恢复任务引用”的路径。
 * 多物品共享同一贴纸时，只要还有任一引用就会保留。
 */
export function filterDeletableStickerPaths(candidates: Array<string>, activePaths: Array<string>,
  deletedPaths: Array<string>, pendingRestorePaths: Array<string>): Array<string> {
  const activeSet: Set<string> = new Set<string>();
  const deletedSet: Set<string> = new Set<string>();
  const pendingSet: Set<string> = new Set<string>();
  for (let i = 0; i < activePaths.length; i++) {
    activeSet.add(activePaths[i]);
  }
  for (let i = 0; i < deletedPaths.length; i++) {
    deletedSet.add(deletedPaths[i]);
  }
  for (let i = 0; i < pendingRestorePaths.length; i++) {
    pendingSet.add(pendingRestorePaths[i]);
  }
  const unique: Array<string> = uniqueNonEmptyPaths(candidates);
  const result: Array<string> = [];
  for (let i = 0; i < unique.length; i++) {
    const rel: string = unique[i];
    if (!isManagedMediaRelPath(rel) || activeSet.has(rel) || deletedSet.has(rel) || pendingSet.has(rel)) {
      continue;
    }
    result.push(rel);
  }
  return result;
}

/**
 * 判断某实体是否包含在一条最近删除记录中（含级联删除的子收纳盒/子物品）。
 */
export function isEntityInDeletedRecord(record: DeletedRecordEntity, deleteType: string, entityId: string): boolean {
  if (record.deleteType === deleteType && record.targetId === entityId) {
    return true;
  }
  if (deleteType === DeleteKinds.BOX && record.deleteType === DeleteKinds.SPACE) {
    for (let i = 0; i < record.payload.boxes.length; i++) {
      if (record.payload.boxes[i].id === entityId) {
        return true;
      }
    }
  } else if (deleteType === DeleteKinds.ITEM &&
    (record.deleteType === DeleteKinds.BOX || record.deleteType === DeleteKinds.SPACE)) {
    for (let i = 0; i < record.payload.items.length; i++) {
      if (record.payload.items[i].id === entityId) {
        return true;
      }
    }
  }
  return false;
}

/**
 * 永久删除依赖检查：返回除目标记录外所有直接或传递依赖该父级的最近删除记录。
 * 例如永久删除收纳处记录会阻止依赖它的收纳盒记录，以及传递依赖该收纳盒的物品记录。
 */
export function findPermanentDeleteDependents(targetRecord: DeletedRecordEntity,
  allRecords: Array<DeletedRecordEntity>): Array<PermanentDeleteDependent> {
  const affectedIds: Set<string> = new Set<string>();
  const affected: Array<PermanentDeleteDependent> = [];
  const removedSpaceIds: Set<string> = new Set<string>();
  const removedBoxIds: Set<string> = new Set<string>();
  if (targetRecord.deleteType === DeleteKinds.SPACE) {
    removedSpaceIds.add(targetRecord.targetId);
    for (let i = 0; i < targetRecord.payload.boxes.length; i++) {
      removedBoxIds.add(targetRecord.payload.boxes[i].id);
    }
  } else if (targetRecord.deleteType === DeleteKinds.BOX) {
    removedBoxIds.add(targetRecord.targetId);
  }
  let changed: boolean = true;
  while (changed) {
    changed = false;
    for (let i = 0; i < allRecords.length; i++) {
      const rec: DeletedRecordEntity = allRecords[i];
      if (rec.id === targetRecord.id || affectedIds.has(rec.id)) {
        continue;
      }
      let depends: boolean = false;
      let reason: string = '';
      if (rec.deleteType === DeleteKinds.BOX && removedSpaceIds.has(rec.parentSpaceId)) {
        depends = true;
        reason = `依赖原收纳处「${targetRecord.targetName}」`;
      } else if (rec.deleteType === DeleteKinds.ITEM && removedBoxIds.has(rec.parentBoxId)) {
        depends = true;
        reason = `依赖原收纳盒「${targetRecord.targetName}」`;
      }
      if (depends) {
        affectedIds.add(rec.id);
        const dep: PermanentDeleteDependent = {
          recordId: rec.id,
          deleteType: rec.deleteType,
          targetName: rec.targetName,
          reason: reason
        };
        affected.push(dep);
        if (rec.deleteType === DeleteKinds.BOX) {
          removedBoxIds.add(rec.targetId);
        }
        changed = true;
      }
    }
  }
  return affected;
}

/**
 * 撤销恢复完成后的提示条处理动作：'clear' 立即关闭；'keep' 保留（失败或已被新记录替换）。
 */
export function undoAfterRestoreAction(success: boolean, currentRecordId: string, targetRecordId: string): string {
  if (success && currentRecordId === targetRecordId) {
    return 'clear';
  }
  return 'keep';
}