import 'dart:io';

import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/utils/date_format.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/domain/page_ranges.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flutter/foundation.dart';
import 'package:fpdart/fpdart.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;

/// Update 2, U2-02: PDF files in the library. A tool's result, or a PDF the
/// user saves from the viewer, becomes a document of its own (its file in
/// the document's folder, a page-1 thumbnail next to it); Home shows it at
/// once (the documents stream).
@lazySingleton
class PdfLibrary {
  PdfLibrary(this._engine, this._files, this._add, this._processor);

  final PdfEngine _engine;
  final FileStore _files;
  final AddPdfFile _add;
  final ImageProcessor _processor;

  /// v1.4 R3, V14-K: the PDF saved last (any tool, or the viewer) and when
  /// Save was tapped. Home shows it on All, at the top, tinted for 2 s,
  /// then sets this back to null.
  static final saved = ValueNotifier<({String id, DateTime at})?>(null);

  /// R2-09: [path] is in the app's own storage (its cache, where PDFs from
  /// other apps are copied, or its files), so saving can move it.
  bool owns(String path) =>
      p.isWithin(p.dirname(_files.captureTemp.path), path) || p.isWithin(_files.root.path, path);

  /// Tool outputs and unlocked copies for the viewer, until they're saved
  /// (cleared on launch).
  Directory get work => Directory(p.join(p.dirname(_files.captureTemp.path), 'flashdox_pdf'));

  /// A new empty file path in [work], named [name].pdf.
  Future<String> workFile(String name) async {
    final dir = Directory(p.join(work.path, newId()));
    await dir.create(recursive: true);
    return p.join(dir.path, '${safeName(name)}.pdf');
  }

  Future<void> cleanWork() async {
    try {
      if (work.existsSync()) await work.delete(recursive: true);
    } on FileSystemException {
      // Busy files go next launch.
    }
  }

  /// Page 1 of a saved PDF, for Home and the pickers.
  String thumbPath(ScanDocument doc) => p.join(_files.docDir(doc.id).path, 'thumb.jpg');

  /// [path] into the library as [title] ("(2)" when taken): copied, or
  /// moved when it's a tool's own output ([move]). A locked file is saved
  /// locked (its password is never stored).
  ///
  /// R2-09: [info] is what the caller already knows (the viewer: pages,
  /// locked, size), so the file isn't opened again; the row goes in first
  /// and the thumbnail follows in the background, from [firstPage] (page 1
  /// as the viewer drew it) when given.
  Future<Either<Failure, ScanDocument>> save(
    String path, {
    required String title,
    PdfSource source = PdfSource.imported,
    DocFolder? folder,
    bool move = false,
    int? pages,
    PdfInfo? info,
    String? firstPage,
  }) async {
    final total = Stopwatch()..start();
    final tapped = DateTime.now();
    final PdfInfo known;
    try {
      known = info ?? await _engine.info(path);
    } on PdfException catch (e) {
      return Left(PdfFailure(e.error.name));
    }
    final infoMs = total.elapsedMilliseconds;
    var moveMs = 0;
    var dbMs = 0;
    final r = await _add(
      filePath: path,
      title: title,
      info: PdfFileInfo(path: path, pageCount: known.pages > 0 ? known.pages : (pages ?? 0), fileSize: known.size, locked: known.locked, source: source),
      folder: folder,
      move: move,
      onTimings: (m, d) => (moveMs, dbMs) = (m, d),
    );
    final rowMs = total.elapsedMilliseconds;
    return r.map((doc) {
      saved.value = (id: doc.id, at: tapped);
      if (!known.locked) {
        _thumb(doc, firstPage: firstPage).whenComplete(() {
          FileStore.pdfThumbs.value++;
          PerfLog.tagged('PDF', {
            'op': 'save',
            'info_ms': info == null ? infoMs : 0,
            'move_ms': moveMs,
            'db_ms': dbMs,
            'thumb_ms': total.elapsedMilliseconds - rowMs,
            'total_ms': total.elapsedMilliseconds,
            'moved': move,
          });
        }).ignore();
      }
      return doc;
    });
  }

  /// Page 1 at 360 px, in the background (Home shows a PDF tile until then).
  Future<void> _thumb(ScanDocument doc, {String? firstPage}) async {
    final pdf = doc.pdf;
    if (pdf == null) return;
    // R2-09: page 1 as the viewer drew it, scaled to 360 px on the light
    // worker; drawn again only when the viewer never drew it.
    final page = firstPage == null ? null : await _processor.imageSize(firstPage).then<({int width, int height})?>((s) => s, onError: (_) => null);
    if (page != null && page.width > 0) {
      try {
        await _processor.resizeExact(firstPage!, 360, (360 * page.height / page.width).round(), outputPath: thumbPath(doc), jpegQuality: 80);
        return;
      } on Object {
        // Drawn from the file below.
      }
    }
    try {
      await _engine.render(pdf.path, 0, width: 360, out: thumbPath(doc), quality: 80);
      await _engine.closeRenderer(pdf.path);
    } on PdfException {
      // No thumbnail: the tile shows a PDF icon.
    }
  }

  /// A name safe for a file ("/" and the like replaced).
  static String safeName(String name) {
    final s = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '_').trim();
    return s.isEmpty ? 'Document' : (s.length > 80 ? s.substring(0, 80) : s);
  }

  /// U2-02 / R2-07 names: "Rent agreement – A4", "– Locked", "– Signed"…
  static String withSuffix(String name, String suffix) => '$name – $suffix';

  /// R2-07: "Rent agreement – Split (1-3, 6)" or "… – Split (p. 4)".
  static String splitName(String name, List<int> pages) {
    if (pages.length == 1) return '$name – Split (p. ${pages.first + 1})';
    return '$name – Split (${rangesOf(pages)})';
  }

  /// 0-based pages as 1-based ranges: [0,1,2,5] → "1-3, 6".
  static String rangesOf(List<int> pages) => formatPageRanges(pages);

  /// R2-07: a merge the user gave no name: "FD Scanner – Merged – 10 Dec,
  /// 9.30 PM".
  static String mergedName(DateTime at, {bool? use24}) => 'FD Scanner – Merged – ${DateFmt.fileStamp(at, use24: use24)}';
}
