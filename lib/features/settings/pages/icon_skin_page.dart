import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 简星：桌面图标皮肤切换。
class IconSkinPage extends StatefulWidget {
  const IconSkinPage({super.key});

  static const _channel = MethodChannel('app.icon_skin');
  static const _prefKey = 'jianxing.icon_skin';
  /// key、名称、对应图标资源（与 Android activity-alias 皮肤一一对应）。
  static const skins = <(String key, String label, String asset)>[
    ('pink', '粉', 'assets/iconskin/ic_pink.png'),
    ('blue', '蓝', 'assets/iconskin/ic_blue.png'),
    ('purple', '紫', 'assets/iconskin/ic_purple.png'),
    ('slate', '灰', 'assets/iconskin/ic_slate.png'),
    ('gold', '金', 'assets/iconskin/ic_gold.png'),
  ];

  @override
  State<IconSkinPage> createState() => _IconSkinPageState();
}

class _IconSkinPageState extends State<IconSkinPage> {
  String _current = 'pink';
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    // 以系统实际启用的 alias 为准，避免覆盖安装后本地记录与桌面图标不一致。
    String? real;
    try {
      real = await IconSkinPage._channel.invokeMethod<String>('getIconSkin');
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    final saved = real ?? prefs.getString(IconSkinPage._prefKey) ?? 'pink';
    if (mounted) setState(() => _current = saved);
  }

  Future<void> _apply(String key) async {
    if (_busy || key == _current) return;
    setState(() => _busy = true);
    String? error;
    try {
      final ok = await IconSkinPage._channel.invokeMethod<bool>('switchIcon', key);
      if (ok == false) error = '切换失败';
    } on PlatformException catch (e) {
      error = e.message ?? '切换失败';
    } catch (_) {
      error = '切换失败';
    }
    if (error == null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(IconSkinPage._prefKey, key);
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (error == null) _current = key;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(error ?? '已切换图标，应用即将重启以更新桌面图标'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('图标皮肤')),
      body: ListView.builder(
        padding: const EdgeInsets.all(12),
        itemCount: IconSkinPage.skins.length,
        itemBuilder: (_, i) {
          final (key, label, asset) = IconSkinPage.skins[i];
          final selected = key == _current;
          return Card(
            child: ListTile(
              leading: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.asset(asset, width: 44, height: 44, fit: BoxFit.cover),
              ),
              title: Text(label),
              subtitle: selected ? const Text('当前使用') : null,
              trailing: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : selected
                      ? Icon(Icons.check_circle, color: cs.primary)
                      : const Icon(Icons.circle_outlined),
              onTap: _busy ? null : () => _apply(key),
            ),
          );
        },
      ),
    );
  }
}
