import { BoxEntity, SearchHitItem, SpaceEntity } from './Types';
import { isBoxEffectivelyLocked } from './PrivacyLockRules';

export interface IntentRequest {
  quickAction: string;
  searchKeyword: string;
  boxId: string;
}

export function cleanKeyword(value?: Object): string {
  return typeof value === 'string' ? value.replace(/[\x00-\x1f\x7f]/g, ' ').trim().slice(0, 100) : '';
}

export function parseIntentRequest(name: string, param: Record<string, Object>): IntentRequest | null {
  if (!param || typeof param !== 'object' || Array.isArray(param)) return null;
  if (name === 'SearchSpotBoxItem') {
    const raw = param['searchKeyword'] ?? param['keyword'] ?? param['query'];
    if (raw !== undefined && typeof raw !== 'string') return null;
    return { quickAction: 'search', searchKeyword: cleanKeyword(raw), boxId: '' };
  }
  if (name === 'ViewExpiringItems') return { quickAction: 'expiry', searchKeyword: '', boxId: '' };
  const id = param['boxId'];
  if (name === 'OpenSpotBox' && typeof id === 'string' && /^[a-zA-Z0-9_-]{1,128}$/.test(id)) {
    return { quickAction: '', searchKeyword: '', boxId: id };
  }
  return null;
}

export function filterIntentHits(hits: SearchHitItem[], spaces: SpaceEntity[], boxes: BoxEntity[]): SearchHitItem[] {
  const parents = new Map<string, SpaceEntity>();
  for (const space of spaces) parents.set(space.id, space);
  const allowed = new Map<string, string>();
  for (const box of boxes) {
    const parent = parents.get(box.spaceId);
    if (parent && !isBoxEffectivelyLocked(box, [parent])) {
      allowed.set(box.id, box.spaceId);
    }
  }
  return hits.filter((hit: SearchHitItem) => hit.item.boxId === hit.boxId && allowed.has(hit.boxId) &&
    allowed.get(hit.boxId) === hit.spaceId);
}

export function isIntentUnavailableError(code: number): boolean {
  return code === 1000101101 || code === 1000101201;
}
