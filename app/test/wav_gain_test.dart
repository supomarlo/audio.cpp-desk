import 'dart:io';
import 'dart:typed_data';

import 'package:audio_cpp_desk/core/wav_gain.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

Uint8List _wav16(List<int> samples, {int bits = 16}) {
  final dataSize = samples.length * 2;
  final b = BytesBuilder();
  void str(String s) => b.add(s.codeUnits);
  void u32(int v) => b.add(
      [v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff]);
  void u16(int v) => b.add([v & 0xff, (v >> 8) & 0xff]);
  str('RIFF');
  u32(36 + dataSize);
  str('WAVE');
  str('fmt ');
  u32(16);
  u16(1); // PCM
  u16(1); // mono
  u32(8000); // rate
  u32(16000); // byte rate
  u16(2); // block align
  u16(bits);
  str('data');
  u32(dataSize);
  for (final s in samples) {
    final v = s & 0xffff;
    b.add([v & 0xff, (v >> 8) & 0xff]);
  }
  return b.toBytes();
}

void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('wav_gain_test_');
  });

  tearDown(() {
    try {
      temp.deleteSync(recursive: true);
    } catch (_) {}
  });

  test('16-bit PCM 2x 增益与削波', () {
    final input = File(p.join(temp.path, 'in.wav'))
      ..writeAsBytesSync(_wav16([1000, -1000, 20000, -20000, 30000, -30000]));
    final output = p.join(temp.path, 'out.wav');

    final ok = amplifyWav16(input.path, output, 2.0);
    expect(ok, isTrue);

    final bytes = File(output).readAsBytesSync();
    final data = ByteData.sublistView(bytes);
    final samples = <int>[
      for (var i = 44; i + 1 < bytes.length; i += 2)
        data.getInt16(i, Endian.little),
    ];
    expect(samples, [2000, -2000, 32767, -32768, 32767, -32768]);
  });

  test('非 16-bit PCM 返回 false', () {
    final input = File(p.join(temp.path, 'in8.wav'))
      ..writeAsBytesSync(_wav16([0, 1, 2], bits: 8));
    final output = p.join(temp.path, 'out.wav');
    expect(amplifyWav16(input.path, output, 2.0), isFalse);
    expect(File(output).existsSync(), isFalse);
  });
}
