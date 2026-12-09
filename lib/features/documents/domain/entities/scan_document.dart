import 'package:flash_dox/features/documents/domain/entities/activity.dart';
import 'package:flash_dox/features/documents/domain/entities/enums.dart';
import 'package:flash_dox/features/documents/domain/entities/name_suggestion.dart';
import 'package:flash_dox/features/documents/domain/entities/pdf_file_info.dart';
import 'package:flash_dox/features/documents/domain/entities/scan_page.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'scan_document.freezed.dart';
part 'scan_document.g.dart';

@freezed
abstract class ScanDocument with _$ScanDocument {
  const factory ScanDocument({
    required String id,
    required String title,
    required ScanMode mode,
    required List<ScanPage> pages,
    required DateTime createdAt,
    required DateTime updatedAt,
    Activity? lastActivity,
    @Default(DocFolder.other) DocFolder folder,
    NameSuggestion? suggestion,

    /// Bytes of all page files on disk (originals and caches).
    @Default(0) int sizeBytes,

    /// Update 2, U2-02: a PDF file (imported, or a PDF tool's result)
    /// rather than a scan; it has no pages.
    @JsonKey(fromJson: _pdfFromJson, toJson: _pdfToJson) PdfFileInfo? pdf,
  }) = _ScanDocument;
  const ScanDocument._();

  factory ScanDocument.fromJson(Map<String, dynamic> json) =>
      _$ScanDocumentFromJson(json);

  List<ScanPage> get sortedPages =>
      [...pages]..sort((a, b) => a.order.compareTo(b.order));

  ScanPage? get cover => sortedPages.firstOrNull;

  ScanPage? pageOfSide(CardSide side) =>
      pages.where((p) => p.side == side).firstOrNull;

  /// Update 2, U2-02: a PDF file, not a scan.
  bool get isPdfFile => pdf != null;
}

PdfFileInfo? _pdfFromJson(Map<String, dynamic>? json) => json == null ? null : PdfFileInfo.fromJson(json);
Map<String, dynamic>? _pdfToJson(PdfFileInfo? pdf) => pdf?.toJson();
