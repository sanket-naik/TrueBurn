/// Frame timing, logged — only in a build that asks for it:
///
///   flutter build apk --release --dart-define=TB_PERF=true
///   adb logcat -s flutter | grep '\[perf\]'
///
/// Flutter's own per-frame numbers (build on the UI thread, raster on the raster
/// thread) rather than the compositor's: SurfaceFlinger's frame history for a Flutter
/// SurfaceView proved unreliable on the emulator, recording a fraction of the frames
/// an animation actually produced. These are what "smooth" means in practice — a frame
/// is late when either thread misses the refresh interval.
///
/// It also logs, every 30 frames, how many tickers are running (`[perf-diag]`): an app
/// that is not idle when nothing is happening shows up there as a frame count that
/// keeps climbing. That is how the estimating chip's 10.8 s "breath" was found.
///
/// Compiled out of every other build: [enabled] is a const, so `if (enabled)` drops
/// the call and this file with it.
library;


import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

const enabled = bool.fromEnvironment('TB_PERF');

void startPerfLog() {
  final build = <double>[], raster = <double>[], total = <double>[];
  final t0 = DateTime.now();
  var n = 0;
  SchedulerBinding.instance.addPersistentFrameCallback((_) {
    if (++n % 30 == 0) {
      debugPrint('[perf-diag] t=${DateTime.now().difference(t0).inMilliseconds}ms '
          'frame=$n tickers=${SchedulerBinding.instance.transientCallbackCount}');
    }
  });
  SchedulerBinding.instance.addTimingsCallback((timings) {
    for (final t in timings) {
      build.add(t.buildDuration.inMicroseconds / 1000);
      raster.add(t.rasterDuration.inMicroseconds / 1000);
      total.add(t.totalSpan.inMicroseconds / 1000);
    }
    if (total.length < 120) return;
    String pc(List<double> v) {
      final s = [...v]..sort();
      double q(double p) => s[(p * (s.length - 1)).round()];
      return 'p50 ${q(.5).toStringAsFixed(1)} p95 ${q(.95).toStringAsFixed(1)} '
          'p99 ${q(.99).toStringAsFixed(1)} max ${s.last.toStringAsFixed(1)}';
    }

    final budget = 1000 / (PlatformDispatcher.instance.views.first.display.refreshRate);
    final late = total.where((x) => x > budget).length;
    debugPrint('[perf] ${total.length} frames · budget ${budget.toStringAsFixed(1)}ms · '
        'late $late\n[perf] build  ${pc(build)}\n[perf] raster ${pc(raster)}');
    build.clear();
    raster.clear();
    total.clear();
  });
}
