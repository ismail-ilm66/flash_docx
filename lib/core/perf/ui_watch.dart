import 'dart:async';
import 'dart:ui';

import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flutter/scheduler.dart';

/// Round 11k, P0-43 (test build): app freezes in the log.
///
///     [FD-UI] jank=build ms=120 last_step=cam_init_start
///
/// * `build`: a frame whose build took over 50 ms (the Dart UI isolate);
/// * `gap`: over 200 ms between two frames while the camera screen is
///   open (its preview draws all the time, so a gap is the UI or Android's
///   main thread blocked);
/// * `stall`: the UI isolate didn't run a 100 ms timer for over 300 ms.
///
/// `last_step` is the last [FD-PERF] step logged before it.
abstract final class UiWatch {
  static int? _lastFrameEnd;
  static final _beat = Stopwatch();

  static void install() {
    if (!PerfLog.available) return;
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
    _beat.start();
    Timer.periodic(const Duration(milliseconds: 100), (_) {
      final late = _beat.elapsedMilliseconds;
      _beat.reset();
      if (late > 300 && _watching) _log('stall', late);
    });
  }

  /// Gaps and stalls only count while the camera screen is open.
  static bool get _watching => PerfLog.hasClock('camera_tap');

  static void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      final build = t.buildDuration.inMilliseconds;
      final start = t.timestampInMicroseconds(FramePhase.vsyncStart);
      final gap = _lastFrameEnd == null ? 0 : (start - _lastFrameEnd!) ~/ 1000;
      _lastFrameEnd = t.timestampInMicroseconds(FramePhase.rasterFinish);
      if (build > 50) _log('build', build);
      if (gap > 200 && _watching) _log('gap', gap);
    }
  }

  static void _log(String kind, int ms) => PerfLog.tagged('UI', {'jank': kind, 'ms': ms, 'last_step': PerfLog.lastStep}, isolate: 'main');
}
