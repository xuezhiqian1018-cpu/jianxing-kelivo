import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:Kelivo/core/services/update/bs_patch.dart';

void main() {
  test('BSDIFF40 合并结果与目标文件完全一致', () async {
    final root = Directory.current.path;
    final out = File('${Directory.systemTemp.path}/jx_selfcheck_merged.bin');
    if (out.existsSync()) out.deleteSync();

    final merged = await BsPatch.apply(
      oldFile: File('$root/test/fixtures/jx_old.bin'),
      patchFile: File('$root/test/fixtures/jx_patch.bin'),
      outFile: out,
    );

    final bytes = await merged.readAsBytes();
    expect(bytes.length, 30006);
    expect(String.fromCharCodes(bytes.sublist(bytes.length - 6)), 'JXTAIL');
    expect(
      sha256.convert(bytes).toString(),
      '1085310e91bd9e962d9946a156c5bcdf4b0f3f28ae6b1dcd6cbb3c3870c18536',
    );
    if (out.existsSync()) out.deleteSync();
  });

  test('补丁文件不对时抛异常，不产出半截文件', () async {
    final root = Directory.current.path;
    final wrong = File('${Directory.systemTemp.path}/jx_wrong_patch.bin');
    await wrong.writeAsString('not a real patch at all, definitely');
    final out = File('${Directory.systemTemp.path}/jx_selfcheck_bad.bin');
    await expectLater(
      BsPatch.apply(
        oldFile: File('$root/test/fixtures/jx_old.bin'),
        patchFile: wrong,
        outFile: out,
      ),
      throwsA(isA<FormatException>()),
    );
    expect(out.existsSync(), isFalse);
    if (wrong.existsSync()) wrong.deleteSync();
  });
}
