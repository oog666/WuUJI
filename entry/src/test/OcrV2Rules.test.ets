import { describe, it, expect } from '@ohos/hypium';
import { analyzePackage, PackageLine } from '../main/ets/common/OcrV2Rules';
export default function runOcrV2Rules() {
  describe('OcrV2Rules', () => {
    it('monthEnd', 0, () => {
      for (const s of ['2028.02', '2028/02', '02/2028', '2028年02月', 'EXP 02/28']) {
        expect(analyzePackage(s).timestamp).assertEqual(new Date(2028, 1, 29).getTime());
      }
      expect(analyzePackage('EXP 08/2027').timestamp).assertEqual(new Date(2027, 7, 31).getTime());
    });
    it('labelPriorityAndInvalidDates', 0, () => {
      expect(analyzePackage('2027年02月').timestamp).assertEqual(new Date(2027, 1, 28).getTime());
      expect(analyzePackage('2027/04').timestamp).assertEqual(new Date(2027, 3, 30).getTime());
      expect(analyzePackage('EXP 20270229').timestamp).assertEqual(0);
      expect(analyzePackage('PRO 2026.01.01 保质期2年 2030/01').expirySource).assertEqual('mfg_plus_shelf');
      expect(analyzePackage('制 20260101 保质期365天').timestamp).assertEqual(new Date(2027, 0, 1).getTime());
      expect(analyzePackage('有效期至2027年02月28日 2030.05').timestamp).assertEqual(new Date(2027, 1, 28).getTime());
      expect(analyzePackage('2030.05 2029.12').timestamp).assertEqual(new Date(2030, 4, 31).getTime());
      expect(analyzePackage('18M').suggestedPaoMonths).assertEqual(18);
      expect(analyzePackage('MFG 2026.09.08').timestamp).assertEqual(0);
    });
    it('shelf', 0, () => {
      expect(analyzePackage('MFG 20260131 保质期 1个月').timestamp).assertEqual(new Date(2026, 1, 28).getTime());
      expect(analyzePackage('MFD 2026-01-01 Shelf life 2Y').timestamp).assertEqual(new Date(2028, 0, 1).getTime());
      expect(analyzePackage('生产日期 20260101 有效期 90D').timestamp).assertEqual(new Date(2026, 3, 1).getTime());
      expect(analyzePackage('MFG 20260101 保质期 18M EXP 08/27').expirySource).assertEqual('explicit');
    });
    it('paoUnits', 0, () => {
      expect(analyzePackage('500ml 100mg 20mm 保质期18M').suggestedPaoMonths).assertEqual(0);
      expect(analyzePackage('开封后 6个月').suggestedPaoMonths).assertEqual(6);
      expect(analyzePackage('PAO 12M').suggestedPaoMonths).assertEqual(12);
    });
    it('nameRank', 0, () => {
      const lines: PackageLine[] = ['清润', '洁面乳', '500ml', '批准文号', '洁面乳'].map((s: string, i: number): PackageLine =>
        ({ text: s, boxArea: 20, boxHeight: i }));
      expect(analyzePackage('', lines).candidateNames?.join()).assertEqual('洁面乳,清润');
    });
  });
}
