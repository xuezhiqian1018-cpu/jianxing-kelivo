import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 简星更新清单：服务器上一个 json 就是全部依据，不走应用商店。
class AppUpdateInfo {
  const AppUpdateInfo({
    required this.version,
    required this.build,
    required this.url,
    this.notes,
    this.size,
    this.sha256,
  });

  final String version;
  final int build;
  final String url;
  final String? notes;
  final int? size;
  final String? sha256;

  String get label => version.isEmpty ? '新版本' : version;
}

class UpdateDownloadCancelled implements Exception {
  const UpdateDownloadCancelled();
}

class UpdateDownloadFailed implements Exception {
  const UpdateDownloadFailed(this.message);

  final String message;

  @override
  String toString() => message;
}

class AppUpdateService {
  AppUpdateService._();

  /// 改服务器上这个文件就等于发布新版本。
  static const String manifestUrl = 'http://118.178.110.124:8891/jx_version';

  /// 与 pubspec.yaml 的 +N 一致，发版时同步改。仅在拿不到系统版本号时兜底。
  static const int currentBuild = 172;

  /// 与 pubspec.yaml 的版本名一致，发版时同步改。同样只作兜底。
  ///
  /// 判断新旧用版本名（1.27.24 这种），不能用系统返回的 versionCode：
  /// 这个包的 versionCode 是 2170，和 +170 完全不是一回事，拿它对不上。
  static const String currentVersion = '1.27.26';
  static const MethodChannel _installer = MethodChannel('jianxing.installer');

  /// 用户点了「直接进入」的版本号，存在本地，这一版就不再提示。
  static const String _skippedBuildKey = 'jx.update.skipped_build';

  static Future<int> skippedBuild() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getInt(_skippedBuildKey) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  static Future<void> skipBuild(int build) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_skippedBuildKey, build);
    } catch (_) {}
  }

  /// 启动时悄悄查一次。任何失败都当作「没有更新」，绝不能挡住进 App。
  static Future<AppUpdateInfo?> checkQuietly() async {
    if (!Platform.isAndroid) return null;
    try {
      final localVersion = await _localVersion();
      final response = await http
          .get(Uri.parse(manifestUrl))
          .timeout(const Duration(milliseconds: 3000));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      if (decoded is! Map) return null;
      final data = Map<String, dynamic>.from(decoded);
      final remoteVersion = (data['version'] as String?)?.trim() ?? '';
      final remoteBuild = (data['build'] as num?)?.toInt() ?? 0;
      final url = (data['url'] as String?)?.trim() ?? '';
      if (url.isEmpty) return null;
      if (remoteVersion.contains('.')) {
        if (!_isNewerVersion(remoteVersion, localVersion)) return null;
      } else {
        final current = await _localBuild();
        if (remoteBuild <= current) return null;
      }
      // 点过「直接进入」的版本不再弹，下一个版本照常提示。
      if (remoteBuild > 0 && remoteBuild <= await skippedBuild()) return null;
      return AppUpdateInfo(
        version: (data['version'] as String?)?.trim() ?? '',
        build: remoteBuild,
        url: url,
        notes: (data['notes'] as String?)?.trim(),
        size: (data['size'] as num?)?.toInt(),
        sha256: (data['sha256'] as String?)?.trim(),
      );
    } catch (_) {
      return null;
    }
  }

  /// 取本机版本名（1.27.24）。插件失败就用内置常量。
  static Future<String> _localVersion() async {
    try {
      final package = await PackageInfo.fromPlatform();
      final version = package.version.trim();
      if (version.contains('.')) return version;
    } catch (_) {}
    return currentVersion;
  }

  /// 按点分段比较版本名，remote 比 local 新才返回 true。
  static bool _isNewerVersion(String remote, String local) {
    final a = remote.split('.');
    final b = local.split('.');
    for (var i = 0; i < 3; i++) {
      final x = i < a.length ? (int.tryParse(a[i]) ?? 0) : 0;
      final y = i < b.length ? (int.tryParse(b[i]) ?? 0) : 0;
      if (x != y) return x > y;
    }
    return false;
  }

  /// 取本机版本号：插件成功就用它，失败或取不到就用内置常量。
  static Future<int> _localBuild() async {
    try {
      final package = await PackageInfo.fromPlatform();
      final parsed = int.tryParse(package.buildNumber.trim()) ?? 0;
      if (parsed > 0) return parsed;
    } catch (_) {}
    return currentBuild;
  }

  static Future<File> download(
    AppUpdateInfo info, {
    void Function(int received, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final base =
        await getExternalStorageDirectory() ??
        await getApplicationSupportDirectory();
    final directory = Directory('${base.path}/update');
    if (!directory.existsSync()) {
      directory.createSync(recursive: true);
    }
    final file = File('${directory.path}/jianxing-${info.build}.apk');
    if (file.existsSync()) file.deleteSync();

    final client = http.Client();
    final sink = file.openWrite();
    var closed = false;
    try {
      final response = await client.send(
        http.Request('GET', Uri.parse(info.url)),
      );
      if (response.statusCode != 200) {
        throw UpdateDownloadFailed('下载失败（${response.statusCode}）');
      }
      final total = response.contentLength ?? info.size ?? 0;
      var received = 0;
      await for (final chunk in response.stream) {
        if (isCancelled?.call() ?? false) {
          throw const UpdateDownloadCancelled();
        }
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
      await sink.close();
      closed = true;

      final expected = info.sha256?.toLowerCase();
      if (expected != null && expected.isNotEmpty) {
        final digest = await sha256.bind(file.openRead()).first;
        if (digest.toString() != expected) {
          if (file.existsSync()) file.deleteSync();
          throw const UpdateDownloadFailed('安装包校验不通过，请重新下载');
        }
      }
      return file;
    } finally {
      if (!closed) {
        try {
          await sink.close();
        } catch (_) {}
      }
      client.close();
    }
  }

  static Future<bool> canInstall() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _installer.invokeMethod<bool>('canInstall') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openInstallSettings() async {
    try {
      await _installer.invokeMethod<void>('openInstallSettings');
    } catch (_) {}
  }

  static Future<bool> install(File apk) async {
    try {
      return await _installer.invokeMethod<bool>('installApk', {
            'path': apk.path,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }
}
