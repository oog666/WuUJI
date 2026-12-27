import { CategoryEntity } from './Types';
import { CategoryCatalog } from './Constants';

export function seedCategories(): CategoryEntity[] {
  return CategoryCatalog.ALL.map((name: string, index: number): CategoryEntity => {
    return { id: 'builtin_' + index, name: name, color: '#D97742',
      iconKey: ['medicine', 'clothes', 'box', 'digital', 'food', 'other'][index],
      defaultRemindDays: index === 0 ? 60 : (index === 4 ? 7 : 30),
      isBuiltin: 1, sortOrder: index, createdAt: 0, updatedAt: 0 };
  });
}

export function formBindingColumns(existing: string[]): string[] {
  const columns = ["form_name TEXT NOT NULL DEFAULT 'expiry_guard_widget'",
    "target_box_id TEXT NOT NULL DEFAULT ''", "target_space_id TEXT NOT NULL DEFAULT ''"];
  return columns.filter((def: string) => !existing.includes(def.split(' ')[0]));
}

export function lockColumns(table: string, existing: string[]): string[] {
  return (table === 'spaces' || table === 'boxes') && !existing.includes('is_locked') ?
    ['is_locked INTEGER NOT NULL DEFAULT 0'] : [];
}

export function inventoryColumns(table: string, existing: string[]): string[] {
  const defs: string[] = ["min_quantity INTEGER NOT NULL DEFAULT 0",
    "pao_months INTEGER NOT NULL DEFAULT 0",
    "opened_at INTEGER NOT NULL DEFAULT 0",
    "loan_status INTEGER NOT NULL DEFAULT 0",
    "loan_to TEXT NOT NULL DEFAULT ''",
    "loan_due_at INTEGER NOT NULL DEFAULT 0"];
  return table === 'items' ? defs.filter((def: string) => !existing.includes(def.split(' ')[0])) : [];
}

export function mediaColumns(table: string, existing: string[]): string[] {
  const columns: string[] = table === 'spaces' ? ["map_image_path TEXT NOT NULL DEFAULT ''"] :
    table === 'boxes' ? ["icon_key TEXT NOT NULL DEFAULT 'box'", 'map_x REAL NOT NULL DEFAULT -1',
      'map_y REAL NOT NULL DEFAULT -1'] : [
      "tags_json TEXT NOT NULL DEFAULT '[]'", "attachments_json TEXT NOT NULL DEFAULT '[]'",
      "sticker_style_json TEXT NOT NULL DEFAULT ''", "sticker_source_path TEXT NOT NULL DEFAULT ''"];
  return columns.filter((def: string) => !existing.includes(def.split(' ')[0]));
}

/**
 * 数据库结构迁移纯规则：不依赖 @kit.ArkData，便于本地单测验证旧库字段检测与回填 SQL 的幂等性。
 */
export class RdbSchemaRules {
  /** 返回 required 中尚未存在的字段，保持 required 的声明顺序 */
  static missingColumns(existingColumns: Array<string>, requiredColumns: Array<string>): Array<string> {
    const missing: Array<string> = [];
    for (let i = 0; i < requiredColumns.length; i++) {
      const column: string = requiredColumns[i];
      if (existingColumns.indexOf(column) < 0 && missing.indexOf(column) < 0) {
        missing.push(column);
      }
    }
    return missing;
  }

  /** 旧库缺少 sort_order 时才需要迁移；已存在则绝不回填，避免覆盖用户自定义排序 */
  static needsSortOrderMigration(existingColumns: Array<string>): boolean {
    return existingColumns.indexOf('sort_order') < 0;
  }

  /**
   * 按 created_at（相同则 id）为旧数据回填 0..n-1 的排序值。
   * parentColumn 为空表示全局同级（收纳处）；否则按所属父级分组（收纳盒按 space_id、物品按 box_id）。
   */
  static sortOrderBackfillSql(table: string, parentColumn: string): string {
    const alias: string = table + '_self';
    const peer: string = table + '_peer';
    const parentClause: string = parentColumn.length > 0
      ? `${peer}.${parentColumn} = ${alias}.${parentColumn} AND `
      : '';
    return `UPDATE ${table} AS ${alias} SET sort_order = (` +
      `SELECT COUNT(*) FROM ${table} AS ${peer} WHERE ${parentClause}` +
      `(${peer}.created_at < ${alias}.created_at OR ` +
      `(${peer}.created_at = ${alias}.created_at AND ${peer}.id < ${alias}.id)))`;
  }
}