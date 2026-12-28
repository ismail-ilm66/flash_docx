import 'dart:async';
import 'dart:io';

import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/data/services/preview_cache.dart';
import 'package:flash_dox/features/editor/data/services/scan_warmer.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_checks.dart';
import 'package:flash_dox/features/scanner/domain/usecases/prepare_pages.dart';
import 'package:flash_dox/features/scanner/presentation/bloc/scan_session_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_drafts.dart';

class _MockPrepare extends Mock implements PreparePages {}

class _MockPreviews extends Mock implements PreviewCache {}

void main() {
  late _MockPrepare prepare;
  late _MockPreviews previews;
  late PrefsService prefs;
  late Directory tmp;

  /// Each queued job waits on its own completer so tests control timing.
  final gates = <String, Completer<void>>{};
  final sharpnessFor = <String, double>{};

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = PrefsService(await SharedPreferences.getInstance());
    prepare = _MockPrepare();
    previews = _MockPreviews();
    registerFallbackValue(const ScanPage(id: '', documentId: '', originalPath: '', edits: PageEdits(), order: 0));
    // The crop-only preview (P0-3).
    when(() => previews.quick(any())).thenAnswer((inv) async => '${(inv.positionalArguments.first as ScanPage).id}.quick.jpg');
    tmp = await Directory.systemTemp.createTemp('session');
    gates.clear();
    sharpnessFor.clear();
    registerFallbackValue(ScanMode.document);
    when(() => prepare.orientLater).thenReturn(false);
    when(
      () => prepare(
        any(),
        mode: any(named: 'mode'),
        sides: any(named: 'sides'),
        fallbacks: any(named: 'fallbacks'),
        captures: any(named: 'captures'),
        lives: any(named: 'lives'),
        perfPages: any(named: 'perfPages'),
        copySource: any(named: 'copySource'),
        onPrepared: any(named: 'onPrepared'),
      ),
    ).thenAnswer((inv) async {
      final path = (inv.positionalArguments.first as List<String>).single;
      await (gates[path] ??= Completer<void>()..complete()).future;
      final side = (inv.namedArguments[#sides] as List<CardSide?>?)?.single;
      final page = ScanPage(id: path, documentId: '', originalPath: path, edits: const PageEdits(), order: 0, side: side);
      final cb = inv.namedArguments[#onPrepared] as void Function(int, AutoEditsResult)?;
      cb?.call(0, AutoEditsResult(edits: const PageEdits(), detected: true, sharpness: sharpnessFor[path] ?? 500, cardSharpness: sharpnessFor[path] ?? 500, brightness: 150));
      return Right([page]);
    });
  });

  tearDown(() => tmp.delete(recursive: true));

  String shot(String n, {bool hold = false}) {
    final f = File('${tmp.path}/$n.jpg')..writeAsBytesSync([0]);
    if (hold) gates[f.path] = Completer<void>();
    return f.path;
  }

  Future<void> pump() => Future<void>.delayed(const Duration(milliseconds: 20));

  test('round 11b, P0-18: Done opens Adjust edges at once; photos still in the queue follow, in order', () async {
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.document, null);
    final a = shot('a', hold: true);
    final b = shot('b', hold: true);
    final c = shot('c', hold: true);
    bloc
      ..add(SessionCaptured(a))
      ..add(SessionCaptured(b))
      ..add(SessionCaptured(c));
    await pump();
    gates[a]!.complete();
    await pump();

    bloc.add(const SessionFinished());
    await pump();
    expect(bloc.state.status, SessionStatus.ready, reason: 'no waiting for the queue');
    expect(bloc.state.result!.map((p) => p.id), [a]);
    expect(bloc.state.pending.map((p) => p.order), [1, 2]);
    final pending = bloc.state.pending;
    // The camera closes (Adjust edges replaces it); the queue goes on.
    await bloc.close();
    gates[b]!.complete();
    gates[c]!.complete();
    final rest = await Future.wait([for (final p in pending) p.page]);
    expect(rest.map((r) => r?.page.id), [b, c]);
  });

  test('round 11j, P0-40: an import keeps the photos already taken, follows them, and is finished in the background', () async {
    final warm = _NoWarm();
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), warm, ScanMode.document, null);
    when(
      () => prepare.oneByOne(any(), mode: any(named: 'mode'), copySource: any(named: 'copySource'), firstOrder: any(named: 'firstOrder')),
    ).thenAnswer((inv) {
      final first = inv.namedArguments[#firstOrder] as int;
      return [
        for (final (i, path) in (inv.positionalArguments.first as List<String>).indexed)
          Future.value(ScanPage(id: path, documentId: '', originalPath: path, edits: const PageEdits(), order: first + i)),
      ];
    });
    final a = shot('a');
    bloc.add(SessionCaptured(a));
    await pump();
    bloc.add(const SessionImported(['x.jpg', 'y.jpg']));
    await pump();
    expect(bloc.state.status, SessionStatus.ready);
    expect(bloc.state.result!.map((p) => p.id), [a], reason: 'the photo taken is not dropped');
    expect(bloc.state.pending.map((p) => p.order), [1, 2]);
    expect((await Future.wait(bloc.state.pending.map((p) => p.page))).map((r) => r?.page.id), ['x.jpg', 'y.jpg']);
    expect(warm.warmed, containsAll(['x.jpg', 'y.jpg']));
    await bloc.close();
  });

  test('the shutter only records; Done (waitAll) waits for the queue, then hands over pages in order', () async {
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.document, null);
    final a = shot('a', hold: true);
    final b = shot('b', hold: true);
    bloc
      ..add(SessionCaptured(a))
      ..add(SessionCaptured(b));
    await pump();
    expect(bloc.state.count, 2);
    expect(bloc.state.canCapture, isTrue, reason: 'camera stays ready while processing');
    expect(bloc.state.processed, 0);

    bloc.add(const SessionFinished(waitAll: true));
    await pump();
    expect(bloc.state.status, SessionStatus.preparing);
    expect(bloc.state.waitingForQueue, isTrue);

    gates[a]!.complete();
    await pump();
    expect(bloc.state.processed, 1);
    expect(bloc.state.status, SessionStatus.preparing);

    gates[b]!.complete();
    await pump();
    expect(bloc.state.status, SessionStatus.ready);
    expect(bloc.state.result!.map((p) => p.id), [a, b]);
    await bloc.close();
  });

  test('round 7, P0-4: a blurry page is never raised on the camera; Adjust edges gets it', () async {
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.document, null);
    final a = shot('a');
    final b = shot('b');
    final c = shot('c');
    sharpnessFor[b] = CaptureChecks.blurThreshold - 1;
    bloc
      ..add(SessionCaptured(a))
      ..add(SessionCaptured(b))
      ..add(SessionCaptured(c));
    await pump();
    expect(bloc.state.notice, isNull);
    expect(bloc.state.captures[1].path, b);
    expect(bloc.state.blurryPages, {b});

    // A retake still takes the old shot's place.
    bloc.add(SessionRetakeRequested(bloc.state.captures[1].id));
    await pump();
    expect(bloc.state.count, 2);
    expect(bloc.state.notice, isNull);
    expect(File(b).existsSync(), isFalse);

    final b2 = shot('b2');
    bloc.add(SessionCaptured(b2));
    await pump();
    expect(bloc.state.captures.map((c) => c.path), [a, b2, c]);
    await bloc.close();
  });

  test('ID card keeps front / back when the back is retaken', () async {
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.idCard, null);
    final f = shot('front');
    final back = shot('back');
    sharpnessFor[back] = 1;
    bloc.add(SessionCaptured(f));
    await pump();
    expect(bloc.state.nextSide, CardSide.back);
    bloc.add(SessionCaptured(back));
    await pump();
    // Round 7, P0-4: no blur warnings for cards at all.
    expect(bloc.state.notice, isNull);
    expect(bloc.state.blurryPages, isEmpty);
    bloc.add(SessionRetakeRequested(bloc.state.captures[1].id));
    await pump();
    expect(bloc.state.nextSide, CardSide.back);
    bloc.add(SessionCaptured(shot('back2')));
    await pump();
    expect(bloc.state.captures.map((c) => c.side), [CardSide.front, CardSide.back]);
    await bloc.close();
  });

  test('removing a capture while it waits in the queue skips it and deletes the file', () async {
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.document, null);
    final a = shot('a', hold: true);
    final b = shot('b');
    bloc
      ..add(SessionCaptured(a))
      ..add(SessionCaptured(b));
    await pump();
    bloc.add(const SessionCaptureRemoved(1));
    await pump();
    gates[a]!.complete();
    await pump();
    expect(bloc.state.captures.map((c) => c.path), [a]);
    expect(File(b).existsSync(), isFalse);
    verifyNever(
      () => prepare(
        [b],
        mode: any(named: 'mode'),
        sides: any(named: 'sides'),
        fallbacks: any(named: 'fallbacks'),
        captures: any(named: 'captures'),
        lives: any(named: 'lives'),
        perfPages: any(named: 'perfPages'),
        copySource: any(named: 'copySource'),
        onPrepared: any(named: 'onPrepared'),
      ),
    );
    await bloc.close();
  });

  test('an unreadable photo is skipped at Done; all unreadable fails', () async {
    when(
      () => prepare(
        any(),
        mode: any(named: 'mode'),
        sides: any(named: 'sides'),
        fallbacks: any(named: 'fallbacks'),
        captures: any(named: 'captures'),
        lives: any(named: 'lives'),
        perfPages: any(named: 'perfPages'),
        copySource: any(named: 'copySource'),
        onPrepared: any(named: 'onPrepared'),
      ),
    ).thenAnswer((_) async => const Left(ImageProcessingFailure('x')));
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.document, null);
    bloc.add(SessionCaptured(shot('a')));
    await pump();
    expect(bloc.state.notice?.kind, NoticeKind.unreadable);
    bloc.add(const SessionFinished());
    await pump();
    expect(bloc.state.status, SessionStatus.failed);
    await bloc.close();
  });

  test('a dark photo suggests the flash only while the flash is off', () async {
    when(
      () => prepare(
        any(),
        mode: any(named: 'mode'),
        sides: any(named: 'sides'),
        fallbacks: any(named: 'fallbacks'),
        captures: any(named: 'captures'),
        lives: any(named: 'lives'),
        perfPages: any(named: 'perfPages'),
        copySource: any(named: 'copySource'),
        onPrepared: any(named: 'onPrepared'),
      ),
    ).thenAnswer((inv) async {
      final path = (inv.positionalArguments.first as List<String>).single;
      final cb = inv.namedArguments[#onPrepared] as void Function(int, AutoEditsResult)?;
      cb?.call(0, const AutoEditsResult(edits: PageEdits(), detected: true, sharpness: 500, brightness: CaptureChecks.darkThreshold - 1));
      return Right([ScanPage(id: path, documentId: '', originalPath: path, edits: const PageEdits(), order: 0)]);
    });
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), null, null);
    expect(bloc.state.mode, ScanMode.document, reason: 'camera always opens in Document');
    bloc.add(SessionCaptured(shot('dark1')));
    await pump();
    expect(bloc.state.notice?.kind, NoticeKind.dark);

    bloc
      ..add(const SessionNoticeDismissed())
      ..add(const SessionFlashToggled());
    await pump();
    // B22-5: Off → Auto (remembered).
    expect(bloc.state.flash, CameraFlash.auto);
    expect(prefs.cameraFlash, 'auto', reason: 'flash choice persists');
    bloc.add(SessionCaptured(shot('dark2')));
    await pump();
    expect(bloc.state.notice, isNull);
    await bloc.close();
  });

  test('P0-3: the page stack shows the cropped page, never the photo', () async {
    final bloc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.document, null);
    final a = shot('a', hold: true);
    bloc.add(SessionCaptured(a));
    await pump();
    expect(bloc.state.captures.single.thumb, isNull, reason: 'placeholder while processing');
    gates[a]!.complete();
    await pump();
    final c = bloc.state.captures.single;
    expect(c.thumb, '$a.quick.jpg');
    expect(c.thumb, isNot(a));
    await bloc.close();
  });

  test('round 7 / 11d: a new scan keeps every photo in the draft from the shutter on; Discard deletes it', () async {
    final drafts = FakeDrafts();
    final bloc = ScanSessionBloc(prepare, prefs, previews, drafts, _NoWarm(), ScanMode.document, true);
    final a = shot('a');
    final b = shot('b', hold: true);
    bloc
      ..add(SessionCaptured(a))
      ..add(SessionCaptured(b));
    await pump();
    // Round 11d, P0-26: b is in the draft as taken while it's processed.
    expect(drafts.saved.last.map((p) => p.originalPath), [a, b]);
    expect(drafts.saved.last.last.edits.crop, isNull);
    gates[b]!.complete();
    await pump();
    expect(drafts.saved.last.map((p) => p.id), [a, b]);

    bloc.add(const SessionCaptureRemoved(0));
    await pump();
    expect(drafts.saved.last.map((p) => p.id), [b]);

    bloc.add(const SessionReset());
    await pump();
    expect(drafts.discardCalls, 1);
    await bloc.close();
  });

  test('round 11d, P0-26: Save as document gets every page (waiting for one still prepared); the files stay', () async {
    final drafts = FakeDrafts();
    final bloc = ScanSessionBloc(prepare, prefs, previews, drafts, _NoWarm(), ScanMode.document, true);
    final a = shot('a');
    final b = shot('b', hold: true);
    bloc
      ..add(SessionCaptured(a))
      ..add(SessionCaptured(b));
    await pump();
    final all = bloc.allPages();
    gates[b]!.complete();
    expect((await all).map((p) => p.id), [a, b]);
    bloc.add(const SessionCleared());
    await pump();
    expect(bloc.state.count, 0);
    expect(drafts.discardCalls, 0);
    expect(File(a).existsSync(), isTrue, reason: 'the document owns it now');
    await bloc.close();
  });

  test('round 7, P0-3: a retake or added-pages camera keeps no draft', () async {
    final drafts = FakeDrafts();
    final bloc = ScanSessionBloc(prepare, prefs, previews, drafts, _NoWarm(), ScanMode.document, false);
    bloc.add(SessionCaptured(shot('a')));
    await pump();
    bloc.add(const SessionReset());
    await pump();
    expect(drafts.saved, isEmpty);
    expect(drafts.discardCalls, 0);
    await bloc.close();
  });

  test('round 7, P0-1: Document starts with the flash off; ID cards remember it', () async {
    await prefs.setFlashOn(true);
    final doc = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.document, null);
    final card = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.idCard, null);
    expect(doc.state.flashOn, isFalse);
    expect(card.state.flashOn, isTrue);
    await doc.close();
    await card.close();
  });

  test('v1.4 B22-5: the flash goes Off → Auto → On → Stay on; the torch is never remembered', () async {
    final card = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.idCard, null);
    expect(card.state.flash, CameraFlash.off);
    final seen = <CameraFlash>[];
    for (var i = 0; i < 4; i++) {
      card.add(const SessionFlashToggled());
      await pump();
      seen.add(card.state.flash);
    }
    expect(seen, [CameraFlash.auto, CameraFlash.on, CameraFlash.torch, CameraFlash.off]);
    card.add(const SessionFlashSet(CameraFlash.torch));
    await pump();
    expect(card.state.flash, CameraFlash.torch);
    expect(prefs.cameraFlash, 'off', reason: 'the torch is not saved');
    final next = ScanSessionBloc(prepare, prefs, previews, FakeDrafts(), _NoWarm(), ScanMode.idCard, null);
    expect(next.state.flash, CameraFlash.off);
    await card.close();
    await next.close();
  });
}

/// The background warm-up isn't part of these tests.
class _NoWarm implements ScanWarmer {
  final warmed = <String>[];

  @override
  Future<void> warm(ScanPage page, ScanMode mode, {bool ahead = false}) async => warmed.add(page.id);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
