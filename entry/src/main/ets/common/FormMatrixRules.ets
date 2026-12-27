import { BoxEntity } from './Types';

export interface BoxPeekState {
  boxId: string;
  boxName: string;
  isLocked: boolean;
  stickers: string[];
}

export function dimensionFromFormParam(raw?: Object): string {
  if (raw === 1 || raw === '1') return '1*2';
  if (raw === 3 || raw === '3') return '2*4';
  if (raw === 4 || raw === '4') return '4*4';
  return '2*2';
}

export function normalizeFormName(name?: string): string {
  return name === 'box_peek_widget' || name === 'quick_tools_widget' ? name : 'expiry_guard_widget';
}

export function buildBoxPeekState(box: BoxEntity | null, locked: boolean, paths: string[] = []): BoxPeekState {
  if (!box) return { boxId: '', boxName: '未绑定收纳盒', isLocked: false, stickers: [] };
  if (locked || box.isLocked === 1) {
    return { boxId: '', boxName: '私密收纳盒已锁定', isLocked: true, stickers: [] };
  }
  return { boxId: box.id, boxName: box.name, isLocked: false, stickers: paths.slice(0, 4) };
}

export function quickToolActions(dimension: string): string[] {
  return dimension === '1*2' ? ['voice', 'scan'] : ['voice', 'search', 'scan', 'expiry'];
}
