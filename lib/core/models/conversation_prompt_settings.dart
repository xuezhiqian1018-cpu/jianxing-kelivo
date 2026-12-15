import 'dart:convert';

import 'assistant.dart';

/// Prompt overrides owned by a conversation, persisted in its Drift extras.
/// 简星 v8：所有对话设置字段都存会话 extras，实现每个窗口独立生效。
class ConversationPromptSettings {
  static const systemPromptKey = 'prompt.system';
  static const instructionIdsKey = 'prompt.instructionIds';
  static const worldBookIdsKey = 'prompt.worldBookIds';
  static const userSettingKey = 'prompt.userSetting';

  /// 简星：历次括号指令的累积（只为让模型看到提过什么），仅供参考。
  static const bracketInstructionKey = 'prompt.bracketInstruction';

  /// 简星：本轮实际生效的括号指令。只认本轮写的，本轮没写就清空、不沿用。
  static const activeInstructionKey = 'prompt.activeInstruction';
  // 简星 v8：对话设置里的模型参数与背景，null = 跟随助手/全局，非 null = 本窗口覆盖
  static const temperatureKey = 'prompt.temperature';
  static const topPKey = 'prompt.topP';
  static const maxTokensKey = 'prompt.maxTokens';
  static const streamOutputKey = 'prompt.streamOutput';
  static const contextMessageSizeKey = 'prompt.contextMessageSize';
  static const backgroundImageKey = 'prompt.backgroundImage';
  static const backgroundOpacityKey = 'prompt.backgroundOpacity';

  /// 简星 v9：酒馆预设的 Top K / 三种惩罚，JSON 字符串，走请求体透传。
  static const samplerBodyKey = 'prompt.samplerBody';

  /// 简星：小手机预设里 user/assistant 角色的板块，JSON 数组字符串。
  /// 应用预设时单独存这里，注入时按角色插到历史消息之前。
  static const rolePreambleKey = 'prompt.rolePreamble';

  /// 简星 v1.22：预设里「对话末尾」位置的板块，JSON 数组字符串。
  /// 注入时作为独立消息压到聊天历史之后（近因效应最高）。
  static const presetPostHistoryKey = 'prompt.presetPostHistory';

  /// 简星：当前窗口应用的预设名称，只用于加号菜单「预设」行右侧显示。
  static const presetNameKey = 'prompt.presetName';

  /// 简星：预设的 system 正文，独立于「指令」框。应用预设不再占用指令框。
  static const presetSystemKey = 'prompt.presetSystem';

  /// 简星：当前窗口所用预设的完整快照，供「编辑本窗口预设」时载入副本。
  static const presetJsonKey = 'prompt.presetJson';

  /// 简星：本窗口是否应用了预设，驱动预设面板的勾选状态。
  static const presetAppliedKey = 'prompt.presetApplied';

  /// 简星：本窗口是否启用系统提示（指令/预设）。已改为默认开启、界面不再显示，
  /// 指令与预设恒生效。保留 key 仅为兼容旧数据，不影响行为。
  static const systemPromptEnabledKey = 'prompt.systemPromptEnabled';

  /// 简星 v1.5.1：本轮有新【】设定时写入的一次性隐藏标志，触发模型"整理重写设定"。
  /// 界面不可见、不进设置页、生成完成后清除。
  static const settingRewritePendingKey = 'prompt.settingRewritePending';

  /// 简星 v1.6.0：本轮新写的【】设定原文，作为"本轮必须遵守的指令"注入，用完即清。
  static const activeSettingKey = 'prompt.activeSetting';

  /// 模型把整理后的完整设定档案包在这对隐藏标记里返回，界面显示层会整段吞掉。
  /// 用类 XML 标记，模型输出准确率最高；正文几乎不可能误触发。
  static const settingRewriteBegin = '<<JXCFG>>';
  static const settingRewriteEnd = '<</JXCFG>>';

  /// 简星 v1.5.2：窗口记忆上次刷新时的消息数水位，用于每6轮捎带刷新。
  static const windowMemoryLastCountKey = 'jianxing.windowMemoryLastCount';

  /// 简星 v1.5.2：本轮需要捎带「窗口记忆概要」的一次性标志。
  static const windowMemoryPendingKey = 'jianxing.windowMemoryPending';

  /// 简星 v1.14：满6轮那轮模型吐的 JXMEM 档案先暂存到这里，不立刻写进窗口记忆。
  /// 等下一轮用户继续聊（上一轮被保留）才写入；若上一轮被重roll掉则作废。
  static const windowMemoryDraftKey = 'jianxing.windowMemoryDraft';

  /// 简星 v1.15：草稿对应的那条 assistant 消息 id，用来确认它是否仍在选中版本里
  /// （没被重roll）。落库正文会剥掉 JXMEM，所以靠消息 id 确认、档案全文存草稿。
  static const windowMemoryDraftMsgKey = 'jianxing.windowMemoryDraftMsg';

  /// 简星 v1.28：改回即时写入后，写入前的旧档案备份。若来源消息被重roll/编辑，
  /// 就按这份快照把窗口记忆退回上一版，避免脏档案留下。
  static const windowMemoryBackupSummaryKey =
      'jianxing.windowMemoryBackupSummary';
  static const windowMemoryBackupCountKey = 'jianxing.windowMemoryBackupCount';
  static const windowMemoryBackupMsgKey = 'jianxing.windowMemoryBackupMsg';

  /// 简星 v1.29：连续塌缩（新档案比上一版缩水太多）的重试计数，
  /// 连试两次仍塌缩就接受，避免每轮都重写。
  static const windowMemoryCollapseTriesKey =
      'jianxing.windowMemoryCollapseTries';

  /// 窗口记忆概要的隐藏标记，模型附在正文末尾，界面显示层整段吞掉。
  static const windowMemoryBegin = '<<JXMEM>>';
  static const windowMemoryEnd = '<</JXMEM>>';

  /// 简星 v1.9.0：原版自动摘要（喂「过往对话回忆」）独立存的字段，
  /// 与窗口记忆 conversation.summary 彻底分开，避免整段正文盖掉人物档案。
  static const recallSummaryExtrasKey = 'jianxing.recallSummary';

  /// 简星 v1.9.0：自动摘要自己的消息水位，不再共用窗口记忆的水位。
  static const recallLastCountExtrasKey = 'jianxing.recallLastCount';

  final String systemPrompt;

  /// 预设的 system 正文，独立于用户自己填的「指令」。
  final String presetSystem;

  /// 本窗口是否启用系统提示（指令/预设），默认开启、恒生效。
  final bool systemPromptEnabled;
  final List<String> instructionIds;
  final List<String> worldBookIds;
  final String userSetting;
  final String bracketInstruction;

  /// 本轮实际生效的括号指令（本轮没写则为空，不沿用上一轮）。
  final String activeInstruction;
  // null 表示不覆盖，使用助手/全局值
  final double? temperature;
  final double? topP;
  final int? maxTokens;
  final bool? streamOutput;
  final int? contextMessageSize;
  final String? backgroundImage;
  final double? backgroundOpacity;

  const ConversationPromptSettings({
    this.systemPrompt = '',
    this.presetSystem = '',
    this.systemPromptEnabled = true,
    this.instructionIds = const [],
    this.worldBookIds = const [],
    this.userSetting = '',
    this.bracketInstruction = '',
    this.activeInstruction = '',
    this.temperature,
    this.topP,
    this.maxTokens,
    this.streamOutput,
    this.contextMessageSize,
    this.backgroundImage,
    this.backgroundOpacity,
  });

  factory ConversationPromptSettings.fromExtras(Map<String, dynamic> extras) {
    List<String> ids(String key) {
      final raw = extras[key];
      return raw is List ? raw.whereType<String>().toSet().toList() : const [];
    }

    double? dbl(String key) {
      final v = extras[key];
      if (v is num) return v.toDouble();
      if (v is String) return double.tryParse(v);
      return null;
    }

    int? integer(String key) {
      final v = extras[key];
      if (v is num) return v.toInt();
      if (v is String) return int.tryParse(v);
      return null;
    }

    bool? boolean(String key) {
      final v = extras[key];
      if (v is bool) return v;
      if (v is String) {
        if (v == 'true') return true;
        if (v == 'false') return false;
      }
      return null;
    }

    return ConversationPromptSettings(
      systemPrompt: extras[systemPromptKey] is String
          ? extras[systemPromptKey] as String
          : '',
      presetSystem: extras[presetSystemKey] is String
          ? extras[presetSystemKey] as String
          : '',
      systemPromptEnabled: extras[systemPromptEnabledKey] != false,
      instructionIds: ids(instructionIdsKey),
      worldBookIds: ids(worldBookIdsKey),
      userSetting: _adaptUserSetting(
        extras[userSettingKey] is String
            ? extras[userSettingKey] as String
            : '',
      ),
      bracketInstruction: extras[bracketInstructionKey] is String
          ? extras[bracketInstructionKey] as String
          : '',
      activeInstruction: extras[activeInstructionKey] is String
          ? extras[activeInstructionKey] as String
          : '',
      temperature: dbl(temperatureKey),
      topP: dbl(topPKey),
      maxTokens: integer(maxTokensKey),
      streamOutput: boolean(streamOutputKey),
      contextMessageSize: integer(contextMessageSizeKey),
      backgroundImage:
          extras[backgroundImageKey] is String &&
              (extras[backgroundImageKey] as String).isNotEmpty
          ? extras[backgroundImageKey] as String
          : null,
      backgroundOpacity: dbl(backgroundOpacityKey),
    );
  }

  /// 简星：会话级开关。本窗口手动开启「启用本窗口系统提示」且填了指令，
  /// 才用本窗口的指令；否则回退到助手自带的系统提示。
  /// 预设的 system 正文走独立通道，追加在基础 system 之后，不占用指令框。
  String effectiveSystemPrompt(Assistant? assistant) {
    final base = systemPromptEnabled && systemPrompt.trim().isNotEmpty
        ? systemPrompt
        : assistant?.systemPrompt ?? '';
    final preset = presetSystem.trim();
    if (preset.isEmpty) return base;
    if (base.trim().isEmpty) return preset;
    return '$base\n\n$preset';
  }

  Map<String, dynamic> applyTo(Map<String, dynamic> extras) {
    final next = Map<String, dynamic>.from(extras);
    for (final key in [
      systemPromptKey,
      systemPromptEnabledKey,
      instructionIdsKey,
      worldBookIdsKey,
      userSettingKey,
      bracketInstructionKey,
      activeInstructionKey,
      temperatureKey,
      topPKey,
      maxTokensKey,
      streamOutputKey,
      contextMessageSizeKey,
      backgroundImageKey,
      backgroundOpacityKey,
      presetSystemKey,
      presetJsonKey,
      presetAppliedKey,
      presetNameKey,
      samplerBodyKey,
      presetPostHistoryKey,
    ]) {
      next.remove(key);
    }
    if (systemPrompt.isNotEmpty) next[systemPromptKey] = systemPrompt;
    if (systemPromptEnabled) next[systemPromptEnabledKey] = true;
    if (instructionIds.isNotEmpty) {
      next[instructionIdsKey] = List<String>.from(instructionIds);
    }
    if (worldBookIds.isNotEmpty) {
      next[worldBookIdsKey] = List<String>.from(worldBookIds);
    }
    if (userSetting.isNotEmpty) next[userSettingKey] = userSetting;
    if (bracketInstruction.isNotEmpty)
      next[bracketInstructionKey] = bracketInstruction;
    if (activeInstruction.isNotEmpty)
      next[activeInstructionKey] = activeInstruction;
    if (temperature != null) next[temperatureKey] = temperature;
    if (topP != null) next[topPKey] = topP;
    if (maxTokens != null) next[maxTokensKey] = maxTokens;
    if (streamOutput != null) next[streamOutputKey] = streamOutput;
    if (contextMessageSize != null)
      next[contextMessageSizeKey] = contextMessageSize;
    if (backgroundImage != null) next[backgroundImageKey] = backgroundImage;
    if (backgroundOpacity != null)
      next[backgroundOpacityKey] = backgroundOpacity;
    return next;
  }

  /// 简星：把【】里追加进来的口语设定句转成「字段：值」条目格式。
  /// 例：「我的身高是182cm」→「身高：182cm」。
  /// 已是条目格式或无明确「是/为」的行保持原样，幂等，不破坏手写的整段设定。
  static String _adaptUserSetting(String raw) {
    if (raw.trim().isEmpty) return raw;
    final lineRe = RegExp(r'^我的?(.{1,12}?)(?:是|为)(.+)$');
    final hasColon = RegExp(r'[：:]');
    return raw
        .split('\n')
        .map((line) {
          final t = line.trim();
          if (t.isEmpty || t.contains(hasColon)) return line;
          final m = lineRe.firstMatch(t);
          if (m == null) return line;
          final field = m.group(1)!.trim();
          final value = m.group(2)!.trim();
          if (field.isEmpty || value.isEmpty) return line;
          return '$field：$value';
        })
        .join('\n');
  }

  /// 从原始正文里提取被一对隐藏标记包住的内容。缺失/未闭合/空都返回 null。
  /// v1.18.4：开始/结束标记都跳过思考链内部的字面提及，
  /// 否则思考链里一句"更新 <<JXMEM>> 块"会被当成真档案开头，
  /// 导致窗口记忆提取为空或被正文污染。
  static String? _extractBetween(String raw, String begin, String end) {
    final start = _findHiddenBegin(raw, begin);
    if (start < 0) return null;
    final bodyStart = start + begin.length;
    final close = _findHiddenEnd(raw, end, bodyStart);
    if (close < 0) return null;
    final payload = raw.substring(bodyStart, close).trim();
    if (payload.isEmpty) return null;
    return payload;
  }

  /// 简星 v1.5.1：提取"整理后完整设定"。
  static String? extractSettingRewrite(String raw) =>
      _extractBetween(raw, settingRewriteBegin, settingRewriteEnd);

  /// 简星 v1.5.2：提取"窗口记忆概要"。
  /// v1.28.1：除了原来的两段式文本档案，也接受模型自创的 JSON 档案块
  /// （`{"version":1,"updates":[...]}` 那种）。不接受的话，模型一吐 JSON
  /// 这轮记忆就白写、水位还往前推，用户看到的就是"记忆不再更新"。
  static String? extractWindowMemory(String raw) {
    final strict = _extractBetween(raw, windowMemoryBegin, windowMemoryEnd);
    if (strict != null) return strict;
    return _extractJsonArchive(raw);
  }

  static const _archiveJsonKeys = <String>[
    'updates',
    'version',
    'characters',
    'relationships',
    'entries',
  ];

  /// 找 `<<JXMEM>>` 后面紧跟的那个 JSON 对象（允许中间有一句引导语）。
  /// 只跳过思考链里的字面提及；能不能用由 jsonDecode 说了算。
  static String? _extractJsonArchive(String raw) {
    var from = 0;
    while (true) {
      final at = _findRawBegin(raw, windowMemoryBegin, from);
      if (at < 0) return null;
      final bodyStart = at + windowMemoryBegin.length;
      final limit = bodyStart + 200 < raw.length
          ? bodyStart + 200
          : raw.length;
      final open = raw.indexOf('{', bodyStart);
      if (open >= 0 && open < limit) {
        final close = _matchBrace(raw, open);
        if (close > open) {
          final body = raw.substring(open, close + 1);
          try {
            final decoded = jsonDecode(body);
            if (decoded is Map &&
                decoded.keys.any(
                  (k) => _archiveJsonKeys.contains(k.toString()),
                )) {
              return body;
            }
          } catch (_) {}
        }
      }
      from = bodyStart;
    }
  }

  static int _findRawBegin(String text, String begin, int from) {
    var cursor = from;
    while (true) {
      final found = text.indexOf(begin, cursor);
      if (found < 0) return -1;
      if (!_insideThinkingAt(text, found, scanFrom: 0)) return found;
      cursor = found + begin.length;
    }
  }

  /// 从 `{` 开始做括号配对，跳过字符串里的花括号。
  static int _matchBrace(String text, int open) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = open; i < text.length; i++) {
      final c = text[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == r'\') {
          escaped = true;
        } else if (c == '"') {
          inString = false;
        }
        continue;
      }
      if (c == '"') {
        inString = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}') {
        depth--;
        if (depth == 0) return i;
        if (depth < 0) return -1;
      }
    }
    return -1;
  }

  /// 档案正文的固定小标题。只要标记后的内容里"出现"这些标题就认定为档案块，
  /// 才能把未闭合的整段藏掉；否则一律当剧情正文保留，绝不吞正文。
  /// 简星 v1.17.7：从 startsWith 收紧判断改为 contains——模型常在标记与标题
  /// 之间多写一句"好的，这是档案："，只认开头会让整份档案漏进正文，
  /// 违反"窗口记忆绝不能出现在正文"的硬要求。
  static const _archiveHeads = <String>['【人物与关系】', '【关键事实】', '【待整理素材】'];

  static bool _looksLikeArchiveBody(String rest) {
    for (final head in _archiveHeads) {
      if (rest.contains(head)) return true;
    }
    return false;
  }

  /// 简星 v1.21.8：候选 <<JXMEM>> 是否像一个真档案块的开头。
  ///
  /// 背景：v1.21.6 靠「标签分界」跳过思考/规划区里的字面 <<JXMEM>>，
  /// 但模型若连 </thinking> 都不写就失效——规划里的字面提及被当成真开头，
  /// _findHiddenEnd 一路找到文末真档案闭合，把整段正文吞掉。
  /// 唯一可靠的判据：真档案标记后面紧跟档案小标题（允许极短引导语）；
  /// 而规划区/正文里的字面提及后面是剧情文字，不会紧跟标题。
  ///
  /// v1.21.7 曾加「紧凑闭合块」兜底，压力测试（6000 例）发现它会在
  /// 「短正文 + 字面提及」时误判吞正文，故 v1.21.8 去掉该兜底，只留标题判据，
  /// 并且要求标题出现在下一个 <<JXMEM>> 之前——双保险。
  /// 只对 JXMEM 生效：JXCFG 设定块允许很长，保持原行为不误伤。
  static const _archiveProximity = 300;
  static bool _plausibleHiddenBegin(String text, int position, String begin) {
    if (begin != windowMemoryBegin) return true;
    final after = position + begin.length;
    final limit = after + _archiveProximity < text.length
        ? after + _archiveProximity
        : text.length;
    final seg = text.substring(after, limit);
    var headAt = -1;
    for (final head in _archiveHeads) {
      final at = seg.indexOf(head);
      if (at >= 0 && (headAt < 0 || at < headAt)) headAt = at;
    }
    if (headAt < 0) return false;
    final another = seg.indexOf(windowMemoryBegin);
    return another < 0 || headAt < another;
  }

  /// 把一对隐藏标记及其内容从"给用户看的正文"里剥掉，支持流式半到达。
  ///
  /// 简星 v1.17.6：未闭合标记不再一刀切砍到末尾。长预设 + 思考模型下，
  /// 模型常把 <<JXMEM>>/<<JXCFG>> 吐在正文开头或正文中途却漏写闭合标记；
  /// 旧逻辑 `if (close < 0) return substring(0, start)` 会把标记之后的全部
  /// 剧情正文一起吞掉，界面只剩思考链，用户被迫重 roll 白花钱。
  /// 现在只有"标记后明确是档案小标题"才隐藏整段（防档案泄漏到正文）；
  /// 其余情况只去掉标记本身，把后面的正文原样留下。
  /// 简星 v1.18.4：思考链里会字面提到 <<JXMEM>> 这个词（如"并更新 <<JXMEM>> 块"），
  /// 它不是真的隐藏块开始标记。旧逻辑 text.indexOf(begin) 命中这个伪标记，
  /// 再从它一路找闭合，把 <content> 里的真正文整段当隐藏块剥掉 → 正文瞬间消失、
  /// 界面跳回"正在写思考链"。这里找开始标记时跳过位于 <thinking>...</thinking>
  /// 内部的匹配，只认思考块之外的真标记。正文本身一字不改。
  static final _thinkOpenRe = RegExp(
    r'<(think|thinking|thought)>|<\|channel>thought',
    caseSensitive: false,
  );
  static final _thinkCloseRe = RegExp(
    r'</(think|thinking|thought)>|<\|channel>',
    caseSensitive: false,
  );
  static final _contentOpenRe = RegExp(
    r'<(content|response|final|output)>',
    caseSensitive: false,
  );

  /// 判断候选标记是否落在思考链内部。<content> 出现即代表思考链已结束，
  /// 即使模型漏写 </thinking> 也不把真正文里的标记误判成思考链。
  static bool _insideThinkingAt(
    String text,
    int position, {
    required int scanFrom,
  }) {
    var lastOpen = -1;
    for (final m in _thinkOpenRe.allMatches(text)) {
      if (m.start >= position) break;
      if (m.start < scanFrom) continue;
      lastOpen = m.start;
    }
    // 简星 v1.21.6：Gemini 系模型常只写 </thinking> 闭合、漏写 <thinking> 开头，
    // 并把 Step1~6 规划写在正文前，规划里字面提到 `<<JXMEM>>`（如"附上档案"）。
    // 旧逻辑 lastOpen<0 直接 return false，把这些规划里的伪标记当成真隐藏块开头，
    // _findHiddenEnd 一路找到文末真档案的闭合标记，把整段正文吞掉 → 正文瞬间消失、
    // 界面跳回"正在写思考链"。这里补判：若该标记位于任一思考块闭合标签之前，
    // 说明它还在思考/规划区，一律视为字面提及跳过；正文区的真标记不受影响。
    if (lastOpen < 0) {
      // 标记落在正文开始 <content> 或思考闭合 </thinking> 之前 → 仍在规划/思考区，
      // 是"附上 <<JXMEM>> 档案"这类字面提及，跳过。真档案标记在 </content> 之后，
      // 其前方不会再出现 contentOpen / thinkClose，因此不受影响。
      for (final m in _contentOpenRe.allMatches(text)) {
        if (m.start > position) return true;
      }
      for (final m in _thinkCloseRe.allMatches(text)) {
        if (m.start > position) return true;
      }
      return false;
    }
    var lastExit = -1;
    for (final m in _thinkCloseRe.allMatches(text)) {
      if (m.start >= position) break;
      if (m.start < scanFrom) continue;
      if (m.start > lastExit) lastExit = m.start;
    }
    for (final m in _contentOpenRe.allMatches(text)) {
      if (m.start >= position) break;
      if (m.start < scanFrom) continue;
      if (m.start > lastExit) lastExit = m.start;
    }
    return lastExit < lastOpen;
  }

  static int _findHiddenBegin(String text, String begin) {
    var from = 0;
    while (true) {
      final found = text.indexOf(begin, from);
      if (found < 0) return -1;
      if (!_insideThinkingAt(text, found, scanFrom: 0) &&
          _plausibleHiddenBegin(text, found, begin)) {
        return found;
      }
      from = found + begin.length;
    }
  }

  static int _findHiddenEnd(String text, String end, int from) {
    var cursor = from;
    while (true) {
      final found = text.indexOf(end, cursor);
      if (found < 0) return -1;
      if (!_insideThinkingAt(text, found, scanFrom: from)) return found;
      cursor = found + end.length;
    }
  }

  static String _stripBetween(String text, String begin, String end) {
    final start = _findHiddenBegin(text, begin);
    if (start >= 0) {
      final bodyStart = start + begin.length;
      final close = _findHiddenEnd(text, end, bodyStart);
      if (close >= 0) {
        final tail = text.substring(close + end.length);
        return text.substring(0, start) + tail;
      }
      // 未闭合：只有窗口记忆档案块才整段隐藏，其余保留正文。
      final rest = text.substring(bodyStart);
      final isArchive =
          begin == windowMemoryBegin && _looksLikeArchiveBody(rest);
      return isArchive
          ? text.substring(0, start)
          : text.substring(0, start) + rest;
    }
    // 流式闪烁保护：标记刚吐完、档案小标题还没到时（此时 _findHiddenBegin
    // 因「不像档案」返回 -1），藏掉末尾完整的或半个标记，等标题到了再一起剥。
    // v1.21.8：范围从 begin.length 起（原为 length-1），覆盖「完整标记已到、标题未到」这一帧。
    for (var len = begin.length; len >= 2; len--) {
      if (text.length >= len && text.endsWith(begin.substring(0, len))) {
        return text.substring(0, text.length - len);
      }
    }
    return text;
  }

  /// 简星 v1.28：模型偶尔把窗口记忆吐成 JSON 补丁
  /// （{"version":1,"updates":[{"op":"replace","path":"/characters/xxx/Summary",...}]}）。
  /// 这种块不符合两段式档案判据，旧逻辑既不提取也不隐藏，整段留在气泡里。
  /// 这里只做一件事：**消息开头或结尾**的「标记 + 合法 JSON + 记忆字段」整段藏掉；
  /// 正文中段一律不碰、也不写记忆。判据是 JSON 真能解析且含记忆字段，不靠"看着像"。
  static const _jsonMemoryKeys = <String>[
    'updates',
    'version',
    'characters',
    'relationships',
  ];

  static bool _looksLikeJsonMemoryPayload(String payload) {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map) {
        for (final key in _jsonMemoryKeys) {
          if (decoded.containsKey(key)) return true;
        }
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// 从 [from] 起最多看 120 字，找 JSON 对象的起始 `{`。
  /// 允许标记与 JSON 之间有一句很短的引导语（如"以下是档案："）。
  static int _findJsonObjectStart(String text, int from) {
    final limit = from + 120 < text.length ? from + 120 : text.length;
    final window = text.substring(from, limit);
    if (window.contains('```')) return -1;
    final at = window.indexOf('{');
    if (at < 0) return -1;
    return from + at;
  }

  /// 从 [start] 的 `{` 起做括号配对（跳过字符串与转义），返回闭合 `}` 的位置。
  static int _jsonObjectEnd(String text, int start) {
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < text.length; i++) {
      final ch = text.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5C) {
          escaped = true;
        } else if (ch == 0x22) {
          inString = false;
        }
        continue;
      }
      if (ch == 0x22) {
        inString = true;
      } else if (ch == 0x7B) {
        depth++;
      } else if (ch == 0x7D) {
        depth--;
        if (depth == 0) return i;
        if (depth < 0) return -1;
      }
    }
    return -1;
  }

  static String _stripOneJsonMemoryBlock(String text) {
    var searchFrom = 0;
    while (true) {
      final at = text.indexOf(windowMemoryBegin, searchFrom);
      if (at < 0) return text;
      final afterMark = at + windowMemoryBegin.length;
      final brace = _findJsonObjectStart(text, afterMark);
      if (brace < 0) {
        searchFrom = afterMark;
        continue;
      }
      final end = _jsonObjectEnd(text, brace);
      if (end < 0) {
        searchFrom = afterMark;
        continue;
      }
      final payload = text.substring(brace, end + 1);
      if (!_looksLikeJsonMemoryPayload(payload)) {
        searchFrom = afterMark;
        continue;
      }
      final head = text.substring(0, at).trim().isEmpty;
      final tailStart = end + 1;
      // JSON 后面若紧跟闭合标记（写对的 <</JXMEM>>，或写错的 <<JXMEM>>），一起吞掉。
      final restAfter = text.substring(tailStart);
      final trimmed = restAfter.trimLeft();
      var consumed = restAfter.length - trimmed.length;
      for (final mark in <String>[windowMemoryEnd, windowMemoryBegin]) {
        if (trimmed.startsWith(mark)) {
          consumed += mark.length;
          break;
        }
      }
      final isTail = text.substring(tailStart + consumed).trim().isEmpty;
      // 既不在开头也不在结尾 → 当成正文里的普通提及，原样保留。
      if (!head && !isTail) {
        searchFrom = afterMark;
        continue;
      }
      final before = text.substring(0, at);
      final after = text.substring(tailStart + consumed);
      if (head && isTail) return '';
      return head ? after.trimLeft() : before.trimRight();
    }
  }

  static String _stripJsonMemoryBlocks(String text) {
    var result = text;
    for (var i = 0; i < 4; i++) {
      final next = _stripOneJsonMemoryBlock(result);
      if (next == result) return next;
      result = next;
    }
    return result;
  }

  /// 简星 v1.5.2：一次性剥掉设定整理 + 窗口记忆两种隐藏标记。
  static String stripHiddenBlocks(String text) {
    var out = _stripJsonMemoryBlocks(text);
    out = _stripBetween(out, settingRewriteBegin, settingRewriteEnd);
    out = _stripBetween(out, windowMemoryBegin, windowMemoryEnd);
    return out;
  }

  /// 简星 v1.6.0：剥掉【】设定里的情绪发泄外壳，只留设定信息本身。
  /// 例如「我都说了我的性格是xx的你个傻逼」→「我的性格是xx」。
  /// 只剥明确的重复强调词和句尾辱骂词；设定信息一个字不改。
  /// 保护：若剥完只剩空串或以「是/为」结尾（说明辱骂词其实是设定宾语，如
  /// 「口头禅是你个傻逼」），则原句保留，不误伤真正的设定。
  static String cleanEmotionalSetting(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return s;
    final head = RegExp(
      r'^(?:我都说了|我都说过|我都讲过|我跟你说过|我说了多少遍|说了多少遍|讲了多少遍|记住了?|记好了?|听好了?|注意|妈的|他妈的|草|该死|靠|喂|哎|唉|哎呀)[，,。!！?？:：\s]*',
    );
    for (var i = 0; i < 4; i++) {
      final m = head.firstMatch(s);
      if (m == null) break;
      s = s.substring(m.end).trim();
    }
    final tail = RegExp(
      r'[，,。!！\s]*(?:你个傻逼|你这个傻逼|你个白痴|你这个白痴|傻逼|白痴|妈的|他妈的|草|该死|烦死了|气死我了|真的服了|无语)[，,。!！\s]*$',
    );
    final m = tail.firstMatch(s);
    if (m != null && m.start > 0) {
      final candidate = s.substring(0, m.start).trim();
      if (candidate.length >= 2 && !RegExp(r'[是为]$').hasMatch(candidate)) {
        // 剥掉辱骂词后，去掉句尾悬空的语气「的」（如「性格是xx的你个傻逼」→「性格是xx」）。
        s = candidate.replaceFirst(RegExp(r'的$'), '').trim();
        if (s.isEmpty) s = candidate;
      }
    }
    return s.isEmpty ? raw.trim() : s;
  }

  /// 简星 v1.6.0：本地设定整理。不靠模型吐标记，100% 当场生效、零花费。
  /// 规则：先剥情绪外壳 → 逐行字段化（复用 _adaptUserSetting）→ 按行去重。
  /// 保留全部设定原意，不新增、不删减、不合并语义；已带冒号的整段设定原样保留。
  static String normalizeUserSettingLocal(String raw) {
    if (raw.trim().isEmpty) return raw;
    final adapted = raw
        .split('\n')
        .map((line) {
          return _adaptUserSetting(cleanEmotionalSetting(line));
        })
        .join('\n');
    final seen = <String>{};
    final kept = <String>[];
    for (final line in adapted.split('\n')) {
      final key = line.trim();
      if (key.isEmpty) continue;
      if (seen.contains(key)) continue;
      seen.add(key);
      kept.add(line);
    }
    return kept.join('\n');
  }

  /// 简星 v1.7.0：本地窗口记忆兜底。本地做不了人物关系的智能整理，
  /// 只负责保守累积、绝不丢内容：上一版档案原样保留，新剧情作为「待整理素材」附在后面，
  /// 等后续模型守约吐 <<JXMEM>> 时再正式整理成档案。
  /// oldSummary = 上一版档案；newMaterial = 本轮正文 + 最近几条历史拼成的素材。
  static String localWindowSummary(String oldSummary, String newMaterial) {
    final old = cleanWindowMemory(oldSummary);
    // v1.17.2：按用户要求，旧档案原样保留，新素材原样附在后面等模型整理。
    // 不再压平空白、不再去 markdown 符号、不再截 400 字——不简化、不改变意思。
    final fresh = stripHiddenBlocks(newMaterial).trim();
    if (old.isEmpty) return fresh;
    if (fresh.isEmpty) return old;
    return '$old\n【待整理素材】\n$fresh';
  }

  /// 简星 v1.10.3：清洗被路径B（原版自动摘要）污染的旧窗口记忆。
  /// 污染形态：正文原文 + <<JXMEM>> 标记 + 档案 三段混在一起。
  /// v1.9 的旧实现逐行筛、只留标题行和「-」项目符号，把「沈星回：…」这种
  /// 不带横线的档案正文全洗掉了，几轮后档案只剩空标题甚至变空。
  /// v1.10.3 改成：有标记取标记内；无标记则从第一个档案标题起整段保留，
  /// 只丢标题之前那截正文——档案正文一个字不丢。
  static String cleanWindowMemory(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return '';
    // 1) 有完整标记：只取标记内的档案，正文连同标记一起丢掉。
    final marked = extractWindowMemory(s);
    if (marked != null && marked.trim().isNotEmpty) {
      return stripHiddenBlocks(marked).trim();
    }
    // 2) 无标记：先剥残留标记，再从第一个档案标题起整段保留。
    s = stripHiddenBlocks(s).trim();
    final archiveHead = RegExp(r'【(人物与关系|关键事实|待整理素材)】');
    final m = archiveHead.firstMatch(s);
    if (m != null) {
      // 丢掉标题之前的正文，保留标题及其后全部档案正文（含 "名字：..." 行）。
      final archive = s.substring(m.start).trim();
      // 只有标题、没有任何正文行 = 已被旧版洗空的空壳，视为空，让新素材重建。
      final bodyLines = archive
          .split('\n')
          .map((l) => l.trim())
          .where((l) => l.isNotEmpty && !archiveHead.hasMatch(l))
          .toList();
      if (bodyLines.isEmpty) return '';
      return archive;
    }
    // 3) 完全没有档案结构（可能是纯正文或占位符如 "..."）：
    //    纯占位符视为空，让新素材重建；其余原样返回，绝不再把已有内容洗空。
    if (s == '...' || s == '…' || s == '。。。') return '';
    return s;
  }
}

/// 简星 v8：当前会话的会话级背景覆盖，由 HomePage 在构建时写入，背景层读取。
class ConversationBackgroundOverride {
  static String? imagePath;
  static double? opacity;
  static void set(String? path, double? op) {
    imagePath = path;
    opacity = op;
  }

  static void clear() {
    imagePath = null;
    opacity = null;
  }
}
