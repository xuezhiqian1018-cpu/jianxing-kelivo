import 'package:flutter_test/flutter_test.dart';

/// 与 lib/features/home/controllers/chat_actions.dart 的判定规则保持同一份。
final _repeatInline = RegExp(r'([^\n]{4,40})\1{9,}');
final _repeatLine = RegExp(r'([^\n]{4,40})\n(?:\1\n){9,}');

bool repeatDetected(String tail) {
  if (tail.length < 60) return false;
  for (final pattern in [_repeatInline, _repeatLine]) {
    for (final m in pattern.allMatches(tail)) {
      if (m.end < tail.length - 12) continue;
      final unit = m.group(1) ?? '';
      if (unit.runes.toSet().length < 2) continue;
      return true;
    }
  }
  return false;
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

    test('正文中段重复、结尾正常：不触发', () {
      final head = List.filled(10, "Let's hush.]?>?}] ").join();
      final tail =
          '$head后面剧情继续：他推门进来，把外套挂在椅背上，倒了一杯水，坐下来慢慢喝完。';
      expect(repeatDetected(tail), isFalse);
    });
  });
}
