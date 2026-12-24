import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/utils/bytes.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_job_sheet.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_navigation.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Update 2, U2-09: Merge PDFs. Rows with page 1, name and "2 pages ·
/// 240 KB"; drag ⋮⋮ to reorder, swipe or ✕ to remove. PDFs join as they
/// are (a locked one asks for its password); photos go through the import
/// pipeline and join as pages. Up to 30 files and 1,000 pages; the result
/// has no password.
class MergePage extends StatefulWidget {
  const MergePage({super.key, this.initial = const []});

  /// Files already chosen (several shared PDFs, or the viewer's file).
  final List<PdfInput> initial;

  @override
  State<MergePage> createState() => _MergePageState();
}

class _Item {
  _Item(this.input, {this.photos = false}) : key = newId();

  final String key;
  final PdfInput input;
  final bool photos;
  String? thumb;
}

class _MergePageState extends State<MergePage> {
  static const _maxFiles = 30;
  static const _maxPages = 1000;

  final _items = <_Item>[];
  /// R2-07: "(first file's name) – Merged" until the user types a name.
  final _name = TextEditingController();
  bool _nameTyped = false;
  late final Directory _thumbs = Directory(p.join(getIt<PdfLibrary>().work.path, 'merge_${newId()}'));
  bool _merging = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _addAll(widget.initial));
  }

  @override
  void dispose() {
    _name.dispose();
    if (_thumbs.existsSync()) unawaited(_thumbs.delete(recursive: true).catchError((_) => _thumbs));
    super.dispose();
  }

  int get _pages => _items.fold(0, (s, i) => s + i.input.pages);

  Future<void> _addAll(List<PdfInput> inputs) async {
    for (final input in inputs) {
      if (!mounted) return;
      final ready = await readyInput(context, input);
      if (ready != null) _add(_Item(ready));
    }
  }

  void _add(_Item item) {
    _change(() => _items.add(item));
    unawaited(_thumb(item));
  }

  /// A change to the list; the suggested name follows the first file.
  void _change(VoidCallback f) => setState(() {
    f();
    if (!_nameTyped) _name.text = _items.isEmpty ? '' : PdfLibrary.withSuffix(_items.first.input.name, context.l10n.pdfSuffixMerged);
  });

  Future<void> _thumb(_Item item) async {
    final engine = getIt<PdfEngine>();
    // A locked file shows a lock instead (drawing needs it unlocked).
    if (item.input.password != null) return;
    try {
      await _thumbs.create(recursive: true);
      final out = p.join(_thumbs.path, '${item.key}.jpg');
      await engine.render(item.input.path, 0, width: 120, out: out, quality: 75);
      await engine.closeRenderer(item.input.path);
      if (mounted) setState(() => item.thumb = out);
    } on Exception {
      // No thumbnail.
    }
  }

  /// v1.4 B11-2: several files at once, added in the order they were
  /// ticked (locked ones ask for their password one by one).
  Future<void> _addPdf() async {
    final inputs = await choosePdfs(context, max: (_maxFiles - _items.length).clamp(1, 20));
    if (inputs.isEmpty || !mounted) return;
    await _addAll(inputs);
  }

  Future<void> _addPhotos() async {
    final input = await pickPhotosAsPdf(context);
    if (input == null || !mounted) return;
    _add(_Item(input, photos: true));
  }

  String? _limit() {
    final l = context.l10n;
    if (_items.length > _maxFiles) return l.mergeLimitFiles;
    if (_pages > _maxPages) return l.mergeLimitPages;
    return null;
  }

  Future<void> _merge() async {
    final l = context.l10n;
    FocusScope.of(context).unfocus();
    final title = PdfLibrary.safeName(_name.text.trim().isEmpty ? PdfLibrary.mergedName(DateTime.now()) : _name.text.trim());
    final out = await getIt<PdfLibrary>().workFile(title);
    if (!mounted) return;
    setState(() => _merging = true);
    final job = getIt<PdfEngine>().merge(
      [for (final i in _items) (path: i.input.path, password: i.input.password)],
      out: out,
      inPages: _pages,
      pagesEach: [for (final i in _items) i.input.pages],
    );
    final r = await runPdfJob(context, job, label: (c, d, t) => c.l10n.pdfProgressMerging(d, t));
    if (mounted) setState(() => _merging = false);
    final pages = r.value;
    if (pages == null || !mounted) return;
    await saveToolResult(
      context,
      out,
      title: title,
      source: PdfSource.merged,
      replace: true,
      snack: l.mergeDone(pages, formatBytes(File(out).existsSync() ? File(out).lengthSync() : 0)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final limit = _limit();
    final canMerge = _items.length >= 2 && limit == null && !_merging;
    return AppScaffold(
      topBar: AppTopBar(title: l.mergeTitle, subtitle: _items.isEmpty ? null : l.mergeHeader(_items.length, _pages)),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _items.isEmpty
                ? EmptyState(title: l.mergeTitle, body: l.mergeEmpty, icon: AppIcons.merge)
                : ReorderableListView.builder(
                    padding: const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, Space.x4),
                    buildDefaultDragHandles: false,
                    itemCount: _items.length,
                    onReorder: (from, to) => _change(() {
                      final item = _items.removeAt(from);
                      _items.insert(to > from ? to - 1 : to, item);
                    }),
                    itemBuilder: (context, i) {
                      final item = _items[i];
                      return Dismissible(
                        key: ValueKey(item.key),
                        direction: DismissDirection.endToStart,
                        onDismissed: (_) => _change(() => _items.remove(item)),
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: Space.x5),
                          color: c.danger.withValues(alpha: 0.12),
                          child: AppIcon(AppIcons.delete, color: c.danger),
                        ),
                        child: _Row(
                          item: item,
                          index: i,
                          onRemove: () => _change(() => _items.remove(item)),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x3),
            child: Row(
              children: [
                Expanded(child: SecondaryButton(label: l.mergeAddPdf, icon: AppIcons.pdf, dense: true, onPressed: _merging ? null : _addPdf)),
                const SizedBox(width: 10),
                Expanded(child: SecondaryButton(label: l.mergeAddPhotos, icon: AppIcons.gallery, dense: true, onPressed: _merging ? null : _addPhotos)),
              ],
            ),
          ),
        ],
      ),
      bottomBar: DecoratedBox(
        decoration: BoxDecoration(color: c.bg, border: Border(top: BorderSide(color: c.border))),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, Space.x4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _name,
                  onChanged: (_) => _nameTyped = true,
                  textInputAction: TextInputAction.done,
                  decoration: InputDecoration(labelText: l.mergeFileName, suffixText: '.pdf'),
                ),
                const SizedBox(height: Space.x2),
                if (limit != null || _items.length < 2)
                  Padding(
                    padding: const EdgeInsets.only(bottom: Space.x2),
                    child: Text(
                      limit ?? l.mergeTooFew,
                      style: context.text.bodySmall?.copyWith(color: limit != null ? c.danger : c.muted),
                    ),
                  ),
                PrimaryButton(
                  label: _items.isEmpty ? l.mergeTitle : l.mergeButton(_items.length),
                  icon: AppIcons.merge,
                  loading: _merging,
                  onPressed: canMerge ? _merge : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.index, required this.onRemove});

  final _Item item;
  final int index;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final thumb = item.thumb;
    return Padding(
      padding: const EdgeInsets.only(bottom: Space.x2),
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: Radii.lgR, side: BorderSide(color: c.border)),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Space.x1, Space.x2, Space.x1, Space.x2),
          child: Row(
            children: [
              ReorderableDragStartListener(
                index: index,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.x2, vertical: Space.x3),
                  child: AppIcon(AppIcons.dragHandle, color: c.muted),
                ),
              ),
              Container(
                width: 40,
                height: 52,
                decoration: BoxDecoration(color: c.surface2, borderRadius: BorderRadius.circular(6), border: Border.all(color: c.border)),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: thumb != null
                    ? Image.file(File(thumb), fit: BoxFit.cover, width: 40, height: 52)
                    : AppIcon(item.input.password != null ? AppIcons.lock : (item.photos ? AppIcons.gallery : AppIcons.pdf), size: 20, color: c.muted),
              ),
              const SizedBox(width: Space.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.input.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleSmall),
                    const SizedBox(height: 2),
                    Text(l.pdfPagesAndSize(item.input.pages, formatBytes(item.input.size)), style: context.text.bodySmall?.copyWith(color: c.muted)),
                  ],
                ),
              ),
              IconButton(tooltip: l.mergeRemove, onPressed: onRemove, icon: AppIcon(AppIcons.close, size: 20, color: c.muted)),
            ],
          ),
        ),
      ),
    );
  }
}
