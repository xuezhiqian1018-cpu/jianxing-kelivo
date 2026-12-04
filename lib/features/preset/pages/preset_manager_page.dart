import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/preset_item.dart';
import '../services/preset_apply.dart';
import '../../../core/services/chat/chat_service.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../theme/app_font_weights.dart';

/// 简星：预设（小手机格式）。设置里新建/导入/编辑，窗口里启用。
class PresetManagerPage extends StatefulWidget {
  const PresetManagerPage({super.key});

  static const storageKey = 'jianxing.presets.v1';
  /// 简星 v9j：主份的镜像备份。更新/意外清空主份时从这里恢复。
  static const backupKey = 'jianxing.presets.v1.backup';
  /// 简星 v9j：文件名备份（应用私有目录，覆盖安装保留），第三重保险。
  static const backupFileName = 'jianxing_presets_backup.json';

  @override
  State<PresetManagerPage> createState() => _PresetManagerPageState();
}

class _PresetManagerPageState extends State<PresetManagerPage> {
  List<PresetItem> _items = [];
  bool _loaded = false;
  /// 简星 v9j：诊断用——主份/备份key/文件三处各存了多少条（含无法解析的原始条数）。
  String _diag = '';

  @override
  void initState() {
    super.initState();
    _load();
  }

  /// 把 JSON 字符串列表解析成预设列表，解析失败的单条跳过。
  List<PresetItem> _decode(List<String> raw) => raw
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

  /// 应用私有目录下的备份文件（覆盖安装保留，跟随包名）。
  Future<File> _backupFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/${PresetManagerPage.backupFileName}');
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    List<String> raw = prefs.getStringList(PresetManagerPage.storageKey) ?? const [];
    var items = _decode(raw);

    // 主份空 → 依次尝试备份 key、备份文件，任一恢复即回写主份。
    if (items.isEmpty) {
      final backupRaw = prefs.getStringList(PresetManagerPage.backupKey) ?? const [];
      items = _decode(backupRaw);
      if (items.isNotEmpty) {
        raw = backupRaw;
      } else {
        try {
          final f = await _backupFile();
          if (await f.exists()) {
            final decoded = jsonDecode(await f.readAsString());
            if (decoded is List) {
              final fileRaw = decoded.whereType<String>().toList();
              final fileItems = _decode(fileRaw);
              if (fileItems.isNotEmpty) {
                items = fileItems;
                raw = fileRaw;
              }
            }
          }
        } catch (_) {
          // 文件备份损坏/不可读时忽略，不影响主流程。
        }
      }
      // 从备份恢复到主份，保证下次直接从主份读。
      if (items.isNotEmpty) {
        await prefs.setStringList(PresetManagerPage.storageKey, raw);
      }
    }

    // 诊断：统计三处存储的原始条数，帮用户判断数据到底在不在、丢在哪一层。
    int fileCount = 0;
    try {
      final f = await _backupFile();
      if (await f.exists()) {
        final decoded = jsonDecode(await f.readAsString());
        if (decoded is List) fileCount = decoded.length;
      }
    } catch (_) {}
    _diag = '主份 ${raw.length} 条 · 备份 ${(prefs.getStringList(PresetManagerPage.backupKey) ?? const []).length} 条 · 文件 $fileCount 条';

    _items = items;
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _save() async {
    final encoded = _items.map((e) => jsonEncode(e.toJson())).toList();
    final prefs = await SharedPreferences.getInstance();
    // 主份 + 备份 key 同写。
    await prefs.setStringList(PresetManagerPage.storageKey, encoded);
    await prefs.setStringList(PresetManagerPage.backupKey, encoded);
    // 第三重：写文件备份，失败不影响主流程。
    try {
      final f = await _backupFile();
      await f.writeAsString(jsonEncode(encoded));
    } catch (_) {
      // 文件写入失败（权限/空间）时忽略，前两份仍在。
    }
  }

  Future<void> _import() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.single.path;
      if (path == null) return;
      final content = await File(path).readAsString();
      final imported = PresetItem.parseTavern(content, 'preset');
      if (imported.isEmpty) {
        _toast('没有识别到预设内容');
        return;
      }
      setState(() => _items.addAll(imported));
      await _save();
      _toast('已导入 ${imported.length} 个预设');
    } catch (e) {
      _toast('导入失败：$e');
    }
  }

  Future<void> _openDetail(int index) async {
    final updated = await Navigator.of(context).push<PresetItem>(
      MaterialPageRoute<PresetItem>(
        builder: (_) => PresetDetailPage(preset: _items[index]),
      ),
    );
    if (updated != null) {
      setState(() => _items[index] = updated);
      await _save();
    }
  }

  Future<void> _create() async {
    final preset = PresetItem(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: '新预设',
      prompts: [
        PresetPrompt(
          identifier: 'main',
          name: '主提示词',
          content: '',
          role: 'system',
          enabled: true,
          systemPrompt: true,
        ),
      ],
    );
    final created = await Navigator.of(context).push<PresetItem>(
      MaterialPageRoute<PresetItem>(
        builder: (_) => PresetDetailPage(preset: preset, isNew: true),
      ),
    );
    if (created != null) {
      setState(() => _items.add(created));
      await _save();
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('预设'),
        actions: [
          IosIconButton(
            icon: Lucide.Import,
            minSize: 44,
            tooltip: '导入预设',
            onTap: _import,
          ),
          IosIconButton(
            icon: Lucide.Plus,
            minSize: 44,
            tooltip: '新建预设',
            onTap: _create,
          ),
        ],
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Lucide.Layers, size: 52, color: cs.onSurfaceVariant.withValues(alpha: .5)),
                  const SizedBox(height: 12),
                  Text('暂无预设',
                      style: TextStyle(color: cs.onSurfaceVariant)),
                  const SizedBox(height: 10),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Text(
                      '存储诊断：$_diag',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant.withValues(alpha: .7)),
                    ),
                  ),
                ],
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final item = _items[i];
                return Card(
                  child: ListTile(
                    leading: Icon(Lucide.Layers, color: cs.onSurfaceVariant),
                    title: Text(
                      item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '已启用 ${item.enabledPromptCount}/${item.prompts.length} 条 · ${item.paramCount} 项参数',
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                    trailing: IconButton(
                      tooltip: '删除预设',
                      icon: Icon(Lucide.Trash2, color: cs.error),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('删除预设'),
                            content: Text('确定删除「${item.name}」？'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('取消'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('删除'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) {
                          setState(() => _items.removeAt(i));
                          await _save();
                        }
                      },
                    ),
                    onTap: () => _openDetail(i),
                  ),
                );
              },
            ),
    );
  }
}

/// 预设详情：采样参数 + 提示词条目；可改、可开关、可应用到本窗口。
/// conversationId 非空 = 编辑「本窗口副本」：保存只写当前窗口，不动预设库。
class PresetDetailPage extends StatefulWidget {
  const PresetDetailPage({
    required this.preset,
    this.isNew = false,
    this.conversationId,
  });
  final PresetItem preset;
  final bool isNew;
  final String? conversationId;

  @override
  State<PresetDetailPage> createState() => _PresetDetailPageState();
}

class _PresetDetailPageState extends State<PresetDetailPage> {
  late String _name = widget.preset.name;
  late List<PresetPrompt> _prompts = List<PresetPrompt>.from(widget.preset.prompts);
  late final _tempCtrl = TextEditingController(text: _s(widget.preset.temperature));
  late final _topPCtrl = TextEditingController(text: _s(widget.preset.topP));
  late final _topKCtrl = TextEditingController(text: _s(widget.preset.topK));
  late final _repCtrl = TextEditingController(text: _s(widget.preset.repetitionPenalty));
  late final _freqCtrl = TextEditingController(text: _s(widget.preset.frequencyPenalty));
  late final _presCtrl = TextEditingController(text: _s(widget.preset.presencePenalty));
  late final _maxTokCtrl = TextEditingController(text: _s(widget.preset.maxTokens));
  late final _maxCtxCtrl = TextEditingController(text: _s(widget.preset.maxContext));

  static String _s(Object? v) => v == null ? '' : v.toString();

  @override
  void dispose() {
    _tempCtrl.dispose();
    _topPCtrl.dispose();
    _topKCtrl.dispose();
    _repCtrl.dispose();
    _freqCtrl.dispose();
    _presCtrl.dispose();
    _maxTokCtrl.dispose();
    _maxCtxCtrl.dispose();
    super.dispose();
  }

  PresetItem _buildPreset() => PresetItem(
    id: widget.preset.id,
    name: _name.trim().isEmpty ? '未命名预设' : _name.trim(),
    prompts: _prompts,
    temperature: double.tryParse(_tempCtrl.text.trim()),
    topP: double.tryParse(_topPCtrl.text.trim()),
    topK: double.tryParse(_topKCtrl.text.trim()),
    repetitionPenalty: double.tryParse(_repCtrl.text.trim()),
    frequencyPenalty: double.tryParse(_freqCtrl.text.trim()),
    presencePenalty: double.tryParse(_presCtrl.text.trim()),
    maxTokens: int.tryParse(_maxTokCtrl.text.trim()),
    maxContext: int.tryParse(_maxCtxCtrl.text.trim()),
    rawJson: widget.preset.rawJson,
  );

  /// 详情页右上角「保存」。
  /// 本窗口副本模式：只写回当前会话，不改预设库；普通模式：返回给库页落盘。
  Future<void> _saveBack() async {
    final built = _buildPreset();
    final convId = widget.conversationId;
    if (convId != null && convId.isNotEmpty) {
      await applyPreset(context, conversationId: convId, preset: built);
      if (mounted) Navigator.of(context).pop(built);
      return;
    }
    if (mounted) Navigator.of(context).pop(built);
  }

  Future<void> _rename() async {
    final ctrl = TextEditingController(text: _name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名预设'),
        content: TextField(controller: ctrl, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok == true && mounted) setState(() => _name = ctrl.text.trim());
  }

  Future<void> _editPrompt(int index) async {
    final current = _prompts[index];
    final result = await Navigator.of(context).push<_PromptEditResult>(
      MaterialPageRoute<_PromptEditResult>(
        builder: (_) => _PromptTextPage(
          title: current.name.isEmpty ? '提示词' : current.name,
          initial: current.content,
          initialName: current.name,
          initialRole: current.role,
        ),
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result.deleted) {
        _prompts.removeAt(index);
        return;
      }
      final nextRole = result.role ?? current.role;
      _prompts[index] = current.copyWith(
        name: result.name ?? current.name,
        content: result.content ?? current.content,
        role: nextRole,
        systemPrompt: nextRole == 'system',
      );
    });
  }

  /// 拖动排序：按手柄把条目从 oldIndex 移到 newIndex。
  /// Flutter 3.47 的 onReorderItem 传来的 newIndex 已是目标位置，无需再减一。
  void _reorderPrompt(int oldIndex, int newIndex) {
    setState(() {
      if (oldIndex == newIndex || newIndex < 0 || newIndex >= _prompts.length) return;
      final item = _prompts.removeAt(oldIndex);
      _prompts.insert(newIndex, item);
    });
  }

  Future<void> _addPrompt() async {
    final nameCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新增提示词条目'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '名称'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('添加')),
        ],
      ),
    );
    if (ok == true && mounted) {
      setState(() => _prompts.add(PresetPrompt(
        identifier: 'custom_${DateTime.now().microsecondsSinceEpoch}',
        name: nameCtrl.text.trim().isEmpty ? '新条目' : nameCtrl.text.trim(),
        content: '',
        role: 'system',
        enabled: true,
      )));
    }
  }

  Future<void> _applyToConversation() async {
    final chat = context.read<ChatService>();
    final convId = chat.currentConversationId;
    if (convId == null || convId.isEmpty) {
      _toast('当前没有打开的窗口');
      return;
    }
    final preset = _buildPreset();
    // 统一走 preset_apply：预设正文进独立通道，不再占用「指令」框。
    await applyPreset(context, conversationId: convId, preset: preset);
    if (mounted) Navigator.of(context).pop(preset);
    if (mounted) _toast('已应用到本窗口');
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: const Duration(seconds: 2)),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: AppFontWeights.emphasis, color: cs.onSurfaceVariant),
      ),
    );
  }

  Widget _numRow(BuildContext context, String label, TextEditingController ctrl) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(child: Text(label, style: TextStyle(fontSize: 13, color: cs.onSurface))),
          SizedBox(
            width: 120,
            child: TextField(
              controller: ctrl,
              textAlign: TextAlign.end,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'^-?\d*\.?\d*$'))],
              decoration: InputDecoration(
                isDense: true,
                hintText: '默认',
                hintStyle: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                border: UnderlineInputBorder(borderSide: BorderSide(color: cs.outlineVariant)),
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
    return Scaffold(
      appBar: AppBar(
        title: Text(_name, style: const TextStyle(fontSize: 15)),
        actions: [
          IconButton(
            tooltip: '重命名',
            icon: Icon(Lucide.Pencil, size: 18, color: cs.onSurfaceVariant),
            onPressed: _rename,
          ),
          TextButton(onPressed: _saveBack, child: const Text('保存')),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            sliver: SliverList.list(children: [
              _sectionTitle(context, '采样参数'),
              _numRow(context, '温度', _tempCtrl),
              _numRow(context, 'Top P', _topPCtrl),
              _numRow(context, 'Top K', _topKCtrl),
              _numRow(context, '重复惩罚', _repCtrl),
              _numRow(context, '频率惩罚', _freqCtrl),
              _numRow(context, '存在惩罚', _presCtrl),
              _numRow(context, '最大输出 token 数', _maxTokCtrl),
              _numRow(context, '最大上下文', _maxCtxCtrl),
              _sectionTitle(
                context,
                '提示词条目（已启用 ${_prompts.where((p) => p.enabled).length}/${_prompts.length}）',
              ),
            ]),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            sliver: SliverReorderableList(
              itemCount: _prompts.length,
              onReorderItem: _reorderPrompt,
              itemBuilder: (context, i) {
                final p = _prompts[i];
                return Padding(
                  key: ValueKey('preset-prompt-${p.identifier}'),
                  padding: const EdgeInsets.symmetric(vertical: 3),
                  child: IosCardPress(
                    baseColor: cs.surface,
                    borderRadius: BorderRadius.circular(10),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    onTap: () => _editPrompt(i),
                    child: Row(
                      children: [
                        ReorderableDragStartListener(
                          index: i,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Icon(Lucide.GripVertical, size: 18, color: cs.onSurfaceVariant),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(p.name.isEmpty ? '条目' : p.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(fontSize: 13, color: cs.onSurface)),
                                  ),
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: cs.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      p.role == 'assistant' ? 'assistant' : (p.role == 'user' ? 'user' : 'system'),
                                      style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 2),
                              Text(
                                p.content.trim().isEmpty ? '（空，点进去写）' : p.content.trim(),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Icon(Lucide.ChevronRight, size: 16, color: cs.onSurfaceVariant),
                        const SizedBox(width: 6),
                        Switch(
                          value: p.enabled,
                          onChanged: (v) => setState(() => _prompts[i] = p.copyWith(enabled: v)),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
            sliver: SliverList.list(children: [
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _addPrompt,
                  icon: Icon(Lucide.Plus, size: 15, color: cs.onSurfaceVariant),
                  label: Text('新增条目', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: widget.conversationId != null && widget.conversationId!.isNotEmpty
                      ? _saveBack
                      : _applyToConversation,
                  child: Text(
                    widget.conversationId != null && widget.conversationId!.isNotEmpty
                        ? '保存到本窗口'
                        : '应用到本窗口',
                  ),
                ),
              ),
            ]),
          ),
        ],
      ),
    );
  }
}

/// 条目编辑结果：名称 / 角色 / 正文 / 是否删除。
class _PromptEditResult {
  const _PromptEditResult({this.name, this.role, this.content, this.deleted = false});
  final String? name;
  final String? role;
  final String? content;
  final bool deleted;
}

/// 提示词条目全文编辑页：改名 + 角色 + 正文 + 删除。
class _PromptTextPage extends StatefulWidget {
  const _PromptTextPage({
    required this.title,
    required this.initial,
    required this.initialName,
    required this.initialRole,
  });
  final String title;
  final String initial;
  final String initialName;
  final String initialRole;

  @override
  State<_PromptTextPage> createState() => _PromptTextPageState();
}

class _PromptTextPageState extends State<_PromptTextPage> {
  late final _ctrl = TextEditingController(text: widget.initial);
  late final _nameCtrl = TextEditingController(text: widget.initialName);
  late String _role = widget.initialRole;

  @override
  void dispose() {
    _ctrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _confirmDelete() {
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除条目'),
        content: const Text('确定删除这条提示词吗？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    ).then((ok) {
      if (ok == true && mounted) {
        Navigator.of(context).pop(const _PromptEditResult(deleted: true));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title, style: const TextStyle(fontSize: 15)),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios, size: 18),
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: [
          TextButton(
            onPressed: () {
              final typedName = _nameCtrl.text.trim();
              Navigator.of(context).pop(_PromptEditResult(
                // 名称清空则保留原名，避免条目失去标识；正文允许清空。
                name: typedName.isEmpty ? widget.initialName : typedName,
                role: _role,
                content: _ctrl.text,
              ));
            },
            child: const Text('保存'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
            child: TextField(
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: '条目名称',
                labelStyle: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                filled: true,
                fillColor: cs.surfaceContainerLowest,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none,
                ),
              ),
              style: TextStyle(fontSize: 14, color: cs.onSurface),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            child: Row(
              children: [
                SizedBox(
                  width: 62,
                  child: Text('角色', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
                ),
                Expanded(
                  child: SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'system', label: Text('system')),
                      ButtonSegment(value: 'user', label: Text('user')),
                      ButtonSegment(value: 'assistant', label: Text('assistant')),
                    ],
                    selected: <String>{_role == 'user' || _role == 'assistant' ? _role : 'system'},
                    onSelectionChanged: (set) => setState(() => _role = set.first),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Text(
              'system 进系统提示词；user/assistant 作为示例消息注入（需在窗口开启系统提示）',
              style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: TextField(
                controller: _ctrl,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                keyboardType: TextInputType.multiline,
                decoration: InputDecoration(
                  hintText: '这一条提示词的正文',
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
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: SizedBox(
                width: double.infinity,
                child: OutlinedButton.icon(
                  onPressed: _confirmDelete,
                  icon: Icon(Lucide.Trash2, size: 16, color: cs.error),
                  label: Text('删除条目', style: TextStyle(color: cs.error)),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: cs.error.withValues(alpha: 0.4)),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
