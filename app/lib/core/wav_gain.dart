import 'dart:io';
import 'dart:typed_data';

/// 对 16-bit PCM WAV 做线性增益；成功返回 true。
///
/// 非 PCM / 非 16-bit 时返回 false，调用方可以用 `audio2wav` 转成
/// 16-bit PCM 后再试。超出 int16 范围的样本会被硬削波。
bool amplifyWav16(String inputPath, String outputPath, double gain) {
  final bytes = File(inputPath).readAsBytesSync();
  if (bytes.length < 44) return false;
  if (String.fromCharCodes(bytes.sublist(0, 4)) != 'RIFF') return false;
  if (String.fromCharCodes(bytes.sublist(8, 12)) != 'WAVE') return false;
  final data = ByteData.sublistView(bytes);
  var offset = 12;
  int? dataOffset;
  var dataSize = 0;
  var audioFormat = 0;
  var bitsPerSample = 0;
  while (offset + 8 <= bytes.length) {
    final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
    final size = data.getUint32(offset + 4, Endian.little);
    final body = offset + 8;
    if (id == 'fmt ' && size >= 16 && body + 16 <= bytes.length) {
      audioFormat = data.getUint16(body, Endian.little);
      bitsPerSample = data.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      dataOffset = body;
      dataSize = size;
      break;
    }
    offset = body + size + (size.isOdd ? 1 : 0);
  }
  if (audioFormat != 1 || bitsPerSample != 16 || dataOffset == null) {
    return false;
  }
  final end = (dataOffset + dataSize).clamp(dataOffset, bytes.length).toInt();
  final out = Uint8List.fromList(bytes);
  final outData = ByteData.sublistView(out);
  for (var i = dataOffset; i + 1 < end; i += 2) {
    final sample = data.getInt16(i, Endian.little);
    var value = (sample * gain).round();
    if (value > 32767) value = 32767;
    if (value < -32768) value = -32768;
    outData.setInt16(i, value, Endian.little);
  }
  File(outputPath).writeAsBytesSync(out);
  return true;
}
