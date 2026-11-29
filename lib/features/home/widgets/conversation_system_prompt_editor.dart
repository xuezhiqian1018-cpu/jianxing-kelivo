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
import '../../../shared/widgets/ios_tactile.dart';
import '../../../theme/app_font_weights.dart';
import '../../preset/models/preset_item.dart';
import '../../preset/pages/preset_manager_page.dart';
import '../../../theme/app_semantic_colors.dart';

/// 简星 v9：对话设置结果。所有字段 null = 跟随助手/全局，非 null = 本窗口覆盖。
class ConversationPromptEditResult {
  const ConversationPromptEditResult({
    required this.systemPrompt,
    required this.systemPromptEnabled,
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
  final bool systemPromptEnabled;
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
    initialSystemPromptEnabled: settings.systemPromptEnabled,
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
    // 会话级开关：开则写入，关则移除（默认关）。
    if (result.systemPromptEnabled) {
      next[ConversationPromptSettings.systemPromptEnabledKey] = true;
    } else {
      next.remove(ConversationPromptSettings.systemPromptEnabledKey);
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

/// 兼容旧入口。
Future<void> editConversationSystemPrompt(
  BuildContext context, {
  required String conversationId,
}) => editConversationSettings(context, conversationId: conversationId);

Future<ConversationPromptEditResult?> showConversationSettingsEditor(
  BuildContext context, {
  required String initial,
  bool initialSystemPromptEnabled = false,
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
            maxWidth: 560,
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.86,
          ),
          child: _ConversationSettingsEditor(
            initial: initial,
            initialSystemPromptEnabled: initialSystemPromptEnabled,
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
      initialSystemPromptEnabled: initialSystemPromptEnabled,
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
    required this.initialSystemPromptEnabled,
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
  final bool initialSystemPromptEnabled;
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
  late bool _systemPromptEnabled = widget.initialSystemPromptEnabled;
  late String _userSetting = widget.initialUserSetting;
  late String _memory = widget.initialMemory;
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
                    presets[i].combinedPrompt,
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
    if (chosen != null && context.mounted) {
      setState(() {
        _controller.text = chosen.combinedPrompt;
        if (chosen.temperature != null) _tempCtrl.text = chosen.temperature.toString();
        if (chosen.topP != null) _topPCtrl.text = chosen.topP.toString();
        if (chosen.maxTokens != null) _maxTokensCtrl.text = chosen.maxTokens.toString();
      });
    }
  }

  Future<void> _pickBackground(BuildContext context) async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(source: ImageSource.gallery);
    if (file == null || !context.mounted) return;
    setState(() => _background = file.path);
  }

  Future<void> _openFullText(
    BuildContext context, {
    required String title,
    required String hint,
    required String value,
    required void Function(String) onSaved,
  }) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => _FullTextPage(title: title, hint: hint, initial: value),
      ),
    );
    if (result != null && context.mounted) {
      setState(() => onSaved(result));
    }
  }

  Widget _sectionTitle(BuildContext context, String text) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 2),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11,
          fontWeight: AppFontWeights.emphasis,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _valueRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String value,
    required VoidCallback onTap,
    String? tip,
  }) {
    final cs = Theme.of(context).colorScheme;
    return IosCardPress(
      baseColor: cs.surface,
      borderRadius: BorderRadius.circular(10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      onTap: onTap,
      child: Row(
        children: [
          Icon(icon, size: 16, color: cs.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TextStyle(fontSize: 13, color: cs.onSurface)),
                if (tip != null && tip.isNotEmpty)
                  Text(tip, style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 120),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 4),
          Icon(Lucide.ChevronRight, size: 16, color: cs.onSurfaceVariant),
        ],
      ),
    );
  }

  Widget _numberRow(
    BuildContext context, {
    required String label,
    required TextEditingController ctrl,
    required String hint,
  }) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 13, color: cs.onSurface)),
          ),
          SizedBox(
            width: 120,
            child: TextField(
              controller: ctrl,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^-?\d*\.?\d*$')),
              ],
              decoration: InputDecoration(
                isDense: true,
                hintText: hint,
                hintStyle: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                border: UnderlineInputBorder(
                  borderSide: BorderSide(color: cs.outlineVariant),
                ),
              ),
              style: TextStyle(fontSize: 13, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final children = <Widget>[
      _sectionTitle(context, '指令'),
      TextField(
        key: const ValueKey('conversation-system-prompt-input'),
        controller: _controller,
        minLines: 3,
        maxLines: 8,
        keyboardType: TextInputType.multiline,
        decoration: InputDecoration(
          hintText: '在这里粘贴一整段指令',
          hintStyle: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
          filled: true,
          fillColor: cs.surfaceContainerLowest,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(10),
            borderSide: BorderSide(color: cs.outlineVariant),
          ),
        ),
        style: TextStyle(fontSize: 13, color: cs.onSurface, height: 1.4),
      ),
      const SizedBox(height: 4),
      _valueRow(
        context,
        icon: Lucide.Layers,
        label: '从预设载入',
        value: '',
        onTap: () => _pickPreset(context),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text('启用本窗口系统提示',
            style: TextStyle(fontSize: 13, color: cs.onSurface)),
        subtitle: Text(
          '打开后，本窗口的指令和预设才会发给模型；默认关闭，各窗口互不影响',
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        value: _systemPromptEnabled,
        onChanged: (v) => setState(() => _systemPromptEnabled = v),
      ),
      _sectionTitle(context, '模型参数'),
      _numberRow(context, label: '温度', ctrl: _tempCtrl, hint: '跟随助手'),
      _numberRow(context, label: 'Top P', ctrl: _topPCtrl, hint: '跟随助手'),
      _numberRow(context, label: '最大输出 token 数', ctrl: _maxTokensCtrl, hint: '跟随助手'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text('流式输出', style: TextStyle(fontSize: 13, color: cs.onSurface)),
        subtitle: Text(
          _stream == null ? '跟随助手' : (_stream! ? '本窗口已开启' : '本窗口已关闭'),
          style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
        ),
        value: _stream ?? true,
        onChanged: (v) => setState(() => _stream = v),
      ),
      _numberRow(context, label: '上下文消息上限', ctrl: _contextCtrl, hint: '跟随助手'),
      _sectionTitle(context, '背景'),
      _valueRow(
        context,
        icon: Lucide.Image,
        label: '背景图片',
        value: _background == null ? '跟随助手' : _background!.split('/').last,
        onTap: () => _pickBackground(context),
      ),
      if (_background != null)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _background = null),
            icon: Icon(Lucide.Trash2, size: 14, color: cs.onSurfaceVariant),
            label: Text('清除背景', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ),
        ),
      Row(
        children: [
          Text('背景透明度', style: TextStyle(fontSize: 13, color: cs.onSurface)),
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
              _opacity == null ? '跟随' : '${(_opacity! * 100).round()}',
              textAlign: TextAlign.end,
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
      _sectionTitle(context, '窗口内容'),
      _valueRow(
        context,
        icon: Lucide.User,
        label: '用户设定',
        value: _userSetting.trim().isEmpty ? '未填写' : _userSetting.trim(),
        tip: '点进去看全文并修改',
        onTap: () => _openFullText(
          context,
          title: '用户设定',
          hint: '这个窗口的用户设定，可以直接改',
          value: _userSetting,
          onSaved: (v) => _userSetting = v,
        ),
      ),
      const SizedBox(height: 4),
      _valueRow(
        context,
        icon: Lucide.Brain,
        label: '窗口记忆',
        value: _memory.trim().isEmpty ? '未填写' : _memory.trim(),
        tip: '点进去看全文并修改',
        onTap: () => _openFullText(
          context,
          title: '窗口记忆',
          hint: '这个窗口压缩后的记忆，可以直接改',
          value: _memory,
          onSaved: (v) => _memory = v,
        ),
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
            systemPromptEnabled: _systemPromptEnabled,
            userSetting: _userSetting,
            memory: _memory,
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
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 16),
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
          const SizedBox(height: 10),
          Flexible(
            child: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, children: children),
            ),
          ),
          const SizedBox(height: 10),
          actions,
        ],
      ),
    );
  }
}

/// 用户设定 / 窗口记忆点进去的全文编辑页。
class _FullTextPage extends StatefulWidget {
  const _FullTextPage({
    required this.title,
    required this.hint,
    required this.initial,
  });
  final String title;
  final String hint;
  final String initial;

  @override
  State<_FullTextPage> createState() => _FullTextPageState();
}

class _FullTextPageState extends State<_FullTextPage> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, style: TextStyle(fontSize: 15)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, size: 18),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(_ctrl.text),
            child: const Text('保存'),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(14),
        child: TextField(
          controller: _ctrl,
          maxLines: null,
          expands: true,
          textAlignVertical: TextAlignVertical.top,
          keyboardType: TextInputType.multiline,
          decoration: InputDecoration(
            hintText: widget.hint,
            hintStyle: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            filled: true,
            fillColor: cs.surfaceContainerLowest,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide.none,
            ),
          ),
          style: TextStyle(fontSize: 14, color: cs.onSurface, height: 1.5),
        ),
      ),
    );
  }
}
