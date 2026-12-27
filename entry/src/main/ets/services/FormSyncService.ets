import { fileIo } from '@kit.CoreFileKit';
import { BoxPeekState, buildBoxPeekState, normalizeFormName, quickToolActions } from '../common/FormMatrixRules';
import { isStickerRelPath } from './BackupRules';
import { Context } from '@kit.AbilityKit';
import { formBindingData, formProvider } from '@kit.FormKit';

import { ExpiryLevel, FormBindingEntity, SearchHitItem, WidgetAlertRow, WidgetFormData } from '../common/Types';
import { DateUtil } from '../common/DateUtil';
import { SpotBoxRepository } from '../data/SpotBoxRepository';

interface PeekData extends BoxPeekState {
  formImages: Record<string, number>;
  formDimension: string;
}

interface ToolsData {
  actions: string[];
  formDimension: string;
}

export class FormSyncService {
  static async computeWidgetData(context: Context, dimension: string): Promise<WidgetFormData> {
    const items: Array<SearchHitItem> = await SpotBoxRepository.listExpiryItems(context);
    let expired: number = 0;
    let soon: number = 0;
    const urgent: Array<SearchHitItem> = [];
    for (let i = 0; i < items.length; i++) {
      const hit: SearchHitItem = items[i];
      if (hit.expiryLevel === ExpiryLevel.EXPIRED) {
        expired++;
        urgent.push(hit);
      } else if (hit.expiryLevel === ExpiryLevel.SOON) {
        soon++;
        urgent.push(hit);
      }
    }
    urgent.sort((a: SearchHitItem, b: SearchHitItem): number => a.daysLeft - b.daysLeft);
    const alerts: Array<WidgetAlertRow> = [];
    const max: number = Math.min(dimension === '4*4' ? 5 : 3, urgent.length);
    for (let i = 0; i < max; i++) {
      const hit: SearchHitItem = urgent[i];
      const row: WidgetAlertRow = {
        itemId: hit.item.id,
        boxId: hit.boxId,
        name: hit.item.name,
        boxName: hit.boxName,
        daysText: DateUtil.itemDaysText(hit.item),
        isExpired: hit.expiryLevel === ExpiryLevel.EXPIRED
      };
      alerts.push(row);
    }
    const now: Date = new Date();
    const label: string = `${DateUtil.pad2(now.getHours())}:${DateUtil.pad2(now.getMinutes())} 更新`;
    const data: WidgetFormData = {
      expiredCount: expired,
      soonCount: soon,
      totalTracked: items.length,
      updatedLabel: label,
      alerts: alerts,
      formDimension: dimension
    };
    return data;
  }

  static initial(name: string, dimension: string): Object {
    if (name === 'quick_tools_widget') {
      const tools: ToolsData = { actions: quickToolActions(dimension), formDimension: dimension };
      return tools;
    }
    if (name === 'box_peek_widget') {
      return FormSyncService.peekData(buildBoxPeekState(null, false), dimension);
    }
    return FormSyncService.defaultWidgetData(dimension);
  }

  private static peekData(state: BoxPeekState, dimension: string): PeekData {
    return { boxId: state.boxId, boxName: state.boxName, isLocked: state.isLocked,
      stickers: [], formImages: {}, formDimension: dimension };
  }

  private static async publish(ctx: Context, row: FormBindingEntity): Promise<boolean> {
    const files: fileIo.File[] = [];
    const name = normalizeFormName(row.formName);
    try {
      let data: Object = FormSyncService.initial(name, row.dimension);
      if (name === 'expiry_guard_widget') {
        data = await FormSyncService.computeWidgetData(ctx, row.dimension);
      } else if (name === 'box_peek_widget') {
        const state = await SpotBoxRepository.boxPeek(ctx, row.targetBoxId ?? '');
        const peek = FormSyncService.peekData(state, row.dimension);
        for (const path of state.stickers) {
          let uri = '';
          try {
            if (isStickerRelPath(path)) {
              const file = fileIo.openSync(ctx.filesDir + '/' + path, fileIo.OpenMode.READ_ONLY);
              files.push(file);
              const size = fileIo.statSync(file.fd).size;
              if (size > 0 && size <= 2097152) {
                const key = 'peek' + files.length + '_' + Date.now();
                peek.formImages[key] = file.fd;
                uri = 'memory://' + key;
              }
            }
          } catch {
            // 单张贴纸缺失时保留布局位置。
          }
          peek.stickers.push(uri);
        }
        data = peek;
      }
      await formProvider.updateForm(row.formId, formBindingData.createFormBindingData(data));
      return true;
    } catch {
      // 查询或图片传输失败时尽量清除旧卡片上的内容。
      try {
        const empty = FormSyncService.initial(name, row.dimension);
        await formProvider.updateForm(row.formId, formBindingData.createFormBindingData(empty));
      } catch {
        console.warn('卡片刷新失败');
      }
      return false;
    } finally {
      for (const file of files) {
        try {
          fileIo.closeSync(file);
        } catch {
          console.warn('卡片图片关闭失败');
        }
      }
    }
  }

  private static queue: Promise<void> = Promise.resolve();

  private static enqueueRefresh(context: Context, formId: string): Promise<boolean> {
    // 串行读取最新绑定，防止较早请求在切换目标或上锁后覆盖新结果。
    const result = FormSyncService.queue.then(async () => {
      const rows = await SpotBoxRepository.listFormBindingEntities(context);
      let found = !formId;
      let success = true;
      for (const row of rows) {
        if (!formId || row.formId === formId) {
          found = true;
          const published = await FormSyncService.publish(context, row);
          success = success && published;
        }
      }
      return found && success;
    }).catch(() => {
      console.warn('卡片绑定读取失败');
      return false;
    });
    FormSyncService.queue = result.then(() => {});
    return result;
  }

  static async refreshAllForms(context: Context, formId: string = ''): Promise<void> {
    await FormSyncService.enqueueRefresh(context, formId);
  }

  static refreshSingleForm(context: Context, formId: string): Promise<boolean> {
    return FormSyncService.enqueueRefresh(context, formId);
  }

  static defaultWidgetData(dimension: string): WidgetFormData {
    const alerts: Array<WidgetAlertRow> = [];
    const data: WidgetFormData = {
      expiredCount: 0,
      soonCount: 0,
      totalTracked: 0,
      updatedLabel: '暂无数据',
      alerts: alerts,
      formDimension: dimension
    };
    return data;
  }
}
