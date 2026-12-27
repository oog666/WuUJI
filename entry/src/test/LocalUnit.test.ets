import { describe, it, expect } from '@ohos/hypium';
import { RouteDispatcher } from '../main/ets/common/RouteDispatcher';
import { DateUtil } from '../main/ets/common/DateUtil';
import { IdUtil } from '../main/ets/common/IdUtil';
import { ExpiryLevel, RouteTarget, TagTargetType } from '../main/ets/common/Types';

export default function localUnitTest() {
  describe('wujiDomainLogicTest', () => {
    it('expiryDigestOpensTab', 0, () => {
      expect(RouteDispatcher.expiryBoxFromWant({ parameters: { 'targetTab': 1 } })).assertEqual('');
    });
    it('expiryItemOpensBox', 0, () => {
      expect(RouteDispatcher.expiryBoxFromWant({ parameters: { 'targetTab': 1, 'boxId': 'b1' } })).assertEqual('b1');
    });
    it('expiryUriKeepsTab', 0, () => {
      expect(RouteDispatcher.expiryBoxFromWant({
        uri: 'spotbox://open?boxId=b1', parameters: { 'targetTab': 1, 'boxId': 'b1' }
      })).assertEqual('b1');
    });
    it('spaceAndBoxUriRoundTrip', 0, () => {
      const spaceUri: string = RouteDispatcher.urlForSpace('space-wardrobe-01');
      expect(spaceUri).assertEqual('spotbox://open?spaceId=space-wardrobe-01');
      const spaceTarget: RouteTarget = RouteDispatcher.parseTargetFromUri(spaceUri);
      expect(spaceTarget.targetType).assertEqual(TagTargetType.SPACE);
      expect(spaceTarget.spaceId).assertEqual('space-wardrobe-01');
      expect(spaceTarget.boxId).assertEqual('');

      const boxUri: string = RouteDispatcher.urlForBox('box-med-01');
      expect(boxUri).assertEqual('spotbox://open?boxId=box-med-01');
      const boxTarget: RouteTarget = RouteDispatcher.parseTargetFromUri(boxUri);
      expect(boxTarget.targetType).assertEqual(TagTargetType.BOX);
      expect(boxTarget.boxId).assertEqual('box-med-01');
      expect(boxTarget.spaceId).assertEqual('');
    });

    it('targetUrlBuilderAndExtraQueryParams', 0, () => {
      const builtSpace: string = RouteDispatcher.urlForTarget(TagTargetType.SPACE, 'sp-2');
      expect(builtSpace).assertEqual('spotbox://open?spaceId=sp-2');
      const builtBox: string = RouteDispatcher.urlForTarget(TagTargetType.BOX, 'bx-9');
      expect(builtBox).assertEqual('spotbox://open?boxId=bx-9');

      const withQuery: RouteTarget = RouteDispatcher.parseTargetFromUri('spotbox://open?spaceId=sp-2&source=nfc');
      expect(withQuery.targetType).assertEqual(TagTargetType.SPACE);
      expect(withQuery.spaceId).assertEqual('sp-2');

      const invalidScheme: RouteTarget = RouteDispatcher.parseTargetFromUri('https://example.com?spaceId=sp-2');
      expect(invalidScheme.spaceId).assertEqual('');
      expect(invalidScheme.boxId).assertEqual('');

      const emptyTarget: RouteTarget = RouteDispatcher.parseTargetFromUri('');
      expect(emptyTarget.spaceId).assertEqual('');
      expect(emptyTarget.boxId).assertEqual('');
    });

    it('nfcUidHexFormattingAndExpiryLevels', 0, () => {
      const hex: string = IdUtil.bytesToHex([0x04, 0xA1, 0x0F, 0xFF]);
      expect(hex).assertEqual('04A10FFF');
      expect(IdUtil.shortCode('')).assertEqual('B-00');
      expect(IdUtil.shortCode('M-01')).assertEqual('M-01');

      const today: number = DateUtil.todayStart();
      expect(DateUtil.levelOf(0, 30)).assertEqual(ExpiryLevel.NONE);
      expect(DateUtil.levelOf(today - 2 * DateUtil.DAY_MS, 30)).assertEqual(ExpiryLevel.EXPIRED);
      expect(DateUtil.levelOf(today + 5 * DateUtil.DAY_MS, 30)).assertEqual(ExpiryLevel.SOON);
      expect(DateUtil.levelOf(today + 60 * DateUtil.DAY_MS, 30)).assertEqual(ExpiryLevel.SAFE);
      expect(DateUtil.daysText(today)).assertEqual('今天到期');
    });
  });
}
