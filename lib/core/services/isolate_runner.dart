import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/job_abort.dart';
import 'package:flutter/foundation.dart';
import 'package:injectable/injectable.dart';

/// Which queue a job waits in (round 4, P0-4). Interactive jobs (what the
/// user is looking at right now) always start before background jobs (cache
/// warm-up, exports), but never interrupt a job that is already running.
enum JobPriority { interactive, background }

/// Cancels a queued job before it starts (a superseded preview request).
/// A job that has already started runs to the end; its result is dropped.
/// A queued job leaves the queue at once, failing with [JobCancelled].
class CancelToken {
  bool _cancelled = false;
  bool _aborted = false;
  final _onCancel = <void Function()>[];
  final _onAbort = <void Function()>[];
  bool get isCancelled => _cancelled;

  /// Leaves the queue if the job hasn't started; a running job finishes
  /// (e.g. to queue it again at another priority).
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final f in List.of(_onCancel)) {
      f();
    }
    _onCancel.clear();
  }

  /// Round 11n, P0-50: [cancel], and a running job stops at its next step
  /// (it is outdated: a newer look of the page, or the page was deleted).
  void abort() {
    cancel();
    if (_aborted) return;
    _aborted = true;
    for (final f in List.of(_onAbort)) {
      f();
    }
    _onAbort.clear();
  }
}

/// Thrown for a job whose [CancelToken] was cancelled before it started.
class JobCancelled implements Exception {
  const JobCancelled();
  @override
  String toString() => 'JobCancelled';
}

/// One long-lived background isolate that runs heavy jobs (OpenCV, PDF)
/// strictly one at a time. Jobs wait on the main isolate in two queues and
/// are sent to the worker one by one, interactive first, so a preview never
/// waits behind a queue of exports.
///
/// Spawning an isolate per job (what `compute` does) costs tens of
/// milliseconds on older phones and repeats the warm-up every time; a single
/// worker pays that once. If the worker dies, pending jobs fail and the next
/// job starts a fresh worker.
@lazySingleton
class IsolateRunner {
  /// Runs once on each new worker before its first job, e.g. OpenCV thread
  /// settings. A top-level or static function (it's sent to the isolate).
  static void Function()? workerInit;

  IsolateRunner() {
    // v1.5: a switch changed on the main isolate (Remote Config) reaches
    // the running workers at once; new workers get it when they start.
    DebugSwitches.onChanged = pushSwitches;
  }

  /// The current [DebugSwitches] to every running worker.
  void pushSwitches() {
    final m = DebugSwitches.toMap();
    for (final w in [_worker, _lightWorker]) {
      if (w != null && !w.dead) w.run<void>(_Job<Map<String, bool>, void>(applyDebugSwitches, m)).ignore();
    }
  }

  _Worker? _worker;
  Future<_Worker>? _starting;
  final _interactive = <_Pending>[];
  final _background = <_Pending>[];
  bool _busy = false;

  /// Round 11h, P0-35: [mergeKey] (a page and a kind of job, e.g.
  /// `look:<pageId>`): a newer job with the same key replaces the older one
  /// still waiting, in either queue; the older fails with [JobCancelled].
  /// [pageId] puts `page=N` on the job's log line.
  Future<R> run<Q, R>(
    ComputeCallback<Q, R> fn,
    Q arg, {
    String? debugLabel,
    JobPriority priority = JobPriority.background,
    CancelToken? cancel,
    String? mergeKey,
    String? pageId,
  }) {
    if (mergeKey != null) {
      for (final q in [_interactive, _background]) {
        for (final old in [...q]) {
          if (old.mergeKey != mergeKey) continue;
          q.remove(old);
          old.completer.completeError(const JobCancelled());
          if (!kReleaseMode) debugPrint('[queue] ${old.label} replaced by a newer one ($mergeKey)');
        }
      }
    }
    // Round 11l, P0-46: small jobs go to the light worker, never behind a
    // long filter run.
    if (lightJobs.contains(debugLabel)) {
      return _runLight(_Pending(_Job<Q, R>(fn, arg), cancel, debugLabel!, _light.length, pageId: pageId, priority: priority));
    }
    final ahead = _interactive.length + (priority == JobPriority.background ? _background.length : 0) + (_busy ? 1 : 0);
    final pending = _Pending(_Job<Q, R>(fn, arg), cancel, debugLabel ?? 'job', ahead, mergeKey: mergeKey, pageId: pageId, priority: priority);
    final queue = priority == JobPriority.interactive ? _interactive : _background;
    if (cancel != null) {
      if (cancel.isCancelled) return Future.error(const JobCancelled());
      // Leave the queue at once: whoever cancelled may queue it again at
      // another priority and must not wait for this one to come up.
      cancel._onCancel.add(() {
        if (queue.remove(pending)) pending.completer.completeError(const JobCancelled());
      });
    }
    queue.add(pending);
    unawaited(_pump());
    return pending.completer.future.then((v) => v as R);
  }

  /// Jobs waiting (not the one running), for tests and the log.
  int get waiting => _interactive.length + _background.length;

  /// Round 11l, P0-46: the jobs the light worker does: thumbnails, the
  /// filter strip, turning finished pages, PDF assembly from finished JPEGs,
  /// exact-size copies and the footer stamp; round 11m, P0-48: the 600 px
  /// crop-only placeholder too (a plain 4-corner warp of the 1000 px work
  /// copy, ~50 ms), so Enhance's first image never waits behind a filter
  /// run. No filter, detect or finger search, and one small image at a
  /// time, so its memory stays small; the heavy worker still runs one job
  /// at a time.
  static const lightJobs = {'thumb', 'strip', 'turn', 'quick', 'pdfPages', 'pdfPhotos', 'pdfSheet', 'exactSize', 'footer', 'detectTest'};

  final _light = <_Pending>[];
  bool _lightBusy = false;
  _Worker? _lightWorker;
  Future<_Worker>? _lightStarting;

  Future<R> _runLight<R>(_Pending pending) {
    if (pending.cancel?.isCancelled ?? false) return Future.error(const JobCancelled());
    pending.cancel?._onCancel.add(() {
      if (_light.remove(pending)) pending.completer.completeError(const JobCancelled());
    });
    // The user's jobs first, in order; then the background ones.
    final at = pending.priority == JobPriority.interactive ? _light.indexWhere((p) => p.priority != JobPriority.interactive) : -1;
    if (at < 0) {
      _light.add(pending);
    } else {
      _light.insert(at, pending);
    }
    unawaited(_pumpLight());
    return pending.completer.future.then((v) => v as R);
  }

  Future<void> _pumpLight() async {
    if (_lightBusy) return;
    _lightBusy = true;
    try {
      while (_light.isNotEmpty) {
        final next = _light.removeAt(0);
        if (next.cancel?.isCancelled ?? false) {
          next.completer.completeError(const JobCancelled());
          continue;
        }
        final waited = next.queued.elapsedMilliseconds;
        try {
          final w = await _ensureLightWorker();
          final ran = Stopwatch()..start();
          final result = await w.run<Object?>(next.job);
          _log(next, waited, ran.elapsedMilliseconds, lane: 'light');
          next.completer.complete(result);
        } catch (e, s) {
          next.completer.completeError(e, s);
        }
      }
    } finally {
      _lightBusy = false;
    }
  }

  Future<_Worker> _ensureLightWorker() {
    final w = _lightWorker;
    if (w != null && !w.dead) return Future.value(w);
    final sent = DebugSwitches.toMap();
    return _lightStarting ??= _Worker.spawn(workerInit, name: 'flashdox-light').then((w) {
      _lightWorker = w;
      _lightStarting = null;
      if (!mapEquals(sent, DebugSwitches.toMap())) pushSwitches();
      return w;
    }, onError: (Object e, StackTrace s) {
      _lightStarting = null;
      Error.throwWithStackTrace(e, s);
    });
  }

  Future<void> _pump() async {
    if (_busy) return;
    _busy = true;
    try {
      while (_interactive.isNotEmpty || _background.isNotEmpty) {
        final next = _takeNext();
        if (next == null) break;
        if (next.cancel?.isCancelled ?? false) {
          next.completer.completeError(const JobCancelled());
          continue;
        }
        final waited = next.queued.elapsedMilliseconds;
        // Round 11n, P0-50: cancelling it while it runs drops a marker the
        // worker checks between steps.
        String? abortPath;
        final token = next.cancel;
        if (token != null) {
          final marker = abortPath = '${Directory.systemTemp.path}/fd_abort_${_abortSeq++}';
          token._onAbort.add(() {
            try {
              File(marker).writeAsStringSync('');
            } catch (_) {}
          });
        }
        // Round 11h: the queue each time a job starts.
        PerfLog.tagged('QUEUE', {
          'len': _interactive.length + _background.length,
          'now': _interactive.length,
          'later': _background.length,
          'next': next.label,
          'lane': next.priority == JobPriority.interactive ? 'now' : 'later',
          'page': PerfLog.pageNumber(next.pageId),
        });
        try {
          final w = await _ensureWorker();
          final ran = Stopwatch()..start();
          final result = await w.run<Object?>(next.job, abortPath: abortPath);
          _log(next, waited, ran.elapsedMilliseconds, parts: w.lastParts);
          next.completer.complete(result);
        } on JobAborted catch (e) {
          PerfLog.tagged('PAGE', {
            'page': PerfLog.pageNumber(next.pageId) ?? '-',
            'id': next.pageId == null ? null : PerfLog.shortId(next.pageId!),
            'job': next.label,
            'state': 'aborted',
            'at': e.at,
          });
          next.completer.completeError(const JobCancelled());
        } catch (e, s) {
          next.completer.completeError(e, s);
        } finally {
          if (abortPath != null) {
            try {
              File(abortPath).deleteSync();
            } catch (_) {}
          }
        }
      }
    } finally {
      _busy = false;
    }
  }

  /// R2-16 §5: completes once the heavy worker has nothing running or
  /// waiting (checked every half second).
  Future<void> whenIdle() async {
    while (_busy || _interactive.isNotEmpty || _background.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
  }

  /// R2-16 §2b: a picture's import and prepare jobs, which go before any
  /// other waiting job, in the order queued.
  static const importJobs = {'import', 'ingest'};

  /// R2-16 §2b: Enhance work, which waits while pictures are being
  /// imported ([holdEnhance]). Not the magnet's 'snap': Adjust edges needs it.
  static const enhanceJobs = {'cleanBase', 'cleanLook', 'look', 'fromClean', 'finish', 'caches', 'render', 'fingers'};

  int _enhanceHolds = 0;

  /// R2-16 §2b: an import of several pictures is running: Enhance work
  /// ([enhanceJobs]) doesn't start until [releaseEnhance], so every picture
  /// reaches Adjust edges first. Counted; every hold needs its release.
  void holdEnhance() => _enhanceHolds++;

  void releaseEnhance() {
    if (_enhanceHolds == 0) return;
    _enhanceHolds--;
    if (_enhanceHolds == 0) unawaited(_pump());
  }

  bool get enhanceHeld => _enhanceHolds > 0;

  /// The next job to start: an import or prepare job first, then the now
  /// lane, then the later lane; Enhance work is skipped while held. Null
  /// when only held jobs wait.
  _Pending? _takeNext() {
    for (final q in [_interactive, _background]) {
      final i = q.indexWhere((p) => importJobs.contains(p.label));
      if (i >= 0) return q.removeAt(i);
    }
    for (final q in [_interactive, _background]) {
      final i = enhanceHeld ? q.indexWhere((p) => !enhanceJobs.contains(p.label)) : (q.isEmpty ? -1 : 0);
      if (i >= 0) return q.removeAt(i);
    }
    return null;
  }

  /// `[queue] look waited 2400 ms (1 ahead), ran 310 ms`: time spent behind
  /// other jobs vs on the worker. Dev and profile builds only.
  void _log(_Pending job, int waited, int ran, {String? lane, String? parts}) {
    // Round 11c, section 0: every worker job in the [FD-PERF] log, by the
    // step it is in the scan flow.
    PerfLog.step(
      _steps[job.label] ?? 'job_${job.label}',
      ran,
      page: PerfLog.pageNumber(job.pageId),
      output: 'waited ${waited}ms ${lane ?? (job.priority == JobPriority.interactive ? 'now' : 'later')}'
          '${PerfLog.pageSource(job.pageId) == null ? '' : ' source=${PerfLog.pageSource(job.pageId)}'}'
          '${parts == null ? '' : ' parts=$parts'}',
      isolate: 'worker',
    );
    if (kReleaseMode) return;
    debugPrint('[queue] ${job.label} waited $waited ms (${job.ahead} ahead), ran $ran ms');
  }

  static const _steps = {
    'cleanLook': 'filter_preview',
    'look': 'filter_preview',
    'fromClean': 'filter_full',
    'caches': 'page_caches',
    'cleanBase': 'full_base',
    'fingers': 'fingers',
    'turn': 'turn_reuse',
    'import': 'import_job',
    'quick': 'thumb',
    'thumb': 'thumb',
    'finish': 'filter_full',
    'ingest': 'prepare_page',
  };

  int _abortSeq = 0;

  /// The worker is up (started ahead by [warmUp], or by a job).
  bool get warm => _worker != null && !_worker!.dead;

  /// Round 11i, P1-22: the worker (and OpenCV in it) started ahead, at low
  /// priority once Home is shown, not when the camera opens and competes
  /// with it.
  Future<void> warmUp() async {
    final sw = Stopwatch()..start();
    try {
      await _ensureWorker();
      await _ensureLightWorker();
      PerfLog.step('worker_ready', sw.elapsedMilliseconds, output: 'heavy + light, spawn + OpenCV, at app start', isolate: 'main');
    } on Object catch (e) {
      debugPrint('[queue] warm-up: $e');
    }
  }

  Future<_Worker> _ensureWorker() {
    final w = _worker;
    if (w != null && !w.dead) return Future.value(w);
    final sw = Stopwatch()..start();
    final sent = DebugSwitches.toMap();
    return _starting ??= _Worker.spawn(workerInit).then((w) {
      if (!kReleaseMode) debugPrint('[queue] worker started in ${sw.elapsedMilliseconds} ms');
      _worker = w;
      _starting = null;
      // v1.5: a switch that changed while the worker was starting.
      if (!mapEquals(sent, DebugSwitches.toMap())) pushSwitches();
      return w;
    }, onError: (Object e, StackTrace s) {
      _starting = null;
      Error.throwWithStackTrace(e, s);
    });
  }
}

class _Pending {
  _Pending(this.job, this.cancel, this.label, this.ahead, {this.mergeKey, this.pageId, this.priority = JobPriority.background});
  final _Job<dynamic, dynamic> job;
  final CancelToken? cancel;
  final String label;
  final String? mergeKey;
  final String? pageId;
  final JobPriority priority;

  /// Jobs queued or running ahead of this one when it was added.
  final int ahead;
  final Stopwatch queued = Stopwatch()..start();
  final Completer<Object?> completer = Completer<Object?>();
}

/// A unit of work sent to the worker. Holds a top-level function and its
/// argument; both are sendable within the same isolate group.
class _Job<Q, R> {
  _Job(this.fn, this.arg);
  final ComputeCallback<Q, R> fn;
  final Q arg;

  FutureOr<R> call() => fn(arg);
}

class _Request {
  _Request(this.id, this.job, [this.abortPath]);
  final int id;
  final _Job<dynamic, dynamic> job;
  final String? abortPath;
}

class _Response {
  _Response(this.id, this.result, this.error, this.stack, [this.parts]);
  final int id;
  final Object? result;
  final Object? error;
  final String? stack;

  /// R2-16 §3: the job's sub-step times ([PerfLog.takeParts]).
  final String? parts;
}

class _Worker {
  _Worker._(this._isolate, this._send, this._responses, this._exit);

  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _responses;
  final ReceivePort _exit;
  final Map<int, Completer<Object?>> _pending = {};
  int _nextId = 0;
  bool dead = false;

  static Future<_Worker> spawn(void Function()? init, {String name = 'flashdox-worker'}) async {
    final responses = ReceivePort();
    final exit = ReceivePort();
    final handshake = Completer<SendPort>();
    late _Worker worker;
    responses.listen((msg) {
      if (msg is SendPort) {
        handshake.complete(msg);
      } else if (msg is _Response) {
        worker._complete(msg);
      }
    });
    final isolate = await Isolate.spawn(
      _workerMain,
      // Round 11c: the perf log file and the test switches go along.
      (responses.sendPort, init, PerfLog.path, DebugSwitches.toMap()),
      debugName: name,
      onExit: exit.sendPort,
      onError: exit.sendPort,
      errorsAreFatal: false,
    );
    final send = await handshake.future;
    worker = _Worker._(isolate, send, responses, exit);
    exit.listen((message) {
      if (message is List && message.length == 2 && message[1] is String) {
        FirebaseServices.instance.error(StateError('Processing worker failed'), StackTrace.fromString(message[1] as String), fatal: false);
      }
      worker._die('worker isolate exited');
    });
    return worker;
  }

  /// The sub-step times of the last job that finished (jobs run one at a
  /// time per worker).
  String? lastParts;

  Future<R> run<R>(_Job<dynamic, R> job, {String? abortPath}) {
    if (dead) return Future.error(StateError('worker is dead'));
    final id = _nextId++;
    final c = Completer<Object?>();
    _pending[id] = c;
    _send.send(_Request(id, job, abortPath));
    return c.future.then((v) => v as R);
  }

  void _complete(_Response r) {
    final c = _pending.remove(r.id);
    if (c == null) return;
    lastParts = r.parts;
    if (r.error != null) {
      c.completeError(r.error!, r.stack == null ? null : StackTrace.fromString(r.stack!));
    } else {
      c.complete(r.result);
    }
  }

  void _die(String reason) {
    if (dead) return;
    dead = true;
    for (final c in _pending.values) {
      c.completeError(StateError(reason));
    }
    _pending.clear();
    _responses.close();
    _exit.close();
    _isolate.kill();
  }
}

Future<void> _workerMain((SendPort, void Function()?, String?, Map<String, bool>) start) async {
  final (replyTo, init, perfPath, switches) = start;
  if (perfPath != null) PerfLog.init(perfPath, isolate: 'worker');
  DebugSwitches.apply(switches);
  try {
    init?.call();
  } catch (_) {
    // A failed tweak must not take the worker down.
  }
  final inbox = ReceivePort();
  replyTo.send(inbox.sendPort);
  // `await for` keeps jobs strictly serial even if one is async.
  await for (final msg in inbox) {
    if (msg is! _Request) continue;
    JobAbort.path = msg.abortPath;
    PerfLog.takeParts();
    try {
      final result = await msg.job();
      replyTo.send(_Response(msg.id, result, null, null, PerfLog.takeParts()));
    } on JobAborted catch (e) {
      replyTo.send(_Response(msg.id, null, e, null));
    } catch (e, s) {
      // Send the error object if it can cross isolates, else its text.
      try {
        replyTo.send(_Response(msg.id, null, e, s.toString()));
      } catch (_) {
        replyTo.send(_Response(msg.id, null, StateError(e.toString()), s.toString()));
      }
    } finally {
      JobAbort.path = null;
    }
  }
}

/// Round 11c, C2: sends the debug switches to a running worker.
void applyDebugSwitches(Map<String, bool> m) => DebugSwitches.apply(m);
