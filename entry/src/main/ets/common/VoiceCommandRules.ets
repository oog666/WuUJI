/**
 * 端侧离线语音语义解析与受控确认纯规则模块（0 @kit.* 依赖）。
 * 支持四大意图：找物/查盒、查效期、放物/移物、库存与借还。
 * 严格通过双级私密锁过滤公开快照，杜绝私密数据存在性侧信道。
 */

import { decodeTagsJson } from './CategoryTagRules';
import { DateUtil } from './DateUtil';
import { addMonthsClamped, effectiveExpiryDate, isLoanActive, isLoanOverdue } from './InventoryRules';
import { isBoxEffectivelyLocked, isSpaceLocked } from './PrivacyLockRules';
import { BoxEntity, CategoryEntity, ExpiryLevel, ItemEntity, SpaceEntity } from './Types';
import { normalizeVoiceText, scoreNameMatch } from './VoicePinyinRules';

export enum VoiceIntentKind {
  LOCATE = 'locate',
  QUERY_EXPIRY = 'query_expiry',
  PLACE_OR_MOVE = 'place_or_move',
  UPDATE_INVENTORY = 'update_inventory',
  UNRECOGNIZED = 'unrecognized'
}

export enum VoiceWriteResolution {
  MOVE_READY = 'move_ready',
  CREATE_READY = 'create_ready',
  AMBIGUOUS_BOX = 'ambiguous_box',
  AMBIGUOUS_ITEM = 'ambiguous_item',
  MISSING_BOX = 'missing_box',
  ALREADY_IN_BOX = 'already_in_box',
  UPDATE_READY = 'update_ready',
  NOT_FOUND = 'not_found'
}

export enum VoiceExpiryScope {
  ALL = 'all',
  SOON = 'soon',
  EXPIRED = 'expired',
  ITEM = 'item'
}

export enum VoiceInventoryOp {
  NONE = 'none',
  SET_ZERO = 'set_zero',
  DELTA = 'delta',
  SET_QTY = 'set_qty',
  LEND = 'lend',
  RETURN = 'return'
}

export interface VoicePublicSnapshot {
  spaces: Array<SpaceEntity>;
  boxes: Array<BoxEntity>;
  items: Array<ItemEntity>;
  categories: Array<CategoryEntity>;
}

export interface ParsedVoiceCommand {
  rawText: string;
  cleanedText: string;
  intent: VoiceIntentKind;
  itemQuery: string;
  locationQuery: string;
  actionHint: string;
  quantity: number;
  expiryDate: number;
  expiryScope: VoiceExpiryScope;
  inventoryOp: VoiceInventoryOp;
  loanTo: string;
  loanDueAt: number;
  hasQuestionMarker: boolean;
}

export interface VoiceBoxMatch {
  box: BoxEntity;
  space: SpaceEntity;
  score: number;
  matchedBy: string;
}

export interface VoiceItemMatch {
  item: ItemEntity;
  box: BoxEntity;
  space: SpaceEntity;
  score: number;
  matchedBy: string;
}

export interface VoiceReadHit {
  itemId: string;
  itemName: string;
  boxId: string;
  boxName: string;
  boxCode: string;
  spaceId: string;
  spaceName: string;
  locationNote: string;
  quantity: number;
  expiryDate: number;
  expiryLevel: ExpiryLevel;
  daysLeft: number;
  daysLabel: string;
  loanStatus: number;
  loanTo: string;
  loanDueAt: number;
  score: number;
}

export interface VoiceReadResult {
  title: string;
  summary: string;
  hits: Array<VoiceReadHit>;
  isBoxListing: boolean;
  boxId: string;
  boxName: string;
  spaceName: string;
}

export interface VoiceWritePlan {
  resolution: VoiceWriteResolution;
  intent: VoiceIntentKind;
  title: string;
  description: string;
  itemName: string;
  quantity: number;
  expiryDate: number;
  category: string;
  remindDays: number;
  inventoryOp: VoiceInventoryOp;
  delta: number;
  targetQuantity: number;
  loanStatus: number;
  loanTo: string;
  loanDueAt: number;
  selectedItem: VoiceItemMatch | null;
  selectedBox: VoiceBoxMatch | null;
  candidateItems: Array<VoiceItemMatch>;
  candidateBoxes: Array<VoiceBoxMatch>;
  availableSpaces: Array<SpaceEntity>;
  suggestedNewBoxName: string;
  sourceBoxName: string;
  sourceSpaceName: string;
  expectedItemUpdatedAt: number;
  expectedSourceBoxId: string;
}

export interface VoiceExamplePrompt {
  label: string;
  text: string;
  intent: VoiceIntentKind;
}

export interface VoiceCommandEvaluation {
  parsed: ParsedVoiceCommand;
  isReadOnly: boolean;
  readResult: VoiceReadResult | null;
  writePlan: VoiceWritePlan | null;
  speakText: string;
  examples: Array<VoiceExamplePrompt>;
}

const MAX_SPEAK_LEN: number = 60;
const MAX_CANDIDATES: number = 6;
const DEFAULT_REMIND_DAYS: number = 30;
const PUBLIC_MISS_TEXT: string = '未找到公开收纳记录';

const CN_DIGIT_MAP: Map<string, number> = new Map<string, number>([
  ['零', 0], ['〇', 0],
  ['一', 1], ['壹', 1],
  ['二', 2], ['两', 2], ['俩', 2], ['贰', 2],
  ['三', 3], ['叁', 3],
  ['四', 4], ['肆', 4],
  ['五', 5], ['伍', 5],
  ['六', 6], ['陆', 6],
  ['七', 7], ['柒', 7],
  ['八', 8], ['捌', 8],
  ['九', 9], ['玖', 9]
]);

const WEEKDAY_MAP: Map<string, number> = new Map<string, number>([
  ['一', 1], ['二', 2], ['三', 3], ['四', 4], ['五', 5], ['六', 6], ['日', 7], ['天', 7]
]);

const QUANTITY_UNIT_SOURCE: string = '(?:个|只|条|张|件|盒|瓶|罐|袋|包|卷|根|支|把|副|对|双|套|组|节|颗|粒|片|块|桶|箱|本|份|听|罐|ml|g)';

/** 裁剪播报文案至 60 字以内，保持自然结尾。 */
function clipSpeakText(text: string): string {
  const clean: string = text.trim().replace(/\s+/g, ' ');
  if (clean.length <= MAX_SPEAK_LEN) {
    return clean;
  }
  return clean.substring(0, MAX_SPEAK_LEN - 1) + '…';
}

/** 构造 4 条默认示例指令胶囊。 */
export function buildDefaultVoiceExamples(): Array<VoiceExamplePrompt> {
  return [
    { label: '找物品', text: '护照放在哪里了', intent: VoiceIntentKind.LOCATE },
    { label: '查效期', text: '最近有什么快过期了', intent: VoiceIntentKind.QUERY_EXPIRY },
    { label: '放物品', text: '把剪刀挪到阳台工具箱', intent: VoiceIntentKind.PLACE_OR_MOVE },
    { label: '改库存', text: '电池用掉两节', intent: VoiceIntentKind.UPDATE_INVENTORY }
  ];
}

/** 严格过滤私密空间、私密收纳盒及其下物品，生成语音模块唯一允许访问的公开快照。 */
export function filterPublicVoiceSnapshot(
  spaces: Array<SpaceEntity>,
  boxes: Array<BoxEntity>,
  items: Array<ItemEntity>,
  categories: Array<CategoryEntity>
): VoicePublicSnapshot {
  const publicSpaces: Array<SpaceEntity> = [];
  const publicSpaceIds: Set<string> = new Set<string>();
  for (let i = 0; i < spaces.length; i++) {
    const space: SpaceEntity = spaces[i];
    if (!isSpaceLocked(space)) {
      publicSpaces.push(space);
      publicSpaceIds.add(space.id);
    }
  }
  const publicBoxes: Array<BoxEntity> = [];
  const publicBoxIds: Set<string> = new Set<string>();
  for (let i = 0; i < boxes.length; i++) {
    const box: BoxEntity = boxes[i];
    if (publicSpaceIds.has(box.spaceId) && !isBoxEffectivelyLocked(box, spaces)) {
      publicBoxes.push(box);
      publicBoxIds.add(box.id);
    }
  }
  const publicItems: Array<ItemEntity> = [];
  for (let i = 0; i < items.length; i++) {
    const item: ItemEntity = items[i];
    if (publicBoxIds.has(item.boxId)) {
      publicItems.push(item);
    }
  }
  return {
    spaces: publicSpaces,
    boxes: publicBoxes,
    items: publicItems,
    categories: categories.slice()
  };
}

/** 解析阿拉伯数字或中文口语数字（如“一两二三四五六七八九十”“十二”“二十五”），失败返回 0。 */
export function parseChineseQuantity(text: string): number {
  const s: string = text.trim();
  if (s.length === 0) {
    return 0;
  }
  if (/^\d+$/.test(s)) {
    const n: number = Number.parseInt(s, 10);
    return Number.isFinite(n) && n > 0 ? n : 0;
  }
  let total: number = 0;
  let current: number = 0;
  let matched: boolean = false;
  for (let i = 0; i < s.length; i++) {
    const ch: string = s.charAt(i);
    if (ch === '十' || ch === '拾') {
      matched = true;
      total += (current === 0 ? 1 : current) * 10;
      current = 0;
    } else if (ch === '百' || ch === '佰') {
      matched = true;
      total += (current === 0 ? 1 : current) * 100;
      current = 0;
    } else if (ch === '千' || ch === '仟') {
      matched = true;
      total += (current === 0 ? 1 : current) * 1000;
      current = 0;
    } else {
      const digit: number | undefined = CN_DIGIT_MAP.get(ch);
      if (digit !== undefined) {
        matched = true;
        current = digit;
      }
    }
  }
  if (!matched) {
    return 0;
  }
  const result: number = total + current;
  return result > 0 ? result : 0;
}

function parseNumberOrCn(token: string): number {
  return parseChineseQuantity(token);
}

function dayStartYmd(year: number, month: number, day: number): number {
  if (year < 2000 || year > 2100 || month < 1 || month > 12 || day < 1 || day > 31) {
    return 0;
  }
  const d: Date = new Date(year, month - 1, day, 0, 0, 0, 0);
  if (d.getMonth() !== month - 1 || d.getDate() !== day) {
    return 0;
  }
  return d.getTime();
}

/**
 * 解析中文口语中的绝对/相对日期，统一对齐到本地自然日零点。
 * 跨月计算复用 InventoryRules.addMonthsClamped。无匹配返回 0。
 */
export function parseRelativeDateFromText(text: string, nowMs: number): number {
  if (!text || text.trim().length === 0) {
    return 0;
  }
  const s: string = text.replace(/\s+/g, '');
  const todayStart: number = DateUtil.startOfDay(nowMs);
  const nowDate: Date = new Date(todayStart);

  // 1. YYYY年M月D日 / YYYY-MM-DD / YYYY/MM/DD / YYYY.MM.DD
  const fullDateMatch: RegExpMatchArray | null = s.match(/(20\d{2})[-/.年](\d{1,2})[-/.月](\d{1,2})[日号]?/);
  if (fullDateMatch !== null) {
    const ts: number = dayStartYmd(
      Number.parseInt(fullDateMatch[1], 10),
      Number.parseInt(fullDateMatch[2], 10),
      Number.parseInt(fullDateMatch[3], 10)
    );
    if (ts > 0) {
      return ts;
    }
  }

  // 2. YYYY年M月
  const yearMonthMatch: RegExpMatchArray | null = s.match(/(20\d{2})年(\d{1,2})月/);
  if (yearMonthMatch !== null) {
    const ts: number = dayStartYmd(
      Number.parseInt(yearMonthMatch[1], 10),
      Number.parseInt(yearMonthMatch[2], 10),
      1
    );
    if (ts > 0) {
      return ts;
    }
  }

  // 3. 明年M月(D日) / 今年M月(D日)
  const relYearMonth: RegExpMatchArray | null = s.match(/(明年|后年|今年)(\d{1,2}|[零〇一二两三四五六七八九十]+)月(?:(\d{1,2}|[零〇一二两三四五六七八九十]+)[日号])?/);
  if (relYearMonth !== null) {
    const offsetYear: number = relYearMonth[1] === '明年' ? 1 : (relYearMonth[1] === '后年' ? 2 : 0);
    const month: number = parseNumberOrCn(relYearMonth[2]);
    const day: number = relYearMonth[3] ? parseNumberOrCn(relYearMonth[3]) : 1;
    const ts: number = dayStartYmd(nowDate.getFullYear() + offsetYear, month, day > 0 ? day : 1);
    if (ts > 0) {
      return ts;
    }
  }

  // 4. 下个月(D号) / 下月(D号)
  const nextMonthMatch: RegExpMatchArray | null = s.match(/下个?月(?:(\d{1,2}|[零〇一二两三四五六七八九十]+)[日号])?/);
  if (nextMonthMatch !== null) {
    const targetDay: number = nextMonthMatch[1] ? parseNumberOrCn(nextMonthMatch[1]) : 0;
    const shifted: number = addMonthsClamped(todayStart, 1);
    if (targetDay > 0) {
      const sd: Date = new Date(shifted);
      const lastDay: number = new Date(sd.getFullYear(), sd.getMonth() + 1, 0).getDate();
      return dayStartYmd(sd.getFullYear(), sd.getMonth() + 1, Math.min(targetDay, lastDay));
    }
    return shifted;
  }

  // 5. N年后 / 半年后 / N个月后
  const yearsLater: RegExpMatchArray | null = s.match(/(\d+|[零〇一二两三四五六七八九十百]+)年[后之]?/);
  if (yearsLater !== null && !s.includes('明年') && !s.includes('今年') && !s.includes('后年')) {
    const n: number = parseNumberOrCn(yearsLater[1]);
    if (n > 0 && n <= 30) {
      return DateUtil.startOfDay(addMonthsClamped(todayStart, n * 12));
    }
  }
  if (s.includes('半年后') || s.includes('半年度后')) {
    return DateUtil.startOfDay(addMonthsClamped(todayStart, 6));
  }
  const monthsLater: RegExpMatchArray | null = s.match(/(\d+|[零〇一二两三四五六七八九十百]+)个?月后/);
  if (monthsLater !== null) {
    const n: number = parseNumberOrCn(monthsLater[1]);
    if (n > 0 && n <= 120) {
      return DateUtil.startOfDay(addMonthsClamped(todayStart, n));
    }
  }

  // 6. N周后 / N个星期后
  const weeksLater: RegExpMatchArray | null = s.match(/(\d+|[零〇一二两三四五六七八九十]+)(?:周|个?星期|个?礼拜)后/);
  if (weeksLater !== null) {
    const n: number = parseNumberOrCn(weeksLater[1]);
    if (n > 0 && n <= 260) {
      return todayStart + n * 7 * DateUtil.DAY_MS;
    }
  }

  // 7. 下周X / 这周X / 本周X
  const weekDayMatch: RegExpMatchArray | null = s.match(/(下个?(?:周|星期|礼拜)|本(?:周|星期|礼拜)|这(?:周|星期|礼拜))([一二三四五六日天])/);
  if (weekDayMatch !== null) {
    const targetIso: number | undefined = WEEKDAY_MAP.get(weekDayMatch[2]);
    if (targetIso !== undefined) {
      const rawDay: number = nowDate.getDay();
      const curIso: number = rawDay === 0 ? 7 : rawDay;
      const isNext: boolean = weekDayMatch[1].startsWith('下');
      const daysUntilNextMonday: number = (8 - curIso);
      const deltaDays: number = isNext ? (daysUntilNextMonday + targetIso - 1) : (targetIso - curIso);
      return todayStart + deltaDays * DateUtil.DAY_MS;
    }
  }

  // 8. N天后 / N日后
  const daysLater: RegExpMatchArray | null = s.match(/(\d+|[零〇一二两三四五六七八九十百]+)[天日]后/);
  if (daysLater !== null) {
    const n: number = parseNumberOrCn(daysLater[1]);
    if (n > 0 && n <= 3650) {
      return todayStart + n * DateUtil.DAY_MS;
    }
  }

  // 9. 大后天 / 后天 / 明天 / 今天
  if (s.includes('大后天')) {
    return todayStart + 3 * DateUtil.DAY_MS;
  }
  if (s.includes('后天')) {
    return todayStart + 2 * DateUtil.DAY_MS;
  }
  if (s.includes('明天')) {
    return todayStart + DateUtil.DAY_MS;
  }
  if (s.includes('今天')) {
    return todayStart;
  }

  // 10. 本月底 / 月底
  if (s.includes('月底')) {
    const lastDay: Date = new Date(nowDate.getFullYear(), nowDate.getMonth() + 1, 0, 0, 0, 0, 0);
    return lastDay.getTime();
  }

  return 0;
}

function stripPunctuation(raw: string): string {
  return raw.trim()
    .replace(/^[，。！？、；：“”‘’"'`~\s]+/, '')
    .replace(/[，。！？、；：“”‘’"'`~\s]+$/, '')
    .replace(/\s+/g, ' ');
}

function stripLocationTail(raw: string): string {
  return raw.trim()
    .replace(/^(在|到|进|于|去)/, '')
    .replace(/(里面|里边|当中|之中|里|中|内|边上|上面|上|这里|那里|了|呢|啊|吧|嘛)+$/, '')
    .replace(/^[，,、。\s]+|[，,、。\s]+$/g, '')
    .trim();
}

function stripItemNoise(raw: string): string {
  return raw.trim()
    .replace(/^(请帮我|帮我|请问|请|我把|我想把|我要把|帮我把|把|查一下|查下|看看|看下|找一下|找下|搜一下|搜下|问一下|问下|还有|我的|这个|那个)+/, '')
    .replace(/(东西|物品)?(了|呢|啊|吧|吗|嘛)+$/, '')
    .replace(/^[，,、。\s]+|[，,、。\s]+$/g, '')
    .trim();
}

function stripTrailingDateClause(raw: string): string {
  return raw
    .replace(/[，,、；;]?\s*(明年|后年|今年|下个?月|20\d{2}年|\d+个?月后|\d+天后|\d+周后|\d+年后|半年后|明天|后天|大后天|下周[一二三四五六日天]).*$/, '')
    .replace(/[，,、；;]?\s*(?:有效期|保质期)?(?:到|至)?\s*$/, '')
    .trim();
}

interface QuantityPrefixSplit {
  qty: number;
  rest: string;
}

function extractLeadingQuantity(text: string): QuantityPrefixSplit {
  const re: RegExp = new RegExp('^(\\d+|[一二两三四五六七八九十百]+)' + QUANTITY_UNIT_SOURCE + '?(.*)$');
  const m: RegExpMatchArray | null = text.trim().match(re);
  if (m !== null) {
    const qty: number = parseChineseQuantity(m[1]);
    if (qty > 0 && m[2].trim().length > 0) {
      // 防止将“五号电池”“七号电池”“三脚架”等专有名词开头误拆为数量
      const whole: string = text.trim();
      if (/^(五|七|5|7)号电池/.test(whole) || /^三脚架/.test(whole) || /^双肩包/.test(whole)) {
        return { qty: 0, rest: whole };
      }
      return { qty: qty, rest: m[2].trim() };
    }
  }
  return { qty: 0, rest: text.trim() };
}

function hasWhereQuestion(text: string): boolean {
  return /(哪里|哪儿|哪边|什么地方|何处|放哪|在哪|去哪|搁哪|塞哪|收哪)/.test(text);
}

/**
 * 解析单句自然口语为结构化指令。
 * 严格区分陈述句（“把护照放到书房蓝盒子” -> PLACE_OR_MOVE）与疑问句（“我把护照放到哪里了” -> LOCATE）。
 */
export function parseVoiceCommand(rawText: string, nowMs: number, externalDateMs?: number): ParsedVoiceCommand {
  const cleaned: string = stripPunctuation(rawText);
  const base: ParsedVoiceCommand = {
    rawText: rawText,
    cleanedText: cleaned,
    intent: VoiceIntentKind.UNRECOGNIZED,
    itemQuery: '',
    locationQuery: '',
    actionHint: '',
    quantity: 0,
    expiryDate: 0,
    expiryScope: VoiceExpiryScope.ALL,
    inventoryOp: VoiceInventoryOp.NONE,
    loanTo: '',
    loanDueAt: 0,
    hasQuestionMarker: /[?？吗呢哪啥]/.test(rawText)
  };
  if (cleaned.length === 0) {
    return base;
  }

  const ruleDateMs: number = parseRelativeDateFromText(cleaned, nowMs);
  const resolvedDateMs: number = (externalDateMs !== undefined && externalDateMs > 0) ? externalDateMs : ruleDateMs;

  // 1. 优先拦截“把/我把某某放到哪里了”等找物疑问句，绝不能误判为放物写操作！
  if (hasWhereQuestion(cleaned)) {
    const qMatch: RegExpMatchArray | null = cleaned.match(/^(?:我把|帮我找一下|帮我找下|帮我查一下|请问|请|把|找一下|找下|查一下|查下)?(.+?)(?:被我)?(?:放在|放到|搁在|搁到|塞进|塞到|收到|丢在|放|在|搁|去)(?:了)?(?:哪里|哪儿|哪边|哪|什么地方|何处)/);
    const target: string = qMatch !== null ? stripItemNoise(qMatch[1]) : stripItemNoise(cleaned.replace(/(在哪里|在哪儿|在哪|去哪了|放哪了|放到哪里了|放在哪里了|放到哪了|放在哪了|哪里|哪儿|哪)/g, ''));
    if (target.length > 0) {
      base.intent = VoiceIntentKind.LOCATE;
      base.actionHint = 'locate_item';
      base.itemQuery = target;
      return base;
    }
  }

  // 2. 查盒内清单：“书房蓝盒子里有什么 / 药箱里放了啥 / 看看抽屉里有哪些”
  const boxListMatch: RegExpMatchArray | null = cleaned.match(/^(?:帮我看看|帮我查一下|看看|查一下|查看|问一下)?(.+?)(?:里面|里边|里|中|内)(?:都|还)?(?:有|放了|装着|装了|存着|收着)(?:什么|啥|哪些东西|哪些|东西吗)/);
  if (boxListMatch !== null && !/(过期|到期|临期|效期)/.test(cleaned)) {
    const loc: string = stripLocationTail(boxListMatch[1]);
    if (loc.length > 0) {
      base.intent = VoiceIntentKind.LOCATE;
      base.actionHint = 'locate_box';
      base.locationQuery = loc;
      return base;
    }
  }

  // 3. 查效期：“布洛芬还有多久过期 / 最近有什么快过期了 / 药箱里有没有过期的”
  const isPlaceWithExpiry: boolean = /(买|新买|新增|放入|放到|放进|塞进|塞到|挪到|移到|放在)/.test(cleaned) ||
    /^(?:请?帮我|我)?(?:把|将).+放/.test(cleaned);
  if (/(过期|到期|临期|有效期|保质期|效期|快坏)/.test(cleaned) && !isPlaceWithExpiry) {
    base.intent = VoiceIntentKind.QUERY_EXPIRY;
    if (/(已过期|过期了的|过期的东西|有没有过期|有哪些过期|什么过期)/.test(cleaned)) {
      base.expiryScope = VoiceExpiryScope.EXPIRED;
    } else if (/(快过期|快到期|临期|即将过期|近期过期|马上过期|快坏)/.test(cleaned)) {
      base.expiryScope = VoiceExpiryScope.SOON;
    } else {
      base.expiryScope = VoiceExpiryScope.ALL;
    }

    const scopedExpiry: RegExpMatchArray | null = cleaned.match(/^(?:帮我查一下|帮我看看|查一下|看看|查看|问一下)?(.+?)(?:里面|里边|里|中|内)(?:都|还)?(?:有没有|有啥|有什么|哪些)/);
    if (scopedExpiry !== null) {
      base.locationQuery = stripLocationTail(scopedExpiry[1]);
      return base;
    }

    const itemExpiry: RegExpMatchArray | null = cleaned.match(/^(?:请问|帮我查一下|帮我看看|查一下|看看|问一下)?(.+?)(?:还有多久|还有多长时间|什么时候|啥时候|几号|哪天|何时|快|已经|是不是|是否|有没有)?(?:过期|到期|临期|有效期|保质期|效期)/);
    if (itemExpiry !== null) {
      const candidate: string = stripItemNoise(itemExpiry[1])
        .replace(/(最近|近期|家里|现在|目前|全部|所有|东西|物品|有什么|有哪些|有没有|啥|什么|哪个|哪些)/g, '')
        .trim();
      if (candidate.length > 0) {
        base.expiryScope = VoiceExpiryScope.ITEM;
        base.itemQuery = candidate;
      }
    }
    return base;
  }

  // 4. 借出 / 归还：“电钻借给老王了，下周五还” / “电钻还回来了”
  const lendMatch: RegExpMatchArray | null = cleaned.match(/^(?:我?把)?(.+?)(?:借给了?|外借给|出借给)([^，,。；;]+?)(?:了)?(?:[，,。；;\s]+(.+))?$/);
  if (lendMatch !== null) {
    const itemName: string = stripItemNoise(lendMatch[1]);
    let rawBorrower: string = lendMatch[2].trim().replace(/(了|啦|呀|啊)$/, '');
    const tail: string = lendMatch[3] ? lendMatch[3].trim() : '';
    const dueFromTail: number = tail.length > 0 ? parseRelativeDateFromText(tail, nowMs) : 0;
    const dueDate: number = dueFromTail > 0 ? dueFromTail : resolvedDateMs;
    rawBorrower = stripTrailingDateClause(rawBorrower);
    if (itemName.length > 0 && rawBorrower.length > 0) {
      base.intent = VoiceIntentKind.UPDATE_INVENTORY;
      base.inventoryOp = VoiceInventoryOp.LEND;
      base.itemQuery = itemName;
      base.loanTo = rawBorrower.substring(0, 64);
      base.loanDueAt = dueDate;
      return base;
    }
  }
  const lendAnonMatch: RegExpMatchArray | null = cleaned.match(/^(?:我?把)?(.+?)(?:借出去了|借出了|外借了)/);
  if (lendAnonMatch !== null) {
    const itemName: string = stripItemNoise(lendAnonMatch[1]);
    if (itemName.length > 0) {
      base.intent = VoiceIntentKind.UPDATE_INVENTORY;
      base.inventoryOp = VoiceInventoryOp.LEND;
      base.itemQuery = itemName;
      base.loanTo = '';
      base.loanDueAt = resolvedDateMs;
      return base;
    }
  }
  const returnByPersonMatch: RegExpMatchArray | null = cleaned.match(/^([^，,。]{1,12})把(.+?)(?:还回来了|还了|归还了|送回来了|拿回来了)/);
  if (returnByPersonMatch !== null) {
    const itemName: string = stripItemNoise(returnByPersonMatch[2]);
    if (itemName.length > 0) {
      base.intent = VoiceIntentKind.UPDATE_INVENTORY;
      base.inventoryOp = VoiceInventoryOp.RETURN;
      base.itemQuery = itemName;
      return base;
    }
  }
  const returnMatch: RegExpMatchArray | null = cleaned.match(/^(?:我?把)?(.+?)(?:还回来了|还回来|归还了|已经还了|已归还|拿回来了|放回来了|收回来了)/);
  if (returnMatch !== null) {
    const itemName: string = stripItemNoise(returnMatch[1]);
    if (itemName.length > 0) {
      base.intent = VoiceIntentKind.UPDATE_INVENTORY;
      base.inventoryOp = VoiceInventoryOp.RETURN;
      base.itemQuery = itemName;
      return base;
    }
  }

  // 5. 放物 / 移物（陈述句）：“把护照放到书房蓝盒子里” / “买两盒布洛芬放客厅药箱，明年8月过期” / “充电线放在了玄关抽屉”
  const withoutDateTail: string = stripTrailingDateClause(cleaned);
  const placeMatch: RegExpMatchArray | null = withoutDateTail.match(/^(?:请?帮我|我)?(?:把|将|买了?|新买了?|新增了?|入库了?|放了?)?(.+?)(?:挪到|移到|移动到|搬到|放到|放进|放入|塞进|塞到|收进|收到|放在了|放在|放|搁在|搁到)(.+)$/);
  if (placeMatch !== null && !hasWhereQuestion(withoutDateTail)) {
    const rawItemPart: string = placeMatch[1].trim();
    const rawLocPart: string = placeMatch[2].trim();
    const cleanedLoc: string = stripLocationTail(rawLocPart);
    const cleanedItemRaw: string = stripItemNoise(rawItemPart).replace(/^(买了?|新买了?|新增了?|放了?)/, '').trim();
    const qtySplit: QuantityPrefixSplit = extractLeadingQuantity(cleanedItemRaw);
    const itemName: string = qtySplit.qty > 0 ? qtySplit.rest : cleanedItemRaw;
    if (itemName.length > 0 && cleanedLoc.length > 0 && !/^(我|你|他|她|它|这|那)$/.test(itemName)) {
      const isMove: boolean = /(挪到|移到|移动到|搬到|放到|放进)/.test(withoutDateTail) && !/(买了?|新买|新增)/.test(withoutDateTail);
      base.intent = VoiceIntentKind.PLACE_OR_MOVE;
      base.actionHint = isMove ? 'move' : 'place';
      base.itemQuery = itemName;
      base.locationQuery = cleanedLoc;
      base.quantity = qtySplit.qty > 0 ? qtySplit.qty : 1;
      base.expiryDate = resolvedDateMs;
      return base;
    }
  }

  // 6. 库存增减与用完：“布洛芬吃完了” / “电池用掉两节” / “口罩补了十个”
  const zeroMatch: RegExpMatchArray | null = cleaned.match(/^(?:我?把)?(.+?)(?:吃完了|喝完了|用完了|用光了|消耗完了|没了|没有了|空了|清零)/);
  if (zeroMatch !== null) {
    const itemName: string = stripItemNoise(zeroMatch[1]);
    if (itemName.length > 0) {
      base.intent = VoiceIntentKind.UPDATE_INVENTORY;
      base.inventoryOp = VoiceInventoryOp.SET_ZERO;
      base.itemQuery = itemName;
      base.quantity = 0;
      return base;
    }
  }
  const consumeRe: RegExp = new RegExp('^(?:我?把)?(.+?)(?:用掉|用了|吃了|喝了|消耗了|减少|减掉|减|拿走|拿了|取走|取出|少)(\\d+|[一二两三四五六七八九十百]+)' + QUANTITY_UNIT_SOURCE + '?$');
  const consumeMatch: RegExpMatchArray | null = cleaned.match(consumeRe);
  if (consumeMatch !== null) {
    const itemName: string = stripItemNoise(consumeMatch[1]);
    const qty: number = parseChineseQuantity(consumeMatch[2]);
    if (itemName.length > 0 && qty > 0) {
      base.intent = VoiceIntentKind.UPDATE_INVENTORY;
      base.inventoryOp = VoiceInventoryOp.DELTA;
      base.itemQuery = itemName;
      base.quantity = -qty;
      return base;
    }
  }
  const restockRe: RegExp = new RegExp('^(?:我?把)?(.+?)(?:补了|补货|加了|增加|加上|加|买了|添了)(\\d+|[一二两三四五六七八九十百]+)' + QUANTITY_UNIT_SOURCE + '?$');
  const restockMatch: RegExpMatchArray | null = cleaned.match(restockRe);
  if (restockMatch !== null) {
    const itemName: string = stripItemNoise(restockMatch[1]);
    const qty: number = parseChineseQuantity(restockMatch[2]);
    if (itemName.length > 0 && qty > 0) {
      base.intent = VoiceIntentKind.UPDATE_INVENTORY;
      base.inventoryOp = VoiceInventoryOp.DELTA;
      base.itemQuery = itemName;
      base.quantity = qty;
      return base;
    }
  }
  const buyPrefixRe: RegExp = new RegExp('^(?:买了|新买了|补货了?|补充了?)(\\d+|[一二两三四五六七八九十百]+)' + QUANTITY_UNIT_SOURCE + '?(.+)$');
  const buyPrefixMatch: RegExpMatchArray | null = cleaned.match(buyPrefixRe);
  if (buyPrefixMatch !== null) {
    const qty: number = parseChineseQuantity(buyPrefixMatch[1]);
    const itemName: string = stripItemNoise(buyPrefixMatch[2]);
    if (itemName.length > 0 && qty > 0) {
      base.intent = VoiceIntentKind.UPDATE_INVENTORY;
      base.inventoryOp = VoiceInventoryOp.DELTA;
      base.itemQuery = itemName;
      base.quantity = qty;
      return base;
    }
  }

  // 7. 显式找物动词：“找一下剪刀 / 搜一下充电宝 / 查一下护照”
  const locateMatch: RegExpMatchArray | null = cleaned.match(/^(?:请帮我|帮我|请问|请)?(?:找一下|找下|寻找|查找|查一下|查下|搜一下|搜下|搜索|看看)(.+)$/);
  if (locateMatch !== null) {
    const target: string = stripItemNoise(locateMatch[1]);
    if (target.length > 0) {
      base.intent = VoiceIntentKind.LOCATE;
      base.actionHint = 'locate_item';
      base.itemQuery = target;
      return base;
    }
  }

  return base;
}

function buildSpaceMap(spaces: Array<SpaceEntity>): Map<string, SpaceEntity> {
  const map: Map<string, SpaceEntity> = new Map<string, SpaceEntity>();
  for (let i = 0; i < spaces.length; i++) {
    map.set(spaces[i].id, spaces[i]);
  }
  return map;
}

function buildBoxMap(boxes: Array<BoxEntity>): Map<string, BoxEntity> {
  const map: Map<string, BoxEntity> = new Map<string, BoxEntity>();
  for (let i = 0; i < boxes.length; i++) {
    map.set(boxes[i].id, boxes[i]);
  }
  return map;
}

/** 复合位置双路评分：同时支持盒名/编号/位置备注匹配与“空间名+盒名”拆分匹配。 */
function matchPublicBoxes(locationQuery: string, snapshot: VoicePublicSnapshot): Array<VoiceBoxMatch> {
  const q: string = normalizeVoiceText(locationQuery);
  if (q.length === 0) {
    return [];
  }
  const spaceMap: Map<string, SpaceEntity> = buildSpaceMap(snapshot.spaces);
  const matches: Array<VoiceBoxMatch> = [];
  for (let i = 0; i < snapshot.boxes.length; i++) {
    const box: BoxEntity = snapshot.boxes[i];
    const space: SpaceEntity | undefined = spaceMap.get(box.spaceId);
    if (space === undefined) {
      continue;
    }
    let bestScore: number = 0;
    let matchedBy: string = '';

    const nameScore: number = scoreNameMatch(locationQuery, box.name);
    if (nameScore > bestScore) {
      bestScore = nameScore;
      matchedBy = 'name';
    }
    if (box.codeLabel.length > 0) {
      const codeScore: number = scoreNameMatch(locationQuery, box.codeLabel);
      if (codeScore > bestScore) {
        bestScore = codeScore;
        matchedBy = 'code';
      }
    }
    if (box.locationNote.length > 0) {
      const noteScore: number = scoreNameMatch(locationQuery, box.locationNote);
      const adjNote: number = noteScore >= 80 ? noteScore - 5 : (noteScore >= 70 ? noteScore - 5 : 0);
      if (adjNote > bestScore) {
        bestScore = adjNote;
        matchedBy = 'note';
      }
    }
    const fullComboScore: number = scoreNameMatch(locationQuery, space.name + box.name);
    if (fullComboScore > bestScore) {
      bestScore = fullComboScore;
      matchedBy = 'space_box';
    }

    // 复合位置拆分：“书房蓝盒子” -> “书房” + “蓝盒子”
    if (q.length >= 2) {
      for (let k = 1; k < q.length; k++) {
        const spPart: string = q.substring(0, k);
        const bxPart: string = q.substring(k);
        const spScore: number = scoreNameMatch(spPart, space.name);
        const bxScore: number = scoreNameMatch(bxPart, box.name);
        if (spScore >= 70 && bxScore >= 70) {
          const combo: number = Math.min(100, Math.round(spScore * 0.45 + bxScore * 0.55) + 5);
          if (combo > bestScore) {
            bestScore = combo;
            matchedBy = 'compound';
          }
        }
      }
    }

    // 仅命中收纳处：降级为 space 匹配，供确认卡以候选胶囊形式消歧
    if (bestScore < 55) {
      const spOnlyScore: number = scoreNameMatch(locationQuery, space.name);
      if (spOnlyScore >= 70) {
        bestScore = Math.min(68, spOnlyScore - 15);
        matchedBy = 'space';
      }
    }

    if (bestScore >= 55) {
      matches.push({ box: box, space: space, score: bestScore, matchedBy: matchedBy });
    }
  }
  matches.sort((a: VoiceBoxMatch, b: VoiceBoxMatch) =>
    b.score - a.score || a.space.name.localeCompare(b.space.name) || a.box.name.localeCompare(b.box.name));
  return matches.slice(0, MAX_CANDIDATES);
}

/** 对公开物品名称与标签做分级匹配打分。 */
function matchPublicItems(itemQuery: string, snapshot: VoicePublicSnapshot): Array<VoiceItemMatch> {
  const q: string = normalizeVoiceText(itemQuery);
  if (q.length === 0) {
    return [];
  }
  const spaceMap: Map<string, SpaceEntity> = buildSpaceMap(snapshot.spaces);
  const boxMap: Map<string, BoxEntity> = buildBoxMap(snapshot.boxes);
  const matches: Array<VoiceItemMatch> = [];
  for (let i = 0; i < snapshot.items.length; i++) {
    const item: ItemEntity = snapshot.items[i];
    const box: BoxEntity | undefined = boxMap.get(item.boxId);
    if (box === undefined) {
      continue;
    }
    const space: SpaceEntity | undefined = spaceMap.get(box.spaceId);
    if (space === undefined) {
      continue;
    }
    let bestScore: number = scoreNameMatch(itemQuery, item.name);
    let matchedBy: string = bestScore > 0 ? 'name' : '';

    if (item.tagsJson !== undefined && item.tagsJson.length > 2) {
      const tags: Array<string> = decodeTagsJson(item.tagsJson);
      for (let t = 0; t < tags.length; t++) {
        const tagScore: number = scoreNameMatch(itemQuery, tags[t]);
        const adjusted: number = tagScore > 0 ? Math.max(55, tagScore - 10) : 0;
        if (adjusted > bestScore) {
          bestScore = adjusted;
          matchedBy = 'tag';
        }
      }
    }

    if (bestScore >= 55) {
      matches.push({ item: item, box: box, space: space, score: bestScore, matchedBy: matchedBy });
    }
  }
  matches.sort((a: VoiceItemMatch, b: VoiceItemMatch) =>
    b.score - a.score || a.item.name.localeCompare(b.item.name));
  return matches.slice(0, MAX_CANDIDATES);
}

function buildReadHit(item: ItemEntity, box: BoxEntity, space: SpaceEntity, score: number, nowMs: number): VoiceReadHit {
  const effDate: number = effectiveExpiryDate(item);
  const level: ExpiryLevel = DateUtil.levelOf(effDate, item.remindDays, nowMs);
  const daysLeft: number = effDate > 0 ? DateUtil.calendarDays(effDate, nowMs) : 999999;
  let daysLabel: string = '长期';
  if (effDate > 0) {
    if (daysLeft < 0) {
      daysLabel = `已过期 ${Math.abs(daysLeft)} 天`;
    } else if (daysLeft === 0) {
      daysLabel = '今天到期';
    } else {
      daysLabel = `剩余 ${daysLeft} 天`;
    }
  }
  return {
    itemId: item.id,
    itemName: item.name,
    boxId: box.id,
    boxName: box.name,
    boxCode: box.codeLabel,
    spaceId: space.id,
    spaceName: space.name,
    locationNote: box.locationNote,
    quantity: item.quantity,
    expiryDate: effDate,
    expiryLevel: level,
    daysLeft: daysLeft,
    daysLabel: daysLabel,
    loanStatus: item.loanStatus ?? 0,
    loanTo: item.loanTo ?? '',
    loanDueAt: item.loanDueAt ?? 0,
    score: score
  };
}

function resolveDefaultRemindDays(category: string, categories: Array<CategoryEntity>): number {
  for (let i = 0; i < categories.length; i++) {
    if (categories[i].name === category && categories[i].defaultRemindDays > 0) {
      return categories[i].defaultRemindDays;
    }
  }
  return DEFAULT_REMIND_DAYS;
}

function guessCategoryFromName(name: string): string {
  if (/(布洛芬|感冒|药|维生|碘伏|创可贴|酒精|棉签|眼药|退烧|止痛|益生菌|钙片|胶囊|颗粒|口罩)/.test(name)) {
    return '药品';
  }
  if (/(牛奶|酸奶|鸡蛋|面包|饼干|咖啡|茶叶|蜂蜜|果酱|零食|坚果|酱|醋|米|面|油|巧克力|饮料)/.test(name)) {
    return '食品';
  }
  if (/(充电|数据线|电池|耳机|鼠标|键盘|优盘|硬盘|相机|镜头|遥控|适配|电源|蓝牙)/.test(name)) {
    return '数码';
  }
  if (/(衣|裤|裙|外套|羽绒|毛衣|衬衫|袜|帽|围巾|鞋|靴|手套)/.test(name)) {
    return '衣物';
  }
  if (/(纸巾|抽纸|湿巾|垃圾袋|牙膏|牙刷|毛巾|洗发|沐浴|皂|消毒|胶带)/.test(name)) {
    return '耗材';
  }
  return '其他';
}

function hasUniqueTopBox(matches: Array<VoiceBoxMatch>): boolean {
  if (matches.length === 0) {
    return false;
  }
  const first: VoiceBoxMatch = matches[0];
  if (first.matchedBy === 'space') {
    return false;
  }
  if (matches.length === 1) {
    return true;
  }
  const second: VoiceBoxMatch = matches[1];
  if (first.score === 100 && second.score < 100) {
    return true;
  }
  if (first.score >= 80 && first.score - second.score >= 15) {
    return true;
  }
  if (first.score >= 70 && second.score < 70) {
    return true;
  }
  return false;
}

function hasUniqueTopItem(matches: Array<VoiceItemMatch>): boolean {
  if (matches.length === 0) {
    return false;
  }
  if (matches.length === 1) {
    return true;
  }
  const first: VoiceItemMatch = matches[0];
  const second: VoiceItemMatch = matches[1];
  if (first.score === 100 && second.score < 100) {
    return true;
  }
  if (first.score >= 80 && first.score - second.score >= 15) {
    return true;
  }
  if (first.score >= 70 && second.score < 70) {
    return true;
  }
  return false;
}

function formatLoanSpeakSuffix(hit: VoiceReadHit, nowMs: number): string {
  if (hit.loanStatus === 2) {
    const who: string = hit.loanTo.length > 0 ? hit.loanTo : '他人';
    const overdue: boolean = hit.loanDueAt > 0 && hit.loanDueAt < DateUtil.startOfDay(nowMs);
    return overdue ? `，已借给${who}且逾期未还` : `，当前借给${who}`;
  }
  if (hit.loanStatus === 1) {
    return '，当前临时取出';
  }
  return '';
}

function evaluateLocate(parsed: ParsedVoiceCommand, snapshot: VoicePublicSnapshot, nowMs: number): VoiceCommandEvaluation {
  const spaceMap: Map<string, SpaceEntity> = buildSpaceMap(snapshot.spaces);
  if (parsed.actionHint === 'locate_box') {
    const boxMatches: Array<VoiceBoxMatch> = matchPublicBoxes(parsed.locationQuery, snapshot);
    if (boxMatches.length === 0) {
      return {
        parsed: parsed,
        isReadOnly: true,
        readResult: {
          title: '未找到公开收纳盒',
          summary: PUBLIC_MISS_TEXT,
          hits: [],
          isBoxListing: true,
          boxId: '',
          boxName: parsed.locationQuery,
          spaceName: ''
        },
        writePlan: null,
        speakText: PUBLIC_MISS_TEXT,
        examples: []
      };
    }
    const target: VoiceBoxMatch = boxMatches[0];
    const hits: Array<VoiceReadHit> = [];
    for (let i = 0; i < snapshot.items.length; i++) {
      const it: ItemEntity = snapshot.items[i];
      if (it.boxId === target.box.id) {
        hits.push(buildReadHit(it, target.box, target.space, 100, nowMs));
      }
    }
    const summary: string = hits.length === 0
      ? `${target.space.name}${target.box.name}目前为空`
      : `${target.space.name}${target.box.name}内共有 ${hits.length} 件物品`;
    const sampleNames: string = hits.slice(0, 3).map((h: VoiceReadHit) => h.itemName).join('、');
    const speak: string = hits.length === 0
      ? summary
      : `${target.space.name}${target.box.name}有${hits.length}件物品，包括${sampleNames}`;
    return {
      parsed: parsed,
      isReadOnly: true,
      readResult: {
        title: `${target.space.name} · ${target.box.name}`,
        summary: summary,
        hits: hits,
        isBoxListing: true,
        boxId: target.box.id,
        boxName: target.box.name,
        spaceName: target.space.name
      },
      writePlan: null,
      speakText: clipSpeakText(speak),
      examples: []
    };
  }

  const itemMatches: Array<VoiceItemMatch> = matchPublicItems(parsed.itemQuery, snapshot);
  if (itemMatches.length === 0) {
    // 尝试检查是否是问盒子名称
    const fallbackBox: Array<VoiceBoxMatch> = matchPublicBoxes(parsed.itemQuery, snapshot);
    if (fallbackBox.length > 0 && fallbackBox[0].score >= 80 && spaceMap.has(fallbackBox[0].space.id)) {
      const target: VoiceBoxMatch = fallbackBox[0];
      const boxHits: Array<VoiceReadHit> = [];
      for (let i = 0; i < snapshot.items.length; i++) {
        if (snapshot.items[i].boxId === target.box.id) {
          boxHits.push(buildReadHit(snapshot.items[i], target.box, target.space, 80, nowMs));
        }
      }
      const speak: string = boxHits.length > 0
        ? `${target.space.name}${target.box.name}内共有${boxHits.length}件物品`
        : `${target.space.name}${target.box.name}目前为空`;
      return {
        parsed: parsed,
        isReadOnly: true,
        readResult: {
          title: `${target.space.name} · ${target.box.name}`,
          summary: speak,
          hits: boxHits,
          isBoxListing: true,
          boxId: target.box.id,
          boxName: target.box.name,
          spaceName: target.space.name
        },
        writePlan: null,
        speakText: clipSpeakText(speak),
        examples: []
      };
    }
    return {
      parsed: parsed,
      isReadOnly: true,
      readResult: {
        title: '查找结果',
        summary: PUBLIC_MISS_TEXT,
        hits: [],
        isBoxListing: false,
        boxId: '',
        boxName: '',
        spaceName: ''
      },
      writePlan: null,
      speakText: PUBLIC_MISS_TEXT,
      examples: []
    };
  }

  const hits: Array<VoiceReadHit> = itemMatches.map((m: VoiceItemMatch) =>
    buildReadHit(m.item, m.box, m.space, m.score, nowMs));
  const top: VoiceReadHit = hits[0];
  const loanNote: string = formatLoanSpeakSuffix(top, nowMs);
  const summary: string = hits.length === 1
    ? `${top.itemName}在${top.spaceName}${top.boxName}${loanNote}`
    : `找到 ${hits.length} 条匹配，最可能在${top.spaceName}${top.boxName}${loanNote}`;
  return {
    parsed: parsed,
    isReadOnly: true,
    readResult: {
      title: `找到「${parsed.itemQuery}」`,
      summary: summary,
      hits: hits,
      isBoxListing: false,
      boxId: top.boxId,
      boxName: top.boxName,
      spaceName: top.spaceName
    },
    writePlan: null,
    speakText: clipSpeakText(summary),
    examples: []
  };
}

function evaluateQueryExpiry(parsed: ParsedVoiceCommand, snapshot: VoicePublicSnapshot, nowMs: number): VoiceCommandEvaluation {
  const spaceMap: Map<string, SpaceEntity> = buildSpaceMap(snapshot.spaces);
  const boxMap: Map<string, BoxEntity> = buildBoxMap(snapshot.boxes);

  if (parsed.expiryScope === VoiceExpiryScope.ITEM && parsed.itemQuery.length > 0) {
    const matches: Array<VoiceItemMatch> = matchPublicItems(parsed.itemQuery, snapshot);
    if (matches.length === 0) {
      return {
        parsed: parsed,
        isReadOnly: true,
        readResult: {
          title: '效期查询',
          summary: PUBLIC_MISS_TEXT,
          hits: [],
          isBoxListing: false,
          boxId: '',
          boxName: '',
          spaceName: ''
        },
        writePlan: null,
        speakText: PUBLIC_MISS_TEXT,
        examples: []
      };
    }
    const hits: Array<VoiceReadHit> = matches.map((m: VoiceItemMatch) =>
      buildReadHit(m.item, m.box, m.space, m.score, nowMs));
    const top: VoiceReadHit = hits[0];
    const speak: string = top.expiryDate > 0
      ? `${top.itemName}在${top.spaceName}${top.boxName}，${top.daysLabel}`
      : `${top.itemName}在${top.spaceName}${top.boxName}，未设置到期日`;
    return {
      parsed: parsed,
      isReadOnly: true,
      readResult: {
        title: `「${top.itemName}」效期`,
        summary: speak,
        hits: hits,
        isBoxListing: false,
        boxId: top.boxId,
        boxName: top.boxName,
        spaceName: top.spaceName
      },
      writePlan: null,
      speakText: clipSpeakText(speak),
      examples: []
    };
  }

  let scopedBoxIds: Set<string> | null = null;
  let scopeTitle: string = '';
  if (parsed.locationQuery.length > 0) {
    const boxMatches: Array<VoiceBoxMatch> = matchPublicBoxes(parsed.locationQuery, snapshot);
    if (boxMatches.length === 0) {
      return {
        parsed: parsed,
        isReadOnly: true,
        readResult: {
          title: '效期查询',
          summary: PUBLIC_MISS_TEXT,
          hits: [],
          isBoxListing: false,
          boxId: '',
          boxName: '',
          spaceName: ''
        },
        writePlan: null,
        speakText: PUBLIC_MISS_TEXT,
        examples: []
      };
    }
    scopedBoxIds = new Set<string>();
    const hasDirectBox: boolean = boxMatches.some((m: VoiceBoxMatch) => m.matchedBy !== 'space');
    if (hasDirectBox) {
      scopedBoxIds.add(boxMatches[0].box.id);
      scopeTitle = `${boxMatches[0].space.name}${boxMatches[0].box.name}`;
    } else {
      for (let i = 0; i < boxMatches.length; i++) {
        scopedBoxIds.add(boxMatches[i].box.id);
      }
      scopeTitle = boxMatches[0].space.name;
    }
  }

  const hits: Array<VoiceReadHit> = [];
  for (let i = 0; i < snapshot.items.length; i++) {
    const item: ItemEntity = snapshot.items[i];
    if (scopedBoxIds !== null && !scopedBoxIds.has(item.boxId)) {
      continue;
    }
    const box: BoxEntity | undefined = boxMap.get(item.boxId);
    if (box === undefined) {
      continue;
    }
    const space: SpaceEntity | undefined = spaceMap.get(box.spaceId);
    if (space === undefined) {
      continue;
    }
    const hit: VoiceReadHit = buildReadHit(item, box, space, 100, nowMs);
    if (parsed.expiryScope === VoiceExpiryScope.EXPIRED) {
      if (hit.expiryLevel === ExpiryLevel.EXPIRED) {
        hits.push(hit);
      }
    } else if (hit.expiryLevel === ExpiryLevel.EXPIRED || hit.expiryLevel === ExpiryLevel.SOON) {
      hits.push(hit);
    }
  }
  hits.sort((a: VoiceReadHit, b: VoiceReadHit) => a.daysLeft - b.daysLeft || a.itemName.localeCompare(b.itemName));

  const prefix: string = scopeTitle.length > 0 ? `${scopeTitle}` : '公开收纳';
  let summary: string = '';
  if (hits.length === 0) {
    summary = parsed.expiryScope === VoiceExpiryScope.EXPIRED
      ? `${prefix}暂无已过期物品`
      : `${prefix}暂无临期或过期物品`;
  } else {
    const expiredCount: number = hits.filter((h: VoiceReadHit) => h.expiryLevel === ExpiryLevel.EXPIRED).length;
    const soonCount: number = hits.length - expiredCount;
    const top: VoiceReadHit = hits[0];
    summary = `${prefix}有 ${expiredCount} 件已过期、${soonCount} 件临期，最近是${top.itemName}（${top.daysLabel}）`;
  }
  return {
    parsed: parsed,
    isReadOnly: true,
    readResult: {
      title: parsed.expiryScope === VoiceExpiryScope.EXPIRED ? '已过期清单' : '临期与过期提醒',
      summary: summary,
      hits: hits.slice(0, 20),
      isBoxListing: false,
      boxId: hits.length > 0 ? hits[0].boxId : '',
      boxName: hits.length > 0 ? hits[0].boxName : '',
      spaceName: hits.length > 0 ? hits[0].spaceName : ''
    },
    writePlan: null,
    speakText: clipSpeakText(summary),
    examples: []
  };
}

function createEmptyWritePlan(parsed: ParsedVoiceCommand, snapshot: VoicePublicSnapshot): VoiceWritePlan {
  const category: string = guessCategoryFromName(parsed.itemQuery);
  return {
    resolution: VoiceWriteResolution.NOT_FOUND,
    intent: parsed.intent,
    title: '',
    description: '',
    itemName: parsed.itemQuery,
    quantity: parsed.quantity > 0 ? parsed.quantity : 1,
    expiryDate: parsed.expiryDate,
    category: category,
    remindDays: resolveDefaultRemindDays(category, snapshot.categories),
    inventoryOp: parsed.inventoryOp,
    delta: 0,
    targetQuantity: 0,
    loanStatus: 0,
    loanTo: parsed.loanTo,
    loanDueAt: parsed.loanDueAt,
    selectedItem: null,
    selectedBox: null,
    candidateItems: [],
    candidateBoxes: [],
    availableSpaces: snapshot.spaces.slice(),
    suggestedNewBoxName: parsed.locationQuery,
    sourceBoxName: '',
    sourceSpaceName: '',
    expectedItemUpdatedAt: 0,
    expectedSourceBoxId: ''
  };
}

function evaluatePlaceOrMove(parsed: ParsedVoiceCommand, snapshot: VoicePublicSnapshot): VoiceCommandEvaluation {
  const plan: VoiceWritePlan = createEmptyWritePlan(parsed, snapshot);
  const boxMatches: Array<VoiceBoxMatch> = matchPublicBoxes(parsed.locationQuery, snapshot);
  const itemMatches: Array<VoiceItemMatch> = matchPublicItems(parsed.itemQuery, snapshot);
  plan.candidateBoxes = boxMatches;
  plan.candidateItems = itemMatches;

  if (boxMatches.length === 0) {
    plan.resolution = VoiceWriteResolution.MISSING_BOX;
    plan.title = '未找到目标收纳盒';
    plan.description = `未找到「${parsed.locationQuery}」收纳盒，可点选已有盒或勾选新建`;
    const recentBoxes: Array<VoiceBoxMatch> = [];
    const limit: number = Math.min(MAX_CANDIDATES, snapshot.boxes.length);
    for (let i = 0; i < limit; i++) {
      const b: BoxEntity = snapshot.boxes[i];
      const sp: SpaceEntity | undefined = snapshot.spaces.find((s: SpaceEntity) => s.id === b.spaceId);
      if (sp !== undefined) {
        recentBoxes.push({ box: b, space: sp, score: 0, matchedBy: 'recent' });
      }
    }
    plan.candidateBoxes = recentBoxes;
    if (hasUniqueTopItem(itemMatches)) {
      plan.selectedItem = itemMatches[0];
      plan.sourceBoxName = itemMatches[0].box.name;
      plan.sourceSpaceName = itemMatches[0].space.name;
      plan.expectedItemUpdatedAt = itemMatches[0].item.updatedAt;
      plan.expectedSourceBoxId = itemMatches[0].item.boxId;
    }
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`未找到${parsed.locationQuery}收纳盒，请确认目标位置`),
      examples: []
    };
  }

  if (!hasUniqueTopBox(boxMatches)) {
    plan.resolution = VoiceWriteResolution.AMBIGUOUS_BOX;
    plan.title = '请选择目标收纳盒';
    plan.description = `「${parsed.locationQuery}」匹配到多个公开收纳盒，请点选确认`;
    if (hasUniqueTopItem(itemMatches)) {
      plan.selectedItem = itemMatches[0];
      plan.sourceBoxName = itemMatches[0].box.name;
      plan.sourceSpaceName = itemMatches[0].space.name;
      plan.expectedItemUpdatedAt = itemMatches[0].item.updatedAt;
      plan.expectedSourceBoxId = itemMatches[0].item.boxId;
    }
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`找到多个匹配收纳盒，请点选确认`),
      examples: []
    };
  }

  const targetBox: VoiceBoxMatch = boxMatches[0];
  plan.selectedBox = targetBox;

  // 若物品匹配唯一且高置信，且并非明显“新买入库”，走移动流程（状态 A）
  const isExplicitNewBuy: boolean = /(买了|新买|新增)/.test(parsed.cleanedText);
  if (!isExplicitNewBuy && itemMatches.length > 0 && hasUniqueTopItem(itemMatches) && itemMatches[0].score >= 70) {
    const matchedItem: VoiceItemMatch = itemMatches[0];
    plan.selectedItem = matchedItem;
    plan.itemName = matchedItem.item.name;
    plan.sourceBoxName = matchedItem.box.name;
    plan.sourceSpaceName = matchedItem.space.name;
    plan.expectedItemUpdatedAt = matchedItem.item.updatedAt;
    plan.expectedSourceBoxId = matchedItem.item.boxId;
    if (matchedItem.item.boxId === targetBox.box.id) {
      plan.resolution = VoiceWriteResolution.ALREADY_IN_BOX;
      plan.title = '已在目标收纳盒中';
      plan.description = `「${matchedItem.item.name}」已经在${targetBox.space.name}${targetBox.box.name}中，无需移动`;
      return {
        parsed: parsed,
        isReadOnly: false,
        readResult: null,
        writePlan: plan,
        speakText: clipSpeakText(`${matchedItem.item.name}已经在${targetBox.space.name}${targetBox.box.name}中`),
        examples: []
      };
    }
    plan.resolution = VoiceWriteResolution.MOVE_READY;
    plan.title = '确认移动物品';
    plan.description = `将「${matchedItem.item.name}」从${matchedItem.space.name}${matchedItem.box.name}移到${targetBox.space.name}${targetBox.box.name}`;
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`确认把${matchedItem.item.name}移到${targetBox.space.name}${targetBox.box.name}吗`),
      examples: []
    };
  }

  // 若多个高置信已有物品同名歧义，先让用户选物品（状态 C）
  if (!isExplicitNewBuy && itemMatches.length > 1 && itemMatches[0].score >= 70) {
    plan.resolution = VoiceWriteResolution.AMBIGUOUS_ITEM;
    plan.title = '请选择要移动的物品';
    plan.description = `找到多个与「${parsed.itemQuery}」匹配的物品，请点选或新建入盒`;
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`找到多个${parsed.itemQuery}，请点选确认`),
      examples: []
    };
  }

  // 新物品快速入盒（状态 B）
  plan.resolution = VoiceWriteResolution.CREATE_READY;
  plan.title = '确认快速入盒';
  const expText: string = plan.expiryDate > 0 ? `，有效期至 ${DateUtil.formatDate(plan.expiryDate)}` : '';
  plan.description = `新增「${plan.itemName}」×${plan.quantity} 放入${targetBox.space.name}${targetBox.box.name}${expText}`;
  return {
    parsed: parsed,
    isReadOnly: false,
    readResult: null,
    writePlan: plan,
    speakText: clipSpeakText(`确认把${plan.quantity}件${plan.itemName}放入${targetBox.space.name}${targetBox.box.name}吗`),
    examples: []
  };
}

function evaluateUpdateInventory(parsed: ParsedVoiceCommand, snapshot: VoicePublicSnapshot, nowMs: number): VoiceCommandEvaluation {
  const plan: VoiceWritePlan = createEmptyWritePlan(parsed, snapshot);
  const itemMatches: Array<VoiceItemMatch> = matchPublicItems(parsed.itemQuery, snapshot);
  plan.candidateItems = itemMatches;

  if (itemMatches.length === 0) {
    plan.resolution = VoiceWriteResolution.NOT_FOUND;
    plan.title = '未找到公开物品';
    plan.description = PUBLIC_MISS_TEXT;
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: PUBLIC_MISS_TEXT,
      examples: []
    };
  }

  if (!hasUniqueTopItem(itemMatches)) {
    plan.resolution = VoiceWriteResolution.AMBIGUOUS_ITEM;
    plan.title = '请选择要更新的物品';
    plan.description = `「${parsed.itemQuery}」匹配到多个公开物品，请点选确认`;
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`找到多个匹配物品，请点选确认`),
      examples: []
    };
  }

  const matched: VoiceItemMatch = itemMatches[0];
  plan.selectedItem = matched;
  plan.itemName = matched.item.name;
  plan.sourceBoxName = matched.box.name;
  plan.sourceSpaceName = matched.space.name;
  plan.expectedItemUpdatedAt = matched.item.updatedAt;
  plan.expectedSourceBoxId = matched.item.boxId;
  plan.resolution = VoiceWriteResolution.UPDATE_READY;

  if (parsed.inventoryOp === VoiceInventoryOp.SET_ZERO) {
    plan.targetQuantity = 0;
    plan.delta = -matched.item.quantity;
    plan.title = '确认标记用完';
    plan.description = `将「${matched.item.name}」数量从 ${matched.item.quantity} 置为 0`;
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`确认把${matched.item.name}标记为用完吗`),
      examples: []
    };
  }

  if (parsed.inventoryOp === VoiceInventoryOp.DELTA) {
    plan.delta = parsed.quantity;
    plan.targetQuantity = Math.max(0, matched.item.quantity + parsed.quantity);
    plan.title = parsed.quantity < 0 ? '确认扣减库存' : '确认补充库存';
    plan.description = `将「${matched.item.name}」数量从 ${matched.item.quantity} 调整为 ${plan.targetQuantity}`;
    const verb: string = parsed.quantity < 0 ? '减' : '加';
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`确认把${matched.item.name}${verb}${Math.abs(parsed.quantity)}，改为${plan.targetQuantity}吗`),
      examples: []
    };
  }

  if (parsed.inventoryOp === VoiceInventoryOp.LEND) {
    plan.loanStatus = 2;
    plan.loanTo = parsed.loanTo;
    plan.loanDueAt = parsed.loanDueAt > 0 ? DateUtil.startOfDay(parsed.loanDueAt) : 0;
    const who: string = plan.loanTo.length > 0 ? `给${plan.loanTo}` : '';
    const due: string = plan.loanDueAt > 0 ? `，预计 ${DateUtil.formatDate(plan.loanDueAt)} 归还` : '';
    plan.title = '确认借出登记';
    plan.description = `将「${matched.item.name}」登记为借出${who}${due}`;
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`确认把${matched.item.name}借出${who}吗`),
      examples: []
    };
  }

  if (parsed.inventoryOp === VoiceInventoryOp.RETURN) {
    plan.loanStatus = 0;
    plan.loanTo = '';
    plan.loanDueAt = 0;
    plan.title = '确认归还登记';
    const wasOverdue: boolean = isLoanOverdue(matched.item, DateUtil.startOfDay(nowMs));
    const prefix: string = isLoanActive(matched.item)
      ? (wasOverdue ? '逾期未还，' : '')
      : '当前记录为在位，';
    plan.description = `${prefix}将「${matched.item.name}」恢复为在位状态`;
    return {
      parsed: parsed,
      isReadOnly: false,
      readResult: null,
      writePlan: plan,
      speakText: clipSpeakText(`确认把${matched.item.name}登记为已归还吗`),
      examples: []
    };
  }

  plan.resolution = VoiceWriteResolution.NOT_FOUND;
  return {
    parsed: parsed,
    isReadOnly: false,
    readResult: null,
    writePlan: plan,
    speakText: '请换个说法重试',
    examples: buildDefaultVoiceExamples()
  };
}

/** 综合公开快照评估已解析指令，产出只读结果或受控写操作计划与精炼播报文案。 */
export function evaluateVoiceCommand(
  parsed: ParsedVoiceCommand,
  snapshot: VoicePublicSnapshot,
  nowMs: number
): VoiceCommandEvaluation {
  if (parsed.intent === VoiceIntentKind.LOCATE) {
    return evaluateLocate(parsed, snapshot, nowMs);
  }
  if (parsed.intent === VoiceIntentKind.QUERY_EXPIRY) {
    return evaluateQueryExpiry(parsed, snapshot, nowMs);
  }
  if (parsed.intent === VoiceIntentKind.PLACE_OR_MOVE) {
    return evaluatePlaceOrMove(parsed, snapshot);
  }
  if (parsed.intent === VoiceIntentKind.UPDATE_INVENTORY) {
    return evaluateUpdateInventory(parsed, snapshot, nowMs);
  }
  return {
    parsed: parsed,
    isReadOnly: true,
    readResult: null,
    writePlan: null,
    speakText: '没听懂这句话，可以试试下面的示例指令',
    examples: buildDefaultVoiceExamples()
  };
}

/** 计算字符串 UTF-8 字节长度（纯 ArkTS 实现，零平台依赖）。 */
export function utf8ByteLength(text: string): number {
  let bytes: number = 0;
  for (let i = 0; i < text.length; i++) {
    const code: number = text.charCodeAt(i);
    if (code <= 0x7F) {
      bytes += 1;
    } else if (code <= 0x7FF) {
      bytes += 2;
    } else if (code >= 0xD800 && code <= 0xDBFF && i + 1 < text.length) {
      const low: number = text.charCodeAt(i + 1);
      if (low >= 0xDC00 && low <= 0xDFFF) {
        bytes += 4;
        i++;
      } else {
        bytes += 3;
      }
    } else {
      bytes += 3;
    }
  }
  return bytes;
}

/**
 * 清洗端侧 ASR 系统热词（sysGeneralLexicon）：
 * - HarmonyOS AI_TEXT CheckLexicons 底层按 UTF-8 字节长度校验（上限 20 字节，约 6 个汉字），
 *   单条超限会触发 createEngine 失败（1002200001）。
 * - 含空白/标点或超长名称按分隔符拆出合法中英文数字子词，统一限制 UTF-8 ≤ 18 字节，去重并限制最多 200 条。
 */
export function sanitizeVoiceHotwords(hotwords?: Array<string>, maxCount: number = 200): Array<string> {
  if (hotwords === undefined || hotwords.length === 0 || maxCount <= 0) {
    return [];
  }
  const maxBytes: number = 18;
  const seen: Set<string> = new Set<string>();
  const out: Array<string> = [];
  const pushIfValid = (raw: string): void => {
    if (out.length >= maxCount) {
      return;
    }
    const clean: string = raw.trim();
    if (clean.length < 2) {
      return;
    }
    if (!/^[\u4e00-\u9fa5A-Za-z0-9]+$/.test(clean)) {
      return;
    }
    const byteLen: number = utf8ByteLength(clean);
    if (byteLen < 2 || byteLen > maxBytes) {
      return;
    }
    if (!seen.has(clean)) {
      seen.add(clean);
      out.push(clean);
    }
  };

  for (let i = 0; i < hotwords.length && out.length < maxCount; i++) {
    const entry: string = hotwords[i].trim();
    if (entry.length < 2) {
      continue;
    }
    if (/^[\u4e00-\u9fa5A-Za-z0-9]+$/.test(entry) && utf8ByteLength(entry) <= maxBytes) {
      pushIfValid(entry);
      continue;
    }
    const parts: Array<string> = entry.split(/[^\u4e00-\u9fa5A-Za-z0-9]+/);
    for (let p = 0; p < parts.length && out.length < maxCount; p++) {
      pushIfValid(parts[p]);
    }
  }
  return out;
}

/**
 * 从 16-bit Signed Little-Endian PCM 字节流估算归一化音量 [0, 1]，
 * 用于全屏收音浮层的实时声浪反馈（仅内存计算，零落盘、零平台依赖）。
 */
export function computePcmVolumeLevel(pcmBytes: Uint8Array): number {
  const usableBytes: number = pcmBytes.length - (pcmBytes.length % 2);
  if (usableBytes < 2) {
    return 0;
  }
  const stepBytes: number = usableBytes >= 32 ? 8 : 2;
  let sumSq: number = 0;
  let count: number = 0;
  for (let i = 0; i + 1 < usableBytes; i += stepBytes) {
    let sample: number = pcmBytes[i] | (pcmBytes[i + 1] << 8);
    if (sample >= 0x8000) {
      sample -= 0x10000;
    }
    const norm: number = sample / 32768.0;
    sumSq += norm * norm;
    count++;
  }
  if (count === 0) {
    return 0;
  }
  const rms: number = Math.sqrt(sumSq / count);
  const noiseFloor: number = 0.008;
  if (rms <= noiseFloor) {
    return 0;
  }
  const boosted: number = Math.pow((rms - noiseFloor) / 0.24, 0.65);
  return Math.max(0, Math.min(1, boosted));
}

/** 根据实时字幕内容返回轻量意图预览标签，供全屏收音字幕区实时提示。 */
export function resolveLiveIntentBadge(text: string, nowMs: number = 0): string {
  const trimmed: string = text.trim();
  if (trimmed.length < 2) {
    return '';
  }
  const intent: VoiceIntentKind = parseVoiceCommand(trimmed, nowMs > 0 ? nowMs : 1700000000000).intent;
  if (intent === VoiceIntentKind.LOCATE) {
    return '找物品';
  }
  if (intent === VoiceIntentKind.QUERY_EXPIRY) {
    return '查效期';
  }
  if (intent === VoiceIntentKind.PLACE_OR_MOVE) {
    return '放物 / 移物';
  }
  if (intent === VoiceIntentKind.UPDATE_INVENTORY) {
    return '库存 / 借还';
  }
  return '关键词搜索';
}
