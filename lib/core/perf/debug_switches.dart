import 'package:flash_dox/core/perf/perf_log.dart';

/// Round 11c, C2: four switches for timing runs on the test phone
/// (Settings → About → long-press the version). Never shown in a normal
/// release build ([PerfLog.available]), where they all stay on.
abstract final class DebugSwitches {
  static bool liveOutline = true;

  /// `warp_curved` (off: the plain 4-corner warp).
  static bool bentPages = true;
  static bool fingers = true;

  /// The grain cleaner (`_despeckle_L`).
  static bool grain = true;

  /// Round 11g, P0-32 (test only, off by default): page 2's export job
  /// fails, to see the retry and the "couldn't be enhanced" question.
  static bool failPage2 = false;

  static Map<String, bool> toMap() =>
      {'liveOutline': liveOutline, 'bentPages': bentPages, 'fingers': fingers, 'grain': grain, 'log': PerfLog.on};

  /// In the worker isolate: the switches the main isolate sent.
  static void apply(Map<String, bool> m) {
    liveOutline = m['liveOutline'] ?? true;
    bentPages = m['bentPages'] ?? true;
    fingers = m['fingers'] ?? true;
    grain = m['grain'] ?? true;
    PerfLog.on = m['log'] ?? PerfLog.on;
  }

  /// A short label for the log ("bent-page off").
  static String describe() {
    final off = [
      if (!liveOutline) 'live outline',
      if (!bentPages) 'bent-page flattening',
      if (!fingers) 'finger detection',
      if (!grain) 'grain cleaner',
      if (failPage2) 'page 2 fails (test)',
    ];
    return off.isEmpty ? 'all on' : '${off.join(', ')} off';
  }
}
