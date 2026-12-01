import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/services/chat/chat_service.dart';
import '../../../core/services/haptics.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../shared/widgets/ios_tactile.dart';
import '../../../theme/app_font_weights.dart';
import 'package:Kelivo/theme/app_semantic_colors.dart';
import '../models/preset_item.dart';
import '../services/preset_apply.dart';
import 'preset_manager_page.dart';

/// 简星：加号菜单「预设」半屏面板，交互与世界书一致。
/// 点行 = 启用/取消当前窗口的预设；点右侧铅笔 = 编辑本窗口副本（不动预设库）。
Future<void> showPresetSheet(
  BuildContext context, {
  required String conversationId,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.overlaySurface,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => PresetSheet(conversationId: conversationId),
  );
}

class PresetSheet extends StatefulWidget {
  const PresetSheet({super.key, required this.conversationId});

  final String conversationId;

  @override
  State<PresetSheet> createState() => _PresetSheetState();
}

class _PresetSheetState extends State<PresetSheet> {
  List<PresetItem> _items = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    var raw = prefs.getStringList(PresetManagerPage.storageKey) ?? const <String>[];
    var items = _decode(raw);
    if (items.isEmpty) {
      raw = prefs.getStringList(PresetManagerPage.backupKey) ?? const <String>[];
      items = _decode(raw);
    }
    if (!mounted) return;
    setState(() {
      _items = items;
      _loaded = true;
    });
  }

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

  Map<String, dynamic> _extras() {
    final chat = context.read<ChatService>();
    return chat.getConversation(widget.conversationId)?.extras ?? const {};
  }

  Future<void> _toggle(PresetItem item, String? appliedId) async {
    Haptics.light();
    if (appliedId == item.id) {
      await clearPreset(context, conversationId: widget.conversationId);
    } else {
      await applyPreset(
        context,
        conversationId: widget.conversationId,
        preset: item,
      );
    }
    if (mounted) setState(() {});
  }

  /// 编辑本窗口副本。已启用的预设以其会话快照为准，改完只写回本窗口，
  /// 不改动预设库里的原条目。
  Future<void> _editLocalCopy(PresetItem item, String? appliedId) async {
    Haptics.light();
    PresetItem source = item;
    if (appliedId == item.id) {
      final copy = appliedPresetCopy(_extras());
      if (copy != null) source = copy;
    }
    // 交由详情页以「本窗口副本」模式保存：只写当前会话，不动预设库。
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => PresetDetailPage(
          preset: source,
          conversationId: widget.conversationId,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l10n = AppLocalizations.of(context)!;
    // 监听会话变化，让勾选状态随应用/取消即时刷新。
    context.watch<ChatService>();
    final appliedId = appliedPresetId(_extras());
    final appliedCount = appliedId == null ? 0 : 1;

    return SafeArea(
      top: false,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.5,
        maxChildSize: 0.85,
        minChildSize: 0.45,
        builder: (ctx, controller) => Column(
          children: [
            _SheetTopBar(
              title: '预设 ($appliedCount/${_items.length})',
              onBack: () => Navigator.of(ctx).maybePop(),
            ),
            Expanded(
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(
                      l10n.conversationPromptScope,
                      style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                    ),
                  ),
                  if (!_loaded)
                    const Padding(
                      padding: EdgeInsets.only(top: 40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: Center(
                        child: Text(
                          '暂无预设，请到设置里的「预设」新建或导入',
                          style: TextStyle(
                            color: cs.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                    )
                  else
                    ..._items.map((item) {
                      final selected = appliedId == item.id;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _PresetRow(
                          name: item.name.trim().isEmpty ? '未命名预设' : item.name.trim(),
                          subtitle:
                              '${item.prompts.length} 条提示词 · ${item.paramCount} 项参数',
                          selected: selected,
                          onTap: () => _toggle(item, appliedId),
                          onEdit: () => _editLocalCopy(item, appliedId),
                        ),
                      );
                    }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetTopBar extends StatelessWidget {
  const _SheetTopBar({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 52,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: IosCardPress(
                borderRadius: BorderRadius.circular(12),
                baseColor: Colors.transparent,
                onTap: onBack,
                child: Center(
                  child: Icon(Lucide.ArrowLeft, size: 20, color: cs.onSurface),
                ),
              ),
            ),
            Expanded(
              child: Center(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: AppFontWeights.emphasis,
                    color: cs.onSurface,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 40),
          ],
        ),
      ),
    );
  }
}

class _PresetRow extends StatelessWidget {
  const _PresetRow({
    required this.name,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    required this.onEdit,
  });

  final String name;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final onColor = selected ? cs.primary : cs.onSurface;
    return SizedBox(
      height: 66,
      child: IosCardPress(
        borderRadius: BorderRadius.circular(14),
        baseColor: cs.surfaceContainerLowest,
        duration: const Duration(milliseconds: 260),
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Row(
          children: [
            Icon(Lucide.Layers, size: 20, color: onColor),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: AppFontWeights.semibold,
                      color: onColor,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: cs.onSurface.withValues(alpha: 0.55),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            if (selected)
              Icon(Lucide.Check, size: 18, color: cs.primary)
            else
              const SizedBox(width: 18),
            const SizedBox(width: 8),
            SizedBox(
              width: 40,
              height: 40,
              child: IosCardPress(
                borderRadius: BorderRadius.circular(10),
                baseColor: Colors.transparent,
                onTap: onEdit,
                child: Center(
                  child: Icon(
                    Lucide.Pencil,
                    size: 17,
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
