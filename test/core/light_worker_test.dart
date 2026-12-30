import 'dart:io';

import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/job_abort.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/opencv/pipeline.dart' as pipe;
import 'package:flutter_test/flutter_test.dart';
import 'package:opencv_dart/opencv.dart' as cv;

int _slow(int ms) {
  sleep(Duration(milliseconds: ms));
  return ms;
}

int _quick(int v) => v;

int _steps(int n) {
  for (var i = 0; i < n; i++) {
    sleep(const Duration(milliseconds: 50));
    JobAbort.check('step $i');
  }
  return n;
}

/// Round 11l, P0-46 / P0-45.
void main() {
  test('a light job (thumb) never waits behind a long heavy job', () async {
    final runner = IsolateRunner();
    final order = <String>[];
    final heavy = runner.run(_slow, 800, debugLabel: 'finish').then((_) => order.add('heavy'));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final sw = Stopwatch()..start();
    await runner.run(_quick, 1, debugLabel: 'thumb', priority: JobPriority.interactive).then((_) => order.add('thumb'));
    expect(sw.elapsedMilliseconds, lessThan(600), reason: 'not after the 800 ms job');
    await heavy;
    expect(order, ['thumb', 'heavy']);
  });

  test('round 11n, P0-50: an outdated running job stops at its next step; cancel alone lets it finish', () async {
    final runner = IsolateRunner();
    final token = CancelToken();
    final sw = Stopwatch()..start();
    final job = runner.run(_steps, 40, debugLabel: 'cleanBase', cancel: token);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    token.abort();
    await expectLater(job, throwsA(isA<JobCancelled>()));
    expect(sw.elapsedMilliseconds, lessThan(1200), reason: 'not the whole 2 s');
    // Promotion (cancel) never stops a running job.
    final keep = CancelToken();
    final done = runner.run(_steps, 6, debugLabel: 'cleanBase', cancel: keep);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    keep.cancel();
    expect(await done, 6);
  });

  test('filter sketches: every filter, same size, quick', () {
    final img = cv.Mat.fromScalar(240, 180, cv.MatType.CV_8UC3, cv.Scalar(180, 190, 200));
    cv.rectangle(img, cv.Rect(30, 40, 100, 20), cv.Scalar.all(30), thickness: -1);
    // v1.5: one pass first (the first call of each filter pays its warm-up;
    // FD Magic's sketch is the real text clean, ~130 ms cold, ~5 ms warm).
    for (final f in FilterType.values) {
      pipe.filterSketch(img, f).dispose();
    }
    final sw = Stopwatch()..start();
    for (final f in FilterType.values) {
      final out = pipe.filterSketch(img, f);
      expect((out.cols, out.rows, out.channels), (180, 240, 3), reason: f.name);
      out.dispose();
    }
    expect(sw.elapsedMilliseconds, lessThan(200), reason: 'a few ms each');
    img.dispose();
  });
}
