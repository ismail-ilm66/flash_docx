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

  /// v1.5 P2-6/7/8: Auto and FD Magic use the text-aware clean
  /// (`text_clean.dart`). Remote Config `text_clean_enabled` (default true)
  /// turns it off: the R2 Auto and the 29 Dec FD Magic come back.
  static bool textClean = true;

  /// Set by the isolate runner: sends the switches to its workers.
  static void Function()? onChanged;

  /// v1.5: Remote Config `text_clean_enabled`; the workers hear of a change.
  static void setTextClean(bool on) {
    if (on == textClean) return;
    textClean = on;
    PerfLog.mark('switches: ${describe()}');
    onChanged?.call();
  }

  /// Round 11g, P0-32 (test only, off by default): page 2's export job
  /// fails, to see the retry and the "couldn't be enhanced" question.
  static bool failPage2 = false;

  static Map<String, bool> toMap() =>
      {'liveOutline': liveOutline, 'bentPages': bentPages, 'fingers': fingers, 'grain': grain, 'textClean': textClean, 'log': PerfLog.on};

  /// In the worker isolate: the switches the main isolate sent.
  static void apply(Map<String, bool> m) {
    liveOutline = m['liveOutline'] ?? true;
    bentPages = m['bentPages'] ?? true;
    fingers = m['fingers'] ?? true;
    grain = m['grain'] ?? true;
    textClean = m['textClean'] ?? true;
    PerfLog.on = m['log'] ?? PerfLog.on;
  }

  /// A short label for the log ("bent-page off").
  static String describe() {
    final off = [
      if (!liveOutline) 'live outline',
      if (!bentPages) 'bent-page flattening',
      if (!fingers) 'finger detection',
      if (!grain) 'grain cleaner',
      if (!textClean) 'text clean (v1.5 Auto / FD Magic)',
      if (failPage2) 'page 2 fails (test)',
    ];
    return off.isEmpty ? 'all on' : '${off.join(', ')} off';
  }
}
