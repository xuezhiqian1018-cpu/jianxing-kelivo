import 'dart:convert';

/// 简星 v1.23：预设级正则规则（仅本预设生效）。
/// 字段照小手机 preset 的 regexRules[] 逐字段保留，导入导出不丢。
class PresetRegexRule {
  const PresetRegexRule({
    required this.id,
    required this.name,
    this.pattern = '',
    this.replacement = '',
    this.flags = '',
    this.enabled = true,
    this.applyOnDisplay = true,
    this.applyOnPrompt = true,
    this.role = 'ai',
    this.scene = 'all',
    this.order = 0,
  });

  final String id;
  final String name;
  final String pattern;
  final String replacement;
  final String flags;
  final bool enabled;
  final bool applyOnDisplay;
  final bool applyOnPrompt;
  final String role;
  final String scene;
  final int order;

  PresetRegexRule copyWith({
    String? id,
    String? name,
    String? pattern,
    String? replacement,
    String? flags,
    bool? enabled,
    bool? applyOnDisplay,
    bool? applyOnPrompt,
    String? role,
    String? scene,
    int? order,
  }) =>
      PresetRegexRule(
        id: id ?? this.id,
        name: name ?? this.name,
        pattern: pattern ?? this.pattern,
        replacement: replacement ?? this.replacement,
        flags: flags ?? this.flags,
        enabled: enabled ?? this.enabled,
        applyOnDisplay: applyOnDisplay ?? this.applyOnDisplay,
        applyOnPrompt: applyOnPrompt ?? this.applyOnPrompt,
        role: role ?? this.role,
        scene: scene ?? this.scene,
        order: order ?? this.order,
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'pattern': pattern,
    'replacement': replacement,
    'flags': flags,
    'enabled': enabled,
    'applyOnDisplay': applyOnDisplay,
    'applyOnPrompt': applyOnPrompt,
    'role': role,
    'scene': scene,
    'order': order,
  };

  factory PresetRegexRule.fromJson(Map<String, dynamic> j) => PresetRegexRule(
    id: (j['id'] ?? '').toString(),
    name: (j['name'] ?? '').toString(),
    pattern: (j['pattern'] ?? '').toString(),
    replacement: (j['replacement'] ?? '').toString(),
    flags: (j['flags'] ?? '').toString(),
    enabled: j['enabled'] is bool ? j['enabled'] as bool : true,
    applyOnDisplay: j['applyOnDisplay'] is bool ? j['applyOnDisplay'] as bool : true,
    applyOnPrompt: j['applyOnPrompt'] is bool ? j['applyOnPrompt'] as bool : true,
    role: (j['role'] ?? 'ai').toString(),
    scene: (j['scene'] ?? 'all').toString(),
    order: j['order'] is int ? j['order'] as int : 0,
  );
}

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
    this.thinkingMode = '跟随全局',
    this.thinkingCustom = '',
  });

  /// 简星 v1.23：思维链正文来源。「跟随全局」用预设自带正文，
  /// 「自定义」用下面 thinkingCustom 覆盖（点进思维链板块下挂的输入框）。
  static const String thinkingFollowGlobal = '跟随全局';
  static const String thinkingUseCustom = '自定义';
  static const List<String> thinkingModes = <String>[
    thinkingFollowGlobal,
    thinkingUseCustom,
  ];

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
  /// 简星 v1.23：思维链正文来源（跟随全局 / 自定义）。
  final String thinkingMode;
  /// 简星 v1.23：自定义思维链内容（非空且模式=自定义时覆盖预设正文）。
  final String thinkingCustom;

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
    String? thinkingMode,
    String? thinkingCustom,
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
    thinkingMode: thinkingMode ?? this.thinkingMode,
    thinkingCustom: thinkingCustom ?? this.thinkingCustom,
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
    'thinkingMode': thinkingMode,
    'thinkingCustom': thinkingCustom,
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
      thinkingMode: thinkingModes.contains((j['thinkingMode'] ?? '').toString())
          ? (j['thinkingMode'] as String)
          : thinkingFollowGlobal,
      thinkingCustom: (j['thinkingCustom'] ?? '').toString(),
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
    this.regexRules = const <PresetRegexRule>[],
    this.structUpgrade = 0,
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
  /// 简星 v1.23：预设级正则（仅本预设生效），导入导出逐字段保留。
  final List<PresetRegexRule> regexRules;
  /// 简星 v1.27：结构升级标记。0=旧预设（缺注入时机结构板块），1=已一次性补齐。
  /// 只补缺失的结构板块，绝不覆盖/复活用户删掉或改过的正文，升级一次即落盘。
  final int structUpgrade;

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
              effectiveContent(p).isNotEmpty &&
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
                  effectiveContent(p).isNotEmpty &&
                  p.role != 'group' &&
                  p.position == PresetPrompt.positionEnd,
            )
            .map((p) => {
                  'role': p.role == 'assistant' ? 'assistant' : 'user',
                  'content': effectiveContent(p),
                })
            .toList(),
      );

  /// 已启用条目的正文按顺序拼起来，作为本窗口指令 / 从预设载入的内容。
  String get combinedPrompt =>
      _injectablePrompts.map((p) => effectiveContent(p)).join('\n\n');

  /// 只取 system 角色的已启用条目，作为窗口 system 指令。
  /// user/assistant 板块由 [rolePreambleJson] 按角色单独注入，不进 system。
  String get systemCombinedPrompt => _injectablePrompts
      .where((p) => p.role == 'system')
      .map((p) => effectiveContent(p))
      .join('\n\n');

  /// 已启用的非 system 条目，序列化为按角色注入的帧数组。
  String get rolePreambleJson => jsonEncode(
        _injectablePrompts
            .where((p) => p.role != 'system')
            .map((p) => {
                  'role': p.role == 'assistant' ? 'assistant' : 'user',
                  'content': effectiveContent(p),
                })
            .toList(),
      );

  /// 简星 v1.23：思维链板块的「自定义思维链内容」非空时覆盖预设正文。
  /// 0631 输入框原文：「非空则覆盖上面预设」。其他板块原样返回。
  String effectiveContent(PresetPrompt p) {
    if (p.markerKey == 'thinking' && p.thinkingCustom.trim().isNotEmpty) {
      return p.thinkingCustom.trim();
    }
    return p.content.trim();
  }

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
    List<PresetRegexRule>? regexRules,
    int? structUpgrade,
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
    regexRules: regexRules ?? this.regexRules,
    structUpgrade: structUpgrade ?? this.structUpgrade,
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
    'regexRules': regexRules.map((r) => r.toJson()).toList(),
    'structUpgrade': structUpgrade,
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
    final rawRegex = j['regexRules'];
    final regexRules = rawRegex is List
        ? rawRegex
            .whereType<Map>()
            .map((r) => PresetRegexRule.fromJson(Map<String, dynamic>.from(r)))
            .toList()
        : <PresetRegexRule>[];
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
      regexRules: regexRules,
      structUpgrade: j['structUpgrade'] is int ? j['structUpgrade'] as int : 0,
    );
  }

  /// 简星 v1.27：旧预设一次性结构升级。
  /// 只补缺失的结构板块（插入点/尾部/锁/说明小字），绝不覆盖用户改过的正文、
  /// 开关、role，也不复活用户删掉的条目。升级后 structUpgrade=6，不再重跑。
  ///
  /// v1.27.7 关键改动：**不再按源文件重排**。前几版以源文件 blocks 顺序重建，
  /// 结果把用户自己拖好、缝好的位置全冲掉（她的原话：缝的板块没回原位）。
  /// 现在以用户当前列表顺序为准，只做「补缺 + 尾部归位 + 一次性位置修复」。
  static PresetItem upgradeStructure(PresetItem old) {
    if (old.structUpgrade >= 6) return old;
    final raw = old.rawJson.trim();
    if (raw.isEmpty) return old.copyWith(structUpgrade: 6);
    try {
      final fresh = parseTavern(raw, 'upg');
      PresetItem? ref;
      for (final it in fresh) {
        if (it.name == old.name) { ref = it; break; }
      }
      ref ??= fresh.length == 1 ? fresh.first : null;
      if (ref == null) return old.copyWith(structUpgrade: 6);

      // 1) 骨架＝用户当前的顺序，一个都不动。
      final merged = <PresetPrompt>[...old.prompts];
      final presentMarkers = <String>{
        for (final p in merged)
          if (p.markerKey.isNotEmpty) p.markerKey,
      };

      /// 在 merged 里找某条（结构板块按 markerKey、普通板块按 identifier）。
      int posOf(PresetPrompt p) => merged.indexWhere(
            (m) => p.markerKey.isNotEmpty
                ? m.markerKey == p.markerKey
                : m.identifier == p.identifier,
          );

      // 2) 只补缺失的结构板块：按它在源文件里的前后邻居，插到最近一条已存在条目旁边。
      for (var ri = 0; ri < ref.prompts.length; ri++) {
        final fp = ref.prompts[ri];
        if (fp.markerKey.isEmpty || !markerAnchors.containsKey(fp.markerKey)) {
          continue;
        }
        if (presentMarkers.contains(fp.markerKey)) continue;
        var at = -1;
        for (var k = ri - 1; k >= 0; k--) {
          final pos = posOf(ref.prompts[k]);
          if (pos >= 0) { at = pos + 1; break; }
        }
        if (at < 0) {
          for (var k = ri + 1; k < ref.prompts.length; k++) {
            final pos = posOf(ref.prompts[k]);
            if (pos >= 0) { at = pos; break; }
          }
        }
        if (at < 0) at = merged.length;
        merged.insert(at.clamp(0, merged.length), fp);
        presentMarkers.add(fp.markerKey);
      }

      // 3) 尾部板块（位置锁定，走对话末尾注入）归位到列表末尾，
      //    顺序固定：世界书·低深度 → 输出格式 → 思维链。
      List<PresetPrompt> tailOf(List<PresetPrompt> list) {
        const tailOrder = <String>['worldbookLow', 'format', 'thinking'];
        final t = list.where((p) => p.tailLocked).toList()
          ..sort((a, b) {
            final ia = tailOrder.indexOf(a.markerKey);
            final ib = tailOrder.indexOf(b.markerKey);
            return (ia < 0 ? 99 : ia).compareTo(ib < 0 ? 99 : ib);
          });
        return [...list.where((p) => !p.tailLocked), ...t];
      }

      var ordered = tailOf(merged);

      // 4) 一次性位置修复：早期版本把用户手工添加的板块追加到了「尾部板块」前面，
      //    原本的相邻关系已经被冲掉、无法从数据推断。这里按 2026-12-05 导出的
      //    「简星预设-1796459998606.json」里它们的真实相邻关系放回原位。
      //    只在名字与锚点都存在时生效，找不到就原样不动（绝不丢条目）。
      if (old.name.toLowerCase().startsWith('桃兔momoto')) {
        // 名字用「包含」匹配：她列表里的名字可能不带前缀 emoji。
        const hints = <List<String>>[
          ['人设为王', '本轮输入处理'],
          ['防白给', '人设为王'],
          ['通用文风', '末日废土'],
          ['多人和谐', '群像模式'],
          ['多人修罗', '多人和谐'],
        ];
        for (final h in hints) {
          final bi = ordered.indexWhere((p) => p.name.contains(h[0]));
          if (bi < 0) continue;
          final tailAt = ordered.indexWhere((p) => p.tailLocked);
          if (tailAt >= 0 && bi >= tailAt) continue; // 尾部区里的不动
          final item = ordered.removeAt(bi);
          final ai = ordered.indexWhere((p) => p.name.contains(h[1]));
          if (ai < 0) {
            ordered.insert(bi.clamp(0, ordered.length), item);
            continue;
          }
          ordered.insert(ai + 1, item);
        }
        ordered = tailOf(ordered);
      }

      // 5) 用户把思维链正文缝成了普通板块（如「思维链规划」）时，并回尾部思维链：
      //    思维链正文空则回填，正文完全一致的普通副本删除（只删完全一致的）。
      String noSpace(String s) => s.replaceAll(RegExp(r'\s+'), '');
      var refThinking = ref.prompts
          .where((p) => p.markerKey == 'thinking')
          .map((p) => p.content.trim())
          .firstWhere((c) => c.isNotEmpty, orElse: () => '');
      if (refThinking.isEmpty) {
        for (final p in ordered) {
          if (p.markerKey == 'thinking' || p.tailLocked) continue;
          if (p.name.contains('思维链') && p.name.contains('规划') &&
              p.content.trim().isNotEmpty) {
            refThinking = p.content.trim();
            break;
          }
        }
      }
      final thIdx = ordered.indexWhere((p) => p.markerKey == 'thinking');
      if (thIdx >= 0 && refThinking.isNotEmpty) {
        final wasEmpty = ordered[thIdx].content.trim().isEmpty;
        if (wasEmpty) {
          ordered[thIdx] = ordered[thIdx].copyWith(content: refThinking);
        }
        final norm = noSpace(refThinking);
        for (int i = ordered.length - 1; i >= 0; i--) {
          final p = ordered[i];
          if (p.markerKey == 'thinking' || p.tailLocked) continue;
          final dupName = p.name.contains('思维链') && p.name.contains('规划');
          if (noSpace(p.content) == norm || (wasEmpty && dupName)) {
            ordered.removeAt(i);
          }
        }
      }

      // 6) 补齐正文：结构板块正文空了、源文件有正文 → 回填（如文风/思维链）。
      for (var i = 0; i < ordered.length; i++) {
        final p = ordered[i];
        if (p.markerKey.isEmpty || p.content.trim().isNotEmpty) continue;
        final rp = ref.prompts.where((x) => x.markerKey == p.markerKey);
        if (rp.isEmpty) continue;
        final c = rp.first.content.trim();
        if (c.isNotEmpty) ordered[i] = p.copyWith(content: c);
      }

      // 7) 正则：旧预设若一条都没有，从底稿补；用户已建（含故意清空）则不动。
      final rules = old.regexRules.isEmpty ? ref.regexRules : old.regexRules;
      return old.copyWith(
        prompts: tailOf(ordered),
        regexRules: rules,
        structUpgrade: 6,
      );
    } catch (_) {
      return old.copyWith(structUpgrade: 6);
    }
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

  /// 简星 v1.23：小手机 marker 锚点 → 简星「自定义注入时机板块」的映射。
  /// 只保留简星有对应功能的锚点（L57277 确认清单）；简星没功能的（小号/桥接/
  /// 关系认知/心智模型/时间感知/日程/健康/功能标签等）一律不导入。
  /// 结构：(中文名, 锁无开关, 尾部板块, 对话上下文插入点)。
  static const Map<String, List<dynamic>> markerAnchors =
      <String, List<dynamic>>{
        'worldbookJailbreak': <dynamic>['世界书·越狱', true, false, false],
        'worldbookHigh': <dynamic>['世界书·高深度', true, false, false],
        'soul': <dynamic>['对话指令', true, false, false],
        'prose': <dynamic>['文风', true, false, false],
        'memoryLong': <dynamic>['窗口记忆', false, false, false],
        'memoryRecap': <dynamic>['回忆', false, false, false],
        'worldbookMedium': <dynamic>['世界书·中深度', false, false, false],
        'currentPlot': <dynamic>['当前剧情', false, false, false],
        'userProfile': <dynamic>['用户资料', false, false, false],
        'worldbookLow': <dynamic>['世界书·低深度', false, true, false],
        'format': <dynamic>['输出格式', true, true, false],
        'thinking': <dynamic>['思维链', false, true, false],
        'context': <dynamic>['对话上下文', false, false, true],
      };

  /// 简星 v1.23：尾部板块 marker（位置锁定、仅开关，不可拖动换序）。
  static const Set<String> tailMarkerKeys = <String>{
    'worldbookLow', 'format', 'thinking',
  };

  /// 简星 v1.24：0631 截图里每个结构板块下面的「说明小字」原文。
  /// 这是界面固定的板块说明（跟预设正文无关），导入预设时也要按 key 带上，
  /// 否则导入后卡片下面一片空白，跟截图不一致。用户明确要求「这个板块下面的小字也要」。
  static const Map<String, String> markerNotes = <String, String>{
    'worldbookJailbreak': '最高优先的世界书词条',
    'worldbookHigh': '重要世界设定',
    'soul': '角色的核心设定与台词范例',
    'prose': '叙事文风（可选内建文风或自定义；空＝沿用此时此刻的文风设定）',
    'userProfile': '你的个人资料与近期事实',
    'memoryLong': '长期记忆：重要事实与承诺',
    'memoryRecap': '近期对话总结 / 记忆管理器检索出的相关往事',
    'worldbookMedium': '背景世界设定',
    'currentPlot': '本段对话的情节摘要',
    'context': '历史消息插入点。排在它下面的板块会作为独立消息（可设 user/assistant/system）发到历史之后',
    'worldbookLow': '细节世界设定',
    'format': '[EXEC] 散文输出规则 / 字数 / [PROSE_FMT]（不可关）',
    'thinking': '回复前的内心思考',
  };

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
      // 0631 截图：前三条是「锁」（无开关、位置固定），文风带锁+可点进去编辑。
      block('worldbookJailbreak', '世界书·越狱', markerKey: 'worldbookJailbreak', note: '最高优先的世界书词条', cannotDisable: true),
      block('worldbookHigh', '世界书·高深度', markerKey: 'worldbookHigh', note: '重要世界设定', cannotDisable: true),
      block('soul', '对话指令', markerKey: 'soul', note: '角色的核心设定与台词范例', cannotDisable: true),
      block('prose', '文风', markerKey: 'prose', note: '叙事文风（可选内建文风或自定义；空＝沿用此时此刻的文风设定）', cannotDisable: true),
      // 0631 截图：这几条是「开关」（可开关、可拖动）。
      block('userProfile', '用户资料', markerKey: 'userProfile', note: '你的个人资料与近期事实'),
      block('memoryLong', '窗口记忆', markerKey: 'memoryLong', note: '长期记忆：重要事实与承诺'),
      block('memoryRecap', '回忆', markerKey: 'memoryRecap', note: '近期对话总结 / 记忆管理器检索出的相关往事'),
      block('worldbookMedium', '世界书·中深度', markerKey: 'worldbookMedium', note: '背景世界设定'),
      block('currentPlot', '当前剧情', markerKey: 'currentPlot', note: '本段对话的情节摘要'),
      // 对话上下文：独立插入点（role=group），下面的板块作为独立消息发到历史之后。
      block('context', '对话上下文', role: 'group', markerKey: 'context', note: '历史消息插入点。排在它下面的板块会作为独立消息（可设 user/assistant/system）发到历史之后'),
      // 0631「尾部板块（位置锁定，仅开关）」：世界书·低深度 / 输出格式 / 思维链。
      block('worldbookLow', '世界书·低深度', markerKey: 'worldbookLow', note: '细节世界设定', tailLocked: true),
      block('format', '输出格式', markerKey: 'format', note: '[EXEC] 散文输出规则 / 字数 / [PROSE_FMT]（不可关）', tailLocked: true, cannotDisable: true),
      block('thinking', '思维链', markerKey: 'thinking', note: '回复前的内心思考', position: PresetPrompt.positionEnd, tailLocked: true),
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
          final markerEnabled = pm['enabled'] is bool ? pm['enabled'] as bool : true;
          // 简星 v1.23：type=marker 是小手机的「自定义注入时机板块」锚点。
          // 保留清单里的 → 生成结构板块（按 key 映射中文名/锁/尾部/插入点），
          // 简星没功能的 → 剔除，绝不自动补预设里没有的板块。
          if (pm['type'] == 'marker') {
            final anchor = markerAnchors[markerKey];
            if (anchor == null) continue; // 剔除清单 / 不认识的锚点
            final structName = anchor[0] as String;
            final locked = anchor[1] as bool;
            final tail = anchor[2] as bool;
            final isInsertPoint = anchor[3] as bool;
            final structRole = isInsertPoint ? 'group' : role;
            // marker 正文藏在 proseCustom / thinkingCustom，合并进同一结构板块，
            // 不再单独生成「思维链规划 / 文风设定」重复板块。
            prompts.add(PresetPrompt(
              identifier: markerKey,
              name: structName,
              content: specialText.trim(),
              role: structRole,
              enabled: markerEnabled,
              systemPrompt: structRole == 'system',
              // 0631「对话上下文」插入点下面的尾部板块（世界书·低深度/输出格式/
              // 思维链）全部按「对话末尾」注入，作为独立消息压到历史之后，
              // 与截图小字「排在它下面的板块会作为独立消息发到历史之后」严格一致。
              // 插入点上面的板块保持「按顺序」，仍走前面的系统提示词。
              position: tail
                  ? PresetPrompt.positionEnd
                  : PresetPrompt.positionNormal,
              tailLocked: tail,
              cannotDisable: locked,
              markerKey: markerKey,
              // 0631 截图板块下面的说明小字：按 key 用界面固定原文，导入也带上。
              note: markerNotes[markerKey] ?? '',
              injectionDepth: injDepth,
              injectionMode: injMode,
            ));
            continue;
          }
          if (text.trim().isEmpty) continue;
          // 普通正文板块：按原样导入，不改 role、不乱加锁、不挪注入位置。
          // 「历史消息插入点」之后的板块走对话末尾，由 marker=context 在 UI 上
          // 让用户自己决定（导入时保持默认「按顺序」，不擅自搬动正文）。
          prompts.add(PresetPrompt(
            identifier: identifier,
            name: (pm['name'] ?? identifier).toString(),
            content: text,
            role: role,
            enabled: pm['enabled'] is bool ? pm['enabled'] as bool : true,
            systemPrompt: role == 'system',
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
      // 简星：酒馆（SillyTavern）预设格式——prompts[] 定义条目，
      // prompt_order[] 只负责顺序，启用状态一律以每条 prompts[].enabled 为准。
      final rawPrompts = map['prompts'];
      if (prompts.isEmpty && rawPrompts is List) {
        final order = <String>[];
        final rawOrder = map['prompt_order'];
        if (rawOrder is List) {
          for (final o in rawOrder) {
            if (o is Map) {
              final id = (o['identifier'] ?? '').toString();
              if (id.isNotEmpty) order.add(id);
            }
          }
        }
        final byId = <String, PresetPrompt>{};
        var seq = 0;
        for (final raw in rawPrompts) {
          if (raw is! Map) continue;
          final pm = Map<String, dynamic>.from(raw);
          final identifier =
              (pm['identifier'] ?? pm['id'] ?? 'prompt_${seq++}').toString();
          final isSystem = pm['system_prompt'] == true || pm['marker'] == true;
          final depth = pm['injection_depth'];
          byId[identifier] = PresetPrompt(
            identifier: identifier,
            name: (pm['name'] ?? identifier).toString(),
            content: (pm['content'] ?? '').toString(),
            role: (pm['role'] ?? 'system').toString(),
            enabled: pm['enabled'] is bool ? pm['enabled'] as bool : true,
            systemPrompt: isSystem,
            position: pm['injection_position'] == 1
                ? PresetPrompt.positionEnd
                : PresetPrompt.positionNormal,
            injectionDepth: depth is int ? depth : 0,
            injectionMode: (pm['injection_mode'] ?? 'relative').toString(),
          );
        }
        for (final id in order) {
          final item = byId.remove(id);
          if (item != null) prompts.add(item);
        }
        prompts.addAll(byId.values);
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

      // 简星 v1.23：预设级正则 regexRules[] 逐字段导入（仅本预设生效）。
      final rawRegexRules = map['regexRules'];
      final regexRules = rawRegexRules is List
          ? rawRegexRules
              .whereType<Map>()
              .map((r) => PresetRegexRule.fromJson(Map<String, dynamic>.from(r)))
              .toList()
          : <PresetRegexRule>[];
      out.add(PresetItem(
        id: '${idPrefix}_${DateTime.now().microsecondsSinceEpoch}_${out.length}',
        name: (map['name'] ?? '预设').toString(),
        group: (map['group'] ?? map['category'] ?? map['folder'] ?? '').toString(),
        prompts: prompts,
        regexRules: regexRules,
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
