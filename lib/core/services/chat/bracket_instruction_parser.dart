/// 简星：括号指令解析。
///
/// 用户在输入里用圆括号写的内容不当作说出来的话：
///  - 含「user设定」「用户设定」「user setting」的括号 -> 写入当前窗口的 user 设定（持久）
///  - 其它括号 -> 当作本轮底层指令，只在本次生成注入，不显示
class BracketSegment {
  const BracketSegment({
    required this.visibleText,
    required this.userSetting,
    required this.instruction,
  });
  final String visibleText;
  final String userSetting;
  final String instruction;
}

class BracketInstructionParser {
  static final _paren = RegExp(r'[（(]([^（()）]*)[）)]');

  static bool _isUserSetting(String text) {
    final t = text.toLowerCase();
    return t.contains('user设定') ||
        t.contains('用户设定') ||
        t.contains('user setting') ||
        t.contains('用户的设定') ||
        t.contains('机主设定');
  }

  static BracketSegment parse(String raw) {
    final visible = StringBuffer();
    final settings = StringBuffer();
    final instructions = StringBuffer();
    int cursor = 0;
    for (final m in _paren.allMatches(raw)) {
      visible.write(raw.substring(cursor, m.start));
      final inner = m.group(1)?.trim() ?? '';
      if (inner.isNotEmpty) {
        if (_isUserSetting(inner)) {
          var value = inner
              .replaceAll(RegExp(r'^(user设定|用户设定|用户的设定|机主设定|user\s*setting)\s*[:：]?\s*', caseSensitive: false), '')
              .trim();
          if (value.isNotEmpty) {
            if (settings.isNotEmpty) settings.writeln();
            settings.write(value);
          }
        } else {
          if (instructions.isNotEmpty) instructions.writeln();
          instructions.write(inner);
        }
      }
      cursor = m.end;
    }
    visible.write(raw.substring(cursor));
    var display = visible.toString().trim();
    // 折叠括号剥离后残留的连续空行
    display = display.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
    return BracketSegment(
      visibleText: display,
      userSetting: settings.toString().trim(),
      instruction: instructions.toString().trim(),
    );
  }

  /// 把新解析出的 user 设定合并进已有设定（相同的整段替换，不同则追加）。
  static String mergeUserSetting(String existing, String addition) {
    if (addition.isEmpty) return existing;
    if (existing.isEmpty) return addition;
    if (existing.contains(addition)) return existing;
    return '\n';
  }
}
