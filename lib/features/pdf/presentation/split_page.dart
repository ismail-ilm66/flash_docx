import 'dart:async';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/page_ranges.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_job_sheet.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_navigation.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_thumbnails.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

enum _SplitMode { pick, each, everyN }

/// Update 2, U2-10: Split. Pick pages (a "1-3, 6" field and a thumbnail
/// grid, kept in step both ways) into one PDF; every page as its own PDF;
/// or every N pages (the last file takes the rest). The button says what
/// comes out.
class SplitPage extends StatefulWidget {
  const SplitPage({required this.input, super.key});

  final PdfInput input;

  @override
  State<SplitPage> createState() => _SplitPageState();
}

class _SplitPageState extends State<SplitPage> {
  late final _thumbs = PdfThumbnailer(widget.input)..addListener(_changed);
  final _field = TextEditingController();
  _SplitMode _mode = _SplitMode.pick;
  Set<int> _picked = {};
  int _n = 2;
  bool _working = false;

  int get _total => _thumbs.sizes.isNotEmpty ? _thumbs.sizes.length : widget.input.pages;

  @override
  void initState() {
    super.initState();
    unawaited(_thumbs.open());
  }

  @override
  void dispose() {
    _thumbs
      ..removeListener(_changed)
      ..dispose();
    _field.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  RangeResult get _parsed => parsePageRanges(_field.text, _total);

  void _typed(String _) {
    final r = _parsed;
    setState(() {
      if (r is RangeOk) _picked = r.pages.toSet();
    });
  }

  void _toggle(int i) {
    setState(() {
      _picked = {..._picked};
      if (!_picked.remove(i)) _picked.add(i);
      _field.text = formatPageRanges(_picked);
    });
  }

  String? _fieldError() {
    final l = context.l10n;
    return switch (_parsed) {
      RangeMissingPage(:final page) => l.splitBadPage(page, _total),
      RangeBadInput() => l.splitHint,
      RangeOk() => null,
    };
  }

  List<List<int>> _groups() => switch (_mode) {
        _SplitMode.pick => [(_picked.toList()..sort())],
        _SplitMode.each => [for (var i = 0; i < _total; i++) [i]],
        _SplitMode.everyN => everyN(_total, _n),
      };

  Future<void> _split() async {
    final l = context.l10n;
    final input = widget.input;
    final groups = _groups();
    final lib = getIt<PdfLibrary>();
    final names = [
      for (final g in groups)
        _mode == _SplitMode.everyN && groups.length > 1 ? PdfLibrary.splitName(input.name, g).replaceAll(' – page ', ' – page ') : PdfLibrary.splitName(input.name, g),
    ];
    final outs = [for (final n in names) await lib.workFile(n)];
    if (!mounted) return;
    setState(() => _working = true);
    final job = getIt<PdfEngine>().split(input.path, groups: groups, outs: outs, password: input.password, inPages: _total);
    final r = await runPdfJob(context, job, label: (c, d, t) => c.l10n.pdfProgressSplitting(d, t));
    if (mounted) setState(() => _working = false);
    if (r.value == null || !mounted) return;
    final folder = input.document?.folder;
    if (groups.length == 1) {
      await saveToolResult(context, outs.first, title: names.first, source: PdfSource.split, folder: folder, replace: true);
      return;
    }
    for (final (i, out) in outs.indexed) {
      if (!mounted) return;
      await saveToolResult(context, out, title: names[i], source: PdfSource.split, folder: folder, open: false);
    }
    if (!mounted) return;
    context.showSnack(l.splitDoneFiles(outs.length, PdfLibrary.withSuffix(input.name, l.pdfSuffixSplit)));
    context.go(Routes.home);
  }

  String _buttonLabel() {
    final l = context.l10n;
    return switch (_mode) {
      _SplitMode.pick => l.splitMakePdf(_picked.length),
      _SplitMode.each => l.splitMakeFiles(_total),
      _SplitMode.everyN => (_total + _n - 1) ~/ _n == 1 ? l.splitMakePdf(_total) : l.splitMakeFiles((_total + _n - 1) ~/ _n),
    };
  }

  bool get _canSplit => switch (_mode) {
        _SplitMode.pick => _picked.isNotEmpty && _parsed is RangeOk,
        _SplitMode.each => _total > 1,
        _SplitMode.everyN => _total > 1 && _n < _total,
      };

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final err = _thumbs.error;
    return AppScaffold(
      topBar: AppTopBar(title: l.splitTitle, subtitle: widget.input.name),
      body: err != null
          ? ErrorView(message: pdfErrorMessage(context, err))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Space.x4, Space.x1, Space.x4, Space.x3),
                  child: SegmentedPills<_SplitMode>(
                    values: _SplitMode.values,
                    selected: _mode,
                    scrollable: true,
                    labelOf: (m) => switch (m) {
                      _SplitMode.pick => l.splitModePick,
                      _SplitMode.each => l.splitModeEach,
                      _SplitMode.everyN => l.splitModeEvery,
                    },
                    onChanged: (m) => setState(() => _mode = m),
                  ),
                ),
                if (_mode == _SplitMode.pick)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x3),
                    child: TextField(
                      controller: _field,
                      keyboardType: TextInputType.phone,
                      onChanged: _typed,
                      decoration: InputDecoration(hintText: l.splitHint, errorText: _field.text.isEmpty ? null : _fieldError(), errorMaxLines: 2),
                    ),
                  )
                else if (_mode == _SplitMode.each)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x3),
                    child: Text(l.splitEachHint, style: context.text.bodyMedium?.copyWith(color: c.muted)),
                  )
                else
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x3),
                    child: Row(
                      children: [
                        IconButton.outlined(onPressed: _n > 1 ? () => setState(() => _n--) : null, icon: const Icon(Icons.remove_rounded)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.x3),
                          child: Text('$_n', style: context.text.titleLarge),
                        ),
                        IconButton.outlined(onPressed: _n < _total - 1 ? () => setState(() => _n++) : null, icon: const Icon(Icons.add_rounded)),
                        const SizedBox(width: Space.x3),
                        Expanded(
                          child: Text(
                            l.splitEveryHint(_n, (_total + _n - 1) ~/ _n),
                            style: context.text.bodyMedium?.copyWith(color: c.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: _thumbs.sizes.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : GridView.builder(
                          padding: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, Space.x4),
                          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: 3, mainAxisSpacing: Space.x2, crossAxisSpacing: Space.x2, childAspectRatio: 0.66),
                          itemCount: _total,
                          itemBuilder: (context, i) {
                            final s = _thumbs.sizes[i];
                            final inGroup = switch (_mode) {
                              _SplitMode.pick => _picked.contains(i),
                              _ => false,
                            };
                            return PdfPageThumb(
                              path: _thumbs.thumb(i),
                              number: i + 1,
                              aspect: s.width / s.height,
                              selected: inGroup,
                              onTap: _mode == _SplitMode.pick ? () => _toggle(i) : null,
                            );
                          },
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
            child: PrimaryButton(label: _buttonLabel(), icon: AppIcons.split, loading: _working, onPressed: _canSplit && !_working ? _split : null),
          ),
        ),
      ),
    );
  }
}
