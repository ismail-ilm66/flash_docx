import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flutter_test/flutter_test.dart';

int _square(int v) => v * v;
int _boom(int v) => throw StateError('boom $v');

void main() {
  test('runs jobs serially and in order', () async {
    final r = IsolateRunner();
    final results = await Future.wait([
      r.run(_square, 2),
      r.run(_square, 3),
      r.run(_square, 4),
    ]);
    expect(results, [4, 9, 16]);
  });

  test('a failing job does not block the queue', () async {
    final r = IsolateRunner();
    final failing = r.run(_boom, 1);
    final ok = r.run(_square, 5);
    await expectLater(failing, throwsStateError);
    expect(await ok, 25);
  });

  test('interactive jobs start before queued background jobs (P0-4)', () async {
    final r = IsolateRunner();
    final order = <String>[];
    final jobs = [
      r.run(_slow, 50).then((_) => order.add('bg1')), // starts at once
      r.run(_square, 2).then((_) => order.add('bg2')),
      r.run(_square, 3).then((_) => order.add('bg3')),
      r.run(_square, 4, priority: JobPriority.interactive).then((_) => order.add('ui')),
    ];
    await Future.wait(jobs);
    expect(order, ['bg1', 'ui', 'bg2', 'bg3']);
  });

  test('R2-16 §2b: import jobs go first; Enhance work waits while held', () async {
    final r = IsolateRunner();
    final order = <String>[];
    final running = r.run(_slow, 50, priority: JobPriority.interactive); // keeps the worker busy
    r.holdEnhance();
    final jobs = [
      r.run(_square, 2, debugLabel: 'finish', priority: JobPriority.interactive).then((_) => order.add('finish')),
      r.run(_square, 3, debugLabel: 'cleanBase').then((_) => order.add('cleanBase')),
      r.run(_square, 4, debugLabel: 'snap', priority: JobPriority.interactive).then((_) => order.add('snap')),
      r.run(_square, 5, debugLabel: 'ingest').then((_) => order.add('ingest')),
      r.run(_square, 6, debugLabel: 'import').then((_) => order.add('import')),
    ];
    await running;
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(order, ['ingest', 'import', 'snap'], reason: 'imports first in queue order, then other work; Enhance held');
    r.releaseEnhance();
    await Future.wait(jobs);
    expect(order, ['ingest', 'import', 'snap', 'finish', 'cleanBase']);
  });

  test('a cancelled job is dropped before it starts', () async {
    final r = IsolateRunner();
    final token = CancelToken();
    final first = r.run(_slow, 50);
    final stale = r.run(_square, 9, priority: JobPriority.interactive, cancel: token);
    token.cancel();
    await expectLater(stale, throwsA(isA<JobCancelled>()));
    await first;
    expect(await r.run(_square, 3), 9);
  });

  test('round 11h, P0-35: a newer job with the same merge key replaces the queued one', () async {
    final r = IsolateRunner();
    final running = r.run(_slow, 50); // keeps the worker busy
    final first = r.run(_square, 2, mergeKey: 'look:p5');
    final second = r.run(_square, 3, mergeKey: 'look:p5');
    final third = r.run(_square, 4, mergeKey: 'look:p5', priority: JobPriority.interactive);
    final other = r.run(_square, 5, mergeKey: 'look:p6');
    await expectLater(first, throwsA(isA<JobCancelled>()));
    await expectLater(second, throwsA(isA<JobCancelled>()));
    expect(await third, 16);
    expect(await other, 25, reason: 'another page is not merged');
    await running;
    expect(r.waiting, 0);
  });
}

int _slow(int ms) {
  final sw = Stopwatch()..start();
  while (sw.elapsedMilliseconds < ms) {}
  return ms;
}
