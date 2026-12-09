import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';

/// 数据库里的一行体积统计。
class DbSlimRow {
  const DbSlimRow({
    required this.label,
    required this.rows,
    required this.bytes,
  });

  final String label;
  final int rows;
  final int bytes;
}

/// 只读扫描结果：各表各类型占多少，以及能省多少（估算）。
class DbSlimReport {
  const DbSlimReport({
    required this.fileBytes,
    required this.parts,
    required this.artifacts,
    required this.promptRows,
    required this.promptBytes,
    required this.totalMessages,
    required this.versionCopies,
    required this.versionGroups,
    required this.encryptedBytes,
    required this.error,
  });

  final int fileBytes;
  final List<DbSlimRow> parts;
  final List<DbSlimRow> artifacts;
  final int promptRows;
  final int promptBytes;
  final int totalMessages;

  /// 所有版本副本数（含每条消息自己的那一版）。
  final int versionCopies;

  /// 有版本的组数（选中的那一版算一组）。
  final int versionGroups;

  /// 估算的加密思考块体积（base64，界面里看不到的那部分）。
  final int encryptedBytes;

  final String? error;

  int get partsBytes => parts.fold(0, (sum, row) => sum + row.bytes);
  int get artifactBytes => artifacts.fold(0, (sum, row) => sum + row.bytes);

  /// 多出来的旧版本份数。
  int get redundantCopies =>
      (versionCopies - versionGroups).clamp(0, versionCopies);

  /// 旧版本的体积：按全部数据等比推算，只是估算。
  int get redundantBytes {
    final all = partsBytes + artifactBytes + promptBytes;
    if (versionCopies <= 0 || all <= 0) return 0;
    return (all * redundantCopies / versionCopies).round();
  }

  static DbSlimReport failed(int fileBytes, String error) => DbSlimReport(
    fileBytes: fileBytes,
    parts: const [],
    artifacts: const [],
    promptRows: 0,
    promptBytes: 0,
    totalMessages: 0,
    versionCopies: 0,
    versionGroups: 0,
    encryptedBytes: 0,
    error: error,
  );
}

/// 简星：只读打开数据库文件做体积统计，不写、不删、不加锁。
///
/// 不借用 App 正在用的 drift 连接，避免和聊天写入互相干扰；
/// 只在独立 isolate 里跑，扫描再慢也不会卡界面。
class DbSlimScanner {
  DbSlimScanner._();

  static DbSlimReport scan(String path) {
    final file = File(path);
    final fileBytes = file.existsSync() ? file.lengthSync() : 0;
    if (!file.existsSync()) {
      return DbSlimReport.failed(fileBytes, '数据库文件不存在');
    }
    Database? db;
    try {
      final opened = sqlite3.open(path, mode: OpenMode.readOnly);
      db = opened;
      opened.execute('PRAGMA busy_timeout = 4000');
      return _collect(opened, fileBytes);
    } catch (error) {
      return DbSlimReport.failed(fileBytes, '$error');
    } finally {
      db?.dispose();
    }
  }

  static DbSlimReport _collect(Database db, int fileBytes) {
    final parts = _groupStats(db, 'message_part_rows', _partLabel);
    final artifacts = _groupStats(db, 'provider_artifact_rows', _artifactLabel);

    var promptRows = 0;
    var promptBytes = 0;
    try {
      final row = db.select(
        'SELECT COUNT(*) AS n, '
        'COALESCE(SUM(LENGTH(CAST(payload AS BLOB))),0) AS b '
        'FROM message_prompt_rows',
      ).first;
      promptRows = (row['n'] as int?) ?? 0;
      promptBytes = (row['b'] as int?) ?? 0;
    } catch (_) {}

    var totalMessages = 0;
    var versionCopies = 0;
    var versionGroups = 0;
    try {
      totalMessages =
          (db.select('SELECT COUNT(*) AS n FROM message_rows').first['n']
                  as int?) ??
          0;
      final groupRow = db.select(
        "SELECT COUNT(*) AS copies, COUNT(DISTINCT group_id) AS groups "
        "FROM message_rows WHERE group_id IS NOT NULL AND group_id <> ''",
      ).first;
      versionCopies = (groupRow['copies'] as int?) ?? 0;
      versionGroups = (groupRow['groups'] as int?) ?? 0;
    } catch (_) {}

    final encryptedBytes = _estimateEncrypted(db);

    return DbSlimReport(
      fileBytes: fileBytes,
      parts: parts,
      artifacts: artifacts,
      promptRows: promptRows,
      promptBytes: promptBytes,
      totalMessages: totalMessages,
      versionCopies: versionCopies,
      versionGroups: versionGroups,
      encryptedBytes: encryptedBytes,
      error: null,
    );
  }

  /// 按 kind 分组统计字节数。CAST 成 BLOB 才是真实字节数，中文一个字三字节。
  static List<DbSlimRow> _groupStats(
    Database db,
    String table,
    String Function(String kind) labelOf,
  ) {
    final rows = <DbSlimRow>[];
    try {
      final rs = db.select(
        'SELECT kind AS k, COUNT(*) AS n, '
        'COALESCE(SUM(LENGTH(CAST(payload AS BLOB))),0) AS b '
        'FROM $table GROUP BY kind ORDER BY b DESC',
      );
      for (final row in rs) {
        rows.add(
          DbSlimRow(
            label: labelOf((row['k'] as String?) ?? ''),
            rows: (row['n'] as int?) ?? 0,
            bytes: (row['b'] as int?) ?? 0,
          ),
        );
      }
    } catch (_) {}
    return rows;
  }

  /// 加密思考块藏在模型原始返回的 JSON 里，抽 200 条算平均占比再推算全体。
  static int _estimateEncrypted(Database db) {
    try {
      final total = db.select(
        "SELECT COUNT(*) AS n, "
        "COALESCE(SUM(LENGTH(CAST(payload AS BLOB))),0) AS b "
        "FROM provider_artifact_rows WHERE payload LIKE '%encrypted_content%'",
      ).first;
      final count = (total['n'] as int?) ?? 0;
      final bytes = (total['b'] as int?) ?? 0;
      if (count == 0 || bytes == 0) return 0;

      final sample = db.select(
        "SELECT payload AS p FROM provider_artifact_rows "
        "WHERE payload LIKE '%encrypted_content%' LIMIT 200",
      );
      var sampledRaw = 0;
      var sampledEncrypted = 0;
      for (final row in sample) {
        final payload = row['p'] as String? ?? '';
        sampledRaw += utf8.encode(payload).length;
        try {
          sampledEncrypted += _encryptedIn(jsonDecode(payload));
        } catch (_) {}
      }
      if (sampledRaw == 0) return 0;
      final ratio = (sampledEncrypted / sampledRaw).clamp(0.0, 1.0);
      return (bytes * ratio).round();
    } catch (_) {
      return 0;
    }
  }

  static int _encryptedIn(Object? node, [int depth = 0]) {
    if (depth > 14) return 0;
    if (node is Map) {
      var sum = 0;
      for (final entry in node.entries) {
        if (entry.key == 'encrypted_content' && entry.value is String) {
          sum += (entry.value as String).length;
        } else {
          sum += _encryptedIn(entry.value, depth + 1);
        }
      }
      return sum;
    }
    if (node is List) {
      var sum = 0;
      for (final value in node) {
        sum += _encryptedIn(value, depth + 1);
      }
      return sum;
    }
    return 0;
  }

  static String _partLabel(String kind) {
    switch (kind) {
      case 'text':
        return '正文';
      case 'reasoning':
        return '思考全文';
      case 'toolCall':
      case 'tool_call':
        return '工具调用';
      case 'toolResult':
      case 'tool_result':
        return '工具返回';
      case 'image':
        return '图片引用';
      case 'file':
        return '文件引用';
      case 'quote':
        return '引用';
      default:
        return kind.isEmpty ? '其他' : kind;
    }
  }

  static String _artifactLabel(String kind) {
    switch (kind) {
      case 'responses_turn':
        return '模型原始返回（OpenAI）';
      case 'claude_turn':
        return '模型原始返回（Claude）';
      case 'claude_thinking_recovery':
        return 'Claude 思考重放';
      case 'claude_container':
        return 'Claude 容器状态';
      case 'gemini_thought_signature':
        return 'Gemini 思考签名';
      case 'carried_text_only':
        return '纯文本承载';
      default:
        return kind.isEmpty ? '其他' : kind;
    }
  }
}
