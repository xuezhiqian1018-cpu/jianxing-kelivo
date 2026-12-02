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
  /// 模型把整理后的完整设定档案包在这对隐藏标记里返回，界面显示层会整段吞掉。
  /// 用类 XML 标记，模型输出准确率最高；正文几乎不可能误触发。
  static const settingRewriteBegin = '<<JXCFG>>';
  static const settingRewriteEnd = '<</JXCFG>>';
  /// 简星 v1.5.2：窗口记忆上次刷新时的消息数水位，用于每6轮捎带刷新。
  static const windowMemoryLastCountKey = 'jianxing.windowMemoryLastCount';
  /// 简星 v1.5.2：本轮需要捎带「窗口记忆概要」的一次性标志。
  static const windowMemoryPendingKey = 'jianxing.windowMemoryPending';
  /// 窗口记忆概要的隐藏标记，模型附在正文末尾，界面显示层整段吞掉。
  static const windowMemoryBegin = '<<JXMEM>>';
  static const windowMemoryEnd = '<</JXMEM>>';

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
        extras[userSettingKey] is String ? extras[userSettingKey] as String : '',
      ),
      bracketInstruction: extras[bracketInstructionKey] is String ? extras[bracketInstructionKey] as String : '',
      activeInstruction: extras[activeInstructionKey] is String ? extras[activeInstructionKey] as String : '',
      temperature: dbl(temperatureKey),
      topP: dbl(topPKey),
      maxTokens: integer(maxTokensKey),
      streamOutput: boolean(streamOutputKey),
      contextMessageSize: integer(contextMessageSizeKey),
      backgroundImage: extras[backgroundImageKey] is String && (extras[backgroundImageKey] as String).isNotEmpty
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
      systemPromptKey, systemPromptEnabledKey, instructionIdsKey, worldBookIdsKey, userSettingKey,
      bracketInstructionKey, activeInstructionKey, temperatureKey, topPKey, maxTokensKey,
      streamOutputKey, contextMessageSizeKey, backgroundImageKey, backgroundOpacityKey,
      presetSystemKey, presetJsonKey, presetAppliedKey, presetNameKey, samplerBodyKey,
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
    if (bracketInstruction.isNotEmpty) next[bracketInstructionKey] = bracketInstruction;
    if (activeInstruction.isNotEmpty) next[activeInstructionKey] = activeInstruction;
    if (temperature != null) next[temperatureKey] = temperature;
    if (topP != null) next[topPKey] = topP;
    if (maxTokens != null) next[maxTokensKey] = maxTokens;
    if (streamOutput != null) next[streamOutputKey] = streamOutput;
    if (contextMessageSize != null) next[contextMessageSizeKey] = contextMessageSize;
    if (backgroundImage != null) next[backgroundImageKey] = backgroundImage;
    if (backgroundOpacity != null) next[backgroundOpacityKey] = backgroundOpacity;
    return next;
  }

  /// 简星：把【】里追加进来的口语设定句转成「字段：值」条目格式。
  /// 例：「我的身高是182cm」→「身高：182cm」。
  /// 已是条目格式或无明确「是/为」的行保持原样，幂等，不破坏手写的整段设定。
  static String _adaptUserSetting(String raw) {
    if (raw.trim().isEmpty) return raw;
    final lineRe = RegExp(r'^我的?(.{1,12}?)(?:是|为)(.+)$');
    final hasColon = RegExp(r'[：:]');
    return raw.split('\n').map((line) {
      final t = line.trim();
      if (t.isEmpty || t.contains(hasColon)) return line;
      final m = lineRe.firstMatch(t);
      if (m == null) return line;
      final field = m.group(1)!.trim();
      final value = m.group(2)!.trim();
      if (field.isEmpty || value.isEmpty) return line;
      return '$field：$value';
    }).join('\n');
  }

  /// 从原始正文里提取被一对隐藏标记包住的内容。缺失/未闭合/空都返回 null。
  static String? _extractBetween(String raw, String begin, String end) {
    final start = raw.indexOf(begin);
    if (start < 0) return null;
    final bodyStart = start + begin.length;
    final close = raw.indexOf(end, bodyStart);
    if (close < 0) return null;
    final payload = raw.substring(bodyStart, close).trim();
    if (payload.isEmpty) return null;
    return payload;
  }

  /// 简星 v1.5.1：提取"整理后完整设定"。
  static String? extractSettingRewrite(String raw) =>
      _extractBetween(raw, settingRewriteBegin, settingRewriteEnd);

  /// 简星 v1.5.2：提取"窗口记忆概要"。
  static String? extractWindowMemory(String raw) =>
      _extractBetween(raw, windowMemoryBegin, windowMemoryEnd);

  /// 把一对隐藏标记及其内容从"给用户看的正文"里剥掉，支持流式半到达。
  static String _stripBetween(String text, String begin, String end) {
    final start = text.indexOf(begin);
    if (start >= 0) {
      final bodyStart = start + begin.length;
      final close = text.indexOf(end, bodyStart);
      if (close < 0) return text.substring(0, start);
      final tail = text.substring(close + end.length);
      return text.substring(0, start) + tail;
    }
    // 开始标记尚未完整到达时藏掉末尾前缀，避免逐字闪出半个标记。
    for (var len = begin.length - 1; len >= 2; len--) {
      if (text.length >= len && text.endsWith(begin.substring(0, len))) {
        return text.substring(0, text.length - len);
      }
    }
    return text;
  }

  /// 简星 v1.5.2：一次性剥掉设定整理 + 窗口记忆两种隐藏标记。
  static String stripHiddenBlocks(String text) {
    var out = _stripBetween(text, settingRewriteBegin, settingRewriteEnd);
    out = _stripBetween(out, windowMemoryBegin, windowMemoryEnd);
    return out;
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
