import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/models/conversation_prompt_settings.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../shared/responsive/screen_type_helper.dart';
import '../../../shared/widgets/form_sheet.dart';
import '../../../shared/widgets/ios_form_text_field.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../theme/app_font_weights.dart';
import '../../preset/models/preset_item.dart';
import '../../preset/pages/preset_manager_page.dart';
import '../../../theme/app_semantic_colors.dart';

/// 简星 v8：对话设置结果。所有字段 null = 跟随助手/全局，非 null = 本窗口覆盖。
class ConversationPromptEditResult {
  const ConversationPromptEditResult({
    required this.systemPrompt,
    required this.userSetting,
    required this.memory,
    this.temperature,
    this.topP,
    this.maxTokens,
    this.streamOutput,
    this.contextMessageSize,
    this.backgroundImage,
    this.backgroundOpacity,
  });
  final String systemPrompt;
  final String userSetting;
  final String memory;
  final double? temperature;
  final double? topP;
  final int? maxTokens;
  final bool? streamOutput;
  final int? contextMessageSize;
  final String? backgroundImage;
  final double? backgroundOpacity;
}

Future<void> editConversationSettings(
  BuildContext context, {
  required String conversationId,
}) async {
  final chat = context.read<ChatService>();
  final convo = chat.getConversation(conversationId);
  final settings = ConversationPromptSettings.fromExtras(
    convo?.extras ?? const {},
  );
  final result = await showConversationSettingsEditor(
    context,
    initial: settings.systemPrompt,
    initialUserSetting: settings.userSetting,
    initialMemory: convo?.summary ?? '',
    initialTemperature: settings.temperature,
    initialTopP: settings.topP,
    initialMaxTokens: settings.maxTokens,
    initialStreamOutput: settings.streamOutput,
    initialContextMessageSize: settings.contextMessageSize,
    initialBackgroundImage: settings.backgroundImage,
    initialBackgroundOpacity: settings.backgroundOpacity,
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
    void put(String key, Object? value) {
      if (value == null) {
        next.remove(key);
      } else {
        next[key] = value;
      }
    }
    put(ConversationPromptSettings.temperatureKey, result.temperature);
    put(ConversationPromptSettings.topPKey, result.topP);
    put(ConversationPromptSettings.maxTokensKey, result.maxTokens);
    put(ConversationPromptSettings.streamOutputKey, result.streamOutput);
    put(ConversationPromptSettings.contextMessageSizeKey, result.contextMessageSize);
    put(ConversationPromptSettings.backgroundImageKey, result.backgroundImage);
    put(ConversationPromptSettings.backgroundOpacityKey, result.backgroundOpacity);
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

/// 兼容旧入口：v7 之前消息列表底部的按钮调用它。
Future<void> editConversationSystemPrompt(
  BuildContext context, {
  required String conversationId,
}) => editConversationSettings(context, conversationId: conversationId);

Future<ConversationPromptEditResult?> showConversationSettingsEditor(
  BuildContext context, {
  required String initial,
  String initialUserSetting = '',
  String initialMemory = '',
  double? initialTemperature,
  double? initialTopP,
  int? initialMaxTokens,
  bool? initialStreamOutput,
  int? initialContextMessageSize,
  String? initialBackgroundImage,
  double? initialBackgroundOpacity,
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
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
          ),
          child: _ConversationSettingsEditor(
            initial: initial,
            initialUserSetting: initialUserSetting,
            initialMemory: initialMemory,
            initialTemperature: initialTemperature,
            initialTopP: initialTopP,
            initialMaxTokens: initialMaxTokens,
            initialStreamOutput: initialStreamOutput,
            initialContextMessageSize: initialContextMessageSize,
            initialBackgroundImage: initialBackgroundImage,
            initialBackgroundOpacity: initialBackgroundOpacity,
            desktop: true,
          ),
        ),
      ),
    );
  }
  return showFormSheet<ConversationPromptEditResult>(
    context,
    builder: (_) => _ConversationSettingsEditor(
      initial: initial,
      initialUserSetting: initialUserSetting,
      initialMemory: initialMemory,
      initialTemperature: initialTemperature,
      initialTopP: initialTopP,
      initialMaxTokens: initialMaxTokens,
      initialStreamOutput: initialStreamOutput,
      initialContextMessageSize: initialContextMessageSize,
      initialBackgroundImage: initialBackgroundImage,
      initialBackgroundOpacity: initialBackgroundOpacity,
    ),
  );
}

class _ConversationSettingsEditor extends StatefulWidget {
  const _ConversationSettingsEditor({
    required this.initial,
    required this.initialUserSetting,
    required this.initialMemory,
    this.initialTemperature,
    this.initialTopP,
    this.initialMaxTokens,
    this.initialStreamOutput,
    this.initialContextMessageSize,
    this.initialBackgroundImage,
    this.initialBackgroundOpacity,
    this.desktop = false,
  });
  final String initial;
  final String initialUserSetting;
  final String initialMemory;
  final double? initialTemperature;
  final double? initialTopP;
  final int? initialMaxTokens;
  final bool? initialStreamOutput;
  final int? initialContextMessageSize;
  final String? initialBackgroundImage;
  final double? initialBackgroundOpacity;
  final bool desktop;

  @override
  State<_ConversationSettingsEditor> createState() => _ConversationSettingsEditorState();
}

class _ConversationSettingsEditorState extends State<_ConversationSettingsEditor> {
  late final _controller = TextEditingController(text: widget.initial);
  late final _userCtrl = TextEditingController(text: widget.initialUserSetting);
  late final _memoryCtrl = TextEditingController(text: widget.initialMemory);
  late final _tempCtrl = TextEditingController(
    text: widget.initialTemperature?.toString() ?? '',
  );
  late final _topPCtrl = TextEditingController(
    text: widget.initialTopP?.toString() ?? '',
  );
  late final _maxTokensCtrl = TextEditingController(
    text: widget.initialMaxTokens?.toString() ?? '',
  );
  late final _contextCtrl = TextEditingController(
    text: widget.initialContextMessageSize?.toString() ?? '',
  );
  bool? _stream;
  double? _opacity;
  String? _background;

  @override
  void initState() {
    super.initState();
    _stream = widget.initialStreamOutput;
    _opacity = widget.initialBackgroundOpacity;
    _background = widget.initialBackgroundImage;
  }

  @override
  void dispose() {
    _controller.dispose();
    _userCtrl.dispose();
    _memoryCtrl.dispose();
    _tempCtrl.dispose();
    _topPCtrl.dispose();
    _maxTokensCtrl.dispose();
    _contextCtrl.dispose();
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
      if (chosen.temperature != null) _tempCtrl.text = chosen.temperature.toString();
      if (chosen.topP != null) _topPCtrl.text = chosen.topP.toString();
    }
  }

  Future<void> _pickBackground(BuildContext context) async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null || !context.mounted) return;
    setState(() => _background = file.path);
  }

  Widget _sectionTitle(BuildContext context, String text) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: AppFontWeights.emphasis,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _numberField(BuildContext context, String label, TextEditingController ctrl, String hint) {
    return IosFormTextField(
      label: label,
      hintText: hint,
      controller: ctrl,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^-?\d*\.?\d*$')),
      ],
      outerPadding: EdgeInsets.zero,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final children = <Widget>[
      // 指令
      _sectionTitle(context, '指令'),
      IosFormTextField(
        key: const ValueKey('conversation-system-prompt-input'),
        label: '',
        hintText: '在这里粘贴一整段指令',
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
              Text('从预设载入', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
            ],
          ),
        ),
      ),
      // 模型参数
      _sectionTitle(context, '模型参数'),
      _numberField(context, '温度', _tempCtrl, '跟随助手（0–2）'),
      const SizedBox(height: 8),
      _numberField(context, 'Top P', _topPCtrl, '跟随助手（0–1）'),
      const SizedBox(height: 8),
      _numberField(context, '最大输出 token 数', _maxTokensCtrl, '跟随助手'),
      const SizedBox(height: 8),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text('流式输出', style: TextStyle(fontSize: 15, color: cs.onSurface)),
        subtitle: Text(
          _stream == null ? '跟随助手' : (_stream! ? '已开启（覆盖本窗口）' : '已关闭（覆盖本窗口）'),
          style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
        ),
        value: _stream ?? true,
        onChanged: (v) => setState(() => _stream = v),
      ),
      const SizedBox(height: 8),
      _numberField(context, '上下文消息上限', _contextCtrl, '跟随助手（1–4096）'),
      // 背景
      _sectionTitle(context, '背景'),
      Align(
        alignment: Alignment.centerLeft,
        child: IosCardPress(
          baseColor: Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          onTap: () => _pickBackground(context),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Lucide.Image, size: 15, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Text(
                _background == null ? '选择背景图片（跟随助手）' : '已选择：${_background!.split('/').last}',
                style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
      if (_background != null) ...[
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _background = null),
            icon: Icon(Lucide.Trash2, size: 14, color: cs.onSurfaceVariant),
            label: Text('清除背景（跟随助手）', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
          ),
        ),
      ],
      const SizedBox(height: 4),
      Row(
        children: [
          Text('背景透明度', style: TextStyle(fontSize: 14, color: cs.onSurface)),
          const SizedBox(width: 12),
          Expanded(
            child: Slider(
              value: _opacity ?? 1.0,
              min: 0.0,
              max: 1.0,
              divisions: 20,
              onChanged: (v) => setState(() => _opacity = v),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              _opacity == null ? '跟随' : (_opacity! * 100).round().toString(),
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
      // 用户设定
      _sectionTitle(context, '用户设定'),
      IosFormTextField(
        key: const ValueKey('conversation-user-setting-input'),
        label: '',
        hintText: '这个窗口的用户设定，可以直接改',
        controller: _userCtrl,
        minLines: 3,
        maxLines: 8,
        keyboardType: TextInputType.multiline,
        outerPadding: EdgeInsets.zero,
      ),
      // 窗口记忆
      _sectionTitle(context, '窗口记忆'),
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
      const SizedBox(height: 8),
    ];
    final actions = FormSheetActions(
      cancelLabel: '取消',
      confirmLabel: '完成',
      onCancel: () => Navigator.of(context).pop(),
      onConfirm: () {
        double? parseD(TextEditingController c) {
          final t = c.text.trim();
          if (t.isEmpty) return null;
          return double.tryParse(t);
        }
        int? parseI(TextEditingController c) {
          final t = c.text.trim();
          if (t.isEmpty) return null;
          return int.tryParse(t);
        }
        Navigator.of(context).pop(
          ConversationPromptEditResult(
            systemPrompt: _controller.text,
            userSetting: _userCtrl.text,
            memory: _memoryCtrl.text,
            temperature: parseD(_tempCtrl),
            topP: parseD(_topPCtrl),
            maxTokens: parseI(_maxTokensCtrl),
            streamOutput: _stream,
            contextMessageSize: parseI(_contextCtrl),
            backgroundImage: _background,
            backgroundOpacity: _opacity,
          ),
        );
      },
    );
    if (!widget.desktop) {
      return FormSheet(
        title: '对话设置',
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
          Text('对话设置', style: TextStyle(fontSize: 17, fontWeight: AppFontWeights.emphasis)),
          const SizedBox(height: 12),
          Flexible(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
          const SizedBox(height: 12),
          actions,
        ],
      ),
    );
  }
}
