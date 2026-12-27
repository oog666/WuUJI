export class FeatureKeys {
  static readonly BATCH_INTAKE: string = 'BATCH_INTAKE';
  static readonly MULTI_SUBJECT_CUT: string = 'MULTI_SUBJECT_CUT';
  static readonly OCR_V2: string = 'OCR_V2';
  static readonly RESTOCK_LIST: string = 'RESTOCK_LIST';
  static readonly BATCH_OPS_INVENTORY: string = 'BATCH_OPS_INVENTORY';
  static readonly LOAN_TRACKING: string = 'LOAN_TRACKING';
  static readonly PRIVACY_LOCK: string = 'PRIVACY_LOCK';
  static readonly WIDGET_MATRIX: string = 'WIDGET_MATRIX';
  static readonly KNOCK_SHARE: string = 'KNOCK_SHARE';
  static readonly INTENT_SEARCH: string = 'INTENT_SEARCH';
  static readonly WIDE_WORKSPACE: string = 'WIDE_WORKSPACE';
  static readonly LABEL_PRINT_PRO: string = 'LABEL_PRINT_PRO';
  static readonly LABEL_BATCH_A4: string = 'LABEL_BATCH_A4';
  static readonly NFC_BATCH_WRITE: string = 'NFC_BATCH_WRITE';
  static readonly EXTRA_THEMES: string = 'EXTRA_THEMES';
  static readonly FULL_ICON_LIBRARY: string = 'FULL_ICON_LIBRARY';
  static readonly CUSTOM_CATEGORIES: string = 'CUSTOM_CATEGORIES';
  static readonly ITEM_TAGS: string = 'ITEM_TAGS';
  static readonly STICKER_STUDIO: string = 'STICKER_STUDIO';
  static readonly ATTACHMENTS: string = 'ATTACHMENTS';
  static readonly SPACE_MAP: string = 'SPACE_MAP';
  static readonly VOICE_COMMAND: string = 'VOICE_COMMAND';
}

export class FeatureGate {
  static isEnabled(featureKey: string): boolean {
    return true;
  }
}
