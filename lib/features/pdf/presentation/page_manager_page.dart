import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/save_service.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_job_sheet.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_navigation.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_thumbnails.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// One page in the manager: page [page] of source [source], turned by
/// [turns] extra clockwise quarter turns.
class _Page {
  _Page(this.source, this.page, {this.turns = 0}) : key = newId();

  final String key;
  final int source;
  final int page;
  int turns;

  _Page copy() => _Page(source, page, turns: turns);
}

/// Update 2, U2-12: the page manager for a PDF. A grid, 3 across; tap to
/// select, hold and drag to move. Add pages (camera, photos, another PDF)
/// after the last selected page; Rotate 90° (lossless, /Rotate); Copy;
/// Save image (200 dpi JPGs to the gallery); Delete with Undo. Done saves
/// a new file "… (edited)"; Back with changes asks first.
class PageManagerPage extends StatefulWidget {
  const PageManagerPage({required this.input, super.key});

  final PdfInput input;

  @override
  State<PageManagerPage> createState() => _PageManagerPageState();
}

class _PageManagerPageState extends State<PageManagerPage> {
  late final List<PdfInput> _sources = [widget.input];
  late final List<PdfThumbnailer> _thumbs = [_newThumbs(widget.input)];
  List<_Page> _pages = [];
  final _selected = <String>{};
  bool _changed = false;
  bool _saving = false;

  PdfThumbnailer _newThumbs(PdfInput input) {
    final t = PdfThumbnailer(input)..addListener(_onThumbs);
    unawaited(t.open().then((_) {
      if (!mounted || t != _thumbs.first || _pages.isNotEmpty) return;
      setState(() => _pages = [for (var i = 0; i < t.sizes.length; i++) _Page(0, i)]);
    }));
    return t;
  }

  void _onThumbs() => setState(() {});

  @override
  void dispose() {
    for (final t in _thumbs) {
      t
        ..removeListener(_onThumbs)
        ..dispose();
    }
    super.dispose();
  }

  List<_Page> get _sel => [for (final pg in _pages) if (_selected.contains(pg.key)) pg];

  void _edit(void Function() change) => setState(() {
        change();
        _changed = true;
      });

  void _rotate() => _edit(() {
        for (final pg in _sel) {
          pg.turns = (pg.turns + 1) % 4;
        }
      });

  void _copy() => _edit(() {
        final out = <_Page>[];
        for (final pg in _pages) {
          out.add(pg);
          if (_selected.contains(pg.key)) out.add(pg.copy());
        }
        _pages = out;
      });

  Future<void> _delete() async {
    final l = context.l10n;
    final sel = _sel;
    if (sel.length >= _pages.length) {
      context.showSnack(l.pmNeedOne, error: true);
      return;
    }
    final ok = await AppDialog.confirm(context, title: l.pmDeleteConfirm(sel.length), body: '', confirmLabel: l.commonDelete, destructive: true);
    if (!ok || !mounted) return;
    final before = [..._pages];
    _edit(() {
      _pages = [for (final pg in _pages) if (!_selected.contains(pg.key)) pg];
      _selected.clear();
    });
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l.pmDeleted(sel.length)),
          duration: const Duration(seconds: 5),
          persist: false, // Flutter keeps snacks with an action open otherwise.
          action: SnackBarAction(
            label: l.commonUndo,
            onPressed: () {
              if (mounted) setState(() => _pages = before);
            },
          ),
        ),
      );
  }

  /// The selected pages at 200 dpi, to the gallery.
  Future<void> _saveImages() async {
    final l = context.l10n;
    final sel = _sel;
    final engine = getIt<PdfEngine>();
    final dir = p.dirname(await getIt<PdfLibrary>().workFile('images'));
    Future<List<File>> render() async {
      final files = <File>[];
      for (final (n, pg) in sel.indexed) {
        final t = _thumbs[pg.source];
        final size = t.sizes[pg.page];
        final w = (size.width / 72 * 200).round().clamp(400, 3000);
        final out = p.join(dir, '${PdfLibrary.safeName(widget.input.name)} – ${n + 1}.jpg');
        await engine.render(t.drawPath!, pg.page, width: w, out: out, quality: 90);
        files.add(File(out));
      }
      return files;
    }

    if (!mounted) return;
    final r = await runPdfTask<List<File>>(context, render(), label: (c, _, _) => c.l10n.pdfProgressWorking);
    final files = r.value;
    if (files == null || !mounted) return;
    final saved = await getIt<SaveService>().saveImages(files);
    if (!mounted) return;
    saved.fold(
      (f) => context.showSnack(failureMessage(context, f), error: true),
      (_) => context.showSnack(l.pmImagesSaved(files.length)),
    );
  }

  Future<void> _add() async {
    final l = context.l10n;
    final how = await AppBottomSheet.show<String>(
      context,
      builder: (ctx) => AppBottomSheet(
        title: l.pmAdd,
        child: Column(
          children: [
            SheetAction(label: l.pmAddCamera, leading: const AppIcon(AppIcons.camera), onTap: () => Navigator.of(ctx).pop('camera')),
            SheetAction(label: l.pmAddPhotos, leading: const AppIcon(AppIcons.gallery), onTap: () => Navigator.of(ctx).pop('photos')),
            SheetAction(label: l.pmAddPdf, leading: const AppIcon(AppIcons.pdf), onTap: () => Navigator.of(ctx).pop('pdf')),
          ],
        ),
      ),
    );
    if (how == null || !mounted) return;
    PdfInput? added;
    if (how == 'pdf') {
      final chosen = await choosePdf(context);
      if (chosen != null && mounted) added = await readyInput(context, chosen);
    } else {
      added = await pickPhotosAsPdf(context, camera: how == 'camera');
    }
    if (added == null || !mounted) return;
    final t = PdfThumbnailer(added)..addListener(_onThumbs);
    await t.open();
    if (!mounted) {
      t.dispose();
      return;
    }
    if (t.error != null) {
      context.showSnack(pdfErrorMessage(context, t.error!), error: true);
      t.dispose();
      return;
    }
    final source = _sources.length;
    _sources.add(added);
    _thumbs.add(t);
    // After the last selected page, or at the end.
    final lastSel = _pages.lastIndexWhere((pg) => _selected.contains(pg.key));
    final at = lastSel < 0 ? _pages.length : lastSel + 1;
    _edit(() => _pages.insertAll(at, [for (var i = 0; i < t.sizes.length; i++) _Page(source, i)]));
  }

  void _move(_Page dragged, int to) {
    final from = _pages.indexOf(dragged);
    if (from < 0 || from == to) return;
    _edit(() {
      _pages.removeAt(from);
      _pages.insert(to.clamp(0, _pages.length), dragged);
    });
  }

  /// Done: a new file with these pages. Pages from other files are joined
  /// to the original first (one merge), then laid out in order.
  Future<void> _done() async {
    final l = context.l10n;
    if (!_changed) {
      unawaited(Navigator.of(context).maybePop());
      return;
    }
    final engine = getIt<PdfEngine>();
    final lib = getIt<PdfLibrary>();
    final title = PdfLibrary.withSuffix(widget.input.name, l.pdfSuffixEdited);
    final out = await lib.workFile(title);
    if (!mounted) return;
    setState(() => _saving = true);
    Future<int> run() async {
      var path = widget.input.path;
      var password = widget.input.password;
      final offsets = <int>[0];
      if (_sources.length > 1) {
        for (final t in _thumbs) {
          offsets.add(offsets.last + t.sizes.length);
        }
        final merged = await lib.workFile('joined');
        await engine.merge([for (final s in _sources) (path: s.path, password: s.password)], out: merged).result;
        path = merged;
        password = null;
      }
      final ops = [for (final pg in _pages) (page: offsets[pg.source] + pg.page, turns: pg.turns)];
      return engine.pages(path, ops: ops, out: out, password: password, inPages: _pages.length).result;
    }

    final r = await runPdfTask<int>(context, run(), label: (c, _, _) => c.l10n.pdfProgressWorking);
    if (mounted) setState(() => _saving = false);
    if (r.value == null || !mounted) return;
    _changed = false;
    await saveToolResult(context, out, title: title, source: PdfSource.edited, folder: widget.input.document?.folder, replace: true);
  }

  Future<void> _back() async {
    final l = context.l10n;
    final discard = await AppDialog.confirm(context, title: l.pmDiscardTitle, body: l.pmDiscardBody, confirmLabel: l.pmDiscard, destructive: true);
    if (discard && mounted) {
      _changed = false;
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final first = _thumbs.first;
    final sel = _selected.length;
    return PopScope(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back());
      },
      child: AppScaffold(
        topBar: AppTopBar(
          title: l.pmTitle,
          subtitle: _pages.isEmpty ? null : l.pmHeader(_pages.length, sel),
          actions: [
            TextButton(onPressed: _saving || _pages.isEmpty ? null : _done, child: Text(l.commonDone)),
          ],
        ),
        body: first.error != null
            ? ErrorView(message: pdfErrorMessage(context, first.error!))
            : _pages.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x2),
                    child: Text(l.pmSelectHint, style: context.text.bodySmall?.copyWith(color: c.muted)),
                  ),
                  Expanded(
                    child: GridView.builder(
                      padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x4),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: Space.x2, crossAxisSpacing: Space.x2, childAspectRatio: 0.66),
                      itemCount: _pages.length,
                      itemBuilder: (context, i) {
                        final pg = _pages[i];
                        final t = _thumbs[pg.source];
                        final size = pg.page < t.sizes.length ? t.sizes[pg.page] : const Size(1, 1.414);
                        final cell = PdfPageThumb(
                          path: t.thumb(pg.page),
                          number: i + 1,
                          aspect: size.width / size.height,
                          turns: pg.turns,
                          selected: _selected.contains(pg.key),
                          onTap: () => setState(() => _selected.contains(pg.key) ? _selected.remove(pg.key) : _selected.add(pg.key)),
                        );
                        return DragTarget<_Page>(
                          onWillAcceptWithDetails: (d) => d.data != pg,
                          onAcceptWithDetails: (d) => _move(d.data, i),
                          builder: (context, hovering, _) => LongPressDraggable<_Page>(
                            data: pg,
                            feedback: SizedBox(width: 96, height: 140, child: Opacity(opacity: 0.85, child: Material(color: Colors.transparent, child: cell))),
                            childWhenDragging: Opacity(opacity: 0.3, child: cell),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: hovering.isNotEmpty ? Border.all(color: c.accent, width: 2) : null,
                              ),
                              child: cell,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
        bottomBar: _pages.isEmpty
            ? null
            : sel == 0
            ? SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, Space.x4),
                  child: SecondaryButton(label: l.pmAdd, icon: AppIcons.addPage, onPressed: _saving ? null : _add),
                ),
              )
            : SelectionActionBar(
                enabled: !_saving,
                actions: [
                  SelectionAction(AppIcons.addPage, l.pmAdd, _add),
                  SelectionAction(AppIcons.rotateRight, l.pmRotate, _rotate),
                  SelectionAction(AppIcons.copy, l.pmCopy, _copy),
                  SelectionAction(AppIcons.save, l.pmSaveImage, _saveImages),
                  SelectionAction(AppIcons.delete, l.pmDelete, _delete, danger: true),
                ],
              ),
      ),
    );
  }
}
