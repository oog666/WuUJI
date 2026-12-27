import { InsightIntentExecutor, insightIntent } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { parseIntentRequest } from '../common/IntentRules';
import { RouteDispatcher } from '../common/RouteDispatcher';
import { SpotBoxRepository } from '../data/SpotBoxRepository';
import { StartupMaintenance } from '../services/StartupMaintenance';

export default class SpotBoxIntentExecutor extends InsightIntentExecutor {
  async onExecuteInUIAbilityForegroundMode(name: string, param: Record<string, Object>,
    pageLoader: window.WindowStage): Promise<insightIntent.ExecuteResult> {
    try {
      const request = parseIntentRequest(name, param);
      if (!request) return { code: 1 };
      if (request.boxId) {
        const ctx = pageLoader.getMainWindowSync().getUIContext().getHostContext();
        if (!ctx) return { code: 1 };
        await StartupMaintenance.run(ctx);
        const visible = await SpotBoxRepository.listUnlockedBoxes(ctx);
        if (!visible.some(box => box.id === request.boxId)) return { code: 1 };
        RouteDispatcher.applyRoute(request.boxId, 0);
      } else {
        // 搜索与临期结果仅在解锁后的应用内查询，不回传物品信息。
        RouteDispatcher.applyQuickAction(request.quickAction, request.searchKeyword);
      }
      return { code: 0 };
    } catch {
      return { code: 1 };
    }
  }
}
