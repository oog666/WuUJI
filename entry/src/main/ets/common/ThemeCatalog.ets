export type ColorModePref = 'system' | 'light' | 'dark';
export type ThemeId = 'warm_cream' | 'matcha' | 'kraft' | 'mist_blue' | 'sakura';

export interface ThemePalette {
  PAGE_BG: string;
  CARD_BG: string;
  CARD_STROKE: string;
  PRIMARY: string;
  PRIMARY_DEEP: string;
  PRIMARY_SOFT: string;
  GREEN: string;
  GREEN_SOFT: string;
  AMBER: string;
  AMBER_SOFT: string;
  BRICK: string;
  BRICK_SOFT: string;
  TEXT_MAIN: string;
  TEXT_SUB: string;
  TEXT_AUX: string;
  GRID_DOT: string;
  INPUT_BG: string;
  CHIP_BG: string;
  SURFACE_SOFT: string;
  SURFACE_TRAY: string;
  SURFACE_ELEVATED: string;
  DIVIDER: string;
  NAME_TAPE_BG: string;
  SCRIM: string;
  SHADOW_COLOR: string;
  SHADOW_COLOR_SOFT: string;
  ON_PRIMARY: string;
  SUCCESS_BORDER: string;
  STATUS_BAR_CONTENT: string;
  SCRIM_BASE: string;
  SNACK_BG: string;
  SNACK_TEXT: string;
  SNACK_ACTION: string;
  GLASS_BG: string;
  PRIMARY_BORDER: string;
  CLEAR: string;
}

export interface ThemeMeta {
  id: ThemeId;
  name: string;
  description: string;
  light: ThemePalette;
  dark: ThemePalette;
}

const themes: ThemeMeta[] = [
  {
    id: 'warm_cream', name: '奶油暖橙', description: '奶油纸上的橘色日光',
    light: {
      PAGE_BG: '#FAF7F2',
      CARD_BG: '#FFFFFF',
      CARD_STROKE: '#ECE6DC',
      PRIMARY: '#D97742',
      PRIMARY_DEEP: '#BC6030',
      PRIMARY_SOFT: '#FDEEE4',
      GREEN: '#3F8E67',
      GREEN_SOFT: '#E8F5EE',
      AMBER: '#D98A1C',
      AMBER_SOFT: '#FEF4E3',
      BRICK: '#D64545',
      BRICK_SOFT: '#FDECEC',
      TEXT_MAIN: '#26211D',
      TEXT_SUB: '#7A7067',
      TEXT_AUX: '#A9A096',
      GRID_DOT: '#E7DFD3',
      INPUT_BG: '#F2EEE7',
      CHIP_BG: '#F6EFE5',
      SURFACE_SOFT: '#FBF8F2',
      SURFACE_TRAY: '#EFE8DD',
      SURFACE_ELEVATED: '#FFFDF9',
      DIVIDER: '#ECE6DC',
      NAME_TAPE_BG: '#FDEEE4',
      SCRIM: 'rgba(38,33,29,0.35)',
      SHADOW_COLOR: 'rgba(38,33,29,0.16)',
      SHADOW_COLOR_SOFT: 'rgba(38,33,29,0.05)',
      ON_PRIMARY: '#231A13',
      SUCCESS_BORDER: '#C5E4D3',
      STATUS_BAR_CONTENT: '#26211D',
      SCRIM_BASE: '#2A231D',
      SNACK_BG: '#2F2924',
      SNACK_TEXT: '#FFFDF9',
      SNACK_ACTION: '#FFD9A8',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(217,119,66,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    },
    dark: {
      PAGE_BG: '#1B1714',
      CARD_BG: '#2B2520',
      CARD_STROKE: '#544D48',
      PRIMARY: '#F1A575',
      PRIMARY_DEEP: '#FFC69E',
      PRIMARY_SOFT: '#513425',
      GREEN: '#8ED5AB',
      GREEN_SOFT: '#213E31',
      AMBER: '#F6BE68',
      AMBER_SOFT: '#493519',
      BRICK: '#FF9995',
      BRICK_SOFT: '#502B2B',
      TEXT_MAIN: '#F3EDE4',
      TEXT_SUB: '#D2C8BC',
      TEXT_AUX: '#B9ADA2',
      GRID_DOT: '#625950',
      INPUT_BG: '#393533',
      CHIP_BG: '#423D39',
      SURFACE_SOFT: '#332F2B',
      SURFACE_TRAY: '#24211F',
      SURFACE_ELEVATED: '#393532',
      DIVIDER: '#544D48',
      NAME_TAPE_BG: '#513425',
      SCRIM: 'rgba(8,7,6,0.62)',
      SHADOW_COLOR: 'rgba(5,4,3,0.48)',
      SHADOW_COLOR_SOFT: 'rgba(5,4,3,0.24)',
      ON_PRIMARY: '#231A13',
      SUCCESS_BORDER: '#45795D',
      STATUS_BAR_CONTENT: '#EDE6DC',
      SCRIM_BASE: '#080706',
      SNACK_BG: '#EDE6DC',
      SNACK_TEXT: '#231A13',
      SNACK_ACTION: '#98451E',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(241,165,117,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    }
  },
  {
    id: 'matcha', name: '抹茶手账', description: '新茶与苔绿的清静',
    light: {
      PAGE_BG: '#F3F6EB',
      CARD_BG: '#FCFDF6',
      CARD_STROKE: '#DCE5CF',
      PRIMARY: '#557744',
      PRIMARY_DEEP: '#395830',
      PRIMARY_SOFT: '#E0EDD5',
      GREEN: '#3F8E67',
      GREEN_SOFT: '#E8F5EE',
      AMBER: '#D98A1C',
      AMBER_SOFT: '#FEF4E3',
      BRICK: '#D64545',
      BRICK_SOFT: '#FDECEC',
      TEXT_MAIN: '#26211D',
      TEXT_SUB: '#7A7067',
      TEXT_AUX: '#A9A096',
      GRID_DOT: '#CEDBBB',
      INPUT_BG: '#EAF0DF',
      CHIP_BG: '#E3ECD5',
      SURFACE_SOFT: '#F5F8EF',
      SURFACE_TRAY: '#E1E9D7',
      SURFACE_ELEVATED: '#F9FCF3',
      DIVIDER: '#E0E8D6',
      NAME_TAPE_BG: '#E0EDD5',
      SCRIM: 'rgba(38,33,29,0.35)',
      SHADOW_COLOR: 'rgba(38,33,29,0.16)',
      SHADOW_COLOR_SOFT: 'rgba(38,33,29,0.05)',
      ON_PRIMARY: '#FFFAF5',
      SUCCESS_BORDER: '#C5E4D3',
      STATUS_BAR_CONTENT: '#26211D',
      SCRIM_BASE: '#2A231D',
      SNACK_BG: '#2F2924',
      SNACK_TEXT: '#FFFDF9',
      SNACK_ACTION: '#FFD9A8',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(85,119,68,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    },
    dark: {
      PAGE_BG: '#161D16',
      CARD_BG: '#242F23',
      CARD_STROKE: '#42523E',
      PRIMARY: '#A5CE88',
      PRIMARY_DEEP: '#C4EAA8',
      PRIMARY_SOFT: '#33482B',
      GREEN: '#8ED5AB',
      GREEN_SOFT: '#213E31',
      AMBER: '#F6BE68',
      AMBER_SOFT: '#493519',
      BRICK: '#FF9995',
      BRICK_SOFT: '#502B2B',
      TEXT_MAIN: '#F3EDE4',
      TEXT_SUB: '#D2C8BC',
      TEXT_AUX: '#B9ADA2',
      GRID_DOT: '#52694B',
      INPUT_BG: '#303D2D',
      CHIP_BG: '#394B34',
      SURFACE_SOFT: '#2A3629',
      SURFACE_TRAY: '#1D271B',
      SURFACE_ELEVATED: '#354332',
      DIVIDER: '#40503D',
      NAME_TAPE_BG: '#33482B',
      SCRIM: 'rgba(8,7,6,0.62)',
      SHADOW_COLOR: 'rgba(5,4,3,0.48)',
      SHADOW_COLOR_SOFT: 'rgba(5,4,3,0.24)',
      ON_PRIMARY: '#231A13',
      SUCCESS_BORDER: '#45795D',
      STATUS_BAR_CONTENT: '#EDE6DC',
      SCRIM_BASE: '#080706',
      SNACK_BG: '#EDE6DC',
      SNACK_TEXT: '#231A13',
      SNACK_ACTION: '#98451E',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(165,206,136,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    }
  },
  {
    id: 'kraft', name: '复古牛皮纸', description: '旧书页与棕色墨迹',
    light: {
      PAGE_BG: '#F4E7CF',
      CARD_BG: '#FFF6E4',
      CARD_STROKE: '#E4CFAC',
      PRIMARY: '#92552C',
      PRIMARY_DEEP: '#733A1D',
      PRIMARY_SOFT: '#ECD6B5',
      GREEN: '#3F8E67',
      GREEN_SOFT: '#E8F5EE',
      AMBER: '#D98A1C',
      AMBER_SOFT: '#FEF4E3',
      BRICK: '#D64545',
      BRICK_SOFT: '#FDECEC',
      TEXT_MAIN: '#26211D',
      TEXT_SUB: '#7A7067',
      TEXT_AUX: '#A9A096',
      GRID_DOT: '#D8BE97',
      INPUT_BG: '#F1E2C8',
      CHIP_BG: '#ECD7B6',
      SURFACE_SOFT: '#F9EFD9',
      SURFACE_TRAY: '#EBD9BB',
      SURFACE_ELEVATED: '#FFF9ED',
      DIVIDER: '#E8D5B6',
      NAME_TAPE_BG: '#ECD6B5',
      SCRIM: 'rgba(38,33,29,0.35)',
      SHADOW_COLOR: 'rgba(38,33,29,0.16)',
      SHADOW_COLOR_SOFT: 'rgba(38,33,29,0.05)',
      ON_PRIMARY: '#FFFAF5',
      SUCCESS_BORDER: '#C5E4D3',
      STATUS_BAR_CONTENT: '#26211D',
      SCRIM_BASE: '#2A231D',
      SNACK_BG: '#2F2924',
      SNACK_TEXT: '#FFFDF9',
      SNACK_ACTION: '#FFD9A8',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(146,85,44,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    },
    dark: {
      PAGE_BG: '#201911',
      CARD_BG: '#332719',
      CARD_STROKE: '#5B452F',
      PRIMARY: '#E4AF70',
      PRIMARY_DEEP: '#FFD19C',
      PRIMARY_SOFT: '#50381D',
      GREEN: '#8ED5AB',
      GREEN_SOFT: '#213E31',
      AMBER: '#F6BE68',
      AMBER_SOFT: '#493519',
      BRICK: '#FF9995',
      BRICK_SOFT: '#502B2B',
      TEXT_MAIN: '#F3EDE4',
      TEXT_SUB: '#D2C8BC',
      TEXT_AUX: '#B9ADA2',
      GRID_DOT: '#725739',
      INPUT_BG: '#433322',
      CHIP_BG: '#503C27',
      SURFACE_SOFT: '#3B2E20',
      SURFACE_TRAY: '#291E14',
      SURFACE_ELEVATED: '#473624',
      DIVIDER: '#57422D',
      NAME_TAPE_BG: '#50381D',
      SCRIM: 'rgba(8,7,6,0.62)',
      SHADOW_COLOR: 'rgba(5,4,3,0.48)',
      SHADOW_COLOR_SOFT: 'rgba(5,4,3,0.24)',
      ON_PRIMARY: '#231A13',
      SUCCESS_BORDER: '#45795D',
      STATUS_BAR_CONTENT: '#EDE6DC',
      SCRIM_BASE: '#080706',
      SNACK_BG: '#EDE6DC',
      SNACK_TEXT: '#231A13',
      SNACK_ACTION: '#98451E',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(228,175,112,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    }
  },
  {
    id: 'mist_blue', name: '雾蓝书房', description: '晨雾里的蓝灰书页',
    light: {
      PAGE_BG: '#EFF5F9',
      CARD_BG: '#FAFCFF',
      CARD_STROKE: '#D5E2ED',
      PRIMARY: '#456E91',
      PRIMARY_DEEP: '#305474',
      PRIMARY_SOFT: '#DBEAF6',
      GREEN: '#3F8E67',
      GREEN_SOFT: '#E8F5EE',
      AMBER: '#D98A1C',
      AMBER_SOFT: '#FEF4E3',
      BRICK: '#D64545',
      BRICK_SOFT: '#FDECEC',
      TEXT_MAIN: '#26211D',
      TEXT_SUB: '#7A7067',
      TEXT_AUX: '#A9A096',
      GRID_DOT: '#C1D4E4',
      INPUT_BG: '#E4EEF5',
      CHIP_BG: '#DBE8F2',
      SURFACE_SOFT: '#F3F8FC',
      SURFACE_TRAY: '#DEE9F1',
      SURFACE_ELEVATED: '#F7FBFF',
      DIVIDER: '#D9E5EE',
      NAME_TAPE_BG: '#DBEAF6',
      SCRIM: 'rgba(38,33,29,0.35)',
      SHADOW_COLOR: 'rgba(38,33,29,0.16)',
      SHADOW_COLOR_SOFT: 'rgba(38,33,29,0.05)',
      ON_PRIMARY: '#FFFAF5',
      SUCCESS_BORDER: '#C5E4D3',
      STATUS_BAR_CONTENT: '#26211D',
      SCRIM_BASE: '#2A231D',
      SNACK_BG: '#2F2924',
      SNACK_TEXT: '#FFFDF9',
      SNACK_ACTION: '#FFD9A8',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(69,110,145,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    },
    dark: {
      PAGE_BG: '#141C25',
      CARD_BG: '#222F3B',
      CARD_STROKE: '#3D5266',
      PRIMARY: '#92C5EC',
      PRIMARY_DEEP: '#C1DFFF',
      PRIMARY_SOFT: '#29455C',
      GREEN: '#8ED5AB',
      GREEN_SOFT: '#213E31',
      AMBER: '#F6BE68',
      AMBER_SOFT: '#493519',
      BRICK: '#FF9995',
      BRICK_SOFT: '#502B2B',
      TEXT_MAIN: '#F3EDE4',
      TEXT_SUB: '#D2C8BC',
      TEXT_AUX: '#B9ADA2',
      GRID_DOT: '#506C83',
      INPUT_BG: '#2D3F50',
      CHIP_BG: '#354B60',
      SURFACE_SOFT: '#293746',
      SURFACE_TRAY: '#1C2834',
      SURFACE_ELEVATED: '#324559',
      DIVIDER: '#3B5063',
      NAME_TAPE_BG: '#29455C',
      SCRIM: 'rgba(8,7,6,0.62)',
      SHADOW_COLOR: 'rgba(5,4,3,0.48)',
      SHADOW_COLOR_SOFT: 'rgba(5,4,3,0.24)',
      ON_PRIMARY: '#231A13',
      SUCCESS_BORDER: '#45795D',
      STATUS_BAR_CONTENT: '#EDE6DC',
      SCRIM_BASE: '#080706',
      SNACK_BG: '#EDE6DC',
      SNACK_TEXT: '#231A13',
      SNACK_ACTION: '#98451E',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(146,197,236,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    }
  },
  {
    id: 'sakura', name: '樱花和纸', description: '浅粉花瓣落在纸上',
    light: {
      PAGE_BG: '#FFF2F4',
      CARD_BG: '#FFFAF9',
      CARD_STROKE: '#EFD9DF',
      PRIMARY: '#AD526A',
      PRIMARY_DEEP: '#903950',
      PRIMARY_SOFT: '#F9DFE6',
      GREEN: '#3F8E67',
      GREEN_SOFT: '#E8F5EE',
      AMBER: '#D98A1C',
      AMBER_SOFT: '#FEF4E3',
      BRICK: '#D64545',
      BRICK_SOFT: '#FDECEC',
      TEXT_MAIN: '#26211D',
      TEXT_SUB: '#7A7067',
      TEXT_AUX: '#A9A096',
      GRID_DOT: '#E6C6D0',
      INPUT_BG: '#F8E8ED',
      CHIP_BG: '#F5DFE6',
      SURFACE_SOFT: '#FFF5F7',
      SURFACE_TRAY: '#F4E2E8',
      SURFACE_ELEVATED: '#FFF8FA',
      DIVIDER: '#EFDDE3',
      NAME_TAPE_BG: '#F9DFE6',
      SCRIM: 'rgba(38,33,29,0.35)',
      SHADOW_COLOR: 'rgba(38,33,29,0.16)',
      SHADOW_COLOR_SOFT: 'rgba(38,33,29,0.05)',
      ON_PRIMARY: '#FFFAF5',
      SUCCESS_BORDER: '#C5E4D3',
      STATUS_BAR_CONTENT: '#26211D',
      SCRIM_BASE: '#2A231D',
      SNACK_BG: '#2F2924',
      SNACK_TEXT: '#FFFDF9',
      SNACK_ACTION: '#FFD9A8',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(173,82,106,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    },
    dark: {
      PAGE_BG: '#23181D',
      CARD_BG: '#35252B',
      CARD_STROKE: '#60404D',
      PRIMARY: '#F3A1B7',
      PRIMARY_DEEP: '#FFCDDB',
      PRIMARY_SOFT: '#572F3D',
      GREEN: '#8ED5AB',
      GREEN_SOFT: '#213E31',
      AMBER: '#F6BE68',
      AMBER_SOFT: '#493519',
      BRICK: '#FF9995',
      BRICK_SOFT: '#502B2B',
      TEXT_MAIN: '#F3EDE4',
      TEXT_SUB: '#D2C8BC',
      TEXT_AUX: '#B9ADA2',
      GRID_DOT: '#795363',
      INPUT_BG: '#462F39',
      CHIP_BG: '#503643',
      SURFACE_SOFT: '#3F2C34',
      SURFACE_TRAY: '#2C1F26',
      SURFACE_ELEVATED: '#49323D',
      DIVIDER: '#593D49',
      NAME_TAPE_BG: '#572F3D',
      SCRIM: 'rgba(8,7,6,0.62)',
      SHADOW_COLOR: 'rgba(5,4,3,0.48)',
      SHADOW_COLOR_SOFT: 'rgba(5,4,3,0.24)',
      ON_PRIMARY: '#231A13',
      SUCCESS_BORDER: '#45795D',
      STATUS_BAR_CONTENT: '#EDE6DC',
      SCRIM_BASE: '#080706',
      SNACK_BG: '#EDE6DC',
      SNACK_TEXT: '#231A13',
      SNACK_ACTION: '#98451E',
      GLASS_BG: 'rgba(255,255,255,0.14)',
      PRIMARY_BORDER: 'rgba(243,161,183,0.36)',
      CLEAR: 'rgba(38,33,29,0)'
    }
  }
];

export function allThemes(): ThemeMeta[] {
  return themes.slice();
}

export function getThemeMeta(id: string): ThemeMeta {
  return themes.find((item: ThemeMeta) => item.id === id) ?? themes[0];
}

export function normalizeThemeId(value: string): ThemeId {
  return getThemeMeta(value).id;
}

export function normalizeColorMode(value: string): ColorModePref {
  return value === 'light' || value === 'dark' ? value : 'system';
}

export function resolveIsDark(mode: string, systemIsDark: boolean): boolean {
  return normalizeColorMode(mode) === 'system' ? systemIsDark : mode === 'dark';
}

export function getPalette(id: string, dark: boolean): ThemePalette {
  const theme = getThemeMeta(id);
  return dark ? theme.dark : theme.light;
}

function channel(hex: string, i: number): number {
  const c = parseInt(hex.substring(i, i + 2), 16) / 255;
  return c <= 0.04045 ? c / 12.92 : Math.pow((c + 0.055) / 1.055, 2.4);
}

export function relativeLuminance(hex: string): number {
  return 0.2126 * channel(hex, 1) + 0.7152 * channel(hex, 3) + 0.0722 * channel(hex, 5);
}

export function contrastRatio(a: string, b: string): number {
  const x = relativeLuminance(a);
  const y = relativeLuminance(b);
  return (Math.max(x, y) + 0.05) / (Math.min(x, y) + 0.05);
}
