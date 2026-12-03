import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/models/token_usage.dart';
import '../../../core/providers/settings_provider.dart';
import '../../../core/services/model_spec/model_spec_resolver.dart';
import '../../../core/utils/model_cost.dart';
import '../../../icons/lucide_adapter.dart';
import '../../../l10n/app_localizations.dart';
import '../../../theme/app_semantic_colors.dart';
import 'token_detail_popup.dart';

/// 简星 v1.8.0：点击 token 数字弹出的「Token 用量分析」面板。
/// 上半部分是按来源分类的圆环 + 明细，下半部分保留原有 token/速度/耗时/费用。
/// 分类只用简星真实存在的来源，糯叽机专有分类（episode/SOUL/STICKER/MEMOR 等）不编造。
class TokenUsageAnalysisPopup extends StatefulWidget {
  const TokenUsageAnalysisPopup({
    super.key,
    required this.breakdown,
    this.subtitle,
    this.promptTokens,
    this.completionTokens,
    this.cachedTokens,
    this.reasoningTokens,
    this.cacheWriteTokens,
    this.durationMs,
    this.firstResponseMs,
    this.firstTokenMs,
    this.totalCompletionTokens,
    this.providerId,
    this.modelId,
    this.onClose,
  });

  final ContextBreakdown breakdown;
  final String? subtitle;
  final int? promptTokens;
  final int? completionTokens;
  final int? cachedTokens;
  final int? reasoningTokens;
  final int? cacheWriteTokens;
  final int? durationMs;
  final int? firstResponseMs;
  final int? firstTokenMs;
  final int? totalCompletionTokens;
  final String? providerId;
  final String? modelId;
  final VoidCallback? onClose;

  @override
  State<TokenUsageAnalysisPopup> createState() =>
      _TokenUsageAnalysisPopupState();
}

class _TokenUsageAnalysisPopupState extends State<TokenUsageAnalysisPopup> {
  /// 分类配色：克制的中性色 + 低饱和点缀，不用彩色渐变。
  static const _palette = <Color>[
    Color(0xFF4A72AB), // 雾霾蓝
    Color(0xFF8FB4E6), // 浅蓝
    Color(0xFF7C8AA0), // 灰蓝
    Color(0xFFA3A9B5), // 灰
    Color(0xFF6B7B8C), // 深灰蓝
    Color(0xFFB9C4D2), // 淡蓝灰
    Color(0xFF5C6A7A), // 石板
    Color(0xFFC7CFDA), // 浅灰
    Color(0xFF8593A4), // 中灰蓝
    Color(0xFF9AA6B6), // 灰蓝浅
    Color(0xFF707D8D), // 暗灰蓝
  ];

  final Set<int> _expanded = <int>{};

  int get _displayTotal {
    final apiTotal = widget.promptTokens ?? 0;
    final breakdownTotal = widget.breakdown.total;
    return apiTotal > 0 ? apiTotal : breakdownTotal;
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final overlay = context.overlaySurface;
    final items = widget.breakdown.items;

    // 简星 v1.9.0：按屏幕尺寸自适应，小屏不再溢出。
    final size = MediaQuery.sizeOf(context);
    final maxW = size.width < 400 ? size.width - 16 : 360.0;
    final maxH = (size.height * 0.72).clamp(280.0, 520.0);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: overlay,
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: cs.shadow.withValues(alpha: 0.14),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
            BoxShadow(
              color: cs.shadow.withValues(alpha: 0.06),
              blurRadius: 6,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context, cs),
            if (widget.subtitle != null && widget.subtitle!.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(
                  widget.subtitle!,
                  style: TextStyle(
                    fontSize: 11,
                    color: cs.onSurface.withValues(alpha: 0.5),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_buildCacheBar(context) != null) ...[
                      _buildCacheBar(context)!,
                      const SizedBox(height: 12),
                    ],
                    if (items.isNotEmpty) ...[
                      _buildDonut(context, items),
                      const SizedBox(height: 12),
                      for (var i = 0; i < items.length; i++) ...[
                        _buildCategory(context, items[i], i),
                        if (i < items.length - 1) const SizedBox(height: 2),
                      ],
                      const SizedBox(height: 8),
                      _buildEstimateNote(context),
                    ] else
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          '这条消息没有留下分类明细（旧消息或接口未提供）。',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                    const SizedBox(height: 10),
                    const Divider(height: 1),
                    const SizedBox(height: 10),
                    _buildLegacyRows(context),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, ColorScheme cs) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 6),
      child: Row(
        children: [
          Icon(Lucide.Activity, size: 16, color: cs.onSurface.withValues(alpha: 0.75)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Token 用量分析',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
          ),
          IconButton(
            icon: Icon(Lucide.X, size: 16, color: cs.onSurface.withValues(alpha: 0.6)),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 28, height: 28),
            onPressed: () => widget.onClose?.call(),
            tooltip: '关闭',
          ),
        ],
      ),
    );
  }

  Widget? _buildCacheBar(BuildContext context) {
    final prompt = widget.promptTokens ?? 0;
    final cached = widget.cachedTokens ?? 0;
    if (prompt <= 0) return null;
    final cs = Theme.of(context).colorScheme;
    final pct = (cached * 100 / prompt).toStringAsFixed(0);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '上次实际命中缓存：$cached / ${_fmt(prompt)} ($pct%)',
        style: TextStyle(fontSize: 11, color: cs.onSurface.withValues(alpha: 0.7)),
      ),
    );
  }

  Widget _buildDonut(BuildContext context, List<ContextBreakdownItem> items) {
    final cs = Theme.of(context).colorScheme;
    final colors = _palette;
    return SizedBox(
      height: 132,
      child: Center(
        child: CustomPaint(
          size: const Size(120, 120),
          painter: _DonutPainter(
            values: [for (final i in items) i.tokens.toDouble()],
            colors: colors,
            background: cs.outlineVariant.withValues(alpha: 0.35),
          ),
          child: SizedBox(
            width: 120,
            height: 120,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _fmt(_displayTotal),
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                Text(
                  'tokens',
                  style: TextStyle(
                    fontSize: 10,
                    color: cs.onSurface.withValues(alpha: 0.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCategory(BuildContext context, ContextBreakdownItem item, int index) {
    final cs = Theme.of(context).colorScheme;
    final expanded = _expanded.contains(index);
    final color = _palette[index % _palette.length];
    final pct = widget.breakdown.percentOf(item.tokens);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: () => setState(() {
            if (expanded) {
              _expanded.remove(index);
            } else {
              _expanded.add(index);
            }
          }),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.label,
                    style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.85)),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _fmt(item.tokens),
                  style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.8)),
                ),
                const SizedBox(width: 6),
                SizedBox(
                  width: 42,
                  child: Text(
                    '${pct.toStringAsFixed(1)}%',
                    textAlign: TextAlign.right,
                    style: TextStyle(fontSize: 11, color: cs.onSurface.withValues(alpha: 0.55)),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  expanded ? Lucide.ChevronDown : Lucide.ChevronRight,
                  size: 14,
                  color: cs.onSurface.withValues(alpha: 0.45),
                ),
              ],
            ),
          ),
        ),
        if (expanded) _buildCategoryDetail(context, item, color),
      ],
    );
  }

  Widget _buildCategoryDetail(
    BuildContext context,
    ContextBreakdownItem item,
    Color color,
  ) {
    final cs = Theme.of(context).colorScheme;
    final preview = item.text.trim().isEmpty ? '（这一类本轮没有注入正文）' : item.text.trim();
    return Container(
      margin: const EdgeInsets.only(bottom: 6, left: 16),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (item.role.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    item.role,
                    style: TextStyle(fontSize: 10, color: color),
                  ),
                ),
              const Spacer(),
              // 简星 v1.9.0：「全屏看」只给人设（预设正文）这一类，其余分类不显示。
              if (item.source == 'preset')
                InkWell(
                  onTap: () => _openFullText(context, item),
                  borderRadius: BorderRadius.circular(4),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Lucide.Eye, size: 12, color: cs.onSurface.withValues(alpha: 0.6)),
                        const SizedBox(width: 4),
                        Text(
                          '全屏看',
                          style: TextStyle(fontSize: 11, color: cs.onSurface.withValues(alpha: 0.7)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            preview.length > 160 ? '${preview.substring(0, 160)}…' : preview,
            style: TextStyle(
              fontSize: 11,
              color: cs.onSurface.withValues(alpha: 0.7),
              height: 1.4,
            ),
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  void _openFullText(BuildContext context, ContextBreakdownItem item) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _BreakdownFullTextPage(item: item),
      ),
    );
  }

  Widget _buildEstimateNote(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fromApi = (widget.promptTokens ?? 0) > 0;
    return Text(
      fromApi
          ? 'token 数来自接口实测；分类占比按实际发给模型的内容估算。'
          : '接口未返回 token 数，总量与分类均按简星估算器校准，仅供参考。',
      style: TextStyle(
        fontSize: 10,
        fontStyle: FontStyle.italic,
        color: cs.onSurface.withValues(alpha: 0.45),
      ),
    );
  }

  Widget _buildLegacyRows(BuildContext context) {
    return TokenDetailPopup(
      promptTokens: widget.promptTokens,
      completionTokens: widget.completionTokens,
      cachedTokens: widget.cachedTokens,
      reasoningTokens: widget.reasoningTokens,
      cacheWriteTokens: widget.cacheWriteTokens,
      durationMs: widget.durationMs,
      firstResponseMs: widget.firstResponseMs,
      firstTokenMs: widget.firstTokenMs,
      totalCompletionTokens: widget.totalCompletionTokens,
      providerId: widget.providerId,
      modelId: widget.modelId,
    );
  }

  static String _fmt(int n) {
    final s = n.toString();
    final buf = StringBuffer();
    for (var i = 0; i < s.length; i++) {
      if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
      buf.write(s[i]);
    }
    return buf.toString();
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({
    required this.values,
    required this.colors,
    required this.background,
  });

  final List<double> values;
  final List<Color> colors;
  final Color background;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<double>(0, (s, v) => s + v);
    final center = Offset(size.width / 2, size.height / 2);
    final radius = math.min(size.width, size.height) / 2 - 8;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final stroke = 14.0;

    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = background
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    if (total <= 0) return;
    var start = -math.pi / 2;
    const gap = 0.012;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2;
      if (sweep <= 0) continue;
      canvas.drawArc(
        rect,
        start + gap,
        sweep - gap * 2 > 0 ? sweep - gap * 2 : sweep,
        false,
        Paint()
          ..color = colors[i % colors.length]
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.butt,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.values != values || old.colors != colors || old.background != background;
}

class _BreakdownFullTextPage extends StatelessWidget {
  const _BreakdownFullTextPage({required this.item});

  final ContextBreakdownItem item;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = item.text.trim().isEmpty ? '（这一类本轮没有注入正文）' : item.text.trim();
    return Scaffold(
      appBar: AppBar(
        title: Text(item.label),
        actions: [
          IconButton(
            icon: const Icon(Lucide.Copy),
            tooltip: '复制',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已复制到剪贴板')),
              );
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: SelectableText(
          text,
          style: TextStyle(
            fontSize: 13,
            color: cs.onSurface.withValues(alpha: 0.9),
            height: 1.6,
          ),
        ),
      ),
    );
  }
}
