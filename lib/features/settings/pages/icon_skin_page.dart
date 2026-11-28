import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../icons/lucide_adapter.dart';

/// 简星：桌面图标皮肤切换。
class IconSkinPage extends StatefulWidget {
  const IconSkinPage({super.key});

  static const _channel = MethodChannel('app.icon_skin');
  static const _prefKey = 'jianxing.icon_skin';
  static const skins = <(String key, String label)>[
    ('pink', '粉'),
    ('blue', '蓝'),
    ('purple', '紫'),
    ('slate', '灰'),
    ('gold', '金'),
  ];

  @override
  State<IconSkinPage> createState() => _IconSkinPageState();
}

class _IconSkinPageState extends State<IconSkinPage> {
  String _current = 'pink';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(IconSkinPage._prefKey) ?? 'pink';
    if (mounted) setState(() => _current = saved);
  }

  Future<void> _apply(String key) async {
    try {
      await IconSkinPage._channel.invokeMethod<bool>('switchIcon', key);
    } catch (_) {}
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(IconSkinPage._prefKey, key);
    if (mounted) setState(() => _current = key);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('已切换图标，回到桌面查看新图标'),
          duration: Duration(seconds: 2),
        ),
      );
    }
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
          final (key, label) = IconSkinPage.skins[i];
          final selected = key == _current;
          return Card(
            child: ListTile(
              leading: Icon(Lucide.Image, color: cs.primary),
              title: Text(label),
              trailing: selected
                  ? Icon(Icons.check_circle, color: cs.primary)
                  : const Icon(Icons.circle_outlined),
              onTap: () => _apply(key),
            ),
          );
        },
      ),
    );
  }
}
