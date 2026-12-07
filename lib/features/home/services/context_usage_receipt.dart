import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 简星：上下文用量的「回执」存档。
///
/// 目的只有一个——App 重启后，输入框上方那圈百分比仍然显示上一次回复时
/// 已经校准过的实测值，而不是退回粗略估算（以前冷启动后要等发一条消息
/// 才会重新变准）。
///
/// 数据形态刻意做得极轻：每段对话存一条几十字节的记录，只放模型标识、
/// 配置指纹、上下文版本号、实测总量与分段数值。**不写任何聊天内容，
/// 不碰聊天数据库，也不做任何数据库结构变更**——只占 SharedPreferences
/// 里的一个字符串键，出问题删掉这个键即可完全复原。
class ContextUsageReceipt {
  const ContextUsageReceipt({
    required this.providerKey,
    required this.modelId,
    required this.assistantId,
    required this.fingerprint,
    required this.revision,
    required this.total,
    required this.inputTokens,
    required this.computedAt,
    required this.buckets,
  });

  final String providerKey;
  final String modelId;
  final String? assistantId;

  /// 请求配置指纹：模型参数、指令、世界书等变了就对不上，回执自动作废。
  final String fingerprint;

  /// 聊天上下文版本号：消息增删改了就对不上，避免拿旧的实测值充数。
  final int revision;

  final int total;
  final int? inputTokens;
  final DateTime computedAt;

  /// 分段数值（不含草稿），顺序固定为 [_valueKeys]。
  final List<int>? buckets;

  static const valueKeys = <String>[
    'system',
    'injections',
    'history',
    'tools',
    'attachments',
    'memory',
    'worldBook',
    'skills',
    'workspace',
    'search',
    'mcpTools',
  ];

  Map<String, Object?> toJson() => {
    'p': providerKey,
    'm': modelId,
    'a': assistantId,
    'f': fingerprint,
    'r': revision,
    't': total,
    'i': inputTokens,
    'at': computedAt.toUtc().millisecondsSinceEpoch,
    if (buckets != null) 'b': buckets,
  };

  static ContextUsageReceipt? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final providerKey = raw['p'];
    final modelId = raw['m'];
    final fingerprint = raw['f'];
    final revision = raw['r'];
    final total = raw['t'];
    final at = raw['at'];
    if (providerKey is! String ||
        modelId is! String ||
        fingerprint is! String ||
        revision is! int ||
        total is! int ||
        total < 0 ||
        at is! int) {
      return null;
    }
    final inputTokens = raw['i'];
    if (inputTokens != null && (inputTokens is! int || inputTokens < 0)) {
      return null;
    }
    final assistantId = raw['a'];
    List<int>? buckets;
    final rawBuckets = raw['b'];
    if (rawBuckets is List && rawBuckets.length == valueKeys.length) {
      var remaining = total;
      for (final value in rawBuckets) {
        if (value is! int || value < 0 || value > remaining) return null;
        remaining -= value;
      }
      // 分段之和必须正好等于总量，否则说明存档被改坏，宁可不用。
      if (remaining != 0) return null;
      buckets = rawBuckets.cast<int>();
    }
    return ContextUsageReceipt(
      providerKey: providerKey,
      modelId: modelId,
      assistantId: assistantId is String ? assistantId : null,
      fingerprint: fingerprint,
      revision: revision,
      total: total,
      inputTokens: inputTokens as int?,
      computedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      buckets: buckets,
    );
  }
}

class ContextUsageReceiptStore {
  ContextUsageReceiptStore({
    Future<SharedPreferences> Function()? preferences,
  }) : _preferences = preferences ?? SharedPreferences.getInstance;

  static const preferenceKey = 'context_usage_receipts_v1';
  static const _maxThreads = 24;

  final Future<SharedPreferences> Function() _preferences;
  final _entries = <String, ContextUsageReceipt>{};
  Future<void>? _loading;
  Future<void> _writes = Future<void>.value();
  bool _loaded = false;

  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loading ??= _load().whenComplete(() {
      _loaded = true;
      _loading = null;
    });
  }

  ContextUsageReceipt? read(String conversationId) => _entries[conversationId];

  Future<void> _load() async {
    try {
      final prefs = await _preferences();
      final raw = prefs.getString(preferenceKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      for (final entry in decoded.entries) {
        final key = entry.key;
        if (key is! String) continue;
        final receipt = ContextUsageReceipt.fromJson(entry.value);
        if (receipt != null) _entries[key] = receipt;
      }
    } catch (error) {
      debugPrint('读取上下文用量回执失败：$error');
    }
  }

  Future<void> write(String conversationId, ContextUsageReceipt receipt) {
    _entries[conversationId] = receipt;
    _prune();
    return _writes = _writes.then((_) => _persist());
  }

  void _prune() {
    if (_entries.length <= _maxThreads) return;
    final ordered = _entries.entries.toList()
      ..sort((a, b) => b.value.computedAt.compareTo(a.value.computedAt));
    _entries
      ..clear()
      ..addEntries(ordered.take(_maxThreads));
  }

  Future<void> _persist() async {
    try {
      final prefs = await _preferences();
      await prefs.setString(
        preferenceKey,
        jsonEncode({
          for (final entry in _entries.entries) entry.key: entry.value.toJson(),
        }),
      );
    } catch (error) {
      debugPrint('写入上下文用量回执失败：$error');
    }
  }
}
