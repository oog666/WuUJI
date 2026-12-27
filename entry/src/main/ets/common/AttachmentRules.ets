import { AttachmentMeta, AttachmentKind } from './Types';
import { isAttachmentRelPath } from '../services/BackupRules';

export const MAX_ATTACHMENTS_PER_ITEM: number = 4;
export const MAX_ATTACHMENT_BYTES: number = 4 * 1024 * 1024;
export const MAX_ATTACHMENT_CAPTION: number = 40;

export interface AttachmentChoice {
  kind: AttachmentKind;
  label: string;
}

export const ATTACHMENT_KINDS: AttachmentChoice[] = [
  { kind: 'original', label: '原图' }, { kind: 'manual', label: '说明书' },
  { kind: 'invoice', label: '发票' }, { kind: 'warranty', label: '保修卡' }, { kind: 'other', label: '其他' }
];

export function normalizeAttachmentKind(kind: string): AttachmentKind {
  return ATTACHMENT_KINDS.find((c: AttachmentChoice) => c.kind === kind)?.kind ?? 'other';
}

export function normalizeAttachmentCaption(value: string): string {
  return typeof value === 'string' ? Array.from(value.trim()).slice(0, MAX_ATTACHMENT_CAPTION).join('') : '';
}

function bounded(value: number, max: number): number {
  return Number.isFinite(value) ? Math.max(0, Math.min(max, Math.floor(value))) : 0;
}

export function remainingAttachmentQuota(currentCount: number): number {
  return MAX_ATTACHMENTS_PER_ITEM - bounded(currentCount, MAX_ATTACHMENTS_PER_ITEM);
}

export function normalizeAttachments(raw: AttachmentMeta[]): AttachmentMeta[] {
  const result: AttachmentMeta[] = [];
  if (!Array.isArray(raw)) return result;
  for (const a of raw) {
    if (!a || !isAttachmentRelPath(a.path)) continue;
    const id = typeof a.id === 'string' && a.id.trim() ? a.id.trim() : a.path;
    if (result.some((v: AttachmentMeta) => v.path === a.path || v.id === id)) continue;
    result.push({ id: id, path: a.path, kind: normalizeAttachmentKind(a.kind),
      caption: normalizeAttachmentCaption(a.caption), createdAt: bounded(a.createdAt, Number.MAX_SAFE_INTEGER),
      width: bounded(a.width, 1600), height: bounded(a.height, 1600), sizeBytes: bounded(a.sizeBytes, MAX_ATTACHMENT_BYTES) });
    if (result.length === MAX_ATTACHMENTS_PER_ITEM) break;
  }
  return result;
}

export function decodeAttachmentsJson(json: string = '[]'): AttachmentMeta[] {
  try {
    return normalizeAttachments(JSON.parse(json) as AttachmentMeta[]);
  } catch {
    return [];
  }
}

export function encodeAttachmentsJson(list: AttachmentMeta[]): string {
  return JSON.stringify(normalizeAttachments(list));
}
