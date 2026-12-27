import { OcrExpiryResult } from './Types';
import { addMonthsClamped } from './InventoryRules';

export interface PackageLine {
  text: string;
  boxHeight: number;
  boxArea: number;
}

function names(lines: PackageLine[]): string[] {
  const selected: string[] = [];
  const sorted = lines.slice().sort((a: PackageLine, b: PackageLine) =>
    b.boxHeight - a.boxHeight || b.boxArea - a.boxArea);
  for (const line of sorted) {
    const value = line.text.trim();
    if (value.length < 2 || value.length > 32 || !/[a-z\u4e00-\u9fff]/i.test(value) ||
      /生产日期|有效期|保质期|成分|批准文号|国药准字|净含量|规格|批号|开封|条码|限期|制造|网址|https?:|www\.|\.com|\.cn|^制|^(exp|mfg|mfd|pro\b|lot|batch|pao|shelf\s*life)|\d\s*(ml|mg|kg|mm|g|片|粒|袋|年|月|天|m\b)|^[a-z\d-]*\d[a-z\d-]*$/i.test(value)) continue;
    if (!selected.some((n: string) => n.toLowerCase() === value.toLowerCase())) selected.push(value);
    if (selected.length === 3) break;
  }
  return selected;
}

export function analyzePackage(raw: string, lines: PackageLine[] = []): OcrExpiryResult {
  const pattern = /(?:^|[^\d])(20\d{2}\s*[-/.年]\s*\d{1,2}(?:\s*[-/.月]\s*\d{1,2})?|20\d{6}|\d{1,2}\/(?:20\d{2}|\d{2}))(?!\d)/g;
  let explicit = 0;
  let latest = 0;
  let mfg = 0;
  let last = 0;
  let match = pattern.exec(raw);
  while (match !== null) {
    const token = match[1];
    const prefix = raw.substring(last, pattern.lastIndex - token.length);
    last = pattern.lastIndex;
    const labeled = /(?:EXP(?:IRY)?(?:\s*DATE)?|有效期至?|到期日|失效期|保质期至|限期使用|使用期限|best before)[\s:：日期至为.-]*$/i.test(prefix);
    const parts = token.replace(/^(20\d\d)(\d\d)(\d\d)$/, '$1-$2-$3').split(/[-/.年月]/);
    const reverse = parts[0].trim().length < 4;
    const year = Number(parts[reverse ? 1 : 0]);
    const y = year < 100 ? 2000 + year : year;
    const m = Number(parts[reverse ? 0 : 1]);
    const end = new Date(y, m, 0).getDate();
    const day = parts.length === 3 ? Number(parts[2]) : end;
    if ((year >= 2000 || labeled) && y >= 2020 && y <= 2099 && m >= 1 && m <= 12 && day >= 1 && day <= end) {
      const ts = new Date(y, m - 1, day).getTime();
      if (labeled) explicit = Math.max(explicit, ts);
      else if (/(生产日期|MFG(?:\s*DATE)?|MFD|PRO|制)[\s:：日期造.-]*$/i.test(prefix)) mfg = ts;
      else latest = Math.max(latest, ts);
    }
    match = pattern.exec(raw);
  }
  const shelf = /(?:保质期|有效期|shelf\s*life)[\s:：为]*(\d{1,4})\s*(个月|月|年|天|[MYD]\b)/i.exec(raw);
  let inferred = 0;
  if (mfg && shelf) {
    const n = Number(shelf[1]);
    const d = new Date(mfg);
    if (/天|D/i.test(shelf[2])) inferred = d.setDate(d.getDate() + n);
    else inferred = addMonthsClamped(mfg, n * (/年|Y/i.test(shelf[2]) ? 12 : 1));
    if (!n || new Date(inferred).getFullYear() > 2099) inferred = 0;
  }
  const pao = /(?:开封后|PAO)[\s:：]*(\d{1,3})\s*(?:个月|月|M\b)/i.exec(raw) ??
    /(?:^|[^a-z0-9])((?:6|12|18|24))\s*M\b/i.exec(raw.replace(/(?:保质期|有效期|shelf\s*life)[\s:：为]*\d+\s*M\b/ig, ''));
  const label = shelf ? shelf[1] + shelf[2] : '';
  return {
    rawText: raw, timestamp: explicit || inferred || latest,
    expirySource: explicit ? 'explicit' : inferred ? 'mfg_plus_shelf' : latest ? 'fallback' : 'none',
    message: explicit ? '已识别包装有效期' : inferred ? '已按生产日期 + ' + label + '推算' :
      latest ? '已选取最晚日期，请核对' : '未识别到有效日期，请手动选择',
    mfgTimestamp: mfg, shelfLifeLabel: label, candidateNames: names(lines),
    suggestedPaoMonths: pao && Number(pao[1]) <= 120 ? Number(pao[1]) : 0
  };
}
