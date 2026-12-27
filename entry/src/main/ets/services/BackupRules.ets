import { validInventoryFields } from '../common/InventoryRules';
import { AttachmentMeta, CategoryEntity } from '../common/Types';
import { seedCategories } from '../common/RdbSchemaRules';
import { categoryName, validDays, decodeTagsJson, encodeTagsJson } from '../common/CategoryTagRules';
import {
  BackupIssue,
  BackupManifest,
  BackupPreviewInfo,
  BoxEntity,
  ItemEntity,
  RestoreJobEntity,
  RestoreProgress,
  RestoreStage,
  SpaceEntity
} from '../common/Types';
import { BackupLimits, PathConstants } from '../common/Constants';

/**
 * 备份归档的纯核心规则：不依赖任何 @kit.* 系统能力，可直接在本地单元测试中验证。
 * ArchiveBackupService 只负责收集事实（ZIP 是否有效、目录是否安全、贴纸是否可读等）并调用这里的规则。
 */

// ---------------------------------------------------------------------------
// 原始 JSON 结构（用于校验任意来源的 manifest.json）
// ---------------------------------------------------------------------------

interface RawSpace {
  isLocked?: number;
  mapImagePath?: string;
  id?: string;
  name?: string;
  iconKey?: string;
  accentColor?: string;
  sortOrder?: number;
  nfcUid?: string;
  nfcBoundAt?: number;
  createdAt?: number;
  updatedAt?: number;
}

interface RawBox {
  isLocked?: number;
  iconKey?: string;
  mapX?: number;
  mapY?: number;
  id?: string;
  spaceId?: string;
  name?: string;
  codeLabel?: string;
  colorTag?: string;
  locationNote?: string;
  nfcUid?: string;
  nfcBoundAt?: number;
  sortOrder?: number;
  createdAt?: number;
  updatedAt?: number;
}

interface RawItem {
  tagsJson?: string;
  attachmentsJson?: string;
  stickerStyleJson?: string;
  stickerSourcePath?: string;
  id?: string;
  boxId?: string;
  name?: string;
  category?: string;
  quantity?: number;
  stickerPath?: string;
  isFallbackSticker?: number;
  minQuantity?: number;
  paoMonths?: number;
  openedAt?: number;
  loanStatus?: number;
  loanTo?: string;
  loanDueAt?: number;
  expiryDate?: number;
  remindDays?: number;
  note?: string;
  sortOrder?: number;
  createdAt?: number;
  updatedAt?: number;
}

interface RawManifest {
  categories?: CategoryEntity[];
  attachmentFiles?: string[];
  mapFiles?: string[];
  stickerSourceFiles?: string[];
  schemaVersion?: number;
  appVersion?: string;
  exportedAt?: number;
  spaces?: Array<RawSpace | null>;
  boxes?: Array<RawBox | null>;
  items?: Array<RawItem | null>;
  stickerFiles?: Array<string>;
}

// ---------------------------------------------------------------------------
// 事实输入与结果结构
// ---------------------------------------------------------------------------

export interface StickerProbe {
  relPath: string;
  exists: boolean;
  readable: boolean;
  pngOk: boolean;
  decodedOk: boolean;
  size: number;
  error: string;
}

export interface ArchiveEnvelope {
  zipMagicOk: boolean;
  archiveBytes: number;
  manifestExists: boolean;
  manifestReadError: string;
  manifestBytes: number;
  entriesSafe: boolean;
  entriesError: string;
  entryCount: number;
  extractedBytes: number;
}

export interface ExtractedEntry {
  path: string;
  isDir: boolean;
  size: number;
}

export interface ZipDirectoryPrecheck {
  ok: boolean;
  error: string;
  entryCount: number;
  totalUncompressed: number;
  entries: Array<ExtractedEntry>;
}

export interface ExtractionScan {
  safe: boolean;
  error: string;
  totalBytes: number;
  entryCount: number;
}

export interface ManifestCheckResult {
  ok: boolean;
  issues: Array<BackupIssue>;
  manifest: BackupManifest | null;
  referencedStickerPaths: Array<string>;
  stickerOwners: Map<string, string>;
  preview: BackupPreviewInfo | null;
}

export interface BackupEvaluation {
  ok: boolean;
  issues: Array<BackupIssue>;
  manifest: BackupManifest | null;
  referencedStickerPaths: Array<string>;
  preview: BackupPreviewInfo | null;
}

export interface StickerPlan {
  spaces: SpaceEntity[];
  pathMap: Map<string, string>;
  sourcePaths: Array<string>;
  newStickerPaths: Array<string>;
  cleanupCandidates: Array<string>;
  items: Array<ItemEntity>;
}

export interface RecoveryDecision {
  deletePaths: Array<string>;
  nextProgress: number;
  refreshForms: boolean;
  errorMessage: string;
  message: string;
}

// ---------------------------------------------------------------------------
// 基础工具
// ---------------------------------------------------------------------------

function makeIssue(code: string, message: string): BackupIssue {
  const issue: BackupIssue = { code: code, message: message };
  return issue;
}

function pushIssue(issues: Array<BackupIssue>, code: string, message: string): void {
  if (issues.length < BackupLimits.MAX_ISSUE_COUNT) {
    issues.push(makeIssue(code, message));
  }
}

function isNumberValue(value: number | undefined | null): boolean {
  return typeof value === 'number' && Number.isFinite(value);
}

function isIntegerValue(value: number | undefined | null): boolean {
  return isNumberValue(value) && Math.floor(value as number) === value;
}

function formatMb(bytes: number): string {
  return `${Math.round((bytes / 1048576) * 10) / 10}`;
}

export function hasPngSignature(bytes: Array<number>): boolean {
  if (bytes.length < 8) {
    return false;
  }
  return bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4E && bytes[3] === 0x47 &&
    bytes[4] === 0x0D && bytes[5] === 0x0A && bytes[6] === 0x1A && bytes[7] === 0x0A;
}

export function isStickerRelPath(path: string): boolean {
  if (path.length === 0 || path.length > 240) {
    return false;
  }
  const pattern: RegExp = new RegExp('^stickers/[a-zA-Z0-9._-]+\\.png$');
  if (!pattern.test(path)) {
    return false;
  }
  const base: string = path.substring(PathConstants.STICKER_DIR.length + 1);
  if (base === '.png' || base.indexOf('..') >= 0) {
    return false;
  }
  return true;
}

function imagePath(path: string, dir: string): boolean {
  return typeof path === 'string' && path.length <= 240 && path.startsWith(dir + '/') && !path.includes('..') &&
    /^[a-zA-Z0-9._-]+\.(jpg|jpeg|png|webp)$/.test(path.substring(dir.length + 1));
}

export function isAttachmentRelPath(path: string): boolean {
  return imagePath(path, PathConstants.ATTACHMENT_DIR);
}

export function isMapRelPath(path: string): boolean {
  return imagePath(path, PathConstants.MAP_DIR);
}

export function isStickerSourceRelPath(path: string): boolean {
  return imagePath(path, PathConstants.STICKER_SOURCE_DIR);
}

export function isManagedMediaRelPath(path: string): boolean {
  return typeof path === 'string' && (isStickerRelPath(path) || isAttachmentRelPath(path) ||
    isMapRelPath(path) || isStickerSourceRelPath(path));
}

export function hasJpegSignature(bytes: number[]): boolean {
  return bytes[0] === 255 && bytes[1] === 216 && bytes[2] === 255;
}

export function hasWebpSignature(bytes: number[]): boolean {
  return bytes.slice(0, 4).join(',') === '82,73,70,70' && bytes.slice(8, 12).join(',') === '87,69,66,80';
}

export function hasValidMediaSignature(path: string, bytes: number[]): boolean {
  if (!isManagedMediaRelPath(path)) return false;
  if (path.endsWith('.png')) return hasPngSignature(bytes);
  return path.endsWith('.webp') ? hasWebpSignature(bytes) : hasJpegSignature(bytes);
}

export function buildV3Manifest(spaces: SpaceEntity[], boxes: BoxEntity[], items: ItemEntity[],
  categories: CategoryEntity[], exportedAt: number): BackupManifest {
  for (const it of items) {
    if (!validInventoryFields(it)) throw new Error('物品库存、效期或借出信息不符合归档要求');
  }
  const files = mediaPaths(spaces, items);
  return {
    schemaVersion: 3, appVersion: '1.1.0', exportedAt: exportedAt,
    spaces: spaces, boxes: boxes, items: items, categories: categories,
    stickerFiles: files.filter(isStickerRelPath), mapFiles: files.filter(isMapRelPath),
    stickerSourceFiles: files.filter(isStickerSourceRelPath), attachmentFiles: files.filter(isAttachmentRelPath)
  };
}

export function attachmentsOf(item: ItemEntity): AttachmentMeta[] {
  const list = JSON.parse(item.attachmentsJson ?? '[]') as AttachmentMeta[];
  if (!Array.isArray(list)) throw new Error('附件列表格式错误');
  for (const a of list) {
    if (!a || !isAttachmentRelPath(a.path)) throw new Error('附件路径非法');
  }
  return list;
}

export function mediaPaths(spaces: SpaceEntity[], items: ItemEntity[]): string[] {
  const paths = new Set<string>();
  for (const space of spaces) {
    if (space.mapImagePath !== undefined && space.mapImagePath !== '') {
      if (!isMapRelPath(space.mapImagePath)) throw new Error('地图路径非法');
      paths.add(space.mapImagePath);
    }
  }
  for (const item of items) {
    if (item.stickerPath) {
      if (!isStickerRelPath(item.stickerPath)) throw new Error('贴纸路径非法');
      paths.add(item.stickerPath);
    }
    if (item.stickerSourcePath !== undefined && item.stickerSourcePath !== '') {
      if (!isStickerSourceRelPath(item.stickerSourcePath)) throw new Error('原图路径非法');
      paths.add(item.stickerSourcePath);
    }
    for (const a of attachmentsOf(item)) paths.add(a.path);
  }
  return Array.from(paths);
}

function restoredCategories(raw: CategoryEntity[] | undefined, items: ItemEntity[]): CategoryEntity[] {
  if (raw !== undefined && !Array.isArray(raw)) throw new Error('分类列表非法');
  const list = raw ? raw.slice() : seedCategories();
  const ids = new Set<string>();
  const names = new Set<string>();
  for (const c of list) {
    const legacy = c && typeof c.id === 'string' && c.id.startsWith('legacy_') &&
      typeof c.name === 'string' && c.name.length > 32 && c.name.length <= 64;
    if (!c || !c.id || typeof c.id !== 'string' || (!legacy && (!categoryName(c.name) || c.name !== categoryName(c.name))) ||
      !validDays(c.defaultRemindDays) || !/^#[a-fA-F0-9]{6}$/.test(c.color) || typeof c.iconKey !== 'string' ||
      ![0, 1].includes(c.isBuiltin) || !Number.isInteger(c.sortOrder) || !Number.isFinite(c.createdAt) ||
      !Number.isFinite(c.updatedAt) || ids.has(c.id) || names.has(c.name)) throw new Error('分类数据无效');
    ids.add(c.id);
    names.add(c.name);
  }
  for (const seed of seedCategories()) {
    if (!ids.has(seed.id) && !names.has(seed.name)) {
      list.push(seed);
      ids.add(seed.id);
      names.add(seed.name);
    }
  }
  for (const item of items) {
    const name = categoryName(item.category);
    if (!name || names.has(name)) continue;
    let id = 'legacy_' + list.length;
    while (ids.has(id)) id += '_';
    list.push({ id: id, name: name, color: '#D97742', iconKey: 'box', defaultRemindDays: 30,
      isBuiltin: 0, sortOrder: list.length, createdAt: 0, updatedAt: 0 });
    names.add(name);
    ids.add(id);
  }
  return list;
}

export function isStickerFileName(name: string): boolean {
  if (name.length === 0 || name.length > 240) {
    return false;
  }
  const pattern: RegExp = new RegExp('^[a-zA-Z0-9._-]+\\.png$');
  if (!pattern.test(name)) {
    return false;
  }
  if (name === '.png' || name.indexOf('..') >= 0) {
    return false;
  }
  return true;
}

/**
 * 归档内路径安全检查：只允许相对路径、禁止 ..、盘符、反斜杠、控制字符，限制层级深度。
 * 以 '/' 结尾的目录项会被自动去掉末尾斜杠后再检查。
 */
export function isSafeArchiveEntryName(name: string): boolean {
  if (name.length === 0 || name.length > 512) {
    return false;
  }
  for (let i = 0; i < name.length; i++) {
    const code: number = name.charCodeAt(i);
    if (code < 0x20 || code === 0x7F) {
      return false;
    }
  }
  if (name.indexOf('\\') >= 0 || name.indexOf(':') >= 0) {
    return false;
  }
  let normalized: string = name;
  if (normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  if (normalized.length === 0 || normalized.startsWith('/')) {
    return false;
  }
  const parts: Array<string> = normalized.split('/');
  if (parts.length > BackupLimits.MAX_EXTRACT_DEPTH) {
    return false;
  }
  for (let i = 0; i < parts.length; i++) {
    const part: string = parts[i];
    if (part.length === 0 || part === '.' || part === '..') {
      return false;
    }
  }
  return true;
}

/**
 * 对解压后的条目清单做体积、数量与路径安全扫描。
 */
export function evaluateExtractedEntries(entries: Array<ExtractedEntry>): ExtractionScan {
  let totalBytes: number = 0;
  const count: number = entries.length;
  if (count > BackupLimits.MAX_EXTRACTED_ENTRIES) {
    const scan: ExtractionScan = {
      safe: false,
      error: `文件数量 ${count} 个，超过上限 ${BackupLimits.MAX_EXTRACTED_ENTRIES} 个`,
      totalBytes: totalBytes,
      entryCount: count
    };
    return scan;
  }
  for (let i = 0; i < count; i++) {
    const entry: ExtractedEntry = entries[i];
    if (!isSafeArchiveEntryName(entry.path)) {
      const scan: ExtractionScan = {
        safe: false,
        error: `发现不安全路径「${entry.path.length > 80 ? entry.path.substring(0, 80) + '…' : entry.path}」`,
        totalBytes: totalBytes,
        entryCount: count
      };
      return scan;
    }
    if (!entry.isDir && entry.size > 0) {
      totalBytes += entry.size;
      if (totalBytes > BackupLimits.MAX_EXTRACTED_BYTES) {
        const scan: ExtractionScan = {
          safe: false,
          error: `解压总体积超过上限 ${formatMb(BackupLimits.MAX_EXTRACTED_BYTES)} MB`,
          totalBytes: totalBytes,
          entryCount: count
        };
        return scan;
      }
    }
  }
  const scanOk: ExtractionScan = {
    safe: true,
    error: '',
    totalBytes: totalBytes,
    entryCount: count
  };
  return scanOk;
}

// ---------------------------------------------------------------------------
// ZIP 中央目录预检（不解压即可拒绝危险路径、异常文件数量与解压体积）
// ---------------------------------------------------------------------------

function readU16LE(data: Uint8Array, offset: number): number {
  return (data[offset] & 0xFF) | ((data[offset + 1] & 0xFF) << 8);
}

function readU32LE(data: Uint8Array, offset: number): number {
  const value: number = (data[offset] & 0xFF) + (data[offset + 1] & 0xFF) * 256 +
    (data[offset + 2] & 0xFF) * 65536 + (data[offset + 3] & 0xFF) * 16777216;
  return value;
}

function isDotSegment(data: Uint8Array, start: number, length: number): boolean {
  if (length === 1) {
    return data[start] === 0x2E;
  }
  if (length === 2) {
    return data[start] === 0x2E && data[start + 1] === 0x2E;
  }
  return false;
}

/**
 * 逐字节检查归档条目名：拒绝空名、绝对路径、.. / . 段、反斜杠、盘符冒号、控制字符与过深层级。
 */
function checkEntryNameBytes(data: Uint8Array, start: number, len: number): string {
  if (len === 0) {
    return '文件名为空';
  }
  if (len > 512) {
    return '文件名过长';
  }
  let end: number = len;
  if (data[start + len - 1] === 0x2F) {
    end = len - 1;
  }
  if (end === 0) {
    return '文件名为空';
  }
  if (data[start] === 0x2F) {
    return '绝对路径';
  }
  let segmentStart: number = 0;
  let depth: number = 1;
  for (let i = 0; i < end; i++) {
    const b: number = data[start + i];
    if (b === 0x2F) {
      const segLen: number = i - segmentStart;
      if (segLen === 0) {
        return '包含空路径段';
      }
      if (isDotSegment(data, start + segmentStart, segLen)) {
        return '包含相对路径段';
      }
      depth++;
      if (depth > BackupLimits.MAX_EXTRACT_DEPTH) {
        return '路径层级过深';
      }
      segmentStart = i + 1;
    } else {
      if (b < 0x20 || b === 0x7F) {
        return '包含控制字符';
      }
      if (b === 0x5C) {
        return '包含反斜杠';
      }
      if (b === 0x3A) {
        return '包含冒号';
      }
    }
  }
  const lastLen: number = end - segmentStart;
  if (lastLen === 0) {
    return '包含空路径段';
  }
  if (isDotSegment(data, start + segmentStart, lastLen)) {
    return '包含相对路径段';
  }
  return '';
}

function previewEntryName(data: Uint8Array, start: number, len: number): string {
  const max: number = Math.min(len, 120);
  let out: string = '';
  for (let i = 0; i < max; i++) {
    const b: number = data[start + i];
    if (b >= 0x20 && b <= 0x7E) {
      out += String.fromCharCode(b);
    } else {
      out += '?';
    }
  }
  if (len > max) {
    out += '…';
  }
  return out;
}

/**
 * 解析 ZIP 中央目录（由服务层从文件尾部定位并读取后传入）：
 * 在真正调用 zlib 解压之前就完成危险路径、文件数量与解压体积控制。
 */
export function parseZipCentralDirectory(data: Uint8Array, expectedEntries: number): ZipDirectoryPrecheck {
  const entries: Array<ExtractedEntry> = [];
  let offset: number = 0;
  let count: number = 0;
  let total: number = 0;
  while (offset < data.length) {
    if (offset + 46 > data.length) {
      const truncated: ZipDirectoryPrecheck = {
        ok: false, error: 'ZIP 中央目录不完整', entryCount: count, totalUncompressed: total, entries: entries
      };
      return truncated;
    }
    const sigOk: boolean = data[offset] === 0x50 && data[offset + 1] === 0x4B &&
      data[offset + 2] === 0x01 && data[offset + 3] === 0x02;
    if (!sigOk) {
      const badSig: ZipDirectoryPrecheck = {
        ok: false, error: 'ZIP 中央目录结构损坏', entryCount: count, totalUncompressed: total, entries: entries
      };
      return badSig;
    }
    const compressedSize: number = readU32LE(data, offset + 20);
    const uncompressedSize: number = readU32LE(data, offset + 24);
    if (compressedSize === 0xFFFFFFFF || uncompressedSize === 0xFFFFFFFF) {
      const zip64: ZipDirectoryPrecheck = {
        ok: false, error: '归档使用了 ZIP64 扩展结构，超出支持范围', entryCount: count,
        totalUncompressed: total, entries: entries
      };
      return zip64;
    }
    const nameLen: number = readU16LE(data, offset + 28);
    const extraLen: number = readU16LE(data, offset + 30);
    const commentLen: number = readU16LE(data, offset + 32);
    const nameStart: number = offset + 46;
    if (nameStart + nameLen > data.length) {
      const nameOverflow: ZipDirectoryPrecheck = {
        ok: false, error: 'ZIP 中央目录条目名称越界', entryCount: count, totalUncompressed: total, entries: entries
      };
      return nameOverflow;
    }
    const nameReason: string = checkEntryNameBytes(data, nameStart, nameLen);
    const preview: string = previewEntryName(data, nameStart, nameLen);
    if (nameReason.length > 0) {
      const unsafe: ZipDirectoryPrecheck = {
        ok: false, error: `发现不安全路径「${preview}」：${nameReason}`, entryCount: count,
        totalUncompressed: total, entries: entries
      };
      return unsafe;
    }
    count++;
    if (count > BackupLimits.MAX_EXTRACTED_ENTRIES) {
      const tooMany: ZipDirectoryPrecheck = {
        ok: false, error: `文件数量超过上限 ${BackupLimits.MAX_EXTRACTED_ENTRIES} 个`, entryCount: count,
        totalUncompressed: total, entries: entries
      };
      return tooMany;
    }
    const isDir: boolean = nameLen > 0 && data[nameStart + nameLen - 1] === 0x2F;
    if (isDir) {
      const dirEntry: ExtractedEntry = { path: preview, isDir: true, size: 0 };
      entries.push(dirEntry);
    } else {
      total += uncompressedSize;
      if (total > BackupLimits.MAX_EXTRACTED_BYTES) {
        const tooBig: ZipDirectoryPrecheck = {
          ok: false, error: `声明解压总体积超过上限 ${formatMb(BackupLimits.MAX_EXTRACTED_BYTES)} MB`,
          entryCount: count, totalUncompressed: total, entries: entries
        };
        return tooBig;
      }
      const fileEntry: ExtractedEntry = { path: preview, isDir: false, size: uncompressedSize };
      entries.push(fileEntry);
    }
    offset = nameStart + nameLen + extraLen + commentLen;
  }
  if (count !== expectedEntries) {
    const mismatch: ZipDirectoryPrecheck = {
      ok: false, error: `ZIP 目录条目数量不一致（声明 ${expectedEntries} 个，实际 ${count} 个）`,
      entryCount: count, totalUncompressed: total, entries: entries
    };
    return mismatch;
  }
  const ok: ZipDirectoryPrecheck = {
    ok: true, error: '', entryCount: count, totalUncompressed: total, entries: entries
  };
  return ok;
}

// ---------------------------------------------------------------------------
// 第一阶段：归档外壳（ZIP、manifest 存在性、解压条目）
// ---------------------------------------------------------------------------

export function checkArchiveEnvelope(env: ArchiveEnvelope): Array<BackupIssue> {
  const issues: Array<BackupIssue> = [];
  if (!env.zipMagicOk) {
    pushIssue(issues, 'ARCHIVE_ZIP_INVALID', '所选文件不是有效的 ZIP 归档');
  }
  if (env.archiveBytes <= 0) {
    pushIssue(issues, 'ARCHIVE_EMPTY', '归档文件为空');
  } else if (env.archiveBytes > BackupLimits.MAX_ARCHIVE_BYTES) {
    pushIssue(issues, 'ARCHIVE_TOO_LARGE',
      `归档文件过大（${formatMb(env.archiveBytes)} MB，上限 ${formatMb(BackupLimits.MAX_ARCHIVE_BYTES)} MB）`);
  }
  if (!env.entriesSafe) {
    pushIssue(issues, 'ARCHIVE_ENTRY_UNSAFE',
      `归档包含异常文件或路径：${env.entriesError.length > 0 ? env.entriesError : '未知原因'}`);
  } else {
    if (env.entryCount > BackupLimits.MAX_EXTRACTED_ENTRIES) {
      pushIssue(issues, 'ARCHIVE_TOO_MANY_ENTRIES',
        `归档内文件数量异常（${env.entryCount} 个，上限 ${BackupLimits.MAX_EXTRACTED_ENTRIES} 个）`);
    }
    if (env.extractedBytes > BackupLimits.MAX_EXTRACTED_BYTES) {
      pushIssue(issues, 'ARCHIVE_EXPANDED_TOO_LARGE',
        `归档解压体积异常（${formatMb(env.extractedBytes)} MB，上限 ${formatMb(BackupLimits.MAX_EXTRACTED_BYTES)} MB）`);
    }
  }
  if (!env.manifestExists) {
    pushIssue(issues, 'MANIFEST_MISSING', '归档缺少 manifest.json');
  } else {
    if (env.manifestReadError.length > 0) {
      pushIssue(issues, 'MANIFEST_UNREADABLE', `无法读取 manifest.json：${env.manifestReadError}`);
    }
    if (env.manifestBytes > BackupLimits.MAX_MANIFEST_BYTES) {
      pushIssue(issues, 'MANIFEST_TOO_LARGE',
        `manifest.json 体积异常（${formatMb(env.manifestBytes)} MB，上限 ${formatMb(BackupLimits.MAX_MANIFEST_BYTES)} MB）`);
    }
  }
  return issues;
}

// ---------------------------------------------------------------------------
// 第二阶段：manifest 内容校验 + 旧版本默认值归一化
// ---------------------------------------------------------------------------

function checkIdValue(value: string | undefined): string {
  if (typeof value !== 'string') {
    return 'ID 缺失或不是字符串';
  }
  if (value.trim().length === 0) {
    return 'ID 为空';
  }
  if (value.length > BackupLimits.MAX_ID_LENGTH) {
    return `ID 长度超过 ${BackupLimits.MAX_ID_LENGTH} 个字符`;
  }
  for (let i = 0; i < value.length; i++) {
    const code: number = value.charCodeAt(i);
    if (code < 0x20 || code === 0x7F) {
      return 'ID 包含非法控制字符';
    }
  }
  return '';
}

function checkNameValue(value: string | undefined): string {
  if (typeof value !== 'string') {
    return '名称缺失或不是字符串';
  }
  if (value.trim().length === 0) {
    return '名称为空';
  }
  if (value.length > BackupLimits.MAX_NAME_LENGTH) {
    return `名称长度超过 ${BackupLimits.MAX_NAME_LENGTH} 个字符`;
  }
  return '';
}

function normalizeOptionalText(value: string | undefined | null, fallback: string, label: string,
  maxLen: number, issues: Array<BackupIssue>): string {
  if (value === undefined || value === null) {
    return fallback;
  }
  if (typeof value !== 'string') {
    pushIssue(issues, 'FIELD_TYPE_INVALID', `${label} 字段类型非法`);
    return fallback;
  }
  if (value.length > maxLen) {
    pushIssue(issues, 'FIELD_TOO_LONG', `${label} 字段过长（上限 ${maxLen} 个字符）`);
    return fallback;
  }
  return value;
}

function normalizeOptionalInt(value: number | undefined | null, fallback: number, min: number, max: number,
  label: string, code: string, issues: Array<BackupIssue>): number {
  if (value === undefined || value === null) {
    return fallback;
  }
  if (!isIntegerValue(value) || (value as number) < min || (value as number) > max) {
    pushIssue(issues, code, `${label} 非法（值：${value}）`);
    return fallback;
  }
  return value as number;
}

function normalizeNfcUid(value: string | undefined | null, label: string, issues: Array<BackupIssue>): string {
  if (value === undefined || value === null) {
    return '';
  }
  if (typeof value !== 'string') {
    pushIssue(issues, 'NFC_UID_INVALID', `${label} 的 NFC UID 不是字符串`);
    return '';
  }
  if (value.length > 128) {
    pushIssue(issues, 'NFC_UID_INVALID', `${label} 的 NFC UID 过长`);
    return '';
  }
  for (let i = 0; i < value.length; i++) {
    const code: number = value.charCodeAt(i);
    if (code <= 0x20 || code === 0x7F) {
      pushIssue(issues, 'NFC_UID_INVALID', `${label} 的 NFC UID 包含空白或控制字符`);
      return '';
    }
  }
  return value.trim().toUpperCase();
}

/** 读取可选排序号：旧版备份缺失或非法时返回 -1（归一阶段按创建时间补到末尾） */
function backupLegacySortOrder(value: number | undefined): number {
  if (typeof value === 'number' && Number.isFinite(value) && value >= 0) {
    return Math.floor(value);
  }
  return -1;
}

function compareSortThenCreated(orderA: number, createdA: number, idA: string,
  orderB: number, createdB: number, idB: string): number {
  const oa: number = orderA >= 0 ? orderA : Number.MAX_SAFE_INTEGER;
  const ob: number = orderB >= 0 ? orderB : Number.MAX_SAFE_INTEGER;
  if (oa !== ob) {
    return oa < ob ? -1 : 1;
  }
  if (createdA !== createdB) {
    return createdA < createdB ? -1 : 1;
  }
  return idA < idB ? -1 : (idA > idB ? 1 : 0);
}

/**
 * 归档导入时归一排序号：
 * - 同一父级内按 (sortOrder, createdAt, id) 稳定排序后重写为 0..n-1；
 * - 旧备份缺少 sortOrder 时使用 -1 哨兵，排在同级已有排序之后并按创建时间顺序补齐，
 *   从而与升级前「创建时间顺序」的显示结果保持一致。
 */
function normalizeManifestSortOrders(spaces: Array<SpaceEntity>, boxes: Array<BoxEntity>,
  items: Array<ItemEntity>): void {
  spaces.sort((a: SpaceEntity, b: SpaceEntity): number =>
    compareSortThenCreated(a.sortOrder, a.createdAt, a.id, b.sortOrder, b.createdAt, b.id));
  for (let i = 0; i < spaces.length; i++) {
    spaces[i].sortOrder = i;
  }
  const boxGroups: Map<string, Array<BoxEntity>> = new Map<string, Array<BoxEntity>>();
  for (let i = 0; i < boxes.length; i++) {
    const box: BoxEntity = boxes[i];
    const group: Array<BoxEntity> | undefined = boxGroups.get(box.spaceId);
    if (group === undefined) {
      boxGroups.set(box.spaceId, [box]);
    } else {
      group.push(box);
    }
  }
  boxGroups.forEach((group: Array<BoxEntity>) => {
    group.sort((a: BoxEntity, b: BoxEntity): number =>
      compareSortThenCreated(a.sortOrder, a.createdAt, a.id, b.sortOrder, b.createdAt, b.id));
    for (let i = 0; i < group.length; i++) {
      group[i].sortOrder = i;
    }
  });
  boxes.sort((a: BoxEntity, b: BoxEntity): number => {
    if (a.spaceId !== b.spaceId) {
      return a.spaceId < b.spaceId ? -1 : 1;
    }
    return a.sortOrder - b.sortOrder;
  });
  const itemGroups: Map<string, Array<ItemEntity>> = new Map<string, Array<ItemEntity>>();
  for (let i = 0; i < items.length; i++) {
    const item: ItemEntity = items[i];
    const group: Array<ItemEntity> | undefined = itemGroups.get(item.boxId);
    if (group === undefined) {
      itemGroups.set(item.boxId, [item]);
    } else {
      group.push(item);
    }
  }
  itemGroups.forEach((group: Array<ItemEntity>) => {
    group.sort((a: ItemEntity, b: ItemEntity): number =>
      compareSortThenCreated(a.sortOrder, a.createdAt, a.id, b.sortOrder, b.createdAt, b.id));
    for (let i = 0; i < group.length; i++) {
      group[i].sortOrder = i;
    }
  });
  items.sort((a: ItemEntity, b: ItemEntity): number => {
    if (a.boxId !== b.boxId) {
      return a.boxId < b.boxId ? -1 : 1;
    }
    return a.sortOrder - b.sortOrder;
  });
}

export function checkManifestText(text: string, nowMs: number): ManifestCheckResult {
  const issues: Array<BackupIssue> = [];
  const referenced: Array<string> = [];
  const owners: Map<string, string> = new Map<string, string>();

  let raw: RawManifest | null = null;
  try {
    const parsed: RawManifest = JSON.parse(text) as RawManifest;
    raw = parsed;
  } catch (err) {
    raw = null;
  }
  if (raw === null || typeof raw !== 'object') {
    pushIssue(issues, 'MANIFEST_PARSE_FAILED', 'manifest.json 无法解析：不是有效的 JSON 对象');
    const failed: ManifestCheckResult = {
      ok: false, issues: issues, manifest: null, referencedStickerPaths: referenced,
      stickerOwners: owners, preview: null
    };
    return failed;
  }

  const schemaVersion: number | undefined = raw.schemaVersion;
  if (schemaVersion === undefined || schemaVersion === null || typeof schemaVersion !== 'number') {
    pushIssue(issues, 'SCHEMA_VERSION_MISSING', '归档缺少 schemaVersion，无法确认备份版本');
  } else if (!isIntegerValue(schemaVersion) || (schemaVersion !== 1 && schemaVersion !== 2 && schemaVersion !== 3)) {
    pushIssue(issues, 'SCHEMA_VERSION_UNSUPPORTED',
      `不支持的归档版本（schemaVersion=${schemaVersion}），仅支持 v1 / v2 / v3`);
  }

  if (!Array.isArray(raw.spaces) || !Array.isArray(raw.boxes) || !Array.isArray(raw.items)) {
    pushIssue(issues, 'DATA_STRUCTURE_INVALID', '归档数据结构不完整：spaces、boxes、items 必须为数组');
    const failed: ManifestCheckResult = {
      ok: false, issues: issues, manifest: null, referencedStickerPaths: referenced,
      stickerOwners: owners, preview: null
    };
    return failed;
  }

  const rawSpaces: Array<RawSpace | null> = raw.spaces;
  const rawBoxes: Array<RawBox | null> = raw.boxes;
  const rawItems: Array<RawItem | null> = raw.items;

  if (rawSpaces.length > BackupLimits.MAX_SPACES) {
    pushIssue(issues, 'TOO_MANY_SPACES', `收纳处数量异常（${rawSpaces.length} 个，上限 ${BackupLimits.MAX_SPACES} 个）`);
  }
  if (rawBoxes.length > BackupLimits.MAX_BOXES) {
    pushIssue(issues, 'TOO_MANY_BOXES', `收纳盒数量异常（${rawBoxes.length} 个，上限 ${BackupLimits.MAX_BOXES} 个）`);
  }
  if (rawItems.length > BackupLimits.MAX_ITEMS) {
    pushIssue(issues, 'TOO_MANY_ITEMS', `物品数量异常（${rawItems.length} 件，上限 ${BackupLimits.MAX_ITEMS} 件）`);
  }

  let exportedAt: number = 0;
  if (raw.exportedAt === undefined || raw.exportedAt === null) {
    exportedAt = 0;
  } else if (!isIntegerValue(raw.exportedAt) || (raw.exportedAt as number) < 0 ||
    (raw.exportedAt as number) > BackupLimits.MAX_TIMESTAMP) {
    pushIssue(issues, 'EXPORTED_AT_INVALID', `备份创建时间字段非法（exportedAt=${raw.exportedAt}）`);
  } else {
    exportedAt = raw.exportedAt as number;
  }
  let appVersion: string = '';
  if (raw.appVersion === undefined || raw.appVersion === null) {
    appVersion = '';
  } else if (typeof raw.appVersion !== 'string') {
    pushIssue(issues, 'APP_VERSION_INVALID', '归档 appVersion 字段非法');
  } else {
    appVersion = raw.appVersion;
  }
  if (raw.stickerFiles !== undefined && raw.stickerFiles !== null && !Array.isArray(raw.stickerFiles)) {
    pushIssue(issues, 'STICKER_FILES_INVALID', '归档 stickerFiles 字段非法：必须为数组');
  }
  const fallbackTime: number = exportedAt > 0 ? exportedAt : nowMs;

  // ---- 收纳处 ----
  const normalizedSpaces: Array<SpaceEntity> = [];
  const spaceIds: Set<string> = new Set<string>();
  const nfcOwners: Map<string, string> = new Map<string, string>();
  for (let i = 0; i < rawSpaces.length; i++) {
    const rs: RawSpace | null = rawSpaces[i];
    if (rs === null || typeof rs !== 'object') {
      pushIssue(issues, 'SPACE_ITEM_INVALID', `第 ${i + 1} 个收纳处不是有效的对象`);
      continue;
    }
    const idError: string = checkIdValue(rs.id);
    if (idError.length > 0) {
      pushIssue(issues, 'SPACE_ID_INVALID', `第 ${i + 1} 个收纳处的 ID 非法：${idError}`);
    }
    const id: string = typeof rs.id === 'string' ? rs.id : '';
    if (id.length > 0) {
      if (spaceIds.has(id)) {
        pushIssue(issues, 'SPACE_ID_DUPLICATE', `收纳处 ID 重复：${id}`);
      } else {
        spaceIds.add(id);
      }
    }
    const nameError: string = checkNameValue(rs.name);
    if (nameError.length > 0) {
      pushIssue(issues, 'SPACE_NAME_INVALID', `收纳处（ID: ${id.length > 0 ? id : '未知'}）名称非法：${nameError}`);
    }
    const name: string = typeof rs.name === 'string' ? rs.name : '';
    const label: string = `收纳处「${name.length > 0 ? name : id}」`;
    const iconKey: string = normalizeOptionalText(rs.iconKey, 'home', `${label} 的 iconKey`, BackupLimits.MAX_TEXT_LENGTH, issues);
    const accentColor: string = normalizeOptionalText(rs.accentColor, '#D97742', `${label} 的 accentColor`, 64, issues);
    // 缺失 sortOrder 使用 -1 哨兵，排在已有排序之后；显式非法值仍给出校验问题
    let sortOrder: number = backupLegacySortOrder(rs.sortOrder);
    if (rs.sortOrder !== undefined && rs.sortOrder !== null) {
      sortOrder = normalizeOptionalInt(rs.sortOrder, -1, 0, 1000000000,
        `${label} 的排序值`, 'SPACE_SORT_INVALID', issues);
    }
    const nfcUid: string = normalizeNfcUid(rs.nfcUid, label, issues);
    const nfcBoundAt: number = normalizeOptionalInt(rs.nfcBoundAt, 0, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的 NFC 绑定时间`, 'SPACE_NFC_TIME_INVALID', issues);
    const createdAt: number = normalizeOptionalInt(rs.createdAt, fallbackTime, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的创建时间`, 'SPACE_TIME_INVALID', issues);
    const updatedAt: number = normalizeOptionalInt(rs.updatedAt, createdAt, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的更新时间`, 'SPACE_TIME_INVALID', issues);
    if (nfcUid.length > 0) {
      const previous: string | undefined = nfcOwners.get(nfcUid);
      if (previous !== undefined) {
        pushIssue(issues, 'NFC_UID_CONFLICT', `NFC 标签 UID 冲突：${nfcUid} 同时绑定到 ${previous} 与 ${label}`);
      } else {
        nfcOwners.set(nfcUid, label);
      }
    }
    if (rs.isLocked !== undefined && rs.isLocked !== 0 && rs.isLocked !== 1) {
      pushIssue(issues, 'SPACE_FIELD_INVALID', 'isLocked 字段非法，仅支持整数 0 或 1');
    }
    const space: SpaceEntity = {
      isLocked: rs.isLocked ?? 0,
      id: id, name: name, mapImagePath: rs.mapImagePath ?? '', iconKey: iconKey, accentColor: accentColor, sortOrder: sortOrder,
      nfcUid: nfcUid, nfcBoundAt: nfcBoundAt, createdAt: createdAt, updatedAt: updatedAt
    };
    normalizedSpaces.push(space);
  }

  // ---- 收纳盒 ----
  const normalizedBoxes: Array<BoxEntity> = [];
  const boxIds: Set<string> = new Set<string>();
  for (let i = 0; i < rawBoxes.length; i++) {
    const rb: RawBox | null = rawBoxes[i];
    if (rb === null || typeof rb !== 'object') {
      pushIssue(issues, 'BOX_ITEM_INVALID', `第 ${i + 1} 个收纳盒不是有效的对象`);
      continue;
    }
    const idError: string = checkIdValue(rb.id);
    if (idError.length > 0) {
      pushIssue(issues, 'BOX_ID_INVALID', `第 ${i + 1} 个收纳盒的 ID 非法：${idError}`);
    }
    const id: string = typeof rb.id === 'string' ? rb.id : '';
    if (id.length > 0) {
      if (boxIds.has(id)) {
        pushIssue(issues, 'BOX_ID_DUPLICATE', `收纳盒 ID 重复：${id}`);
      } else {
        boxIds.add(id);
      }
    }
    const nameError: string = checkNameValue(rb.name);
    if (nameError.length > 0) {
      pushIssue(issues, 'BOX_NAME_INVALID', `收纳盒（ID: ${id.length > 0 ? id : '未知'}）名称非法：${nameError}`);
    }
    const name: string = typeof rb.name === 'string' ? rb.name : '';
    const label: string = `收纳盒「${name.length > 0 ? name : id}」`;
    const spaceId: string = typeof rb.spaceId === 'string' ? rb.spaceId : '';
    if (spaceId.length === 0) {
      pushIssue(issues, 'BOX_SPACE_MISSING', `${label} 缺少所属收纳处（spaceId 为空）`);
    } else if (!spaceIds.has(spaceId)) {
      pushIssue(issues, 'BOX_SPACE_NOT_FOUND', `${label} 引用了不存在的收纳处（spaceId=${spaceId}）`);
    }
    const codeLabel: string = normalizeOptionalText(rb.codeLabel, 'B-01', `${label} 的编码`, 64, issues);
    const colorTag: string = normalizeOptionalText(rb.colorTag, '#D97742', `${label} 的色标`, 64, issues);
    const locationNote: string = normalizeOptionalText(rb.locationNote, '', `${label} 的位置备注`, BackupLimits.MAX_TEXT_LENGTH, issues);
    const nfcUid: string = normalizeNfcUid(rb.nfcUid, label, issues);
    const nfcBoundAt: number = normalizeOptionalInt(rb.nfcBoundAt, 0, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的 NFC 绑定时间`, 'BOX_NFC_TIME_INVALID', issues);
    const createdAt: number = normalizeOptionalInt(rb.createdAt, fallbackTime, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的创建时间`, 'BOX_TIME_INVALID', issues);
    const updatedAt: number = normalizeOptionalInt(rb.updatedAt, createdAt, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的更新时间`, 'BOX_TIME_INVALID', issues);
    if (nfcUid.length > 0) {
      const previous: string | undefined = nfcOwners.get(nfcUid);
      if (previous !== undefined) {
        pushIssue(issues, 'NFC_UID_CONFLICT', `NFC 标签 UID 冲突：${nfcUid} 同时绑定到 ${previous} 与 ${label}`);
      } else {
        nfcOwners.set(nfcUid, label);
      }
    }
    if (rb.isLocked !== undefined && rb.isLocked !== 0 && rb.isLocked !== 1) {
      pushIssue(issues, 'BOX_FIELD_INVALID', 'isLocked 字段非法，仅支持整数 0 或 1');
    }
    const box: BoxEntity = {
      isLocked: rb.isLocked ?? 0,
      id: id, spaceId: spaceId, name: name, iconKey: rb.iconKey ?? 'box',
      mapX: rb.mapX ?? -1, mapY: rb.mapY ?? -1, codeLabel: codeLabel, colorTag: colorTag,
      locationNote: locationNote, nfcUid: nfcUid, nfcBoundAt: nfcBoundAt,
      sortOrder: backupLegacySortOrder(rb.sortOrder), createdAt: createdAt, updatedAt: updatedAt
    };
    normalizedBoxes.push(box);
  }

  // ---- 物品 ----
  const normalizedItems: Array<ItemEntity> = [];
  const itemIds: Set<string> = new Set<string>();
  const referencedSet: Set<string> = new Set<string>();
  for (let i = 0; i < rawItems.length; i++) {
    const ri: RawItem | null = rawItems[i];
    if (ri === null || typeof ri !== 'object') {
      pushIssue(issues, 'ITEM_ITEM_INVALID', `第 ${i + 1} 件物品不是有效的对象`);
      continue;
    }
    const idError: string = checkIdValue(ri.id);
    if (idError.length > 0) {
      pushIssue(issues, 'ITEM_ID_INVALID', `第 ${i + 1} 件物品的 ID 非法：${idError}`);
    }
    const id: string = typeof ri.id === 'string' ? ri.id : '';
    if (id.length > 0) {
      if (itemIds.has(id)) {
        pushIssue(issues, 'ITEM_ID_DUPLICATE', `物品 ID 重复：${id}`);
      } else {
        itemIds.add(id);
      }
    }
    const nameError: string = checkNameValue(ri.name);
    if (nameError.length > 0) {
      pushIssue(issues, 'ITEM_NAME_INVALID', `物品（ID: ${id.length > 0 ? id : '未知'}）名称非法：${nameError}`);
    }
    const name: string = typeof ri.name === 'string' ? ri.name : '';
    const label: string = `物品「${name.length > 0 ? name : id}」`;
    const boxId: string = typeof ri.boxId === 'string' ? ri.boxId : '';
    if (boxId.length === 0) {
      pushIssue(issues, 'ITEM_BOX_MISSING', `${label} 缺少所属收纳盒（boxId 为空）`);
    } else if (!boxIds.has(boxId)) {
      pushIssue(issues, 'ITEM_BOX_NOT_FOUND', `${label} 引用了不存在的收纳盒（boxId=${boxId}）`);
    }
    const category: string = normalizeOptionalText(ri.category, '其他', `${label} 的分类`, 64, issues).trim() || '其他';
    const quantity: number = normalizeOptionalInt(ri.quantity, 1, schemaVersion === 3 ? 0 : 1, BackupLimits.MAX_QUANTITY,
      `${label} 的数量`, 'ITEM_QUANTITY_INVALID', issues);
    const expiryDate: number = normalizeOptionalInt(ri.expiryDate, 0, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的有效期时间`, 'ITEM_EXPIRY_INVALID', issues);
    const remindDays: number = normalizeOptionalInt(ri.remindDays, 30, 0, BackupLimits.MAX_REMIND_DAYS,
      `${label} 的提前提醒天数`, 'ITEM_REMIND_INVALID', issues);
    const isFallbackSticker: number = normalizeOptionalInt(ri.isFallbackSticker, 0, 0, 1,
      `${label} 的贴纸类型`, 'ITEM_FALLBACK_INVALID', issues);
    const note: string = normalizeOptionalText(ri.note, '', `${label} 的备注`, BackupLimits.MAX_TEXT_LENGTH, issues);
    const stickerPath: string = normalizeOptionalText(ri.stickerPath, '', `${label} 的贴纸路径`, 240, issues);
    if (stickerPath.length > 0 && !isStickerRelPath(stickerPath)) {
      pushIssue(issues, 'ITEM_STICKER_PATH_INVALID', `${label} 的贴纸路径不符合规范：${stickerPath.length > 80 ? stickerPath.substring(0, 80) + '…' : stickerPath}`);
    } else if (stickerPath.length > 0) {
      if (!referencedSet.has(stickerPath)) {
        referencedSet.add(stickerPath);
        referenced.push(stickerPath);
        owners.set(stickerPath, label);
      }
    }
    const createdAt: number = normalizeOptionalInt(ri.createdAt, fallbackTime, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的创建时间`, 'ITEM_TIME_INVALID', issues);
    const updatedAt: number = normalizeOptionalInt(ri.updatedAt, createdAt, 0, BackupLimits.MAX_TIMESTAMP,
      `${label} 的更新时间`, 'ITEM_TIME_INVALID', issues);
    const item: ItemEntity = {
      id: id, boxId: boxId, name: name, tagsJson: encodeTagsJson(decodeTagsJson(ri.tagsJson)),
      attachmentsJson: ri.attachmentsJson ?? '[]', stickerStyleJson: ri.stickerStyleJson ?? '',
      stickerSourcePath: ri.stickerSourcePath ?? '', category: category, quantity: quantity,
      stickerPath: stickerPath, isFallbackSticker: isFallbackSticker, expiryDate: expiryDate,
      minQuantity: schemaVersion === 3 ? normalizeOptionalInt(ri.minQuantity, 0, 0, BackupLimits.MAX_QUANTITY, 'minQuantity', 'ITEM_INVENTORY_INVALID', issues) : 0,
      paoMonths: schemaVersion === 3 ? normalizeOptionalInt(ri.paoMonths, 0, 0, 120, 'paoMonths', 'ITEM_INVENTORY_INVALID', issues) : 0,
      openedAt: schemaVersion === 3 ? normalizeOptionalInt(ri.openedAt, 0, 0, BackupLimits.MAX_TIMESTAMP, 'openedAt', 'ITEM_INVENTORY_INVALID', issues) : 0,
      loanStatus: schemaVersion === 3 ? normalizeOptionalInt(ri.loanStatus, 0, 0, 2, 'loanStatus', 'ITEM_INVENTORY_INVALID', issues) : 0,
      loanTo: schemaVersion === 3 ? normalizeOptionalText(ri.loanTo, '', '去向', 64, issues) : '',
      loanDueAt: schemaVersion === 3 ? normalizeOptionalInt(ri.loanDueAt, 0, 0, BackupLimits.MAX_TIMESTAMP, 'loanDueAt', 'ITEM_INVENTORY_INVALID', issues) : 0,
      remindDays: remindDays, note: note, sortOrder: backupLegacySortOrder(ri.sortOrder),
      createdAt: createdAt, updatedAt: updatedAt
    };
    normalizedItems.push(item);
  }

  // 归一排序字段：旧备份缺少 sortOrder 时按创建时间顺序补齐，新备份保持原有相对顺序
  normalizeManifestSortOrders(normalizedSpaces, normalizedBoxes, normalizedItems);

  let categories: CategoryEntity[] = [];
  try {
    categories = restoredCategories(raw.categories, normalizedItems);
    for (const b of normalizedBoxes) {
      if (typeof b.iconKey !== 'string' || !Number.isFinite(b.mapX) || !Number.isFinite(b.mapY)) {
        throw new Error('箱盒字段非法');
      }
    }
    for (const item of normalizedItems) {
      if (typeof item.stickerStyleJson !== 'string' || typeof item.attachmentsJson !== 'string') {
        throw new Error('物品字段非法');
      }
    }
    for (const path of mediaPaths(normalizedSpaces, normalizedItems)) {
      if (!referencedSet.has(path)) {
        referencedSet.add(path);
        referenced.push(path);
      }
    }
    const lists: string[][] = [raw.attachmentFiles ?? [], raw.mapFiles ?? [], raw.stickerSourceFiles ?? []];
    if (schemaVersion === 3) lists.push(raw.stickerFiles ?? []);
    const dirs = ['attachments/', 'maps/', 'sticker_sources/', 'stickers/'];
    for (let n = 0; n < lists.length; n++) {
      if (!Array.isArray(lists[n])) throw new Error('媒体列表非法');
      for (const file of lists[n]) {
        if (!isManagedMediaRelPath(file) || !file.startsWith(dirs[n]) || !referencedSet.has(file)) {
          throw new Error('媒体引用非法');
        }
      }
    }
  } catch {
    pushIssue(issues, 'MEDIA_OR_CATEGORY_INVALID', '分类或媒体数据无效');
  }

  if (referenced.length > BackupLimits.MAX_STICKER_FILES) {
    pushIssue(issues, 'TOO_MANY_STICKERS',
      `贴纸文件数量异常（${referenced.length} 个，上限 ${BackupLimits.MAX_STICKER_FILES} 个）`);
  }

  if (issues.length > 0) {
    const failed: ManifestCheckResult = {
      ok: false, issues: issues, manifest: null, referencedStickerPaths: referenced,
      stickerOwners: owners, preview: null
    };
    return failed;
  }

  const manifest: BackupManifest = {
    schemaVersion: schemaVersion as number,
    appVersion: appVersion,
    exportedAt: exportedAt,
    spaces: normalizedSpaces,
    boxes: normalizedBoxes,
    items: normalizedItems,
    categories: categories,
    mapFiles: referenced.filter(isMapRelPath),
    attachmentFiles: referenced.filter(isAttachmentRelPath),
    stickerSourceFiles: referenced.filter(isStickerSourceRelPath),
    stickerFiles: referenced.filter(isStickerRelPath)
  };
  const preview: BackupPreviewInfo = {
    schemaVersion: manifest.schemaVersion,
    appVersion: manifest.appVersion,
    exportedAt: manifest.exportedAt,
    spaceCount: manifest.spaces.length,
    boxCount: manifest.boxes.length,
    itemCount: manifest.items.length,
    stickerCount: manifest.stickerFiles.length
  };
  const okResult: ManifestCheckResult = {
    ok: true, issues: issues, manifest: manifest, referencedStickerPaths: referenced,
    stickerOwners: owners, preview: preview
  };
  return okResult;
}

// ---------------------------------------------------------------------------
// 第三阶段：贴纸文件完整性校验
// ---------------------------------------------------------------------------

export function checkStickerIntegrity(referencedPaths: Array<string>, probes: Array<StickerProbe>,
  owners: Map<string, string>): Array<BackupIssue> {
  const issues: Array<BackupIssue> = [];
  const probeMap: Map<string, StickerProbe> = new Map<string, StickerProbe>();
  for (let i = 0; i < probes.length; i++) {
    probeMap.set(probes[i].relPath, probes[i]);
  }
  for (let i = 0; i < referencedPaths.length; i++) {
    const rel: string = referencedPaths[i];
    const owner: string = owners.get(rel) ?? '';
    const suffix: string = owner.length > 0 ? `（${owner}）` : '';
    const probe: StickerProbe | undefined = probeMap.get(rel);
    if (probe === undefined || !probe.exists) {
      pushIssue(issues, 'STICKER_MISSING', `缺少贴纸文件：${rel}${suffix}`);
      continue;
    }
    if (!probe.readable) {
      pushIssue(issues, 'STICKER_UNREADABLE', `贴纸文件无法读取：${rel}${suffix}`);
      continue;
    }
    if (probe.size <= 0) {
      pushIssue(issues, 'STICKER_EMPTY', `贴纸文件为空：${rel}${suffix}`);
      continue;
    }
    if (probe.size > BackupLimits.MAX_STICKER_BYTES) {
      pushIssue(issues, 'STICKER_TOO_LARGE', `贴纸文件过大：${rel}（${formatMb(probe.size)} MB，上限 ${formatMb(BackupLimits.MAX_STICKER_BYTES)} MB）`);
      continue;
    }
    if (!probe.pngOk) {
      pushIssue(issues, 'STICKER_NOT_PNG', `媒体格式与文件扩展名不符：${rel}${suffix}`);
      continue;
    }
    if (!probe.decodedOk) {
      pushIssue(issues, 'STICKER_DECODE_FAILED', `贴纸图片已损坏，无法解码：${rel}${suffix}`);
    }
  }
  return issues;
}

/**
 * 完整评估：外壳 + manifest + 贴纸完整性（供测试与自检直接调用；正式导入流程逐步调用相同的三个函数）。
 */
export function evaluateBackup(env: ArchiveEnvelope, manifestText: string, probes: Array<StickerProbe>,
  nowMs: number): BackupEvaluation {
  const issues: Array<BackupIssue> = checkArchiveEnvelope(env);
  if (!env.manifestExists || env.manifestReadError.length > 0 || env.manifestBytes > BackupLimits.MAX_MANIFEST_BYTES) {
    const failed: BackupEvaluation = {
      ok: false, issues: issues, manifest: null, referencedStickerPaths: [], preview: null
    };
    return failed;
  }
  const manifestCheck: ManifestCheckResult = checkManifestText(manifestText, nowMs);
  for (let i = 0; i < manifestCheck.issues.length; i++) {
    if (issues.length < BackupLimits.MAX_ISSUE_COUNT) {
      issues.push(manifestCheck.issues[i]);
    }
  }
  if (!manifestCheck.ok || manifestCheck.manifest === null) {
    const failed: BackupEvaluation = {
      ok: false, issues: issues, manifest: null, referencedStickerPaths: manifestCheck.referencedStickerPaths,
      preview: null
    };
    return failed;
  }
  const stickerIssues: Array<BackupIssue> = checkStickerIntegrity(manifestCheck.referencedStickerPaths,
    probes, manifestCheck.stickerOwners);
  for (let i = 0; i < stickerIssues.length; i++) {
    if (issues.length < BackupLimits.MAX_ISSUE_COUNT) {
      issues.push(stickerIssues[i]);
    }
  }
  if (issues.length > 0) {
    const failed: BackupEvaluation = {
      ok: false, issues: issues, manifest: null, referencedStickerPaths: manifestCheck.referencedStickerPaths,
      preview: manifestCheck.preview
    };
    return failed;
  }
  const ok: BackupEvaluation = {
    ok: true, issues: issues, manifest: manifestCheck.manifest,
    referencedStickerPaths: manifestCheck.referencedStickerPaths, preview: manifestCheck.preview
  };
  return ok;
}

// ---------------------------------------------------------------------------
// 恢复规划：为每个导入贴纸分配新的唯一文件名
// ---------------------------------------------------------------------------

export function planRestore(manifest: BackupManifest, existingStickerPaths: Array<string>,
  idGenerator: () => string): StickerPlan {
  const reserved: Set<string> = new Set<string>();
  const cleanupCandidates: Array<string> = [];
  for (let i = 0; i < existingStickerPaths.length; i++) {
    const existing: string = existingStickerPaths[i];
    if (existing.length === 0) {
      continue;
    }
    if (!reserved.has(existing)) {
      reserved.add(existing);
      cleanupCandidates.push(existing);
    }
  }

  const pathMap: Map<string, string> = new Map<string, string>();
  const sourcePaths: Array<string> = [];
  const newStickerPaths: Array<string> = [];
  const originals = mediaPaths(manifest.spaces, manifest.items);
  for (const path of originals) reserved.add(path);
  for (const rel of originals) {
    if (rel.length === 0 || pathMap.has(rel)) {
      continue;
    }
    let candidate: string = '';
    for (let attempt = 0; attempt < 32; attempt++) {
      const uid: string = idGenerator();
      const dir = rel.split('/')[0];
      const prefix = dir === PathConstants.STICKER_DIR ? PathConstants.STICKER_PREFIX :
        (dir === PathConstants.STICKER_SOURCE_DIR ? 'src_' : (dir === PathConstants.ATTACHMENT_DIR ? 'att_' : 'map_'));
      candidate = dir + '/' + prefix + uid + rel.substring(rel.lastIndexOf('.'));
      if (!reserved.has(candidate) && isManagedMediaRelPath(candidate)) {
        break;
      }
    }
    if (reserved.has(candidate) || !isManagedMediaRelPath(candidate)) {
      throw new Error('无法生成唯一的贴纸文件名');
    }
    reserved.add(candidate);
    pathMap.set(rel, candidate);
    sourcePaths.push(rel);
    newStickerPaths.push(candidate);
  }

  const mappedItems: Array<ItemEntity> = [];
  for (let i = 0; i < manifest.items.length; i++) {
    const origin: ItemEntity = manifest.items[i];
    let mapped: string = '';
    if (origin.stickerPath.length > 0) {
      const target: string | undefined = pathMap.get(origin.stickerPath);
      mapped = target !== undefined ? target : '';
    }
    const attachments = attachmentsOf(origin);
    for (const a of attachments) a.path = pathMap.get(a.path) ?? '';
    const copy: ItemEntity = {
      tagsJson: origin.tagsJson ?? '[]', stickerStyleJson: origin.stickerStyleJson ?? '',
      stickerSourcePath: pathMap.get(origin.stickerSourcePath ?? '') ?? '',
      attachmentsJson: JSON.stringify(attachments),
      id: origin.id,
      boxId: origin.boxId,
      name: origin.name,
      category: origin.category,
      quantity: origin.quantity,
      stickerPath: mapped,
      isFallbackSticker: origin.isFallbackSticker,
      minQuantity: origin.minQuantity,
      paoMonths: origin.paoMonths,
      openedAt: origin.openedAt,
      loanStatus: origin.loanStatus,
      loanTo: origin.loanTo,
      loanDueAt: origin.loanDueAt,
      expiryDate: origin.expiryDate,
      remindDays: origin.remindDays,
      note: origin.note,
      sortOrder: origin.sortOrder,
      createdAt: origin.createdAt,
      updatedAt: origin.updatedAt
    };
    mappedItems.push(copy);
  }

  const spaces = JSON.parse(JSON.stringify(manifest.spaces)) as SpaceEntity[];
  for (const space of spaces) space.mapImagePath = pathMap.get(space.mapImagePath ?? '') ?? '';
  const plan: StickerPlan = {
    spaces: spaces,
    pathMap: pathMap,
    sourcePaths: sourcePaths,
    newStickerPaths: newStickerPaths,
    cleanupCandidates: cleanupCandidates,
    items: mappedItems
  };
  return plan;
}

// ---------------------------------------------------------------------------
// 恢复记录与中断恢复决策（纯逻辑，可按任意次数安全重复执行）
// ---------------------------------------------------------------------------

export function isPendingProgress(progress: number): boolean {
  return progress === RestoreProgress.PREPARING || progress === RestoreProgress.STICKERS_READY ||
    progress === RestoreProgress.DB_COMMITTED;
}

function filterDeletable(paths: Array<string>, referenced: Set<string>): Array<string> {
  const result: Array<string> = [];
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < paths.length; i++) {
    const path: string = paths[i];
    if (path.length === 0 || seen.has(path)) {
      continue;
    }
    if (!isManagedMediaRelPath(path)) {
      continue;
    }
    if (referenced.has(path)) {
      continue;
    }
    seen.add(path);
    result.push(path);
  }
  return result;
}

/**
 * 根据持久化恢复记录与当前数据库实际引用的贴纸路径，决定哪些文件可以删除以及记录应推进到哪个状态。
 * 永远不会删除仍被数据库引用的贴纸。
 */
export function decideRecovery(job: RestoreJobEntity, referencedPaths: Array<string>): RecoveryDecision {
  const referenced: Set<string> = new Set<string>();
  for (let i = 0; i < referencedPaths.length; i++) {
    referenced.add(referencedPaths[i]);
  }
  if (job.progress === RestoreProgress.PREPARING || job.progress === RestoreProgress.STICKERS_READY) {
    // 数据库事务尚未提交：新贴纸均为孤立文件，可全部清理；旧数据与旧贴纸保持原样。
    const deletePaths: Array<string> = filterDeletable(job.newStickerPaths, referenced);
    const decision: RecoveryDecision = {
      deletePaths: deletePaths,
      nextProgress: RestoreProgress.ABORTED,
      refreshForms: false,
      errorMessage: '恢复在提交前中断，已自动放弃本次恢复并保留原有数据',
      message: '恢复在提交前中断，已自动放弃本次恢复并保留原有数据'
    };
    return decision;
  }
  if (job.progress === RestoreProgress.DB_COMMITTED) {
    // 数据库已提交新数据：清理不再被引用的旧贴纸。
    const deletePaths: Array<string> = filterDeletable(job.cleanupCandidates, referenced);
    const decision: RecoveryDecision = {
      deletePaths: deletePaths,
      nextProgress: RestoreProgress.COMPLETED,
      refreshForms: true,
      errorMessage: '',
      message: '已继续完成上次恢复的残留旧贴纸清理'
    };
    return decision;
  }
  const noop: RecoveryDecision = {
    deletePaths: [],
    nextProgress: job.progress,
    refreshForms: false,
    errorMessage: job.errorMessage,
    message: ''
  };
  return noop;
}

// ---------------------------------------------------------------------------
// 杂项工具
// ---------------------------------------------------------------------------

export function encodeStringArray(list: Array<string>): string {
  return JSON.stringify(list);
}

export function decodeStringArray(text: string): Array<string> {
  const out: Array<string> = [];
  try {
    const parsed: Array<string> = JSON.parse(text) as Array<string>;
    if (!Array.isArray(parsed)) {
      return out;
    }
    for (let i = 0; i < parsed.length; i++) {
      if (typeof parsed[i] === 'string') {
        out.push(parsed[i]);
      }
    }
  } catch (err) {
    return out;
  }
  return out;
}

export function stageLabel(stage: number): string {
  if (stage === RestoreStage.CHECKING) {
    return '正在检查备份文件';
  }
  if (stage === RestoreStage.SNAPSHOT) {
    return '正在创建恢复前快照';
  }
  if (stage === RestoreStage.STICKERS) {
    return '正在恢复贴纸';
  }
  if (stage === RestoreStage.DATA) {
    return '正在恢复物品数据';
  }
  if (stage === RestoreStage.FINISHING) {
    return '正在完成恢复';
  }
  return '';
}

// ---------------------------------------------------------------------------
// 旧版贴纸目录（stickers_bak / stickers_staging）安全迁移决策
// ---------------------------------------------------------------------------

export class LegacyStickerDirs {
  static readonly BAK: string = 'bak';
  static readonly STAGING: string = 'staging';
}

export interface LegacyStickerCopy {
  sourceKey: string;
  exists: boolean;
  valid: boolean;
  fingerprint: string;
}

export interface LegacyMigrationPlan {
  /** 'ok' 正式文件已可用；'copy' 需要从旧目录复制；'keep_conflict' 冲突保留现场；'keep_missing' 无可用副本保留现场 */
  formalAction: string;
  copySource: string;
  removableSources: Array<string>;
  warning: string;
}

/**
 * 对单个数据库引用的贴纸路径做纯决策：不按目录存在直接删除，只在确认冗余或复制校验成功后可清理。
 */
export function decideLegacyStickerMigration(formalExists: boolean, formalValid: boolean,
  formalFingerprint: string, copies: Array<LegacyStickerCopy>): LegacyMigrationPlan {
  const existing: Array<LegacyStickerCopy> = [];
  const validCopies: Array<LegacyStickerCopy> = [];
  for (let i = 0; i < copies.length; i++) {
    const c: LegacyStickerCopy = copies[i];
    if (!c.exists) {
      continue;
    }
    existing.push(c);
    if (c.valid) {
      validCopies.push(c);
    }
  }
  if (formalExists) {
    if (!formalValid) {
      if (existing.length > 0) {
        const conflict: LegacyMigrationPlan = {
          formalAction: 'keep_conflict', copySource: '', removableSources: [],
          warning: '正式贴纸目录中的文件已损坏，且旧版贴纸目录中仍保留同名文件，已保留现场以便人工确认恢复'
        };
        return conflict;
      }
      const missing: LegacyMigrationPlan = {
        formalAction: 'keep_missing', copySource: '', removableSources: [],
        warning: '正式贴纸目录中的文件已损坏且未找到可用旧副本，已保留现场以便人工确认恢复'
      };
      return missing;
    }
    // 正式文件有效：只有内容完全一致的旧副本才视为冗余可清理
    const removable: Array<string> = [];
    let conflictCount: number = 0;
    for (let i = 0; i < existing.length; i++) {
      const c: LegacyStickerCopy = existing[i];
      if (c.valid && c.fingerprint === formalFingerprint) {
        removable.push(c.sourceKey);
      } else {
        conflictCount++;
      }
    }
    if (conflictCount > 0) {
      const keep: LegacyMigrationPlan = {
        formalAction: 'keep_conflict', copySource: '', removableSources: removable,
        warning: '旧版贴纸目录中存在与正式目录同名但内容不同的文件，已保留相关文件并跳过自动覆盖'
      };
      return keep;
    }
    const okPlan: LegacyMigrationPlan = {
      formalAction: 'ok', copySource: '', removableSources: removable, warning: ''
    };
    return okPlan;
  }
  if (validCopies.length === 0) {
    if (existing.length > 0) {
      const invalid: LegacyMigrationPlan = {
        formalAction: 'keep_missing', copySource: '', removableSources: [],
        warning: '旧版贴纸目录中仅存在损坏的同名文件，已保留现场以便人工确认恢复'
      };
      return invalid;
    }
    const none: LegacyMigrationPlan = {
      formalAction: 'keep_missing', copySource: '', removableSources: [],
      warning: '数据库引用的贴纸在正式目录与旧版目录中均未找到，已保留现场以便人工确认恢复'
    };
    return none;
  }
  const firstFp: string = validCopies[0].fingerprint;
  let same: boolean = true;
  for (let i = 1; i < validCopies.length; i++) {
    if (validCopies[i].fingerprint !== firstFp) {
      same = false;
      break;
    }
  }
  if (!same) {
    const conflict: LegacyMigrationPlan = {
      formalAction: 'keep_conflict', copySource: '', removableSources: [],
      warning: '多个旧版贴纸目录中存在内容不同的同名文件，已全部保留，请在文件管理中确认后再恢复'
    };
    return conflict;
  }
  const removable: Array<string> = [];
  for (let i = 0; i < validCopies.length; i++) {
    removable.push(validCopies[i].sourceKey);
  }
  let warning: string = '';
  if (existing.length > validCopies.length) {
    warning = '旧版贴纸目录中存在损坏的同名副本，已保留现场以便人工确认';
  }
  const copyPlan: LegacyMigrationPlan = {
    formalAction: 'copy', copySource: validCopies[0].sourceKey, removableSources: removable, warning: warning
  };
  return copyPlan;
}

// ---------------------------------------------------------------------------
// 恢复前快照状态与清理保护规则
// ---------------------------------------------------------------------------

export class SnapshotStates {
  static readonly PENDING: string = 'pending';
  static readonly VALID: string = 'valid';
  static readonly FAILED: string = 'failed';
}

/** 无状态元数据的旧快照按 valid 兼容处理；pending / failed 快照不能作为可恢复快照展示。 */
export function isSnapshotUsableForRollback(state: string): boolean {
  return state.length === 0 || state === SnapshotStates.VALID;
}

/** 未完成恢复任务引用的快照目录受保护，任何清理都不得删除。 */
export function isSnapshotProtected(snapshotTaskId: string, keepTaskId: string,
  pendingJobTaskIds: Array<string>): boolean {
  if (snapshotTaskId === keepTaskId) {
    return true;
  }
  return pendingJobTaskIds.indexOf(snapshotTaskId) >= 0;
}

export interface SnapshotMetaData {
  taskId: string;
  state: string;
  updatedAt: number;
  checksum: string;
}

export function isKnownSnapshotState(state: string): boolean {
  return state === SnapshotStates.PENDING || state === SnapshotStates.VALID || state === SnapshotStates.FAILED;
}

/** 快照元数据完整性校验值：覆盖任务 ID、状态与更新时间，防止截断/损坏的元数据被误判为有效。 */
export function computeSnapshotMetaChecksum(taskId: string, state: string, updatedAt: number): string {
  const source: string = `${taskId}\u001F${state}\u001F${updatedAt}`;
  let hash: number = 2166136261;
  for (let i = 0; i < source.length; i++) {
    hash = hash ^ source.charCodeAt(i);
    hash = Math.imul(hash, 16777619);
  }
  const hex: string = (hash >>> 0).toString(16);
  return `${'00000000'.substring(0, 8 - hex.length)}${hex}`;
}

export function encodeSnapshotMeta(taskId: string, state: string, updatedAt: number): string {
  const meta: SnapshotMetaData = {
    taskId: taskId,
    state: state,
    updatedAt: updatedAt,
    checksum: computeSnapshotMetaChecksum(taskId, state, updatedAt)
  };
  return JSON.stringify(meta);
}

/**
 * 解析并完整性校验快照元数据。
 * 兼容第三轮早期生成的无 checksum 元数据（字段合法时按原状态接受）；损坏或校验不符返回 null。
 */
export function decodeSnapshotMeta(text: string): SnapshotMetaData | null {
  try {
    const raw: SnapshotMetaData = JSON.parse(text) as SnapshotMetaData;
    if (raw === null || raw === undefined || typeof raw.taskId !== 'string' || typeof raw.state !== 'string' ||
      typeof raw.updatedAt !== 'number' || !isKnownSnapshotState(raw.state) || raw.taskId.length === 0) {
      return null;
    }
    const hasChecksum: boolean = typeof raw.checksum === 'string' && raw.checksum.length > 0;
    if (hasChecksum) {
      const expected: string = computeSnapshotMetaChecksum(raw.taskId, raw.state, raw.updatedAt);
      if (raw.checksum !== expected) {
        return null;
      }
    }
    const meta: SnapshotMetaData = {
      taskId: raw.taskId,
      state: raw.state,
      updatedAt: raw.updatedAt,
      checksum: hasChecksum ? raw.checksum : ''
    };
    return meta;
  } catch (err) {
    return null;
  }
}

/**
 * 以全局最新的有效快照为准（按快照任务 ID 倒序，任务 ID 以创建时间戳开头），
 * 无状态元数据的旧版快照按有效兼容；pending/failed 不参与。
 */
export function chooseGlobalLatestValidSnapshot(names: Array<string>, states: Array<string>): string {
  let latest: string = '';
  for (let i = 0; i < names.length && i < states.length; i++) {
    const name: string = names[i];
    if (!isSnapshotUsableForRollback(states[i])) {
      continue;
    }
    if (latest.length === 0 || name > latest) {
      latest = name;
    }
  }
  return latest;
}

/**
 * 计算可清理的快照：仅保留全局最新有效快照与所有未完成恢复任务引用的快照，其余可清理。
 * 补偿较早恢复任务时，全局最新有效快照可能是较新的任务，因此较新有效快照绝不会被删除。
 */
export function selectPrunableSnapshots(names: Array<string>, states: Array<string>,
  pendingJobTaskIds: Array<string>): Array<string> {
  const latestValid: string = chooseGlobalLatestValidSnapshot(names, states);
  const prunable: Array<string> = [];
  for (let i = 0; i < names.length; i++) {
    const name: string = names[i];
    if (name === latestValid || pendingJobTaskIds.indexOf(name) >= 0) {
      continue;
    }
    prunable.push(name);
  }
  return prunable;
}

// ---------------------------------------------------------------------------
// 归档真实根目录解析（直接根目录 或 唯一一层外层目录；多个 manifest 视为歧义拒绝）
// ---------------------------------------------------------------------------

export interface ArchiveRootResolution {
  root: string;
  error: string;
}

export function decideArchiveRoot(extractDir: string, hasDirectManifest: boolean,
  nestedDirsWithManifest: Array<string>): ArchiveRootResolution {
  const count: number = nestedDirsWithManifest.length;
  if (hasDirectManifest && count > 0) {
    const ambiguous: ArchiveRootResolution = {
      root: extractDir, error: '归档中存在多个 manifest.json，无法确定真实根目录'
    };
    return ambiguous;
  }
  if (hasDirectManifest) {
    const direct: ArchiveRootResolution = { root: extractDir, error: '' };
    return direct;
  }
  if (count === 1) {
    const nested: ArchiveRootResolution = { root: nestedDirsWithManifest[0], error: '' };
    return nested;
  }
  if (count > 1) {
    const ambiguous: ArchiveRootResolution = {
      root: extractDir, error: `归档中存在 ${count} 个包含 manifest.json 的目录，无法确定真实根目录`
    };
    return ambiguous;
  }
  const none: ArchiveRootResolution = { root: extractDir, error: '' };
  return none;
}