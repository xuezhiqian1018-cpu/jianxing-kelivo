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
    this.tailLocked = false,
    this.cannotDisable = false,
    this.markerKey = '',
    this.injectionDepth = 0,
    this.injectionMode = 'relative',
  });

  /// 注入时机选项。「对话末尾」作为独立消息压到聊天历史之后。
  static const String positionNormal = '按顺序';
  static const String positionDeep = '历史深度';
  static const String positionEnd = '对话末尾';
  static const List<String> positionOptions = <String>[
    positionNormal,
    positionDeep,
    positionEnd,
  ];

  final String identifier;
  final String name;
  final String content;
  final String role;
  final bool enabled;
  final bool systemPrompt;
  /// 简星 v1.19：注入位置。默认「按顺序」，兼容旧的「历史深度」，新增「对话末尾」。
  final String position;
  /// 简星 v1.19：板块备注。
  final String note;
  /// 简星 v1.22：尾部板块——位置锁定、仅开关、不可拖动。
  final bool tailLocked;
  /// 简星 v1.22：不可关（如「输出格式」）。
  final bool cannotDisable;
  /// 简星 v1.22：小手机 marker 的原始 key（如 context / thinking），导入保留。
  final String markerKey;
  /// 简星 v1.22：小手机 injection 原始字段，导入导出逐字段保留。
  final int injectionDepth;
  final String injectionMode;

  PresetPrompt copyWith({
    String? identifier,
    String? name,
    String? content,
    String? role,
    bool? enabled,
    bool? systemPrompt,
    String? position,
    String? note,
    bool? tailLocked,
    bool? cannotDisable,
    String? markerKey,
    int? injectionDepth,
    String? injectionMode,
  }) => PresetPrompt(
    identifier: identifier ?? this.identifier,
    name: name ?? this.name,
    content: content ?? this.content,
    role: role ?? this.role,
    enabled: enabled ?? this.enabled,
    systemPrompt: systemPrompt ?? this.systemPrompt,
    position: position ?? this.position,
    note: note ?? this.note,
    tailLocked: tailLocked ?? this.tailLocked,
    cannotDisable: cannotDisable ?? this.cannotDisable,
    markerKey: markerKey ?? this.markerKey,
    injectionDepth: injectionDepth ?? this.injectionDepth,
    injectionMode: injectionMode ?? this.injectionMode,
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
    'tailLocked': tailLocked,
    'cannotDisable': cannotDisable,
    'markerKey': markerKey,
    'injectionDepth': injectionDepth,
    'injectionMode': injectionMode,
  };

  factory PresetPrompt.fromJson(Map<String, dynamic> j) {
    final rawPosition = (j['position'] ?? '').toString();
    return PresetPrompt(
      identifier: (j['identifier'] ?? '').toString(),
      name: (j['name'] ?? j['identifier'] ?? '条目').toString(),
      content: (j['content'] ?? '').toString(),
      role: (j['role'] ?? 'system').toString(),
      enabled: j['enabled'] is bool ? j['enabled'] as bool : true,
      systemPrompt: j['systemPrompt'] is bool ? j['systemPrompt'] as bool : false,
      position: positionOptions.contains(rawPosition) ? rawPosition : positionNormal,
      note: (j['note'] ?? '').toString(),
      tailLocked: j['tailLocked'] is bool ? j['tailLocked'] as bool : false,
      cannotDisable: j['cannotDisable'] is bool ? j['cannotDisable'] as bool : false,
      markerKey: (j['markerKey'] ?? '').toString(),
      injectionDepth: j['injectionDepth'] is int ? j['injectionDepth'] as int : 0,
      injectionMode: (j['injectionMode'] ?? 'relative').toString(),
    );
  }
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

  /// 简星 v1.19：真正参与「开头 system / 历史前」注入的条目。
  /// - 分组标题（role=group）只是排版分隔，不进任何注入；
  /// - 位置为「历史深度」的条目排到「按顺序」条目之后——保持旧行为不变；
  /// - 简星 v1.22：「对话末尾」的条目走独立通道 [postHistoryJson]，不进这里，
  ///   避免同一段正文既在开头又在末尾出现两份；
  /// - 默认全部「按顺序」时，顺序与旧版完全一致（不改用户已有预设的效果）。
  List<PresetPrompt> get _injectablePrompts {
    final usable = prompts
        .where(
          (p) =>
              p.enabled &&
              p.content.trim().isNotEmpty &&
              p.role != 'group' &&
              p.position != PresetPrompt.positionEnd,
        )
        .toList();
    final normal =
        usable.where((p) => p.position != PresetPrompt.positionDeep).toList();
    final deep =
        usable.where((p) => p.position == PresetPrompt.positionDeep).toList();
    return [...normal, ...deep];
  }

  /// 简星 v1.22：位置为「对话末尾」的板块，序列化为按角色注入的帧数组，
  /// 由 message_builder 作为独立消息压到聊天历史之后（近因效应最高）。
  String get postHistoryJson => jsonEncode(
        prompts
            .where(
              (p) =>
                  p.enabled &&
                  p.content.trim().isNotEmpty &&
                  p.role != 'group' &&
                  p.position == PresetPrompt.positionEnd,
            )
            .map((p) => {
                  'role': p.role == 'assistant' ? 'assistant' : 'user',
                  'content': p.content.trim(),
                })
            .toList(),
      );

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

  /// 简星 v1.22：识别思维链板块。用 id/名字/key 里的通用关键词，不写死任何预设句子。
  static bool _looksLikeThinking(String identity) {
    final s = identity.toLowerCase();
    return s.contains('thinking') ||
        s.contains('思维链') ||
        s.contains('思考链');
  }

  /// 简星 v1.22：新建预设默认板块结构（照小手机预设编辑页，剔除简星没有功能的项目）。
  /// - 「对话上下文」是分隔条（role=group，不进注入）， Pos=对话末尾 的板块发到历史之后；
  /// - 尾部板块（世界书·低深度 / 输出格式 / 思维链）位置锁定、仅开关；
  /// - 输出格式不可关；文风、思维链可点进去改正文。
  static List<PresetPrompt> defaultNewPresetPrompts() {
    PresetPrompt block(
      String identifier,
      String name, {
      String content = '',
      String role = 'system',
      String position = PresetPrompt.positionNormal,
      bool enabled = true,
      bool tailLocked = false,
      bool cannotDisable = false,
      String markerKey = '',
      String note = '',
    }) =>
        PresetPrompt(
          identifier: identifier,
          name: name,
          content: content,
          role: role,
          enabled: enabled,
          systemPrompt: role == 'system',
          position: position,
          tailLocked: tailLocked,
          cannotDisable: cannotDisable,
          markerKey: markerKey,
          note: note,
        );

    return <PresetPrompt>[
      block('worldbookJailbreak', '世界书·越狱', markerKey: 'worldbookJailbreak', note: '最高优先的世界书词条'),
      block('worldbookHigh', '世界书·高深度', markerKey: 'worldbookHigh', note: '重要世界设定'),
      block('soul', '对话指令', markerKey: 'soul', note: '本窗口的对话指令'),
      block('prose', '文风', markerKey: 'prose', note: '写作风格与文笔（可点进去编辑）'),
      block('userProfile', '用户资料', markerKey: 'userProfile', note: '用户人设'),
      block('memoryLong', '窗口记忆', markerKey: 'memoryLong', note: '人物关系档案'),
      block('memoryRecap', '回忆', markerKey: 'memoryRecap', note: '最近上下文'),
      block('worldbookMedium', '世界书·中深度', markerKey: 'worldbookMedium', note: '背景世界设定'),
      block('currentPlot', '当前剧情', markerKey: 'currentPlot', note: '当前场景与进展'),
      // 对话上下文：分隔条，下面的板块作为独立消息发到历史之后。
      block('context', '对话上下文', role: 'group', markerKey: 'context', note: '历史消息插入点，排在下面的板块发到历史之后'),
      block('worldbookLow', '世界书·低深度', markerKey: 'worldbookLow', note: '次要背景', tailLocked: true),
      block('format', '输出格式', markerKey: 'format', note: '输出格式（不可关）', tailLocked: true, cannotDisable: true),
      block('thinking', '思维链', markerKey: 'thinking', note: '回复前的内心思考（可点进去编辑）', position: PresetPrompt.positionEnd, tailLocked: true),
    ];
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
          // 简星 v1.22：读取小手机注入时机原始字段，导入导出逐字段保留，不丢。
          final rawInjection = pm['injection'];
          final injMap = rawInjection is Map
              ? Map<String, dynamic>.from(rawInjection)
              : <String, dynamic>{};
          final injDepth = injMap['depth'] is int ? injMap['depth'] as int : 0;
          final injMode = (injMap['position'] ?? 'relative').toString();
          final markerKey = (pm['key'] ?? '').toString();
          if (specialText.isNotEmpty) {
            final isThinking = thinking.trim().isNotEmpty;
            prompts.add(PresetPrompt(
              identifier: prose.trim().isNotEmpty
                  ? 'jianxing_prose_style'
                  : 'jianxing_thinking_plan',
              name: prose.trim().isNotEmpty ? '文风设定' : '思维链规划',
              content: specialText,
              role: role,
              enabled: pm['enabled'] is bool ? pm['enabled'] as bool : true,
              systemPrompt: role == 'system',
              // 简星 v1.22：思维链是小手机的「尾部板块」，默认走对话末尾通道，
              // 让 Gemini 3.8f 这类遵从度低的模型也能读到格式指令（近因效应）。
              position: isThinking ? PresetPrompt.positionEnd : PresetPrompt.positionNormal,
              tailLocked: isThinking,
              markerKey: markerKey,
              injectionDepth: injDepth,
              injectionMode: injMode,
            ));
            continue;
          }
          if (pm['type'] == 'marker' || text.trim().isEmpty) continue;
          final blockName = (pm['name'] ?? identifier).toString();
          // 简星 v1.22：识别思维链/思考类板块（名字或 id/key 含 thinking / 思维 / 思考 / electric），
          // 默认走对话末尾，兼容 Gemini 3.8f 这类对开头指令遵从度低的模型。
          final isThinkingBlock = _looksLikeThinking(
            '$identifier $blockName $markerKey',
          ) || text.contains('<electric>') || text.contains('PLANNING_OPEN');
          prompts.add(PresetPrompt(
            identifier: identifier,
            name: blockName,
            content: text,
            role: role,
            enabled: pm['enabled'] is bool ? pm['enabled'] as bool : true,
            systemPrompt: role == 'system',
            position: isThinkingBlock
                ? PresetPrompt.positionEnd
                : PresetPrompt.positionNormal,
            tailLocked: isThinkingBlock,
            markerKey: markerKey,
            injectionDepth: injDepth,
            injectionMode: injMode,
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
