import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// Round 11c, section 0: one line per step of the scan flow,
///
///     [FD-PERF] page=3 step=detect ms=412 in=1000x750 out=4pts isolate=worker
///
/// printed and appended to a file in app storage (Settings → About →
/// long-press the version → "Share performance log"). Can be switched on
/// in debug and profile builds and in a release build made with
/// `--dart-define=FD_TEST=true` (the test build): on by default in debug
/// and profile, off in the test build until "Write logs" is turned on in
/// that panel. A normal release build writes nothing.
abstract final class PerfLog {
  static const bool _testBuild = bool.fromEnvironment('FD_TEST');

  /// Whether the test panel (and its "Write logs" switch) can be opened.
  static bool get available => !kReleaseMode || _testBuild;

  /// The "Write logs" switch (`PrefsService.perfLog`; the worker gets it
  /// with the debug switches).
  static bool on = !kReleaseMode;

  /// Whether lines are written.
  static bool get enabled => available && on;

  static String? _path;
  static String _isolate = 'main';

  /// The log file, in every isolate that logs (the worker gets it at start).
  static String? get path => _path;

  static void init(String path, {String isolate = 'main'}) {
    _path = path;
    _isolate = isolate;
  }

  static final _parts = <String, int>{};

  /// R2-16 §3: [ms] spent in the sub-step [name] of the job running in this
  /// worker (summed when it runs more than once), sent back with the job
  /// and logged as `parts=name:ms,…` on its line.
  static void part(String name, int ms) {
    if (!enabled) return;
    _parts[name] = (_parts[name] ?? 0) + ms;
  }

  /// The sub-step times so far as `name:ms,…` (null when none), cleared.
  static String? takeParts() {
    if (_parts.isEmpty) return null;
    final s = [for (final e in _parts.entries) '${e.key}:${e.value}'].join(',');
    _parts.clear();
    return s;
  }

  /// The last step logged in this isolate (for the `FD-UI` lines).
  static String lastStep = '-';

  /// One step: [ms] milliseconds; [page] (1-based) when it's about one
  /// page; [input] / [output] sizes or results.
  static void step(String step, int ms, {Object? page, String? input, String? output, String? isolate}) {
    if (!enabled) return;
    lastStep = step;
    final line = StringBuffer('[FD-PERF]');
    if (page != null) line.write(' page=$page');
    line.write(' step=$step ms=$ms');
    if (input != null) line.write(' in=$input');
    if (output != null) line.write(' out=$output');
    line.write(' isolate=${isolate ?? _isolate}');
    final text = line.toString();
    if (!kReleaseMode) debugPrint(text);
    final p = _path;
    if (p == null) return;
    try {
      File(p).writeAsStringSync('${DateTime.now().toIso8601String()} $text\n', mode: FileMode.append, flush: false);
    } catch (_) {}
  }

  /// Round 11h: a line of another kind in the same file:
  ///
  ///     [FD-QUEUE] len=4 now=1 later=3 next=cleanBase page=2
  ///     [FD-PAGE] page=3 key=9f2c… state=finished
  ///     [FD-MEM] page=3 rssMB=212
  ///
  /// [tag] is `QUEUE`, `PAGE` or `MEM`; [fields] in order.
  ///
  /// [words] go right after the tag (`[FD-REVIEW] asked count=1`).
  static void tagged(String tag, Map<String, Object?> fields, {String? isolate, String? words}) {
    if (!enabled) return;
    final line = StringBuffer('[FD-$tag]');
    if (words != null) line.write(' $words');
    for (final e in fields.entries) {
      if (e.value != null) line.write(' ${e.key}=${e.value}');
    }
    line.write(' isolate=${isolate ?? _isolate}');
    final text = line.toString();
    if (!kReleaseMode) debugPrint(text);
    final p = _path;
    if (p == null) return;
    try {
      File(p).writeAsStringSync('${DateTime.now().toIso8601String()} $text\n', mode: FileMode.append, flush: false);
    } catch (_) {}
  }

  /// Round 11h: `[FD-PAGE] page=N key=… state=…`, one line each time a
  /// page's result changes state (queued, base, finished, exported, stale).
  static void page(String pageId, String key, String state, {String? detail}) =>
      tagged('PAGE', {'page': pageNumber(pageId) ?? '-', 'id': shortId(pageId), 'source': _pageSources[pageId], 'key': key, 'state': state, 'detail': detail});

  /// Round 11l, P1-27: a page's id as logged (stable when pages are
  /// deleted or moved, unlike `page=N`).
  static String shortId(String id) => id.length <= 8 ? id : id.substring(0, 8);

  /// Round 11h: `[FD-MEM] page=N rssMB=…` (the app's resident memory now
  /// and the peak so far).
  static void memory(Object? page, {String? at}) {
    if (!enabled) return;
    int mb(int b) => b ~/ (1024 * 1024);
    tagged('MEM', {'page': page, 'at': at, 'rssMB': mb(ProcessInfo.currentRss), 'maxMB': mb(ProcessInfo.maxRss)});
  }

  static final _pageNumbers = <String, int>{};

  /// Round 11h: page ids → their place in the scan (1-based), so worker
  /// lines and [FD-PAGE] lines say `page=3`, not an id. Main isolate.
  static void notePages(Iterable<String> ids) {
    if (!enabled) return;
    for (final (i, id) in ids.indexed) {
      _pageNumbers[id] = i + 1;
    }
  }

  static final _pageSources = <String, String>{};

  /// Round 11j, P1-23: [source] `camera` or `import`, on the page's
  /// [FD-PAGE] lines and its worker jobs' lines.
  static void notePage(String id, int number, {String? source}) {
    if (!enabled) return;
    _pageNumbers[id] = number;
    if (source != null) _pageSources[id] = source;
  }

  static int? pageNumber(String? id) => id == null ? null : _pageNumbers[id];

  static String? pageSource(String? id) => id == null ? null : _pageSources[id];

  /// Times [run] as [name].
  static Future<T> time<T>(String name, Future<T> Function() run, {Object? page, String? input, String Function(T)? output}) async {
    final sw = Stopwatch()..start();
    final r = await run();
    step(name, sw.elapsedMilliseconds, page: page, input: input, output: output?.call(r));
    return r;
  }

  /// Times [run] as [name] (synchronous, e.g. inside the worker).
  static T timeSync<T>(String name, T Function() run, {Object? page, String? input, String Function(T)? output}) {
    final sw = Stopwatch()..start();
    final r = run();
    step(name, sw.elapsedMilliseconds, page: page, input: input, output: output?.call(r));
    return r;
  }

  static final _clocks = <String, Stopwatch>{};

  /// Round 11i, P1-22: a clock that later steps are timed from (`camera_tap`:
  /// every camera-opening step logs its ms since the Scan tap).
  static void clock(String name) {
    if (enabled) _clocks[name] = Stopwatch()..start();
  }

  static bool hasClock(String name) => _clocks.containsKey(name);

  static void stopClock(String name) => _clocks.remove(name);

  /// [step] at the time on [clockName] (nothing if it isn't running).
  static void since(String clockName, String step, {String? output}) {
    final c = _clocks[clockName];
    if (c != null) PerfLog.step(step, c.elapsedMilliseconds, output: output, isolate: 'main');
  }

  static final _open = <String, Stopwatch>{};

  /// Starts timing [name] across screens (Done → Adjust edges shown…).
  static void begin(String name) {
    if (enabled) _open[name] = Stopwatch()..start();
  }

  /// Ends [name] if [begin] started it (once).
  static void end(String name, {Object? page, String? input, String? output}) {
    final sw = _open.remove(name);
    if (sw != null) step(name, sw.elapsedMilliseconds, page: page, input: input, output: output, isolate: 'main');
  }

  /// Starts a new run's section in the file (a scan, a debug-switch run).
  static void mark(String what) {
    final p = _path;
    if (!enabled || p == null) return;
    try {
      File(p).writeAsStringSync('---- ${DateTime.now().toIso8601String()} $what\n', mode: FileMode.append);
    } catch (_) {}
  }

  static Future<void> clear() async {
    final p = _path;
    if (p == null) return;
    try {
      await File(p).writeAsString('');
    } catch (_) {}
  }

  static DateTime? _runStart;

  /// A run is being timed (a scan since its first shot, or an import).
  static bool get runActive => _runStart != null;
  static int _runOffset = 0;
  static String? _pendingRun;

  /// The last finished scan run's times as text (shown with a Copy button
  /// when it is set; also kept for Settings → About → long-press the
  /// version → "Copy last scan times").
  static final lastRun = ValueNotifier<String?>(null);

  /// Round 11f, timing run: one scan from the first shutter tap to the PDF
  /// being ready. Every [FD-PERF] line written from now on, by any isolate,
  /// goes into its report. A new scan starts a new run.
  static void runStart(String what) {
    final p = _path;
    if (!enabled || p == null) return;
    mark('scan run: $what');
    try {
      final f = File(p);
      _runOffset = f.existsSync() ? f.lengthSync() : 0;
    } catch (_) {
      _runOffset = 0;
    }
    _runStart = DateTime.now();
    _pendingRun = null;
  }

  /// The scan's file is ready ([what], e.g. "6 pages pdf standard"): the
  /// run's report is built and appended to the log, and shown once
  /// [publishRun] is called (after the share sheet or save has closed).
  static void runEnd(String what) {
    final start = _runStart;
    final p = _path;
    if (!enabled || start == null || p == null) return;
    _runStart = null;
    final end = DateTime.now();
    var lines = const <String>[];
    try {
      final raf = File(p).openSync();
      try {
        raf.setPositionSync(_runOffset);
        lines = const LineSplitter().convert(utf8.decode(raf.readSync(raf.lengthSync() - _runOffset), allowMalformed: true));
      } finally {
        raf.closeSync();
      }
    } catch (_) {}
    final report = runReport(lines, start: start, end: end, what: what);
    _pendingRun = report;
    try {
      File(p).writeAsStringSync('$report\n', mode: FileMode.append);
      final stamp = start.toIso8601String().replaceAll(RegExp('[^0-9]'), '').substring(0, 14);
      final runFile = '${File(p).parent.path}/scan_run_$stamp.txt';
      // The report, then every line the run wrote (all kinds), in full.
      File(runFile).writeAsStringSync('$report\n\nFull log of the run:\n${lines.join('\n')}\n');
      lastRunFile = runFile;
    } catch (_) {}
  }

  /// Round 11h: the last run's report as a file of its own (next to the
  /// log), so the whole of it can be shared: a long report pasted through
  /// the clipboard was cut short.
  static String? lastRunFile;

  /// Shows the finished run's report (if one is waiting).
  static void publishRun() {
    final r = _pendingRun;
    if (r == null) return;
    _pendingRun = null;
    lastRun.value = r;
  }

  /// The report for one run from its log [lines]: a timeline (seconds since
  /// the first shutter tap), then each step's count, total, average and
  /// maximum. The live camera's per-frame steps are only summed up.
  @visibleForTesting
  static String runReport(List<String> lines, {required DateTime start, required DateTime end, required String what}) {
    final timeline = <String>[];
    final totals = <String, List<int>>{};
    final frames = <String, List<int>>{};
    final line = RegExp(r'^(\S+) \[FD-PERF\] (.*)$');
    final other = RegExp(r'^(\S+) \[FD-(PAGE|MEM|QUEUE)\] (.*)$');
    final field = RegExp(r'(\w+)=(.*?)(?= \w+=|$)');
    String secs(Duration d) => (d.inMilliseconds / 1000).toStringAsFixed(1);
    var queueMax = 0;
    var queueStarts = 0;
    for (final raw in lines) {
      // Round 11h: page states and memory in the timeline; the queue only
      // summed up (one line per job start).
      final o = other.firstMatch(raw);
      if (o != null) {
        final at = DateTime.tryParse(o.group(1)!);
        if (at == null) continue;
        if (o.group(2) == 'QUEUE') {
          final f = {for (final g in field.allMatches(o.group(3)!)) g.group(1)!: g.group(2)!};
          queueStarts++;
          final len = int.tryParse(f['len'] ?? '') ?? 0;
          if (len > queueMax) queueMax = len;
          continue;
        }
        timeline.add('+${secs(at.difference(start)).padLeft(6)} s  [${o.group(2)}] ${o.group(3)}');
        continue;
      }
      final m = line.firstMatch(raw);
      if (m == null) continue;
      final at = DateTime.tryParse(m.group(1)!);
      final f = {for (final g in field.allMatches(m.group(2)!)) g.group(1)!: g.group(2)!};
      final step = f['step'];
      final ms = int.tryParse(f['ms'] ?? '');
      if (at == null || step == null || ms == null) continue;
      if (step == 'stream_frame' || step == 'live_detect') {
        (frames[step] ??= []).add(ms);
        continue;
      }
      (totals[step] ??= []).add(ms);
      final t = secs(at.difference(start)).padLeft(6);
      final page = f['page'] == null ? '   ' : 'p${f['page']}'.padRight(3);
      final detail = [
        if (f['in'] != null) 'in ${f['in']}',
        if (f['out'] != null) 'out ${f['out']}',
        f['isolate'] ?? '',
      ].where((e) => e.isNotEmpty).join(', ');
      timeline.add('+$t s  $page ${step.padRight(18)} ${'$ms'.padLeft(6)} ms  ($detail)');
    }
    String row(String step, List<int> v) {
      final sum = v.fold(0, (a, b) => a + b);
      final max = v.fold(0, (a, b) => a > b ? a : b);
      return '${step.padRight(20)} ${'${v.length}'.padLeft(4)} ${'$sum'.padLeft(8)} ${'${sum ~/ v.length}'.padLeft(6)} ${'$max'.padLeft(6)}';
    }

    final pages = <String>{
      for (final l in timeline)
        if (RegExp(r' p(\d+) ').firstMatch(l) case final m?) m.group(1)!,
    };
    final out = StringBuffer()
      ..writeln('==== Flash Dox scan timing [FD-PERF]')
      ..writeln('Started ${start.toIso8601String()}')
      ..writeln('Result: $what')
      ..writeln('First shutter tap -> PDF ready: ${secs(end.difference(start))} s (wall clock; includes the time spent on each screen)')
      ..writeln('Pages seen in the log: ${pages.length}')
      ..writeln()
      ..writeln('Timeline (time = when the step ended, seconds since the first shutter tap)');
    timeline.forEach(out.writeln);
    out
      ..writeln()
      ..writeln('Totals per step${' ' * 6}  count  total ms   avg    max');
    for (final e in totals.entries) {
      out.writeln(row(e.key, e.value));
    }
    for (final e in frames.entries) {
      out.writeln(row('${e.key} (camera)', e.value));
    }
    if (queueStarts > 0) out.writeln('Worker jobs started: $queueStarts, longest queue: $queueMax');
    out.write('====');
    return out.toString();
  }
}
