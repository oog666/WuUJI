export type LabelSizeId = 'classic_card' | 'thermal_40x30' | 'thermal_50x30' | 'thermal_40x60' | 'thermal_round_30';
export type LabelTemplateId = 'classic' | 'visual_grid4' | 'big_code' | 'medkit_cross';
export type LabelColorMode = 'color' | 'thermal_bw';

export interface LabelSizeSpec {
  id: LabelSizeId;
  name: string;
  shortLabel: string;
  widthPx: number;
  heightPx: number;
  widthMm: number;
  heightMm: number;
  isCircular: boolean;
  isThermal: boolean;
}

function size(id: LabelSizeId, name: string, shortLabel: string, width: number, height: number): LabelSizeSpec {
  return {
    id: id, name: name, shortLabel: shortLabel, widthPx: width * 12, heightPx: height * 12,
    widthMm: width, heightMm: height, isCircular: id === 'thermal_round_30', isThermal: id !== 'classic_card'
  };
}

export const LABEL_SIZE_SPECS: Array<LabelSizeSpec> = [
  size('classic_card', '经典竖版', '经典', 60, 80),
  size('thermal_40x30', '40×30mm 横版热敏', '40×30', 40, 30),
  size('thermal_50x30', '50×30mm 横版热敏', '50×30', 50, 30),
  size('thermal_40x60', '40×60mm 竖版热敏', '40×60', 40, 60),
  size('thermal_round_30', '圆形 30mm 热敏', 'Φ30', 30, 30)
];

export interface LabelTemplateMeta {
  id: LabelTemplateId;
  name: string;
}

export const LABEL_TEMPLATES: Array<LabelTemplateMeta> = [
  { id: 'classic', name: '经典二维码' },
  { id: 'visual_grid4', name: '可视四图箱贴' },
  { id: 'big_code', name: '大字编号极简' },
  { id: 'medkit_cross', name: '家庭药箱警示' }
];

export interface LabelRenderOptions extends RawLabelOptions {
  sizeId: LabelSizeId;
  templateId: LabelTemplateId;
  colorMode: LabelColorMode;
}

export interface RawLabelOptions {
  sizeId?: string;
  templateId?: string;
  colorMode?: string;
}

export function getLabelSizeSpec(sizeId: string): LabelSizeSpec {
  return LABEL_SIZE_SPECS.find((spec: LabelSizeSpec): boolean => spec.id === sizeId) ?? LABEL_SIZE_SPECS[0];
}

export function getLabelTemplateMeta(templateId: string): LabelTemplateMeta {
  return LABEL_TEMPLATES.find((meta: LabelTemplateMeta): boolean => meta.id === templateId) ?? LABEL_TEMPLATES[0];
}

export function clampQrSize(sizePx: number): number {
  return Math.max(200, Math.min(4096, Math.round(Number.isFinite(sizePx) ? sizePx : 480)));
}

export function clampQrMargin(margin: number, monochrome: boolean): number {
  return Math.max(monochrome ? 3 : 1, Math.min(10, Math.round(Number.isFinite(margin) ? margin : 2)));
}

export function defaultLabelOptions(): LabelRenderOptions {
  return { sizeId: 'classic_card', templateId: 'classic', colorMode: 'color' };
}

export function normalizeLabelOptions(raw?: RawLabelOptions): LabelRenderOptions {
  const spec = getLabelSizeSpec(raw?.sizeId ?? '');
  const mode = raw?.colorMode;
  return {
    sizeId: spec.id, templateId: getLabelTemplateMeta(raw?.templateId ?? '').id,
    colorMode: mode === 'color' || mode === 'thermal_bw' ? mode : (spec.isThermal ? 'thermal_bw' : 'color')
  };
}

export type A4GridPresetId = '2x4' | '3x5' | '4x6';
export const A4_WIDTH_PX = 1654;
export const A4_HEIGHT_PX = 2339;
export const A4_WIDTH_PT = 595.28;
export const A4_HEIGHT_PT = 841.89;

export interface A4GridPreset {
  id: A4GridPresetId;
  cols: number;
  rows: number;
}

export const A4_GRID_PRESETS: Array<A4GridPreset> = [
  { id: '2x4', cols: 2, rows: 4 },
  { id: '3x5', cols: 3, rows: 5 },
  { id: '4x6', cols: 4, rows: 6 }
];

export interface LabelRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

export interface CutLine {
  x1: number;
  y1: number;
  x2: number;
  y2: number;
}

export interface A4GridLayout {
  cols: number;
  rows: number;
  perPage: number;
  pageCount: number;
  pageWidth: number;
  pageHeight: number;
  marginX: number;
  marginY: number;
  gapX: number;
  gapY: number;
  cellWidth: number;
  cellHeight: number;
  cells: Array<LabelRect>;
  cutLines: Array<CutLine>;
}

// 每页复用同一套坐标。安全边距至少 80px，裁剪线沿间隙两侧的实际标签边缘。
export function computeA4GridLayout(preset: A4GridPresetId | A4GridPreset, totalItems: number): A4GridLayout {
  const id = typeof preset === 'string' ? preset : preset.id;
  const grid = A4_GRID_PRESETS.find((p: A4GridPreset): boolean => p.id === id) ?? A4_GRID_PRESETS[0];
  const cols = grid.cols;
  const rows = grid.rows;
  const perPage = cols * rows;
  const gap = 16;
  const width = Math.floor((A4_WIDTH_PX - 160 - gap * (cols - 1)) / cols);
  const height = Math.floor((A4_HEIGHT_PX - 160 - gap * (rows - 1)) / rows);
  const right = 80 + cols * width + (cols - 1) * gap;
  const bottom = 80 + rows * height + (rows - 1) * gap;
  const cells: Array<LabelRect> = [];
  const lines: Array<CutLine> = [];
  for (let row = 0; row < rows; row++) {
    const y = 80 + row * (height + gap);
    lines.push({ x1: 80, y1: y, x2: right, y2: y });
    lines.push({ x1: 80, y1: y + height, x2: right, y2: y + height });
    for (let col = 0; col < cols; col++) {
      const x = 80 + col * (width + gap);
      cells.push({ x: x, y: y, width: width, height: height });
      if (row === 0) {
        lines.push({ x1: x, y1: 80, x2: x, y2: bottom });
        lines.push({ x1: x + width, y1: 80, x2: x + width, y2: bottom });
      }
    }
  }
  return {
    cols: cols, rows: rows, perPage: perPage, pageCount: totalItems > 0 ? Math.ceil(totalItems / perPage) : 0,
    pageWidth: A4_WIDTH_PX, pageHeight: A4_HEIGHT_PX, marginX: 80, marginY: 80, gapX: gap, gapY: gap,
    cellWidth: width, cellHeight: height, cells: cells, cutLines: lines
  };
}

export function slicePageItems<T>(items: Array<T>, perPage: number, pageIndex: number): Array<T> {
  if (!Number.isInteger(perPage) || perPage <= 0 || !Number.isInteger(pageIndex) || pageIndex < 0) {
    return [];
  }
  return items.slice(perPage * pageIndex, perPage * (pageIndex + 1));
}

// 以百分之一单位累加，避免小数误差导致边界字符被截掉。
function charCost(ch: string): number {
  return ch.charCodeAt(0) < 128 ? 55 : 100;
}

function characterLength(text: string, index: number): number {
  const first = text.charCodeAt(index);
  const second = text.charCodeAt(index + 1);
  return first >= 0xD800 && first <= 0xDBFF && second >= 0xDC00 && second <= 0xDFFF ? 2 : 1;
}

export function estimateTextUnits(text: string): number {
  let cost = 0;
  for (let i = 0; i < text.length; i += characterLength(text, i)) {
    cost += charCost(text.charAt(i));
  }
  return cost / 100;
}

export function truncateByUnits(text: string, maxUnits: number): string {
  if (estimateTextUnits(text) <= maxUnits) {
    return text;
  }
  if (!(maxUnits >= 1)) {
    return '';
  }
  let cost = 100;
  let end = 0;
  while (end < text.length) {
    cost += charCost(text.charAt(end));
    if (cost / 100 > maxUnits) {
      break;
    }
    end += characterLength(text, end);
  }
  return text.slice(0, end) + '…';
}

export function circularSafeInsetRect(diameterPx: number): LabelRect {
  const diameter = Math.max(0, diameterPx);
  const side = Math.floor(diameter / Math.SQRT2);
  const inset = (diameter - side) / 2;
  return { x: inset, y: inset, width: side, height: side };
}
