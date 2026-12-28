import 'dart:async';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:equatable/equatable.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/utils/jpeg_size.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/editor/data/services/page_finisher.dart';
import 'package:flash_dox/features/editor/data/services/page_render_service.dart';
import 'package:flash_dox/features/magic/presentation/magic_args.dart';
import 'package:flash_dox/features/scanner/data/draft_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// A page's place on the magic screen. Each step is reached only when its
/// work really ended (B2-2 "Steps").
enum MagicStep { edges, straighten, clean, done }

class MagicItem extends Equatable {
  const MagicItem({this.page, this.step = MagicStep.edges, this.photo, this.photoSize, this.cleaned, this.thumb, this.failed = false, this.dropped = false});

  final ScanPage? page;
  final MagicStep step;

  /// The upright 1000 px work copy and its size (the photo in the card).
  final String? photo;
  final Size? photoSize;

  /// The finished page (Enhance's look, else the export) and thumbnail.
  final String? cleaned;
  final String? thumb;

  /// It failed or took over 20 s: classic crop, Auto look, to be checked.
  final bool failed;

  /// The picture couldn't be read at all (left out, as a normal scan does).
  final bool dropped;

  MagicItem copyWith({ScanPage? page, MagicStep? step, String? photo, Size? photoSize, String? cleaned, String? thumb, bool? failed, bool? dropped}) => MagicItem(
    page: page ?? this.page,
    step: step ?? this.step,
    photo: photo ?? this.photo,
    photoSize: photoSize ?? this.photoSize,
    cleaned: cleaned ?? this.cleaned,
    thumb: thumb ?? this.thumb,
    failed: failed ?? this.failed,
    dropped: dropped ?? this.dropped,
  );

  @override
  List<Object?> get props => [page, step, photo, photoSize, cleaned, thumb, failed, dropped];
}

enum MagicPhase { working, saving, saved, failed }

class MagicState extends Equatable {
  const MagicState({required this.items, this.current = 0, this.phase = MagicPhase.working, this.slow = false, this.showNow = false, this.documentId, this.openPageId, this.notice = false});

  final List<MagicItem> items;
  final int current;
  final MagicPhase phase;

  /// The current page has taken over 4 s ("Large photo, almost done…").
  final bool slow;

  /// 4 s on the screen: "Show pages now" (B21-2; was 8 s).
  final bool showNow;

  /// Saved: the document, the page the viewer opens on, and whether it
  /// says "Page n may need a quick look".
  final String? documentId;
  final String? openPageId;
  final bool notice;

  int get total => items.length;
  MagicItem? get item => current < items.length ? items[current] : null;

  MagicState copyWith({List<MagicItem>? items, int? current, MagicPhase? phase, bool? slow, bool? showNow, String? documentId, String? openPageId, bool? notice}) => MagicState(
    items: items ?? this.items,
    current: current ?? this.current,
    phase: phase ?? this.phase,
    slow: slow ?? this.slow,
    showNow: showNow ?? this.showNow,
    documentId: documentId ?? this.documentId,
    openPageId: openPageId ?? this.openPageId,
    notice: notice ?? this.notice,
  );

  @override
  List<Object?> get props => [items, current, phase, slow, showNow, documentId, openPageId, notice];
}

/// v1.4 B2-2: Flash Magic's run, page by page in scan order. Each page is
/// the work a normal scan does (detection with the two models, warp, the
/// Auto filter), mostly finished already while the pictures were taken; this
/// only waits for what's left (moving it to the front of the queue) and
/// lets the screen show each real step. No other delays.
class MagicRunCubit extends Cubit<MagicState> {
  MagicRunCubit(this.args, {required PageFinisher finisher, required FileStore files, required CreateDocument create, required AddPages addPages, required PageRenderService render, required DraftService drafts, DeviceProfile? device})
    : _finisher = finisher,
      _files = files,
      _create = create,
      _addPages = addPages,
      _render = render,
      _drafts = drafts,
      _device = device,
      super(MagicState(items: List.filled(args.pages.length + args.pending.length, const MagicItem())));

  final MagicArgs args;
  final PageFinisher _finisher;
  final FileStore _files;
  final CreateDocument _create;
  final AddPages _addPages;
  final PageRenderService _render;
  final DraftService _drafts;
  final DeviceProfile? _device;

  /// A page that takes longer than this is finished in the background and
  /// marked to be checked (B2-2 rule 5).
  static const pageLimit = Duration(seconds: 20);
  static const slowAfter = Duration(seconds: 4);
  static const showNowAfter = Duration(seconds: 4);

  /// A later page finished within this was ready before its turn: it
  /// joins the strip without playing on the card (B21-2: never waits on
  /// purpose).
  static const instant = Duration(milliseconds: 120);

  /// The screen's reveal of page `i`: its card's stages and shrink, given
  /// up after `limit`.
  Future<void> Function(int i, {required Duration limit})? reveal;

  final _run = Stopwatch();
  Timer? _showNowTimer;
  bool _stopped = false;

  /// Every page's prepared page, in scan order.
  late final List<Future<ScanPage?>> _sources = () {
    final byOrder = <(int, Future<ScanPage?>)>[
      for (final p in args.pages) (p.order, Future.value(p)),
      for (final p in args.pending) (p.order, p.page),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return [for (final s in byOrder) s.$2];
  }();

  Future<void> start() async {
    _run.start();
    _showNowTimer = Timer(showNowAfter, () {
      if (!isClosed && state.phase == MagicPhase.working) emit(state.copyWith(showNow: true));
    });
    for (var i = 0; i < _sources.length; i++) {
      if (_stopped || isClosed) return;
      emit(state.copyWith(current: i, slow: false));
      final sw = Stopwatch()..start();
      await _one(i);
      if (_stopped || isClosed) return;
      final item = state.items[i];
      // B21-2: page 1 always plays (at most ~1 s once done); a later page
      // only when it was really being worked on.
      if (!item.dropped && (i == 0 || sw.elapsed >= instant)) {
        await (reveal?.call(i, limit: i == 0 ? const Duration(milliseconds: 1600) : const Duration(milliseconds: 1000)) ?? Future<void>.value());
      }
    }
    if (_stopped || isClosed) return;
    // Every page in the strip; a moment to see the last one join.
    emit(state.copyWith(current: _sources.length));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _save();
  }

  void _set(int i, MagicItem Function(MagicItem) f) {
    if (isClosed) return;
    final items = [...state.items];
    items[i] = f(items[i]);
    emit(state.copyWith(items: items));
  }

  Future<void> _one(int i) async {
    final sw = Stopwatch()..start();
    final slow = Timer(slowAfter, () {
      if (!isClosed && state.current == i) emit(state.copyWith(slow: true));
    });
    try {
      await _work(i).timeout(pageLimit);
    } on Object catch (e) {
      // B2-2 rule 5: never stop the run. The page keeps the classic crop
      // and the Auto look it was prepared with, and gets the yellow dot.
      debugPrint('[magic] page ${i + 1}: $e');
      PerfLog.tagged('MAGIC', {'page': i + 1, 'failed': e is TimeoutException ? 'timeout' : e.runtimeType, 'ms': sw.elapsedMilliseconds});
      _set(i, (m) => m.copyWith(failed: true, step: MagicStep.done));
    } finally {
      slow.cancel();
    }
  }

  Future<void> _work(int i) async {
    final page = await _sources[i];
    if (page == null) {
      _set(i, (m) => m.copyWith(dropped: true, step: MagicStep.done));
      return;
    }
    final work = _files.basePreviewPath(page.id, page.originalPath);
    final photo = File(work).existsSync() ? work : page.originalPath;
    final size = jpegSize(photo);
    _set(i, (m) => m.copyWith(page: page, photo: photo, photoSize: size == null ? null : Size(size.width.toDouble(), size.height.toDouble()), step: MagicStep.straighten));
    if (!PageFinisher.covers(page.edits)) {
      _set(i, (m) => m.copyWith(step: MagicStep.done));
      return;
    }
    await _finisher.base(page, card: false);
    final cleanPage = await _fingers(i, page);
    _set(i, (m) => m.copyWith(step: MagicStep.clean));
    final done = await _finisher.finish(cleanPage, card: false, priority: JobPriority.interactive);
    _set(i, (m) => m.copyWith(cleaned: done.look ?? done.export, thumb: done.thumb, step: MagicStep.done));
  }

  /// v1.4 B22-6: Flash Magic has no review step, so fingers found on the
  /// page (in its cleaned-base job) are removed here, as the one-tap
  /// removal does; when the removal isn't confident the page gets the
  /// yellow dot instead.
  Future<ScanPage> _fingers(int i, ScanPage page) async {
    final found = _finisher.fingersOf(page, card: false);
    if (found == null || found.outline.isEmpty || !File(found.mask).existsSync()) return page;
    final ScanPage next;
    if (fingersConfident(found.outline)) {
      final kept = await _files.keepFingerMask(page.id, found.mask);
      next = page.copyWith(edits: page.edits.copyWith(fingersRemoved: true, fingerMaskPath: kept));
      PerfLog.tagged('MAGIC', {'page': i + 1, 'finger_removed': 1});
    } else {
      next = page.copyWith(needsCheck: true);
      PerfLog.tagged('MAGIC', {'page': i + 1, 'finger_removed': 0, 'check': 1});
    }
    _set(i, (m) => m.copyWith(page: next));
    return next;
  }

  /// At most two fingers covering at most 6 % of the page: removed
  /// automatically. More (a hand across the page, a big shadow read as a
  /// finger) is left for the user to check.
  @visibleForTesting
  static bool fingersConfident(List<List<Pt>> outline) {
    if (outline.isEmpty || outline.length > 2) return false;
    var area = 0.0;
    for (final o in outline) {
      var a = 0.0;
      for (var k = 0; k < o.length; k++) {
        final p = o[k];
        final q = o[(k + 1) % o.length];
        a += p.x * q.y - q.x * p.y;
      }
      area += a.abs() / 2;
    }
    return area <= 0.06;
  }

  /// "Show pages now" (B2-2 rule 4): the viewer at once. Pages still being
  /// finished show their crop there and finish in the background.
  Future<void> showNow() async {
    if (state.phase != MagicPhase.working) return;
    _stopped = true;
    for (var i = 0; i < _sources.length; i++) {
      if (state.items[i].page != null || state.items[i].dropped) continue;
      // Not even prepared yet: the page is needed to save it.
      final page = await _sources[i].timeout(pageLimit, onTimeout: () => null).catchError((Object _) => null);
      _set(i, (m) => page == null ? m.copyWith(dropped: true) : m.copyWith(page: page));
    }
    await _save();
  }

  /// Cancel: back to the camera with every page kept (the work goes on in
  /// the background).
  void cancel() {
    if (state.phase != MagicPhase.working) return;
    _stopped = true;
  }

  Future<void> _save() async {
    if (isClosed || state.phase != MagicPhase.working) return;
    _showNowTimer?.cancel();
    emit(state.copyWith(phase: MagicPhase.saving));
    final pages = <ScanPage>[];
    for (final m in state.items) {
      final p = m.page;
      if (p == null || m.dropped) continue;
      // A page the models never saw (taken before Magic was switched on)
      // is checked too: never silently.
      final check = p.needsCheck || m.failed || p.detectSrc == null;
      pages.add(p.copyWith(order: pages.length, needsCheck: check, documentId: args.documentId ?? ''));
    }
    if (pages.isEmpty) {
      emit(state.copyWith(phase: MagicPhase.failed));
      return;
    }
    final adding = args.documentId;
    String? docId;
    if (adding == null) {
      final r = await _create(mode: args.mode, pages: pages, magic: true);
      docId = r.fold((_) => null, (d) => d.id);
      if (docId != null) {
        unawaited(_drafts.finished());
        FirebaseServices.instance.event(UsageEvent.scanCompleted);
      }
    } else {
      final r = await _addPages(adding, pages);
      docId = r.fold((_) => null, (_) => adding);
    }
    if (isClosed) return;
    if (docId == null) {
      emit(state.copyWith(phase: MagicPhase.failed));
      return;
    }
    final toCheck = [for (final p in pages) if (p.needsCheck) p];
    final byModels = pages.where((p) => p.detectSrc == 'models' && !p.needsCheck).length;
    final ms = _run.elapsedMilliseconds;
    FirebaseServices.instance.event(UsageEvent.magicRun, {
      'pages': pages.length,
      'by_models': byModels,
      'needs_check': toCheck.length,
      'ms_total': ms,
      'device_low_ram': (_device?.isLowRam ?? false) ? 1 : 0,
    });
    PerfLog.tagged('PERF', {
      'step': 'magic_run',
      'ms': ms,
      'pages': pages.length,
      'ready_before_tap': args.readyAtTap,
      'by_models': byModels,
      'needs_check': toCheck.length,
      if (_stopped) 'show_now': 1,
    });
    // The viewer's images, from the finished pages (in the background).
    unawaited(_render.ensureCachesFor(docId).catchError((Object e) => debugPrint('[magic] caches: $e')));
    final open = toCheck.firstOrNull ?? (adding != null ? pages.first : null);
    emit(state.copyWith(phase: MagicPhase.saved, documentId: docId, openPageId: open?.id, notice: toCheck.isNotEmpty));
  }

  @override
  Future<void> close() {
    _showNowTimer?.cancel();
    return super.close();
  }
}
