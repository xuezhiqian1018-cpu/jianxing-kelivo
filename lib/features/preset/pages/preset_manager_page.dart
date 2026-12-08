import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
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
  /// 简星 v1.18.7：列表页搜索关键词（按预设名过滤）。
  String _search = '';
  final _searchCtrl = TextEditingController();
  /// 折叠起来的分组名集合。默认全部展开。
  final Set<String> _collapsedGroups = <String>{};
  /// 当前窗口正在使用的预设 id（用于卡片高亮"使用中"）。
  String? _activePresetId;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load();
    _refreshActivePreset();
  }

  /// 读取当前窗口正在使用的预设 id，用于列表卡片"使用中"高亮。
  /// 拿不到会话/未应用预设时返回 null，不影响列表。
  void _refreshActivePreset() {
    try {
      final chat = context.read<ChatService>();
      final convId = chat.currentConversationId;
      if (convId == null || convId.isEmpty) return;
      final conv = chat.getConversation(convId);
      if (conv == null) return;
      final id = appliedPresetId(conv.extras);
      if (mounted && id != _activePresetId) setState(() => _activePresetId = id);
    } catch (_) {
      // 设置页单独打开、没有会话上下文时忽略。
    }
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

    // 简星 v1.27：旧预设一次性结构升级——只补缺失的「自定义注入时机板块」，
    // 用户正文/开关/删掉的条目一律不动；升级后回写主份+备份，下次不再重跑。
    var upgraded = false;
    final upgradedItems = items.map((it) {
      final u = PresetItem.upgradeStructure(it);
      if (!identical(u, it)) upgraded = true;
      return u;
    }).toList();
    if (upgraded) {
      items = upgradedItems;
      final encoded = items.map((e) => jsonEncode(e.toJson())).toList();
      await prefs.setStringList(PresetManagerPage.storageKey, encoded);
      await prefs.setStringList(PresetManagerPage.backupKey, encoded);
    }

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

  /// 简星 v1.28.1：导出预设——先弹选择框，可单选也可多选。
  /// 右上角那个「导出」入口就进这里：默认全选（等于原来的导出全部，
  /// 直接点「导出」就完事）；只想要一个就先点「全选/全不选」清空、再勾那一个。
  Future<void> _showPresetExportDialog() async {
    if (_items.isEmpty) {
      _toast('还没有预设可导出');
      return;
    }
    // 简星 v1.28.2：默认全不选。要全导就点「全选/全不选」一次全勾上，
    // 要个别就只勾那几个，避免一进来就整库勾上、误点导出。
    final picked = <int>{};
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return StatefulBuilder(
          builder: (ctx, setDlg) => AlertDialog(
            title: Row(
              children: [
                const Expanded(child: Text('选择要导出的预设')),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => Navigator.pop(ctx, false),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        '预设（${picked.length}/${_items.length}）',
                        style: const TextStyle(fontSize: 13),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setDlg(() {
                          if (picked.length == _items.length) {
                            picked.clear();
                          } else {
                            picked.addAll([
                              for (var i = 0; i < _items.length; i++) i,
                            ]);
                          }
                        }),
                        child: const Text('全选/全不选'),
                      ),
                    ],
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _items.length,
                      itemBuilder: (_, i) {
                        final item = _items[i];
                        final on = picked.contains(i);
                        return CheckboxListTile(
                          dense: true,
                          value: on,
                          title: Text(
                            item.name.trim().isEmpty ? '未命名预设' : item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                          subtitle: Text(
                            [
                              if (item.group.trim().isNotEmpty)
                                item.group.trim(),
                              '${item.enabledPromptCount}/${item.prompts.length} 条',
                            ].join(' · '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          onChanged: (v) => setDlg(() {
                            if (v == true) {
                              picked.add(i);
                            } else {
                              picked.remove(i);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  // 一个都没勾就提示，不关弹窗，避免点了没反应。
                  if (picked.isEmpty) {
                    _toast('请先勾选要导出的预设');
                    return;
                  }
                  Navigator.pop(ctx, true);
                },
                child: const Text('导出'),
              ),
            ],
          ),
        );
      },
    );
    if (confirmed != true || picked.isEmpty || !mounted) return;
    await _exportPresetIndices(picked.toList()..sort());
  }

  /// 把指定几个预设写成一个 json 文件并分享。
  /// 格式与本地三重备份一致（字符串数组，元素是 json 字符串），
  /// 所以本页导入、其他 App 的预设导入都认。
  Future<void> _exportPresetIndices(List<int> indices) async {
    final chosen = <PresetItem>[
      for (final i in indices)
        if (i >= 0 && i < _items.length) _items[i],
    ];
    if (chosen.isEmpty) return;
    try {
      final encoded = chosen.map((e) => jsonEncode(e.toJson())).toList();
      final content = jsonEncode(encoded);
      final dir = await getTemporaryDirectory();
      final String fileName;
      if (chosen.length == 1) {
        final rawName = chosen.first.name.trim().isEmpty
            ? '未命名预设'
            : chosen.first.name.trim();
        final safeName = rawName.replaceAll(RegExp(r'[\\/:*?"<>|\s]+'), '_');
        fileName = '简星预设-$safeName.json';
      } else {
        fileName =
            '简星预设-${chosen.length}个-'
            '${DateTime.now().millisecondsSinceEpoch}.json';
      }
      final file = File('${dir.path}/$fileName');
      await file.writeAsString(content);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
      _toast('已导出 ${chosen.length} 个预设');
    } catch (e) {
      _toast('导出失败：$e');
    }
  }

  /// 从文件内容解析预设：兼容简星自身导出格式（JSON 数组，含 prompts 字段）
  /// 与小手机格式（blocks）。按 id 去重，已存在的跳过。
  List<PresetItem> _parseImport(String content) {
    final out = <PresetItem>[];
    try {
      final decoded = jsonDecode(content);
      if (decoded is List) {
        // 简星自身导出 / 备份：每个元素是 json 字符串或含 prompts 的 map。
        for (final e in decoded) {
          try {
            final Map<String, dynamic> m;
            if (e is String) {
              m = Map<String, dynamic>.from(jsonDecode(e) as Map);
            } else if (e is Map) {
              m = Map<String, dynamic>.from(e);
            } else {
              continue;
            }
            if (m.containsKey('prompts')) {
              out.add(PresetItem.fromJson(m));
            }
          } catch (_) {}
        }
      }
    } catch (_) {}
    if (out.isEmpty) {
      // 小手机 / 酒馆格式回退。
      try {
        out.addAll(PresetItem.parseTavern(content, 'preset'));
      } catch (_) {}
    }
    return out;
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
      final imported = _parseImport(content);
      if (imported.isEmpty) {
        _toast('没有识别到预设内容');
        return;
      }
      final existing = _items.map((e) => e.id).toSet();
      final fresh = imported.where((e) => !existing.contains(e.id)).toList();
      if (fresh.isEmpty) {
        _toast('这些预设都已存在，未重复导入');
        return;
      }
      setState(() => _items.addAll(fresh));
      await _save();
      _toast('已导入 ${fresh.length} 个预设');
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

  /// 列表卡片铅笔：改预设名与分组。
  Future<void> _editMeta(int index) async {
    final item = _items[index];
    final nameCtrl = TextEditingController(text: item.name);
    final groupCtrl = TextEditingController(text: item.group);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('编辑预设'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: '名称'),
            ),
            TextField(
              controller: groupCtrl,
              decoration: const InputDecoration(
                labelText: '分组（留空＝未分组）',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok == true) {
      final name = nameCtrl.text.trim();
      final group = groupCtrl.text.trim();
      setState(() {
        _items[index] = item.copyWith(
          name: name.isEmpty ? item.name : name,
          group: group,
        );
      });
      await _save();
    }
  }

  Future<void> _create() async {
    final preset = PresetItem(
      id: 'custom_${DateTime.now().microsecondsSinceEpoch}',
      name: '新预设',
      // 简星 v1.22：新建预设默认带整套自定义注入板块结构。
      prompts: PresetItem.defaultNewPresetPrompts(),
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

  /// 删除预设（确认弹窗）。
  Future<void> _deletePreset(int index) async {
    final item = _items[index];
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除预设'),
        content: Text('确定删除「${item.name}」？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('删除')),
        ],
      ),
    );
    if (ok == true) {
      setState(() => _items.removeAt(index));
      await _save();
    }
  }

  /// 搜索过滤后的预设（保留原索引，供编辑/删除定位）。
  List<int> get _filteredIndices {
    final q = _search.trim().toLowerCase();
    final out = <int>[];
    for (var i = 0; i < _items.length; i++) {
      if (q.isEmpty || _items[i].name.toLowerCase().contains(q)) out.add(i);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('预设'),
        actions: [
          // 右上角胶囊「导出」——导出全部预设。
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: ActionChip(
              avatar: Icon(Lucide.Download, size: 14, color: cs.onSurfaceVariant),
              label: Text('导出', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              onPressed: _showPresetExportDialog,
              shape: StadiumBorder(side: BorderSide(color: cs.outlineVariant.withValues(alpha: .10))),
              backgroundColor: cs.surfaceContainerLowest,
              visualDensity: VisualDensity.compact,
            ),
          ),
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
          : Column(
              children: [
                // 顶部搜索框（按预设名过滤）。
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (v) => setState(() => _search = v),
                    decoration: InputDecoration(
                      hintText: '搜索预设',
                      hintStyle: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                      prefixIcon: Icon(Lucide.Search, size: 16, color: cs.onSurfaceVariant),
                      filled: true,
                      fillColor: cs.surfaceContainerLowest,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                      contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 12),
                    ),
                    style: TextStyle(fontSize: 13, color: cs.onSurface),
                  ),
                ),
                Expanded(
                  child: _items.isEmpty
                      ? Center(
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Lucide.Layers, size: 52, color: cs.onSurfaceVariant.withValues(alpha: .5)),
                              const SizedBox(height: 12),
                              Text('暂无预设', style: TextStyle(color: cs.onSurfaceVariant)),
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
                      : _buildGroupedList(cs),
                ),
              ],
            ),
    );
  }

  /// 分组折叠列表：按 group 分组，组名·数量；卡片紧凑一行；当前项高亮"使用中"。
  Widget _buildGroupedList(ColorScheme cs) {
    final indices = _filteredIndices;
    if (indices.isEmpty) {
      return Center(
        child: Text('没有匹配的预设', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
      );
    }
    // 按分组聚合，保持首次出现顺序；空组名归到"未分组"并排最后。
    final groups = <String, List<int>>{};
    for (final i in indices) {
      final g = _items[i].group.trim().isEmpty ? '未分组' : _items[i].group.trim();
      groups.putIfAbsent(g, () => <int>[]).add(i);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        if (a == '未分组') return 1;
        if (b == '未分组') return -1;
        return a.compareTo(b);
      });

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
      itemCount: keys.length,
      itemBuilder: (_, gi) {
        final g = keys[gi];
        final idxs = groups[g]!;
        final collapsed = _collapsedGroups.contains(g);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 分组标题：组名 · 数量，可点折叠。
            InkWell(
              onTap: () => setState(() {
                if (collapsed) {
                  _collapsedGroups.remove(g);
                } else {
                  _collapsedGroups.add(g);
                }
              }),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                child: Row(
                  children: [
                    Icon(
                      collapsed ? Lucide.ChevronRight : Lucide.ChevronDown,
                      size: 14,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '$g · ${idxs.length}',
                      style: TextStyle(fontSize: 13, fontWeight: AppFontWeights.emphasis, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
            ),
            if (!collapsed)
              ...idxs.map((i) => _presetCard(cs, i)),
            const SizedBox(height: 6),
          ],
        );
      },
    );
  }

  /// 单个预设紧凑卡片。
  Widget _presetCard(ColorScheme cs, int i) {
    final item = _items[i];
    final active = item.id.isNotEmpty && item.id == _activePresetId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: IosCardPress(
        baseColor: active ? cs.surfaceContainerHighest : cs.surface,
        borderRadius: BorderRadius.circular(12),
        onTap: () => _openDetail(i),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, fontWeight: AppFontWeights.emphasis, color: cs.onSurface),
                          ),
                        ),
                        if (active) ...[
                          const SizedBox(width: 6),
                          Text('使用中', style: TextStyle(fontSize: 10, color: cs.primary)),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '已启用 ${item.enabledPromptCount}/${item.prompts.length} 条 · ${item.paramCount} 项参数',
                      style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 4),
              IosIconButton(
                icon: Lucide.Trash2,
                size: 14,
                color: cs.error,
                tooltip: '删除预设',
                onTap: () => _deletePreset(i),
              ),
            ],
          ),
        ),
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
  /// 简星 v1.23：预设级正则（仅本预设生效）。
  late List<PresetRegexRule> _regexRules =
      List<PresetRegexRule>.from(widget.preset.regexRules);
  /// 简星 v1.23：思维链正文输入框（持久 controller，避免 rebuild 丢字）。
  /// v1.27.6：思维链只保留这一个正文位置——框里就是预设正文本身（content），
  /// 旧的 thinkingCustom 若有内容则优先显示，兼容老数据。
  late final TextEditingController _thinkingCtrl = TextEditingController(
    text: () {
      final th = widget.preset.prompts.where((p) => p.markerKey == 'thinking');
      if (th.isEmpty) return '';
      final p = th.first;
      return p.thinkingCustom.trim().isNotEmpty
          ? p.thinkingCustom
          : p.content;
    }(),
  );
  /// 简星 v1.18.7：条目搜索（名称 + 正文 + 备注实时过滤）。
  String _search = '';
  final _searchCtrl = TextEditingController();
  /// 多选：记录选中条目的 identifier（不用索引，增删排序后仍稳定）。
  final Set<String> _selectedIds = <String>{};
  /// 简星 v1.19：多级选中模式（点「多选（从这条开始）」进入）。
  bool _multiSelectMode = false;
  /// 简星 v1.19：当前展开正文框的条目 identifier 集合（可多条同时展开）。
  /// v1.27.6：思维链不再默认展开——它自己的正文就显示在下方唯一那个输入框里，
  /// 否则会出现「上面一个只读正文框 + 下面一个输入框」两个正文位置。
  late final Set<String> _expandedIds = <String>{};
  /// 简星 v1.19：每条正文框自定义高度（拖右下角斜线调整），key=identifier。
  final Map<String, double> _bodyHeights = <String, double>{};
  /// 简星 v1.19：撤销栈——保存每次改动前的整份条目快照（最多 40 步）。
  final List<List<PresetPrompt>> _undoStack = <List<PresetPrompt>>[];
  /// 简星 v1.19：参数区是否展开（「生成参数（空 = 跟随全局）」一行点开）。
  bool _paramsExpanded = false;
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
    _searchCtrl.dispose();
    _tempCtrl.dispose();
    _topPCtrl.dispose();
    _topKCtrl.dispose();
    _repCtrl.dispose();
    _freqCtrl.dispose();
    _presCtrl.dispose();
    _maxTokCtrl.dispose();
    _maxCtxCtrl.dispose();
    _thinkingCtrl.dispose();
    super.dispose();
  }

  // ——— 简星 v1.19：卡片式编辑页的真实功能 ———

  /// 改动前压栈，供「撤销」回退（保留 40 步）。
  void _pushUndo() {
    _undoStack.add(List<PresetPrompt>.from(_prompts));
    if (_undoStack.length > 40) _undoStack.removeAt(0);
  }

  /// 撤销上一步：恢复最近一次改动前的整份条目。
  void _undo() {
    if (_undoStack.isEmpty) {
      _toast('没有可撤销的操作');
      return;
    }
    setState(() => _prompts = _undoStack.removeLast());
  }

  /// 展开/收起某条正文框。
  void _toggleExpand(String identifier) {
    setState(() {
      if (_expandedIds.contains(identifier)) {
        _expandedIds.remove(identifier);
      } else {
        _expandedIds.add(identifier);
      }
    });
  }

  void _expandAll() {
    setState(() => _expandedIds.addAll(_prompts.map((p) => p.identifier)));
  }

  void _collapseAll() {
    setState(() => _expandedIds.clear());
  }

  /// 复制条目成「（副本）」，插在其下方。
  void _duplicatePrompt(int index) {
    _pushUndo();
    setState(() {
      final src = _prompts[index];
      final copy = src.copyWith(
        identifier: 'custom_${DateTime.now().microsecondsSinceEpoch}',
        name: '${src.name}（副本）',
      );
      _prompts.insert(index + 1, copy);
    });
    _toast('已生成副本');
  }

  /// v1.27.4：第一个「尾部板块」的下标；没有尾部板块就是列表长度。
  /// 新增板块一律落在这里，保证新板块在尾部板块上方，不会混进尾部板块区。
  int _firstTailIndex() {
    final i = _prompts.indexWhere((p) => p.tailLocked);
    return i < 0 ? _prompts.length : i;
  }

  /// 在指定位置下方插入空白板块（分组用 role=group，正文不进注入）。
  void _insertBlank(int index, {bool group = false}) {
    _pushUndo();
    final id = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final blank = PresetPrompt(
      identifier: id,
      name: group ? '新分组' : '新板块',
      content: '',
      role: group ? 'group' : 'system',
      enabled: true,
    );
    setState(() {
      final tailAt = _firstTailIndex();
      // 插到列表末尾、或插点会越过尾部板块区 → 改成插在尾部板块之前。
      final at = (index + 1 >= tailAt) ? tailAt : index + 1;
      _prompts.insert(at.clamp(0, _prompts.length), blank);
      _expandedIds.add(id);
    });
  }

  /// 末尾新增板块（底部虚线「新增板块」按钮）。
  void _appendBlank() => _insertBlank(_prompts.length - 1);

  /// 写备注：改某条的 note。
  Future<void> _editNote(int index) async {
    final ctrl = TextEditingController(text: _prompts[index].note);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('写备注'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 3,
          decoration: const InputDecoration(hintText: '给这个板块写点备注'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (ok == true && mounted) {
      _pushUndo();
      setState(() {
        _prompts[index] = _prompts[index].copyWith(note: ctrl.text.trim());
      });
    }
  }

  /// 位置下拉：按顺序 / 历史深度 / 对话末尾 三选一。
  Future<void> _pickPosition(int index) async {
    final p = _prompts[index];
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('位置'),
        children: PresetPrompt.positionOptions.map((opt) {
          final on = p.position == opt;
          return SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, opt),
            child: Row(
              children: [
                Text(opt, style: const TextStyle(fontSize: 15)),
                const Spacer(),
                if (on)
                  Icon(Icons.radio_button_checked, size: 18, color: Theme.of(ctx).colorScheme.primary)
                else
                  Icon(Icons.radio_button_unchecked, size: 18, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ],
            ),
          );
        }).toList(),
      ),
    );
    if (picked != null && picked != p.position && mounted) {
      _pushUndo();
      setState(() => _prompts[index] = p.copyWith(position: picked));
    }
  }

  /// 角色下拉：system / user / assistant 三选一。
  Future<void> _pickRole(int index) async {
    final p = _prompts[index];
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('角色'),
        children: ['system', 'user', 'assistant'].map((opt) {
          final on = p.role == opt;
          return SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, opt),
            child: Row(
              children: [
                Text(opt, style: const TextStyle(fontSize: 15)),
                const Spacer(),
                if (on)
                  Icon(Icons.radio_button_checked, size: 18, color: Theme.of(ctx).colorScheme.primary)
                else
                  Icon(Icons.radio_button_unchecked, size: 18, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ],
            ),
          );
        }).toList(),
      ),
    );
    if (picked != null && picked != p.role && mounted) {
      _pushUndo();
      setState(() => _prompts[index] = p.copyWith(
        role: picked,
        systemPrompt: picked == 'system',
      ));
    }
  }

  /// 思维链来源下拉：跟随全局 / 自定义。
  Future<void> _pickThinkingMode(int index) async {
    final p = _prompts[index];
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('思维链来源'),
        children: PresetPrompt.thinkingModes.map((opt) {
          final on = p.thinkingMode == opt;
          return SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, opt),
            child: Row(
              children: [
                Text(opt, style: const TextStyle(fontSize: 15)),
                const Spacer(),
                if (on)
                  Icon(Icons.radio_button_checked, size: 18, color: Theme.of(ctx).colorScheme.primary)
                else
                  Icon(Icons.radio_button_unchecked, size: 18, color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ],
            ),
          );
        }).toList(),
      ),
    );
    if (picked != null && picked != p.thinkingMode && mounted) {
      _pushUndo();
      setState(() => _prompts[index] = p.copyWith(thinkingMode: picked));
    }
  }

  /// 0631：正则区——新建/编辑一条正则（仅本预设生效）。
  Future<void> _editRegex(int index) async {
    final isNew = index < 0;
    final cur = isNew
        ? const PresetRegexRule(id: '', name: '')
        : _regexRules[index];
    final nameCtrl = TextEditingController(text: cur.name);
    final patternCtrl = TextEditingController(text: cur.pattern);
    final replCtrl = TextEditingController(text: cur.replacement);
    final flagsCtrl = TextEditingController(text: cur.flags);
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isNew ? '添加正则' : '编辑正则'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: const InputDecoration(hintText: '规则名'), autofocus: true),
              const SizedBox(height: 8),
              TextField(controller: patternCtrl, decoration: const InputDecoration(hintText: '匹配正则'), maxLines: 3),
              const SizedBox(height: 8),
              TextField(controller: replCtrl, decoration: const InputDecoration(hintText: r'替换为（支持 $1 捕获组）'), maxLines: 3),
              const SizedBox(height: 8),
              TextField(controller: flagsCtrl, decoration: const InputDecoration(hintText: '标志（如 gi，可空）')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('保存')),
        ],
      ),
    );
    if (result == true && mounted) {
      final rule = PresetRegexRule(
        id: cur.id.isEmpty
            ? 'rx_${DateTime.now().microsecondsSinceEpoch}'
            : cur.id,
        name: nameCtrl.text.trim(),
        pattern: patternCtrl.text,
        replacement: replCtrl.text,
        flags: flagsCtrl.text.trim(),
        enabled: cur.enabled,
        applyOnDisplay: cur.applyOnDisplay,
        applyOnPrompt: cur.applyOnPrompt,
        role: cur.role,
        scene: cur.scene,
        order: cur.order,
      );
      setState(() {
        if (isNew) {
          _regexRules.add(rule);
        } else {
          _regexRules[index] = rule;
        }
      });
    }
    nameCtrl.dispose();
    patternCtrl.dispose();
    replCtrl.dispose();
    flagsCtrl.dispose();
  }

  /// 卡片「…」菜单：多选（从这条开始）/在下方新建空白板块/在下方新建分组/写备注/删除。
  Future<void> _showCardMenu(int index) async {
    final cs = Theme.of(context).colorScheme;
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _sheetAction(ctx, Lucide.ListChecks, '多选（从这条开始）', 'multi'),
            _sheetAction(ctx, Lucide.Plus, '在下方新建空白板块', 'blank'),
            _sheetAction(ctx, Lucide.FolderPlus, '在下方新建分组', 'group'),
            _sheetAction(ctx, Lucide.Copy, '复制此板块', 'copy'),
            _sheetAction(ctx, Lucide.FileText, '写备注', 'note'),
            _sheetAction(
              ctx, Lucide.Trash2, '删除', 'delete',
              color: cs.error,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'multi':
        setState(() {
          _multiSelectMode = true;
          _selectedIds.addAll(_prompts.skip(index).map((p) => p.identifier));
        });
        break;
      case 'blank':
        _insertBlank(index);
        break;
      case 'group':
        _insertBlank(index, group: true);
        break;
      case 'copy':
        _duplicatePrompt(index);
        break;
      case 'note':
        _editNote(index);
        break;
      case 'delete':
        _pushUndo();
        setState(() => _prompts.removeAt(index));
        break;
    }
  }

  /// 导出板块弹窗：全选/全不选 + 勾选列表 + 底部导出。
  Future<void> _showExportDialog() async {
    final picked = <String>{};
    await showDialog<bool>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlg) => AlertDialog(
            title: Row(
              children: [
                const Expanded(child: Text('选择要导出的板块/正则')),
                IconButton(
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => Navigator.pop(ctx, false),
                ),
              ],
            ),
            content: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text('板块（${picked.length}/${_prompts.length}）',
                          style: const TextStyle(fontSize: 13)),
                      const Spacer(),
                      TextButton(
                        onPressed: () => setDlg(() {
                          if (picked.length == _prompts.length) {
                            picked.clear();
                          } else {
                            picked.addAll(_prompts.map((p) => p.identifier));
                          }
                        }),
                        child: const Text('全选/全不选'),
                      ),
                    ],
                  ),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: _prompts.length,
                      itemBuilder: (_, i) {
                        final p = _prompts[i];
                        final on = picked.contains(p.identifier);
                        return CheckboxListTile(
                          dense: true,
                          value: on,
                          title: Text(
                            p.name.isEmpty ? '条目' : p.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13),
                          ),
                          secondary: p.note.trim().isEmpty
                              ? null
                              : const Text('备注', style: TextStyle(fontSize: 10)),
                          onChanged: (v) => setDlg(() {
                            if (v == true) {
                              picked.add(p.identifier);
                            } else {
                              picked.remove(p.identifier);
                            }
                          }),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, picked.isNotEmpty),
                child: const Text('导出'),
              ),
            ],
          ),
        );
      },
    );
    if (picked.isEmpty || !mounted) return;
    final selected = _prompts
        .where((p) => picked.contains(p.identifier))
        .map((p) => p.toJson())
        .toList();
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/简星板块-${DateTime.now().millisecondsSinceEpoch}.json');
      await file.writeAsString(jsonEncode(selected));
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
      _toast('已导出 ${selected.length} 个板块');
    } catch (e) {
      _toast('导出失败：$e');
    }
  }

  PresetItem _buildPreset() => PresetItem(
    id: widget.preset.id,
    name: _name.trim().isEmpty ? '未命名预设' : _name.trim(),
    group: widget.preset.group,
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
    regexRules: _regexRules,
    // v1.27.6：必须带上结构升级标记，否则保存后归 0，下次启动会把
    // 用户手动拖过的顺序再按源文件重排一遍（看起来像「又没回原位」）。
    structUpgrade: widget.preset.structUpgrade,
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
    _pushUndo();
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
  /// 简星 v1.21.3 修复（关键）：Flutter 3.47 的 onReorderItem 只在「放下动画完成后」
  /// 调用一次，此刻 _prompts 仍是拖动前的原始顺序、newIndex 已是去掉被拖项后的
  /// 目标位置。因此整组移动必须且只能在这里做一次。
  /// 上一版误把聚拢放在 onReorderEnd（它在 onReorderItem 之前触发），随后
  /// onReorderItem 又单条移动一次，两次改数据互相覆盖 → 看着像没修。
  void _reorderPrompt(int oldIndex, int newIndex) {
    _pushUndo();
    setState(() {
      if (oldIndex == newIndex || newIndex < 0 || newIndex >= _prompts.length) return;
      final draggedId = _prompts[oldIndex].identifier;
      final dragged = _prompts[oldIndex];

      // 简星 v1.22：尾部板块位置锁定——不参与拖动，普通板块也不得越过尾部区起点。
      final tailStart = _prompts.indexWhere((p) => p.tailLocked);
      if (dragged.tailLocked) return;
      if (tailStart >= 0 && newIndex >= tailStart) {
        newIndex = tailStart - 1;
      }
      if (newIndex < 0 || newIndex == oldIndex) return;

      // 多选整组拖动：被拖的是选中条目且选中不止一条 → 整组一起移动。
      if (_selectedIds.contains(draggedId) && _selectedIds.length > 1) {
        // 此刻 _prompts 还是原始顺序，直接按它取组，组内次序天然保持。
        final moving = _prompts.where((p) => _selectedIds.contains(p.identifier)).toList();
        final rest = _prompts.where((p) => !_selectedIds.contains(p.identifier)).toList();
        // newIndex 前未选中的条目数 = 整组在「去掉选中项后的列表」里的插入点。
        final insertAt = _prompts
            .sublist(0, newIndex)
            .where((p) => !_selectedIds.contains(p.identifier))
            .length;
        final at = insertAt.clamp(0, rest.length);
        _prompts
          ..clear()
          ..addAll(rest)
          ..insertAll(at, moving);
        return;
      }

      final item = _prompts.removeAt(oldIndex);
      _prompts.insert(newIndex, item);
    });
  }

  /// 简星 v1.18.7：搜索过滤后的条目（名称 + 正文）。
  List<PresetPrompt> get _visiblePrompts {
    final q = _search.trim().toLowerCase();
    if (q.isEmpty) return _prompts;
    return _prompts
        .where(
          (p) =>
              p.name.toLowerCase().contains(q) ||
              p.content.toLowerCase().contains(q) ||
              p.note.toLowerCase().contains(q),
        )
        .toList();
  }

  void _toggleSelect(String identifier) {
    setState(() {
      if (_selectedIds.contains(identifier)) {
        _selectedIds.remove(identifier);
      } else {
        _selectedIds.add(identifier);
      }
    });
  }

  void _selectAll() {
    setState(() {
      final visible = _visiblePrompts.map((p) => p.identifier).toSet();
      // 当前可见全部已选则取消，否则全选可见。
      if (visible.every(_selectedIds.contains)) {
        _selectedIds.removeAll(visible);
      } else {
        _selectedIds.addAll(visible);
      }
    });
  }

  /// 把选中条目作为一整组移动：置顶/置底，或整体上下移一位。
  void _moveSelected(String op) {
    _pushUndo();
    setState(() {
      final sel = _prompts.where((p) => _selectedIds.contains(p.identifier)).toList();
      if (sel.isEmpty) return;
      if (op == 'top' || op == 'bottom') {
        final rest = _prompts.where((p) => !_selectedIds.contains(p.identifier)).toList();
        _prompts = op == 'top' ? [...sel, ...rest] : [...rest, ...sel];
        return;
      }
      final list = List<PresetPrompt>.from(_prompts);
      if (op == 'up') {
        for (var i = 1; i < list.length; i++) {
          if (_selectedIds.contains(list[i].identifier) &&
              !_selectedIds.contains(list[i - 1].identifier)) {
            final t = list[i];
            list[i] = list[i - 1];
            list[i - 1] = t;
          }
        }
      } else if (op == 'down') {
        for (var i = list.length - 2; i >= 0; i--) {
          if (_selectedIds.contains(list[i].identifier) &&
              !_selectedIds.contains(list[i + 1].identifier)) {
            final t = list[i];
            list[i] = list[i + 1];
            list[i + 1] = t;
          }
        }
      }
      _prompts = list;
    });
  }

  /// 导出选中的板块为一个 json 文件（简星条目格式，可被本页导入追加）。
  Future<void> _exportSelected() async {
    final selected = _prompts
        .where((p) => _selectedIds.contains(p.identifier))
        .map((p) => p.toJson())
        .toList();
    if (selected.isEmpty) {
      _toast('请先勾选条目');
      return;
    }
    try {
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}/简星板块-${DateTime.now().millisecondsSinceEpoch}.json',
      );
      await file.writeAsString(jsonEncode(selected));
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path)]));
      _toast('已导出 ${selected.length} 个板块');
    } catch (e) {
      _toast('导出失败：$e');
    }
  }

  /// 导入板块：读 json（条目数组 / {blocks} / {prompts}），追加到末尾，不覆盖。
  Future<void> _importPrompts() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (result == null || result.files.isEmpty) return;
      final path = result.files.single.path;
      if (path == null) return;
      final content = await File(path).readAsString();
      final decoded = jsonDecode(content);
      dynamic rawList = decoded;
      if (decoded is Map) {
        rawList = decoded['blocks'] ?? decoded['prompts'] ?? decoded['items'];
      }
      if (rawList is! List) {
        _toast('文件里没有可识别的板块');
        return;
      }
      final existing = _prompts.map((p) => p.identifier).toSet();
      var added = 0;
      final next = List<PresetPrompt>.from(_prompts);
      for (final e in rawList) {
        if (e is! Map) continue;
        var p = PresetPrompt.fromJson(Map<String, dynamic>.from(e));
        // identifier 冲突则加后缀，避免拖拽 key 重复。
        var id = p.identifier;
        var n = 2;
        while (existing.contains(id)) {
          id = '${p.identifier}_$n';
          n++;
        }
        existing.add(id);
        next.add(p.copyWith(identifier: id));
        added++;
      }
      if (added == 0) {
        _toast('没有可导入的板块');
        return;
      }
      _pushUndo();
      setState(() => _prompts = next);
      _toast('已追加 $added 个板块');
    } catch (e) {
      _toast('导入失败：$e');
    }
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
      _pushUndo();
      setState(() {
        final item = PresetPrompt(
          identifier: 'custom_${DateTime.now().microsecondsSinceEpoch}',
          name: nameCtrl.text.trim().isEmpty ? '新条目' : nameCtrl.text.trim(),
          content: '',
          role: 'system',
          enabled: true,
        );
        // v1.27.4：新增条目插在尾部板块上方，不落进尾部板块区。
        final tailAt = _firstTailIndex();
        _prompts.insert(tailAt.clamp(0, _prompts.length), item);
      });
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
                border: UnderlineInputBorder(borderSide: BorderSide(color: cs.outlineVariant.withValues(alpha: .10))),
              ),
              style: TextStyle(fontSize: 13, color: cs.onSurface),
            ),
          ),
        ],
      ),
    );
  }

  /// 简星 v1.18.7：单个条目行（勾选框 + 拖动手柄 + 名称/正文 + 小开关）。
  /// [listIndex] 为可见列表索引（拖拽用），[realIndex] 为 _prompts 真实索引（编辑/开关用）。
  Widget _sheetAction(
    BuildContext context,
    IconData icon,
    String label,
    String value, {
    Color? color,
  }) {
    final cs = Theme.of(context).colorScheme;
    final tint = color ?? cs.onSurface;
    return ListTile(
      leading: Icon(icon, size: 20, color: tint),
      title: Text(label, style: TextStyle(fontSize: 14, color: tint)),
      onTap: () => Navigator.pop(context, value),
    );
  }

  Widget _pillButton(BuildContext context, String label, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border.all(color: cs.outlineVariant.withValues(alpha: .10)),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: cs.onSurface)),
            const SizedBox(width: 4),
            Icon(Lucide.ChevronDown, size: 12, color: cs.onSurfaceVariant),
          ],
        ),
      ),
    );
  }

  Widget _promptTile(
    BuildContext context,
    PresetPrompt p,
    int realIndex, {
    required bool draggable,
    required int listIndex,
  }) {
    final cs = Theme.of(context).colorScheme;
    // 卡片描边用淡灰，不用 monochrome 主题的纯黑 outlineVariant。
    final cardBorder = cs.outlineVariant.withValues(alpha: .10);
    final selected = _selectedIds.contains(p.identifier);
    final expanded = _expandedIds.contains(p.identifier);

    // 简星 v1.22：尾部板块位置锁定，不可拖动。
    final canDrag = draggable && !p.tailLocked;
    // 0631 p1：尾部板块（位置锁定）左侧没有拖拽手柄，普通板块才有。
    final grip = p.tailLocked
        ? const SizedBox(width: 0)
        : canDrag
            ? ReorderableDragStartListener(
                index: listIndex,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: Icon(Lucide.GripVertical, size: 14, color: cs.onSurfaceVariant),
                ),
              )
            : Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Icon(
                  Lucide.Lock,
                  size: 13,
                  color: cs.onSurfaceVariant.withValues(alpha: .4),
                ),
              );

    // 0631：「⇅对话上下文」独立插入点卡片——无 role 下拉、无开关，只有更多按钮。
    // 排在它下面的尾部板块会作为独立消息发到历史之后。
    if (p.markerKey == 'context') {
      return Padding(
        key: ValueKey('preset-prompt-${p.identifier}'),
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainerHighest.withValues(alpha: .6),
            border: Border.all(color: cardBorder),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 11, 8, 11),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Lucide.ChevronsUpDown, size: 16, color: cs.onSurfaceVariant),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '对话上下文',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: AppFontWeights.emphasis,
                          color: cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        p.note.trim().isEmpty
                            ? '历史消息插入点。排在它下面的板块会作为独立消息发到历史之后'
                            : p.note,
                        style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant, height: 1.45),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                GestureDetector(
                  onTap: () => _showCardMenu(realIndex),
                  child: Container(
                    width: 30,
                    height: 30,
                    decoration: BoxDecoration(
                      border: Border.all(color: cardBorder),
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(Lucide.Ellipsis, size: 16, color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Padding(
      key: ValueKey('preset-prompt-${p.identifier}'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Container(
        decoration: BoxDecoration(
          color: selected ? cs.surfaceContainerHighest : cs.surface,
          border: Border.all(color: cardBorder),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(11),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  if (_multiSelectMode)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _toggleSelect(p.identifier),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Icon(
                          selected ? Lucide.CheckSquare : Lucide.Square,
                          size: 16,
                          color: selected ? cs.primary : cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  grip,
                  const SizedBox(width: 2),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: p.enabled ? cs.primary : cs.outlineVariant,
                    ),
                  ),
                  const SizedBox(width: 8),
                  // 0631：名称 + 说明小字直接显示在卡片上，点名称展开正文。
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      // 普通正文板块 + 文风 + 思维链可点进去编辑正文；
                      // 其余注入时机结构板块（越狱/高深度/对话指令/输出格式等）不可编辑。
                      onTap: (!PresetItem.markerAnchors.containsKey(p.markerKey) ||
                              p.markerKey == 'prose' ||
                              p.markerKey == 'thinking')
                          ? () => _toggleExpand(p.identifier)
                          : null,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            p.name.isEmpty ? '条目' : p.name,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: AppFontWeights.emphasis,
                              color: cs.onSurface,
                            ),
                          ),
                          // 0631：板块下面的说明小字完整显示（截图里文风/对话上下文都是多行），不截断。
                          if (p.note.trim().isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              p.note,
                              style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant, height: 1.35),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  // 0631 p1：尾部板块（位置锁定）没有 role 下拉，只有锁/开关。
                  if (!p.tailLocked) ...[
                    const SizedBox(width: 4),
                    _pillButton(
                      context,
                      p.role == 'group' ? '分组' : p.role,
                      () => _pickRole(realIndex),
                    ),
                  ],
                  // 0631：文风是「锁但可点进去编辑」，带一个 > 箭头。
                  // 思维链不带此箭头——它是开关，编辑靠下面挂的输入框。
                  if (p.markerKey == 'prose') ...[
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () => _toggleExpand(p.identifier),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          border: Border.all(color: cardBorder),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          expanded ? Lucide.ChevronDown : Lucide.ChevronRight,
                          size: 16,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  // 简星 v1.22：「输出格式」等不可关板块只显示锁，不给开关。
                  if (p.cannotDisable)
                    SizedBox(
                      width: 38,
                      height: 22,
                      child: Center(
                        child: Icon(
                          Lucide.Lock,
                          size: 15,
                          color: cs.onSurfaceVariant.withValues(alpha: .6),
                        ),
                      ),
                    )
                  else
                    SizedBox(
                      width: 38,
                      height: 22,
                      child: Center(
                        child: Transform.scale(
                          scale: 0.62,
                          child: Switch(
                            value: p.enabled,
                            onChanged: (v) {
                              _pushUndo();
                              setState(() => _prompts[realIndex] = p.copyWith(enabled: v));
                            },
                          ),
                        ),
                      ),
                    ),
                  // 0631 p1：尾部板块（位置锁定）没有「更多」按钮。
                  if (!p.tailLocked) ...[
                    const SizedBox(width: 4),
                    GestureDetector(
                      onTap: () => _showCardMenu(realIndex),
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          border: Border.all(color: cardBorder),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(Lucide.Ellipsis, size: 16, color: cs.onSurfaceVariant),
                      ),
                    ),
                  ],
                ],
              ),
              // 思维链不在上面再挂只读正文框：它的正文只显示在下方那个输入框里
              // （v1.27.6：去掉「两个正文位置」）。
              if (expanded && p.markerKey != 'thinking') ...[
                const SizedBox(height: 10),
                Stack(
                  children: [
                    GestureDetector(
                      onTap: () => _editPrompt(realIndex),
                      child: Container(
                        width: double.infinity,
                        height: _bodyHeights[p.identifier] ?? 96,
                        padding: const EdgeInsets.fromLTRB(11, 10, 22, 14),
                        clipBehavior: Clip.antiAlias,
                        decoration: BoxDecoration(
                          color: cs.surface,
                          border: Border.all(color: cardBorder),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        // 正文可上下滑动查看，长文本不被截断；右下角斜线仍可拖动调整框高。
                        child: SingleChildScrollView(
                          scrollDirection: Axis.vertical,
                          physics: const ClampingScrollPhysics(),
                          child: Text(
                            p.content.trim().isEmpty ? '（空，点进去写正文）' : p.content.trim(),
                            style: TextStyle(fontSize: 12, color: cs.onSurface, height: 1.6),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragUpdate: (d) {
                          setState(() {
                            final cur = _bodyHeights[p.identifier] ?? 96;
                            final next = (cur + d.delta.dy).clamp(64.0, 360.0).toDouble();
                            _bodyHeights[p.identifier] = next;
                          });
                        },
                        child: SizedBox(
                          width: 13,
                          height: 13,
                          child: CustomPaint(
                            painter: _ResizeGripPainter(
                              color: cs.onSurfaceVariant.withValues(alpha: .45),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              // 0631：思维链下挂「跟随全局」下拉 + 自定义内容输入框（非空则覆盖预设正文）。
              if (p.markerKey == 'thinking') ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Text('思维链来源', style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant)),
                    const SizedBox(width: 8),
                    _pillButton(
                      context,
                      p.thinkingMode,
                      () => _pickThinkingMode(realIndex),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _thinkingCtrl,
                  onChanged: (v) {
                    // v1.27.6：这个框就是思维链正文本身，直接写 content；
                    // 顺手清掉旧的 thinkingCustom，避免两份正文互相覆盖。
                    final idx = _prompts.indexWhere((x) => x.markerKey == 'thinking');
                    if (idx >= 0) {
                      _prompts[idx] =
                          _prompts[idx].copyWith(content: v, thinkingCustom: '');
                    }
                  },
                  maxLines: 4,
                  decoration: InputDecoration(
                    hintText: '思维链正文（可用 {{char}}）',
                    hintStyle: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
                    filled: true,
                    fillColor: cs.surfaceContainerHighest.withValues(alpha: .5),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide.none,
                    ),
                    contentPadding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                  ),
                  style: TextStyle(fontSize: 12, color: cs.onSurface),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 0631：在第一个尾部板块上方插入「尾部板块（位置锁定，仅开关）」分区标题。
  Widget _tileWithSectionHeader(
    BuildContext context,
    PresetPrompt p,
    int realIndex, {
    required bool draggable,
    required int listIndex,
  }) {
    final cs = Theme.of(context).colorScheme;
    final isFirstTail = p.tailLocked &&
        _prompts.indexWhere((x) => x.tailLocked) ==
            _prompts.indexWhere((x) => x.identifier == p.identifier);
    final tile = _promptTile(
      context,
      p,
      realIndex,
      draggable: draggable,
      listIndex: listIndex,
    );
    if (!isFirstTail) return tile;
    return Column(
      key: ValueKey('preset-section-tail-$listIndex'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 2),
          child: Text(
            '尾部板块（位置锁定，仅开关）',
            style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
          ),
        ),
        tile,
      ],
    );
  }

  /// 0631：「正则（仅本预设生效）」区 +「+ 添加正则」虚线按钮。
  Widget _regexSection(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cardBorder = cs.outlineVariant.withValues(alpha: .10);
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 6),
      sliver: SliverToBoxAdapter(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
              child: Text(
                '正则（仅本预设生效）',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
            ...List.generate(_regexRules.length, (i) {
              final r = _regexRules[i];
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  decoration: BoxDecoration(
                    color: cs.surface,
                    border: Border.all(color: cardBorder),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Icon(Lucide.Wand2, size: 15, color: cs.onSurfaceVariant),
                        const SizedBox(width: 9),
                        Expanded(
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () => _editRegex(i),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  r.name.isEmpty ? '未命名正则' : r.name,
                                  style: TextStyle(fontSize: 12, fontWeight: AppFontWeights.emphasis, color: cs.onSurface),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  r.pattern,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 10, color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Transform.scale(
                          scale: 0.62,
                          child: Switch(
                            value: r.enabled,
                            onChanged: (v) => setState(
                              () => _regexRules[i] = r.copyWith(enabled: v),
                            ),
                          ),
                        ),
                        GestureDetector(
                          onTap: () => setState(() => _regexRules.removeAt(i)),
                          child: Padding(
                            padding: const EdgeInsets.all(6),
                            child: Icon(Lucide.Trash2, size: 15, color: cs.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
            GestureDetector(
              onTap: () => _editRegex(-1),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 13),
                decoration: BoxDecoration(
                  border: Border.all(color: cardBorder),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Lucide.Plus, size: 16, color: cs.onSurfaceVariant),
                    const SizedBox(width: 7),
                    Text('添加正则', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _miniButton(BuildContext context, String label, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHighest.withValues(alpha: .6),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: AppFontWeights.emphasis,
              color: cs.onSurface,
            ),
          ),
        ),
      ),
    );
  }

  /// 多选态底部操作栏。
  Widget _bulkBar(BuildContext context) {
    if (_selectedIds.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
    final cs = Theme.of(context).colorScheme;
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      sliver: SliverToBoxAdapter(
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
          decoration: BoxDecoration(
            border: Border.all(color: cs.outlineVariant.withValues(alpha: .10)),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '已选 ${_selectedIds.length} 条',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _miniButton(context, '置顶', () => _moveSelected('top')),
                  _miniButton(context, '置底', () => _moveSelected('bottom')),
                  _miniButton(context, '上移', () => _moveSelected('up')),
                  _miniButton(context, '下移', () => _moveSelected('down')),
                  _miniButton(context, '全选', _selectAll),
                  _miniButton(context, '导出选中', _exportSelected),
                  _miniButton(context, '导入条目', _importPrompts),
                ],
              ),
            ],
          ),
        ),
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
          TextButton(onPressed: _saveBack, child: const Text('完成')),
        ],
      ),
      body: CustomScrollView(
        slivers: [
          // 生成参数（空 = 跟随全局）——点开折叠采样参数。
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                children: [
                  GestureDetector(
                    onTap: () => setState(() => _paramsExpanded = !_paramsExpanded),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                      decoration: BoxDecoration(
                        color: cs.surface,
                        border: Border.all(color: cs.outlineVariant.withValues(alpha: .10)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          Icon(Lucide.SlidersHorizontal, size: 17, color: cs.onSurfaceVariant),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              '生成参数（空 = 跟随全局）',
                              style: TextStyle(fontSize: 14, color: cs.onSurface),
                            ),
                          ),
                          Icon(
                            _paramsExpanded ? Lucide.ChevronDown : Lucide.ChevronRight,
                            size: 16,
                            color: cs.onSurfaceVariant,
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_paramsExpanded) ...[
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                      decoration: BoxDecoration(
                        color: cs.surface,
                        border: Border.all(color: cs.outlineVariant.withValues(alpha: .10)),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        children: [
                          _numRow(context, '温度', _tempCtrl),
                          _numRow(context, 'Top P', _topPCtrl),
                          _numRow(context, 'Top K', _topKCtrl),
                          _numRow(context, '重复惩罚', _repCtrl),
                          _numRow(context, '频率惩罚', _freqCtrl),
                          _numRow(context, '存在惩罚', _presCtrl),
                          _numRow(context, '最大输出 token 数', _maxTokCtrl),
                          _numRow(context, '最大上下文', _maxCtxCtrl),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // 导出板块/正则 + 导入板块/正则。
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Expanded(
                    child: _miniButton(context, '导出板块/正则', _showExportDialog),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _miniButton(context, '导入板块/正则', _importPrompts),
                  ),
                ],
              ),
            ),
          ),
          // 板块顺序工具栏：说明文字独占一行，按钮另起一行（避免标题被挤成竖排）。
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '板块顺序（长按手柄拖动）',
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _toolChip(context, Lucide.RotateCcw, '撤销', _undo),
                      _toolChip(context, Lucide.ListChecks, _multiSelectMode ? '退出多选' : '多选', () {
                        setState(() {
                          _multiSelectMode = !_multiSelectMode;
                          if (!_multiSelectMode) _selectedIds.clear();
                        });
                      }),
                      _toolChip(context, Lucide.ChevronUp, '全展', _expandAll),
                      _toolChip(context, Lucide.ChevronDown, '全收', _collapseAll),
                      _toolChip(context, Lucide.FolderPlus, '', () => _insertBlank(_prompts.length - 1, group: true)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          // 搜索框：名字 / 内容 / 备注。
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            sliver: SliverToBoxAdapter(
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _search = v),
                decoration: InputDecoration(
                  hintText: '搜索板块名字 / 内容 / 备注',
                  hintStyle: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
                  prefixIcon: Icon(Lucide.Search, size: 15, color: cs.onSurfaceVariant),
                  isDense: true,
                  filled: true,
                  fillColor: cs.surfaceContainerHighest.withValues(alpha: .5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
                ),
                style: TextStyle(fontSize: 13, color: cs.onSurface),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 0),
            sliver: SliverToBoxAdapter(
              child: Text(
                '板块（已启用 ${_prompts.where((p) => p.enabled).length}/${_prompts.length}）',
                style: TextStyle(fontSize: 11, color: cs.onSurfaceVariant),
              ),
            ),
          ),
          // 搜索时禁用拖拽（过滤后索引与真实索引不一致，用普通列表避免错位）。
          if (_search.trim().isEmpty)
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              sliver: SliverReorderableList(
                itemCount: _prompts.length,
                onReorderItem: _reorderPrompt,
                itemBuilder: (context, i) => _tileWithSectionHeader(
                  context,
                  _prompts[i],
                  i,
                  draggable: true,
                  listIndex: i,
                ),
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              sliver: _visiblePrompts.isEmpty
                  ? SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            '没有匹配的板块',
                            style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                          ),
                        ),
                      ),
                    )
                  : SliverList.builder(
                      itemCount: _visiblePrompts.length,
                      itemBuilder: (context, vi) {
                        final p = _visiblePrompts[vi];
                        final realIndex = _prompts.indexWhere(
                          (x) => x.identifier == p.identifier,
                        );
                        return _tileWithSectionHeader(
                          context,
                          p,
                          realIndex < 0 ? vi : realIndex,
                          draggable: false,
                          listIndex: vi,
                        );
                      },
                    ),
            ),
          // 最底部「新增板块」虚线按钮。
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 6),
            sliver: SliverToBoxAdapter(
              child: GestureDetector(
                onTap: _appendBlank,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(
                    border: Border.all(color: cs.outlineVariant.withValues(alpha: .10)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Lucide.Plus, size: 16, color: cs.onSurfaceVariant),
                      const SizedBox(width: 7),
                      Text('新增板块', style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _regexSection(context),
          _bulkBar(context),
          // 仅「编辑本窗口副本」时保留底部保存按钮；普通预设编辑页按用户要求去掉「应用到本窗口」。
          if (widget.conversationId != null && widget.conversationId!.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 24),
              sliver: SliverToBoxAdapter(
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(onPressed: _saveBack, child: const Text('保存到本窗口')),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _toolChip(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: cs.surface,
          border: Border.all(color: cs.outlineVariant.withValues(alpha: .10)),
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: cs.onSurfaceVariant),
            if (label.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(label, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
            ],
          ],
        ),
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

/// 简星 v1.19：卡片正文框右下角的拖动调整大小手柄——两条斜线，一长一短，无底色块。
class _ResizeGripPainter extends CustomPainter {
  const _ResizeGripPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 0.9
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      Offset(size.width * 0.10, size.height * 0.90),
      Offset(size.width * 0.90, size.height * 0.10),
      paint,
    );
    canvas.drawLine(
      Offset(size.width * 0.45, size.height * 0.90),
      Offset(size.width * 0.95, size.height * 0.40),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ResizeGripPainter oldDelegate) => false;
}

