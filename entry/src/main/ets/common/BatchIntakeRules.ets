export const MAX_BATCH_INTAKE_ITEMS: number = 20;
export const MAX_MULTI_SUBJECTS: number = 8;

export interface SubjectRect {
  left: number;
  top: number;
  width: number;
  height: number;
}

export function remainingQuota(count: number): number {
  return Math.max(0, MAX_BATCH_INTAKE_ITEMS - Math.max(0, count));
}

export function expandSubjectCropRect(r: SubjectRect, w: number, h: number, padRatio: number): SubjectRect {
  const dx = Math.ceil(r.width * Math.max(0, padRatio));
  const dy = Math.ceil(r.height * Math.max(0, padRatio));
  const x = Math.min(w - 1, Math.max(0, Math.floor(r.left) - dx));
  const y = Math.min(h - 1, Math.max(0, Math.floor(r.top) - dy));
  return { left: x, top: y, width: Math.max(1, Math.min(w, Math.ceil(r.left + r.width) + dx) - x),
    height: Math.max(1, Math.min(h, Math.ceil(r.top + r.height) + dy) - y) };
}

export function selectValidSubjectIndices(rects: SubjectRect[], w: number, h: number,
  maxCount: number = MAX_MULTI_SUBJECTS): number[] {
  const valid: number[] = [];
  const clipped = rects.map((r: SubjectRect) => expandSubjectCropRect(r, w, h, 0));
  clipped.forEach((r: SubjectRect, i: number) => {
    if (r.width >= 24 && r.height >= 24 && r.width * r.height >= w * h * 0.015) valid.push(i);
  });
  return valid.sort((a: number, b: number) => {
    const x = clipped[a];
    const y = clipped[b];
    return y.width * y.height - x.width * x.height || x.top - y.top || x.left - y.left || a - b;
  }).slice(0, Math.max(0, Math.min(maxCount, MAX_MULTI_SUBJECTS)));
}

export class IntakeDraft {
  id: string = '';
  name: string = '';
  nameRevision: number = 0;
  quantity: number = 1;
  category: string = '其他';
  expiryDate: number = 0;
  names: string[] = [];
  png: string = '';
  jpeg: string = '';
  style: string = '';
  fallback: number = 0;
  selected: boolean = true;
  status: string = '等待中';
}

export function readyDrafts(rows: IntakeDraft[]): IntakeDraft[] {
  return rows.filter((r: IntakeDraft) => r.status === '就绪' && r.selected && !!r.png && !!r.jpeg);
}

export function draftName(row: IntakeDraft, index: number): string {
  return row.name.trim() || row.names[0] || '物品 ' + (index + 1);
}

export interface IntakeCounts {
  ready: number;
  failed: number;
  pending: number;
}

export function summarizeDrafts(rows: IntakeDraft[]): IntakeCounts {
  const failed = rows.filter((r: IntakeDraft) => r.status === '失败').length;
  return { ready: readyDrafts(rows).length, failed: failed,
    pending: rows.filter((r: IntakeDraft) => r.status !== '就绪').length - failed };
}

export class IntakeSession {
  private stopped: boolean = false;
  private uncertain: boolean = false;

  markUncertain(): void {
    this.uncertain = true;
  }

  needsReview(): boolean {
    return this.uncertain;
  }

  cancel(): void {
    this.stopped = true;
  }

  active(): boolean {
    return !this.stopped && !this.uncertain;
  }

  check(): void {
    if (this.uncertain) throw new Error('请重新启动后核对入库结果');
    if (this.stopped) throw new Error('已取消批量入库');
  }
}

export function validBatch(rows: IntakeDraft[]): boolean {
  if (!rows.length || rows.length > MAX_BATCH_INTAKE_ITEMS || readyDrafts(rows).length !== rows.length) return false;
  const ids = new Set<string>();
  for (const row of rows) {
    if (!row.id || ids.has(row.id)) return false;
    ids.add(row.id);
  }
  return true;
}

// 手动输入文字时保持焦点。只有程序回填名称时才主动更换输入框。
export function intakeRenderKey(r: IntakeDraft, index: number, theme: number): string {
  return JSON.stringify([r.id, index, r.status, r.png, r.quantity, r.category, r.expiryDate,
    r.names.join('\n'), r.nameRevision, theme]);
}
