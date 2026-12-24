import 'package:flash_dox/features/documents/domain/entities/enums.dart';
import 'package:flash_dox/features/documents/domain/entities/page_edits.dart';
import 'package:flash_dox/features/documents/domain/entities/quad.dart';
import 'package:freezed_annotation/freezed_annotation.dart';

part 'scan_page.freezed.dart';
part 'scan_page.g.dart';

@freezed
abstract class ScanPage with _$ScanPage {
  const factory ScanPage({
    required String id,
    required String documentId,
    required String originalPath,
    required PageEdits edits,
    required int order,
    /// ID card only.
    CardSide? side,
    /// Cache, rebuilt when edits change.
    String? processedPath,
    String? thumbPath,
    /// Cache, cleared when edits change.
    String? ocrText,

    /// v1.4 B2-1: how the corner models decided for this page (`models`,
    /// `fallback`, `slow`), or null when they didn't run.
    String? detectSrc,

    /// v1.4 B2-2: Flash Magic wasn't sure about this page (the models didn't
    /// agree, or it failed): a yellow dot in the viewer until the user has
    /// opened it on Adjust edges.
    @Default(false) bool needsCheck,
    /// Transient: false when auto edge detection fell back to a default crop
    /// and the user should be nudged to drag the corners. Not persisted.
    @JsonKey(includeFromJson: false, includeToJson: false)
    @Default(true)
    bool edgesDetected,
    /// R2-16 §1.5, transient: the crop the import or capture found (what
    /// Adjust edges showed first), which the Auto button restores, and
    /// whether the picture was imported. Not persisted: a page without it
    /// (reopened, or a restored draft) is detected again.
    @JsonKey(includeFromJson: false, includeToJson: false)
    Quad? detectedCrop,
    @JsonKey(includeFromJson: false, includeToJson: false)
    @Default(false)
    bool imported,
  }) = _ScanPage;
  const ScanPage._();

  factory ScanPage.fromJson(Map<String, dynamic> json) =>
      _$ScanPageFromJson(json);

  /// Returns a copy with new edits and invalidated caches.
  ScanPage withEdits(PageEdits e) => copyWith(
        edits: e,
        processedPath: null,
        thumbPath: null,
        ocrText: null,
      );

  /// A small image for lists: the thumbnail, else the processed preview.
  /// Never the original photo (P0-4); null means "placeholder".
  String? get listImagePath => thumbPath ?? processedPath;
}
