import 'package:flutter_riverpod/legacy.dart';

import '../core/audio_player.dart';
import 'app_providers.dart';

final audioPlayerProvider =
    ChangeNotifierProvider<AudioPlayerController>((ref) {
  final c = AudioPlayerController(
    paths: ref.watch(appPathsProvider),
    initialVolume: ref.read(appConfigProvider).playerVolume,
  );
  ref.onDispose(c.dispose);
  return c;
});
