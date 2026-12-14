import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/services/update/bs_patch.dart' show BsPatch;

/// 与 app_update_service.dart 的 _isNewerVersion 同一规则（按点分段比较版本名）。
bool isNewer(String remote, String local) {
  final a = remote.split('.');
  final b = local.split('.');
  for (var i = 0; i < 3; i++) {
    final x = i < a.length ? (int.tryParse(a[i]) ?? 0) : 0;
    final y = i < b.length ? (int.tryParse(b[i]) ?? 0) : 0;
    if (x != y) return x > y;
  }
  return false;
}

void main() {
  group('更新版本比较', () {
    test('1.27.32 > 1.27.31', () => expect(isNewer('1.27.32', '1.27.31'), isTrue));
    test('同版本不再提示', () => expect(isNewer('1.27.31', '1.27.31'), isFalse));
    test('跨小版本 1.28.0 > 1.27.32', () => expect(isNewer('1.28.0', '1.27.32'), isTrue));
    test('跨大版本 2.0.0 > 1.99.99', () => expect(isNewer('2.0.0', '1.99.99'), isTrue));
    test('旧服务器版本不提示', () => expect(isNewer('1.27.30', '1.27.32'), isFalse));
    test('版本号缺段也不崩', () => expect(isNewer('1.27', '1.27.0'), isFalse));
  });

  test('补丁类可被正常引用（防误删）', () {
    expect(BsPatch, isNotNull);
  });
}
