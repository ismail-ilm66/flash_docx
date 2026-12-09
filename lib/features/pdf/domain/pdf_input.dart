import 'package:flash_dox/features/documents/domain/entities/entities.dart';

/// Update 2: the PDF a viewer or tool works on: a file in cache (opened
/// from the phone or another app) or a saved one ([document]). [password]
/// is kept in memory only, while the file is open.
class PdfInput {
  const PdfInput({
    required this.path,
    required this.name,
    required this.pages,
    this.size = 0,
    this.password,
    this.document,
    this.scan,
  });

  factory PdfInput.saved(ScanDocument doc, {String? password}) => PdfInput(
        path: doc.pdf!.path,
        name: doc.title,
        pages: doc.pdf!.pageCount,
        size: doc.pdf!.fileSize,
        password: password,
        document: doc,
      );

  final String path;

  /// Without ".pdf".
  final String name;
  final int pages;
  final int size;
  final String? password;
  final ScanDocument? document;

  /// A scan made into a PDF for this tool (its share settings); Pages and
  /// Sign work on the scan itself.
  final ScanDocument? scan;

  bool get saved => document != null;
  bool get locked => password != null || (document?.pdf?.locked ?? false);

  PdfInput copyWith({String? path, String? name, int? pages, int? size, String? password, ScanDocument? document}) => PdfInput(
        path: path ?? this.path,
        name: name ?? this.name,
        pages: pages ?? this.pages,
        size: size ?? this.size,
        password: password ?? this.password,
        document: document ?? this.document,
        scan: scan,
      );
}
