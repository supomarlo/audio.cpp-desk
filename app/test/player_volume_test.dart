import 'package:audio_cpp_desk/core/player_volume.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('音量快捷键步进：首次跨过 100% 对齐到 100%', () {
    expect(steppedVolume(0.96, 0.05), closeTo(1.0, 1e-9));
    expect(steppedVolume(0.99, 0.05), closeTo(1.0, 1e-9));
    expect(steppedVolume(0.95, 0.05), closeTo(1.0, 1e-9));
    // 已经在 100% 时，下一步才进入增强区间。
    expect(steppedVolume(1.0, 0.05), closeTo(1.05, 1e-9));
    expect(steppedVolume(1.05, -0.05), closeTo(1.0, 1e-9));
    // 上下限。
    expect(steppedVolume(0.0, -0.05), 0.0);
    expect(steppedVolume(1.98, 0.05), closeTo(2.0, 1e-9));
  });
}
