import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// 简星：把 BSDIFF40 差分包和旧安装包合并成新安装包。
///
/// 只做字节级还原：合并结果必须和服务器上的新包完全一致，
/// 否则签名失效、装不上。任何异常都抛出去，让上层退回整包下载。
class BsPatch {
  BsPatch._();

  static const int _headerSize = 32;

  static Future<File> apply({
    required File oldFile,
    required File patchFile,
    required File outFile,
  }) async {
    final patch = await patchFile.readAsBytes();
    if (patch.length < _headerSize) {
      throw const FormatException('补丁文件不完整');
    }
    if (String.fromCharCodes(patch.sublist(0, 8)) != 'BSDIFF40') {
      throw const FormatException('补丁格式不对');
    }
    final ctrlLen = _offtin(patch, 8);
    final diffLen = _offtin(patch, 16);
    final newSize = _offtin(patch, 24);
    if (ctrlLen <= 0 ||
        diffLen <= 0 ||
        newSize <= 0 ||
        _headerSize + ctrlLen + diffLen > patch.length) {
      throw const FormatException('补丁头部数据异常');
    }

    final ctrl = _bunzip(
      patch.sublist(_headerSize, _headerSize + ctrlLen),
    );
    final diff = _bunzip(
      patch.sublist(
        _headerSize + ctrlLen,
        _headerSize + ctrlLen + diffLen,
      ),
    );
    final extra = _bunzip(patch.sublist(_headerSize + ctrlLen + diffLen));

    final old = await oldFile.readAsBytes();
    final out = Uint8List(newSize);
    var oldPos = 0;
    var newPos = 0;
    var ctrlPos = 0;
    var diffPos = 0;
    var extraPos = 0;

    while (newPos < newSize) {
      if (ctrlPos + 24 > ctrl.length) {
        throw const FormatException('补丁控制块越界');
      }
      final addLen = _offtin(ctrl, ctrlPos);
      final copyLen = _offtin(ctrl, ctrlPos + 8);
      final seekLen = _offtin(ctrl, ctrlPos + 16);
      ctrlPos += 24;
      if (addLen < 0 ||
          copyLen < 0 ||
          newPos + addLen + copyLen > newSize ||
          diffPos + addLen > diff.length ||
          extraPos + copyLen > extra.length) {
        throw const FormatException('补丁数据越界');
      }

      // 旧包对应字节 + diff 字节，得到新包这一段。
      for (var i = 0; i < addLen; i++) {
        final source = oldPos + i;
        final base = (source >= 0 && source < old.length) ? old[source] : 0;
        out[newPos + i] = (diff[diffPos + i] + base) & 0xFF;
      }
      newPos += addLen;
      oldPos += addLen;
      diffPos += addLen;

      // extra 段直接照抄。
      if (copyLen > 0) {
        out.setRange(newPos, newPos + copyLen, extra, extraPos);
        newPos += copyLen;
        extraPos += copyLen;
      }
      oldPos += seekLen;
    }

    if (outFile.existsSync()) outFile.deleteSync();
    await outFile.writeAsBytes(out, flush: true);
    return outFile;
  }

  static List<int> _bunzip(List<int> bytes) {
    final decoded = BZip2Decoder().decodeBytes(bytes);
    if (decoded is! List<int>) {
      throw const FormatException('补丁解压失败');
    }
    return decoded;
  }

  /// BSDIFF40 的 64 位整数：小端，最高位是符号位。
  static int _offtin(List<int> buf, int offset) {
    var value = buf[offset + 7] & 0x7F;
    for (var i = 6; i >= 0; i--) {
      value = value * 256 + buf[offset + i];
    }
    return (buf[offset + 7] & 0x80) != 0 ? -value : value;
  }
}
