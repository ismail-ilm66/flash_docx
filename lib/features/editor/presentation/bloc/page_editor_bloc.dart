import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:bloc_concurrency/bloc_concurrency.dart';
import 'package:equatable/equatable.dart';
import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/core/constants/sizes.dart';
import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/utils/jpeg_size.dart';
import 'package:flash_dox/core/utils/step_timer.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/editor/data/services/clean_base_service.dart';
import 'package:flash_dox/features/editor/data/services/page_finisher.dart';
import 'package:flash_dox/features/editor/data/services/page_render_service.dart';
import 'package:flash_dox/features/editor/data/services/preview_cache.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/features/editor/domain/quad_shape.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/editor/domain/snap_guide.dart';
import 'package:flash_dox/features/editor/presentation/editor_args.dart';
import 'package:flash_dox/features/photo/domain/face_locator.dart';
import 'package:flash_dox/features/scanner/data/draft_service.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flash_dox/features/scanner/domain/entities/scan_mode_rules.dart';
import 'package:flash_dox/features/scanner/domain/usecases/prepare_pages.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:injectable/injectable.dart';

part 'page_editor_event.dart';
part 'page_editor_state.dart';

/// Drives Adjust edges and Enhance. Keeps every page's edits in memory,
/// renders previews off-thread, and persists on [EditorSaveRequested].
@injectable
class PageEditorBloc extends Bloc<PageEditorEvent, PageEditorState> {
  PageEditorBloc(
    this._processor,
    this._files,
    this._createDocument,
    this._addPages,
    this._updatePages,
    this._logActivity,
    this._renderService,
    this._prepare,
    this._previews,
    this._bases,
    this._drafts,
    this._finisher,
    @factoryParam EditorArgs args,
  ) : super(
        PageEditorState(
          args: args,
          pages: args.pages,
          index: args.initialIndex,
        ),
      ) {
    on<EditorStarted>(_onStarted);
    on<EditorPageSelected>(_onPageSelected);
    on<EditorCornerMoved>(_onCornerMoved);
    on<EditorCornerDragEnded>(_onCornerDragEnded);
    on<EditorBlurryHidden>((e, emit) {
      emit(state.copyWith(blurryPages: {...state.blurryPages}..remove(e.pageId)));
    });
    on<EditorEnhanceClosed>((_, _) {
      // Back on Adjust edges: the crop may change, so stop preparing looks.
      _onEnhance = false;
      _prefetchCancel?.cancel();
    });
    on<EditorRotated>(_onRotated);
    on<EditorAutoEdgesRequested>(_onAutoEdges);
    on<EditorFilterChanged>(_onFilter);
    on<EditorBrightnessChanged>(_onBrightness);
    on<EditorContrastChanged>(_onContrast);
    on<EditorPenMarksToggled>(_onPenMarks);
    on<EditorLookReset>(_onLookReset);
    on<EditorPagesAdded>(_onPagesAdded);
    on<EditorPageArrived>(_onPageArrived);
    on<EditorPageDeleted>(_onPageDeleted);
    on<EditorPageRetaken>(_onRetaken);
    // Preview renders are debounced and restartable: a newer request cancels
    // the pending one, and the isolate queue keeps them serial.
    on<EditorPreviewRequested>(
      _onPreview,
      transformer: _debounceRestartable(
        const Duration(milliseconds: Limits.sliderDebounceMs),
      ),
    );
    on<EditorSaveRequested>(_onSave);
    on<EditorCropChanged>(_onCropChanged);
    on<EditorLookAppliedToAll>(_onApplyAll);
    on<EditorApplyAllUndone>(_onApplyAllUndo);
    on<EditorFilterThumbsRequested>(_onFilterThumbs);
    on<EditorSnapsRequested>(_onSnapsRequested);
    on<EditorStripThumbsRequested>(_onStripThumbs, transformer: droppable());
    on<EditorFingersRequested>(_onFingersRequested);
    on<EditorFaceFound>(_onFaceFound);
    on<EditorPhotoBoxFound>(_onPhotoBoxFound);
    on<EditorFingersRemoved>(_onFingersRemoved);
    on<EditorFingersChipHidden>((_, emit) => emit(state.copyWith(clearFingersUndo: true)));
    // Imports never passed the camera: their draft starts here.
    if (_keepsDraft) unawaited(_drafts.save(args.mode, args.pages));
    // Round 11b, P0-18: the pages still being prepared join as they're
    // ready.
    for (final p in args.pending) {
      p.page.then(
        (r) {
          if (!isClosed) add(EditorPageArrived(p.order, r?.page, blurry: r?.blurry ?? false));
        },
        onError: (Object _) {
          if (!isClosed) add(EditorPageArrived(p.order, null));
        },
      ).ignore();
    }
  }

  final ImageProcessor _processor;
  final FileStore _files;
  final CreateDocument _createDocument;
  final AddPages _addPages;
  final UpdatePages _updatePages;
  final LogActivity _logActivity;
  final PageRenderService _renderService;
  final PreparePages _prepare;
  final PreviewCache _previews;
  final CleanBaseService _bases;
  final DraftService _drafts;
  final PageFinisher _finisher;

  /// Set once the scan was saved or the user confirmed discarding it, so the
  /// editor screens pop without asking again.
  bool popAllowed = false;

  /// Round 7, P0-3: a new scan is kept as a draft while it's edited, so a
  /// killed app can continue it. Tool scans and added pages are not.
  bool get _keepsDraft => state.args.isNewDocument && state.args.tool == null;
  Timer? _draftTimer;

  /// The user confirmed "Discard": the draft and its photos go.
  void discardScan() {
    popAllowed = true;
    _draftTimer?.cancel();
    if (_keepsDraft) unawaited(_drafts.discard());
  }

  /// Round 7, P0-4: a page's blur banner shows once, for [blurryShown].
  @visibleForTesting
  static Duration blurryShown = const Duration(seconds: 4);
  final Map<String, Timer> _blurryTimers = {};

  @override
  void onChange(Change<PageEditorState> change) {
    super.onChange(change);
    final next = change.nextState;
    final cur = next.current;
    if (cur != null) _seen.add(cur.id);
    if (next.currentBlurry) {
      final id = next.current!.id;
      _blurryTimers[id] ??= Timer(blurryShown, () {
        if (!isClosed) add(EditorBlurryHidden(id));
      });
    }
    if (!_keepsDraft || popAllowed || identical(change.currentState.pages, change.nextState.pages)) return;
    // Corner drags change the pages many times a second: one write when
    // they rest.
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 400), _saveDraft);
  }

  void _saveDraft() {
    _draftTimer = null;
    if (popAllowed) return;
    unawaited(_drafts.save(state.args.mode, state.pages));
  }

  final Map<String, Quad> _shapeWarned = {};

  /// R2-16 §4.3: the first page (index) whose crop fails the shape check
  /// ([cropSaneOn] on its work copy's size), or null. Each crop is reported
  /// once: Next again with the same corners goes on, so a page the user has
  /// checked (a small receipt on a big photo) never blocks the scan.
  int? firstBadCrop() {
    for (final (i, p) in state.pages.indexed) {
      final crop = p.edits.crop;
      if (crop == null || _shapeWarned[p.id] == crop) continue;
      final size = jpegSize(_files.basePreviewPath(p.id, p.originalPath));
      if (size == null || cropSaneOn(crop, size.width, size.height)) continue;
      _shapeWarned[p.id] = crop;
      PerfLog.tagged('PAGE', {'page': i + 1, 'id': PerfLog.shortId(p.id), 'crop': 'bad_shape'});
      return i;
    }
    return null;
  }

  /// Round 11, P0-12: Enhance opens on the first page the first time, then
  /// on the page the user was on. Call just before opening it; Enhance
  /// starts at [enhanceEntry].
  int prepareEnhance() {
    // B23-9: a drag that never ended belongs to Adjust edges, not here.
    _dragFrom = null;
    final start = _enhanceVisited ? state.index : 0;
    _enhanceVisited = true;
    if (start != state.index) add(EditorPageSelected(start));
    return enhanceEntry = start;
  }

  bool _enhanceVisited = false;
  int enhanceEntry = 0;

  /// v1.4 B2-2: pages opened on Adjust edges in this editor (a Flash Magic
  /// page's yellow dot goes once it has been opened, at Next).
  final Set<String> _seen = {};

  /// Pages already reported at Next (`reportAdjustNext`).
  final Set<String> reportedAtNext = {};

  /// v1.4 B2-1 / B2-2: [page]'s corners before this editor (the ones
  /// detection found for a new page; the saved ones when editing).
  Quad? cropBefore(ScanPage page) =>
      page.detectedCrop ?? state.args.pages.where((p) => p.id == page.id).firstOrNull?.edits.crop;

  /// The corners moved by more than a hair (0.2 % of the photo).
  static bool cornersChanged(Quad? before, Quad? after) {
    if (before == null || after == null) return before != after;
    for (var i = 0; i < 4; i++) {
      final a = before.points[i];
      final b = after.points[i];
      if ((a.x - b.x).abs() > 0.002 || (a.y - b.y).abs() > 0.002) return true;
    }
    return false;
  }

  Timer? _fingersUndoTimer;

  @override
  Future<void> close() {
    _fingersUndoTimer?.cancel();
    for (final t in _rewarmTimers.values) {
      t.cancel();
    }
    _prefetchCancel?.cancel();
    for (final t in _blurryTimers.values) {
      t.cancel();
    }
    // A pending edit is written before the editor goes.
    if (_draftTimer?.isActive ?? false) {
      _draftTimer!.cancel();
      _saveDraft();
    }
    return super.close();
  }

  bool get holdsUnsavedScan =>
      state.args.isNewDocument || state.args.addingPages;
  bool get guardBack => holdsUnsavedScan && !popAllowed;

  static EventTransformer<E> _debounceRestartable<E>(Duration d) {
    return (events, mapper) => restartable<E>()(
      events.transform(_DebounceTransformer<E>(d)),
      mapper,
    );
  }

  // ---------- lifecycle ----------

  Future<void> _onStarted(
    EditorStarted e,
    Emitter<PageEditorState> emit,
  ) async {
    emit(state.copyWith(status: EditorStatus.loading, clearFailure: true));
    try {
      // Base previews: upright original, downscaled, no crop/filter. New
      // scans already have them from ingest; saved documents render them
      // here, current page first so the screen is usable straight away.
      final order = [
        if (state.current != null) state.current!,
        ...state.pages.where((p) => p.id != state.current?.id),
      ];
      var shown = false;
      for (final page in order) {
        if (isClosed) return;
        if (state.basePreviews.containsKey(page.id)) continue;
        final path = _files.basePreviewPath(page.id, page.originalPath);
        if (!File(path).existsSync()) {
          await _processor.render(
            page.originalPath,
            const PageEdits(filter: FilterType.original),
            size: RenderSize.preview,
            outputPath: path,
            jpegQuality: 85,
            priority: JobPriority.interactive,
          );
        }
        if (isClosed) return;
        emit(
          state.copyWith(
            basePreviews: {...state.basePreviews, page.id: path},
            status: shown ? null : EditorStatus.idle,
          ),
        );
        if (!shown) {
          shown = true;
          add(const EditorPreviewRequested());
        }
      }
      if (!shown) {
        emit(state.copyWith(status: EditorStatus.idle));
        add(const EditorPreviewRequested());
      }
      add(const EditorStripThumbsRequested());
    } catch (err) {
      emit(
        state.copyWith(
          status: EditorStatus.failed,
          failure: ImageProcessingFailure(err.toString()),
        ),
      );
    }
  }

  /// Every page's crop-only preview, so the Adjust strip never shows an
  /// uncropped photo (P0-3). The current page gets its own with each edit
  /// through [EditorPreviewRequested].
  Future<void> _onStripThumbs(EditorStripThumbsRequested e, Emitter<PageEditorState> emit) async {
    for (final page in [...state.pages]) {
      if (isClosed) return;
      final want = _files.quickPath(page.id, page.originalPath, page.edits);
      if (state.quickPreviews[page.id] == want) continue;
      try {
        final q = await _previews.quick(page, priority: page.id == state.current?.id ? JobPriority.interactive : JobPriority.background);
        if (isClosed) return;
        emit(_withQuick(page, q));
      } on Object catch (err) {
        debugPrint('[editor] strip thumb: $err');
      }
    }
  }

  void _onPageSelected(EditorPageSelected e, Emitter<PageEditorState> emit) {
    if (e.index < 0 || e.index >= state.pages.length) return;
    _dragFrom = null;
    emit(state.copyWith(index: e.index));
    add(const EditorPreviewRequested());
  }

  // ---------- edits ----------

  void _updateCurrent(
    Emitter<PageEditorState> emit,
    PageEdits Function(PageEdits) f, {
    bool preview = true,
  }) {
    final cur = state.current;
    if (cur == null) return;
    final pages = [...state.pages];
    pages[state.index] = cur.withEdits(f(cur.edits));
    emit(state.copyWith(pages: pages));
    if (preview) add(const EditorPreviewRequested());
  }

  // No render while the corners move or rest: a look takes ~5 s on a
  // Kirin 710 and can't be stopped once started, so renders for in-between
  // crops piled up (measured 15 Nov 2026). Enhance renders on Next.
  void _onCornerMoved(EditorCornerMoved e, Emitter<PageEditorState> emit) {
    _noteDragStart();
    _updateCurrent(
      emit,
      (ed) {
        final q = (ed.crop ?? Quad.full()).withPoint(
          e.corner,
          e.point.clamp01(),
        );
        // A bent or self-crossing shape is rejected: the corner stays put.
        if (!q.isConvex || q.area < 0.01) return ed;
        return _placed(ed, q);
      },
      preview: false,
    );
  }

  void _onCropChanged(EditorCropChanged e, Emitter<PageEditorState> emit) {
    final q = e.quad.clamp01();
    // A bent, crossed or mirrored shape is rejected: the crop stays put.
    if (!q.isConvex || q.area < 0.01) return;
    _noteDragStart();
    _updateCurrent(emit, (ed) => _placed(ed, q), preview: false);
  }

  /// The page's edits when the current corner or edge drag began, with
  /// that page's id (v1.4 B23-9: a drag cut off by a page change never
  /// sends its end, and an id-less `from` was put back on another page).
  ({String pageId, PageEdits edits})? _dragFrom;

  void _noteDragStart() {
    final cur = state.current;
    if (cur == null) return;
    if (_dragFrom != null && _dragFrom!.pageId != cur.id) _dragFrom = null;
    _dragFrom ??= (pageId: cur.id, edits: cur.edits);
  }

  /// Round 11i, P0-38: a touch that barely moved a corner (under 0.4 % of
  /// the photo, e.g. a swipe that started on a handle) changes nothing, so
  /// the page's finished result still fits. A real move: the page is
  /// finished again in the background a moment later, not when Enhance
  /// opens.
  void _onCornerDragEnded(EditorCornerDragEnded e, Emitter<PageEditorState> emit) {
    final drag = _dragFrom;
    _dragFrom = null;
    final cur = state.current;
    // B23-9: only this page's own start is ever put back.
    if (drag == null || cur == null || drag.pageId != cur.id) return;
    final from = drag.edits;
    final a = from.crop ?? Quad.full();
    final b = cur.edits.crop ?? Quad.full();
    final moved = [(a.tl, b.tl), (a.tr, b.tr), (a.br, b.br), (a.bl, b.bl)].map((p) => p.$1.distanceTo(p.$2)).reduce(math.max);
    if (moved < 0.004) {
      _updateCurrent(emit, (_) => from, preview: false);
      return;
    }
    PerfLog.step('adjust_edit', 0, page: state.index + 1, output: 'id=${PerfLog.shortId(cur.id)} corners moved ${(moved * 100).toStringAsFixed(1)}%');
    _rewarmSoon(state.current!);
    // Round 11m, P0-48: the new crop's placeholder now (light worker), so
    // Enhance can show it at once.
    add(const EditorPreviewRequested());
  }

  final Map<String, Timer> _rewarmTimers = {};

  /// How long after the finger lifts an edited page starts rendering.
  /// v1.5 Build 2.4.10: 0.5 s (was 1.5 s; the owner saw Enhance wait for a
  /// re-cropped page): a newer crop stops an outdated render even while it
  /// runs (see PageFinisher), so an early start wastes little.
  static const rewarmDelay = Duration(milliseconds: 500);

  /// Finishes [page] (as it is in a moment) on the background lane after
  /// the user stops editing it, so Enhance finds it done.
  void _rewarmSoon(ScanPage page) {
    _rewarmTimers[page.id]?.cancel();
    _rewarmTimers[page.id] = Timer(rewarmDelay, () {
      _rewarmTimers.remove(page.id);
      final now = state.pages.where((p) => p.id == page.id).firstOrNull;
      if (isClosed || now == null || !PageFinisher.covers(now.edits)) return;
      _finisher.finish(now, card: _card).then((_) {}, onError: (Object _) {}).ignore();
    });
  }

  /// Round 11: corners the user placed are kept exactly by the bent-page
  /// warp (P0-14). A new crop also makes an earlier finger mask wrong.
  static PageEdits _placed(PageEdits ed, Quad q) =>
      _withoutFingerMask(ed.copyWith(crop: q, cornersFixed: true));

  static PageEdits _withoutFingerMask(PageEdits ed) =>
      ed.fingerMaskPath == null && !ed.fingersRemoved ? ed : ed.copyWith(fingersRemoved: false, fingerMaskPath: null);

  final Set<String> _snapsInFlight = {};

  Future<void> _onSnapsRequested(
    EditorSnapsRequested e,
    Emitter<PageEditorState> emit,
  ) async {
    final cur = state.current;
    final base = state.basePreview;
    if (cur == null ||
        base == null ||
        state.snaps.containsKey(cur.id) ||
        !_snapsInFlight.add(cur.id)) {
      return;
    }
    try {
      final c = await _processor.snapCandidates(
        base,
        aspectHint: ScanModeRules.of(state.args.mode).aspectRatio,
      );
      if (!isClosed) emit(state.copyWith(snaps: {...state.snaps, cur.id: c}));
    } catch (err) {
      debugPrint('snap candidates failed: $err');
    } finally {
      _snapsInFlight.remove(cur.id);
    }
  }

  final Set<String> _thumbsInFlight = {};

  Future<void> _onFilterThumbs(
    EditorFilterThumbsRequested e,
    Emitter<PageEditorState> emit,
  ) async {
    final cur = state.current;
    if (cur == null) return;
    final outputs = _stripOutputs(cur);
    final key = outputs[FilterType.original]!;
    if (state.filterThumbs[cur.id]?[FilterType.original] == key ||
        !_thumbsInFlight.add(key)) {
      return;
    }
    try {
      // Round 11l, P0-46: on the light worker, so it doesn't wait for the
      // big image.
      if (!outputs.values.every((p) => File(p).existsSync())) {
        await _renderStrip(cur, outputs, priority: JobPriority.interactive);
      }
      if (!isClosed) {
        emit(
          state.copyWith(
            filterThumbs: {...state.filterThumbs, cur.id: outputs},
          ),
        );
      }
    } catch (err) {
      debugPrint('filter strip failed: $err');
    } finally {
      _thumbsInFlight.remove(key);
    }
  }

  /// Round 11l, P0-45: [p]'s six filter thumbnails, on the light worker
  /// and never waiting for heavy work: sketches of each filter from its
  /// cleaned copy (else its crop), its own filter from its finished
  /// thumbnail. Made once per crop: a page change finds them on disk.
  Future<void> _renderStrip(ScanPage p, Map<FilterType, String> outputs, {required JobPriority priority}) async {
    final clean = _bases.previewPath(p, card: _card);
    var raw = state.quickFor(p);
    if (raw == null || !File(raw).existsSync()) {
      raw = await _previews.quick(p, priority: priority);
    }
    final thumb = _finisher.thumbPath(p);
    await _processor.renderFilterStrip(
      File(clean).existsSync() ? clean : raw,
      rawPath: raw,
      finishedThumb: File(thumb).existsSync() ? (p.edits.filter, thumb) : null,
      outputs: outputs,
      priority: priority,
    );
  }

  Map<FilterType, String> _stripOutputs(ScanPage p) => {
    for (final f in filterChoices(fdMagic: FirebaseServices.instance.fdMagicFilterEnabled)) f: _files.stripPath(p.id, p.originalPath, p.edits, f),
  };

  void _onRotated(EditorRotated e, Emitter<PageEditorState> emit) {
    _updateCurrent(
      emit,
      (ed) => _withoutFingerMask(e.clockwise ? ed.rotateRight() : ed.rotateLeft()),
    );
    final cur = state.current;
    if (cur == null) return;
    // Round 11i, P0-38: logged, so a run shows why a page was redone; the
    // finished result is turned, not made again.
    PerfLog.step('adjust_edit', 0, page: state.index + 1, output: 'id=${PerfLog.shortId(cur.id)} turned to ${cur.edits.normalizedTurns}');
    if (!_onEnhance) _rewarmSoon(cur);
  }

  Future<void> _onAutoEdges(
    EditorAutoEdgesRequested e,
    Emitter<PageEditorState> emit,
  ) async {
    final cur = state.current;
    if (cur == null) return;
    // R2-16 §1.5: "Auto" means back to the detected edges: the crop the
    // import or capture found, at once. Corners are in the upright photo's
    // frame, which turning the page doesn't change, so they stay valid.
    final stored = cur.detectedCrop;
    if (stored != null) {
      PerfLog.tagged('DETECT', {'from': 'auto_button', 'src': 'stored', 'page': state.index + 1});
      _updateCurrent(emit, (ed) => _withoutFingerMask(ed.copyWith(crop: stored, cornersFixed: false)));
      return;
    }
    final rules = ScanModeRules.of(state.args.mode);
    // Detect on the work copy (the image the import detected on); corners
    // are normalised, so they apply to the original unchanged.
    final quad = await _processor.detectEdges(
      state.basePreview ?? cur.originalPath,
      snapAspectRatio: rules.aspectRatio,
      imported: cur.imported,
    );
    // The import's fallback: an imported picture with nothing found is the
    // whole picture; a camera photo gets the 5 % inset.
    final whole = quad == null && cur.imported && rules.aspectRatio == null;
    final pages = [...state.pages];
    pages[state.index] = cur.copyWith(edgesDetected: quad != null || whole);
    emit(state.copyWith(pages: pages));
    _updateCurrent(
      emit,
      (ed) => _withoutFingerMask(ed.copyWith(crop: quad ?? (whole ? Quad.full() : Quad.full(inset: 0.05)), cornersFixed: false)),
    );
  }

  void _onFilter(EditorFilterChanged e, Emitter<PageEditorState> emit) {
    final cur = state.current;
    if (cur != null) _lookChanged.add(cur.id);
    _beforeApplyAll = null;
    if (cur != null && cur.edits.filter != e.filter) {
      FirebaseServices.instance.event(UsageEvent.filterSelected, {'filter': _snake(e.filter.name)});
    }
    _updateCurrent(emit, (ed) => ed.copyWith(filter: e.filter));
  }

  /// `fdMagic` → `fd_magic` (analytics values).
  static String _snake(String s) => s.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]!.toLowerCase()}');

  /// Pages whose filter the user changed on Enhance: their next image is a
  /// quick 1200 px run on the cleaned copy (the full run follows). Any other
  /// page waits for its one finished run (round 11l, P0-45).
  final Set<String> _lookChanged = {};

  /// Each page's look before the last Apply to all, for Undo (B21-6).
  Map<String, PageEdits>? _beforeApplyAll;

  /// v1.4 B21-6: Apply to all (the snackbar after a filter, or the button
  /// at the start of the filter strip): the current page's look goes to
  /// every page, once. Look changes otherwise stay on their page.
  void _onApplyAll(EditorLookAppliedToAll e, Emitter<PageEditorState> emit) {
    final cur = state.current;
    if (cur == null || state.pages.length < 2) return;
    _beforeApplyAll = {for (final pg in state.pages) pg.id: pg.edits};
    final pages = [
      for (final pg in state.pages)
        pg.id == cur.id ||
                (pg.edits.filter == cur.edits.filter &&
                    pg.edits.brightness == cur.edits.brightness &&
                    pg.edits.contrast == cur.edits.contrast &&
                    pg.edits.penMarks == cur.edits.penMarks)
            ? pg
            : pg.withEdits(pg.edits.applyLook(cur.edits)),
    ];
    _lookChanged.addAll(pages.map((p) => p.id));
    emit(state.copyWith(pages: pages));
    add(const EditorPreviewRequested());
  }

  void _onApplyAllUndo(EditorApplyAllUndone e, Emitter<PageEditorState> emit) {
    final before = _beforeApplyAll;
    if (before == null) return;
    _beforeApplyAll = null;
    final pages = [
      for (final pg in state.pages)
        switch (before[pg.id]) {
          final ed? when ed != pg.edits => pg.withEdits(pg.edits.applyLook(ed)),
          _ => pg,
        },
    ];
    _lookChanged.addAll(pages.map((p) => p.id));
    emit(state.copyWith(pages: pages));
    add(const EditorPreviewRequested());
  }

  void _onBrightness(EditorBrightnessChanged e, Emitter<PageEditorState> emit) {
    _updateCurrent(
      emit,
      (ed) => ed.copyWith(brightness: e.value),
      preview: false,
    );
  }

  void _onPenMarks(EditorPenMarksToggled e, Emitter<PageEditorState> emit) {
    final cur = state.current;
    if (cur == null) return;
    _lookChanged.add(cur.id);
    _updateCurrent(emit, (ed) => ed.copyWith(penMarks: e.on));
  }

  void _onContrast(EditorContrastChanged e, Emitter<PageEditorState> emit) {
    _updateCurrent(
      emit,
      (ed) => ed.copyWith(contrast: e.value),
      preview: false,
    );
  }

  /// Reset (P1-1): filter and sliders back to the mode default on this
  /// page; the crop is left alone.
  void _onLookReset(EditorLookReset e, Emitter<PageEditorState> emit) {
    PageEdits reset(PageEdits ed) =>
        ed.copyWith(filter: state.defaultFilter, brightness: 0, contrast: 0, penMarks: false);
    if (state.current != null) _lookChanged.add(state.current!.id);
    _beforeApplyAll = null;
    _updateCurrent(emit, reset);
  }

  void _onPagesAdded(EditorPagesAdded e, Emitter<PageEditorState> emit) {
    if (e.pages.isEmpty) return;
    final start = state.pages.length;
    final pages = [
      ...state.pages,
      for (final (i, pg) in e.pages.indexed) pg.copyWith(order: start + i),
    ];
    emit(state.copyWith(pages: pages, index: start));
    // Builds base previews for the new pages, then the current preview and
    // the strip thumbnails.
    add(EditorStarted(state.args));
  }

  /// Round 11b, P0-18: a page prepared after Adjust edges opened goes to
  /// its place in the scan; the page on screen stays on screen.
  void _onPageArrived(EditorPageArrived e, Emitter<PageEditorState> emit) {
    _dragFrom = null;
    final left = math.max(0, state.pendingPages - 1);
    final page = e.page;
    if (page == null) {
      // Nothing could be read at all: say so instead of a ring forever.
      final none = left == 0 && state.pages.isEmpty;
      emit(state.copyWith(
        pendingPages: left,
        status: none ? EditorStatus.failed : null,
        failure: none ? const ImageProcessingFailure('no readable photos') : null,
      ));
      return;
    }
    final at = state.pages.indexWhere((p) => p.order > e.order);
    final pos = at < 0 ? state.pages.length : at;
    final pages = [...state.pages]..insert(pos, page.copyWith(order: e.order));
    final index = state.pages.isEmpty ? 0 : (pos <= state.index ? state.index + 1 : state.index);
    emit(state.copyWith(
      pages: pages,
      index: index,
      pendingPages: left,
      blurryPages: e.blurry ? {...state.blurryPages, page.id} : null,
    ));
    // Its base preview (made by ingest), then the strip thumbnails (not
    // while saving: Done is waiting for this page).
    if (state.status != EditorStatus.saving) add(EditorStarted(state.args));
  }

  void _onPageDeleted(EditorPageDeleted e, Emitter<PageEditorState> emit) {
    _dragFrom = null;
    if (state.pages.isEmpty) return;
    final gone = state.pages[state.index];
    PerfLog.step('adjust_edit', 0, page: state.index + 1, output: 'id=${PerfLog.shortId(gone.id)} deleted');
    // Its cleaned base isn't needed any more if it hasn't started.
    _finisher.cancel(gone.id);
    final pages = [...state.pages]..removeAt(state.index);
    emit(
      state.copyWith(
        pages: pages,
        index: state.index.clamp(0, pages.isEmpty ? 0 : pages.length - 1),
      ),
    );
    if (pages.isNotEmpty) add(const EditorPreviewRequested());
  }

  Future<void> _onRetaken(
    EditorPageRetaken e,
    Emitter<PageEditorState> emit,
  ) async {
    final cur = state.current;
    if (cur == null) return;
    emit(state.copyWith(status: EditorStatus.loading));
    try {
      // P0-3: the same pipeline as every new photo (orientation, detection
      // in the guide area, card auto-orientation), for this page's id and
      // side. The page keeps its place, side and chosen look.
      final r = await _prepare(
        [e.newOriginalPath],
        mode: state.args.mode,
        sides: [cur.side],
        fallbacks: [e.guide],
        captures: [e.capture],
        ids: [cur.id],
        copySource: false,
      );
      final fresh = r.fold(
        (f) => throw StateError('$f'),
        (pages) => pages.single,
      );
      final replaced = cur
          .copyWith(
            originalPath: fresh.originalPath,
            edgesDetected: fresh.edgesDetected,
          )
          .withEdits(
            fresh.edits.copyWith(
              filter: cur.edits.filter,
              brightness: cur.edits.brightness,
              contrast: cur.edits.contrast,
            ),
          );
      final pages = [...state.pages];
      pages[state.index] = replaced;
      final base = Map<String, String>.from(state.basePreviews)..remove(cur.id);
      emit(
        state.copyWith(
          pages: pages,
          basePreviews: base,
          status: EditorStatus.idle,
          // A new shot: the blur notice was about the old one.
          blurryPages: {...state.blurryPages}..remove(cur.id),
        ),
      );
      add(EditorStarted(state.args));
    } catch (err) {
      emit(
        state.copyWith(
          status: EditorStatus.failed,
          failure: ImageProcessingFailure(err.toString()),
        ),
      );
    }
  }

  // ---------- preview ----------

  CancelToken? _lookCancel;
  CancelToken? _prefetchCancel;

  /// Enhance is on screen (set by its first preview request, cleared when
  /// it closes). On Adjust edges nothing heavy runs (round 6, P0-2): the
  /// crop may still change, and a started render can't be stopped.
  bool _onEnhance = false;

  /// ID / passport pages are cleaned at the ID colour strength.
  bool get _card => state.args.mode != ScanMode.document && state.args.mode != ScanMode.photo;

  Future<void> _onPreview(
    EditorPreviewRequested e,
    Emitter<PageEditorState> emit,
  ) async {
    _prefetchCancel?.cancel();
    if (e.forEnhance && !_onEnhance) unawaited(_enhanceTimer.start(state.pages.length));
    if (e.forEnhance) _onEnhance = true;
    final cur = state.current;
    if (cur == null) return;
    if (!_onEnhance) {
      // Adjust edges: just this crop's placeholder for the strip.
      if (state.quickFor(cur) != null) return;
      try {
        final q = await _previews.quick(cur);
        if (!isClosed) emit(_withQuick(cur, q));
      } on Object catch (err) {
        debugPrint('[editor] quick preview: $err');
      }
      return;
    }
    final key = PageEditorState._previewKey(cur);
    if (!state.enhancePreviews.containsKey(key)) {
      if (!await _showCurrent(cur, key, emit)) return;
    }
    add(EditorFingersRequested(cur.id));
    _checkFace(cur);
    _checkPhotoBox(cur);
    await _prefetchNeighbours(emit);
  }

  final Set<String> _faceChecked = {};

  /// R2-16 §2a: the R2-10 B face check, once per page when Enhance first
  /// shows it, after its image is on screen: on its 600 px crop (light
  /// worker) and ML Kit, never in the way of Adjust edges. Only a Document
  /// page still on Auto that the user hasn't given a filter.
  ///
  /// v1.5 Build 2.4.19 (owner's phone, 31 Dec): a page cropped to a bank /
  /// ID card's shape ([cardShaped]) takes Card too, without a face: the
  /// back of an ID card stayed on Auto, whose text clean bleached its
  /// coloured print.
  void _checkFace(ScanPage cur) {
    if (state.args.mode != ScanMode.document || cur.edits.filter != FilterType.auto || _lookChanged.contains(cur.id)) return;
    if (!_faceChecked.add(cur.id)) return;
    unawaited(() async {
      try {
        final crop = state.quickFor(cur) ?? await _previews.quick(cur, priority: JobPriority.background);
        final size = jpegSize(crop);
        if (size != null && cardShaped(size.width, size.height)) {
          if (!isClosed) add(EditorFaceFound(cur.id, cardShape: true));
          return;
        }
        if (await _prepare.faceOnPage(cur.id, crop) && !isClosed) add(EditorFaceFound(cur.id));
      } on Object catch (err) {
        debugPrint('[editor] face check: $err');
      }
    }());
  }

  /// A bank / ID card (ISO ID-1, 85.6 × 54 mm = 1.586) cropped with a
  /// little slant either way, in either orientation. 31 Dec: the owner's
  /// ID card pages measured 1.56–1.57; a printed box 1.39–1.49, text pages
  /// 1.29–1.41 (A4 landscape 1.414), a US business card 1.75.
  static const double kCardShapeMin = 1.54;
  static const double kCardShapeMax = 1.64;

  static bool cardShaped(int w, int h) {
    if (w <= 0 || h <= 0) return false;
    final r = math.max(w, h) / math.min(w, h);
    return r >= kCardShapeMin && r <= kCardShapeMax;
  }

  final Set<String> _photoChecked = {};

  /// v1.5 (owner's phone, 30 Dec): where the photo is on an ID colour page
  /// (a card or passport), once per crop and turn, when Enhance first shows
  /// it: ML Kit on its crop, after its image is on screen. ID colour then
  /// lifts shadows off the card without fading the photo.
  void _checkPhotoBox(ScanPage cur) {
    if (cur.edits.filter != FilterType.idColor || cur.edits.currentPhotoBox != null) return;
    final sig = cur.edits.geometrySig;
    if (!_photoChecked.add('${cur.id}@$sig')) return;
    unawaited(() async {
      try {
        final crop = state.quickFor(cur) ?? await _previews.quick(cur, priority: JobPriority.background);
        final box = await _prepare.photoBoxOnPage(cur.id, crop);
        if (box != null && !isClosed) add(EditorPhotoBoxFound(cur.id, box, sig));
      } on Object catch (err) {
        debugPrint('[editor] photo box: $err');
      }
    }());
  }

  void _onPhotoBoxFound(EditorPhotoBoxFound e, Emitter<PageEditorState> emit) {
    final i = state.pages.indexWhere((p) => p.id == e.pageId);
    if (i < 0) return;
    final page = state.pages[i];
    // The crop or turn changed meanwhile: that box no longer fits.
    if ((page.edits.geometrySig - e.geometrySig).abs() > 1e-5) return;
    final pages = [...state.pages];
    pages[i] = page.withEdits(page.edits.copyWith(photoBox: [...e.box, e.geometrySig]));
    emit(state.copyWith(pages: pages));
    if (i == state.index) add(const EditorPreviewRequested());
  }

  void _onFaceFound(EditorFaceFound e, Emitter<PageEditorState> emit) {
    final i = state.pages.indexWhere((p) => p.id == e.pageId);
    if (i < 0) return;
    final page = state.pages[i];
    // The user picked a filter meanwhile: theirs stays.
    if (page.edits.filter != FilterType.auto || _lookChanged.contains(page.id)) return;
    FacePicks.pages.add(page.id);
    if (e.cardShape) FacePicks.cardShape.add(page.id);
    final pages = [...state.pages];
    pages[i] = page.withEdits(page.edits.copyWith(filter: FilterType.idColor));
    emit(state.copyWith(pages: pages));
    if (i == state.index) add(const EditorPreviewRequested());
  }

  /// The filtered look of [cur] (round 11i, P0-39):
  /// 1. finished (made while shooting or by the prefetch) or shown before:
  ///    from disk at once, no filter work;
  /// 2. the page's cleaned base is ready (a filter tap): one 1200 px run of
  ///    the filter on its preview copy, now; the full run follows later;
  /// 3. otherwise the page's crop stays on screen ("Enhancing…") while its
  ///    one full run is moved to the front; Enhance shows its 1200 px copy.
  /// False when superseded or failed.
  Future<bool> _showCurrent(
    ScanPage cur,
    String key,
    Emitter<PageEditorState> emit,
  ) async {
    final sw = StepTimer('enhance filter change → ${cur.edits.filter.name}');
    // Round 11h, P0-37: the finished result's 1200 px image (made while
    // shooting or by the prefetch), else an earlier quick image.
    final finished = _files.lookPath(cur.id, cur.originalPath, cur.edits);
    final quick = _files.quickLookPath(cur.id, cur.originalPath, cur.edits);
    final onDisk = File(finished).existsSync() ? finished : quick;
    if (File(onDisk).existsSync()) {
      _addLook(emit, cur, key, onDisk);
      sw
        ..lap('shown from disk')
        ..report();
      return true;
    }
    emit(state.copyWith(rendering: true));
    // Round 11n, P0-50: a look for an older choice stops even if running.
    _lookCancel?.abort();
    final token = _lookCancel = CancelToken();
    try {
      final String out;
      if (!CleanBaseService.covers(cur.edits)) {
        // The raw page (Original) or a passport photo: no cleaned base.
        out = await _renderLook(cur, cancel: token);
        sw.lap('look (queue + worker)');
      } else {
        final preview = _bases.previewPath(cur, card: _card);
        if (File(preview).existsSync() && _lookChanged.contains(cur.id)) {
          out = await _renderLookFromClean(cur, cancel: token);
          sw.lap('look from cleaned base (queue + worker)');
        } else {
          // Its crop at once (Adjust edges made it), under "Enhancing…".
          if (state.quickFor(cur) == null) {
            try {
              final q = await _previews.quick(cur);
              if (!isClosed) emit(_withQuick(cur, q));
            } on Object catch (err) {
              debugPrint('[editor] quick preview: $err');
            }
          }
          final done = await _finisher.finish(cur, card: _card, priority: JobPriority.interactive);
          if (isClosed) return false;
          sw.lap('finished (queue + worker)');
          out = done.look ?? await _renderLookFromClean(cur, cancel: token);
        }
      }
      if (isClosed) return false;
      _addLook(emit, cur, key, out);
      sw.report();
      debugPrint(
        '[perf] enhance filter ${cur.edits.filter.name} in ${sw.elapsedMs} ms',
      );
      PerfLog.step('filter_change', sw.elapsedMs, page: state.index + 1, output: cur.edits.filter.name);
      return true;
    } on JobCancelled {
      // Superseded by a newer request; it will set `rendering` itself.
      return false;
    } catch (err) {
      if (!isClosed) {
        emit(
          state.copyWith(
            rendering: false,
            failure: ImageProcessingFailure(err.toString()),
          ),
        );
      }
      return false;
    }
  }

  /// The next and previous pages' looks, so a swipe lands on the filtered
  /// page (an "All N pages" change included), then every other page's
  /// cleaned base, so Done and Share find them ready. Background lane,
  /// after a short pause so quick filter taps don't wait behind them.
  Future<void> _prefetchNeighbours(Emitter<PageEditorState> emit) async {
    final token = _prefetchCancel = CancelToken();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final i0 = state.index;
    // Round 11h, P0-37: the page on screen first (its one full run at the
    // export size), then its neighbours, then the rest.
    final order = [
      if (i0 >= 0 && i0 < state.pages.length) i0,
      for (final i in [i0 + 1, i0 - 1]) if (i >= 0 && i < state.pages.length) i,
      for (var i = 0; i < state.pages.length; i++) if ((i - i0).abs() > 1) i,
    ];
    for (final i in order) {
      if (token.isCancelled || emit.isDone || isClosed) return;
      if (i >= state.pages.length) return;
      final p = state.pages[i];
      final neighbour = (i - i0).abs() == 1;
      try {
        if (!PageFinisher.covers(p.edits)) {
          if (!neighbour) continue;
          final key = PageEditorState._previewKey(p);
          if (state.enhancePreviews.containsKey(key)) continue;
          final onDisk = _files.lookPath(p.id, p.originalPath, p.edits);
          final out = File(onDisk).existsSync()
              ? onDisk
              : await _renderLook(p, priority: JobPriority.background, cancel: token);
          if (isClosed) return;
          _addLook(emit, p, key, out, settled: false);
          continue;
        }
        // One filter run per page and look, shared with the scan's
        // pipeline-ahead, the viewer and Share; Enhance shows its 1200 px
        // copy. Not stopped by a new request here (others may wait for it).
        final done = await _finisher.finish(p, card: _card);
        // Round 11i, P0-39: its filter thumbnails too, so moving to it runs
        // nothing.
        final strip = _stripOutputs(p);
        if (!token.isCancelled && !isClosed && !strip.values.every((f) => File(f).existsSync())) {
          await _renderStrip(p, strip, priority: JobPriority.background);
        }
        if (!neighbour || token.isCancelled || isClosed) continue;
        final key = PageEditorState._previewKey(p);
        if (state.enhancePreviews.containsKey(key) || done.look == null) continue;
        _addLook(emit, p, key, done.look!, settled: false);
      } on JobCancelled {
        if (token.isCancelled) return;
      } catch (err) {
        debugPrint('[editor] prefetch: $err');
      }
    }
    // v1.4 B11-4: every page's look is ready.
    if (!token.isCancelled && !isClosed && state.pages.every((p) => !PageFinisher.covers(p.edits) || _finisher.ready(p) != null)) {
      unawaited(_enhanceTimer.allReady());
    }
  }

  final _enhanceTimer = EnhanceTimer();

  // ---------- fingers (round 11, P1-11) ----------

  /// Document pages only: an ID card, passport or passport photo would put
  /// a face at risk.
  bool _fingersApply(ScanPage p) => state.args.mode == ScanMode.document && p.edits.isDocumentPage;

  final Set<String> _fingersInFlight = {};

  Future<void> _onFingersRequested(EditorFingersRequested e, Emitter<PageEditorState> emit) async {
    final page = state.pages.where((p) => p.id == e.pageId).firstOrNull;
    if (page == null || !_fingersApply(page)) return;
    final key = PageEditorState.fingerKey(page);
    if (state.fingers.containsKey(key) || !_fingersInFlight.add(key)) return;
    try {
      // Round 11m, P0-49: found in the job that made the page's cleaned
      // base; only a page made another way (Original filter, an older
      // scan) is looked at here.
      final clean = _bases.previewPath(page, card: _card);
      final known = PageFinisher.readOutline(FileStore.fingerOutlineFor(clean));
      if (known != null) {
        emit(state.copyWith(fingers: {...state.fingers, key: known.isEmpty ? null : (maskPath: FileStore.fingerMaskFor(clean), outline: known)}));
        return;
      }
      final mask = _files.fingerMaskTempPath(page.id, page.originalPath, page.edits);
      // Round 11d, P0-24: on the page's 1200 px copy made while shooting
      // when there's no work image yet (no decode of the camera photo).
      final work = _files.workPath(page.id, page.originalPath, page.edits);
      final warmed = _bases.previewPath(page, card: _card);
      final outline = await _processor.findFingers(
        page.originalPath,
        page.edits,
        workPath: !File(work).existsSync() && File(warmed).existsSync() ? warmed : work,
        maskOut: mask,
        priority: JobPriority.interactive,
      );
      // Round 11j, P1-23: how many were found, and on what page source.
      final source = PerfLog.pageSource(page.id);
      PerfLog.step(
        'fingers_found',
        0,
        page: PerfLog.pageNumber(page.id) ?? state.pages.indexOf(page) + 1,
        output: 'found=${outline?.length ?? 0}${source == null ? '' : ' source=$source'}',
      );
      if (isClosed) return;
      emit(state.copyWith(fingers: {...state.fingers, key: outline == null ? null : (maskPath: mask, outline: outline)}));
    } on Object catch (err) {
      debugPrint('[editor] fingers: $err');
    } finally {
      _fingersInFlight.remove(key);
    }
  }

  /// Remove fills the fingers with paper on the page as filtered now (and
  /// after any later filter change); Undo brings them back. Never
  /// automatic, and only for this page ("All pages" leaves them alone).
  Future<void> _onFingersRemoved(EditorFingersRemoved e, Emitter<PageEditorState> emit) async {
    final cur = state.current;
    if (cur == null) return;
    _fingersUndoTimer?.cancel();
    if (!e.remove) {
      _updateCurrent(emit, (ed) => ed.copyWith(fingersRemoved: false));
      emit(state.copyWith(clearFingersUndo: true));
      return;
    }
    final find = state.currentFingers;
    if (find == null) return;
    final key = PageEditorState.fingerKey(cur);
    final kept = await _files.keepFingerMask(cur.id, find.maskPath);
    // The crop changed (or another page is open) meanwhile: that mask is
    // not this page's any more.
    final now = state.current;
    if (isClosed || now == null || now.id != cur.id || PageEditorState.fingerKey(now) != key) return;
    _updateCurrent(emit, (ed) => ed.copyWith(fingersRemoved: true, fingerMaskPath: kept));
    emit(state.copyWith(fingersUndoPage: cur.id));
    _fingersUndoTimer = Timer(fingersUndoShown, () {
      if (!isClosed) add(const EditorFingersChipHidden());
    });
  }

  @visibleForTesting
  static Duration fingersUndoShown = const Duration(seconds: 4);

  Future<String> _renderLookFromClean(
    ScanPage p, {
    JobPriority priority = JobPriority.interactive,
    CancelToken? cancel,
  }) => _processor.renderLookFromClean(
    _bases.previewPath(p, card: _card),
    p.edits,
    // Round 11h: the quick image has its own name; the finished result's
    // (the export pixels, shrunk) is `lookPath`.
    outputPath: _files.quickLookPath(p.id, p.originalPath, p.edits),
    autoPath: _files.autoBasePath(p.id, p.originalPath, p.edits),
    priority: priority,
    cancel: cancel,
  );

  Future<String> _renderLook(
    ScanPage p, {
    JobPriority priority = JobPriority.interactive,
    CancelToken? cancel,
  }) => _processor.renderLook(
    p.originalPath,
    p.edits,
    workPath: _files.workPath(p.id, p.originalPath, p.edits),
    outputPath: _files.lookPath(p.id, p.originalPath, p.edits),
    autoBasePath: _files.autoBasePath(p.id, p.originalPath, p.edits),
    priority: priority,
    cancel: cancel,
  );

  /// Every look is kept (at most one per filter and crop), so going back to
  /// a filter is instant. [settled]: the current page's render is done.
  void _addLook(
    Emitter<PageEditorState> emit,
    ScanPage p,
    String key,
    String path, {
    bool settled = true,
  }) {
    _previews.remember(p.id, path);
    if (p.id == state.current?.id) _enhanceTimer.firstShown();
    emit(
      state.copyWith(
        enhancePreviews: {...state.enhancePreviews, key: path},
        rendering: settled ? false : null,
      ),
    );
  }

  PageEditorState _withQuick(ScanPage p, String path) => state.copyWith(
    quickPreviews: {...state.quickPreviews, p.id: path},
    quickShapes: {...state.quickShapes, p.id: PageEditorState.shapeOf(p)},
  );


  // ---------- save ----------

  Future<void> _onSave(
    EditorSaveRequested e,
    Emitter<PageEditorState> emit,
  ) async {
    if (state.pages.isEmpty) return;
    emit(state.copyWith(status: EditorStatus.saving, clearFailure: true));
    // Round 11j follow-up: Next no longer waits for imported pages still
    // being prepared; Done does, so every page is saved.
    if (state.pendingPages > 0) {
      await stream.firstWhere((s) => s.pendingPages == 0);
      if (isClosed) return;
    }
    final args = state.args;
    var pages = [
      for (final (i, pg) in state.pages.indexed) pg.copyWith(order: i),
    ];
    // Editing a saved document: a retaken page's new original is still in the
    // draft folder (unused files there go on next launch). Move it into the
    // document first.
    if (!args.isNewDocument && !args.addingPages) {
      try {
        pages = [
          for (final pg in pages)
            _files.isInDoc(args.documentId!, pg.originalPath)
                ? pg
                : pg.copyWith(
                    documentId: args.documentId!,
                    originalPath: await _files.adoptOriginal(
                      sourcePath: pg.originalPath,
                      docId: args.documentId!,
                      pageId: pg.id,
                    ),
                  ),
        ];
      } catch (err) {
        emit(
          state.copyWith(
            status: EditorStatus.failed,
            failure: StorageFailure(err.toString()),
          ),
        );
        return;
      }
    }
    if (args.magic) {
      final shown = state.current?.id;
      if (shown != null) _seen.add(shown);
      // v1.4 B2-2: dots go from pages opened here; a page Magic finished
      // by itself whose corners the user moved counts as corrected.
      var corrected = 0;
      pages = [
        for (final pg in pages)
          () {
            final before = args.pages.where((p) => p.id == pg.id).firstOrNull;
            if (before != null && before.detectSrc == 'models' && !before.needsCheck && cornersChanged(before.edits.crop, pg.edits.crop)) corrected++;
            return pg.needsCheck && _seen.contains(pg.id) ? pg.copyWith(needsCheck: false) : pg;
          }(),
      ];
      if (corrected > 0) FirebaseServices.instance.event(UsageEvent.magicCorrected, {'pages': corrected});
    }
    final result = args.isNewDocument
        ? await _createDocument(mode: args.mode, pages: pages)
        : args.addingPages
        ? (await _addPages(args.documentId!, pages)).map((_) => null)
        : (await _updatePages(pages, keepMagic: args.magic)).map((_) => null);

    await result.fold(
      (f) async =>
          emit(state.copyWith(status: EditorStatus.failed, failure: f)),
      (doc) async {
        if (args.isNewDocument) FirebaseServices.instance.event(UsageEvent.scanCompleted);
        final docId = doc?.id ?? args.documentId!;
        if (!args.isNewDocument && !args.addingPages) {
          await _logActivity(docId, ActivityType.edited);
        }
        popAllowed = true;
        _draftTimer?.cancel();
        if (_keepsDraft) unawaited(_drafts.finished());
        // Round 11, P0-7: the viewer shows Enhance's images at once while
        // the display images are made.
        for (final pg in pages) {
          final shown = state.exactPreviewFor(pg);
          if (shown != null && PreviewCache.lookCovers(pg.edits)) _previews.handOff(pg.id, pg.edits, shown);
        }
        emit(
          state.copyWith(status: EditorStatus.saved, savedDocumentId: docId),
        );
        // Warm caches in the background; the viewer shows originals until then.
        unawaited(
          _renderService
              .ensureCachesFor(docId)
              .catchError(
                (Object e) => debugPrint('cache warm failed: $e'),
              ),
        );
        // A new scan gets a smart-name suggestion (feature 3).
        // Round 11c: no automatic text recognition after a scan; the
        // smart name comes after Extract text (OcrCubit).
      },
    );
  }
}

/// Simple debounce transformer for events.
class _DebounceTransformer<E> extends StreamTransformerBase<E, E> {
  _DebounceTransformer(this.duration);
  final Duration duration;

  @override
  Stream<E> bind(Stream<E> stream) {
    late StreamController<E> ctrl;
    Timer? timer;
    E? last;
    StreamSubscription<E>? sub;
    ctrl = StreamController<E>(
      onListen: () {
        sub = stream.listen(
          (e) {
            last = e;
            timer?.cancel();
            timer = Timer(duration, () {
              if (last != null) ctrl.add(last as E);
            });
          },
          onError: ctrl.addError,
          onDone: () {
            timer?.cancel();
            ctrl.close();
          },
        );
      },
      onCancel: () {
        timer?.cancel();
        return sub?.cancel();
      },
    );
    return ctrl.stream;
  }
}

/// v1.4 B11-4: the measurement the owner asked for, for a 15-page scan on
/// the Huawei: `[FD-ENH] at=start|first|all ms= pages= free_mb= rss_mb=`
/// (Enhance opened → the page on screen shows → every page is ready). The
/// per-page `[FD-PERF] step=finish` lines give decode, filter, thumb and
/// save.
class EnhanceTimer {
  Stopwatch? _clock;
  int _pages = 0;
  bool _first = false;
  bool _all = false;

  Future<void> start(int pages) async {
    _clock = Stopwatch()..start();
    _pages = pages;
    await _log('start');
  }

  void firstShown() {
    if (_clock == null || _first) return;
    _first = true;
    unawaited(_log('first'));
  }

  Future<void> allReady() async {
    if (_clock == null || _all) return;
    _all = true;
    await _log('all');
  }

  Future<void> _log(String at) async {
    if (!PerfLog.enabled) return;
    final ms = _clock?.elapsedMilliseconds ?? 0;
    final free = getIt.isRegistered<DeviceProfile>() ? await getIt<DeviceProfile>().freeBytes() : null;
    PerfLog.tagged('ENH', {
      'at': at,
      'ms': ms,
      'pages': _pages,
      'free_mb': free == null ? '-' : free >> 20,
      'rss_mb': ProcessInfo.currentRss >> 20,
    });
  }
}
