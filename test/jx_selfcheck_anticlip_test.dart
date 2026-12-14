import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/models/conversation_prompt_settings.dart';

String strip(String s) => ConversationPromptSettings.stripHiddenBlocks(s);

const _body = '正文第一段，他推开门走进来。';
const _body2 = '正文第二段，屋里很安静。';
const _archiveHead = '【人物与关系】';

/// 抗截断模型常见输出：思考链 → <content>正文</content> → 档案块。
const _full = '<thinking>\n'
    'Step 1 现场\n'
    'Step 6 正文确认：在最末尾附上 <<JXMEM>> 档案并停笔\n'
    '</thinking>\n'
    '<content>\n'
    '$_body\n'
    '$_body2\n'
    '</content>\n'
    '<<JXMEM>>\n'
    '$_archiveHead\n'
    '沈洁：16 岁，高三。\n'
    '【关键事实】\n'
    '1. 昨晚试穿了礼服。\n'
    '<</JXMEM>>';

void main() {
  group('模拟抗截断模型完整输出', () {
    test('档案能提取，正文里不出现档案', () {
      final got = ConversationPromptSettings.extractWindowMemory(_full);
      expect(got, isNotNull);
      expect(got!.contains('沈洁：16 岁'), isTrue);
      expect(got.contains('Step 6'), isFalse);

      final out = strip(_full);
      expect(out.contains(_body), isTrue);
      expect(out.contains(_archiveHead), isFalse);
    });

    test('续写导致正文重复一段：正文保留，档案仍能提取', () {
      const rewritten = '<thinking>规划里提到 <<JXMEM>></thinking>\n'
          '<content>\n$_body\n</content>\n'
          '$_body\n$_body2\n'
          '<<JXMEM>>\n$_archiveHead\n沈洁\n<</JXMEM>>';
      final got = ConversationPromptSettings.extractWindowMemory(rewritten);
      expect(got, isNotNull);
      expect(got!.contains('沈洁'), isTrue);
      final out = strip(rewritten);
      expect(out.contains(_body2), isTrue);
      expect(out.contains(_archiveHead), isFalse);
    });

    test('截断后重发档案（两个开头、一个闭合）：不吞正文', () {
      const retried = '<content>\n$_body\n</content>\n'
          '<<JXMEM>>\n$_archiveHead\n沈洁（第一版\n'
          '<<JXMEM>>\n$_archiveHead\n沈洁\n【关键事实】\n1. 试穿\n<</JXMEM>>';
      final got = ConversationPromptSettings.extractWindowMemory(retried);
      // 旧实现取第一个开头到第一个闭合，会把第二段开头也包进档案；
      // 现在仍应返回非空且不包含正文。
      expect(got, isNotNull);
      expect(got!.contains('沈洁'), isTrue);
      expect(got.contains('正文第一段'), isFalse);
      final out = strip(retried);
      expect(out.contains(_body), isTrue);
      expect(out.contains(_archiveHead), isFalse);
    });

    test('思考链漏写结束标签，只靠 <content> 分界：仍能取到真档案', () {
      const noClose = '<thinking>\nStep 6 附上 <<JXMEM>> 档案\n'
          '<content>\n$_body\n</content>\n'
          '<<JXMEM>>\n$_archiveHead\n沈洁\n<</JXMEM>>';
      final got = ConversationPromptSettings.extractWindowMemory(noClose);
      expect(got, isNotNull);
      expect(got!.contains('沈洁'), isTrue);
      expect(got.contains('Step 6'), isFalse);
    });
  });

  group('模拟流式逐块到达（分块 1/2/3/7/13/31）', () {
    test('任何前缀都不泄漏档案，且出现过的正文不会消失', () {
      for (final chunk in [1, 2, 3, 7, 13, 31]) {
        var appeared = false;
        for (var i = 1; i <= _full.length; i += chunk) {
          final prefix = _full.substring(0, math.min(i, _full.length));
          final out = strip(prefix);
          expect(
            out.contains(_archiveHead),
            isFalse,
            reason: 'chunk=$chunk 第 $i 字泄漏了档案',
          );
          if (out.contains(_body)) appeared = true;
          if (appeared) {
            expect(
              out.contains(_body),
              isTrue,
              reason: 'chunk=$chunk 第 $i 字正文已出又消失',
            );
          }
        }
        final last = strip(_full);
        expect(last.contains(_body), isTrue, reason: 'chunk=$chunk 最终丢正文');
        expect(last.contains(_body2), isTrue, reason: 'chunk=$chunk 最终丢第二段');
        expect(last.contains(_archiveHead), isFalse, reason: 'chunk=$chunk 最终漏档案');
      }
    });

    test('正文以半截标记结尾时，标记被吞、其余文字保留', () {
      const cut = '<content>\n他看着窗外\n<</JX';
      final out = strip(cut);
      expect(out.contains('他看着窗外'), isTrue);
    });

    test('正文本身带 << 或 <content> 字样不误伤', () {
      const tricky = '<content>\n他写了 a << b 和 c > d，还有 <content> 这个词。\n</content>';
      final out = strip(tricky);
      expect(out.contains('a << b 和 c > d'), isTrue);
    });
  });
}
