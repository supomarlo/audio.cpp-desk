import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../providers/player_providers.dart';

String _fmt(Duration d) {
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$m:$s';
}

/// 播放器：无播放内容时不占位。
class PlayerBar extends ConsumerWidget {
  const PlayerBar({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final player = ref.watch(audioPlayerProvider);
    if (player.currentPath == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final total = player.duration.inMilliseconds <= 0
        ? 1.0
        : player.duration.inMilliseconds.toDouble();
    final pos = player.position.inMilliseconds
        .clamp(0, player.duration.inMilliseconds)
        .toDouble();

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: Container(
          padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
          child: Row(
          children: [
            IconButton.filled(
              onPressed: player.toggle,
              icon: Icon(player.playing ? Icons.pause : Icons.play_arrow),
              style: IconButton.styleFrom(
                backgroundColor: scheme.primary,
                foregroundColor: scheme.onPrimary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    player.title.isNotEmpty
                        ? player.title
                        : p.basename(player.currentPath ?? ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      SizedBox(
                        width: 40,
                        child: Text(_fmt(player.position),
                            style: theme.textTheme.labelSmall?.copyWith(
                                color: scheme.onSurfaceVariant)),
                      ),
                      Expanded(
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2,
                            thumbShape: const RoundSliderThumbShape(
                                enabledThumbRadius: 6),
                            overlayShape: const RoundSliderOverlayShape(
                                overlayRadius: 12),
                          ),
                          child: Slider(
                            value: pos,
                            max: total,
                            onChanged: (v) => player
                                .seek(Duration(milliseconds: v.toInt())),
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 40,
                        child: Text(
                          _fmt(player.duration),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            const _VolumeControl(),
            const SizedBox(width: 4),
            IconButton(
              icon: const Icon(Icons.close, size: 20),
              visualDensity: VisualDensity.compact,
              onPressed: player.stop,
            ),
          ],
        ),
      ),
    ),
  );
  }
}

/// 音量控制：滑动条只到 100%；超过 100% 由 ↑ 快捷键临时提升。
/// 百分比只在改动时以浮标显示，约 0.8 秒后消失。
class _VolumeControl extends ConsumerStatefulWidget {
  const _VolumeControl();

  @override
  ConsumerState<_VolumeControl> createState() => _VolumeControlState();
}

class _VolumeControlState extends ConsumerState<_VolumeControl> {
  final GlobalKey _sliderKey = GlobalKey();
  double _lastVolume = 0;
  OverlayEntry? _entry;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _lastVolume = ref.read(audioPlayerProvider).volume;
  }

  @override
  void dispose() {
    _timer?.cancel();
    _entry?.remove();
    super.dispose();
  }

  void _flash(double volume) {
    final overlay = Overlay.of(context);
    final box = _sliderKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return;
    final rect = box.localToGlobal(Offset.zero) & box.size;
    _entry?.remove();
    _entry = OverlayEntry(
      builder: (ctx) {
        final scheme = Theme.of(ctx).colorScheme;
        return Positioned(
          left: rect.center.dx - 24,
          top: rect.top - 28,
          child: IgnorePointer(
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: scheme.inverseSurface,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${(volume * 100).round()}%',
                  style: TextStyle(
                    color: scheme.onInverseSurface,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(_entry!);
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 800), () {
      _entry?.remove();
      _entry = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(audioPlayerProvider, (_, next) {
      if (!mounted) return;
      if ((next.volume - _lastVolume).abs() < 0.0001) return;
      _lastVolume = next.volume;
      _flash(next.volume);
    });
    final player = ref.watch(audioPlayerProvider);
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          player.volume <= 0
              ? Icons.volume_off_outlined
              : (player.volume > 1
                  ? Icons.volume_up
                  : Icons.volume_up_outlined),
          size: 18,
          color: scheme.onSurfaceVariant,
        ),
        SizedBox(
          key: _sliderKey,
          width: 110,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: 2,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
              overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
            ),
            child: Slider(
              value: player.volume.clamp(0.0, 1.0),
              max: 1,
              onChangeStart: (_) {
                // 触摸滑动条时退出 >100% 的临时增强，回到 0..100% 范围。
                if (player.volume > 1.0) player.setVolume(1.0);
              },
              onChanged: player.setVolume,
            ),
          ),
        ),
      ],
    );
  }
}
