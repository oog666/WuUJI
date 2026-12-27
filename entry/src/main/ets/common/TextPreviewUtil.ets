import { AppColors } from './Constants';

export interface TextDetailPayload {
  badge: string;
  title: string;
  subtitle: string;
  metaLine: string;
  accentColor: string;
}

/**
 * 长文本详情载荷工具。
 *
 * 自 v1.1 起，界面不再按固定字符单位提前截断文本：
 * - 列表/卡片统一使用 ArkUI 原生 Text 的 maxLines + textOverflow(Ellipsis) + layoutWeight 自适应换行与截断；
 * - 完整内容通过长按文字打开 TextDetailOverlay 查看与复制。
 * 本类仅负责构建 TextDetailOverlay 所需的载荷数据。
 */
export class TextPreviewUtil {
  static buildPayload(
    badge: string,
    title: string,
    subtitle: string = '',
    metaLine: string = '',
    accentColor: string = AppColors.PRIMARY
  ): TextDetailPayload {
    const payload: TextDetailPayload = {
      badge: badge,
      title: title,
      subtitle: subtitle,
      metaLine: metaLine,
      accentColor: accentColor
    };
    return payload;
  }

  /**
   * 汇总详情浮层中可复制的完整文本。
   */
  static joinCopyText(payload: TextDetailPayload): string {
    const parts: Array<string> = [];
    if (payload.title.length > 0) {
      parts.push(payload.title);
    }
    if (payload.subtitle.length > 0) {
      parts.push(payload.subtitle);
    }
    if (payload.metaLine.length > 0) {
      parts.push(payload.metaLine);
    }
    return parts.join('\n');
  }
}