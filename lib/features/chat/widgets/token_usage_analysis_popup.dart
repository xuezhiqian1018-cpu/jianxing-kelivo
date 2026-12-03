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

/// 简星 v1.10.0：点击 token 数字弹出的「Token 用量分析」面板。
/// 版式对齐参考：大圆环 + 独立圆角卡片分类行（彩色圆点 + 名称 + 数值 + 百分比），
/// 接近全宽、顶部会话副标题与缓存提示胶囊、底部校准说明。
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
  /// 分类配色：克制低饱和，一一对应圆环色块，不用渐变。
  static const _palette = <Color>[
    Color(0xFF4A72AB), // 雾霾蓝
    Color(0xFFE0936B), // 暖橙
    Color(0xFF6FA78C), // 灰绿
    Color(0xFFA87BC4), // 淡紫
    Color(0xFFD4A63E), // 芥黄
    Color(0xFF5C8FC7), // 天蓝
    Color(0xFFC97B7B), // 砖红
    Color(0xFF7C8AA0), // 灰蓝
    Color(0xFF9AA6B6), // 淡灰蓝
    Color(0xFF6B7B8C), // 深灰蓝
    Color(0xFFB9C4D2), // 淡蓝灰
    Color(0xFF8593A4), // 中灰蓝
    Color(0xFFA3A9B5), // 灰
    Color(0xFF707D8D), // 暗灰蓝
    Color(0xFFC7CFDA), // 浅灰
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

    // v1.10：接近全宽的圆角白卡，小屏左右留 12px，高度自适应不超过屏幕 82%。
    final size = MediaQuery.sizeOf(context);
    final maxW = size.width - 24;
    final maxH = (size.height * 0.82).clamp(320.0, 720.0);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxW, maxHeight: maxH),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: overlay,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: cs.shadow.withValues(alpha: 0.16),
              blurRadius: 24,
              offset: const Offset(0, 8),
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
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Text(
                  widget.subtitle!,
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.5),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildCacheBar(context),
                    if (items.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      _buildDonut(context, items),
                      const SizedBox(height: 14),
                      for (var i = 0; i < items.length; i++) ...[
                        _buildCategory(context, items[i], i),
                        const SizedBox(height: 6),
                      ],
                      const SizedBox(height: 4),
                      _buildEstimateNote(context),
                    ] else
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 20),
                        child: Text(
                          '这条消息没有留下分类明细（旧消息或接口未提供）。',
                          style: TextStyle(
                            fontSize: 12,
                            color: cs.onSurface.withValues(alpha: 0.6),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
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
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 6),
      child: Row(
        children: [
          Icon(Lucide.Activity, size: 18, color: cs.onSurface.withValues(alpha: 0.8)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Token 用量分析',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: cs.onSurface,
              ),
            ),
          ),
          IconButton(
            icon: Icon(Lucide.X, size: 18, color: cs.onSurface.withValues(alpha: 0.6)),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints.tightFor(width: 32, height: 32),
            onPressed: () => widget.onClose?.call(),
            tooltip: '关闭',
          ),
        ],
      ),
    );
  }

  Widget _buildCacheBar(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final cached = widget.cachedTokens ?? 0;
    final prompt = widget.promptTokens ?? 0;
    final pct = prompt > 0 ? (cached * 100 / prompt).toStringAsFixed(0) : '0';
    final msg = prompt > 0
        ? '上次实际命中缓存：$cached / ${_fmt(prompt)} ($pct%)'
        : '上次实际命中缓存：接口没有返回缓存数据';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        msg,
        style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.65)),
      ),
    );
  }

  Widget _buildDonut(BuildContext context, List<ContextBreakdownItem> items) {
    final cs = Theme.of(context).colorScheme;
    final colors = _palette;
    return SizedBox(
      height: 176,
      child: Center(
        child: CustomPaint(
          size: const Size(164, 164),
          painter: _DonutPainter(
            values: [for (final i in items) i.tokens.toDouble()],
            colors: colors,
            background: cs.outlineVariant.withValues(alpha: 0.3),
          ),
          child: SizedBox(
            width: 164,
            height: 164,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  _fmt(_displayTotal),
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: cs.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '校准 tokens',
                  style: TextStyle(
                    fontSize: 12,
                    color: cs.onSurface.withValues(alpha: 0.55),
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
    return Container(
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() {
              if (expanded) {
                _expanded.remove(index);
              } else {
                _expanded.add(index);
              }
            }),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: cs.onSurface.withValues(alpha: 0.88),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _fmt(item.tokens),
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 46,
                    child: Text(
                      '${pct.toStringAsFixed(1)}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurface.withValues(alpha: 0.55),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  Icon(
                    expanded ? Lucide.ChevronDown : Lucide.ChevronRight,
                    size: 15,
                    color: cs.onSurface.withValues(alpha: 0.4),
                  ),
                ],
              ),
            ),
          ),
          if (expanded) _buildCategoryDetail(context, item, color),
        ],
      ),
    );
  }

  Widget _buildCategoryDetail(
    BuildContext context,
    ContextBreakdownItem item,
    Color color,
  ) {
    final cs = Theme.of(context).colorScheme;
    final preview = item.text.trim().isEmpty ? '（这一类本轮没有注入正文）' : item.text.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.surface.withValues(alpha: 0.6),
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
                // v1.9 起「全屏看」只给人设（预设正文）这一类，其余分类不显示。
                if (item.source == 'preset')
                  InkWell(
                    onTap: () => _openFullText(context, item),
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Lucide.Eye, size: 13, color: cs.onSurface.withValues(alpha: 0.65)),
                          const SizedBox(width: 4),
                          Text(
                            '全屏看',
                            style: TextStyle(fontSize: 12, color: cs.onSurface.withValues(alpha: 0.7)),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            // v1.17：按示范截图展开逐条子项——role 徽章 + 名称 + token 数。
            // 破甲词/排版代码只出现在「系统提示词」这一类的子项里。
            if (item.children.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final child in item.children) ...[
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Row(
                    children: [
                      if (child.role.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: cs.surface.withValues(alpha: 0.8),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            child.role,
                            style: TextStyle(fontSize: 10, color: color),
                          ),
                        ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          child.label,
                          style: TextStyle(
                            fontSize: 11,
                            color: cs.onSurface.withValues(alpha: 0.82),
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _fmt(child.tokens),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: cs.onSurface.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
              ],
              const SizedBox(height: 4),
            ],
            const SizedBox(height: 8),
            Text(
              preview.length > 200 ? '${preview.substring(0, 200)}…' : preview,
              style: TextStyle(
                fontSize: 11,
                color: cs.onSurface.withValues(alpha: 0.7),
                height: 1.5,
              ),
              maxLines: 5,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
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
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: Text(
        fromApi
            ? 'token 数来自接口实测；分类占比按实际发给模型的内容估算。'
            : '这一轮接口没返回 token 数，已按该模型以往的实测数据校准，仅供参考。',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          color: cs.onSurface.withValues(alpha: 0.45),
          height: 1.5,
        ),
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
    final radius = math.min(size.width, size.height) / 2 - 6;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final stroke = 20.0;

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
    const gap = 0.014;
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
