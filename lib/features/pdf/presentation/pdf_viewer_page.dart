import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/review_prompt.dart';
import 'package:flash_dox/core/utils/bytes.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/documents/presentation/widgets/document_menu.dart';
import 'package:flash_dox/features/export/presentation/whatsapp_share.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_inbox.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/password_sheets.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_job_sheet.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_navigation.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;

/// What the PDF viewer opens: [input], and whether another app opened it
/// ([fromOutside]: Back goes back to that app).
class PdfViewerArgs {
  const PdfViewerArgs({required this.input, this.fromOutside = false});

  final PdfInput input;
  final bool fromOutside;
}

/// Update 2, U2-07: the PDF viewer. Pages in a vertical strip (screen
/// width − 16 dp) with a "3 / 12" pill; pinch up to 4×, double-tap 1× /
/// 2.5×. Only the pages on screen and one either side are drawn (an LRU of
/// 6); past 1.5× the visible pages are drawn again at the zoomed size,
/// over the low-res ones. A locked file is unlocked into cache for drawing
/// (deleted on close); its password stays in memory only.
class PdfViewerPage extends StatefulWidget {
  const PdfViewerPage({required this.args, super.key});

  final PdfViewerArgs args;

  @override
  State<PdfViewerPage> createState() => _PdfViewerPageState();
}

class _PdfViewerPageState extends State<PdfViewerPage> with SingleTickerProviderStateMixin {
  static const _gap = 8.0;
  static const _side = 8.0;
  static const _maxBase = 6;
  static const _maxHires = 3;

  final PdfEngine _engine = getIt<PdfEngine>();
  final _tc = TransformationController();
  late final _zoomAnim = AnimationController(vsync: this, duration: const Duration(milliseconds: 220));
  Animation<Matrix4>? _zoomTween;
  final _opened = Stopwatch()..start();
  final _current = ValueNotifier<int>(0);

  late PdfInput _input = widget.args.input;
  String? _renderPath;
  String? _decrypted;
  late final Directory _dir = Directory(p.join(getIt<PdfLibrary>().work.path, 'view_${newId()}'));
  List<Size>? _sizes;
  PdfError? _error;
  bool _firstLogged = false;
  StreamSubscription<ScanDocument?>? _docSub;

  final _base = <int, String>{};
  final _hires = <int, ({String path, int width})>{};
  final _pending = <String>{};
  Set<int> _visible = {};
  Offset? _doubleTapAt;
  double _viewportH = 0;
  double _contentW = 0;

  @override
  void initState() {
    super.initState();
    _tc.addListener(_onTransform);
    _zoomAnim.addListener(() {
      final t = _zoomTween;
      if (t != null) _tc.value = t.value;
    });
    _zoomAnim.addStatusListener((s) {
      if (s == AnimationStatus.completed) _afterZoom();
    });
    _watchSaved();
    unawaited(_open());
  }

  @override
  void didUpdateWidget(PdfViewerPage old) {
    super.didUpdateWidget(old);
    // A saved file renamed elsewhere: the bar follows.
    final doc = widget.args.input.document;
    if (doc != null && doc.title != _input.name) setState(() => _input = _input.copyWith(name: doc.title, document: doc));
  }

  @override
  void dispose() {
    unawaited(_docSub?.cancel());
    _tc.dispose();
    _zoomAnim.dispose();
    _current.dispose();
    final r = _renderPath;
    if (r != null) unawaited(_engine.closeRenderer(r));
    for (final path in [..._base.values, ..._hires.values.map((h) => h.path)]) {
      unawaited(FileImage(File(path)).evict());
    }
    unawaited(_cleanUp());
    super.dispose();
  }

  Future<void> _cleanUp() async {
    try {
      if (_dir.existsSync()) await _dir.delete(recursive: true);
      final d = _decrypted;
      if (d != null) await File(d).parent.delete(recursive: true);
    } on FileSystemException {
      // Next launch clears the work folder.
    }
  }

  void _watchSaved() {
    final doc = _input.document;
    if (doc == null) return;
    unawaited(_docSub?.cancel());
    _docSub = getIt<WatchDocument>()(doc.id).listen((d) {
      if (!mounted) return;
      if (d == null) {
        // Deleted (here or elsewhere).
        if (context.canPop()) context.pop();
        return;
      }
      setState(() => _input = _input.copyWith(name: d.title, document: d));
    });
  }

  // ---------- opening ----------

  Future<void> _open() async {
    try {
      final info = await _engine.info(_input.path);
      var path = _input.path;
      if (info.locked) {
        final pw = _input.password ?? (mounted ? await askPdfPassword(context, _input.path) : null);
        if (pw == null) {
          if (mounted) unawaited(_leave());
          return;
        }
        final out = await getIt<PdfLibrary>().workFile('open');
        await _engine.decrypt(_input.path, password: pw, out: out);
        _decrypted = out;
        path = out;
        _input = _input.copyWith(password: pw);
      }
      final sizes = await _engine.sizes(path);
      await _dir.create(recursive: true);
      if (!mounted) return;
      setState(() {
        _renderPath = path;
        _sizes = sizes;
        _input = _input.copyWith(pages: sizes.length, size: info.size);
      });
    } on PdfException catch (e) {
      PerfLog.tagged('PDF', {'op': 'open', 'in_kb': _kb(_input.path), 'ms': _opened.elapsedMilliseconds, 'result': 'error:${e.error.name}'});
      if (mounted) setState(() => _error = e.error);
    }
  }

  static int _kb(String path) {
    try {
      return File(path).lengthSync() ~/ 1024;
    } on FileSystemException {
      return 0;
    }
  }

  /// Back: one step, or to the app that opened the file (U2-06).
  Future<void> _leave() async {
    if (!widget.args.fromOutside) {
      if (context.canPop()) context.pop();
      return;
    }
    if (context.canPop()) context.pop();
    await PdfInbox.leave();
  }

  // ---------- layout ----------

  double _pageW() => _contentW - 2 * _side;

  /// Top of each page and the strip's height, for the current width.
  ({List<double> tops, List<double> heights, double total}) _layout() {
    final sizes = _sizes ?? const [];
    final w = _pageW();
    final tops = <double>[];
    final heights = <double>[];
    var y = _gap;
    for (final s in sizes) {
      final h = s.width <= 0 ? w * 1.414 : w * s.height / s.width;
      tops.add(y);
      heights.add(h);
      y += h + _gap;
    }
    return (tops: tops, heights: heights, total: y);
  }

  int _pageAt(double y, List<double> tops) {
    var i = 0;
    while (i + 1 < tops.length && tops[i + 1] <= y) {
      i++;
    }
    return i;
  }

  void _onTransform() {
    if (_sizes == null || _viewportH == 0) return;
    final m = _tc.value;
    final s = m.getMaxScaleOnAxis();
    final ty = m.getTranslation().y;
    final centerY = (_viewportH / 2 - ty) / s;
    final i = _pageAt(centerY, _layout().tops);
    if (_current.value != i) _current.value = i;
  }

  /// The pages in [top]..[bottom] of the strip, and one either side.
  Set<int> _pagesIn(double top, double bottom) {
    final l = _layout();
    final out = <int>{};
    for (var i = 0; i < l.tops.length; i++) {
      if (l.tops[i] + l.heights[i] >= top && l.tops[i] <= bottom) out.add(i);
    }
    if (out.isEmpty) return out;
    final lo = out.reduce(math.min);
    final hi = out.reduce(math.max);
    if (lo > 0) out.add(lo - 1);
    if (hi + 1 < l.tops.length) out.add(hi + 1);
    return out;
  }

  int _baseWidth() => math.min(1440, (_pageW() * MediaQuery.devicePixelRatioOf(context)).round());

  void _wantPages(Set<int> pages) {
    if (setEquals(pages, _visible)) return;
    _visible = pages;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      for (final i in pages) {
        unawaited(_ensure(i));
      }
    });
  }

  Future<void> _ensure(int i, {int? width}) async {
    final path = _renderPath;
    if (path == null) return;
    final hi = width != null;
    final w = width ?? _baseWidth();
    if (hi) {
      if (_hires[i]?.width == w) return;
    } else if (_base.containsKey(i)) {
      // Most recently used goes last.
      _base[i] = _base.remove(i)!;
      return;
    }
    final out = p.join(_dir.path, 'p${i}_$w.jpg');
    if (!_pending.add(out)) return;
    try {
      await _engine.render(path, i, width: w, out: out);
      if (!mounted) return;
      setState(() {
        if (hi) {
          final old = _hires.remove(i);
          if (old != null) _drop(old.path);
          _hires[i] = (path: out, width: w);
          while (_hires.length > _maxHires) {
            _drop(_hires.remove(_hires.keys.first)!.path);
          }
        } else {
          _base[i] = out;
          // Keep 6, never one on screen.
          for (final k in [..._base.keys]) {
            if (_base.length <= _maxBase) break;
            if (!_visible.contains(k)) _drop(_base.remove(k)!);
          }
        }
      });
      if (!hi && !_firstLogged && i == 0) {
        _firstLogged = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          PerfLog.tagged('PDF', {
            'op': 'open',
            'first_page_ms': _opened.elapsedMilliseconds,
            'in_pages': _sizes?.length,
            'in_kb': _kb(_input.path),
            'result': 'ok',
          });
        });
      }
    } on PdfException {
      // That page stays white; the rest still show.
    } finally {
      _pending.remove(out);
    }
  }

  void _drop(String path) {
    unawaited(FileImage(File(path)).evict());
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // Goes with the folder.
    }
  }

  /// Past 1.5×: the visible pages again at the zoomed size (max 2400 px).
  void _afterZoom() {
    final s = _tc.value.getMaxScaleOnAxis();
    if (s <= 1.5) {
      if (_hires.isNotEmpty) {
        setState(() {
          for (final h in _hires.values) {
            _drop(h.path);
          }
          _hires.clear();
        });
      }
      return;
    }
    final w = math.min(2400, (_pageW() * MediaQuery.devicePixelRatioOf(context) * s).round());
    final ty = _tc.value.getTranslation().y;
    final top = -ty / s;
    final strictly = _pagesIn(top, top + _viewportH / s);
    // _pagesIn adds one either side; the zoomed pass only needs those seen.
    final l = _layout();
    for (final i in strictly) {
      if (l.tops[i] + l.heights[i] >= top && l.tops[i] <= top + _viewportH / s) unawaited(_ensure(i, width: w));
    }
  }

  void _toggleZoom() {
    final at = _doubleTapAt;
    final m = _tc.value;
    final s = m.getMaxScaleOnAxis();
    final t = m.getTranslation();
    final total = _layout().total;
    final Matrix4 target;
    if (s > 1.01) {
      final cy = (_viewportH / 2 - t.y) / s;
      final ty = (_viewportH / 2 - cy).clamp(math.min(0.0, _viewportH - total), 0.0).toDouble();
      target = Matrix4.identity()..translateByDouble(0, ty, 0, 1);
    } else {
      const z = 2.5;
      final pt = at ?? Offset(_contentW / 2, _viewportH / 2);
      final cx = (pt.dx - t.x) / s;
      final cy = (pt.dy - t.y) / s;
      final tx = (pt.dx - z * cx).clamp(_contentW - z * _contentW, 0.0);
      final ty = (pt.dy - z * cy).clamp(math.min(0.0, _viewportH - z * total), 0.0).toDouble();
      target = Matrix4.identity()
        ..translateByDouble(tx, ty, 0, 1)
        ..scaleByDouble(z, z, 1, 1);
    }
    _zoomTween = Matrix4Tween(begin: m, end: target).animate(CurvedAnimation(parent: _zoomAnim, curve: Curves.easeOut));
    unawaited(_zoomAnim.forward(from: 0));
  }

  // ---------- actions ----------

  Future<void> _share({required ShareTarget to}) => sharePdfFile(context, _input.path, _input.name, to: to);

  bool _saving = false;

  /// R2-09: Save is quick. What the viewer knows (pages, locked, size) is
  /// passed on, a file in the app's own storage (from another app, copied
  /// to cache) is moved, not copied, the row goes in at once and the
  /// thumbnail is made afterwards from the page 1 already drawn. The
  /// button reads "Saving…" meanwhile, never a progress sheet.
  Future<void> _saveCopy() async {
    if (_saving) return;
    final l = context.l10n;
    final lib = getIt<PdfLibrary>();
    final from = _input.path;
    final known = _sizes == null ? null : (pages: _input.pages, locked: _input.locked, size: _input.size > 0 ? _input.size : _kb(from) * 1024);
    final move = lib.owns(from) && !_input.saved;
    setState(() => _saving = true);
    final r = await lib.save(from, title: _input.name, info: known, move: move, firstPage: _base[0]);
    if (!mounted) return;
    setState(() => _saving = false);
    final doc = r.toNullable();
    if (doc == null) {
      context.showSnack(l.pdfErrNoSpace);
      return;
    }
    setState(() {
      _input = _input.copyWith(document: doc, name: doc.title, path: move ? doc.pdf!.path : null);
      // The open renderer keeps the moved file; later pages are drawn
      // from its new place.
      if (move && _renderPath == from) {
        unawaited(_engine.closeRenderer(from));
        _renderPath = doc.pdf!.path;
      }
    });
    _watchSaved();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l.pdfSavedSnack),
          persist: false, // Flutter keeps snacks with an action open otherwise.
          // Home, with the new file at the top of Recent.
          action: SnackBarAction(label: l.pdfSavedView, onPressed: () => context.go(Routes.home)),
        ),
      );
  }

  Future<void> _menu() async {
    final l = context.l10n;
    final doc = _input.document;
    final action = await AppBottomSheet.show<String>(
      context,
      builder: (ctx) => AppBottomSheet(
        title: _input.name,
        child: Column(
          children: [
            if (doc != null) ...[
              SheetAction(label: l.viewerRename, leading: const AppIcon(AppIcons.rename), onTap: () => Navigator.of(ctx).pop('rename')),
              SheetAction(label: l.menuMoveToFolder, leading: const AppIcon(AppIcons.files), onTap: () => Navigator.of(ctx).pop('move')),
            ],
            SheetAction(label: l.pdfFileInfo, leading: const AppIcon(AppIcons.info), onTap: () => Navigator.of(ctx).pop('info')),
            if (doc != null)
              SheetAction(
                label: l.viewerDelete,
                leading: const AppIcon(AppIcons.delete),
                destructive: true,
                onTap: () => Navigator.of(ctx).pop('delete'),
              ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    switch (action) {
      case 'rename':
        await renameDocumentFlow(context, doc!, (t) => getIt<RenameDocument>()(doc.id, t));
      case 'move':
        await moveToFolderFlow(context, doc!, (f) => getIt<SetDocumentFolder>()(doc.id, f));
      case 'delete':
        await deleteDocumentFlow(context, doc!, () => getIt<DeleteDocument>()(doc.id));
      case 'info':
        await _info();
    }
  }

  Future<void> _info() {
    final l = context.l10n;
    final doc = _input.document;
    Widget row(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: Space.x2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 2, child: Text(k, style: context.text.bodyMedium?.copyWith(color: context.colors.muted))),
              const SizedBox(width: Space.x3),
              Expanded(flex: 3, child: Text(v, style: context.text.bodyMedium)),
            ],
          ),
        );
    return AppBottomSheet.show<void>(
      context,
      builder: (_) => AppBottomSheet(
        title: l.pdfFileInfo,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            row(l.pdfInfoName, '${_input.name}.pdf'),
            row(l.pdfInfoPages, '${_input.pages}'),
            row(l.pdfInfoSize, formatBytes(_input.size)),
            row(l.pdfInfoPassword, _input.locked ? l.pdfInfoYes : l.pdfInfoNo),
            if (doc != null) row(l.pdfInfoAdded, DateFormat.yMMMd().format(doc.createdAt)),
          ],
        ),
      ),
    );
  }

  // ---------- build ----------

  @override
  Widget build(BuildContext context) => ReviewPromptSpot(child: Builder(builder: _screen));

  Widget _screen(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final ready = _sizes != null;
    return PopScope(
      canPop: !widget.args.fromOutside,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_leave());
      },
      child: AppScaffold(
        topBar: AppTopBar(
          title: _input.name,
          subtitle: ready ? l.pdfPagesAndSize(_input.pages, formatBytes(_input.size)) : null,
          onLeading: () => unawaited(_leave()),
          actions: [
            if (ready)
              IconButton(tooltip: l.pdfFileInfo, icon: const AppIcon(AppIcons.more), onPressed: _menu),
          ],
        ),
        body: _error != null
            ? ErrorView(message: pdfErrorMessage(context, _error!))
            : !ready
            ? const Center(child: CircularProgressIndicator())
            : ColoredBox(color: c.stage, child: _strip()),
        bottomBar: ready ? _bottomBar() : null,
      ),
    );
  }

  Widget _strip() {
    return LayoutBuilder(
      builder: (context, box) {
        _contentW = box.maxWidth;
        _viewportH = box.maxHeight;
        final l = _layout();
        return Stack(
          children: [
            GestureDetector(
              onDoubleTapDown: (d) => _doubleTapAt = d.localPosition,
              onDoubleTap: _toggleZoom,
              child: InteractiveViewer.builder(
                transformationController: _tc,
                minScale: 1,
                maxScale: 4,
                boundaryMargin: EdgeInsets.zero,
                onInteractionStart: (_) => _zoomAnim.stop(),
                onInteractionEnd: (_) => _afterZoom(),
                builder: (context, viewport) {
                  final ys = [viewport.point0.y, viewport.point1.y, viewport.point2.y, viewport.point3.y];
                  final pages = _pagesIn(ys.reduce(math.min), ys.reduce(math.max));
                  _wantPages(pages);
                  return SizedBox(
                    width: _contentW,
                    height: math.max(l.total, _viewportH),
                    child: Stack(
                      children: [
                        for (final i in pages)
                          Positioned(
                            left: _side,
                            top: l.tops[i],
                            width: _pageW(),
                            height: l.heights[i],
                            child: _page(i),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
            Positioned(
              top: Space.x3,
              right: Space.x3,
              child: ValueListenableBuilder<int>(
                valueListenable: _current,
                builder: (context, i, _) => _CounterPill(text: context.l10n.pdfPageCounter(i + 1, _sizes!.length)),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _page(int i) {
    final base = _base[i];
    final hi = _hires[i];
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 4, offset: const Offset(0, 1))],
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (base != null)
            Image.file(File(base), fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium)
          else
            const Center(child: SizedBox.square(dimension: 22, child: CircularProgressIndicator(strokeWidth: 2))),
          if (hi != null) Image.file(File(hi.path), fit: BoxFit.fill, gaplessPlayback: true),
        ],
      ),
    );
  }

  Widget _bottomBar() {
    final l = context.l10n;
    final c = context.colors;
    final saved = _input.saved;
    return DecoratedBox(
      decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.border))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.x4, 14, Space.x4, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: ToolbarAction(icon: AppIcons.pages, label: l.pdfToolPages, iconSize: 22, onPressed: () => openPdfTool(context, PdfTool.pages, _input)),
                  ),
                  Expanded(
                    child: ToolbarAction(icon: AppIcons.signature, label: l.pdfToolSign, iconSize: 22, onPressed: () => openPdfTool(context, PdfTool.sign, _input)),
                  ),
                  Expanded(
                    child: ToolbarAction(icon: AppIcons.tools, label: l.pdfToolTools, iconSize: 22, onPressed: () => openPdfToolsHub(context, input: _input)),
                  ),
                  Expanded(
                    child: ToolbarAction(
                      icon: saved ? AppIcons.check : AppIcons.save,
                      label: saved ? l.pdfSaved : (_saving ? l.pdfSaving : l.pdfSaveCopy),
                      iconSize: 22,
                      onPressed: saved || _saving ? null : _saveCopy,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              FutureBuilder<({bool whatsApp, bool email})>(
                future: quickShareApps(),
                builder: (context, apps) => SharePills(
                  whatsApp: apps.data?.whatsApp ?? false,
                  email: apps.data?.email ?? false,
                  onEmail: () => unawaited(_share(to: ShareTarget.email)),
                  onWhatsApp: () => unawaited(_share(to: ShareTarget.whatsapp)),
                  onShare: () => unawaited(_share(to: ShareTarget.share)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CounterPill extends StatelessWidget {
  const _CounterPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(Radii.pill)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Text(text, style: context.text.labelMedium?.copyWith(color: Colors.white, fontFeatures: const [FontFeature.tabularFigures()])),
      ),
    );
  }
}
