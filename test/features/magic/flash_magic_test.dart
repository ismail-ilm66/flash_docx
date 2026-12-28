import 'dart:async';
import 'dart:io';

import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/editor/data/models/edge_models.dart';
import 'package:flash_dox/features/editor/data/services/edge_models_service.dart';
import 'package:flash_dox/features/editor/data/services/page_finisher.dart';
import 'package:flash_dox/features/editor/data/services/page_render_service.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/magic/domain/homography.dart';
import 'package:flash_dox/features/magic/presentation/magic_args.dart';
import 'package:flash_dox/features/magic/presentation/magic_cubit.dart';
import 'package:flash_dox/features/scanner/data/draft_service.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flash_dox/features/scanner/domain/usecases/prepare_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:opencv_dart/opencv.dart' as cv;
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../detect_models_golden_test.dart' show loadModelsForTests;

class _Finisher extends Mock implements PageFinisher {}

class _Files extends Mock implements FileStore {}

class _Create extends Mock implements CreateDocument {}

class _Add extends Mock implements AddPages {}

class _Render extends Mock implements PageRenderService {}

class _Drafts extends Mock implements DraftService {}

class _Proc extends Mock implements ImageProcessor {}

class _Models extends Mock implements EdgeModelsService {}

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.root);
  final Directory root;
  @override
  Future<String?> getApplicationDocumentsPath() async => p.join(root.path, 'docs');
  @override
  Future<String?> getTemporaryPath() async => p.join(root.path, 'tmp');
}

ScanPage _page(String id, int order, {String? src = 'models', bool check = false}) =>
    ScanPage(id: id, documentId: '', originalPath: '/$id.jpg', edits: PageEdits(crop: Quad.full(inset: 0.1)), order: order, detectSrc: src, needsCheck: check);

void main() {
  setUpAll(() {
    registerFallbackValue(_page('x', 0));
    registerFallbackValue(ScanMode.document);
    registerFallbackValue(JobPriority.interactive);
    registerFallbackValue(const PageEdits());
    registerFallbackValue(FilterType.auto);
    registerFallbackValue(Quad.full());
    registerFallbackValue(const CaptureMeta(sensorOrientation: 90, deviceTurns: 0, frontCamera: false));
    registerFallbackValue(const EdgeModelsSpec(pathA: 'a', pathB: 'b'));
  });

  group('homography (the magic screen straightens on the GPU)', () {
    test('takes each corner to its target, and the middle in perspective', () {
      const from = [Offset(30, 40), Offset(260, 20), Offset(290, 380), Offset(10, 350)];
      const to = [Offset.zero, Offset(200, 0), Offset(200, 280), Offset(0, 280)];
      final m = homography(from, to)!;
      for (var i = 0; i < 4; i++) {
        final got = project(m, from[i]);
        expect((got - to[i]).distance, lessThan(1e-6), reason: 'corner $i');
      }
    });

    test('the same points give no change; three in a line give none', () {
      const sq = [Offset.zero, Offset(1, 0), Offset(1, 1), Offset(0, 1)];
      final id = homography(sq, sq)!;
      expect((project(id, const Offset(0.3, 0.7)) - const Offset(0.3, 0.7)).distance, lessThan(1e-9));
      expect(homography(const [Offset.zero, Offset(1, 1), Offset(2, 2), Offset(0, 1)], sq), isNull);
    });
  });

  group('EdgeModelsService (B2-1 switches)', () {
    late PrefsService prefs;
    late DeviceProfile device;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = PrefsService(await SharedPreferences.getInstance());
      device = DeviceProfile();
      FirebaseServices.instance
        ..edgeModelsForTests = null
        ..flashMagicForTests = null;
    });

    tearDown(() {
      FirebaseServices.instance
        ..edgeModelsForTests = null
        ..flashMagicForTests = null;
    });

    test('the rollout bucket is stable and spread over 0..99', () {
      expect(EdgeModelsService.bucketOf('abc'), EdgeModelsService.bucketOf('abc'));
      final buckets = {for (var i = 0; i < 2000; i++) EdgeModelsService.bucketOf('install-$i')};
      expect(buckets.every((b) => b >= 0 && b < 100), isTrue);
      expect(buckets.length, greaterThan(90));
    });

    test('Flash Magic: hidden by default (flash_magic_enabled false), on with the test switch, never on low-RAM phones', () async {
      final svc = EdgeModelsService(prefs, device);
      expect(svc.magicAvailable, isFalse);
      await prefs.setFlashMagicTest(true);
      expect(svc.magicAvailable, isTrue);
      device.debugSet(lowRam: true);
      expect(svc.magicAvailable, isFalse, reason: 'low RAM: only model A would run');
      expect(svc.available, isFalse);
    });

    test('edge_model_enabled false hides Flash Magic even with flash_magic_enabled', () async {
      final svc = EdgeModelsService(prefs, device);
      FirebaseServices.instance.flashMagicForTests = true;
      // Inside the rollout: an id whose bucket is under 10 %.
      final id = [for (var i = 0; i < 1000; i++) 'id-$i'].firstWhere((s) => EdgeModelsService.bucketOf(s) < 10);
      await prefs.setEdgeInstallId(id);
      expect(svc.magicAvailable, isTrue);
      FirebaseServices.instance.edgeModelsForTests = false;
      expect(svc.magicAvailable, isFalse);
    });

    test('normal scans keep the classic detection (edge_model_normal_flow false)', () async {
      await prefs.setFlashMagicTest(true);
      final svc = EdgeModelsService(prefs, device);
      expect(await svc.specFor(magic: false), isNull);
    });

    test('time limit: a median over 150 ms in the first 5 pages makes the phone run model A only', () async {
      final svc = EdgeModelsService(prefs, device);
      for (final ms in <double>[90, 210, 180, 160, 120]) {
        await svc.recordTiming(ms);
      }
      expect(prefs.edgeModelsSlow, isTrue);
      SharedPreferences.setMockInitialValues({});
      final fast = PrefsService(await SharedPreferences.getInstance());
      final svc2 = EdgeModelsService(fast, device);
      for (final ms in <double>[40, 210, 60, 70, 300]) {
        await svc2.recordTiming(ms);
      }
      expect(fast.edgeModelsSlow, isFalse);
      await svc2.recordTiming(900);
      expect(fast.edgeModelTimes, hasLength(5), reason: 'only the first 5 pages count');
    });
  });

  group('PreparePages with Flash Magic', () {
    late Directory tmp;
    late _Proc proc;
    late _Models models;
    late PreparePages prepare;

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('magic_prepare');
      PathProviderPlatform.instance = _Paths(tmp);
      final files = FileStore();
      await files.init();
      SharedPreferences.setMockInitialValues({});
      final prefs = PrefsService(await SharedPreferences.getInstance());
      proc = _Proc();
      models = _Models();
      when(() => models.specFor(magic: any(named: 'magic'))).thenAnswer((inv) async => inv.namedArguments[#magic] == true ? const EdgeModelsSpec(pathA: 'a', pathB: 'b') : null);
      when(() => models.recordTiming(any())).thenAnswer((_) async {});
      prepare = PreparePages(proc, files, prefs, null, null, null, null, models);
    });

    tearDown(() => tmp.delete(recursive: true));

    void ingestGives(String? src) => when(
      () => proc.ingest(
        any(),
        previewOut: any(named: 'previewOut'),
        snapAspectRatio: any(named: 'snapAspectRatio'),
        guide: any(named: 'guide'),
        outputAspect: any(named: 'outputAspect'),
        filter: any(named: 'filter'),
        capture: any(named: 'capture'),
        live: any(named: 'live'),
        perfPage: any(named: 'perfPage'),
        priority: any(named: 'priority'),
        detectV2: any(named: 'detectV2'),
        models: any(named: 'models'),
      ),
    ).thenAnswer((_) async => AutoEditsResult(edits: PageEdits(crop: Quad.full(inset: 0.1)), detected: true, modelSrc: src, modelMs: src == null ? null : 40));

    Future<ScanPage> one({required bool magic}) async {
      final shot = File(p.join(tmp.path, 'shot_${DateTime.now().microsecondsSinceEpoch}.jpg'))..writeAsBytesSync(File('test/fixtures/edges/box_colors_photo.jpg').readAsBytesSync());
      final r = await prepare([shot.path], mode: ScanMode.document, captures: [const CaptureMeta(sensorOrientation: 90, deviceTurns: 0, frontCamera: false)], magic: magic);
      return r.getOrElse((f) => throw StateError('$f')).single;
    }

    test("the models agree: no dot; they don't: the classic crop and a dot", () async {
      ingestGives('models');
      final agreed = await one(magic: true);
      expect(agreed.detectSrc, 'models');
      expect(agreed.needsCheck, isFalse);
      ingestGives('fallback');
      final unsure = await one(magic: true);
      expect(unsure.detectSrc, 'fallback');
      expect(unsure.needsCheck, isTrue);
      verify(() => models.recordTiming(40)).called(2);
    });

    test('Magic off: no models asked for, no dot', () async {
      ingestGives(null);
      final page = await one(magic: false);
      expect(page.needsCheck, isFalse);
      expect(page.detectSrc, isNull);
      final asked = verify(
        () => proc.ingest(
          any(),
          previewOut: any(named: 'previewOut'),
          snapAspectRatio: any(named: 'snapAspectRatio'),
          guide: any(named: 'guide'),
          outputAspect: any(named: 'outputAspect'),
          filter: any(named: 'filter'),
          capture: any(named: 'capture'),
          live: any(named: 'live'),
          perfPage: any(named: 'perfPage'),
          priority: any(named: 'priority'),
          detectV2: any(named: 'detectV2'),
          models: captureAny(named: 'models'),
        ),
      ).captured;
      expect(asked.single, isNull);
    });
  });

  group('MagicRunCubit (B2-2)', () {
    late _Finisher finisher;
    late _Files files;
    late _Create create;
    late _Add add;
    late _Render render;
    late _Drafts drafts;
    late List<ScanPage> saved;
    bool? savedMagic;

    setUp(() {
      finisher = _Finisher();
      files = _Files();
      create = _Create();
      add = _Add();
      render = _Render();
      drafts = _Drafts();
      saved = [];
      when(() => files.basePreviewPath(any(), any())).thenReturn('/none.jpg');
      when(() => finisher.base(any(), card: any(named: 'card'))).thenAnswer((_) async => '/base.jpg');
      when(() => finisher.finish(any(), card: any(named: 'card'), priority: any(named: 'priority'))).thenAnswer((inv) async {
        final pg = inv.positionalArguments.first as ScanPage;
        return (export: '/${pg.id}_export.jpg', thumb: '/${pg.id}_thumb.jpg', look: null);
      });
      when(() => create(mode: any(named: 'mode'), pages: any(named: 'pages'), magic: any(named: 'magic'))).thenAnswer((inv) async {
        saved = inv.namedArguments[#pages] as List<ScanPage>;
        savedMagic = inv.namedArguments[#magic] as bool?;
        return Right(ScanDocument(id: 'doc', title: 't', mode: ScanMode.document, pages: saved, createdAt: DateTime(2026), updatedAt: DateTime(2026), magic: true));
      });
      when(() => add(any(), any())).thenAnswer((inv) async {
        saved = inv.positionalArguments[1] as List<ScanPage>;
        return const Right(unit);
      });
      when(() => render.ensureCachesFor(any())).thenAnswer((_) async {});
      when(() => drafts.finished()).thenAnswer((_) async {});
    });

    MagicRunCubit cubit(MagicArgs args) => MagicRunCubit(args, finisher: finisher, files: files, create: create, addPages: add, render: render, drafts: drafts);

    test("every page finished in order; saved with a dot only on pages the models weren't sure about; opens on the first of them", () async {
      final c = cubit(
        MagicArgs(
          pages: [_page('a', 0), _page('b', 1, src: 'fallback', check: true)],
          pending: [(order: 2, page: Future.value(_page('c', 2))), (order: 3, page: Future<ScanPage?>.value(_page('d', 3, src: 'fallback', check: true)))],
          mode: ScanMode.document,
        ),
      );
      final revealed = <int>[];
      c.reveal = (i, {required limit}) async => revealed.add(i);
      await c.start();
      expect(c.state.phase, MagicPhase.saved);
      expect(savedMagic, isTrue, reason: 'the document is marked Flash Magic');
      // B21-2: page 1 plays on the card; later pages finished before
      // their turn go straight into the strip.
      expect(revealed, [0]);
      expect([for (final pg in saved) pg.id], ['a', 'b', 'c', 'd']);
      expect([for (final pg in saved) pg.order], [0, 1, 2, 3]);
      expect([for (final pg in saved) pg.needsCheck], [false, true, false, true]);
      expect(c.state.openPageId, 'b');
      expect(c.state.notice, isTrue);
      verify(() => finisher.finish(any(), card: false, priority: JobPriority.interactive)).called(4);
      verify(() => drafts.finished()).called(1);
      verify(() => render.ensureCachesFor('doc')).called(1);
      await c.close();
    });

    test('B22-6: a finger is removed by itself; a hand across the page gets the yellow dot instead', () async {
      final dir = Directory.systemTemp.createTempSync('magic_fingers');
      addTearDown(() => dir.deleteSync(recursive: true));
      final mask = File('${dir.path}/mask.png')..writeAsBytesSync([1]);
      List<Pt> box(double x, double y, double w, double h) => [Pt(x, y), Pt(x + w, y), Pt(x + w, y + h), Pt(x, y + h)];
      when(() => finisher.fingersOf(any(that: isA<ScanPage>().having((pg) => pg.id, 'id', 'a')), card: any(named: 'card')))
          .thenReturn((mask: mask.path, outline: [box(0, 0.8, 0.1, 0.2)]));
      when(() => finisher.fingersOf(any(that: isA<ScanPage>().having((pg) => pg.id, 'id', 'b')), card: any(named: 'card')))
          .thenReturn((mask: mask.path, outline: [box(0, 0.3, 0.5, 0.4)]));
      when(() => finisher.fingersOf(any(that: isA<ScanPage>().having((pg) => pg.id, 'id', 'c')), card: any(named: 'card')))
          .thenReturn((mask: mask.path, outline: const <List<Pt>>[]));
      when(() => files.keepFingerMask(any(), any())).thenAnswer((inv) async => '/kept_${inv.positionalArguments.first}.png');
      final c = cubit(MagicArgs(pages: [_page('a', 0), _page('b', 1), _page('c', 2)], pending: const [], mode: ScanMode.document));
      await c.start();
      expect([for (final pg in saved) pg.edits.fingersRemoved], [true, false, false]);
      expect(saved.first.edits.fingerMaskPath, '/kept_a.png');
      expect([for (final pg in saved) pg.needsCheck], [false, true, false]);
      // The finished image is made without the finger.
      verify(() => finisher.finish(any(that: isA<ScanPage>().having((pg) => pg.edits.fingersRemoved, 'removed', true)), card: false, priority: JobPriority.interactive)).called(1);
      expect(MagicRunCubit.fingersConfident([box(0, 0, 0.1, 0.1), box(0.9, 0, 0.1, 0.1), box(0.4, 0.9, 0.1, 0.1)]), isFalse, reason: 'three fingers');
      await c.close();
    });

    test('no page to check: opens on page 1, no notice', () async {
      final c = cubit(MagicArgs(pages: [_page('a', 0), _page('b', 1)], pending: const [], mode: ScanMode.document));
      await c.start();
      expect(c.state.openPageId, isNull);
      expect(c.state.notice, isFalse);
      await c.close();
    });

    test('a page that fails gets the classic crop and a dot; the run carries on', () async {
      when(() => finisher.finish(any(that: isA<ScanPage>().having((pg) => pg.id, 'id', 'b')), card: any(named: 'card'), priority: any(named: 'priority'))).thenThrow(StateError('render'));
      final c = cubit(MagicArgs(pages: [_page('a', 0), _page('b', 1), _page('c', 2)], pending: const [], mode: ScanMode.document));
      await c.start();
      expect([for (final pg in saved) pg.needsCheck], [false, true, false]);
      expect(c.state.items[1].failed, isTrue);
      expect(c.state.openPageId, 'b');
      await c.close();
    });

    test("a picture that couldn't be read is left out; a page the models never saw gets a dot", () async {
      final c = cubit(
        MagicArgs(
          pages: [_page('a', 0, src: null)],
          pending: [(order: 1, page: Future<ScanPage?>.value()), (order: 2, page: Future.value(_page('c', 2)))],
          mode: ScanMode.document,
        ),
      );
      await c.start();
      expect([for (final pg in saved) pg.id], ['a', 'c']);
      expect(saved.first.needsCheck, isTrue, reason: 'taken before Magic was switched on');
      await c.close();
    });

    test('pages added to a document go into it; the viewer opens on the first new page', () async {
      final c = cubit(MagicArgs(pages: [_page('n1', 0), _page('n2', 1)], pending: const [], mode: ScanMode.document, documentId: 'doc'));
      await c.start();
      verify(() => add('doc', any())).called(1);
      verifyNever(() => create(mode: any(named: 'mode'), pages: any(named: 'pages'), magic: any(named: 'magic')));
      expect(c.state.documentId, 'doc');
      expect(c.state.openPageId, 'n1');
      await c.close();
    });

    testWidgets('a page over 20 s is finished in the background with a dot; over 4 s it says so; "Show pages now" after 4 s', (tester) async {
      final hang = Completer<FinishedPage>();
      when(() => finisher.finish(any(that: isA<ScanPage>().having((pg) => pg.id, 'id', 'b')), card: any(named: 'card'), priority: any(named: 'priority'))).thenAnswer((_) => hang.future);
      final c = cubit(MagicArgs(pages: [_page('a', 0), _page('b', 1), _page('c', 2)], pending: const [], mode: ScanMode.document));
      unawaited(c.start());
      await tester.pump(const Duration(seconds: 3));
      expect(c.state.current, 1);
      expect(c.state.showNow, isFalse);
      await tester.pump(const Duration(seconds: 2));
      expect(c.state.slow, isTrue, reason: 'over 4 s: "Large photo, almost done…"');
      expect(c.state.showNow, isTrue, reason: 'B21-2: after 4 s');
      await tester.pump(const Duration(seconds: 16));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(c.state.phase, MagicPhase.saved);
      expect([for (final pg in saved) pg.needsCheck], [false, true, false]);
      await c.close();
    });

    test('"Show pages now": every page saved at once (still-finishing pages finish in the background)', () async {
      final hang = Completer<FinishedPage>();
      when(() => finisher.finish(any(), card: any(named: 'card'), priority: any(named: 'priority'))).thenAnswer((_) => hang.future);
      final c = cubit(MagicArgs(pages: [_page('a', 0), _page('b', 1)], pending: const [], mode: ScanMode.document));
      unawaited(c.start());
      await Future<void>.delayed(Duration.zero);
      await c.showNow();
      expect(c.state.phase, MagicPhase.saved);
      expect([for (final pg in saved) pg.id], ['a', 'b']);
      expect([for (final pg in saved) pg.needsCheck], [false, false], reason: 'a dot only if the page ends up to be checked');
      await c.close();
    });

    test('Cancel stops the run; nothing is saved (the pages stay on the camera)', () async {
      final hang = Completer<FinishedPage>();
      when(() => finisher.finish(any(), card: any(named: 'card'), priority: any(named: 'priority'))).thenAnswer((_) => hang.future);
      final c = cubit(MagicArgs(pages: [_page('a', 0), _page('b', 1)], pending: const [], mode: ScanMode.document));
      unawaited(c.start());
      await Future<void>.delayed(Duration.zero);
      c.cancel();
      hang.complete((export: '/e.jpg', thumb: '/t.jpg', look: null));
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(c.state.phase, MagicPhase.working);
      verifyNever(() => create(mode: any(named: 'mode'), pages: any(named: 'pages'), magic: any(named: 'magic')));
      await c.close();
    });
  });

  group('EdgeModels on a slow phone ("model A + classic")', () {
    test('model A alone decides when it is sure; the log says only_a', () {
      loadModelsForTests();
      // A white page on a dark table.
      final img = cv.Mat.zeros(1000, 750, cv.MatType.CV_8UC3)..setTo(cv.Scalar(40, 45, 50));
      cv.fillPoly(
        img,
        cv.VecVecPoint.fromList([
          [cv.Point(120, 110), cv.Point(640, 90), cv.Point(660, 900), cv.Point(100, 880)],
        ]),
        cv.Scalar.all(245),
      );
      var classic = 0;
      final r = EdgeModels.detect(img, fallback: () {
        classic++;
        return Quad.full();
      }, onlyA: true);
      img.dispose();
      expect(r.b, isNull);
      expect(r.fields['only_a'], 1);
      expect(r.fields['ms_b'], '-');
      if (r.src == ModelSrc.models) {
        expect(r.quad, r.a.quad);
        expect(classic, 0);
      } else {
        expect(classic, 1);
      }
    });
  });
}
