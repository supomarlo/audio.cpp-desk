/// 音量快捷键步进。
///
/// 增加音量时，如果这一步会首次跨过 100%，先对齐到 100%；
/// 下一次再按增加键才进入 105%、110%… 的增强区间。
double steppedVolume(double current, double delta) {
  var target = current + delta;
  if (delta > 0 && current < 1.0 && target > 1.0) target = 1.0;
  return target.clamp(0.0, 2.0).toDouble();
}
