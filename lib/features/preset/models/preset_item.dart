import 'dart:convert';

/// 简星：酒馆预设（可导入 JSON）。
class PresetItem {
  PresetItem({
    required this.id,
    required this.name,
    required this.systemPrompt,
    this.temperature,
    this.topP,
    this.rawJson = '',
  });

  final String id;
  final String name;
  final String systemPrompt;
  final double? temperature;
  final double? topP;
  final String rawJson;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'systemPrompt': systemPrompt,
    if (temperature != null) 'temperature': temperature,
    if (topP != null) 'topP': topP,
    'rawJson': rawJson,
  };

  factory PresetItem.fromJson(Map<String, dynamic> j) => PresetItem(
    id: (j['id'] ?? '').toString(),
    name: (j['name'] ?? '未命名预设').toString(),
    systemPrompt: (j['systemPrompt'] ?? '').toString(),
    temperature: j['temperature'] == null
        ? null
        : (j['temperature'] as num).toDouble(),
    topP: j['topP'] == null ? null : (j['topP'] as num).toDouble(),
    rawJson: (j['rawJson'] ?? '').toString(),
  );

  /// 解析酒馆预设 JSON。兼容两种常见形态：
  ///  1) 顶层 { temperature, top_p, prompts:[{role:'system', content:...}] }
  ///  2) {"name":..., "systemPrompt":...} 简化形态
  static List<PresetItem> parseTavern(String content, String idPrefix) {
    final decoded = jsonDecode(content);
    final List<dynamic> candidates = decoded is List
        ? decoded
        : <dynamic>[decoded];
    final out = <PresetItem>[];
    for (final c in candidates) {
      if (c is! Map) continue;
      final map = Map<String, dynamic>.from(c);
      String system = '';
      final prompts = map['prompts'];
      if (prompts is List) {
        for (final p in prompts) {
          if (p is Map && (p['role'] ?? '').toString() == 'system') {
            system = (p['content'] ?? '').toString();
            break;
          }
        }
      }
      if (system.isEmpty) {
        system = (map['systemPrompt'] ??
                map['system'] ??
                map['description'] ??
                '')
            .toString();
      }
      final name = (map['name'] ?? map['preset_name'] ?? '酒馆预设').toString();
      final temp = map['temperature'];
      final topP = map['top_p'] ?? map['topP'];
      out.add(PresetItem(
        id: '${idPrefix}_${DateTime.now().microsecondsSinceEpoch}_${out.length}',
        name: name,
        systemPrompt: system,
        temperature: temp == null ? null : (temp as num).toDouble(),
        topP: topP == null ? null : (topP as num).toDouble(),
        rawJson: content,
      ));
    }
    return out;
  }
}
