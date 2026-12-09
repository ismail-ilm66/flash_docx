import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

/// Update 2: page thumbnails of a PDF for the tool screens (Split, Pages,
/// PDF to images). A locked file is unlocked into cache once; thumbnails
/// are drawn as they're asked for, one at a time; everything is deleted on
/// [dispose].
class PdfThumbnailer extends ChangeNotifier {
  PdfThumbnailer(this.input);

  final PdfInput input;
  final PdfEngine _engine = getIt<PdfEngine>();
  late final Directory _dir = Directory(p.join(getIt<PdfLibrary>().work.path, 'thumbs_${newId()}'));
  final _paths = <int, String>{};
  final _queued = <int>{};
  final _queue = <int>[];
  bool _running = false;
  bool _disposed = false;

  /// The file to draw from (unlocked copy for a locked one).
  String? drawPath;

  /// Each page's size as shown, once [open] is done.
  List<Size> sizes = const [];
  PdfError? error;

  Future<void> open() async {
    try {
      await _dir.create(recursive: true);
      var path = input.path;
      if (input.password != null) {
        path = p.join(_dir.path, 'unlocked.pdf');
        await _engine.decrypt(input.path, password: input.password!, out: path);
      }
      drawPath = path;
      sizes = await _engine.sizes(path);
    } on PdfException catch (e) {
      error = e.error;
    }
    if (!_disposed) notifyListeners();
  }

  /// Page [i]'s thumbnail, or null while it's drawn.
  String? thumb(int i) {
    final have = _paths[i];
    if (have != null) return have;
    if (_queued.add(i)) {
      _queue.add(i);
      unawaited(_pump());
    }
    return null;
  }

  Future<void> _pump() async {
    if (_running) return;
    _running = true;
    while (_queue.isNotEmpty && !_disposed) {
      final i = _queue.removeLast();
      final path = drawPath;
      if (path == null) break;
      final out = p.join(_dir.path, 't$i.jpg');
      try {
        await _engine.render(path, i, width: 240, out: out, quality: 75);
        _paths[i] = out;
        if (!_disposed) notifyListeners();
      } on PdfException {
        // Stays blank.
      }
    }
    _running = false;
  }

  @override
  void dispose() {
    _disposed = true;
    final path = drawPath;
    if (path != null) unawaited(_engine.closeRenderer(path));
    for (final t in _paths.values) {
      unawaited(FileImage(File(t)).evict());
    }
    unawaited(_dir.delete(recursive: true).then((_) {}, onError: (_) {}));
    super.dispose();
  }
}

/// One page in a tool's grid: its thumbnail, number, and a tick when
/// [selected].
class PdfPageThumb extends StatelessWidget {
  const PdfPageThumb({
    required this.path,
    required this.number,
    super.key,
    this.aspect = 1 / 1.414,
    this.selected = false,
    this.turns = 0,
    this.onTap,
  });

  final String? path;
  final int number;
  final double aspect;
  final bool selected;

  /// Extra quarter turns clockwise (Pages' Rotate, shown before saving).
  final int turns;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final img = path;
    final page = AspectRatio(
      aspectRatio: aspect,
      child: DecoratedBox(
        decoration: BoxDecoration(color: Colors.white, border: Border.all(color: c.border)),
        child: img == null ? null : Image.file(File(img), fit: BoxFit.fill, gaplessPlayback: true),
      ),
    );
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: selected ? c.accent : Colors.transparent, width: 2),
                color: selected ? c.accentSoft : null,
              ),
              child: Stack(
                children: [
                  Center(child: RotatedBox(quarterTurns: turns % 4, child: page)),
                  if (selected)
                    Positioned(
                      top: 4,
                      right: 4,
                      child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(color: c.accent, shape: BoxShape.circle),
                        child: Icon(Icons.check_rounded, size: 16, color: c.onAccent),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text('$number', style: context.text.labelMedium?.copyWith(color: selected ? c.accentText : c.muted)),
        ],
      ),
    );
  }
}
