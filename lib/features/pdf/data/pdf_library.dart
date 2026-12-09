import 'dart:io';

import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:fpdart/fpdart.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;

/// Update 2, U2-02: PDF files in the library. A tool's result, or a PDF the
/// user saves from the viewer, becomes a document of its own (its file in
/// the document's folder, a page-1 thumbnail next to it); Home shows it at
/// once (the documents stream).
@lazySingleton
class PdfLibrary {
  PdfLibrary(this._engine, this._files, this._add);

  final PdfEngine _engine;
  final FileStore _files;
  final AddPdfFile _add;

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
  Future<Either<Failure, ScanDocument>> save(
    String path, {
    required String title,
    PdfSource source = PdfSource.imported,
    DocFolder? folder,
    bool move = false,
  }) async {
    final PdfInfo info;
    try {
      info = await _engine.info(path);
    } on PdfException catch (e) {
      return Left(PdfFailure(e.error.name));
    }
    final r = await _add(
      filePath: path,
      title: title,
      info: PdfFileInfo(path: path, pageCount: info.pages, fileSize: info.size, locked: info.locked, source: source),
      folder: folder,
      move: move,
    );
    return r.map((doc) {
      if (!info.locked) _thumb(doc);
      return doc;
    });
  }

  /// Page 1 at 360 px, in the background (Home shows a PDF tile until then).
  Future<void> _thumb(ScanDocument doc) async {
    final pdf = doc.pdf;
    if (pdf == null) return;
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

  /// U2-02 names: "Rent agreement – A4", "– locked", "– signed"…
  static String withSuffix(String name, String suffix) => '$name – $suffix';

  /// U2-10: "Rent agreement (1-3, 6)" or "Rent agreement – page 4".
  static String splitName(String name, List<int> pages) {
    if (pages.length == 1) return '$name – page ${pages.first + 1}';
    return '$name (${rangesOf(pages)})';
  }

  /// 0-based pages as 1-based ranges: [0,1,2,5] → "1-3, 6".
  static String rangesOf(List<int> pages) {
    final sorted = [...pages]..sort();
    final parts = <String>[];
    var i = 0;
    while (i < sorted.length) {
      var j = i;
      while (j + 1 < sorted.length && sorted[j + 1] == sorted[j] + 1) {
        j++;
      }
      parts.add(i == j ? '${sorted[i] + 1}' : '${sorted[i] + 1}-${sorted[j] + 1}');
      i = j + 1;
    }
    return parts.join(', ');
  }

  /// "Merged – 6 Dec 2026".
  static String mergedName(DateTime at) {
    const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return 'Merged – ${at.day} ${months[at.month - 1]} ${at.year}';
  }
}
