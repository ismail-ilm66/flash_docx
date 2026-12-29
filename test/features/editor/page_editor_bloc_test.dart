import 'dart:async';
import 'dart:io';

import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/documents/presentation/tools/tool_target.dart';
import 'package:flash_dox/features/editor/data/services/clean_base_service.dart';
import 'package:flash_dox/features/editor/data/services/page_finisher.dart';
import 'package:flash_dox/features/editor/data/services/page_render_service.dart';
import 'package:flash_dox/features/editor/data/services/preview_cache.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/editor/presentation/bloc/page_editor_bloc.dart';
import 'package:flash_dox/features/editor/presentation/editor_args.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flash_dox/features/scanner/domain/usecases/prepare_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/fake_drafts.dart';

class _Proc extends Mock implements ImageProcessor {}

class _Create extends Mock implements CreateDocument {}

class _Add extends Mock implements AddPages {}

class _Update extends Mock implements UpdatePages {}

class _Log extends Mock implements LogActivity {}

class _Render extends Mock implements PageRenderService {}

class _Prepare extends Mock implements PreparePages {}

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.root);
  final Directory root;
  @override
  Future<String?> getApplicationDocumentsPath() async =>
      p.join(root.path, 'docs');
  @override
  Future<String?> getTemporaryPath() async => p.join(root.path, 'tmp');
}

void main() {
  late Directory tmp;
  late FileStore files;
  late _Proc proc;
  late ScanPage page;
  late CleanBaseService bases;
  late PageFinisher finisher;

  /// Cleaned-base jobs started.
  late int cleanJobs;
  late int finishJobs;
  late int turnJobs;

  setUpAll(() {
    registerFallbackValue(const PageEdits());
    registerFallbackValue(RenderSize.preview);
    registerFallbackValue(ScanMode.document);
    registerFallbackValue(JobPriority.background);
    registerFallbackValue(<ScanPage>[]);
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('editor_bloc');
    PathProviderPlatform.instance = _Paths(tmp);
    files = FileStore();
    await files.init();
    proc = _Proc();
    SharedPreferences.setMockInitialValues({});
    bases = CleanBaseService(proc, files, DeviceProfile(), PrefsService(await SharedPreferences.getInstance()));
    finisher = PageFinisher(proc, files, bases, PrefsService(await SharedPreferences.getInstance()));
    cleanJobs = 0;
    String write(Invocation inv, [Symbol key = #outputPath]) {
      final out = inv.namedArguments[key] as String;
      File(out)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([1]);
      return out;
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
      write(inv, #thumbOut);
      if (inv.namedArguments[#lookOut] != null) write(inv, #lookOut);
      return write(inv, #exportOut);
    });
    when(
      () => proc.turnImages(any(), turns: any(named: 'turns'), jpegQuality: any(named: 'jpegQuality'), priority: any(named: 'priority')),
    ).thenAnswer((inv) async {
      turnJobs++;
      for (final out in (inv.positionalArguments[0] as Map<String, String>).values) {
        File(out)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync([1]);
      }
    });
    turnJobs = 0;
    when(
      () => proc.renderFilterStrip(
        any(),
        outputs: any(named: 'outputs'),
        rawPath: any(named: 'rawPath'),
        finishedThumb: any(named: 'finishedThumb'),
        priority: any(named: 'priority'),
        cancel: any(named: 'cancel'),
      ),
    ).thenAnswer((inv) async {
      for (final out in (inv.namedArguments[#outputs] as Map<FilterType, String>).values) {
        File(out)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync([1]);
      }
    });
    when(
      () => proc.renderLookFromClean(
        any(),
        any(),
        outputPath: any(named: 'outputPath'),
        autoPath: any(named: 'autoPath'),
        priority: any(named: 'priority'),
        cancel: any(named: 'cancel'),
      ),
    ).thenAnswer((inv) async => write(inv));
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
      write(inv, #previewPath);
      return write(inv);
    });
    final original = files.newCapturePath('orig');
    File(original).writeAsBytesSync([1]);
    page = ScanPage(
      id: 'p1',
      documentId: '',
      originalPath: original,
      edits: PageEdits(crop: Quad.full(inset: 0.1)),
      order: 0,
    );
    when(
      () => proc.render(
        any(),
        any(),
        size: any(named: 'size'),
        outputPath: any(named: 'outputPath'),
        jpegQuality: any(named: 'jpegQuality'),
        priority: any(named: 'priority'),
      ),
    ).thenAnswer((inv) async => inv.namedArguments[#outputPath] as String);
    when(
      () => proc.renderLook(
        any(),
        any(),
        workPath: any(named: 'workPath'),
        autoBasePath: any(named: 'autoBasePath'),
        priority: any(named: 'priority'),
        outputPath: any(named: 'outputPath'),
        cancel: any(named: 'cancel'),
      ),
    ).thenAnswer((inv) async => inv.namedArguments[#outputPath] as String);
    when(
      () =>
          proc.renderQuick(any(), any(), outputPath: any(named: 'outputPath'), priority: any(named: 'priority')),
    ).thenAnswer((inv) async {
      final out = inv.namedArguments[#outputPath] as String;
      File(out).writeAsBytesSync([1]);
      return out;
    });
  });

  tearDown(() => tmp.delete(recursive: true));

  PageEditorBloc build({List<ScanPage>? pages}) {
    final args = EditorArgs(pages: pages ?? [page], mode: ScanMode.document);
    return PageEditorBloc(
      proc,
      files,
      _Create(),
      _Add(),
      _Update(),
      _Log(),
      _Render(),
      _Prepare(),
      PreviewCache(proc, files),
     
      bases,
      FakeDrafts(),
      finisher,
      args,
    )..add(EditorStarted(args));
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 200));

  /// Next on Adjust edges: Enhance opens.
  Future<void> enhance(PageEditorBloc bloc) async {
    bloc.add(const EditorPreviewRequested(forEnhance: true));
    await settle();
  }

  void verifyLooks(int n) {
    Future<String> look() => proc.renderLookFromClean(
      any(),
      any(),
      outputPath: any(named: 'outputPath'),
      autoPath: any(named: 'autoPath'),
      priority: any(named: 'priority'),
      cancel: any(named: 'cancel'),
    );
    if (n == 0) {
      verifyNever(look);
    } else {
      verify(look).called(n);
    }
  }

  test(
    'reuses the base preview written by ingest instead of rendering it',
    () async {
      final base = files.basePreviewPath(page.id, page.originalPath);
      File(base).writeAsBytesSync([1]);
      final bloc = build();
      await settle();
      expect(bloc.state.basePreview, base);
      verifyNever(
        () => proc.render(
          any(),
          any(),
          size: any(named: 'size'),
          outputPath: any(named: 'outputPath'),
          jpegQuality: any(named: 'jpegQuality'),
          priority: any(named: 'priority'),
        ),
      );
      await bloc.close();
    },
  );

  test('renders the base preview when it is missing', () async {
    final bloc = build();
    await settle();
    expect(
      bloc.state.basePreview,
      files.basePreviewPath(page.id, page.originalPath),
    );
    verify(
      () => proc.render(
        any(),
        any(),
        size: RenderSize.preview,
        outputPath: any(named: 'outputPath'),
        jpegQuality: any(named: 'jpegQuality'),
        priority: any(named: 'priority'),
      ),
    ).called(1);
    await bloc.close();
  });

  test(
    'sliders update edits without any new render; a filter change renders once',
    () async {
      final bloc = build();
      await settle();
      await enhance(bloc);
      clearInteractions(proc);
      for (var v = 1; v <= 20; v++) {
        bloc
          ..add(EditorBrightnessChanged(v * 3.0))
          ..add(EditorContrastChanged(-v * 2.0));
      }
      await settle();
      expect(bloc.state.edits.brightness, 60);
      expect(bloc.state.edits.contrast, -40);
      verifyNever(
        () => proc.renderLookFromClean(
          any(),
          any(),
          outputPath: any(named: 'outputPath'),
          autoPath: any(named: 'autoPath'),
          priority: any(named: 'priority'),
          cancel: any(named: 'cancel'),
        ),
      );

      bloc.add(const EditorFilterChanged(FilterType.bwPrint));
      await settle();
      // From the cleaned base made when Enhance opened: no new clean-up.
      verifyLooks(1);
      expect(cleanJobs, 1);
      await bloc.close();
    },
  );

  test('a corner drag that would bend the crop is rejected', () async {
    final bloc = build();
    await settle();
    final before = bloc.state.edits.crop;
    // Drag bottom-right past the top-left corner.
    bloc.add(const EditorCornerMoved(2, Pt(0.05, 0.05)));
    await settle();
    expect(bloc.state.edits.crop, before);
    // A normal drag is accepted.
    bloc.add(const EditorCornerMoved(2, Pt(0.85, 0.88)));
    await settle();
    expect(bloc.state.edits.crop!.br, const Pt(0.85, 0.88));
    await bloc.close();
  });

  test(
    'P0-3: retaking page 2 of an ID scan keeps its side, place, card shape and look',
    () async {
      final prepare = _Prepare();
      final front = page.copyWith(id: 'front', side: CardSide.front, order: 0);
      final back = page.copyWith(
        id: 'back',
        side: CardSide.back,
        order: 1,
        edits: const PageEdits(
          filter: FilterType.bwPrint,
          brightness: 12,
          outputAspect: 85.6 / 54,
        ),
      );
      const args = EditorArgs(pages: [], mode: ScanMode.idCard);
      final bloc = PageEditorBloc(
        proc,
        files,
        _Create(),
        _Add(),
        _Update(),
        _Log(),
        _Render(),
        prepare,
        PreviewCache(proc, files),
       
        bases,
        FakeDrafts(),
        finisher,
        EditorArgs(pages: [front, back], mode: args.mode, initialIndex: 1),
      );
      const guide = Quad(
        tl: Pt(0.1, 0.3),
        tr: Pt(0.9, 0.3),
        br: Pt(0.9, 0.6),
        bl: Pt(0.1, 0.6),
      );
      final shot = files.newCapturePath('retake_raw');
      File(shot).writeAsBytesSync([1]);
      final fresh = files.newCapturePath('back_new');
      File(fresh).writeAsBytesSync([1]);
      when(
        () => prepare(
          any(),
          mode: any(named: 'mode'),
          sides: any(named: 'sides'),
          fallbacks: any(named: 'fallbacks'),
          captures: any(named: 'captures'),
          ids: any(named: 'ids'),
          copySource: any(named: 'copySource'),
          onPrepared: any(named: 'onPrepared'),
        ),
      ).thenAnswer(
        (inv) async => Right([
          ScanPage(
            id: (inv.namedArguments[#ids] as List<String>).single,
            documentId: '',
            originalPath: fresh,
            edits: const PageEdits(
              crop: guide,
              filter: FilterType.idColor,
              outputAspect: 85.6 / 54,
              quarterTurns: 2,
            ),
            order: 0,
            side: (inv.namedArguments[#sides] as List<CardSide?>).single,
          ),
        ]),
      );

      const capture = CaptureMeta(sensorOrientation: 90, deviceTurns: 3);
      bloc.add(const EditorPageRetaken('placeholder', guide: guide, capture: capture));
      await settle();
      // The event carries the raw shot; use a real file for the call check.
      final call = verify(
        () => prepare(
          captureAny(),
          mode: captureAny(named: 'mode'),
          sides: captureAny(named: 'sides'),
          fallbacks: captureAny(named: 'fallbacks'),
          captures: captureAny(named: 'captures'),
          ids: captureAny(named: 'ids'),
          copySource: any(named: 'copySource'),
          onPrepared: any(named: 'onPrepared'),
        ),
      )..called(1);
      expect(call.captured[1], ScanMode.idCard, reason: 'same mode');
      expect(call.captured[2], [CardSide.back], reason: 'same side');
      expect(call.captured[3], [guide], reason: 'guide fallback passed on');
      expect(call.captured[4], [capture], reason: 'what the camera knew is passed on');
      expect(call.captured[5], ['back'], reason: 'same page id');

      expect(bloc.state.index, 1);
      final p2 = bloc.state.pages[1];
      expect(p2.id, 'back');
      expect(p2.side, CardSide.back);
      expect(p2.originalPath, fresh);
      expect(
        p2.edits.outputAspect,
        closeTo(85.6 / 54, 1e-9),
        reason: 'card shape',
      );
      expect(
        p2.edits.quarterTurns,
        2,
        reason: 'auto-orientation of the new photo',
      );
      expect(p2.edits.filter, FilterType.bwPrint, reason: 'look kept');
      expect(p2.edits.brightness, 12);
      expect(bloc.state.pages[0].id, 'front', reason: 'other page untouched');
      await bloc.close();
    },
  );

  test(
    "after a crop, Enhance shows the new shape, never the old crop's look",
    () async {
      final bloc = build();
      await settle();
      await enhance(bloc);
      final oldLook = bloc.state.shownPreview;
      expect(oldLook, files.lookPath(page.id, page.originalPath, page.edits), reason: 'its finished result');
      // Back to Adjust edges; the new crop's cleaned base never finishes.
      bloc.add(const EditorEnhanceClosed());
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
      ).thenAnswer((_) => Completer<String>().future);
      clearInteractions(proc);
      bloc.add(EditorCropChanged(Quad.full(inset: 0.2)));
      await settle();
      // Moving the corners renders nothing (a render can't be stopped once
      // started).
      verifyNever(() => proc.renderQuick(any(), any(), outputPath: any(named: 'outputPath'), priority: any(named: 'priority')));
      // Round 11m, P0-48: once the drag ends, only the new crop's 600 px
      // placeholder (light worker), so Enhance can show it at once.
      bloc.add(const EditorCornerDragEnded());
      await settle();
      verify(() => proc.renderQuick(any(), any(), outputPath: any(named: 'outputPath'), priority: any(named: 'priority'))).called(1);
      await enhance(bloc);
      final cur = bloc.state.current!;
      expect(bloc.state.shownPreview, isNull, reason: "not the old crop's look");
      expect(bloc.state.quickFor(cur), files.quickPath(cur.id, cur.originalPath, cur.edits), reason: 'the new crop, under "Enhancing…"');
      expect(bloc.state.rendering, isTrue);
      await bloc.close();
    },
  );

  test('round 6, P0-2: Adjust edges makes no look and no cleaned base while editing', () async {
    final bloc = build();
    await settle();
    bloc.add(const EditorRotated(clockwise: true));
    await settle();
    expect(cleanJobs, 0);
    expect(finishJobs, 0);
    verifyLooks(0);
    expect(bloc.state.quickPreviews[page.id], isNotNull, reason: 'the strip still gets its placeholder');
    await bloc.close();
  });

  test(
    'round 11i, P0-39: Enhance shows the crop under "Enhancing…", then the finished result; a filter tap runs once on the cleaned preview',
    () async {
      final release = Completer<void>();
      when(
        () => proc.renderCleanBase(
          any(),
          any(),
          longEdge: any(named: 'longEdge'),
          outputPath: any(named: 'outputPath'),
          previewPath: any(named: 'previewPath'),
          card: any(named: 'card'),
          quick: any(named: 'quick'),
          priority: captureAny(named: 'priority'),
          cancel: any(named: 'cancel'),
        ),
      ).thenAnswer((inv) async {
        cleanJobs++;
        await release.future;
        for (final k in [#outputPath, #previewPath]) {
          File(inv.namedArguments[k] as String).writeAsBytesSync([1]);
        }
        return inv.namedArguments[#outputPath] as String;
      });
      final bloc = build();
      await settle();
      await enhance(bloc);
      expect(bloc.state.shownPreview, isNull, reason: 'no second preview filter');
      expect(bloc.state.quickFor(bloc.state.current!), isNotNull, reason: 'the crop is on screen');
      expect(bloc.state.rendering, isTrue);
      release.complete();
      await settle();
      expect(bloc.state.shownPreview, files.lookPath(page.id, page.originalPath, page.edits));
      expect(bloc.state.rendering, isFalse);
      verifyLooks(0);
      // A filter change, and back: one cleaned base for all of it.
      bloc.add(const EditorFilterChanged(FilterType.grayscale));
      await settle();
      bloc.add(const EditorFilterChanged(FilterType.auto));
      await settle();
      expect(cleanJobs, 1);
      expect(bloc.state.shownPreview, files.lookPath(page.id, page.originalPath, bloc.state.edits));
      verifyLooks(1);
      await bloc.close();
    },
  );

  test('Update 2, U2-21: Remove pen marks is per page, spreads with Apply to all, and is in the result key', () async {
    final second = page.copyWith(id: 'p2', order: 1);
    final args = EditorArgs(pages: [page, second], mode: ScanMode.document);
    final bloc = PageEditorBloc(proc, files, _Create(), _Add(), _Update(), _Log(), _Render(), _Prepare(), PreviewCache(proc, files), bases, FakeDrafts(), finisher, args)
      ..add(EditorStarted(args));
    await settle();
    final keyBefore = files.resultKey(page.originalPath, bloc.state.pages[0].edits);
    // B21-6: look changes stay on their page.
    bloc.add(const EditorPenMarksToggled(on: true));
    await settle();
    expect(bloc.state.pages.map((p) => p.edits.penMarks), [true, false], reason: 'off by default, per page');
    expect(files.resultKey(page.originalPath, bloc.state.pages[0].edits), isNot(keyBefore));
    bloc.add(const EditorLookAppliedToAll());
    await settle();
    expect(bloc.state.pages.map((p) => p.edits.penMarks), [true, true]);
    bloc.add(const EditorLookReset());
    await settle();
    expect(bloc.state.pages.map((p) => p.edits.penMarks), [false, true], reason: 'Reset turns it off on this page');
    await bloc.close();
  });

  test('round 11i, P0-38: a page only turned on Adjust edges is its finished result turned', () async {
    final bloc = build();
    await settle();
    await enhance(bloc);
    expect((cleanJobs, finishJobs), (1, 1));
    bloc
      ..add(const EditorEnhanceClosed())
      ..add(const EditorRotated(clockwise: true));
    // Finished again a moment after the edit, on the background lane.
    await Future<void>.delayed(const Duration(milliseconds: 1800));
    expect(turnJobs, greaterThan(0));
    expect((cleanJobs, finishJobs), (1, 1), reason: 'no second warp, clean-up or filter');
    await enhance(bloc);
    final cur = bloc.state.current!;
    expect(cur.edits.normalizedTurns, 1);
    expect(bloc.state.shownPreview, files.lookPath(cur.id, cur.originalPath, cur.edits));
    expect((cleanJobs, finishJobs), (1, 1));
    await bloc.close();
  });

  test('round 11i, P0-38: a touch that barely moves a corner changes nothing; a real move is kept', () async {
    final bloc = build();
    await settle();
    final before = bloc.state.current!.edits;
    bloc
      ..add(const EditorCornerMoved(0, Pt(0.102, 0.101)))
      ..add(const EditorCornerDragEnded());
    await settle();
    expect(bloc.state.current!.edits, before);
    bloc
      ..add(const EditorCornerMoved(0, Pt(0.15, 0.12)))
      ..add(const EditorCornerDragEnded());
    await settle();
    expect(bloc.state.current!.edits.cornersFixed, isTrue);
    expect(bloc.state.current!.edits.crop!.tl, const Pt(0.15, 0.12));
    await bloc.close();
  });

  test("v1.4 B23-9: a drag cut off by a page change never puts that page's crop on another page", () async {
    final other = page.copyWith(id: 'p2', order: 1, edits: page.edits.copyWith(crop: const Quad(tl: Pt(0.2, 0.2), tr: Pt(0.8, 0.2), br: Pt(0.8, 0.8), bl: Pt(0.2, 0.8))));
    final bloc = build(pages: [page, other]);
    await settle();
    // A real drag on page 1 whose end never comes (the strip moved on).
    bloc.add(const EditorCornerMoved(0, Pt(0.15, 0.12)));
    await settle();
    final first = bloc.state.pages[0].edits;
    bloc.add(const EditorPageSelected(1));
    await settle();
    final second = bloc.state.current!.edits;
    // A tiny touch on page 2: it goes back to page 2's own start.
    bloc
      ..add(const EditorCornerMoved(0, Pt(0.201, 0.201)))
      ..add(const EditorCornerDragEnded());
    await settle();
    expect(bloc.state.current!.id, 'p2');
    expect(bloc.state.current!.edits, second, reason: "not page 1's crop");
    expect(bloc.state.pages[0].edits, first, reason: 'page 1 keeps the move');
    await bloc.close();
  });

  test('v1.4 B23-9: compare never shows an older crop; Next drops an unfinished drag', () async {
    final bloc = build();
    await settle();
    await enhance(bloc);
    final oldQuick = bloc.state.comparePreview;
    expect(oldQuick, isNotNull);
    bloc
      ..add(const EditorEnhanceClosed())
      ..add(const EditorCornerMoved(0, Pt(0.15, 0.12)));
    await settle();
    // Before this crop's placeholder exists, compare has nothing (the
    // filtered page shows) and the old one counts as stale.
    final s = bloc.state;
    if (s.quickFor(s.current!) == null) {
      expect(s.comparePreview, isNull);
      expect(s.staleVia(s.current!), isNotNull);
    }
    expect(s.comparePreview, isNot(oldQuick));
    final moved = s.current!.edits;
    bloc.prepareEnhance();
    bloc.add(const EditorCornerDragEnded());
    await settle();
    expect(bloc.state.current!.edits, moved, reason: 'the drag start was dropped at Next');
    await bloc.close();
  });

  test(
    'P0-4: Enhance never shows the uncropped photo; compare shows the crop unfiltered',
    () async {
      final bloc = build();
      await settle();
      await enhance(bloc);
      final shown = bloc.state.shownPreview;
      expect(shown, isNotNull);
      expect(
        shown,
        isNot(bloc.state.basePreview),
        reason: 'base preview is the uncropped photo',
      );
      expect(shown, isNot(page.originalPath));
      expect(
        bloc.state.comparePreview,
        files.quickPath(page.id, page.originalPath, page.edits),
      );
      await bloc.close();
    },
  );

  group('round 11b, P0-18', () {
    PageEditorBloc buildPending(List<ScanPage> ready, List<PendingPage> pending) {
      final args = EditorArgs(pages: ready, mode: ScanMode.document, pending: pending);
      return PageEditorBloc(
        proc,
        files,
        _Create(),
        _Add(),
        _Update(),
        _Log(),
        _Render(),
        _Prepare(),
        PreviewCache(proc, files),
       
        bases,
        FakeDrafts(),
        finisher,
        args,
      )..add(EditorStarted(args));
    }

    test('pages still being prepared join in their place; the page on screen stays', () async {
      final second = Completer<({ScanPage page, bool blurry})?>();
      final third = Completer<({ScanPage page, bool blurry})?>();
      final bloc = buildPending(
        [page.copyWith(order: 0)],
        [(order: 2, page: third.future), (order: 1, page: second.future)],
      );
      await settle();
      expect(bloc.state.pendingPages, 2);
      expect(bloc.state.current!.id, page.id);
      third.complete((page: page.copyWith(id: 'p3'), blurry: true));
      await settle();
      second.complete((page: page.copyWith(id: 'p2'), blurry: false));
      await settle();
      expect(bloc.state.pages.map((p) => p.id), [page.id, 'p2', 'p3']);
      expect(bloc.state.pendingPages, 0);
      expect(bloc.state.current!.id, page.id);
      expect(bloc.state.blurryPages, contains('p3'));
      await bloc.close();
    });

    test('nothing readable: an error, not a ring forever', () async {
      final bloc = buildPending(const [], [(order: 0, page: Future.value())]);
      await settle();
      expect(bloc.state.pages, isEmpty);
      expect(bloc.state.status, EditorStatus.failed);
      await bloc.close();
    });
  });

  group('P1-1 Enhance', () {
    PageEditorBloc buildTwo({String? documentId}) {
      final args = EditorArgs(
        pages: [
          page.copyWith(edits: page.edits.copyWith(filter: FilterType.auto)),
          page.copyWith(
            id: 'p2',
            order: 1,
            edits: page.edits.copyWith(filter: FilterType.auto),
          ),
        ],
        mode: ScanMode.document,
        documentId: documentId,
      );
      return PageEditorBloc(
        proc,
        files,
        _Create(),
        _Add(),
        _Update(),
        _Log(),
        _Render(),
        _Prepare(),
        PreviewCache(proc, files),
       
        bases,
        FakeDrafts(),
        finisher,
        args,
      )..add(EditorStarted(args));
    }

    test(
      'B21-6: a filter changes only its page; Apply to all spreads the look; Undo puts each back; Reset is per page',
      () async {
        final bloc = buildTwo();
        await settle();
        expect(bloc.state.canReset, isFalse, reason: 'already at the default');

        bloc
          ..add(const EditorFilterChanged(FilterType.bwPrint))
          ..add(const EditorBrightnessChanged(20));
        await settle();
        expect(bloc.state.pages.map((p) => p.edits.filter), [FilterType.bwPrint, FilterType.auto]);
        expect(bloc.state.pages.map((p) => p.edits.brightness), [20, 0]);
        expect(bloc.state.canReset, isTrue);

        bloc.add(const EditorLookAppliedToAll());
        await settle();
        expect(bloc.state.pages.map((p) => p.edits.filter), [FilterType.bwPrint, FilterType.bwPrint]);
        expect(bloc.state.pages.map((p) => p.edits.brightness), [20, 20]);

        bloc.add(const EditorApplyAllUndone());
        await settle();
        expect(bloc.state.pages.map((p) => p.edits.filter), [FilterType.bwPrint, FilterType.auto]);
        expect(bloc.state.pages.map((p) => p.edits.brightness), [20, 0]);

        bloc.add(const EditorLookReset());
        await settle();
        expect(bloc.state.pages.first.edits.filter, FilterType.auto);
        expect(bloc.state.pages.first.edits.brightness, 0);
        expect(bloc.state.pages.first.edits.crop, page.edits.crop, reason: 'Reset never touches the crop');
        expect(bloc.state.canReset, isFalse);
        await bloc.close();
      },
    );

    test('filter thumbnails render once per page look', () async {
      final bloc = build();
      await settle();
      bloc.add(const EditorFilterThumbsRequested());
      await settle();
      bloc.add(const EditorFilterThumbsRequested());
      await settle();
      final thumbs = bloc.state.filterThumbs[page.id]!;
      // B23-2: in strip order, FD Magic right after Auto.
      expect(thumbs.keys, filterChoices(fdMagic: true));
      expect(thumbs.values.toSet().length, FilterType.values.length);
      verify(
        () => proc.renderFilterStrip(
          any(),
          outputs: any(named: 'outputs'),
          rawPath: any(named: 'rawPath'),
        finishedThumb: any(named: 'finishedThumb'),
          priority: any(named: 'priority'),
          cancel: any(named: 'cancel'),
        ),
      ).called(1);
      await bloc.close();
    });
  });

  test('round 7, P0-4: the blurry-page banner shows once, then hides itself', () async {
    PageEditorBloc.blurryShown = const Duration(milliseconds: 300);
    addTearDown(() => PageEditorBloc.blurryShown = const Duration(seconds: 4));
    final second = page.copyWith(id: 'p2', order: 1);
    final args = EditorArgs(pages: [page, second], mode: ScanMode.document, blurryPages: {page.id});
    final bloc = PageEditorBloc(proc, files, _Create(), _Add(), _Update(), _Log(), _Render(), _Prepare(), PreviewCache(proc, files), bases, FakeDrafts(), finisher, args)
      ..add(EditorStarted(args));
    await settle();
    expect(bloc.state.currentBlurry, isTrue);
    // Away and back while it shows: the same countdown, not a new one.
    bloc.add(const EditorPageSelected(1));
    await settle();
    expect(bloc.state.currentBlurry, isFalse);
    bloc.add(const EditorPageSelected(0));
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(bloc.state.blurryPages, isEmpty);
    expect(bloc.state.currentBlurry, isFalse);
    await bloc.close();
  });

  test('P0-3: the Adjust strip gets a crop-only preview for every page', () async {
    final second = page.copyWith(id: 'p2', order: 1);
    final args = EditorArgs(pages: [page, second], mode: ScanMode.document);
    final bloc = PageEditorBloc(proc, files, _Create(), _Add(), _Update(), _Log(), _Render(), _Prepare(), PreviewCache(proc, files), bases, FakeDrafts(), finisher, args)
      ..add(EditorStarted(args));
    await settle();
    for (final pg in [page, second]) {
      final shown = bloc.state.quickPreviews[pg.id];
      expect(shown, files.quickPath(pg.id, pg.originalPath, pg.edits));
      expect(shown, isNot(bloc.state.basePreviews[pg.id]));
      expect(shown, isNot(pg.originalPath));
    }
    await bloc.close();
  });

  group('round 7, P0-3: a new scan is kept as a draft', () {
    PageEditorBloc editor(FakeDrafts drafts, EditorArgs args, {_Create? create, _Render? render}) =>
        PageEditorBloc(proc, files, create ?? _Create(), _Add(), _Update(), _Log(), render ?? _Render(), _Prepare(), PreviewCache(proc, files), bases, drafts, finisher, args)
          ..add(EditorStarted(args));

    test('from the start, and again once a corner drag rests', () async {
      final drafts = FakeDrafts();
      final bloc = editor(drafts, EditorArgs(pages: [page], mode: ScanMode.document));
      await settle();
      expect(drafts.saved.single.single.id, page.id);
      final moved = Quad.full(inset: 0.2);
      for (final i in [0, 1, 2]) {
        bloc.add(EditorCornerMoved(i, moved.points[i]));
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(drafts.saved, hasLength(2), reason: 'one write for the whole drag');
      expect(drafts.saved.last.single.edits.crop, bloc.state.current!.edits.crop);
      await bloc.close();
    });

    test('Done clears it; nothing is written after', () async {
      final drafts = FakeDrafts();
      final create = _Create();
      final render = _Render();
      when(() => create(mode: any(named: 'mode'), pages: any(named: 'pages'), title: any(named: 'title'))).thenAnswer(
        (_) async => Right(ScanDocument(id: 'd', title: 'D', mode: ScanMode.document, pages: const [], createdAt: DateTime(2026), updatedAt: DateTime(2026))),
      );
      when(() => render.ensureCachesFor(any())).thenAnswer((_) async {});
      final bloc = editor(drafts, EditorArgs(pages: [page], mode: ScanMode.document), create: create, render: render);
      await settle();
      bloc.add(const EditorSaveRequested());
      await settle();
      expect(bloc.state.status, EditorStatus.saved);
      expect(drafts.finishedCalls, 1);
      await bloc.close();
      expect(drafts.saved, hasLength(1));
    });

    test('round 11j: Done waits for pages still being prepared, and saves them all', () async {
      final drafts = FakeDrafts();
      final create = _Create();
      final render = _Render();
      List<ScanPage>? saved;
      when(() => create(mode: any(named: 'mode'), pages: any(named: 'pages'), title: any(named: 'title'))).thenAnswer((inv) async {
        saved = inv.namedArguments[#pages] as List<ScanPage>;
        return Right(ScanDocument(id: 'd', title: 'D', mode: ScanMode.document, pages: saved!, createdAt: DateTime(2026), updatedAt: DateTime(2026)));
      });
      when(() => render.ensureCachesFor(any())).thenAnswer((_) async {});
      final second = Completer<({ScanPage page, bool blurry})?>();
      final bloc = editor(
        drafts,
        EditorArgs(pages: [page], mode: ScanMode.document, pending: [(order: 1, page: second.future)]),
        create: create,
        render: render,
      );
      await settle();
      bloc.add(const EditorSaveRequested());
      await settle();
      expect(bloc.state.status, EditorStatus.saving, reason: 'waiting for page 2');
      second.complete((page: page.copyWith(id: 'p2'), blurry: false));
      await settle();
      expect(bloc.state.status, EditorStatus.saved);
      expect(saved?.map((p) => p.id), [page.id, 'p2']);
      await bloc.close();
    });

    test('Discard deletes it', () async {
      final drafts = FakeDrafts();
      final bloc = editor(drafts, EditorArgs(pages: [page], mode: ScanMode.document));
      await settle();
      bloc.discardScan();
      expect(drafts.discardCalls, 1);
      expect(bloc.guardBack, isFalse);
      await bloc.close();
    });

    test('not for a saved document, added pages or a tool scan', () async {
      for (final args in [
        EditorArgs(pages: [page], mode: ScanMode.document, documentId: 'd'),
        EditorArgs(pages: [page], mode: ScanMode.document, documentId: 'd', addingPages: true),
        EditorArgs(pages: [page], mode: ScanMode.document, tool: ToolTarget.sign),
      ]) {
        final drafts = FakeDrafts();
        final bloc = editor(drafts, args);
        await settle();
        bloc.add(const EditorRotated(clockwise: true));
        await Future<void>.delayed(const Duration(milliseconds: 500));
        expect(drafts.saved, isEmpty);
        await bloc.close();
      }
    });
  });

  test('round 11, P0-12: Enhance opens on page 1, then where the user was', () async {
    final pages = [for (var i = 0; i < 3; i++) page.copyWith(id: 'p$i', order: i)];
    final args = EditorArgs(pages: pages, mode: ScanMode.document, initialIndex: 2);
    final bloc = PageEditorBloc(proc, files, _Create(), _Add(), _Update(), _Log(), _Render(), _Prepare(), PreviewCache(proc, files), bases, FakeDrafts(), finisher, args);
    expect(bloc.state.index, 2, reason: 'Adjust edges ended on the last page');
    expect(bloc.prepareEnhance(), 0);
    await settle();
    expect(bloc.state.index, 0);
    bloc.add(const EditorPageSelected(1));
    await settle();
    // Back to Adjust edges and Next again: the same page.
    expect(bloc.prepareEnhance(), 1);
    expect(bloc.state.index, 1);
    await bloc.close();
  });

  // Round 11i, P0-39 / 11j, P0-41: no separate first image any more; the
  // fingers are looked for on the page's cleaned 1200 px copy, the same
  // image for a camera shot and an import.
  test('round 11j, P0-41: fingers are looked for on the cleaned preview, right after it is made', () async {
    final calls = <String>[];
    String? on;
    when(
      () => proc.findFingers(any(), any(), workPath: any(named: 'workPath'), maskOut: any(named: 'maskOut'), priority: any(named: 'priority'), cancel: any(named: 'cancel')),
    ).thenAnswer((inv) async {
      calls.add('fingers');
      on = inv.namedArguments[#workPath] as String;
      return null;
    });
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
      calls.add('base');
      for (final k in [#previewPath, #outputPath]) {
        File(inv.namedArguments[k] as String)
          ..parent.createSync(recursive: true)
          ..writeAsBytesSync([1]);
      }
      return inv.namedArguments[#outputPath] as String;
    });
    final bloc = build();
    await settle();
    await enhance(bloc);
    await settle();
    expect(calls.take(2), ['base', 'fingers']);
    expect(on, bases.previewPath(page, card: false));
    await bloc.close();
  });

  test('round 11, P1-11: fingers are found on Enhance; Remove keeps the mask, Undo brings them back', () async {
    PageEditorBloc.fingersUndoShown = const Duration(milliseconds: 400);
    when(
      () => proc.findFingers(any(), any(), workPath: any(named: 'workPath'), maskOut: any(named: 'maskOut'), priority: any(named: 'priority'), cancel: any(named: 'cancel')),
    ).thenAnswer((inv) async {
      File(inv.namedArguments[#maskOut] as String)
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync([1]);
      return [
        [const Pt(0.5, 1), const Pt(0.6, 0.8), const Pt(0.7, 1)],
      ];
    });
    final bloc = build();
    await settle();
    await enhance(bloc);
    await settle();
    expect(bloc.state.currentFingers?.outline, hasLength(1));
    expect(bloc.state.edits.fingersRemoved, isFalse, reason: 'never automatic');

    bloc.add(const EditorFingersRemoved(remove: true));
    await settle();
    final mask = bloc.state.edits.fingerMaskPath!;
    expect(bloc.state.edits.fingersRemoved, isTrue);
    expect(p.isWithin(p.join(files.root.path, 'fingers'), mask), isTrue, reason: 'kept outside the temp folder');
    expect(File(mask).existsSync(), isTrue);
    expect(bloc.state.fingersUndoPage, page.id, reason: '"Fingers removed · Undo"');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(bloc.state.fingersUndoPage, isNull, reason: 'the chip goes after its time');

    bloc.add(const EditorFingersRemoved(remove: false));
    await settle();
    expect(bloc.state.edits.fingersRemoved, isFalse);

    // A new crop: the user placed the corners (P0-14), the old mask is gone.
    bloc.add(const EditorFingersRemoved(remove: true));
    await settle();
    expect(bloc.state.edits.fingersRemoved, isTrue);
    bloc.add(const EditorCornerMoved(0, Pt(0.12, 0.12)));
    await settle();
    expect(bloc.state.edits.cornersFixed, isTrue);
    expect(bloc.state.edits.fingersRemoved, isFalse);
    expect(bloc.state.edits.fingerMaskPath, isNull);
    await bloc.close();
  });
}
