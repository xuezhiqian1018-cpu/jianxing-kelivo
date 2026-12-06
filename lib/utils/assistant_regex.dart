import 'protected_text.dart';
import '../core/models/assistant.dart';
import '../core/models/assistant_regex.dart';

final Map<String, RegExp?> _compiledPatternCache = <String, RegExp?>{};
const int _maxCompiledPatternCacheSize = 256;

enum AssistantRegexTransformTarget {
  /// Persist-time transform. Changes stored content.
  persist,

  /// Visual-only transform. Only affects what is rendered.
  visual,

  /// Send-time transform. Only affects content sent to the model.
  send,
}

String applyAssistantRegexes(
  String input, {
  required Assistant? assistant,
  required AssistantRegexScope scope,
  required AssistantRegexTransformTarget target,
}) {
  if (input.isEmpty) return input;
  if (assistant == null) return input;
  if (assistant.regexRules.isEmpty) return input;

  var out = input;
  for (final (regex, replacement) in _activeRules(assistant, scope, target)) {
    out = out.replaceAllMapped(
      regex,
      (match) => _expandReplacement(replacement, match),
    );
  }
  return out;
}

ProtectedText applyAssistantRegexesProtected(
  ProtectedText input, {
  required Assistant? assistant,
  required AssistantRegexScope scope,
  required AssistantRegexTransformTarget target,
}) {
  if (input.text.isEmpty || assistant == null || assistant.regexRules.isEmpty) {
    return input;
  }
  var out = input;
  for (final (regex, replacement) in _activeRules(assistant, scope, target)) {
    out = out.replaceAllMapped(
      regex,
      (match) => _expandReplacement(replacement, match),
    );
  }
  return out;
}

Iterable<(RegExp, String)> _activeRules(
  Assistant assistant,
  AssistantRegexScope scope,
  AssistantRegexTransformTarget target,
) sync* {
  for (final rule in assistant.regexRules) {
    if (!rule.enabled) continue;
    if (!rule.scopes.contains(scope)) continue;
    if (rule.visualOnly) {
      if (target != AssistantRegexTransformTarget.visual) continue;
    } else if (rule.replaceOnly) {
      if (target != AssistantRegexTransformTarget.send) continue;
    } else {
      if (target != AssistantRegexTransformTarget.persist) continue;
    }
    final pattern = rule.pattern.trim();
    if (pattern.isEmpty) continue;
    if (!_compiledPatternCache.containsKey(pattern) &&
        _compiledPatternCache.length >= _maxCompiledPatternCacheSize) {
      _compiledPatternCache.clear();
    }
    final regex = _compiledPatternCache.putIfAbsent(pattern, () {
      try {
        return RegExp(pattern);
      } catch (_) {
        return null;
      }
    });
    if (regex == null) continue;
    yield (regex, rule.replacement);
  }
}

/// 简星 v1.24：酒馆预设级正则编译缓存（仅本预设生效，随发送链路应用）。
final Map<String, RegExp?> _presetPatternCache = <String, RegExp?>{};

/// 简星 v1.24：把酒馆格式预设正则作用于一段发给模型的文本。
/// [rules] 为 PresetRegexRule.toJson() 列表（来自会话 extras 里 presetJson 的 regexRules[]）。
/// [role] 为当前消息角色：'user' / 'assistant'。
/// 只处理 applyOnPrompt=true 且 role 匹配的规则
/// （ai/assistant→助手消息，user/human→用户消息，both/all→两者）。
/// pattern 兼容酒馆的 /正则/flags 包裹格式，也兼容裸正则 + flags 字段。
String applyPresetRegexes(
  String input, {
  required List<dynamic> rules,
  required String role,
}) {
  if (input.isEmpty || rules.isEmpty) return input;
  var out = input;
  for (final item in rules) {
    if (item is! Map) continue;
    final map = Map<String, dynamic>.from(item);
    if (map['enabled'] == false) continue;
    if (map['applyOnPrompt'] != true) continue;
    final ruleRole = (map['role'] ?? 'ai').toString().toLowerCase();
    final aiMatch = (ruleRole == 'ai' || ruleRole == 'assistant') &&
        role == 'assistant';
    final userMatch = (ruleRole == 'user' || ruleRole == 'human') &&
        role == 'user';
    final bothMatch = (ruleRole == 'both' || ruleRole == 'all') &&
        (role == 'assistant' || role == 'user');
    if (!aiMatch && !userMatch && !bothMatch) continue;
    final regex = _presetRuleToRegExp(map);
    if (regex == null) continue;
    final replacement = (map['replacement'] ?? '').toString();
    out = out.replaceAllMapped(regex, (m) => _expandReplacement(replacement, m));
  }
  return out;
}

/// 解析酒馆正则规则里的 pattern + flags → Dart RegExp。
RegExp? _presetRuleToRegExp(Map<String, dynamic> map) {
  var pattern = (map['pattern'] ?? '').toString();
  var flags = (map['flags'] ?? '').toString().toLowerCase();
  // 酒馆格式：/pattern/flags —— 取首尾斜杠之间的正文，斜杠后的字符作为 flags。
  if (pattern.startsWith('/')) {
    final lastSlash = pattern.lastIndexOf('/');
    if (lastSlash > 0) {
      final inlineFlags = pattern.substring(lastSlash + 1);
      if (inlineFlags.isNotEmpty) flags = inlineFlags.toLowerCase();
      pattern = pattern.substring(1, lastSlash);
    }
  }
  final body = pattern.trim();
  if (body.isEmpty) return null;
  // g=全局（replaceAllMapped 天然全局），i=忽略大小写，m=多行，s=点匹配换行。
  final caseSensitive = !flags.contains('i');
  final multiLine = flags.contains('m');
  final dotAll = flags.contains('s');
  final key = '$body|$caseSensitive|$multiLine|$dotAll';
  if (_presetPatternCache.containsKey(key)) return _presetPatternCache[key];
  if (_presetPatternCache.length >= _maxCompiledPatternCacheSize) {
    _presetPatternCache.clear();
  }
  RegExp? result;
  try {
    result = RegExp(
      body,
      caseSensitive: caseSensitive,
      multiLine: multiLine,
      dotAll: dotAll,
    );
  } catch (_) {
    result = null;
  }
  _presetPatternCache[key] = result;
  return result;
}

/// Expands replacement string with capture group references ($0, $1, $2, etc.)
String _expandReplacement(String replacement, Match match) {
  // Pattern to match $0, $1, $2, ... $99
  final refPattern = RegExp(r'\$(\d{1,2})');
  return replacement.replaceAllMapped(refPattern, (m) {
    final groupIndex = int.parse(m.group(1)!);
    if (groupIndex <= match.groupCount) {
      return match.group(groupIndex) ?? '';
    }
    // Return original reference if group doesn't exist
    return m.group(0)!;
  });
}
