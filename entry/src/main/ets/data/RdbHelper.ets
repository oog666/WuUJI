import { inventoryColumns, seedCategories, mediaColumns, lockColumns, formBindingColumns } from '../common/RdbSchemaRules';
import { relationalStore } from '@kit.ArkData';
import { Context } from '@kit.AbilityKit';
import { PathConstants } from '../common/Constants';
import { RdbSchemaRules } from '../common/RdbSchemaRules';
import { SingleFlight } from '../common/SingleFlight';

export class RdbHelper {
  private static store: relationalStore.RdbStore | null = null;
  /** 共享初始化任务：EntryAbility / Index 及页面并发调用 getStore 时复用同一 Promise */
  private static initGate: SingleFlight<relationalStore.RdbStore> = new SingleFlight<relationalStore.RdbStore>();
  /** 关闭代际：close 与初始化并发时递增，初始化任务发现代际变化后关闭连接并中止 */
  private static openGeneration: number = 0;
  private static closePromise: Promise<void> | null = null;

  static async getStore(context: Context): Promise<relationalStore.RdbStore> {
    // close 进行中：等待关闭完成后再决定是否重新打开，避免拿到即将被关闭的实例
    if (RdbHelper.closePromise !== null) {
      await RdbHelper.closePromise;
    }
    if (RdbHelper.store !== null) {
      return RdbHelper.store;
    }
    return RdbHelper.initGate.run(async (): Promise<relationalStore.RdbStore> => {
      if (RdbHelper.store !== null) {
        return RdbHelper.store;
      }
      return RdbHelper.openAndPrepare(context);
    });
  }

  private static async openAndPrepare(context: Context): Promise<relationalStore.RdbStore> {
    const generation: number = RdbHelper.openGeneration;
    const config: relationalStore.StoreConfig = {
      name: PathConstants.DB_NAME,
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const opened: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
    try {
      await RdbHelper.createTables(opened);
    } catch (err) {
      try {
        await opened.close();
      } catch (closeErr) {
        // 保留原始迁移异常
      }
      const error: Error = err as Error;
      throw new Error(error.message);
    }
    if (generation !== RdbHelper.openGeneration) {
      // 初始化期间收到 close：关闭本次连接且不写入缓存，调用方会收到可重试错误
      try {
        await opened.close();
      } catch (closeErr) {
        // 忽略关闭异常
      }
      throw new Error('数据库初始化已取消，请重试');
    }
    RdbHelper.store = opened;
    return opened;
  }

  private static async createTables(store: relationalStore.RdbStore): Promise<void> {
    await store.executeSql(
      'CREATE TABLE IF NOT EXISTS spaces (' +
      'id TEXT PRIMARY KEY NOT NULL, name TEXT NOT NULL, icon_key TEXT NOT NULL DEFAULT \'home\',' +
      'accent_color TEXT NOT NULL DEFAULT \'#D97742\', sort_order INTEGER NOT NULL DEFAULT 0,' +
      'nfc_uid TEXT NOT NULL DEFAULT \'\', nfc_bound_at INTEGER NOT NULL DEFAULT 0,' +
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, is_locked INTEGER NOT NULL DEFAULT 0)');
    await store.executeSql(
      'CREATE TABLE IF NOT EXISTS boxes (' +
      'id TEXT PRIMARY KEY NOT NULL, space_id TEXT NOT NULL, name TEXT NOT NULL,' +
      'code_label TEXT NOT NULL DEFAULT \'B-01\', color_tag TEXT NOT NULL DEFAULT \'#D97742\',' +
      'location_note TEXT NOT NULL DEFAULT \'\', nfc_uid TEXT NOT NULL DEFAULT \'\',' +
      'nfc_bound_at INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL DEFAULT 0,' +
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL, is_locked INTEGER NOT NULL DEFAULT 0)');
    await store.executeSql(
      'CREATE TABLE IF NOT EXISTS items (' +
      'id TEXT PRIMARY KEY NOT NULL, box_id TEXT NOT NULL, name TEXT NOT NULL,' +
      'category TEXT NOT NULL DEFAULT \'其他\', quantity INTEGER NOT NULL DEFAULT 1,' +
      'sticker_path TEXT NOT NULL DEFAULT \'\', is_fallback_sticker INTEGER NOT NULL DEFAULT 0,' +
      inventoryColumns('items', []).join(', ') + ',' +
      'expiry_date INTEGER NOT NULL DEFAULT 0, remind_days INTEGER NOT NULL DEFAULT 30,' +
      'note TEXT NOT NULL DEFAULT \'\', sort_order INTEGER NOT NULL DEFAULT 0,' +
      'created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)');
    await store.executeSql(
      'CREATE TABLE IF NOT EXISTS form_bindings (' +
      'form_id TEXT PRIMARY KEY NOT NULL, dimension TEXT NOT NULL DEFAULT \'2*2\',' +
      'updated_at INTEGER NOT NULL, ' + formBindingColumns([]).join(', ') + ')');
    // 先确保所有待迁移的表存在，再在同一事务中补齐字段和回填旧数据。
    await RdbHelper.migrateLegacySchema(store);
    await store.executeSql(
      'CREATE TABLE IF NOT EXISTS restore_jobs (' +
      'task_id TEXT PRIMARY KEY NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL DEFAULT 0,' +
      'snapshot_dir TEXT NOT NULL DEFAULT \'\', source_label TEXT NOT NULL DEFAULT \'\',' +
      'new_sticker_paths TEXT NOT NULL DEFAULT \'[]\', cleanup_candidates TEXT NOT NULL DEFAULT \'[]\',' +
      'progress INTEGER NOT NULL DEFAULT 0, error_message TEXT NOT NULL DEFAULT \'\')');
    await store.executeSql(
      'CREATE TABLE IF NOT EXISTS deleted_records (' +
      'id TEXT PRIMARY KEY NOT NULL, delete_type TEXT NOT NULL, target_id TEXT NOT NULL, ' +
      'target_name TEXT NOT NULL DEFAULT \'\', parent_space_id TEXT NOT NULL DEFAULT \'\', ' +
      'parent_box_id TEXT NOT NULL DEFAULT \'\', deleted_at INTEGER NOT NULL, ' +
      'box_count INTEGER NOT NULL DEFAULT 0, item_count INTEGER NOT NULL DEFAULT 0, ' +
      'quantity_total INTEGER NOT NULL DEFAULT 0, sticker_paths_json TEXT NOT NULL DEFAULT \'[]\', ' +
      'payload_json TEXT NOT NULL)');
    await store.executeSql(
      'CREATE TABLE IF NOT EXISTS sticker_cleanup_queue (' +
      'rel_path TEXT PRIMARY KEY NOT NULL, created_at INTEGER NOT NULL)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_boxes_space_id ON boxes(space_id)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_boxes_space_sort ON boxes(space_id, sort_order)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_items_box_id ON items(box_id)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_items_box_sort ON items(box_id, sort_order)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_items_expiry ON items(expiry_date)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_items_name ON items(name)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_deleted_records_time ON deleted_records(deleted_at DESC)');
    await store.executeSql('CREATE INDEX IF NOT EXISTS idx_deleted_records_target ON deleted_records(target_id)');
  }

  private static async tableColumns(store: relationalStore.RdbStore,
    table: string): Promise<Array<string>> {
    const columns: Array<string> = [];
    const rs: relationalStore.ResultSet = await store.querySql(`PRAGMA table_info(${table})`);
    try {
      const nameIdx: number = rs.getColumnIndex('name');
      while (rs.goToNextRow()) {
        if (nameIdx >= 0) {
          columns.push(rs.getString(nameIdx));
        }
      }
    } finally {
      rs.close();
    }
    return columns;
  }

  /**
   * 旧版本升级迁移（整体事务 + 幂等）：
   * - spaces：补齐 nfc_uid / nfc_bound_at / sort_order；
   * - boxes：补齐 sort_order 并按 created_at + id 回填；
   * - items：补齐 sort_order 并按 created_at + id 回填；
   * - 已存在的字段不重复 ALTER、不回填，保留用户自定义排序与原有 NFC / 贴纸数据。
   */
  private static async migrateLegacySchema(store: relationalStore.RdbStore): Promise<void> {
    let txStarted: boolean = false;
    let step: string = '开启事务';
    try {
      store.beginTransaction();
      txStarted = true;

      step = '桌面卡片字段';
      const formCols = await RdbHelper.tableColumns(store, 'form_bindings');
      for (const def of formBindingColumns(formCols)) {
        await store.executeSql('ALTER TABLE form_bindings ADD COLUMN ' + def);
      }
      step = '收纳处字段';
      const spaceCols: Array<string> = await RdbHelper.tableColumns(store, 'spaces');
      const missingSpaceCols: Array<string> = RdbSchemaRules.missingColumns(
        spaceCols, ['nfc_uid', 'nfc_bound_at', 'sort_order']);
      for (let i = 0; i < missingSpaceCols.length; i++) {
        const column: string = missingSpaceCols[i];
        if (column === 'nfc_uid') {
          await store.executeSql('ALTER TABLE spaces ADD COLUMN nfc_uid TEXT NOT NULL DEFAULT \'\'');
        } else if (column === 'nfc_bound_at') {
          await store.executeSql('ALTER TABLE spaces ADD COLUMN nfc_bound_at INTEGER NOT NULL DEFAULT 0');
        } else if (column === 'sort_order') {
          await store.executeSql('ALTER TABLE spaces ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0');
        }
      }
      if (RdbSchemaRules.needsSortOrderMigration(spaceCols)) {
        await store.executeSql(RdbSchemaRules.sortOrderBackfillSql('spaces', ''));
      }

      step = '收纳盒字段';
      const boxCols: Array<string> = await RdbHelper.tableColumns(store, 'boxes');
      if (RdbSchemaRules.needsSortOrderMigration(boxCols)) {
        await store.executeSql('ALTER TABLE boxes ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0');
        await store.executeSql(RdbSchemaRules.sortOrderBackfillSql('boxes', 'space_id'));
      }

      step = '物品字段';
      const itemCols: Array<string> = await RdbHelper.tableColumns(store, 'items');
      if (RdbSchemaRules.needsSortOrderMigration(itemCols)) {
        await store.executeSql('ALTER TABLE items ADD COLUMN sort_order INTEGER NOT NULL DEFAULT 0');
        await store.executeSql(RdbSchemaRules.sortOrderBackfillSql('items', 'box_id'));
      }

      for (const table of ['spaces', 'boxes', 'items']) {
        step = `${table} 扩展字段`;
        const columns = table === 'spaces' ? spaceCols : (table === 'boxes' ? boxCols : itemCols);
        for (const def of mediaColumns(table, columns).concat(lockColumns(table, columns), inventoryColumns(table, columns))) {
          await store.executeSql('ALTER TABLE ' + table + ' ADD COLUMN ' + def);
        }
      }
      step = '内置分类';
      await store.executeSql('CREATE TABLE IF NOT EXISTS categories (id TEXT PRIMARY KEY, name TEXT UNIQUE NOT NULL, ' +
        'color TEXT NOT NULL, icon_key TEXT NOT NULL, default_remind_days INTEGER NOT NULL DEFAULT 30, ' +
        'is_builtin INTEGER NOT NULL DEFAULT 0, sort_order INTEGER NOT NULL, created_at INTEGER NOT NULL, updated_at INTEGER NOT NULL)');
      const rows = await store.querySql('SELECT id FROM categories LIMIT 1');
      const empty = !rows.goToNextRow();
      rows.close();
      if (empty) {
        for (const c of seedCategories()) {
          await store.executeSql('INSERT INTO categories VALUES (?,?,?,?,?,?,?,?,?)',
            [c.id, c.name, c.color, c.iconKey, c.defaultRemindDays, 1, c.sortOrder, 0, 0]);
        }
      }
      // Older installations may already contain category names from legacy imports.
      step = '旧分类导入';
      await store.executeSql("INSERT OR IGNORE INTO categories " +
        "SELECT 'legacy_' || hex(randomblob(16)), category, '#D97742', 'box', 30, 0, 6, 0, 0 " +
        "FROM (SELECT DISTINCT trim(category) AS category FROM items " +
        "WHERE length(trim(category)) BETWEEN 1 AND 64 AND trim(category) NOT IN ('__proto__','constructor','prototype')) AS used " +
        "WHERE NOT EXISTS (SELECT 1 FROM categories WHERE name = used.category)");
      step = '提交事务';
      store.commit();
      txStarted = false;
    } catch (err) {
      if (txStarted) {
        try {
          store.rollBack();
        } catch (rollbackErr) {
          // 保留原始迁移异常
        }
      }
      throw new Error(`数据库迁移失败（${step}）：${err instanceof Error ? err.message : '未知错误'}`);
    }
  }

  static async close(): Promise<void> {
    // 标记关闭代际：正在初始化中的连接会自行关闭并失败退出
    RdbHelper.openGeneration++;
    if (RdbHelper.closePromise !== null) {
      await RdbHelper.closePromise;
      return;
    }
    const run: Promise<void> = RdbHelper.doClose();
    RdbHelper.closePromise = run;
    try {
      await run;
    } finally {
      if (RdbHelper.closePromise === run) {
        RdbHelper.closePromise = null;
      }
    }
  }

  private static async doClose(): Promise<void> {
    const pending: Promise<relationalStore.RdbStore> | null = RdbHelper.initGate.current();
    if (pending !== null) {
      try {
        await pending;
      } catch (err) {
        // 初始化已被关闭代际取消或失败，继续清理引用
      }
    }
    const current: relationalStore.RdbStore | null = RdbHelper.store;
    RdbHelper.store = null;
    RdbHelper.initGate.reset();
    if (current !== null) {
      await current.close();
    }
  }
}
