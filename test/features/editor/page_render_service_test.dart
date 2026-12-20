import 'dart:async';
import 'dart:io';

import 'package:flash_dox/core/constants/sizes.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/repositories/document_repository.dart';
import 'package:flash_dox/features/editor/data/services/clean_base_service.dart';
import 'package:flash_dox/features/editor/data/services/page_finisher.dart';
import 'package:flash_dox/features/editor/data/services/page_render_service.dart';
import 'package:flash_dox/features/editor/data/services/preview_cache.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.root);
  final Directory root;
  @override
  Future<String?> getApplicationDocumentsPath() async => p.join(root.path, 'docs');
  @override
  Future<String?> getTemporaryPath() async => p.join(root.path, 'tmp');
}

class _Proc extends Mock implements ImageProcessor {}

class _Repo extends Mock implements DocumentRepository {}

void _write(String path, List<int> bytes) => File(path)
  ..parent.createSync(recursive: true)
  ..writeAsBytesSync(bytes);

void main() {
  late Directory tmp;
  late FileStore files;
  late _Proc proc;
  late CleanBaseService bases;
  late PageFinisher finisher;
  late PageRenderService service;
  late ScanPage page;
  late _Repo repo;

  /// Cleaned-base jobs started, and how each was answered.
  late int cleanJobs;

  /// Finished-page jobs (the one filter run per page and look).
  late int finishJobs;
  late Future<void> Function(Invocation) cleanJob;

  setUpAll(() {
    registerFallbackValue(const PageEdits());
    registerFallbackValue(RenderSize.standard);
    registerFallbackValue(JobPriority.background);
    registerFallbackValue(
      const ScanPage(id: '', documentId: '', originalPath: '', edits: PageEdits(), order: 0),
    );
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('page_render');
    PathProviderPlatform.instance = _Paths(tmp);
    SharedPreferences.setMockInitialValues({});
    files = FileStore();
    await files.init();
    final original = files.newCapturePath('orig');
    File(original).writeAsBytesSync([1]);
    page = ScanPage(
      id: 'p1',
      documentId: 'd1',
      originalPath: original,
      edits: PageEdits(crop: Quad.full(inset: 0.1)),
      order: 0,
    );
    proc = _Proc();
    repo = _Repo();
    when(() => repo.updatePage(any())).thenAnswer((_) async => const Right(unit));
    when(() => repo.setPageCaches(any())).thenAnswer((_) async => const Right(true));
    bases = CleanBaseService(proc, files, DeviceProfile(), PrefsService(await SharedPreferences.getInstance()));
    finisher = PageFinisher(proc, files, bases, PrefsService(await SharedPreferences.getInstance()));
    service = PageRenderService(proc, files, repo, bases, PreviewCache(proc, files), finisher);
    cleanJobs = 0;
    cleanJob = (_) async {};
    when(
      () => proc.renderCleanBase(
        any(),
        any(),
        longEdge: any(named: 'longEdge'),
        outputPath: any(named: 'outputPath'),
        previewPath: any(named: 'previewPath'),
        card: any(named: 'card'),
        quick: any(named: 'quick'),
        priority: any(named: 'priority'),
        cancel: any(named: 'cancel'),
      ),
    ).thenAnswer((inv) async {
      cleanJobs++;
      await cleanJob(inv);
      final out = inv.namedArguments[#outputPath] as String;
      _write(out, [5]);
      _write(inv.namedArguments[#previewPath] as String, [6]);
      return out;
    });
    for (final stub in [
      () => proc.render(
        any(),
        any(),
        size: any(named: 'size'),
        outputPath: any(named: 'outputPath'),
        jpegQuality: any(named: 'jpegQuality'),
        priority: any(named: 'priority'),
        cancel: any(named: 'cancel'),
      ),
      () => proc.renderFromClean(
        any(),
        any(),
        outputPath: any(named: 'outputPath'),
        maxLongEdge: any(named: 'maxLongEdge'),
        jpegQuality: any(named: 'jpegQuality'),
        priority: any(named: 'priority'),
        cancel: any(named: 'cancel'),
      ),
    ]) {
      when(stub).thenAnswer((inv) async {
        final out = inv.namedArguments[#outputPath] as String;
        _write(out, [2]);
        return out;
      });
    }
    finishJobs = 0;
    when(
      () => proc.renderFinished(
        any(),
        any(),
        longEdge: any(named: 'longEdge'),
        jpegQuality: any(named: 'jpegQuality'),
        exportOut: any(named: 'exportOut'),
        thumbOut: any(named: 'thumbOut'),
        lookOut: any(named: 'lookOut'),
        priority: any(named: 'priority'),
        cancel: any(named: 'cancel'),
        pageId: any(named: 'pageId'),
      ),
    ).thenAnswer((inv) async {
      finishJobs++;
      _write(inv.namedArguments[#exportOut] as String, [8]);
      _write(inv.namedArguments[#thumbOut] as String, [9]);
      if (inv.namedArguments[#lookOut] case final String look) _write(look, [10]);
      return inv.namedArguments[#exportOut] as String;
    });
    when(
      () => proc.thumbnail(
        any(),
        outputPath: any(named: 'outputPath'),
        longEdge: any(named: 'longEdge'),
        priority: any(named: 'priority'),
        pageId: any(named: 'pageId'),
      ),
    ).thenAnswer((inv) async {
      final out = inv.namedArguments[#outputPath] as String;
      _write(out, [4]);
      return out;
    });
    when(
      () => proc.renderPageCaches(
        any(),
        any(),
        processedOut: any(named: 'processedOut'),
        thumbOut: any(named: 'thumbOut'),
      ),
    ).thenAnswer((inv) async {
      for (final k in [#processedOut, #thumbOut]) {
        _write(inv.namedArguments[k] as String, [3]);
      }
    });
  });

  tearDown(() => tmp.delete(recursive: true));

  ScanDocument doc() => ScanDocument(
    id: 'd1',
    title: 'Doc',
    mode: ScanMode.document,
    pages: [page],
    createdAt: DateTime(2026),
    updatedAt: DateTime(2026),
  );

  String exportPath() => files.exportPagePath(
    'd1',
    page.id,
    page.originalPath,
    page.edits,
    sizeKey: RenderSize.standard.name,
    jpegQuality: Limits.standardJpegQuality,
  );

  void neverFiltersTheOriginal() => verifyNever(
    () => proc.renderPageCaches(
      any(),
      any(),
      processedOut: any(named: 'processedOut'),
      thumbOut: any(named: 'thumbOut'),
    ),
  );

  group('viewer caches', () {
    test('round 11h: the finished result, copied: one filter run for display, thumbnail and Share', () async {
      final updated = await service.ensurePageCache(page);
      expect(File(updated.processedPath!).readAsBytesSync(), [8], reason: 'the export JPEG as it is');
      expect(File(updated.thumbPath!).readAsBytesSync(), [9], reason: 'the thumbnail made with it');
      expect(cleanJobs, 1);
      expect(finishJobs, 1);
      neverFiltersTheOriginal();
      final out = p.join(tmp.path, 'share.jpg');
      await service.renderExportPage(page, size: RenderSize.standard, outputPath: out, jpegQuality: Limits.standardJpegQuality, card: false);
      expect(File(out).readAsBytesSync(), [8]);
      expect(service.lastSource, 'finished');
      expect(finishJobs, 1, reason: 'Share copies it, never filters again');
    });

    test('a look Enhance made (not finished here) is copied and shrunk', () async {
      page = page.withEdits(page.edits.copyWith(filter: FilterType.original));
      _write(files.lookPath(page.id, page.originalPath, page.edits), [7, 7]);
      final updated = await service.ensurePageCache(page);
      expect(File(updated.processedPath!).readAsBytesSync(), [7, 7]);
      expect(File(updated.thumbPath!).readAsBytesSync(), [4], reason: 'reduced-decode thumbnail');
      expect(cleanJobs, 0);
    });

    test('Original (the raw page) still renders from the original', () async {
      page = page.withEdits(page.edits.copyWith(filter: FilterType.original));
      final updated = await service.ensurePageCache(page);
      expect(File(updated.processedPath!).readAsBytesSync(), [3]);
      expect(cleanJobs, 0);
    });

    test('round 11h, P0-34: the same look twice is one job; names are by look', () async {
      final a = service.ensurePageCache(page);
      final b = service.ensurePageCache(page);
      final pages = await Future.wait([a, b]);
      expect(finishJobs, 1);
      expect(pages[0].processedPath, pages[1].processedPath);
      // Asked again with the stale page (no cache paths): nothing renders.
      await service.ensurePageCache(page);
      expect(finishJobs, 1);
      expect(p.basename(pages[0].processedPath!), startsWith('${page.id}_k'));
    });

    test('round 11h, P0-34: passes for one document never run side by side', () async {
      final gate = Completer<void>();
      var running = 0;
      var most = 0;
      cleanJob = (_) async {
        running++;
        most = most > running ? most : running;
        await gate.future;
        running--;
      };
      final second = page.copyWith(id: 'p2', order: 1);
      final d = doc().copyWith(pages: [page, second]);
      final passes = [for (var i = 0; i < 5; i++) service.ensureCaches(d)];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      gate.complete();
      await Future.wait(passes);
      expect(most, 1);
      expect(finishJobs, 2, reason: 'one per page, however many times the viewer asked');
    });

    test('round 11h, P0-34: a cache write never overwrites a newer edit', () async {
      when(() => repo.setPageCaches(any())).thenAnswer((_) async => const Right(false));
      await service.ensurePageCache(page);
      verifyNever(() => repo.updatePage(any()));
    });
  });

  group('Share and the warm-up render', () {
    test('every export page comes from the one finished result', () async {
      await service.warmExportPages(doc());
      expect(File(exportPath()).readAsBytesSync(), [8]);
      await service.ensurePageCache(page);
      expect(cleanJobs, 1);
      expect(finishJobs, 1, reason: 'filtered once, used for Share and the viewer');
    });

    test('another quality than the default is rendered from the same base', () async {
      await service.renderExportPage(page, size: RenderSize.full, outputPath: p.join(tmp.path, 'best.jpg'), jpegQuality: 92, card: false);
      expect(service.lastSource, 'rendered');
      expect(finishJobs, 0);
    });

    test('a running warm-up render is awaited, not done twice', () async {
      final started = Completer<void>();
      final finish = Completer<void>();
      cleanJob = (_) async {
        started.complete();
        await finish.future; // running: cancelling no longer stops it
      };
      final warm = service.warmExportPages(doc());
      await started.future;
      var joined = false;
      final join = service.joinWarm(exportPath()).then((v) => joined = v);
      await Future<void>.delayed(Duration.zero);
      expect(joined, isFalse, reason: 'waits for the running render');
      finish.complete();
      await Future.wait([warm, join]);
      expect(joined, isTrue);
      expect(cleanJobs, 1);
    });

    test('round 11d, P0-23: a page made while shooting is copied, not rendered', () async {
      final warm = files.warmExportPath(page.id, page.originalPath, page.edits, sizeKey: RenderSize.standard.name, jpegQuality: 85);
      File(warm).writeAsBytesSync([7, 7]);
      final out = p.join(tmp.path, 'share2.jpg');
      await service.renderExportPage(page, size: RenderSize.standard, outputPath: out, jpegQuality: 85, card: false);
      expect(File(out).readAsBytesSync(), [7, 7]);
      expect(cleanJobs, 0);
    });

    test('nothing warming: just whether the file exists', () async {
      expect(await service.joinWarm(exportPath()), isFalse);
    });
  });

  group('round 11h, PageFinisher', () {
    test('a newer look of a page drops the queued older one (one filter run)', () async {
      final gate = Completer<void>();
      cleanJob = (_) => gate.future;
      final old = finisher.finish(page, card: false);
      final newer = page.withEdits(page.edits.copyWith(filter: FilterType.bwPrint));
      final now = finisher.finish(newer, card: false);
      gate.complete();
      await expectLater(old, throwsA(isA<JobCancelled>()));
      final done = await now;
      expect(File(done.export).existsSync(), isTrue);
      expect(finishJobs, 1, reason: 'the older look never ran its filter');
    });

    test('two callers of the same look share one run', () async {
      final r = await Future.wait([finisher.finish(page, card: false), finisher.finish(page, card: false, priority: JobPriority.interactive)]);
      expect(r[0].export, r[1].export);
      expect(finishJobs, 1);
      expect(finisher.ready(page), isNotNull);
    });
  });

  group('CleanBaseService', () {
    test('a second caller joins the job instead of starting another', () async {
      final finish = Completer<void>();
      cleanJob = (_) => finish.future;
      final a = bases.ensure(page, card: false);
      final b = bases.ensure(page, card: false);
      finish.complete();
      expect(await a, await b);
      expect(cleanJobs, 1);
    });

    test('an interactive caller moves a queued background job up', () async {
      final priorities = <JobPriority>[];
      cleanJob = (inv) async {
        final token = inv.namedArguments[#cancel] as CancelToken;
        priorities.add(inv.namedArguments[#priority] as JobPriority);
        // "Queued": a cancel before the start drops it, as IsolateRunner does.
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if (token.isCancelled) throw const JobCancelled();
      };
      final background = bases.ensure(page, card: false);
      await Future<void>.delayed(Duration.zero);
      final interactive = bases.ensure(page, card: false, priority: JobPriority.interactive);
      expect(await interactive, isNotEmpty);
      expect(await background, await interactive, reason: 'the first caller gets it too');
      expect(priorities, [JobPriority.background, JobPriority.interactive]);
    });

    test('a deleted page drops its queued job', () async {
      cleanJob = (inv) async {
        final token = inv.namedArguments[#cancel] as CancelToken;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        if (token.isCancelled) throw const JobCancelled();
      };
      final job = bases.ensure(page, card: false);
      bases.cancel(page.id);
      await expectLater(job, throwsA(isA<JobCancelled>()));
    });

    test('round 11h: made at the export size (Standard 1600, Best 2000, also on a low-RAM phone)', () async {
      expect(bases.longEdgeFor(), 1600);
      expect(bases.longEdgeFor(high: true), 2000);
      final low = DeviceProfile()..debugSet(totalBytes: 2 << 30);
      final lowRam = CleanBaseService(proc, files, low, PrefsService(await SharedPreferences.getInstance()));
      expect(lowRam.longEdgeFor(high: true), 2000);
      expect(CleanBaseService.longEdgeForExport(null), 2000);
    });
  });

  group('round 10, P0-3: display images', () {
    test('round 11h: Standard is 1600 px q80; thumbnails 240 px', () {
      expect(RenderSize.standard.longEdge, 1600);
      expect(finisher.spec, (size: RenderSize.standard, quality: Limits.standardJpegQuality));
      expect(RenderPx.thumbLongEdge, 240);
    });

    test('R2-16 §6: a page with no image paths gets its crop at once, as thumbnail and display image', () async {
      when(() => proc.renderQuick(any(), any(), outputPath: any(named: 'outputPath'), priority: any(named: 'priority'))).thenAnswer((inv) async {
        final out = inv.namedArguments[#outputPath] as String;
        _write(out, [7]);
        return out;
      });
      final written = <ScanPage>[];
      when(() => repo.setPageCaches(any())).thenAnswer((inv) async {
        written.add(inv.positionalArguments.single as ScanPage);
        return const Right(true);
      });
      expect((page.thumbPath, page.processedPath), (null, null));
      await service.ensureCaches(doc().copyWith(pages: [page]));
      final first = written.first;
      expect(FileStore.isCropStandIn(first.thumbPath), isTrue);
      expect(first.processedPath, first.thumbPath);
      expect(FileStore.isCropStandIn(written.last.thumbPath), isFalse, reason: 'the finished page replaces it');
    });

    test('the page on screen first', () async {
      final order = <String>[];
      when(
        () => proc.renderCleanBase(
          any(),
          any(),
          longEdge: any(named: 'longEdge'),
          outputPath: any(named: 'outputPath'),
          previewPath: any(named: 'previewPath'),
          card: any(named: 'card'),
          quick: any(named: 'quick'),
          priority: any(named: 'priority'),
          cancel: any(named: 'cancel'),
        ),
      ).thenAnswer((inv) async {
        order.add(p.basename(inv.namedArguments[#outputPath] as String).split('_')[1]);
        final out = inv.namedArguments[#outputPath] as String;
        _write(out, [5]);
        _write(inv.namedArguments[#previewPath] as String, [6]);
        return out;
      });
      final second = page.copyWith(id: 'p2', order: 1);
      final third = page.copyWith(id: 'p3', order: 2);
      final d = doc().copyWith(mode: ScanMode.idCard, pages: [page, second, third]);
      await service.ensureCaches(d, first: 'p3');
      expect(order, ['p3', 'p1', 'p2']);
    });
  });
}
