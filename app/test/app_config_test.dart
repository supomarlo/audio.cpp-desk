import 'package:audio_cpp_desk/core/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('player_volume 默认 1.0，读取时限制在 0..1', () {
    expect(AppConfig().playerVolume, 1.0);
    expect(AppConfig.fromJson(const {}).playerVolume, 1.0);
    expect(
      AppConfig.fromJson(const {'player_volume': 1.5}).playerVolume,
      1.0,
    );
    expect(
      AppConfig.fromJson(const {'player_volume': -0.5}).playerVolume,
      0.0,
    );
    expect(
      AppConfig.fromJson(const {'player_volume': 0.7}).playerVolume,
      0.7,
    );
  });

  test('player_volume 序列化往返', () {
    final restored = AppConfig.fromJson(
      Map<String, dynamic>.from(AppConfig(playerVolume: 0.4).toJson()),
    );
    expect(restored.playerVolume, 0.4);
  });
}
