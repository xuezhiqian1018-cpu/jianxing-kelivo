import 'dart:isolate';

import 'package:flutter/material.dart';

import '../../../core/database/app_database.dart';
import '../../../core/services/storage/db_slim_scanner.dart';
import '../../../utils/app_directories.dart';

/// 简星：数据库体积明细（只读）。
///
/// 只看不删：这次只统计数据库里各块占多少、旧版本和加密块能省多少，
/// 不改动任何数据。
class DbSlimPage extends StatefulWidget {
  const DbSlimPage({super.key});

  @override
  State<DbSlimPage> createState() => _DbSlimPageState();
}

class _DbSlimPageState extends State<DbSlimPage> {
  DbSlimReport? _report;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final directory = await AppDirectories.getAppDataDirectory();
      final path = '${directory.path}/${AppDatabase.databaseFileName}';
      final report = await Isolate.run(() => DbSlimScanner.scan(path));
      if (!mounted) return;
      setState(() {
        _report = report;
        _error = report.error;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  String _size(int bytes) {
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / 1024 / 1024 / 1024).toStringAsFixed(2)} GB';
    }
    if (bytes >= 1024 * 1024) {
      return '${(bytes / 1024 / 1024).toStringAsFixed(2)} MB';
    }
    if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '$bytes B';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('数据库明细'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _scan,
            icon: const Icon(Icons.refresh),
            tooltip: '重新扫描',
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 120,
              child: LinearProgressIndicator(minHeight: 2),
            ),
            SizedBox(height: 16),
            Text('正在读取数据库', style: TextStyle(fontSize: 13)),
          ],
        ),
      );
    }
    final report = _report;
    if (_error != null || report == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('扫描失败', style: TextStyle(fontSize: 15)),
              const SizedBox(height: 8),
              Text(
                _error ?? '未知错误',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 16),
              TextButton(onPressed: _scan, child: const Text('重试')),
            ],
          ),
        ),
      );
    }
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurface.withValues(alpha: 0.6);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        _card(
          context,
          title: '数据库文件',
          children: [
            _row('总大小', report.fileBytes, muted: muted),
            _row('消息条数', null, muted: muted, text: '${report.totalMessages} 条'),
          ],
        ),
        _card(
          context,
          title: '消息与思考',
          children: [
            for (final row in report.parts)
              _row(
                row.label,
                row.bytes,
                muted: muted,
                note: '${row.rows} 条',
              ),
            if (report.parts.isEmpty) _empty(muted),
          ],
        ),
        _card(
          context,
          title: '模型原始返回（重放用）',
          children: [
            for (final row in report.artifacts)
              _row(
                row.label,
                row.bytes,
                muted: muted,
                note: '${row.rows} 条',
              ),
            if (report.artifacts.isEmpty) _empty(muted),
          ],
        ),
        _card(
          context,
          title: '提示词快照',
          children: [
            _row(
              '发出消息的完整文本',
              report.promptBytes,
              muted: muted,
              note: '${report.promptRows} 条',
            ),
          ],
        ),
        _card(
          context,
          title: '能省多少（估算）',
          children: [
            _row(
              '旧版本副本',
              report.redundantBytes,
              muted: muted,
              note: '${report.redundantCopies} 份',
            ),
            _row(
              '加密思考块（界面看不到）',
              report.encryptedBytes,
              muted: muted,
            ),
            Divider(height: 20, color: theme.dividerColor),
            _row(
              '合计',
              report.redundantBytes + report.encryptedBytes,
              muted: muted,
              bold: true,
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            '这次只读取，没有删除或修改任何数据。数字是按比例估算的，'
            '真正清理时会先备份数据库。',
            style: TextStyle(fontSize: 12, height: 1.6, color: muted),
          ),
        ),
      ],
    );
  }

  Widget _card(
    BuildContext context, {
    required String title,
    required List<Widget> children,
  }) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.dividerColor.withValues(alpha: 0.6)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          ...children,
        ],
      ),
    );
  }

  Widget _row(
    String label,
    int? bytes, {
    required Color muted,
    String? note,
    String? text,
    bool bold = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          if (note != null)
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: Text(
                note,
                style: TextStyle(fontSize: 11.5, color: muted),
              ),
            ),
          Text(
            text ?? _size(bytes ?? 0),
            style: TextStyle(
              fontSize: 13,
              color: muted,
              fontWeight: bold ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  Widget _empty(Color muted) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Text('没有数据', style: TextStyle(fontSize: 12, color: muted)),
  );
}
