import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/models/conversation_prompt_settings.dart';

void main() {
  group('上一版窗口记忆注入块（真实请求每轮带上）', () {
    test('null / 空串 / 只有空白 → 不注入', () {
      expect(ConversationPromptSettings.buildWindowMemoryInjection(null), isNull);
      expect(ConversationPromptSettings.buildWindowMemoryInjection(''), isNull);
      expect(
        ConversationPromptSettings.buildWindowMemoryInjection('  \n\n \n'),
        isNull,
      );
    });

    test('正常摘要 → 头 + 内容 + 尾齐全', () {
      final got = ConversationPromptSettings.buildWindowMemoryInjection(
        '【人物与关系】\n沈洁：16岁，高三',
      );
      expect(got, isNotNull);
      expect(
        got!.startsWith(ConversationPromptSettings.windowMemoryPreviousHead),
        isTrue,
      );
      expect(got.endsWith(ConversationPromptSettings.windowMemoryPreviousTail),
          isTrue);
      expect(got.contains('沈洁：16岁，高三'), isTrue);
    });

    test('摘要里的空行被压掉：整块不含双换行，段落分类不会被拆散', () {
      final got = ConversationPromptSettings.buildWindowMemoryInjection(
        '【人物与关系】\n\n\n沈洁：16岁\n\n【关键事实】\n1. 试穿礼服',
      );
      expect(got, isNotNull);
      expect(got!.contains('\n\n'), isFalse);
      expect(got.split('\n\n').length, 1);
      expect(got.contains('沈洁：16岁'), isTrue);
      expect(got.contains('1. 试穿礼服'), isTrue);
    });

    test('只有换行的摘要不注入', () {
      expect(
        ConversationPromptSettings.buildWindowMemoryInjection('\n\n\n'),
        isNull,
      );
    });
  });
}
