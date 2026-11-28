import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/preset_item.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../theme/app_font_weights.dart';

/// 简星：预设（设置里新建/导入/编辑，窗口里启用）。白灰黑，结构照世界书页。
class PresetManagerPage extends StatefulWidget {
  const PresetManagerPage({super.key});

  static const storageKey = 'jianxing.presets.v1';

  @override
  State<PresetManagerPage> createState() => _PresetManagerPageState();
}

class _PresetManagerPageState extends State<PresetManagerPage> {
  List<PresetItem> _items = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getStringList(PresetManagerPage.storageKey) ?? const [];
    _items = raw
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
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      PresetManagerPage.storageKey,
      _items.map((e) => jsonEncode(e.toJson())).toList(),
    );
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

  /// 手动新建/编辑预设：名称+系统提示词+温度+TopP。
  Future<void> _edit({PresetItem? existing, int? index}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final promptCtrl = TextEditingController(text: existing?.systemPrompt ?? '');
    final tempCtrl = TextEditingController(
      text: existing?.temperature?.toString() ?? '',
    );
    final topPCtrl = TextEditingController(
      text: existing?.topP?.toString() ?? '',
    );
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '新建预设' : '编辑预设'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: promptCtrl,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: '系统提示词',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: tempCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: '温度'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: topPCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Top P'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (result != true) return;
    final name = nameCtrl.text.trim().isEmpty ? '未命名预设' : nameCtrl.text.trim();
    final item = PresetItem(
      id: existing?.id ?? 'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: name,
      systemPrompt: promptCtrl.text,
      temperature: double.tryParse(tempCtrl.text.trim()),
      topP: double.tryParse(topPCtrl.text.trim()),
      rawJson: existing?.rawJson ?? '',
    );
    setState(() {
      if (index != null) {
        _items[index] = item;
      } else {
        _items.add(item);
      }
    });
    await _save();
    _toast('已保存');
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
            tooltip: '导入酒馆预设',
            onTap: _import,
          ),
          IosIconButton(
            icon: Lucide.Plus,
            minSize: 44,
            tooltip: '新建预设',
            onTap: () => _edit(),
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
                  Text('暂无预设', style: TextStyle(color: cs.onSurfaceVariant)),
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
                      item.systemPrompt.isEmpty ? '无系统提示词' : item.systemPrompt,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: '编辑预设',
                          icon: Icon(Lucide.Pencil, color: cs.onSurfaceVariant),
                          onPressed: () => _edit(existing: item, index: i),
                        ),
                        IconButton(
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
                      ],
                    ),
                    onTap: () => _edit(existing: item, index: i),
                  ),
                );
              },
            ),
    );
  }
}
