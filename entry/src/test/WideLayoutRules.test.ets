import { describe, it, expect } from '@ohos/hypium';
import { BoxEntity, SpaceEntity } from '../main/ets/common/Types';
import { columnCount, encodeItemDrag, decodeItemDrag, canMoveDraggedItem } from '../main/ets/common/WideLayoutRules';

function box(id: string = 'b', parent: string = 's'): BoxEntity {
  return { id: id, spaceId: parent, name: '药箱', codeLabel: 'B-01', colorTag: '', locationNote: '书柜',
    nfcUid: '', nfcBoundAt: 0, sortOrder: 0, createdAt: 0, updatedAt: 0 };
}

function space(id: string = 's'): SpaceEntity {
  return { id: id, name: '卧室', iconKey: '', accentColor: '', nfcUid: '', nfcBoundAt: 0,
    sortOrder: 0, createdAt: 0, updatedAt: 0 };
}

export default function wideLayoutRulesTest() {
  describe('WideLayoutRules', () => {
    it('breakpoints', 0, () => {
      expect(columnCount(759.9)).assertEqual(1);
      expect(columnCount(760)).assertEqual(2);
      expect(columnCount(959.9)).assertEqual(2);
      expect(columnCount(960)).assertEqual(3);
      expect(columnCount(1440)).assertEqual(3);
    });
    it('roundTrip', 0, () => {
      const raw = encodeItemDrag('it-1', 'b_2');
      expect(raw).assertEqual('spotbox_drag_item:it-1:b_2');
      expect(decodeItemDrag(raw)?.itemId).assertEqual('it-1');
      expect(decodeItemDrag(raw)?.sourceBoxId).assertEqual('b_2');
    });
    it('rejectMalformed', 0, () => {
      for (const raw of ['', 'x:i:b', 'spotbox_drag_item::b', 'spotbox_drag_item:i:',
        'spotbox_drag_item:i:b:c', 'spotbox_drag_item:i:../b', 'spotbox_drag_item:i:b ']) {
        expect(decodeItemDrag(raw) === null).assertTrue();
      }
      expect(encodeItemDrag('i:', 'b')).assertEqual('');
      expect(encodeItemDrag('i', 'a'.repeat(129))).assertEqual('');
    });
    it('moveBetweenBoxesOnly', 0, () => {
      const boxes = [box(), box('t')];
      const raw = encodeItemDrag('i', 'b');
      expect(canMoveDraggedItem(raw, boxes[1], boxes, [space()])).assertTrue();
      expect(canMoveDraggedItem(raw, boxes[0], boxes, [space()])).assertFalse();
      expect(canMoveDraggedItem('bad', boxes[1], boxes, [space()])).assertFalse();
      expect(canMoveDraggedItem(raw, boxes[1], boxes, [])).assertFalse();
      expect(canMoveDraggedItem(raw, boxes[1], [boxes[1]], [space()])).assertFalse();
    });
    it('sourceAndDestinationLocks', 0, () => {
      const raw = encodeItemDrag('i', 'b');
      for (const index of [0, 1]) {
        const boxes = [box(), box('t', 'p')];
        const parents = [space(), space('p')];
        boxes[index].isLocked = 1;
        expect(canMoveDraggedItem(raw, boxes[1], boxes, parents)).assertFalse();
        boxes[index].isLocked = 0;
        parents[index].isLocked = 1;
        expect(canMoveDraggedItem(raw, boxes[1], boxes, parents)).assertFalse();
      }
    });
  });
}
