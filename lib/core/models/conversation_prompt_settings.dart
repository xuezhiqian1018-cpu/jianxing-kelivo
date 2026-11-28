import 'assistant.dart';

/// Prompt overrides owned by a conversation, persisted in its Drift extras.
class ConversationPromptSettings {
  static const systemPromptKey = 'prompt.system';
  static const instructionIdsKey = 'prompt.instructionIds';
  static const worldBookIdsKey = 'prompt.worldBookIds';
  static const userSettingKey = 'prompt.userSetting';
  static const bracketInstructionKey = 'prompt.bracketInstruction';

  final String systemPrompt;
  final List<String> instructionIds;
  final List<String> worldBookIds;
  final String userSetting;
  final String bracketInstruction;

  const ConversationPromptSettings({
    this.systemPrompt = '',
    this.instructionIds = const [],
    this.worldBookIds = const [],
    this.userSetting = '',
    this.bracketInstruction = '',
  });

  factory ConversationPromptSettings.fromExtras(Map<String, dynamic> extras) {
    List<String> ids(String key) {
      final raw = extras[key];
      return raw is List ? raw.whereType<String>().toSet().toList() : const [];
    }

    return ConversationPromptSettings(
      systemPrompt: extras[systemPromptKey] is String
          ? extras[systemPromptKey] as String
          : '',
      instructionIds: ids(instructionIdsKey),
      worldBookIds: ids(worldBookIdsKey),
      userSetting: extras[userSettingKey] is String ? extras[userSettingKey] as String : '',
      bracketInstruction: extras[bracketInstructionKey] is String ? extras[bracketInstructionKey] as String : '',
    );
  }

  String effectiveSystemPrompt(Assistant? assistant) =>
      assistant?.allowConversationSystemPrompt == true &&
          systemPrompt.trim().isNotEmpty
      ? systemPrompt
      : assistant?.systemPrompt ?? '';

  Map<String, dynamic> applyTo(Map<String, dynamic> extras) {
    final next = Map<String, dynamic>.from(extras);
    for (final key in [systemPromptKey, instructionIdsKey, worldBookIdsKey, userSettingKey, bracketInstructionKey]) {
      next.remove(key);
    }
    if (systemPrompt.isNotEmpty) next[systemPromptKey] = systemPrompt;
    if (instructionIds.isNotEmpty) {
      next[instructionIdsKey] = List<String>.from(instructionIds);
    }
    if (worldBookIds.isNotEmpty) {
      next[worldBookIdsKey] = List<String>.from(worldBookIds);
    }
    if (userSetting.isNotEmpty) next[userSettingKey] = userSetting;
    if (bracketInstruction.isNotEmpty) next[bracketInstructionKey] = bracketInstruction;
    return next;
  }
}
