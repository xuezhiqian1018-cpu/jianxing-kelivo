import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/preset_item.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../theme/app_font_weights.dart';

/// 简星：预设管理（设置里添加/导入/删除，窗口里启用）。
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
        title: const Text('预设管理'),
        actions: [
          IconButton(
            tooltip: '导入酒馆预设',
            onPressed: _import,
            icon: const Icon(Lucide.FilePlus),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _import,
        tooltip: '导入酒馆预设',
        child: const Icon(Icons.add),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : _items.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Lucide.Layers, size: 44, color: cs.onSurfaceVariant),
                    const SizedBox(height: 16),
                    Text(
                      '还没有预设',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: AppFontWeights.emphasis,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '点右上角或右下角 + 导入酒馆预设 JSON，\n导入后在对话里可以启用。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 88),
              itemCount: _items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final item = _items[i];
                return Card(
                  child: ListTile(
                    leading: Icon(Lucide.Layers, color: cs.primary),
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
                  ),
                );
              },
            ),
    );
  }
}
