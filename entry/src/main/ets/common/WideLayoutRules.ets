import { BoxEntity, SpaceEntity } from './Types';

export interface ItemDrag {
  itemId: string;
  sourceBoxId: string;
}

export function columnCount(width: number): number {
  return width >= 960 ? 3 : (width >= 760 ? 2 : 1);
}

function validId(id: string): boolean {
  return /^[A-Za-z0-9_-]{1,128}$/.test(id);
}

export function encodeItemDrag(itemId: string, sourceBoxId: string): string {
  return validId(itemId) && validId(sourceBoxId) ? 'spotbox_drag_item:' + itemId + ':' + sourceBoxId : '';
}

export function decodeItemDrag(raw: string): ItemDrag | null {
  if (!raw || raw.length > 275) return null;
  const parts = raw.split(':');
  if (parts.length !== 3 || parts[0] !== 'spotbox_drag_item' || !validId(parts[1]) || !validId(parts[2])) return null;
  return { itemId: parts[1], sourceBoxId: parts[2] };
}

export function publicBox(box: BoxEntity, spaces: SpaceEntity[]): boolean {
  return box.isLocked !== 1 && spaces.some((s: SpaceEntity) => s.id === box.spaceId && s.isLocked !== 1);
}

export function canMoveDraggedItem(raw: string, target: BoxEntity, boxes: BoxEntity[], spaces: SpaceEntity[]): boolean {
  const drag = decodeItemDrag(raw);
  if (!drag || drag.sourceBoxId === target.id || !publicBox(target, spaces)) return false;
  return boxes.some((b: BoxEntity) => b.id === drag.sourceBoxId && publicBox(b, spaces)) &&
    boxes.some((b: BoxEntity) => b.id === target.id && b.spaceId === target.spaceId && publicBox(b, spaces));
}
