import 'dart:convert';

/// 简星 v9：酒馆预设完整结构。
/// 一个预设 = 采样参数 + 多条提示词条目（正文/角色/开关/顺序）。
class PresetPrompt {
  PresetPrompt({
    required this.identifier,
    required this.name,
    required this.content,
    this.role = 'system',
    this.enabled = true,
    this.systemPrompt = false,
  });

  final String identifier;
  final String name;
  final String content;
  final String role;
  final bool enabled;
  final bool systemPrompt;

  PresetPrompt copyWith({
    String? identifier,
    String? name,
    String? content,
    String? role,
    bool? enabled,
    bool? systemPrompt,
  }) => PresetPrompt(
    identifier: identifier ?? this.identifier,
    name: name ?? this.name,
    content: content ?? this.content,
    role: role ?? this.role,
    enabled: enabled ?? this.enabled,
    systemPrompt: systemPrompt ?? this.systemPrompt,
  );

  Map<String, dynamic> toJson() => {
    'identifier': identifier,
    'name': name,
    'content': content,
    'role': role,
    'enabled': enabled,
    'systemPrompt': systemPrompt,
  };

  factory PresetPrompt.fromJson(Map<String, dynamic> j) => PresetPrompt(
    identifier: (j['identifier'] ?? '').toString(),
    name: (j['name'] ?? j['identifier'] ?? '条目').toString(),
    content: (j['content'] ?? '').toString(),
    role: (j['role'] ?? 'system').toString(),
    enabled: j['enabled'] is bool ? j['enabled'] as bool : true,
    systemPrompt: j['systemPrompt'] is bool ? j['systemPrompt'] as bool : false,
  );
}

class PresetItem {
  PresetItem({
    required this.id,
    required this.name,
    required this.prompts,
    this.temperature,
    this.topP,
    this.topK,
    this.repetitionPenalty,
    this.frequencyPenalty,
    this.presencePenalty,
    this.maxTokens,
    this.maxContext,
    this.rawJson = '',
  });

  final String id;
  final String name;
  final List<PresetPrompt> prompts;
  final double? temperature;
  final double? topP;
  final double? topK;
  final double? repetitionPenalty;
  final double? frequencyPenalty;
  final double? presencePenalty;
  final int? maxTokens;
  final int? maxContext;
  final String rawJson;

  /// 已启用条目的正文按顺序拼起来，作为本窗口指令 / 从预设载入的内容。
  String get combinedPrompt => prompts
      .where((p) => p.enabled && p.content.trim().isNotEmpty)
      .map((p) => p.content.trim())
      .join('\n\n');

  int get enabledPromptCount => prompts.where((p) => p.enabled).length;
  int get paramCount => [
    temperature, topP, topK, repetitionPenalty, frequencyPenalty,
    presencePenalty, maxTokens, maxContext,
  ].where((v) => v != null).length;

  PresetItem copyWith({
    String? name,
    List<PresetPrompt>? prompts,
    double? temperature,
    double? topP,
    double? topK,
    double? repetitionPenalty,
    double? frequencyPenalty,
    double? presencePenalty,
    int? maxTokens,
    int? maxContext,
  }) => PresetItem(
    id: id,
    name: name ?? this.name,
    prompts: prompts ?? this.prompts,
    temperature: temperature ?? this.temperature,
    topP: topP ?? this.topP,
    topK: topK ?? this.topK,
    repetitionPenalty: repetitionPenalty ?? this.repetitionPenalty,
    frequencyPenalty: frequencyPenalty ?? this.frequencyPenalty,
    presencePenalty: presencePenalty ?? this.presencePenalty,
    maxTokens: maxTokens ?? this.maxTokens,
    maxContext: maxContext ?? this.maxContext,
    rawJson: rawJson,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'prompts': prompts.map((p) => p.toJson()).toList(),
    if (temperature != null) 'temperature': temperature,
    if (topP != null) 'topP': topP,
    if (topK != null) 'topK': topK,
    if (repetitionPenalty != null) 'repetitionPenalty': repetitionPenalty,
    if (frequencyPenalty != null) 'frequencyPenalty': frequencyPenalty,
    if (presencePenalty != null) 'presencePenalty': presencePenalty,
    if (maxTokens != null) 'maxTokens': maxTokens,
    if (maxContext != null) 'maxContext': maxContext,
    'rawJson': rawJson,
  };

  factory PresetItem.fromJson(Map<String, dynamic> j) {
    final rawPrompts = j['prompts'];
    final prompts = rawPrompts is List
        ? rawPrompts
            .whereType<Map>()
            .map((p) => PresetPrompt.fromJson(Map<String, dynamic>.from(p)))
            .toList()
        : <PresetPrompt>[];
    return PresetItem(
      id: (j['id'] ?? '').toString(),
      name: (j['name'] ?? '未命名预设').toString(),
      prompts: prompts,
      temperature: _num(j['temperature'] ?? j['temperature_v2']),
      topP: _num(j['topP'] ?? j['top_p']),
      topK: _num(j['topK'] ?? j['top_k']),
      repetitionPenalty: _num(j['repetitionPenalty'] ?? j['repetition_penalty']),
      frequencyPenalty: _num(j['frequencyPenalty'] ?? j['frequency_penalty']),
      presencePenalty: _num(j['presencePenalty'] ?? j['presence_penalty']),
      maxTokens: _int(j['maxTokens'] ?? j['openai_max_tokens'] ?? j['max_tokens']),
      maxContext: _int(j['maxContext'] ?? j['openai_max_context']),
      rawJson: (j['rawJson'] ?? '').toString(),
    );
  }

  static double? _num(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toDouble();
    if (v is String) return double.tryParse(v);
    return null;
  }

  static int? _int(dynamic v) {
    if (v == null) return null;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v);
    return null;
  }

  /// 解析酒馆（SillyTavern）导出的预设 JSON。
  /// 兼容：单个预设对象、预设数组，以及简星自身导出的格式。
  static List<PresetItem> parseTavern(String content, String idPrefix) {
    final decoded = jsonDecode(content);
    final List<dynamic> candidates = decoded is List ? decoded : <dynamic>[decoded];
    final out = <PresetItem>[];
    for (final c in candidates) {
      if (c is! Map) continue;
      final map = Map<String, dynamic>.from(c);
      final prompts = <PresetPrompt>[];

      // 酒馆原生：prompts[] 定义 + prompt_order[] 决定启用和顺序
      final rawPrompts = map['prompts'];
      if (rawPrompts is List) {
        final enabledById = <String, bool>{};
        final orderById = <String, int>{};
        final rawOrder = map['prompt_order'];
        if (rawOrder is List && rawOrder.isNotEmpty) {
          final first = rawOrder.first;
          if (first is Map) {
            final entries = first['order'];
            if (entries is List) {
              var index = 0;
              for (final e in entries) {
                if (e is! Map) continue;
                final id = (e['identifier'] ?? '').toString();
                if (id.isEmpty) continue;
                enabledById[id] = e['enabled'] is bool ? e['enabled'] as bool : true;
                orderById.putIfAbsent(id, () => index++);
              }
            }
          }
        }
        var fallback = 0;
        for (final p in rawPrompts) {
          if (p is! Map) continue;
          final pm = Map<String, dynamic>.from(p);
          final identifier = (pm['identifier'] ?? pm['name'] ?? 'prompt_${fallback++}').toString();
          // 酒馆每条提示词自己的 enabled 才是权威开关；
          // 部分预设 prompt_order 只列少数条目，不能覆盖其余条目的开关。
          final ownEnabled = pm['enabled'] is bool ? pm['enabled'] as bool : null;
          final enabled = ownEnabled ?? enabledById[identifier] ?? (pm['marker'] == true ? false : true);
          prompts.add(PresetPrompt(
            identifier: identifier,
            name: (pm['name'] ?? identifier).toString(),
            content: (pm['content'] ?? '').toString(),
            role: (pm['role'] ?? 'system').toString(),
            enabled: enabled,
            systemPrompt: pm['system_prompt'] is bool ? pm['system_prompt'] as bool : false,
          ));
        }
        // 排序：prompt_order 里有的按它排；没有的保持在 prompts 里的原始顺序。
        final originalIndex = <String, int>{};
        for (var i = 0; i < prompts.length; i++) {
          originalIndex.putIfAbsent(prompts[i].identifier, () => i);
        }
        prompts.sort((a, b) {
          final ai = orderById[a.identifier] ?? (1000 + (originalIndex[a.identifier] ?? 0));
          final bi = orderById[b.identifier] ?? (1000 + (originalIndex[b.identifier] ?? 0));
          return ai.compareTo(bi);
        });
      }

      // 简星自身格式：systemPrompt 单字段
      if (prompts.isEmpty && map['systemPrompt'] != null) {
        final system = map['systemPrompt'].toString();
        if (system.isNotEmpty) {
          prompts.add(PresetPrompt(
            identifier: 'main',
            name: '主提示词',
            content: system,
            role: 'system',
            enabled: true,
            systemPrompt: true,
          ));
        }
      }
      if (prompts.isEmpty) continue;

      out.add(PresetItem(
        id: '${idPrefix}_${DateTime.now().microsecondsSinceEpoch}_${out.length}',
        name: (map['name'] ?? map['preset_name'] ?? '酒馆预设').toString(),
        prompts: prompts,
        temperature: _num(map['temperature'] ?? map['temperature_v2']),
        topP: _num(map['top_p'] ?? map['topP']),
        topK: _num(map['top_k'] ?? map['topK']),
        repetitionPenalty: _num(map['repetition_penalty'] ?? map['repetitionPenalty']),
        frequencyPenalty: _num(map['frequency_penalty'] ?? map['frequencyPenalty']),
        presencePenalty: _num(map['presence_penalty'] ?? map['presencePenalty']),
        maxTokens: _int(map['openai_max_tokens'] ?? map['max_tokens'] ?? map['maxTokens']),
        maxContext: _int(map['openai_max_context'] ?? map['maxContext']),
        rawJson: content,
      ));
    }
    return out;
  }
}
