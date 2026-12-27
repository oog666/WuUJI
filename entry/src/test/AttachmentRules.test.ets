import { describe, it, expect } from '@ohos/hypium';
import { AttachmentMeta } from '../main/ets/common/Types';
import { MAX_ATTACHMENT_BYTES, ATTACHMENT_KINDS, AttachmentChoice, remainingAttachmentQuota,
  normalizeAttachments, normalizeAttachmentKind, normalizeAttachmentCaption,
  decodeAttachmentsJson, encodeAttachmentsJson } from '../main/ets/common/AttachmentRules';

function attachment(id: string, path: string): AttachmentMeta {
  return { id: id, path: path, kind: 'manual', caption: '说明', createdAt: 1, width: 800, height: 400, sizeBytes: 1024 };
}

export default function attachmentRulesTest() {
  describe('AttachmentRules', () => {
    it('kindsAndCaptions', 0, () => {
      expect(ATTACHMENT_KINDS.map((c: AttachmentChoice) => c.label).join(',')).assertEqual('原图,说明书,发票,保修卡,其他');
      for (const choice of ATTACHMENT_KINDS) expect(normalizeAttachmentKind(choice.kind)).assertEqual(choice.kind);
      expect(normalizeAttachmentKind('bad')).assertEqual('other');
      expect(normalizeAttachmentCaption('  说明  ')).assertEqual('说明');
      expect(normalizeAttachmentCaption('图'.repeat(41)).length).assertEqual(40);
    });
    it('validUniqueFiles', 0, () => {
      const rows: AttachmentMeta[] = [attachment('a', 'maps/a.jpg'), attachment('b', 'attachments/../b.jpg'),
        attachment('c', 'attachments/c.jpeg'), attachment('c', 'attachments/d.jpg'),
        attachment('e', 'attachments/c.jpeg'), attachment('f', 'attachments/f.webp')];
      expect(normalizeAttachments(rows).length).assertEqual(2);
      expect(normalizeAttachments(rows)[1].id).assertEqual('f');
    });
    it('limitsAndQuota', 0, () => {
      const rows: AttachmentMeta[] = [];
      for (let i = 0; i < 6; i++) rows.push(attachment(String(i), 'attachments/' + i + '.jpg'));
      rows[0].sizeBytes = MAX_ATTACHMENT_BYTES + 1;
      rows[0].height = -1;
      rows[0].width = 2000;
      const list = normalizeAttachments(rows);
      expect(list.length).assertEqual(4);
      expect(list[0].sizeBytes).assertEqual(MAX_ATTACHMENT_BYTES);
      expect(list[0].width).assertEqual(1600);
      expect(list[0].height).assertEqual(0);
      expect(remainingAttachmentQuota(-1)).assertEqual(4);
      expect(remainingAttachmentQuota(3)).assertEqual(1);
      expect(remainingAttachmentQuota(7)).assertEqual(0);
    });
    it('jsonSafety', 0, () => {
      const rows = [attachment('a', 'attachments/abc.png')];
      expect(JSON.stringify(decodeAttachmentsJson(encodeAttachmentsJson(rows)))).assertEqual(JSON.stringify(rows));
      for (const s of ['', '{', '{}', 'null', '[null,3]']) expect(decodeAttachmentsJson(s).length).assertEqual(0);
    });
  });
}
