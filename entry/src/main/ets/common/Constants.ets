import { getPalette, ThemePalette } from './ThemeCatalog';

const initial: ThemePalette = getPalette('warm_cream', false);

export class AppColors {
  static palette: ThemePalette = initial;
  static PAGE_BG: string = initial.PAGE_BG;
  static CARD_BG: string = initial.CARD_BG;
  static CARD_STROKE: string = initial.CARD_STROKE;
  static PRIMARY: string = initial.PRIMARY;
  static PRIMARY_DEEP: string = initial.PRIMARY_DEEP;
  static PRIMARY_SOFT: string = initial.PRIMARY_SOFT;
  static GREEN: string = initial.GREEN;
  static GREEN_SOFT: string = initial.GREEN_SOFT;
  static AMBER: string = initial.AMBER;
  static AMBER_SOFT: string = initial.AMBER_SOFT;
  static BRICK: string = initial.BRICK;
  static BRICK_SOFT: string = initial.BRICK_SOFT;
  static TEXT_MAIN: string = initial.TEXT_MAIN;
  static TEXT_SUB: string = initial.TEXT_SUB;
  static TEXT_AUX: string = initial.TEXT_AUX;
  static GRID_DOT: string = initial.GRID_DOT;
  static INPUT_BG: string = initial.INPUT_BG;
  static CHIP_BG: string = initial.CHIP_BG;
  static SURFACE_SOFT: string = initial.SURFACE_SOFT;
  static SURFACE_TRAY: string = initial.SURFACE_TRAY;
  static SURFACE_ELEVATED: string = initial.SURFACE_ELEVATED;
  static DIVIDER: string = initial.DIVIDER;
  static NAME_TAPE_BG: string = initial.NAME_TAPE_BG;
  static SCRIM: string = initial.SCRIM;
  static SHADOW_COLOR: string = initial.SHADOW_COLOR;
  static SHADOW_COLOR_SOFT: string = initial.SHADOW_COLOR_SOFT;
  static ON_PRIMARY: string = initial.ON_PRIMARY;
  static SUCCESS_BORDER: string = initial.SUCCESS_BORDER;
  static STATUS_BAR_CONTENT: string = initial.STATUS_BAR_CONTENT;
  static SCRIM_BASE: string = initial.SCRIM_BASE;
  static SNACK_BG: string = initial.SNACK_BG;
  static SNACK_TEXT: string = initial.SNACK_TEXT;
  static SNACK_ACTION: string = initial.SNACK_ACTION;
  static GLASS_BG: string = initial.GLASS_BG;
  static PRIMARY_BORDER: string = initial.PRIMARY_BORDER;
  static CLEAR: string = initial.CLEAR;

  // Read the revision in each rendering scope so ArkUI tracks palette dependencies.
  static forRevision(revision: number): ThemePalette {
    return AppColors.palette;
  }

  static applyPalette(palette: ThemePalette): void {
    AppColors.palette = palette;
    AppColors.PAGE_BG = palette.PAGE_BG;
    AppColors.CARD_BG = palette.CARD_BG;
    AppColors.CARD_STROKE = palette.CARD_STROKE;
    AppColors.PRIMARY = palette.PRIMARY;
    AppColors.PRIMARY_DEEP = palette.PRIMARY_DEEP;
    AppColors.PRIMARY_SOFT = palette.PRIMARY_SOFT;
    AppColors.GREEN = palette.GREEN;
    AppColors.GREEN_SOFT = palette.GREEN_SOFT;
    AppColors.AMBER = palette.AMBER;
    AppColors.AMBER_SOFT = palette.AMBER_SOFT;
    AppColors.BRICK = palette.BRICK;
    AppColors.BRICK_SOFT = palette.BRICK_SOFT;
    AppColors.TEXT_MAIN = palette.TEXT_MAIN;
    AppColors.TEXT_SUB = palette.TEXT_SUB;
    AppColors.TEXT_AUX = palette.TEXT_AUX;
    AppColors.GRID_DOT = palette.GRID_DOT;
    AppColors.INPUT_BG = palette.INPUT_BG;
    AppColors.CHIP_BG = palette.CHIP_BG;
    AppColors.SURFACE_SOFT = palette.SURFACE_SOFT;
    AppColors.SURFACE_TRAY = palette.SURFACE_TRAY;
    AppColors.SURFACE_ELEVATED = palette.SURFACE_ELEVATED;
    AppColors.DIVIDER = palette.DIVIDER;
    AppColors.NAME_TAPE_BG = palette.NAME_TAPE_BG;
    AppColors.SCRIM = palette.SCRIM;
    AppColors.SHADOW_COLOR = palette.SHADOW_COLOR;
    AppColors.SHADOW_COLOR_SOFT = palette.SHADOW_COLOR_SOFT;
    AppColors.ON_PRIMARY = palette.ON_PRIMARY;
    AppColors.SUCCESS_BORDER = palette.SUCCESS_BORDER;
    AppColors.STATUS_BAR_CONTENT = palette.STATUS_BAR_CONTENT;
    AppColors.SCRIM_BASE = palette.SCRIM_BASE;
    AppColors.SNACK_BG = palette.SNACK_BG;
    AppColors.SNACK_TEXT = palette.SNACK_TEXT;
    AppColors.SNACK_ACTION = palette.SNACK_ACTION;
    AppColors.GLASS_BG = palette.GLASS_BG;
    AppColors.PRIMARY_BORDER = palette.PRIMARY_BORDER;
    AppColors.CLEAR = palette.CLEAR;
  }
}

export class AppConstants {
  static readonly SCHEME: string = 'spotbox';
  static readonly URI_PREFIX: string = 'spotbox://open?boxId=';
  static readonly SPACE_URI_PREFIX: string = 'spotbox://open?spaceId=';
  static readonly ACTION_TAG_FOUND: string = 'ohos.nfc.tag.action.TAG_FOUND';
  static readonly ACTION_VIEW_DATA: string = 'ohos.want.action.viewData';
  static readonly WANT_BOX_ID: string = 'boxId';
  static readonly WANT_SPACE_ID: string = 'spaceId';
  static readonly WANT_TARGET_TAB: string = 'targetTab';
  static readonly BUNDLE_NAME: string = 'com.wuji.spotbox';
  static readonly ABILITY_NAME: string = 'EntryAbility';
}

export class TableNames {
  static readonly CATEGORIES: string = 'categories';
  static readonly SPACES: string = 'spaces';
  static readonly BOXES: string = 'boxes';
  static readonly ITEMS: string = 'items';
  static readonly FORM_BINDINGS: string = 'form_bindings';
  static readonly DELETED_RECORDS: string = 'deleted_records';
  static readonly STICKER_CLEANUP_QUEUE: string = 'sticker_cleanup_queue';
}

export class StorageKeys {
  static readonly PENDING_BOX_ID: string = 'pendingRouteBoxId';
  static readonly PENDING_SPACE_ID: string = 'pendingRouteSpaceId';
  static readonly QUICK_ACTION: string = 'pendingQuickAction';
  static readonly VOICE_AUTO_LISTEN: string = 'pendingVoiceAutoListen';
  static readonly HOLDING_HAND_SIDE: string = 'holdingHandSide';
  static readonly SEARCH_KEYWORD: string = 'pendingSearchKeyword';
  static readonly PENDING_TAB: string = 'pendingRouteTab';
  static readonly ROUTE_NONCE: string = 'routeNonce';
}

export class PathConstants {
  static readonly STICKER_SOURCE_DIR: string = 'sticker_sources';
  static readonly ATTACHMENT_DIR: string = 'attachments';
  static readonly MAP_DIR: string = 'maps';
  static readonly STICKER_DIR: string = 'stickers';
  static readonly STICKER_STAGING_DIR: string = 'stickers_staging';
  static readonly STICKER_BAK_DIR: string = 'stickers_bak';
  static readonly SNAPSHOT_DIR: string = 'restore_snapshots';
  static readonly DB_NAME: string = 'spotbox.db';
  static readonly MANIFEST_NAME: string = 'manifest.json';
  static readonly STICKER_PREFIX: string = 'item_';
  static readonly STICKER_SUFFIX: string = '.png';
  static readonly KEEP_FILE: string = '.keep';
}

export class BackupLimits {
  static readonly MAX_ARCHIVE_BYTES: number = 512 * 1024 * 1024;
  static readonly MAX_EXTRACTED_BYTES: number = 1024 * 1024 * 1024;
  static readonly MAX_EXTRACTED_ENTRIES: number = 5000;
  static readonly MAX_EXTRACT_DEPTH: number = 8;
  static readonly MAX_MANIFEST_BYTES: number = 8 * 1024 * 1024;
  static readonly MAX_STICKER_BYTES: number = 20 * 1024 * 1024;
  static readonly MAX_SPACES: number = 2000;
  static readonly MAX_BOXES: number = 10000;
  static readonly MAX_ITEMS: number = 50000;
  static readonly MAX_STICKER_FILES: number = 50000;
  static readonly MAX_ID_LENGTH: number = 128;
  static readonly MAX_NAME_LENGTH: number = 200;
  static readonly MAX_TEXT_LENGTH: number = 2000;
  static readonly MAX_QUANTITY: number = 999999;
  static readonly MAX_REMIND_DAYS: number = 3650;
  static readonly MAX_TIMESTAMP: number = 4102444800000;
  static readonly MAX_ISSUE_COUNT: number = 200;
  static readonly MAX_STICKER_DIMENSION: number = 16384;
  static readonly MAX_STICKER_PIXELS: number = 40000000;
  static readonly STICKER_DECODE_SAMPLE: number = 64;
}

export class CategoryCatalog {
  static readonly ALL: Array<string> = ['药品', '衣物', '耗材', '数码', '食品', '其他'];
  static readonly UNIT_CATEGORY: string = '其他';
}

export class WidgetDimensions {
  static readonly COMPACT: string = '2*2';
  static readonly WIDE: string = '2*4';
}

export class LayoutConstants {
  static readonly PAGE_PADDING: number = 20;
  static readonly CARD_RADIUS: number = 20;
  static readonly SMALL_RADIUS: number = 16;
  static readonly LARGE_RADIUS: number = 24;
}
