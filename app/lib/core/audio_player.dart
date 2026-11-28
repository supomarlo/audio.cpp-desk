import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'app_paths.dart';
import 'audio_transcoder.dart';
import 'wav_gain.dart';

/// 全局音频播放器（底部栏用）。
///
/// 音量范围 0..2.0：<=1.0 直接交给系统播放器；>1.0 时用一份 2x PCM 增益
/// 的临时 WAV 作为音源，再把系统音量映射到 0.5..1.0，从而支持最高 200%。
class AudioPlayerController extends ChangeNotifier {
  AudioPlayerController({
    required AppPaths paths,
    double initialVolume = 1.0,
    double boostGain = 2.0,
  })  : _paths = paths,
        _boostGain = boostGain,
        volume = initialVolume.clamp(0.0, 1.0).toDouble() {
    unawaited(_player.setVolume(volume));
    _subs.add(_player.onPlayerStateChanged.listen((s) {
      _completed = s == PlayerState.completed;
      playing = s == PlayerState.playing;
      notifyListeners();
    }));
    _subs.add(_player.onPositionChanged.listen((p) {
      position = p;
      notifyListeners();
    }));
    _subs.add(_player.onDurationChanged.listen((d) {
      duration = d;
      notifyListeners();
    }));
    _subs.add(_player.onPlayerComplete.listen((_) {
      _completed = true;
      playing = false;
      position = Duration.zero;
      notifyListeners();
    }));
  }

  final AppPaths _paths;
  final double _boostGain;
  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription> _subs = [];

  String? currentPath;
  String title = '';
  bool playing = false;
  bool _completed = false;
  Duration position = Duration.zero;
  Duration duration = Duration.zero;

  /// 0..2.0；持久化时只保存 0..1.0。
  double volume = 1.0;

  bool _usingBoost = false;
  String? _boostPath;
  String? _boostFrom;
  int _trackToken = 0;
  Future<void> _volumeChain = Future.value();

  /// 载入音频但不播放。
  Future<void> load(String path, {String title = ''}) async {
    _trackToken++;
    final isNewTrack = currentPath == null || !p.equals(currentPath!, path);
    // 切换记录/换曲时，临时超过 100% 的音量回到 100%。
    if (isNewTrack && volume > 1.0) volume = 1.0;
    currentPath = path;
    this.title = title;
    _completed = false;
    playing = false;
    position = Duration.zero;
    duration = Duration.zero;
    _usingBoost = false;
    await _player.stop();
    await _clearBoost();
    await _player.setVolume(volume);
    await _player.setSource(DeviceFileSource(path));
    notifyListeners();
  }

  Future<void> play(String path, {String title = ''}) async {
    if (currentPath != null && p.equals(currentPath!, path)) {
      await _reloadCurrent(resume: true);
      return;
    }
    await load(path, title: title);
    await _player.resume();
  }

  Future<void> toggle() async {
    if (currentPath == null) return;
    if (playing) {
      await _player.pause();
      return;
    }
    // 播放完成后再次点击：重新载入再播（仅 resume 在部分平台无效）。
    if (_completed || (duration > Duration.zero && position >= duration)) {
      await _reloadCurrent(resume: true);
      return;
    }
    await _player.resume();
  }

  Future<void> seek(Duration d) async {
    final path = currentPath;
    if (path == null) return;
    // 播放完成后 seek：需先重载当前实际音源，否则后续 resume 无效。
    if (_completed) {
      await _reloadCurrent(resume: false);
    }
    await _player.seek(d);
    position = d;
    _completed = false;
    notifyListeners();
  }

  Future<void> stop() async {
    _trackToken++;
    if (volume > 1.0) volume = 1.0;
    await _player.stop();
    currentPath = null;
    playing = false;
    _completed = false;
    position = Duration.zero;
    duration = Duration.zero;
    await _clearBoost();
    notifyListeners();
  }

  /// 设置音量；0..2.0，>1.0 需要软件增益。
  void setVolume(double value) {
    final target = value.clamp(0.0, 2.0).toDouble();
    if ((target - volume).abs() < 0.0001) return;
    volume = target;
    notifyListeners();
    final token = _trackToken;
    _volumeChain = _volumeChain.then((_) => _applyVolume(target, token));
  }

  /// 把临时超过 100% 的音量收回 100%（关闭播放器/切换记录时）。
  Future<void> clampVolumeToMax() async {
    if (volume <= 1.0) return;
    volume = 1.0;
    notifyListeners();
    final token = _trackToken;
    _volumeChain = _volumeChain.then((_) => _applyVolume(1.0, token));
    await _volumeChain;
  }

  Future<void> _applyVolume(double target, int token) async {
    if (currentPath == null || token != _trackToken) return;
    if (target <= 1.0) {
      if (_usingBoost) {
        await _switchSource(currentPath!, target, token, boost: false);
        if (token != _trackToken) return;
      }
      await _player.setVolume(target);
      return;
    }
    if (!_usingBoost) {
      final ok = await _ensureBoost(token);
      if (token != _trackToken) return;
      if (!ok) {
        // 无法渲染增强音源（格式不支持 / 缺少解码器）时限制在 100%。
        volume = 1.0;
        notifyListeners();
        await _player.setVolume(1.0);
        return;
      }
      await _switchSource(_boostPath!, target, token, boost: true);
      if (token != _trackToken) return;
    }
    await _player.setVolume(target / _boostGain);
  }

  Future<void> _switchSource(
    String source,
    double level,
    int token, {
    required bool boost,
  }) async {
    final pos = position;
    final wasPlaying = playing;
    _usingBoost = boost;
    await _player.stop();
    if (token != _trackToken) return;
    await _player.setSource(DeviceFileSource(source));
    if (token != _trackToken) return;
    await _player.setVolume(boost ? level / _boostGain : level);
    if (pos > Duration.zero) {
      await _player.seek(pos);
      if (token != _trackToken) return;
    }
    if (wasPlaying && token == _trackToken) await _player.resume();
  }

  Future<void> _reloadCurrent({required bool resume}) async {
    final path = currentPath;
    if (path == null) return;
    final source = _usingBoost && _boostPath != null ? _boostPath! : path;
    await _player.stop();
    await _player.setSource(DeviceFileSource(source));
    await _player.setVolume(_usingBoost ? volume / _boostGain : volume);
    if (resume) await _player.resume();
  }

  Future<bool> _ensureBoost(int token) async {
    final source = currentPath;
    if (source == null) return false;
    if (_boostPath != null && _boostFrom == source) return true;
    return _renderBoost(source, token);
  }

  Future<bool> _renderBoost(String source, int token) async {
    File? decoded;
    File? out;
    try {
      var base = source;
      if (p.extension(source).toLowerCase() != '.wav') {
        decoded = await _decode(source);
        if (decoded == null) return false;
        base = decoded.path;
      }
      out = File(p.join(
        _paths.tmpDir.path,
        'boost_${DateTime.now().microsecondsSinceEpoch}.wav',
      ));
      await out.parent.create(recursive: true);
      final gain = _boostGain;
      final target = out.path;
      var ok = await Isolate.run(() => amplifyWav16(base, target, gain));
      if (!ok && decoded == null) {
        // 可能是 24-bit/浮点 WAV：用 audio2wav 转成 16-bit 再试。
        decoded = await _decode(source);
        if (decoded == null) return false;
        final converted = decoded.path;
        ok = await Isolate.run(() => amplifyWav16(converted, target, gain));
      }
      if (!ok) return false;
      if (token != _trackToken || currentPath != source) return false;
      _boostPath = out.path;
      _boostFrom = source;
      return true;
    } catch (_) {
      return false;
    } finally {
      if (decoded != null) {
        try {
          if (decoded.existsSync()) decoded.deleteSync();
        } catch (_) {}
      }
      if (out != null && _boostPath != out.path) {
        try {
          if (out.existsSync()) out.deleteSync();
        } catch (_) {}
      }
    }
  }

  Future<File?> _decode(String source) async {
    final transcoder =
        AudioTranscoder(tmpDir: _paths.tmpDir, appRoot: _paths.appRoot);
    final tool = await transcoder.toolPath();
    if (tool == null) return null;
    try {
      return await transcoder.toWav(source, tool);
    } catch (_) {
      return null;
    }
  }

  Future<void> _clearBoost() async {
    final path = _boostPath;
    _boostPath = null;
    _boostFrom = null;
    _usingBoost = false;
    if (path != null) {
      try {
        final f = File(path);
        if (f.existsSync()) f.deleteSync();
      } catch (_) {}
    }
  }

  /// 当前载入的是指定文件时才停止；避免删除其它记录时误停播放。
  Future<void> stopIfPath(String path) async {
    final current = currentPath;
    if (current == null || current.isEmpty) return;
    if (p.equals(p.absolute(current), p.absolute(path))) await stop();
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    unawaited(_clearBoost());
    _player.dispose();
    super.dispose();
  }
}
