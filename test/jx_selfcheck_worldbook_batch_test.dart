import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/models/world_book.dart';

WorldBook _book() => const WorldBook(
      id: 'b1',
      name: '样本',
      entries: <WorldBookEntry>[
        WorldBookEntry(
          id: 'e1',
          name: '甲',
          position: WorldBookInjectionPosition.afterSystemPrompt,
          role: WorldBookInjectionRole.user,
          priority: 0,
        ),
        WorldBookEntry(
          id: 'e2',
          name: '乙',
          position: WorldBookInjectionPosition.topOfChat,
          role: WorldBookInjectionRole.assistant,
          priority: 100,
        ),
        WorldBookEntry(
          id: 'e3',
          name: '丙',
          position: WorldBookInjectionPosition.atDepth,
          role: WorldBookInjectionRole.user,
          priority: -10,
        ),
      ],
    );

void main() {
  group('世界书批量修改（注入位置/注入角色/优先级）', () {
    test('只改注入位置：其他字段不变，未选中的条目原样不动', () {
      final book = _book();
      final next = applyWorldBookBatchAttributes(
        book,
        {'e1', 'e3'},
        position: WorldBookInjectionPosition.beforeSystemPrompt,
      );
      expect(next.entries[0].position, WorldBookInjectionPosition.beforeSystemPrompt);
      expect(next.entries[0].role, WorldBookInjectionRole.user);
      expect(next.entries[0].priority, 0);
      expect(next.entries[2].position, WorldBookInjectionPosition.beforeSystemPrompt);
      expect(next.entries[2].priority, -10);
      // 未选中
      expect(identical(next.entries[1], book.entries[1]), isTrue);
    });

    test('只改注入角色', () {
      final next = applyWorldBookBatchAttributes(
        _book(),
        {'e1'},
        role: WorldBookInjectionRole.assistant,
      );
      expect(next.entries[0].role, WorldBookInjectionRole.assistant);
      expect(next.entries[0].position, WorldBookInjectionPosition.afterSystemPrompt);
      expect(next.entries[0].priority, 0);
    });

    test('只改优先级（最高 100）', () {
      final next = applyWorldBookBatchAttributes(
        _book(),
        {'e1', 'e2'},
        priority: WorldBookPriority.highest,
      );
      expect(next.entries[0].priority, 100);
      expect(next.entries[1].priority, 100);
      expect(next.entries[2].priority, -10);
    });

    test('三项同时改', () {
      final next = applyWorldBookBatchAttributes(
        _book(),
        {'e3'},
        position: WorldBookInjectionPosition.bottomOfChat,
        role: WorldBookInjectionRole.assistant,
        priority: WorldBookPriority.high,
      );
      expect(next.entries[2].position, WorldBookInjectionPosition.bottomOfChat);
      expect(next.entries[2].role, WorldBookInjectionRole.assistant);
      expect(next.entries[2].priority, 10);
    });

    test('没选任何条目 / 一项都没传 → 返回同一个对象', () {
      final book = _book();
      expect(identical(applyWorldBookBatchAttributes(book, {}), book), isTrue);
      expect(identical(applyWorldBookBatchAttributes(book, {'e1'}), book), isTrue);
    });

    test('要改成的值和原来完全一样 → 返回同一个对象', () {
      final book = _book();
      final next = applyWorldBookBatchAttributes(
        book,
        {'e1'},
        position: WorldBookInjectionPosition.afterSystemPrompt,
        role: WorldBookInjectionRole.user,
        priority: 0,
      );
      expect(identical(next, book), isTrue);
    });

    test('不存在的 id 被忽略', () {
      final book = _book();
      final next = applyWorldBookBatchAttributes(
        book,
        {'nope'},
        priority: 10,
      );
      expect(identical(next, book), isTrue);
    });
  });
}
