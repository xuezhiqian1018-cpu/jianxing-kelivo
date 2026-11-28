import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/models/conversation_prompt_settings.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/responsive/screen_type_helper.dart';
import '../../../shared/widgets/form_sheet.dart';
import '../../../shared/widgets/ios_form_text_field.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../theme/app_font_weights.dart';
import '../../preset/models/preset_item.dart';
import '../../preset/pages/preset_manager_page.dart';
import '../../../theme/app_semantic_colors.dart';

/// 简星：对话设置结果 = 系统提示词 + 用户设定 + 窗口记忆。
class ConversationPromptEditResult {
  const ConversationPromptEditResult({
    required this.systemPrompt,
    required this.userSetting,
    required this.memory,
  });
  final String systemPrompt;
  final String userSetting;
  final String memory;
}

Future<void> editConversationSystemPrompt(
  BuildContext context, {
  required String conversationId,
}) async {
  final chat = context.read<ChatService>();
  final convo = chat.getConversation(conversationId);
  final settings = ConversationPromptSettings.fromExtras(
    convo?.extras ?? const {},
  );
  final result = await showConversationSystemPromptEditor(
    context,
    initial: settings.systemPrompt,
    initialUserSetting: settings.userSetting,
    initialMemory: convo?.summary ?? '',
  );
  if (result == null) return;
  await chat.updateConversationExtras(conversationId, (extras) {
    final next = Map<String, dynamic>.from(extras);
    if (result.systemPrompt.trim().isEmpty) {
      next.remove(ConversationPromptSettings.systemPromptKey);
    } else {
      next[ConversationPromptSettings.systemPromptKey] = result.systemPrompt;
    }
    if (result.userSetting.trim().isEmpty) {
      next.remove(ConversationPromptSettings.userSettingKey);
    } else {
      next[ConversationPromptSettings.userSettingKey] = result.userSetting;
    }
    return next;
  });
  // 窗口记忆写进会话摘要（每窗口独立）
  final memory = result.memory.trim();
  if (memory.isEmpty) {
    await chat.clearConversationSummary(conversationId);
  } else {
    await chat.updateConversationSummary(
      conversationId,
      result.memory,
      convo?.lastSummarizedMessageCount ?? 0,
    );
  }
}

Future<ConversationPromptEditResult?> showConversationSystemPromptEditor(
  BuildContext context, {
  required String initial,
  String initialUserSetting = '',
  String initialMemory = '',
}) {
  final platform = Theme.of(context).platform;
  if (ResponsiveHelper.isDesktop(context) ||
      platform == TargetPlatform.macOS ||
      platform == TargetPlatform.windows ||
      platform == TargetPlatform.linux) {
    return showDialog<ConversationPromptEditResult>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: ctx.overlaySurface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 600,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.8,
          ),
          child: _ConversationSystemPromptEditor(
            initial: initial,
            initialUserSetting: initialUserSetting,
            initialMemory: initialMemory,
            desktop: true,
          ),
        ),
      ),
    );
  }
  return showFormSheet<ConversationPromptEditResult>(
    context,
    builder: (_) => _ConversationSystemPromptEditor(
      initial: initial,
      initialUserSetting: initialUserSetting,
      initialMemory: initialMemory,
    ),
  );
}

class _ConversationSystemPromptEditor extends StatefulWidget {
  const _ConversationSystemPromptEditor({
    required this.initial,
    required this.initialUserSetting,
    required this.initialMemory,
    this.desktop = false,
  });
  final String initial;
  final String initialUserSetting;
  final String initialMemory;
  final bool desktop;

  @override
  State<_ConversationSystemPromptEditor> createState() =>
      _ConversationSystemPromptEditorState();
}

class _ConversationSystemPromptEditorState
    extends State<_ConversationSystemPromptEditor> {
  late final _controller = TextEditingController(text: widget.initial);
  late final _userCtrl = TextEditingController(text: widget.initialUserSetting);
  late final _memoryCtrl = TextEditingController(text: widget.initialMemory);

  @override
  void dispose() {
    _controller.dispose();
    _userCtrl.dispose();
    _memoryCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickPreset(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(PresetManagerPage.storageKey) ?? const [];
    final presets = raw
        .map((s) {
          try {
            return PresetItem.fromJson(
              Map<String, dynamic>.from(jsonDecode(s) as Map),
            );
          } catch (_) {
            return null;
          }
        })
        .whereType<PresetItem>()
        .toList();
    if (!context.mounted) return;
    if (presets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('还没有预设，请先在设置的「预设」里新建或导入'),
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }
    final chosen = await showModalBottomSheet<PresetItem>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('选择预设', style: TextStyle(fontSize: 16)),
            ),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: presets.length,
                itemBuilder: (_, i) => ListTile(
                  title: Text(presets[i].name),
                  subtitle: Text(
                    presets[i].systemPrompt,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => Navigator.pop(ctx, presets[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (chosen != null && chosen.systemPrompt.isNotEmpty) {
      _controller.text = chosen.systemPrompt;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final cs = Theme.of(context).colorScheme;
    final children = <Widget>[
      Align(
        alignment: Alignment.centerLeft,
        child: Text(
          '系统提示词',
          style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 8),
      IosFormTextField(
        key: const ValueKey('conversation-system-prompt-input'),
        label: '',
        hintText: l10n.conversationSystemPromptPlaceholder,
        controller: _controller,
        minLines: 4,
        maxLines: 10,
        keyboardType: TextInputType.multiline,
        outerPadding: EdgeInsets.zero,
      ),
      const SizedBox(height: 8),
      Align(
        alignment: Alignment.centerLeft,
        child: IosCardPress(
          baseColor: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          onTap: () => _pickPreset(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Lucide.Layers, size: 15, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                '从预设载入',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: Text(
          '用户设定（本窗口）',
          style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 8),
      IosFormTextField(
        key: const ValueKey('conversation-user-setting-input'),
        label: '',
        hintText: '写这个窗口的用户设定，聊天时括号里补充的也会进来',
        controller: _userCtrl,
        minLines: 3,
        maxLines: 8,
        keyboardType: TextInputType.multiline,
        outerPadding: EdgeInsets.zero,
      ),
      const SizedBox(height: 16),
      Align(
        alignment: Alignment.centerLeft,
        child: Text(
          '窗口记忆（压缩后）',
          style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 8),
      IosFormTextField(
        key: const ValueKey('conversation-memory-input'),
        label: '',
        hintText: '这个窗口压缩后的记忆，可以直接改',
        controller: _memoryCtrl,
        minLines: 4,
        maxLines: 12,
        keyboardType: TextInputType.multiline,
        outerPadding: EdgeInsets.zero,
      ),
    ];
    final actions = FormSheetActions(
      cancelLabel: l10n.worldBookCancel,
      confirmLabel: l10n.worldBookSave,
      onCancel: () => Navigator.of(context).pop(),
      onConfirm: () => Navigator.of(context).pop(
        ConversationPromptEditResult(
          systemPrompt: _controller.text,
          userSetting: _userCtrl.text,
          memory: _memoryCtrl.text,
        ),
      ),
    );
    if (!widget.desktop) {
      return FormSheet(
        title: l10n.conversationSystemPromptTitle,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        actions: actions,
        children: children,
      );
    }
    return Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.conversationSystemPromptTitle,
            style: TextStyle(fontSize: 17, fontWeight: AppFontWeights.emphasis),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
          const SizedBox(height: 16),
          actions,
        ],
      ),
    );
  }
}
