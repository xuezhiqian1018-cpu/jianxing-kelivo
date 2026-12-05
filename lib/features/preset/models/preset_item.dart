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
    this.position = '按顺序',
    this.note = '',
  });

  final String identifier;
  final String name;
  final String content;
  final String role;
  final bool enabled;
  final bool systemPrompt;
  /// 简星 v1.19：注入位置二选一——「按顺序」或「历史深度」。默认按顺序。
  final String position;
  /// 简星 v1.19：板块备注。
  final String note;

  PresetPrompt copyWith({
    String? identifier,
    String? name,
    String? content,
    String? role,
    bool? enabled,
    bool? systemPrompt,
    String? position,
    String? note,
  }) => PresetPrompt(
    identifier: identifier ?? this.identifier,
    name: name ?? this.name,
    content: content ?? this.content,
    role: role ?? this.role,
    enabled: enabled ?? this.enabled,
    systemPrompt: systemPrompt ?? this.systemPrompt,
    position: position ?? this.position,
    note: note ?? this.note,
  );

  Map<String, dynamic> toJson() => {
    'identifier': identifier,
    'name': name,
    'content': content,
    'role': role,
    'enabled': enabled,
    'systemPrompt': systemPrompt,
    'position': position,
    'note': note,
  };

  factory PresetPrompt.fromJson(Map<String, dynamic> j) => PresetPrompt(
    identifier: (j['identifier'] ?? '').toString(),
    name: (j['name'] ?? j['identifier'] ?? '条目').toString(),
    content: (j['content'] ?? '').toString(),
    role: (j['role'] ?? 'system').toString(),
    enabled: j['enabled'] is bool ? j['enabled'] as bool : true,
    systemPrompt: j['systemPrompt'] is bool ? j['systemPrompt'] as bool : false,
    position: (j['position'] ?? '按顺序').toString(),
    note: (j['note'] ?? '').toString(),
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
    this.group = '',
  });

  final String id;
  final String name;
  /// 简星 v1.18.7：预设分组名，用于列表页分组折叠。空字符串 = 未分组。
  final String group;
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

  /// 简星 v1.19：真正参与注入的条目。
  /// - 分组标题（role=group）只是排版分隔，不进任何注入；
  /// - 位置为「历史深度」的条目排到「按顺序」条目之后——这是位置下拉的真实作用；
  /// - 默认全部「按顺序」时，顺序与旧版完全一致（不改用户已有预设的效果）。
  List<PresetPrompt> get _injectablePrompts {
    final usable = prompts
        .where(
          (p) =>
              p.enabled &&
              p.content.trim().isNotEmpty &&
              p.role != 'group',
        )
        .toList();
    final normal = usable.where((p) => p.position != '历史深度').toList();
    final deep = usable.where((p) => p.position == '历史深度').toList();
    return [...normal, ...deep];
  }

  /// 已启用条目的正文按顺序拼起来，作为本窗口指令 / 从预设载入的内容。
  String get combinedPrompt =>
      _injectablePrompts.map((p) => p.content.trim()).join('\n\n');

  /// 只取 system 角色的已启用条目，作为窗口 system 指令。
  /// user/assistant 板块由 [rolePreambleJson] 按角色单独注入，不进 system。
  String get systemCombinedPrompt => _injectablePrompts
      .where((p) => p.role == 'system')
      .map((p) => p.content.trim())
      .join('\n\n');

  /// 已启用的非 system 条目，序列化为按角色注入的帧数组。
  String get rolePreambleJson => jsonEncode(
        _injectablePrompts
            .where((p) => p.role != 'system')
            .map((p) => {
                  'role': p.role == 'assistant' ? 'assistant' : 'user',
                  'content': p.content.trim(),
                })
            .toList(),
      );

  int get enabledPromptCount => prompts.where((p) => p.enabled).length;
  int get paramCount => [
    temperature, topP, topK, repetitionPenalty, frequencyPenalty,
    presencePenalty, maxTokens, maxContext,
  ].where((v) => v != null).length;

  PresetItem copyWith({
    String? name,
    String? group,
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
    group: group ?? this.group,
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
    'group': group,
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
    final rawJson = (j['rawJson'] ?? '').toString();
    final name = (j['name'] ?? '未命名预设').toString();
    // 简星 v1.18.5：不再从 rawJson 底稿补回「文风设定 / 思维链规划」。
    // 小手机预设导入时 parseTavern 已把 proseCustom / thinkingCustom 提取成正常条目；
    // 这里再补一次，会让用户删掉的条目每次打开都复活、还默认启用、并和用户缝进
    // 别的条目里的同一段正文重复。底稿只作原始存档，不再参与条目重建。
    // 简星 v1.21.4：唯独采样参数例外——旧版导入时 snake_case 没读到、存成了空，
    // 从底稿按同名回填，让「之前就导入的预设」也能显示原本带的参数。
    final temperature = _num(j['temperature'] ?? j['temperature_v2']);
    final topP = _num(j['topP'] ?? j['top_p']);
    final topK = _num(j['topK'] ?? j['top_k']);
    final repetitionPenalty = _num(j['repetitionPenalty'] ?? j['repetition_penalty']);
    final frequencyPenalty = _num(j['frequencyPenalty'] ?? j['frequency_penalty']);
    final presencePenalty = _num(j['presencePenalty'] ?? j['presence_penalty']);
    final maxTokens = _int(j['maxTokens'] ?? j['openai_max_tokens'] ?? j['max_tokens']);
    final maxContext = _int(j['maxContext'] ?? j['openai_max_context']);
    // 只有一项参数都没存到时才回填，避免覆盖用户手动改过/清空过的值。
    final allEmpty = temperature == null &&
        topP == null &&
        topK == null &&
        repetitionPenalty == null &&
        frequencyPenalty == null &&
        presencePenalty == null &&
        maxTokens == null &&
        maxContext == null;
    final raw = allEmpty ? _paramsFromRaw(rawJson, name) : const <String, dynamic>{};
    return PresetItem(
      id: (j['id'] ?? '').toString(),
      name: name,
      group: (j['group'] ?? '').toString(),
      prompts: prompts,
      temperature: temperature ?? _num(raw['temperature']),
      topP: topP ?? _num(raw['topP']),
      topK: topK ?? _num(raw['topK']),
      repetitionPenalty: repetitionPenalty ?? _num(raw['repetitionPenalty']),
      frequencyPenalty: frequencyPenalty ?? _num(raw['frequencyPenalty']),
      presencePenalty: presencePenalty ?? _num(raw['presencePenalty']),
      maxTokens: maxTokens ?? _int(raw['maxTokens']),
      maxContext: maxContext ?? _int(raw['maxContext']),
      rawJson: rawJson,
    );
  }

  /// 简星：小手机预设里有些板块 type=marker、content 为空，
  /// 真正的正文藏在 proseCustom / thinkingCustom 字段里（文风、思维链）。
  /// 它们是有效指令，不能当空分隔标题丢掉。从原始 JSON 里提取成正常条目。
  static List<PresetPrompt> specialBlocksFromRaw(String rawJson) {
    final out = <PresetPrompt>[];
    if (rawJson.trim().isEmpty) return out;
    try {
      final decoded = jsonDecode(rawJson);
      final candidates = decoded is List ? decoded : <dynamic>[decoded];
      for (final c in candidates) {
        if (c is! Map) continue;
        final rawBlocks = c['blocks'];
        if (rawBlocks is! List) continue;
        for (final p in rawBlocks) {
          if (p is! Map) continue;
          final pm = Map<String, dynamic>.from(p);
          final prose = (pm['proseCustom'] ?? '').toString();
          final thinking = (pm['thinkingCustom'] ?? '').toString();
          final isProse = prose.trim().isNotEmpty;
          final isThinking = thinking.trim().isNotEmpty;
          if (!isProse && !isThinking) continue;
          final role = (pm['role'] ?? 'system').toString();
          out.add(PresetPrompt(
            identifier: isProse ? 'jianxing_prose_style' : 'jianxing_thinking_plan',
            name: isProse ? '文风设定' : '思维链规划',
            content: isProse ? prose : thinking,
            role: role,
            enabled: pm['enabled'] is bool ? pm['enabled'] as bool : true,
            systemPrompt: role == 'system',
          ));
        }
      }
    } catch (_) {}
    return out;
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

  /// 简星 v1.21.4：从 rawJson 原始导入底稿里找回采样参数。
  /// 旧版本导入时 snake_case 参数（top_p / top_k / repetition_penalty…）
  /// 不被识别，存进 SharedPreferences 的字段就是空的。这里复用 parseTavern
  /// 按同名预设重新解析，把参数补回来，让「之前就导入的预设」也能显示参数。
  static Map<String, dynamic> _paramsFromRaw(String rawJson, String name) {
    if (rawJson.trim().isEmpty) return const <String, dynamic>{};
    try {
      final items = parseTavern(rawJson, 'raw');
      PresetItem? target;
      for (final it in items) {
        if (it.name == name) {
          target = it;
          break;
        }
      }
      // 单个预设文件：用户可能改过名字，按唯一候选回填。
      target ??= items.length == 1 ? items.first : null;
      if (target == null) return const <String, dynamic>{};
      return {
        'temperature': target.temperature,
        'topP': target.topP,
        'topK': target.topK,
        'repetitionPenalty': target.repetitionPenalty,
        'frequencyPenalty': target.frequencyPenalty,
        'presencePenalty': target.presencePenalty,
        'maxTokens': target.maxTokens,
        'maxContext': target.maxContext,
      };
    } catch (_) {
      return const <String, dynamic>{};
    }
  }

  /// 解析糯叽机小手机预设（.nuopreset.json）。
  /// 结构：顶层 blocks[]（正文/开关/角色/名字）+ params{}（采样参数）。
  /// marker 类型的分隔板块没有正文，跳过；按原顺序保留其余板块。
  static List<PresetItem> parseTavern(String content, String idPrefix) {
    final decoded = jsonDecode(content);
    final List<dynamic> candidates = decoded is List ? decoded : <dynamic>[decoded];
    final out = <PresetItem>[];
    for (final c in candidates) {
      if (c is! Map) continue;
      final map = Map<String, dynamic>.from(c);
      final prompts = <PresetPrompt>[];

      // 小手机格式：blocks[] 定义，每个板块自带 enabled 与 role
      final rawBlocks = map['blocks'];
      if (rawBlocks is List) {
        var fallback = 0;
        for (final p in rawBlocks) {
          if (p is! Map) continue;
          final pm = Map<String, dynamic>.from(p);
          final identifier = (pm['id'] ?? pm['key'] ?? 'block_${fallback++}').toString();
          final text = (pm['content'] ?? '').toString();
          final role = (pm['role'] ?? 'system').toString();
          // marker 为分组分隔标题，本身没有正文；但小手机把「文风/思维链」
          // 的正文藏在 proseCustom / thinkingCustom 字段里，不能当空标题丢掉。
          final prose = (pm['proseCustom'] ?? '').toString();
          final thinking = (pm['thinkingCustom'] ?? '').toString();
          final specialText = prose.trim().isNotEmpty
              ? prose
              : (thinking.trim().isNotEmpty ? thinking : '');
          if (specialText.isNotEmpty) {
            prompts.add(PresetPrompt(
              identifier: prose.trim().isNotEmpty
                  ? 'jianxing_prose_style'
                  : 'jianxing_thinking_plan',
              name: prose.trim().isNotEmpty ? '文风设定' : '思维链规划',
              content: specialText,
              role: role,
              enabled: pm['enabled'] is bool ? pm['enabled'] as bool : true,
              systemPrompt: role == 'system',
            ));
            continue;
          }
          if (pm['type'] == 'marker' || text.trim().isEmpty) continue;
          prompts.add(PresetPrompt(
            identifier: identifier,
            name: (pm['name'] ?? identifier).toString(),
            content: text,
            role: role,
            enabled: pm['enabled'] is bool ? pm['enabled'] as bool : true,
            systemPrompt: role == 'system',
          ));
        }
      }

      // 简星自身格式：systemPrompt 单字段（保留兼容已存预设）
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

      // 参数：小手机放在 params{}，顶层也兼容。
      // 简星 v1.21.3 修复：酒馆预设的采样参数是顶层 snake_case
      // （top_p / top_k / repetition_penalty / frequency_penalty / presence_penalty），
      // 之前只认 camelCase 和 params{}，导致导入后全是默认值。
      final rawParams = map['params'];
      final params = rawParams is Map ? Map<String, dynamic>.from(rawParams) : <String, dynamic>{};
      double? paramNum(String camel, String snake) => _num(
            params[camel] ?? params[snake] ?? map[camel] ?? map[snake],
          );

      out.add(PresetItem(
        id: '${idPrefix}_${DateTime.now().microsecondsSinceEpoch}_${out.length}',
        name: (map['name'] ?? '预设').toString(),
        group: (map['group'] ?? map['category'] ?? map['folder'] ?? '').toString(),
        prompts: prompts,
        temperature: _num(map['temperature'] ?? map['temperature_v2']),
        topP: paramNum('topP', 'top_p'),
        topK: paramNum('topK', 'top_k'),
        repetitionPenalty: paramNum('repetitionPenalty', 'repetition_penalty'),
        frequencyPenalty: paramNum('frequencyPenalty', 'frequency_penalty'),
        presencePenalty: paramNum('presencePenalty', 'presence_penalty'),
        maxTokens: _int(map['maxTokens'] ?? map['openai_max_tokens'] ?? map['max_tokens']),
        maxContext: _int(map['maxContext'] ?? map['openai_max_context']),
        rawJson: content,
      ));
    }
    return out;
  }
}
