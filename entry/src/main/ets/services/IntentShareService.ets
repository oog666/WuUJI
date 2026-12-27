import { Context } from '@kit.AbilityKit';
import { insightIntent } from '@kit.IntentsKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { isIntentUnavailableError } from '../common/IntentRules';

export class IntentShareService {
  private static unavailable: boolean = false;

  private static failed(error: BusinessError): boolean {
    if (isIntentUnavailableError(error.code)) IntentShareService.unavailable = true;
    return false;
  }

  // 只发布固定功能入口。系统索引不保留用户的名称、搜索历史、盒子 ID 或贴纸。
  static async shareIntent(ctx: Context): Promise<boolean> {
    try {
      if (IntentShareService.unavailable || !canIUse('SystemCapability.AI.InsightIntent')) return false;
      const entries: insightIntent.InsightIntent[] = [
        { intentName: 'SearchSpotBoxItem', intentVersion: '1.0.0', identifier: 'spotbox_search',
          intentActionInfo: { searchKeyword: '' }, intentEntityInfo: { entityId: 'search', entityName: '搜索收纳物品' } },
        { intentName: 'ViewExpiringItems', intentVersion: '1.0.0', identifier: 'spotbox_expiry',
          intentActionInfo: {}, intentEntityInfo: { entityId: 'expiry', entityName: '查看临期物品' } }
      ];
      await insightIntent.shareIntent(ctx, entries);
      return true;
    } catch (error) {
      return IntentShareService.failed(error as BusinessError);
    }
  }

  static async deleteIntent(ctx: Context, name: string, ids?: string[]): Promise<boolean> {
    try {
      if (!canIUse('SystemCapability.AI.InsightIntent')) return false;
      await insightIntent.deleteIntent(ctx, name, ids);
      return true;
    } catch (error) {
      return IntentShareService.failed(error as BusinessError);
    }
  }
}
