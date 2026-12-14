import 'package:flutter_test/flutter_test.dart';

/// 与 lib/features/home/controllers/chat_actions.dart 的
/// _settleWindowMemory 两段式分支保持同一规则：
/// - 有待更新标记：拿到档案就存草稿（清标记），拿不到就保留标记下轮再要
/// - 没有待更新但有草稿：能确认就写记忆，确认不了就丢掉草稿
enum Action { none, keepPending, storeDraft, writeMemory, discardDraft }

Action decide({
  required bool pending,
  required int cleanedLength,
  required bool hasDraft,
  required bool confirmed,
}) {
  if (pending) {
    return cleanedLength > 0 ? Action.storeDraft : Action.keepPending;
  }
  if (hasDraft) {
    return confirmed ? Action.writeMemory : Action.discardDraft;
  }
  return Action.none;
}

void main() {
  group('窗口记忆两段式状态机', () {
    test('待更新 + 拿到档案 → 存草稿', () {
      expect(
        decide(pending: true, cleanedLength: 800, hasDraft: false, confirmed: false),
        Action.storeDraft,
      );
    });

    test('待更新 + 模型没吐 → 保留标记，下轮再要', () {
      expect(
        decide(pending: true, cleanedLength: 0, hasDraft: false, confirmed: false),
        Action.keepPending,
      );
    });

    test('待更新 + 旧草稿同时存在 → 仍以本轮档案为先（存/保留），不误确认旧草稿', () {
      expect(
        decide(pending: true, cleanedLength: 800, hasDraft: true, confirmed: true),
        Action.storeDraft,
      );
      expect(
        decide(pending: true, cleanedLength: 0, hasDraft: true, confirmed: true),
        Action.keepPending,
      );
    });

    test('无待更新 + 草稿可确认 → 写入记忆', () {
      expect(
        decide(pending: false, cleanedLength: 0, hasDraft: true, confirmed: true),
        Action.writeMemory,
      );
    });

    test('无待更新 + 草稿确认不了（重滚/删了）→ 丢草稿等下轮重要', () {
      expect(
        decide(pending: false, cleanedLength: 0, hasDraft: true, confirmed: false),
        Action.discardDraft,
      );
    });

    test('什么都没有 → 不动', () {
      expect(
        decide(pending: false, cleanedLength: 0, hasDraft: false, confirmed: false),
        Action.none,
      );
    });
  });

  group('确认规则（消息 id 或正文前 12 字）', () {
    bool confirm({
      required String? draftId,
      required String? draftPrint,
      required List<({String id, String content})> history,
    }) {
      return history.any((m) {
        if (m.id == draftId) return true;
        if (draftPrint != null && draftPrint.length >= 12) {
          return m.content.trimLeft().startsWith(draftPrint.substring(0, 12));
        }
        return false;
      });
    }

    final history = [
      (id: 'm1', content: '他把伞往这边倾了倾，雨点砸在伞面上。'),
    ];

    test('id 相同即确认', () {
      expect(
        confirm(draftId: 'm1', draftPrint: null, history: history),
        isTrue,
      );
    });

    test('id 变了但正文开头一致 → 确认', () {
      expect(
        confirm(
          draftId: 'old-id',
          draftPrint: '他把伞往这边倾了倾，雨点砸在伞面上。',
          history: history,
        ),
        isTrue,
      );
    });

    test('id 变了且正文开头不同（重滚过别的）→ 不确认', () {
      expect(
        confirm(
          draftId: 'old-id',
          draftPrint: '她站在门口，风吹起衣角，没有回头。',
          history: history,
        ),
        isFalse,
      );
    });

    test('历史为空 → 不确认', () {
      expect(
        confirm(draftId: 'x', draftPrint: '一二三四五六七八九十十一十二', history: const []),
        isFalse,
      );
    });
  });
}
