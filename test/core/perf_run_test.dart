import 'dart:io';

import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('scan timing run (round 11f)', () {
    test('report: timeline, totals, camera frames only summed', () {
      final start = DateTime(2026, 11, 28, 14);
      String at(int ms) => start.add(Duration(milliseconds: ms)).toIso8601String();
      final lines = [
        '${at(10)} [FD-PERF] page=1 step=shutter_flash ms=10 isolate=main',
        '${at(33)} [FD-PERF] step=stream_frame ms=3 in=640x480 isolate=main',
        '${at(820)} [FD-PERF] page=1 step=capture ms=820 out=1840 KB isolate=main',
        '${at(1500)} [FD-PERF] step=prepare_page ms=600 out=waited 80ms isolate=worker',
        '${at(2400)} [FD-PERF] page=2 step=capture ms=900 out=1700 KB isolate=main',
        '---- ${at(2500)} switches: x',
        '${at(9000)} [FD-PERF] step=pdf_build ms=700 in=2 pages isolate=main',
      ];
      final r = PerfLog.runReport(lines, start: start, end: start.add(const Duration(seconds: 9)), what: 'PDF ready, 2 pages');
      expect(r, contains('First shutter tap -> PDF ready: 9.0 s'));
      expect(r, contains('Pages seen in the log: 2'));
      expect(r, contains('+   0.8 s  p1  capture'));
      expect(r, contains('out waited 80ms, worker'));
      expect(r, isNot(contains('s      stream_frame')));
      expect(RegExp('capture +2 +1720 +860 +900').hasMatch(r), isTrue, reason: r);
      expect(RegExp(r'stream_frame \(camera\) +1 +3').hasMatch(r), isTrue, reason: r);
    });

    test('runStart → runEnd reads only the run, shown after publishRun', () {
      final dir = Directory.systemTemp.createTempSync('perf_run');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/perf.log';
      PerfLog.init(path);
      PerfLog.step('capture', 5, page: 1);
      PerfLog.runStart('document scan');
      PerfLog.step('capture', 812, page: 1);
      PerfLog.step('pdf_build', 640, input: '1 pages');
      PerfLog.runEnd('PDF ready, 1 pages');
      expect(PerfLog.lastRun.value, isNull);
      PerfLog.publishRun();
      final r = PerfLog.lastRun.value!;
      expect(r, contains('Result: PDF ready, 1 pages'));
      expect(r, contains('812 ms'));
      expect(r, isNot(contains('     5 ms')));
      expect(File(path).readAsStringSync(), contains('==== Flash Dox scan timing'));
      // Without a run open, the end does nothing.
      PerfLog.lastRun.value = null;
      PerfLog.runEnd('again');
      PerfLog.publishRun();
      expect(PerfLog.lastRun.value, isNull);
    });
  });

  test('R2-16 §3: sub-step times of a job, summed per name, then cleared', () {
    PerfLog.takeParts();
    PerfLog.part('bg', 120);
    PerfLog.part('fill', 15);
    PerfLog.part('bg', 30);
    expect(PerfLog.takeParts(), 'bg:150,fill:15');
    expect(PerfLog.takeParts(), isNull);
  });
}
