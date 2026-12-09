import 'package:equatable/equatable.dart';

/// Update 2, U2-02: how a PDF in the library came to be.
enum PdfSource { imported, merged, split, edited, resized, locked, unlocked, signed, images }

/// Update 2, U2-02: a PDF file in the library (`ScanDocument.pdf`), next to
/// the scans: an imported PDF or a PDF tool's result. It has no scan pages;
/// it opens in the PDF viewer.
class PdfFileInfo extends Equatable {
  const PdfFileInfo({
    required this.path,
    required this.pageCount,
    required this.fileSize,
    this.locked = false,
    this.source = PdfSource.imported,
  });

  factory PdfFileInfo.fromJson(Map<String, dynamic> json) => PdfFileInfo(
        path: json['path'] as String,
        pageCount: (json['pageCount'] as num).toInt(),
        fileSize: (json['fileSize'] as num).toInt(),
        locked: json['locked'] as bool? ?? false,
        source: PdfSource.values.where((s) => s.name == json['source']).firstOrNull ?? PdfSource.imported,
      );

  /// The file, in the document's folder.
  final String path;
  final int pageCount;

  /// Bytes.
  final int fileSize;

  /// Opens only with a password.
  final bool locked;
  final PdfSource source;

  Map<String, dynamic> toJson() => {
        'path': path,
        'pageCount': pageCount,
        'fileSize': fileSize,
        'locked': locked,
        'source': source.name,
      };

  PdfFileInfo copyWith({String? path, int? pageCount, int? fileSize, bool? locked, PdfSource? source}) => PdfFileInfo(
        path: path ?? this.path,
        pageCount: pageCount ?? this.pageCount,
        fileSize: fileSize ?? this.fileSize,
        locked: locked ?? this.locked,
        source: source ?? this.source,
      );

  @override
  List<Object?> get props => [path, pageCount, fileSize, locked, source];
}
