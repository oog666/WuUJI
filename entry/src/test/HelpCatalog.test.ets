import { describe, it, expect } from '@ohos/hypium';
import { HelpCatalog, HelpSection, HelpTopic, HelpTopicIds } from '../main/ets/common/HelpCatalog';

const EXPECTED_TOPIC_COUNT: number = 16;
const MAX_LINE_LENGTH: number = 80;

function allTopicIds(): Array<string> {
  return [
    HelpTopicIds.HOME_SPACE,
    HelpTopicIds.HOME_EXPIRY,
    HelpTopicIds.HOME_SEARCH,
    HelpTopicIds.HOME_BACKUP,
    HelpTopicIds.RECENT_DELETED,
    HelpTopicIds.SNAPSHOT,
    HelpTopicIds.ADVANCED_DIAGNOSTICS,
    HelpTopicIds.KEYBOARD_SHORTCUTS,
    HelpTopicIds.BOX_DETAIL,
    HelpTopicIds.ITEM_STICKER,
    HelpTopicIds.ITEM_EXPIRY,
    HelpTopicIds.SORT_MODE,
    HelpTopicIds.NFC_TAGGING,
    HelpTopicIds.ONBOARDING,
    HelpTopicIds.MOVE_TARGET,
    HelpTopicIds.VOICE_COMMAND
  ];
}

function topicText(topic: HelpTopic): string {
  let text: string = topic.title;
  for (let i = 0; i < topic.sections.length; i++) {
    const section: HelpSection = topic.sections[i];
    text += '\n' + section.heading + '\n' + section.lines.join('\n');
  }
  return text;
}

export default function helpCatalogTest() {
  describe('HelpCatalog', () => {
    it('ecosystemCapabilitiesAndLimits', 0, () => {
      const text = HelpCatalog.TOPICS.map((topic: HelpTopic) => topicText(topic)).join('\n');
      for (const term of ['1×2', '2×2', '2×4', '4×4', '排除私密数据', '小艺意图', '全局搜索',
        '平台注册状态', '华为碰一碰', '系统分享', '文件未加密', '系统整机备份', '手机克隆',
        '生物识别', '防自锁', '2in1', '三栏工作台', '拖拽', '跨盒移动']) {
        expect(text.includes(term)).assertTrue();
      }
    });
    it('registersAllExpectedTopicsWithUniqueIds', 0, () => {
      expect(HelpCatalog.count()).assertEqual(EXPECTED_TOPIC_COUNT);
      expect(HelpCatalog.TOPICS.length).assertEqual(EXPECTED_TOPIC_COUNT);

      const declared: Array<string> = allTopicIds();
      expect(declared.length).assertEqual(EXPECTED_TOPIC_COUNT);

      const ids: Array<string> = HelpCatalog.ids();
      expect(ids.length).assertEqual(EXPECTED_TOPIC_COUNT);

      // 声明的常量与注册表一一对应，无遗漏、无多余
      for (let i = 0; i < declared.length; i++) {
        expect(declared[i].length > 0).assertTrue();
        expect(HelpCatalog.has(declared[i])).assertTrue();
        expect(ids.indexOf(declared[i]) >= 0).assertTrue();
      }
      // ID 唯一且无空白字符（可直接作为全局存储键值）
      for (let i = 0; i < ids.length; i++) {
        expect(ids.indexOf(ids[i])).assertEqual(i);
        expect(ids[i].trim()).assertEqual(ids[i]);
        expect(ids[i].indexOf(' ') < 0).assertTrue();
      }
    });

    it('declaredTopicConstantsAreUniqueAndNonEmpty', 0, () => {
      const declared: Array<string> = allTopicIds();
      for (let i = 0; i < declared.length; i++) {
        expect(declared[i].length > 0).assertTrue();
        expect(declared[i].trim()).assertEqual(declared[i]);
        expect(declared.indexOf(declared[i])).assertEqual(i);
      }
    });

    it('everyTopicHasConciseTitleAndStructuredSections', 0, () => {
      const seenTitles: Array<string> = [];
      for (let i = 0; i < HelpCatalog.TOPICS.length; i++) {
        const topic: HelpTopic = HelpCatalog.TOPICS[i];
        expect(topic.id.length > 0).assertTrue();
        expect(topic.title.length > 0).assertTrue();
        expect(topic.title.length <= 10).assertTrue();
        expect(seenTitles.indexOf(topic.title) < 0).assertTrue();
        seenTitles.push(topic.title);

        // 每个主题至少包含一个分段，每段都有小标题与短列表，便于半屏面板分段滚动
        expect(topic.sections.length >= 1).assertTrue();
        for (let s = 0; s < topic.sections.length; s++) {
          const section: HelpSection = topic.sections[s];
          expect(section.heading.length > 0).assertTrue();
          expect(section.heading.length <= 20).assertTrue();
          expect(section.lines.length >= 1).assertTrue();
          for (let l = 0; l < section.lines.length; l++) {
            const line: string = section.lines[l];
            expect(line.length > 0).assertTrue();
            expect(line.trim()).assertEqual(line);
            expect(line.length <= MAX_LINE_LENGTH).assertTrue();
            expect(line.indexOf('\n') < 0).assertTrue();
          }
        }
      }
    });

    it('lookupReturnsRegisteredTopicAndHandlesUnknownIds', 0, () => {
      expect(HelpCatalog.get('')).assertNull();
      expect(HelpCatalog.get('not_a_topic')).assertNull();
      expect(HelpCatalog.get('HOME_SPACE')).assertNull();
      expect(HelpCatalog.has('')).assertFalse();
      expect(HelpCatalog.has('not_a_topic')).assertFalse();
      expect(HelpCatalog.has('HOME_SPACE')).assertFalse();

      const topic: HelpTopic | null = HelpCatalog.get(HelpTopicIds.NFC_TAGGING);
      expect(topic !== null).assertTrue();
      if (topic !== null) {
        expect(topic.id).assertEqual(HelpTopicIds.NFC_TAGGING);
        expect(topic.title).assertEqual('NFC 与贴纸');
        expect(topic.sections.length >= 2).assertTrue();
      }
    });

    it('idsReturnsIndependentCopy', 0, () => {
      const first: Array<string> = HelpCatalog.ids();
      const second: Array<string> = HelpCatalog.ids();
      expect(first === second).assertFalse();
      first.push('temporary');
      expect(first.length).assertEqual(EXPECTED_TOPIC_COUNT + 1);
      expect(HelpCatalog.ids().length).assertEqual(EXPECTED_TOPIC_COUNT);
      expect(HelpCatalog.has('temporary')).assertFalse();
      expect(second.length).assertEqual(EXPECTED_TOPIC_COUNT);
    });

    it('migratedExplanationsAreConciselyCoveredByHelpTopics', 0, () => {
      const nfc: HelpTopic | null = HelpCatalog.get(HelpTopicIds.NFC_TAGGING);
      expect(nfc !== null).assertTrue();
      if (nfc !== null) {
        const text: string = topicText(nfc);
        // 标签选型、粘贴位置、绑定规则与二维码替代方案
        expect(text.indexOf('NTAG213') >= 0).assertTrue();
        expect(text.indexOf('NTAG215') >= 0).assertTrue();
        expect(text.indexOf('一处仅需一张贴纸') >= 0).assertTrue();
        expect(text.indexOf('二维码') >= 0).assertTrue();
        expect(text.indexOf('写入 / 管理 NFC') >= 0).assertTrue();
        expect(text.indexOf('模拟碰一碰') >= 0).assertTrue();
      }

      const backup: HelpTopic | null = HelpCatalog.get(HelpTopicIds.HOME_BACKUP);
      expect(backup !== null).assertTrue();
      if (backup !== null) {
        const text: string = topicText(backup);
        expect(text.indexOf('.sboxzip') >= 0).assertTrue();
        expect(text.indexOf('本机') >= 0).assertTrue();
        expect(text.indexOf('快照') >= 0).assertTrue();
        expect(text.includes('v3') && text.includes('v1/v2') && text.includes('凭证附件')).assertTrue();
        expect(text.indexOf('离线') >= 0).assertTrue();
      }

      const shortcuts: HelpTopic | null = HelpCatalog.get(HelpTopicIds.KEYBOARD_SHORTCUTS);
      expect(shortcuts !== null).assertTrue();
      if (shortcuts !== null) {
        const text: string = topicText(shortcuts);
        expect(text.indexOf('Ctrl+T') >= 0).assertTrue();
        expect(text.indexOf('Ctrl+J') >= 0).assertTrue();
        expect(text.indexOf('Ctrl+K') >= 0).assertTrue();
      }

      const voice: HelpTopic | null = HelpCatalog.get(HelpTopicIds.VOICE_COMMAND);
      expect(voice !== null).assertTrue();
      if (voice !== null) {
        const text: string = topicText(voice);
        expect(voice.title).assertEqual('语音管家');
        expect(text.indexOf('离线') >= 0).assertTrue();
        expect(text.indexOf('私密') >= 0).assertTrue();
        expect(text.indexOf('撤销') >= 0).assertTrue();
        expect(text.indexOf('麦克风') >= 0).assertTrue();
      }

      const sticker: HelpTopic | null = HelpCatalog.get(HelpTopicIds.ITEM_STICKER);
      expect(sticker !== null).assertTrue();
      if (sticker !== null) {
        const text: string = topicText(sticker);
        expect(text.indexOf('离线') >= 0).assertTrue();
        expect(text.indexOf('降级') >= 0).assertTrue();
      }

      const expiry: HelpTopic | null = HelpCatalog.get(HelpTopicIds.ITEM_EXPIRY);
      expect(expiry !== null).assertTrue();
      if (expiry !== null) {
        const text: string = topicText(expiry);
        expect(text.indexOf('OCR') >= 0).assertTrue();
        expect(text.indexOf('30 天') >= 0).assertTrue();
      }

      const homeExpiry: HelpTopic | null = HelpCatalog.get(HelpTopicIds.HOME_EXPIRY);
      expect(homeExpiry !== null).assertTrue();
      if (homeExpiry !== null) {
        const text: string = topicText(homeExpiry);
        expect(text.indexOf('桌面') >= 0).assertTrue();
        expect(text.indexOf('提醒天数') >= 0).assertTrue();
      }

      const sortMode: HelpTopic | null = HelpCatalog.get(HelpTopicIds.SORT_MODE);
      expect(sortMode !== null).assertTrue();
      if (sortMode !== null) {
        const text: string = topicText(sortMode);
        expect(text.indexOf('置顶') >= 0).assertTrue();
        expect(text.indexOf('取消') >= 0).assertTrue();
      }

      const deleted: HelpTopic | null = HelpCatalog.get(HelpTopicIds.RECENT_DELETED);
      expect(deleted !== null).assertTrue();
      if (deleted !== null) {
        const text: string = topicText(deleted);
        expect(text.indexOf('保留') >= 0).assertTrue();
        expect(text.indexOf('恢复') >= 0).assertTrue();
      }

      const space: HelpTopic | null = HelpCatalog.get(HelpTopicIds.HOME_SPACE);
      expect(space !== null).assertTrue();
      if (space !== null) {
        const text: string = topicText(space);
        expect(text.indexOf('暂无收纳盒') >= 0).assertTrue();
        expect(text.indexOf('折叠') >= 0).assertTrue();
      }
    });

    it('helpCopyMatchesActualFeaturesWithoutOverpromising', 0, () => {
      const nfc = HelpCatalog.get(HelpTopicIds.NFC_TAGGING);
      expect(nfc !== null).assertTrue();
      if (nfc !== null) {
        const text = topicText(nfc);
        expect(text.includes('A4')).assertTrue();
        expect(text.includes('40×30')).assertTrue();
        expect(text.includes('黑白高对比')).assertTrue();
        expect(text.includes('可视四图')).assertTrue();
        expect(text.includes('批量连写')).assertTrue();
        expect(text.includes('物理不可逆')).assertTrue();
        expect(text.includes('解绑也无法恢复可写')).assertTrue();
        expect(text.includes('系统打印取决于设备能力')).assertTrue();
        expect(/(所有|全部|任意|全款|任何).{0,8}热敏机.{0,8}直连|直连.{0,8}(所有|全部|任意|任何)热敏机/.test(text)).assertFalse();
      }

      // 搜索实际不按收纳盒编号匹配，而是按收纳盒名称 / 位置备注匹配
      const search: HelpTopic | null = HelpCatalog.get(HelpTopicIds.HOME_SEARCH);
      expect(search !== null).assertTrue();
      if (search !== null) {
        const text: string = topicText(search);
        expect(text.indexOf('编号') < 0).assertTrue();
        expect(text.indexOf('位置备注') >= 0).assertTrue();
        expect(text.includes('#标签')).assertTrue();
        expect(text.indexOf('聚焦') < 0).assertTrue();
      }

      // 区分物品设置、用户确认的日历导出与有条件送达的系统通知。
      const itemExpiry: HelpTopic | null = HelpCatalog.get(HelpTopicIds.ITEM_EXPIRY);
      expect(itemExpiry !== null).assertTrue();
      if (itemExpiry !== null) {
        const text: string = topicText(itemExpiry);
        expect(text.includes('自定义提前提醒天数')).assertTrue();
        expect(text.includes('1 至 365 天')).assertTrue();
        expect(text.includes('免日历权限')).assertTrue();
        expect(text.includes('添加到系统日历')).assertTrue();
        expect(text.includes('自动写入')).assertFalse();
      }
      const homeExpiry: HelpTopic | null = HelpCatalog.get(HelpTopicIds.HOME_EXPIRY);
      expect(homeExpiry !== null).assertTrue();
      if (homeExpiry !== null) {
        const text: string = topicText(homeExpiry);
        expect(text.includes('按分类设置默认')).assertTrue();
        expect(text.includes('离线到期通知默认关闭')).assertTrue();
        expect(text.includes('按日聚合')).assertTrue();
        expect(text.includes('最多滚动安排 24 个提醒日')).assertTrue();
        expect(text.includes('保证送达')).assertFalse();
      }
      const diagnostics = HelpCatalog.get(HelpTopicIds.ADVANCED_DIAGNOSTICS);
      expect(diagnostics !== null).assertTrue();
      if (diagnostics !== null) {
        const text = topicText(diagnostics);
        expect(text.includes('代理提醒')).assertTrue();
        expect(text.includes('由你确认保存')).assertTrue();
        expect(text.includes('最近提醒同步')).assertTrue();
      }

      // 贴纸工坊支持重切，自动抠图不可用时保留拍立得降级。
      const sticker: HelpTopic | null = HelpCatalog.get(HelpTopicIds.ITEM_STICKER);
      expect(sticker !== null).assertTrue();
      if (sticker !== null) {
        const text: string = topicText(sticker);
        expect(text.indexOf('拍立得') >= 0).assertTrue();
        expect(text.includes('手动裁剪重切') && text.includes('7 款离线模板') && text.includes('4 张')).assertTrue();
      }

      // 移动弹窗确认按钮实际文案为「移至「X」」/「移动到此」
      const move: HelpTopic | null = HelpCatalog.get(HelpTopicIds.MOVE_TARGET);
      expect(move !== null).assertTrue();
      if (move !== null) {
        const text: string = topicText(move);
        expect(text.indexOf('确认移动') < 0).assertTrue();
        expect(text.indexOf('移至') >= 0).assertTrue();
      }

      // 长按菜单：收纳处不含移动/NFC，收纳盒才含移动与 NFC
      const space: HelpTopic | null = HelpCatalog.get(HelpTopicIds.HOME_SPACE);
      expect(space !== null).assertTrue();
      if (space !== null) {
        const text: string = topicText(space);
        expect(text.indexOf('新建收纳盒、写入 NFC') < 0).assertTrue();
        expect(text.includes('实景地图') && text.includes('看位置')).assertTrue();
      }

      // 快捷键说明覆盖真实存在的 Ctrl+N / Ctrl+S，且不再声称 Ctrl+T 为「碰一碰 · 扫码」
      const shortcuts: HelpTopic | null = HelpCatalog.get(HelpTopicIds.KEYBOARD_SHORTCUTS);
      expect(shortcuts !== null).assertTrue();
      if (shortcuts !== null) {
        const text: string = topicText(shortcuts);
        expect(text.indexOf('Ctrl+N') >= 0).assertTrue();
        expect(text.indexOf('Ctrl+S') >= 0).assertTrue();
        expect(text.indexOf('Ctrl+1') >= 0).assertTrue();
      }
    });
  });
}
