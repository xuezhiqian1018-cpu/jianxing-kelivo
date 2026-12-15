import 'package:Kelivo/core/models/message_part.dart';
import 'package:Kelivo/utils/source_text_map.dart';
import 'package:markstream/markstream_core.dart';

class ThinkingTagParseResult {
  const ThinkingTagParseResult({
    required this.visibleContent,
    required this.thinkingTexts,
    this.sourceMap,
  });

  final String visibleContent;
  final List<String> thinkingTexts;
  final SourceTextMap? sourceMap;

  bool get hasThinking => thinkingTexts.isNotEmpty;
}

class ThinkingTagHiddenRange {
  const ThinkingTagHiddenRange({
    required this.start,
    required this.end,
    required this.bodyStart,
    required this.bodyEnd,
  });

  /// Inclusive-start, exclusive-end span covering the open tag, body, and
  /// close tag (or the rest of the string when the block is unclosed).
  final int start;
  final int end;

  /// Inclusive-start, exclusive-end span of the think body only.
  final int bodyStart;
  final int bodyEnd;
}

class ThinkingTagParseRanges {
  const ThinkingTagParseRanges({
    required this.visibleContent,
    required this.thinkingTexts,
    required this.hiddenRanges,
  });

  final String visibleContent;
  final List<String> thinkingTexts;

  /// One entry per think block, including empty `<think></think>`.
  final List<ThinkingTagHiddenRange> hiddenRanges;

  bool get hasThinking => thinkingTexts.isNotEmpty || hiddenRanges.isNotEmpty;
}

final _legacyThinkOpenTagRe = RegExp(
  r'<(think|thinking|thought)>|<\|channel>thought',
  caseSensitive: false,
);

/// 简星 v1.28.0：正文包装标签。
///
/// 模型（尤其在预设要求「抗截断／用标签包住正文」时）习惯把正文包进
/// `<content>…</content>`，或只吐一个收尾的 `</content>`。这些标签对读者
/// 没有任何意义，露在正文里就是用户看到的一堆「奇怪东西」。
/// 这里只隐藏标签本身，标签之间的正文一个字都不动；未闭合/单独的闭合标签
/// 一样隐藏，避免残留在正文末尾。
final _packagingTagRe = RegExp(
  r'</?(?:content|response|final|output|answer|thinking|think|thought)(?:\s[^<>]{0,60})?>',
  caseSensitive: false,
);

/// 包装标签名候选，用于快速判断是否值得开扫。
const _packagingTagNames = <String>[
  'content',
  'response',
  'final',
  'output',
  'answer',
  'thinking',
  'think',
  'thought',
];

/// 简星：位置是否在行内代码（`...`）或围栏代码块（```）里。
/// 模型常在思考链里用反引号写 `<thinking>...</thinking>` 做格式说明，
/// 这些字面标签不能被当成真标签切分正文（否则真思考块被提前闭合）。
bool _insideCode(String text, int pos) {
  if (pos <= 0 || text.isEmpty) return false;
  final limit = pos > text.length ? text.length : pos;
  var fence = 0;
  var i = 0;
  while (i < limit) {
    if (text.codeUnitAt(i) == 0x60) {
      var j = i;
      while (j < text.length && text.codeUnitAt(j) == 0x60) {
        j++;
      }
      if (j - i >= 3) fence++;
      i = j;
    } else {
      i++;
    }
  }
  if (fence.isOdd) return true;
  final lineStart = text.lastIndexOf('\n', limit - 1) + 1;
  var inline = 0;
  var k = lineStart;
  while (k < limit) {
    if (text.codeUnitAt(k) == 0x60) {
      var j = k;
      while (j < text.length && text.codeUnitAt(j) == 0x60) {
        j++;
      }
      inline++;
      k = j;
    } else {
      k++;
    }
  }
  return inline.isOdd;
}

final _bareThinkTagRe = RegExp(
  r'</?(?:think|thinking|thought)>',
  caseSensitive: false,
);

class ThinkingTagParser {
  /// Test hook: number of [parseLegacyInlineBlocks] executions.
  static int debugParseCount = 0;

  /// Whole-string parse with hidden ranges in input coordinates.
  ///
  /// An unclosed think block at the end is a hidden range plus a thinking
  /// text so export can hide it or render it in the thinking section.
  static ThinkingTagParseRanges parseWithRanges(
    String input, {
    bool includeUnclosed = true,
    List<SourceSpan> protectedRanges = const [],
  }) {
    if (!input.contains('<')) {
      return ThinkingTagParseRanges(
        visibleContent: input,
        thinkingTexts: const [],
        hiddenRanges: const [],
      );
    }
    final visible = StringBuffer();
    final thinkingTexts = <String>[];
    final hiddenRanges = <ThinkingTagHiddenRange>[];
    var cursor = 0;
    // 简星：模型漏写 <thinking> 开标签、只写 </thinking> 闭合（Gemini 系常见）。
    // 没有真开标签时，把闭合之前整段当思考段、标签藏掉，其后是正文。
    final hasRealOpen = _legacyThinkOpenTagRe
        .allMatches(input)
        .any((m) => !_insideCode(input, m.start));
    if (!hasRealOpen) {
      final closes = _bareThinkTagRe
          .allMatches(input)
          .where((m) => !_insideCode(input, m.start))
          .toList();
      if (closes.isNotEmpty) {
        final closeOnly = closes.first;
        final head = input.substring(0, closeOnly.start);
        final tail = input
            .substring(closeOnly.end)
            .replaceAll(_bareThinkTagRe, '');
        return ThinkingTagParseRanges(
          visibleContent: tail.trimLeft(),
          thinkingTexts: head.trim().isEmpty ? const [] : [head.trim()],
          hiddenRanges: <ThinkingTagHiddenRange>[
            ThinkingTagHiddenRange(
              start: 0,
              end: closeOnly.end,
              bodyStart: 0,
              bodyEnd: closeOnly.start,
            ),
          ],
        );
      }
    }
    // 简星 v1.18.2：正文优先锁。
    // 用户的思考链是写在正文里的 <thinking> 标签（reasoning_content 恒为 0），
    // 界面靠本解析器把 content 切成"思考段 / 正文段"。模型有时在正文写了
    // 很长一段之后又吐出一个 <thinking> 开标签；旧逻辑会把它当成新的思考块，
    // 把开标签之前已经写好的整段正文归进 hiddenRanges 藏掉 —— 界面瞬间变成
    // "正文全没、只剩思考链、转圈停住"，用户被迫重 roll 白花钱。
    // 现在：正文一旦写过（prefix 非空），后续所有 <thinking> 一律当作普通
    // 正文原样保留，不再创建隐藏思考块。思考链照常显示，只是"正文开始之后
    // 不再允许新的思考块吞正文"。
    var bodyStarted = false;

    while (cursor < input.length) {
      var openMatch = _nextOutside(
        _legacyThinkOpenTagRe,
        input,
        cursor,
        protectedRanges,
      );
      while (openMatch != null && _insideCode(input, openMatch.start)) {
        openMatch = _nextOutside(
          _legacyThinkOpenTagRe,
          input,
          openMatch.end,
          protectedRanges,
        );
      }
      if (openMatch == null) {
        visible.write(input.substring(cursor));
        break;
      }

      final openStart = openMatch.start;
      // 先把开标签之前的正文写入可见缓冲。
      final prefix = input.substring(cursor, openStart);
      visible.write(prefix);
      if (prefix.trim().isNotEmpty) bodyStarted = true;

      // 正文已开始 → 这个开标签及其之后的内容全部按正文保留，绝不再当思考藏掉。
      if (bodyStarted) {
        visible.write(input.substring(openStart));
        break;
      }

      final openEnd = openMatch.end;
      final tagName = openMatch.group(1)?.toLowerCase();
      final closeTag = tagName == null ? '<channel|>' : '</$tagName>';
      final closeRe = RegExp(RegExp.escape(closeTag), caseSensitive: false);
      var closeMatch = _nextOutside(closeRe, input, openEnd, protectedRanges);
      while (closeMatch != null && _insideCode(input, closeMatch.start)) {
        closeMatch = _nextOutside(closeRe, input, closeMatch.end, protectedRanges);
      }
      final closeStart = closeMatch?.start ?? -1;

      if (closeStart < 0) {
        if (!includeUnclosed) {
          visible.write(input.substring(openStart));
          break;
        }
        // 简星 v1.17.6：未闭合的思考标签不能再吞掉其后的全部正文。
        // 长预设 + 思考模型下，模型按预设写 <think>/<thinking>/<thought>
        // 思考链却漏写闭合标记时，旧逻辑把 openStart 到结尾整段当思考隐藏，
        // 正文一个字都看不到，只剩思考链，用户被迫重 roll 白花钱。
        //
        // 现在：开始标记之前的正文已在上方写入；标记本身隐藏（不显示裸标签）；
        // 标记之后的全部内容作为可见正文保留，绝不再吞正文。
        // 若尾部确实是模型未写完的原生思考，宁可多显示一段思考文本在正文里，
        // 也绝不能吞掉用户花钱生成的正文。
        visible.write(input.substring(openEnd));
        break;
      }

      hiddenRanges.add(
        ThinkingTagHiddenRange(
          start: openStart,
          end: closeStart + closeTag.length,
          bodyStart: openEnd,
          bodyEnd: closeStart,
        ),
      );
      final thinking = input.substring(openEnd, closeStart);
      if (thinking.isNotEmpty) thinkingTexts.add(thinking);
      cursor = closeStart + closeTag.length;
    }

    // 简星 v1.28.0：正文包装标签（<content> / </content> 等）只隐藏标签本身。
    // 必须在思考块算完之后再加，且排除落在思考块内部的标签，
    // 保证 hiddenRanges 依旧按起点有序、互不重叠。
    final packagingRanges = _packagingTagRanges(input, hiddenRanges, protectedRanges);
    final mergedRanges = packagingRanges.isEmpty
        ? hiddenRanges
        : (<ThinkingTagHiddenRange>[...hiddenRanges, ...packagingRanges]
            ..sort((a, b) => a.start.compareTo(b.start)));

    return ThinkingTagParseRanges(
      // 有包装标签时按合并后的区间重算可见正文（等价于原缓冲再抠掉标签）。
      visibleContent: packagingRanges.isEmpty
          ? visible.toString()
          : visibleSlice(
              input,
              start: 0,
              end: input.length,
              hiddenRanges: mergedRanges,
            ),
      thinkingTexts: List.unmodifiable(thinkingTexts),
      hiddenRanges: List.unmodifiable(mergedRanges),
    );
  }

  /// 找出正文里的包装标签（仅标签本身，不含标签之间的内容）。
  static List<ThinkingTagHiddenRange> _packagingTagRanges(
    String input,
    List<ThinkingTagHiddenRange> thinkRanges,
    List<SourceSpan> protectedRanges,
  ) {
    if (!input.contains('<')) return const [];
    final lower = input.toLowerCase();
    if (!_packagingTagNames.any(lower.contains)) return const [];
    final out = <ThinkingTagHiddenRange>[];
    for (final m in _packagingTagRe.allMatches(input)) {
      if (_insideCode(input, m.start)) continue;
      // 落在思考块内部的标签交给思考块一起隐藏，不重复登记。
      if (thinkRanges.any((r) => r.start <= m.start && m.start < r.end)) {
        continue;
      }
      if (protectedRanges.any((s) => s.start <= m.start && m.start < s.end)) {
        continue;
      }
      out.add(
        ThinkingTagHiddenRange(
          start: m.start,
          end: m.end,
          bodyStart: m.end,
          bodyEnd: m.end,
        ),
      );
    }
    return out;
  }

  /// Walk text spans without moving intervening tools or attachments.
  static void walkSlices(
    List<MessagePart> parts,
    String joined,
    ThinkingTagParseRanges ranges, {
    required void Function(String text, int partOrdinal, SourceSpan partSpan)
    onVisible,
    required void Function(int rangeIndex, String text) onThinking,
    required void Function(MessagePart part) onOther,
  }) {
    var offset = 0;
    var hiddenIndex = 0;
    var pendingRangeIndex = -1;
    final hiddenRanges = ranges.hiddenRanges;
    final pendingThinking = StringBuffer();

    void flushThinking() {
      final thinking = pendingThinking.toString();
      pendingThinking.clear();
      if (thinking.isNotEmpty && pendingRangeIndex >= 0) {
        onThinking(pendingRangeIndex, thinking);
      }
      pendingRangeIndex = -1;
    }

    for (final (partOrdinal, part) in parts.indexed) {
      if (part is! TextPart) {
        flushThinking();
        onOther(part);
        continue;
      }
      final start = offset;
      final end = offset + part.text.length;
      var cursor = start;
      while (cursor < end) {
        if (hiddenIndex < hiddenRanges.length &&
            hiddenRanges[hiddenIndex].start <= cursor &&
            cursor < hiddenRanges[hiddenIndex].end) {
          final range = hiddenRanges[hiddenIndex];
          final sliceStart = cursor < range.bodyStart
              ? range.bodyStart
              : cursor;
          final sliceEnd = range.bodyEnd < end ? range.bodyEnd : end;
          if (sliceEnd > sliceStart) {
            pendingRangeIndex = hiddenIndex;
            pendingThinking.write(joined.substring(sliceStart, sliceEnd));
          }
          cursor = range.end < end ? range.end : end;
          if (cursor >= range.end) {
            hiddenIndex++;
            flushThinking();
          }
          continue;
        }
        final visibleEnd = hiddenIndex < hiddenRanges.length
            ? hiddenRanges[hiddenIndex].start
            : end;
        final sliceEnd = visibleEnd < end ? visibleEnd : end;
        if (sliceEnd > cursor) {
          flushThinking();
          onVisible(
            joined.substring(cursor, sliceEnd),
            partOrdinal,
            SourceSpan(cursor - start, sliceEnd - start),
          );
        }
        cursor = sliceEnd;
      }
      offset = end;
    }
    flushThinking();
  }

  /// Visible characters of `[start, end)` after subtracting [hiddenRanges].
  static String visibleSlice(
    String input, {
    required int start,
    required int end,
    required List<ThinkingTagHiddenRange> hiddenRanges,
  }) {
    if (start >= end) return '';
    if (hiddenRanges.isEmpty) return input.substring(start, end);
    final out = StringBuffer();
    var cursor = start;
    for (final range in hiddenRanges) {
      if (range.end <= cursor) continue;
      if (range.start >= end) break;
      if (range.start > cursor) {
        out.write(input.substring(cursor, range.start.clamp(cursor, end)));
      }
      if (range.end > cursor) {
        cursor = range.end < end ? range.end : end;
      }
    }
    if (cursor < end) out.write(input.substring(cursor, end));
    return out.toString();
  }

  static ThinkingTagParseResult parseLegacyInlineBlocks(
    String input, {
    List<SourceSpan> protectedRanges = const [],
    bool includeUnclosed = false,
  }) {
    debugParseCount++;
    final parsed = parseWithRanges(
      input,
      includeUnclosed: includeUnclosed,
      protectedRanges: protectedRanges,
    );
    final text = parsed.visibleContent;
    final trimmed = text.trim();
    final start = trimmed.length == text.length
        ? 0
        : text.length - text.trimLeft().length;
    return ThinkingTagParseResult(
      visibleContent: trimmed,
      sourceMap: parsed.hiddenRanges.isEmpty
          ? SourceTextMap.identity(trimmed.length, offset: start)
          : SourceTextMap.identity(input.length)
                .replace([
                  for (final range in parsed.hiddenRanges)
                    (range.start, range.end, 0),
                ])
                .slice(start, start + trimmed.length),
      thinkingTexts: List.unmodifiable(
        parsed.thinkingTexts.map((s) => s.trim()).where((s) => s.isNotEmpty),
      ),
    );
  }

  static RegExpMatch? _nextOutside(
    RegExp expression,
    String input,
    int start,
    List<SourceSpan> protectedRanges,
  ) {
    for (final match in expression.allMatches(input, start)) {
      if (!protectedRanges.any(
        (span) => span.start <= match.start && match.start < span.end,
      )) {
        return match;
      }
    }
    return null;
  }
}
