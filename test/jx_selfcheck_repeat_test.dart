import 'package:flutter_test/flutter_test.dart';

/// 与 lib/features/home/controllers/chat_actions.dart 的 _repeatPattern 保持同一规则。
final _repeatPattern = RegExp(r'([^\n]{4,40}?)\1{9,}$');

/// 返回是否判定为本轮复读（连续十次同一小句）。
bool repeatDetected(String tail) {
  if (tail.length < 60) return false;
  final m = _repeatPattern.firstMatch(tail.trimRight());
  if (m == null) return false;
  final unit = m.group(1) ?? '';
  // 全是同一个字的重复（哈哈哈哈…）属于正常情绪表达，不当作复读。
  if (unit.runes.toSet().length < 2) return false;
  return true;
}

void main() {
  group('复读判定', () {
    test('同一句连刷十次：触发', () {
      final tail = List.filled(10, "Let's hush.]?>?}] ").join();
      expect(repeatDetected(tail), isTrue);
    });

    test('只刷九次：不触发', () {
      final tail = List.filled(9, "Let's hush.]?>?}] ").join();
      expect(repeatDetected(tail), isFalse);
    });

    test('二十个「哈」不触发', () {
      expect(repeatDetected('哈哈哈哈哈哈哈哈哈哈哈哈哈哈哈哈哈哈哈哈'), isFalse);
    });

    test('正常长段正文不触发', () {
      const tail =
          '他把伞往我这边倾了倾，雨点砸在伞面上，声音很密。我说不用，他没松手，只是把步子放慢了一点，'
          '像是在等我跟上。街口那家店还亮着灯，玻璃上全是雾，隐约看得见里面有人在收拾桌子。';
      expect(repeatDetected(tail), isFalse);
    });

    test('表格行重复十次：触发', () {
      final tail = List.filled(10, '| 沈洁 | 16 | 高三 |\n').join();
      expect(repeatDetected(tail), isTrue);
    });
  });
}
