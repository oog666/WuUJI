import { describe, it, expect } from '@ohos/hypium';
import {
  levenshteinDistance,
  normalizeVoiceText,
  scoreNameMatch,
  toNormalizedPinyin
} from '../main/ets/common/VoicePinyinRules';

export default function voicePinyinRulesTest() {
  describe('VoicePinyinRules', () => {
    it('normalizeVoiceTextCleansPunctuationAndCase', 0, () => {
      expect(normalizeVoiceText('  B-01，你好！ ')).assertEqual('b01你好');
      expect(normalizeVoiceText('ＡＢＣ－１２３。')).assertEqual('abc123');
      expect(normalizeVoiceText('（书房）：蓝盒子？')).assertEqual('书房蓝盒子');
      expect(normalizeVoiceText('')).assertEqual('');
    });

    it('toNormalizedPinyinHandlesFuzzyInitialsAndFinals', 0, () => {
      expect(toNormalizedPinyin('蓝盒')).assertEqual(toNormalizedPinyin('兰盒'));
      expect(toNormalizedPinyin('纸巾')).assertEqual(toNormalizedPinyin('子金'));
      expect(toNormalizedPinyin('充电')).assertEqual(toNormalizedPinyin('聪垫'));
      expect(toNormalizedPinyin('生活')).assertEqual(toNormalizedPinyin('僧火'));
      expect(toNormalizedPinyin('冰')).assertEqual('bin');
      expect(toNormalizedPinyin('灯')).assertEqual('den');
      expect(toNormalizedPinyin('箱')).assertEqual('xian');
      expect(toNormalizedPinyin('B-01')).assertEqual('b01');
    });

    it('levenshteinDistanceEdgeCases', 0, () => {
      expect(levenshteinDistance('', '')).assertEqual(0);
      expect(levenshteinDistance('', 'abc')).assertEqual(3);
      expect(levenshteinDistance('abc', '')).assertEqual(3);
      expect(levenshteinDistance('创可贴', '创可贴')).assertEqual(0);
      expect(levenshteinDistance('创口贴', '创可贴')).assertEqual(1);
      expect(levenshteinDistance('kitten', 'sitting')).assertEqual(3);
    });

    it('scoreNameMatchExactAndCodeLabel', 0, () => {
      expect(scoreNameMatch('布洛芬', '布洛芬')).assertEqual(100);
      expect(scoreNameMatch('B01', 'B-01')).assertEqual(100);
      expect(scoreNameMatch('a02', 'Ａ-０２')).assertEqual(100);
    });

    it('scoreNameMatchSubstringAndPrefix', 0, () => {
      expect(scoreNameMatch('蓝盒', '书房蓝盒子')).assertEqual(80);
      expect(scoreNameMatch('布洛芬胶囊', '布洛芬')).assertEqual(80);
      expect(scoreNameMatch('剪刀', '厨房剪刀')).assertEqual(80);
    });

    it('scoreNameMatchHomophoneAndFuzzyPinyin', 0, () => {
      expect(scoreNameMatch('不落分', '布洛芬')).assertEqual(70);
      expect(scoreNameMatch('兰盒', '蓝盒')).assertEqual(70);
      expect(scoreNameMatch('户照', '护照')).assertEqual(70);
      expect(scoreNameMatch('电吃', '电池')).assertEqual(70);
      expect(scoreNameMatch('钥箱', '药箱')).assertEqual(70);
      expect(scoreNameMatch('检刀', '剪刀')).assertEqual(70);
    });

    it('scoreNameMatchApproximateEditDistance', 0, () => {
      expect(scoreNameMatch('创口贴', '创可贴')).assertEqual(55);
      expect(scoreNameMatch('客厅药箱', '客厅药盒')).assertEqual(55);
    });

    it('scoreNameMatchRejectsUnrelatedOrEmpty', 0, () => {
      expect(scoreNameMatch('', '布洛芬')).assertEqual(0);
      expect(scoreNameMatch('布洛芬', '')).assertEqual(0);
      expect(scoreNameMatch('冰箱', '剪刀')).assertEqual(0);
      expect(scoreNameMatch('护照', '酸奶')).assertEqual(0);
    });
  });
}
