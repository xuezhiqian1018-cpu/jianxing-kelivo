import 'package:flutter/material.dart';

import 'app_update_service.dart';

const Color _ink = Color(0xFF1A1A1A);
const Color _muted = Color(0xFF9A9A9A);
const Color _line = Color(0xFFE8E8E8);

/// 简星：查到新版本时才出现的更新页，没有更新时用户看不到。
class JianxingUpdateApp extends StatelessWidget {
  const JianxingUpdateApp({
    super.key,
    required this.info,
    required this.onSkip,
  });

  final AppUpdateInfo info;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFFDFDFD),
        colorScheme: ColorScheme.fromSeed(
          seedColor: _ink,
          brightness: Brightness.light,
        ),
      ),
      home: _UpdateScreen(info: info, onSkip: onSkip),
    );
  }
}

enum _Stage { preparing, needPermission, downloading, installing, failed }

class _UpdateScreen extends StatefulWidget {
  const _UpdateScreen({required this.info, required this.onSkip});

  final AppUpdateInfo info;
  final VoidCallback onSkip;

  @override
  State<_UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<_UpdateScreen>
    with WidgetsBindingObserver {
  _Stage _stage = _Stage.preparing;
  int _received = 0;
  int _total = 0;
  String _message = '正在检查更新';
  bool _cancelled = false;
  String _mode = 'full';
  bool _merging = false;
  AppLifecycleState? _lastState;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _begin());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelled = true;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 从「允许安装应用」设置页回来时重新判断一次权限。
    if (_lastState == AppLifecycleState.paused &&
        state == AppLifecycleState.resumed &&
        _stage == _Stage.needPermission) {
      _begin();
    }
    _lastState = state;
  }

  Future<void> _begin() async {
    if (!mounted) return;
    setState(() {
      _stage = _Stage.preparing;
      _message = '正在检查更新';
    });
    final allowed = await AppUpdateService.canInstall();
    if (!mounted) return;
    if (!allowed) {
      setState(() {
        _stage = _Stage.needPermission;
        _message = '需要允许简星安装应用';
      });
      return;
    }
    await _download();
  }

  Future<void> _download() async {
    setState(() {
      _cancelled = false;
      _received = 0;
      _total = widget.info.size ?? 0;
      _stage = _Stage.downloading;
    });
    try {
      final file = await AppUpdateService.prepare(
        widget.info,
        isCancelled: () => _cancelled,
        onStage: (stage) {
          if (!mounted) return;
          setState(() {
            if (stage == 'merge') {
              _merging = true;
              _stage = _Stage.installing;
            } else {
              _mode = stage;
              if (stage == 'patch') {
                _total = widget.info.patchSize ?? _total;
              }
            }
          });
        },
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            if (total > 0) _total = total;
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _merging = false;
        _stage = _Stage.installing;
      });
      final opened = await AppUpdateService.install(file);
      if (!mounted) return;
      if (!opened) {
        setState(() {
          _stage = _Stage.failed;
          _message = '没能打开安装界面，请重试';
        });
      }
    } on UpdateDownloadCancelled {
      // 用户点了稍后，不算错误。
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.failed;
        _message = error is UpdateDownloadFailed ? error.message : '更新失败，请重试';
      });
    }
  }

  double? get _progress {
    if (_total <= 0) return null;
    return (_received / _total).clamp(0.0, 1.0);
  }

  String get _sizeText {
    if (_total <= 0 || _received <= 0) return '';
    String mb(int bytes) => (bytes / 1024 / 1024).toStringAsFixed(1);
    return '${mb(_received)} / ${mb(_total)} MB';
  }

  String get _statusText {
    switch (_stage) {
      case _Stage.preparing:
        return _message;
      case _Stage.needPermission:
        return '需要允许「安装未知应用」，才能完成更新';
      case _Stage.downloading:
        final progress = _progress;
        final percent = progress == null
            ? ''
            : '${(progress * 100).toStringAsFixed(0)}%';
        final size = _sizeText;
        final label = _mode == 'patch' ? '增量' : '完整包';
        if (size.isEmpty) return '正在下载$label $percent'.trim();
        return '正在下载$label $percent\n$size';
      case _Stage.installing:
        return _merging ? '正在合并更新' : '已下载完成，正在打开安装界面';
      case _Stage.failed:
        return _message;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFFDFDFD),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 44),
          // 简星：Column 是收缩宽度，下载态只有一个窄按钮时整块会靠左。
          // 显式撑满可用宽度，子元素才会真的居中。
          child: SizedBox(
            width: double.infinity,
            child: Column(
              children: [
              const Spacer(),
              const Text(
                '简星',
                style: TextStyle(
                  fontSize: 32,
                  height: 1.2,
                  letterSpacing: 10,
                  fontWeight: FontWeight.w300,
                  color: _ink,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '版本 ${widget.info.label}',
                style: const TextStyle(
                  fontSize: 12,
                  letterSpacing: 1.2,
                  color: _muted,
                ),
              ),
              const SizedBox(height: 44),
              _indicator(),
              const SizedBox(height: 16),
              Text(
                _statusText,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.6,
                  color: _muted,
                ),
              ),
              const Spacer(),
              _actions(),
              const SizedBox(height: 16),
            ],
            ),
          ),
        ),
      ),
    );
  }

  /// 先不更新：取消下载、记下这个版本、直接进 App。
  /// 下次发新版本（版本号更高）还会正常提示。
  Future<void> _skipAndEnter() async {
    _cancelled = true;
    await AppUpdateService.skipBuild(widget.info.build);
    widget.onSkip();
  }

  Widget _indicator() {
    final showBar =
        _stage == _Stage.downloading || _stage == _Stage.installing;
    return SizedBox(
      width: 176,
      height: 2,
      child: showBar
          ? LinearProgressIndicator(
              value: _stage == _Stage.installing ? 1 : _progress,
              minHeight: 2,
              backgroundColor: _line,
              color: _ink,
            )
          : const ColoredBox(color: _line),
    );
  }

  Widget _actions() {
    if (_stage == _Stage.needPermission) {
      return Column(
        children: [
          _primaryButton('去授权', AppUpdateService.openInstallSettings),
          const SizedBox(height: 6),
          _textButton('直接进入', _skipAndEnter),
        ],
      );
    }
    if (_stage == _Stage.failed) {
      return Column(
        children: [
          _primaryButton('重试', _begin),
          const SizedBox(height: 6),
          _textButton('直接进入', _skipAndEnter),
        ],
      );
    }
    if (_stage == _Stage.downloading) {
      return _textButton('直接进入', _skipAndEnter);
    }
    return _textButton('直接进入', _skipAndEnter);
  }

  Widget _primaryButton(String label, VoidCallback onTap) {
    return SizedBox(
      width: double.infinity,
      height: 46,
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: _ink,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(23),
          ),
        ),
        child: Text(
          label,
          style: const TextStyle(fontSize: 14, letterSpacing: 2),
        ),
      ),
    );
  }

  Widget _textButton(String label, VoidCallback onTap) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        foregroundColor: _muted,
        minimumSize: const Size(0, 40),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13, letterSpacing: 2),
      ),
    );
  }
}
