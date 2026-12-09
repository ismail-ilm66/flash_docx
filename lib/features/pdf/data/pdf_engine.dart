import 'dart:async';
import 'dart:io';

import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flutter/services.dart';
import 'package:injectable/injectable.dart';

/// Update 2, U2-01: what the engine knows about a PDF before opening it.
typedef PdfInfo = ({int pages, bool locked, int size});

/// Progress of a running job: `done` of `total` (pages, or files for Merge).
typedef PdfProgress = ({int done, int total});

/// Update 2, U2-01: one running PDF job. [progress] ticks as pages are done;
/// [cancel] stops it at the next page (the half-written file is deleted).
class PdfJob<T> {
  PdfJob._(this.id, this.result, this._progress, this._engine);

  final String id;
  final Future<T> result;
  final StreamController<PdfProgress> _progress;
  final PdfEngine _engine;

  Stream<PdfProgress> get progress => _progress.stream;

  Future<void> cancel() => _engine._cancel(id);
}

/// Update 2, U2-01: the PDF engine (PdfBox-Android and Android's
/// PdfRenderer, on Kotlin background executors) behind one channel. Every
/// call leaves its input alone and writes a new file. Failures are
/// [PdfException]s; each job writes one `[FD-PDF]` line (U2-04).
@lazySingleton
class PdfEngine {
  PdfEngine();

  static const _channel = MethodChannel('com.swtnoa.flashdox/pdf');
  static const _events = EventChannel('com.swtnoa.flashdox/pdf_progress');

  final _jobs = <String, StreamController<PdfProgress>>{};

  /// Lives as long as the app (one listener for every job's progress).
  // ignore: cancel_subscriptions
  StreamSubscription<dynamic>? _sub;

  void _listen() {
    _sub ??= _events.receiveBroadcastStream().listen((e) {
      final m = Map<String, dynamic>.from(e as Map);
      _jobs[m['job']]?.add((done: (m['done'] as num).toInt(), total: (m['total'] as num).toInt()));
    }, onError: (_) {});
  }

  Future<void> _cancel(String job) => _channel.invokeMethod<bool>('cancel', {'job': job}).catchError((_) => false);

  static Future<T?> _call<T>(String method, Map<String, Object?> args) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      throw PdfException(PdfError.fromCode(e.code), e.message);
    } on MissingPluginException {
      throw const PdfException(PdfError.damaged, 'no PDF engine');
    }
  }

  /// [method] as a job with progress and Cancel, and its `[FD-PDF]` line:
  /// [op] (the log's name), the input files and pages, and what [outPages]
  /// and [outFiles] read from the result.
  PdfJob<T> _job<T>(
    String method,
    String op,
    Map<String, Object?> args, {
    required List<String> inFiles,
    int? inPages,
    int? Function(T result)? outPages,
    List<String> Function(T result)? outFiles,
  }) {
    _listen();
    final id = newId();
    final progress = StreamController<PdfProgress>.broadcast();
    _jobs[id] = progress;
    final watch = Stopwatch()..start();
    Future<T> run() async {
      var result = 'ok';
      T? out;
      try {
        final value = await _call<T>(method, {...args, 'job': id}) as T;
        out = value;
        return value;
      } on PdfException catch (e) {
        result = e.error == PdfError.cancelled ? 'cancel' : 'error:${e.error.name}';
        rethrow;
      } finally {
        _jobs.remove(id);
        unawaited(progress.close());
        final o = out;
        log(
          op,
          inFiles: inFiles,
          inPages: inPages,
          outPages: o == null ? null : outPages?.call(o),
          outFiles: o == null ? const [] : outFiles?.call(o) ?? const [],
          ms: watch.elapsedMilliseconds,
          result: result,
        );
      }
    }

    return PdfJob._(id, run(), progress, this);
  }

  /// U2-04: `[FD-PDF] op=… in_files=N in_pages=N out_pages=N in_kb=N
  /// out_kb=N ms=N result=ok|cancel|error:type`.
  static void log(
    String op, {
    required int ms,
    required String result,
    List<String> inFiles = const [],
    int? inPages,
    int? outPages,
    List<String> outFiles = const [],
    Map<String, Object?> extra = const {},
  }) {
    int kb(List<String> paths) => paths.fold(0, (s, p) {
          try {
            return s + File(p).lengthSync();
          } on FileSystemException {
            return s;
          }
        }) ~/
        1024;
    PerfLog.tagged('PDF', {
      'op': op,
      'in_files': inFiles.length,
      'in_pages': inPages,
      'out_pages': outPages,
      'in_kb': kb(inFiles),
      'out_kb': outFiles.isEmpty ? null : kb(outFiles),
      'ms': ms,
      'result': result,
      ...extra,
    });
  }

  /// Pages, and whether it needs a password ([password] given: checks it,
  /// a wrong one is [PdfError.password]).
  Future<PdfInfo> info(String path, {String? password}) async {
    final m = Map<String, dynamic>.from((await _call<Map<dynamic, dynamic>>('info', {'path': path, 'password': password}))!);
    return (pages: (m['pages'] as num).toInt(), locked: m['locked'] as bool, size: (m['size'] as num).toInt());
  }

  /// Page [page] (0-based) [width] px wide, as a JPEG at [out]. Returns its
  /// pixel size. [path] must open without a password ([decrypt] first).
  Future<({int width, int height})> render(String path, int page, {required int width, required String out, int quality = 85}) async {
    final m = Map<String, dynamic>.from((await _call<Map<dynamic, dynamic>>('render', {'path': path, 'page': page, 'width': width, 'out': out, 'quality': quality}))!);
    return (width: (m['width'] as num).toInt(), height: (m['height'] as num).toInt());
  }

  /// Each page's size in points, as shown. [path] must open without a
  /// password.
  Future<List<Size>> sizes(String path) async {
    final list = (await _call<List<dynamic>>('sizes', {'path': path}))!;
    return [
      for (final s in list.cast<List<dynamic>>()) Size((s[0] as num).toDouble(), (s[1] as num).toDouble()),
    ];
  }

  /// The viewer is done with [path]: its renderer is closed.
  Future<void> closeRenderer(String path) async {
    try {
      await _call<bool>('closeRenderer', {'path': path});
    } on PdfException {
      // Nothing was open.
    }
  }

  /// A locked file opened with [password], written unlocked to [out] (in
  /// cache; for PdfRenderer).
  Future<void> decrypt(String path, {required String password, required String out}) =>
      _call<bool>('decrypt', {'path': path, 'password': password, 'out': out});

  /// U2-09: [inputs] in order into [out] (no password).
  PdfJob<int> merge(List<({String path, String? password})> inputs, {required String out, int? inPages, List<int>? pagesEach}) => _job<int>(
        'merge',
        'merge',
        {
          'inputs': [
            for (final (n, i) in inputs.indexed) {'path': i.path, 'password': i.password, 'pages': pagesEach?[n]},
          ],
          'out': out,
        },
        inFiles: [for (final i in inputs) i.path],
        inPages: inPages,
        outPages: (r) => r,
        outFiles: (_) => [out],
      );

  /// U2-10: one file per group of 0-based [groups] page numbers.
  PdfJob<int> split(String path, {required List<List<int>> groups, required List<String> outs, String? password, int? inPages}) => _job<int>(
        'split',
        'split',
        {'path': path, 'password': password, 'groups': groups, 'outs': outs},
        inFiles: [path],
        inPages: inPages,
        outPages: (_) => groups.fold<int>(0, (s, g) => s + g.length),
        outFiles: (_) => outs,
      );

  /// U2-12: the pages in this order (a page may repeat), each turned by its
  /// extra clockwise quarter `turns`.
  PdfJob<int> pages(String path, {required List<({int page, int turns})> ops, required String out, String? password, int? inPages}) => _job<int>(
        'pages',
        'pages',
        {
          'path': path,
          'password': password,
          'ops': [for (final o in ops) {'page': o.page, 'turns': o.turns}],
          'out': out,
        },
        inFiles: [path],
        inPages: inPages,
        outPages: (r) => r,
        outFiles: (_) => [out],
      );

  /// U2-11: every page onto [size] (`a4`, `letter`, `legal`, or `fit`).
  PdfJob<int> pageSize(String path, {required String size, required String out, String? password, int? inPages}) => _job<int>(
        'pageSize',
        'size',
        {'path': path, 'password': password, 'size': size, 'out': out},
        inFiles: [path],
        inPages: inPages,
        outPages: (r) => r,
        outFiles: (_) => [out],
      );

  /// U2-13: a copy locked with [newPassword] (AES-256).
  PdfJob<bool> lock(String path, {required String newPassword, required String out, String? password, int? inPages}) => _job<bool>(
        'lock',
        'lock',
        {'path': path, 'password': password, 'newPassword': newPassword, 'out': out},
        inFiles: [path],
        inPages: inPages,
        outPages: (_) => inPages,
        outFiles: (_) => [out],
      );

  /// U2-14: an unlocked copy. [PdfError.notLocked] when it has no password.
  PdfJob<bool> unlock(String path, {required String password, required String out, int? inPages}) => _job<bool>(
        'unlock',
        'unlock',
        {'path': path, 'password': password, 'out': out},
        inFiles: [path],
        inPages: inPages,
        outPages: (_) => inPages,
        outFiles: (_) => [out],
      );

  /// U2-15: each page's text.
  PdfJob<List<String>> text(String path, {String? password, int? inPages}) {
    final job = _job<List<dynamic>>(
      'text',
      'totext',
      {'path': path, 'password': password},
      inFiles: [path],
      inPages: inPages,
      outPages: (r) => r.length,
    );
    return PdfJob._(job.id, job.result.then((r) => r.cast<String>()), job._progress, this);
  }

  /// U2-16: signature / date PNGs onto their pages ([PdfStamp]).
  PdfJob<int> stamp(String path, {required List<PdfStamp> stamps, required String out, String? password, int? inPages}) => _job<int>(
        'stamp',
        'sign',
        {'path': path, 'password': password, 'stamps': [for (final s in stamps) s.toMap()], 'out': out},
        inFiles: [path],
        inPages: inPages,
        outPages: (r) => r,
        outFiles: (_) => [out],
      );
}

/// A signature or date stamp for [PdfEngine.stamp]: [page] 0-based; the
/// box as fractions of the page as shown; [rotation] clockwise degrees.
class PdfStamp {
  const PdfStamp({
    required this.page,
    required this.png,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.rotation = 0,
  });

  final int page;
  final String png;
  final double left;
  final double top;
  final double width;
  final double height;
  final double rotation;

  Map<String, Object> toMap() => {'page': page, 'png': png, 'left': left, 'top': top, 'width': width, 'height': height, 'rotation': rotation};
}
