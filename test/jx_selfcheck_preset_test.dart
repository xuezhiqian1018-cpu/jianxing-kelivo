import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/features/preset/models/preset_item.dart';

void main() {
  group('酒馆预设导入', () {
    test('每条 prompts[].enabled 优先，prompt_order 只负责排序', () {
      final content = jsonEncode({
        'name': '自检样本',
        'temperature': 0.8,
        'top_p': 0.9,
        'openai_max_tokens': 1024,
        'prompts': [
          {
            'identifier': 'a',
            'name': 'A 条目',
            'content': 'aaa',
            'enabled': false,
            'injection_position': 0,
          },
          {
            'identifier': 'b',
            'name': 'B 条目',
            'content': 'bbb',
            'enabled': true,
            'injection_position': 0,
          },
          {
            'identifier': 'c',
            'name': 'C 条目',
            'content': 'ccc',
            'injection_position': 0,
          },
        ],
        'prompt_order': [
          {'identifier': 'a', 'enabled': true},
          {'identifier': 'b', 'enabled': true},
        ],
      });

      final items = PresetItem.parseTavern(content, 'selfcheck');
      expect(items.length, 1);
      final item = items.first;
      expect(item.name, '自检样本');
      expect(item.temperature, closeTo(0.8, 1e-9));
      expect(item.topP, closeTo(0.9, 1e-9));
      expect(item.maxTokens, 1024);

      final byName = {for (final p in item.prompts) p.name: p};
      expect(byName['A 条目']?.enabled, isFalse);
      expect(byName['B 条目']?.enabled, isTrue);
      expect(byName['C 条目']?.enabled, isTrue);
    });

    test('空内容条目不炸、不丢字段', () {
      final content = jsonEncode({
        'name': '空样本',
        'prompts': [
          {'identifier': 'x', 'name': 'X', 'content': ''},
        ],
      });
      final items = PresetItem.parseTavern(content, 'selfcheck2');
      expect(items.length, 1);
      expect(items.first.prompts.length, 1);
      expect(items.first.prompts.first.content, '');
    });
  });
}
