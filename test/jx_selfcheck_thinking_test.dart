import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/features/chat/utils/thinking_tag_parser.dart';

void main() {
  group('思考链解析：反引号里的字面标签不当真', () {
    test('思考链里用反引号写 <thinking>...</thinking> 不会提前闭合真思考块', () {
      const input =
          '<thinking>\n'
          'Step 6：`<thinking>...</thinking>` 后紧接唯一一组 `<content>...</content>`\n'
          '</thinking>\n'
          '<content>\n正文一段。\n</content>';
      final r = ThinkingTagParser.parseWithRanges(input);
      expect(r.visibleContent.contains('正文一段。'), isTrue);
      expect(r.visibleContent.contains('</thinking>'), isFalse);
      expect(r.visibleContent.contains('<content>'), isFalse);
      expect(r.visibleContent.contains('后紧接唯一一组'), isFalse);
      expect(r.thinkingTexts.join(), contains('Step 6'));
    });

    test('正常输出：思考与正文分开，正文无裸标签', () {
      const input = '<thinking>想一想</thinking>\n<content>写完了</content>';
      final r = ThinkingTagParser.parseWithRanges(input);
      expect(r.thinkingTexts.join(), contains('想一想'));
      expect(r.visibleContent.contains('写完了'), isTrue);
      expect(r.visibleContent.contains('</thinking>'), isFalse);
    });

    test('漏写开标签只写闭合：闭合前当思考，标签不落正文', () {
      const input = 'Step 1 规划\n</thinking>\n<content>\n正文二。\n</content>';
      final r = ThinkingTagParser.parseWithRanges(input);
      expect(r.visibleContent.contains('正文二。'), isTrue);
      expect(r.visibleContent.contains('</thinking>'), isFalse);
      expect(r.thinkingTexts.join(), contains('Step 1'));
    });

    test('代码块里的字面标签保留在正文', () {
      const input = '<content>说明：`</thinking>` 是标签</content>';
      final r = ThinkingTagParser.parseWithRanges(input);
      expect(r.visibleContent.contains('`</thinking>`'), isTrue);
    });
  });
}
