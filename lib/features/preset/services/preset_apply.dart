import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/models/conversation_prompt_settings.dart';
import '../../../core/services/chat/chat_service.dart';
import '../models/preset_item.dart';

/// 简星：预设应用/取消的统一入口，所有写入都只落在当前窗口的 extras。
/// 预设 system 正文写入独立键 presetSystemKey，绝不占用「指令」框的 systemPromptKey。

/// 当前窗口是否已应用预设。
bool isPresetApplied(Map<String, dynamic> extras) =>
    extras[ConversationPromptSettings.presetAppliedKey] == true;

/// 当前窗口应用的预设名称（面板/加号菜单显示用）。
String? appliedPresetName(Map<String, dynamic> extras) {
  if (!isPresetApplied(extras)) return null;
  final v = extras[ConversationPromptSettings.presetNameKey];
  return v is String && v.trim().isNotEmpty ? v.trim() : null;
}

/// 当前窗口应用的预设 id（驱动面板勾选）。
String? appliedPresetId(Map<String, dynamic> extras) {
  if (!isPresetApplied(extras)) return null;
  final raw = extras[ConversationPromptSettings.presetJsonKey];
  if (raw is! String || raw.isEmpty) return null;
  try {
    return PresetItem.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    ).id;
  } catch (_) {
    return null;
  }
}

/// 读取当前窗口应用的预设副本，供「编辑本窗口预设」载入。
PresetItem? appliedPresetCopy(Map<String, dynamic> extras) {
  if (!isPresetApplied(extras)) return null;
  final raw = extras[ConversationPromptSettings.presetJsonKey];
  if (raw is! String || raw.isEmpty) return null;
  try {
    return PresetItem.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
  } catch (_) {
    return null;
  }
}

/// 应用预设到当前窗口。传入 conversationId 精确落在指定窗口。
Future<void> applyPreset(
  BuildContext context, {
  required String conversationId,
  required PresetItem preset,
}) async {
  final chat = context.read<ChatService>();
  await chat.updateConversationExtras(conversationId, (extras) {
    final next = Map<String, dynamic>.from(extras);
    void put(String key, Object? value) {
      if (value == null) {
        next.remove(key);
      } else {
        next[key] = value;
      }
    }

    // 关键：预设正文走独立通道，不碰用户自己在「指令」框写的内容。
    final system = preset.systemCombinedPrompt;
    put(
      ConversationPromptSettings.presetSystemKey,
      system.trim().isEmpty ? null : system,
    );
    final preamble = preset.rolePreambleJson;
    put(
      ConversationPromptSettings.rolePreambleKey,
      preamble == '[]' ? null : preamble,
    );
    // 简星 v1.22：「对话末尾」板块单独存，注入时压到历史之后。
    final postHistory = preset.postHistoryJson;
    put(
      ConversationPromptSettings.presetPostHistoryKey,
      postHistory == '[]' ? null : postHistory,
    );
    // 完整快照，供本窗口编辑副本。
    put(ConversationPromptSettings.presetJsonKey, jsonEncode(preset.toJson()));
    put(ConversationPromptSettings.presetAppliedKey, true);
    put(ConversationPromptSettings.presetNameKey, preset.name);

    put(ConversationPromptSettings.temperatureKey, preset.temperature);
    put(ConversationPromptSettings.topPKey, preset.topP);
    put(ConversationPromptSettings.maxTokensKey, preset.maxTokens);
    put(ConversationPromptSettings.contextMessageSizeKey, preset.maxContext);
    final sampler = <String, dynamic>{
      if (preset.topK != null) 'top_k': preset.topK!.round(),
      if (preset.repetitionPenalty != null)
        'repetition_penalty': preset.repetitionPenalty,
      if (preset.frequencyPenalty != null)
        'frequency_penalty': preset.frequencyPenalty,
      if (preset.presencePenalty != null)
        'presence_penalty': preset.presencePenalty,
    };
    put(
      ConversationPromptSettings.samplerBodyKey,
      sampler.isEmpty ? null : jsonEncode(sampler),
    );
    return next;
  });
}

/// 取消当前窗口的预设：清掉预设写入的全部键，用户「指令」框原样保留。
Future<void> clearPreset(
  BuildContext context, {
  required String conversationId,
}) async {
  final chat = context.read<ChatService>();
  await chat.updateConversationExtras(conversationId, (extras) {
    final next = Map<String, dynamic>.from(extras);
    for (final key in <String>[
      ConversationPromptSettings.presetSystemKey,
      ConversationPromptSettings.rolePreambleKey,
      ConversationPromptSettings.presetPostHistoryKey,
      ConversationPromptSettings.presetJsonKey,
      ConversationPromptSettings.presetAppliedKey,
      ConversationPromptSettings.presetNameKey,
      ConversationPromptSettings.temperatureKey,
      ConversationPromptSettings.topPKey,
      ConversationPromptSettings.maxTokensKey,
      ConversationPromptSettings.contextMessageSizeKey,
      ConversationPromptSettings.samplerBodyKey,
    ]) {
      next.remove(key);
    }
    return next;
  });
}
