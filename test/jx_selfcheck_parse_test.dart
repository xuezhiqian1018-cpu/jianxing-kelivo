import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/models/conversation_prompt_settings.dart';

void main() {
  group('窗口记忆提取', () {
    test('思考链提及 + 正文后真档案：只取真档案', () {
      const raw =
          '<thinking>\n'
          'Step 6：在最末尾附上 <<JXMEM>> 档案\n'
          '</thinking>\n'
          '<content>\n正文A\n</content>\n'
          '<<JXMEM>>\n【人物与关系】\n沈洁\n【关键事实】\n1. 事实\n<</JXMEM>>';
      final got = ConversationPromptSettings.extractWindowMemory(raw);
      expect(got, isNotNull);
      expect(got!.contains('【人物与关系】'), isTrue);
      expect(got.contains('沈洁'), isTrue);
      expect(got.contains('正文A'), isFalse);
      expect(got.contains('Step 6'), isFalse);
    });

    test('只在思考链提及、正文后无真块：null', () {
      const raw =
          '<thinking>Step6：附上 <<JXMEM>> 档案</thinking>\n<content>正文</content>';
      expect(ConversationPromptSettings.extractWindowMemory(raw), isNull);
    });

    test('真块未闭合：null', () {
      const raw = '<content>正文</content>\n<<JXMEM>>\n【人物与关系】\nA';
      expect(ConversationPromptSettings.extractWindowMemory(raw), isNull);
    });
  });

  group('隐藏块剥离不吞正文', () {
    test('思考链提及 + 正文保留', () {
      const raw = '<thinking>要附上 <<JXMEM>> 档案</thinking>\n<content>正文B</content>';
      final out = ConversationPromptSettings.stripHiddenBlocks(raw);
      expect(out.contains('正文B'), isTrue);
    });

    test('正文后的完整档案被剥掉、正文保留', () {
      const raw =
          '<content>正文C</content>\n<<JXMEM>>\n【人物与关系】\nA\n<</JXMEM>>';
      final out = ConversationPromptSettings.stripHiddenBlocks(raw);
      expect(out.contains('正文C'), isTrue);
      expect(out.contains('【人物与关系】'), isFalse);
    });

    test('档案写在正文前且未闭合：正文不应被吞', () {
      const raw = '<<JXMEM>>\n【人物与关系】\nA\n<content>正文D</content>';
      final out = ConversationPromptSettings.stripHiddenBlocks(raw);
      expect(out.contains('正文D'), isTrue);
    });
  });
}
