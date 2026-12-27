import { BoxEntity, ItemEntity, SpaceEntity } from './Types';

export function isFlagLocked(flag?: number): boolean {
  return flag === 1;
}

export function isSpaceLocked(space: SpaceEntity): boolean {
  return isFlagLocked(space.isLocked);
}

export function isBoxEffectivelyLocked(box: BoxEntity, spaces: SpaceEntity[]): boolean {
  return isFlagLocked(box.isLocked) || spaces.some((s: SpaceEntity) => s.id === box.spaceId && isSpaceLocked(s));
}

export function isItemEffectivelyLocked(item: ItemEntity, boxes: BoxEntity[], spaces: SpaceEntity[]): boolean {
  return boxes.some((b: BoxEntity) => b.id === item.boxId && isBoxEffectivelyLocked(b, spaces));
}

export function shouldRelockOnForeground(appLockEnabled: boolean, backgroundedAt: number,
  now: number, graceMs: number): boolean {
  return appLockEnabled && (backgroundedAt <= 0 || now < backgroundedAt || now - backgroundedAt >= graceMs);
}

export function maskLockedTitle(isLocked: boolean, title: string): string {
  return isLocked ? '🔒 私密内容' : title;
}
