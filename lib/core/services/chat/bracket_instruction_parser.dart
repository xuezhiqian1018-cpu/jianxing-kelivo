/// 简星：括号指令解析。
///
/// 用户在输入里写的括号内容不当作说出来的话：
///  - 【方括号】-> 用户设定补充，累加进当前窗口的 user 设定（持久，可看可改）
///  - （圆括号）-> 本轮剧情指令，只在本次生成注入，不显示、用完即清
///  - 兼容旧写法：圆括号里带「用户设定/机主设定」等字样，也当设定补充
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
  // 方括号【】与圆括号（）/() 都识别；两类括号都不嵌套。
  static final _bracket = RegExp(r'【([^【】]*)】|[（(]([^（()）]*)[）)]');

  static bool _isUserSetting(String text) {
    final t = text.toLowerCase();
    return t.contains('user设定') ||
        t.contains('用户设定') ||
        t.contains('user setting') ||
        t.contains('用户的设定') ||
        t.contains('机主设定');
  }

  static String _stripSettingLabel(String text) => text
      .replaceAll(
        RegExp(
          r'^(user设定|用户设定|用户的设定|机主设定|user\s*setting)\s*[:：]?\s*',
          caseSensitive: false,
        ),
        '',
      )
      .trim();

  /// enabled=false 时整段原样返回：括号不抽设定、不抽指令、不从正文删除。
  /// 用于会话第一条消息（开场设定）——那是正文的一部分，不是指令。
  static BracketSegment parse(String raw, {bool enabled = true}) {
    if (!enabled) {
      return BracketSegment(
        visibleText: raw.trim(),
        userSetting: '',
        instruction: '',
      );
    }
    final visible = StringBuffer();
    final settings = StringBuffer();
    final instructions = StringBuffer();
    int cursor = 0;
    for (final m in _bracket.allMatches(raw)) {
      visible.write(raw.substring(cursor, m.start));
      final square = m.group(1)?.trim() ?? '';
      final round = m.group(2)?.trim() ?? '';
      if (square.isNotEmpty) {
        // 【方括号】一律算用户设定补充
        if (settings.isNotEmpty) settings.writeln();
        settings.write(_stripSettingLabel(square));
      } else if (round.isNotEmpty) {
        if (_isUserSetting(round)) {
          // 兼容旧写法：圆括号带设定字样的仍当设定补充
          if (settings.isNotEmpty) settings.writeln();
          settings.write(_stripSettingLabel(round));
        } else {
          // 其它圆括号一律当本轮剧情指令
          if (instructions.isNotEmpty) instructions.writeln();
          instructions.write(round);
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

  /// 把新解析出的设定合并进已有设定：累加（新的接在旧的后面），相同则不重复。
  static String mergeUserSetting(String existing, String addition) {
    final add = addition.trim();
    if (add.isEmpty) return existing;
    final cur = existing.trim();
    if (cur.isEmpty) return add;
    if (cur.contains(add)) return existing;
    return '$cur\n$add';
  }
}
