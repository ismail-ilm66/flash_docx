import 'dart:typed_data';

import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/edge_models_spec.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/features/editor/domain/snap_guide.dart';
import 'package:flash_dox/features/export/domain/shrink_to_fit.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';

export 'package:flash_dox/features/editor/domain/edge_models_spec.dart';

/// Implemented with OpenCV in `data/`. All methods run off the UI isolate.
abstract interface class ImageProcessor {
  /// Finds the document corners. Returns null when no document-like shape is
  /// found. [snapAspectRatio] snaps the result to a known card ratio.
  /// [imported]: the page came from the gallery, Files or share-in (R2-16
  /// §1.5: the same rule as its import, "fills the photo" on 2 sides).
  Future<Quad?> detectEdges(String imagePath, {double? snapAspectRatio, bool imported = false});

  /// The one job per new photo (camera, Photos, Files, share-in). The
  /// original at [sourcePath] is never modified. Writes the editor's base
  /// preview to [previewOut], detects the document, measures sharpness and
  /// brightness, and returns the auto edits.
  ///
  /// When nothing is found the crop becomes [guide] (the on-screen frame in
  /// ID / passport modes, which is also searched first) or a 5 % inset.
  /// [outputAspect] forces the warp to the real card shape. [capture] is what
  /// the camera knew at the shutter (P0-1; null for imports): the original is
  /// made upright from it and the EXIF tag, and [guide] (given in the
  /// portrait capture) is turned by how the phone was held.
  Future<AutoEditsResult> ingest(
    String sourcePath, {
    required String previewOut,
    double? snapAspectRatio,
    Quad? guide,
    double? outputAspect,
    FilterType filter = FilterType.auto,
    CaptureMeta? capture,
    Quad? live,
    Object? perfPage,
    JobPriority priority = JobPriority.interactive,
    bool detectV2 = false,
    EdgeModelsSpec? models,
  });

  /// Enhance preview (filter only; sliders are applied live in the UI).
  /// [workPath] caches the cropped page at preview size between calls, and
  /// [autoBasePath] the Auto result that Colour Boost and Grayscale build on.
  /// Interactive lane unless [priority] says otherwise (neighbour prefetch).
  Future<String> renderLook(
    String originalPath,
    PageEdits edits, {
    required String workPath,
    required String outputPath,
    String? autoBasePath,
    JobPriority priority = JobPriority.interactive,
    CancelToken? cancel,
  });

  /// Round 6, P0-2: the page cropped, turned and cleaned once at
  /// [longEdge], written losslessly to [outputPath], plus a preview-size
  /// copy at [previewPath]. [card]: the ID colour clean-up strength;
  /// [quick]: the low-RAM bilateral clean-up on quiet photos.
  Future<String> renderCleanBase(
    String originalPath,
    PageEdits edits, {
    required int longEdge,
    required String outputPath,
    required String previewPath,
    bool card = false,
    bool quick = false,
    JobPriority priority = JobPriority.background,
    CancelToken? cancel,
  });

  /// Round 11, P1-11: fingers holding the page, found on [edits]' cropped
  /// page at preview size (the Enhance work image at [workPath]) before any
  /// filter. Writes their mask to [maskOut] and returns their outlines
  /// (normalised to the page), or null when there are none.
  Future<List<List<Pt>>?> findFingers(
    String originalPath,
    PageEdits edits, {
    required String workPath,
    required String maskOut,
    JobPriority priority = JobPriority.background,
    CancelToken? cancel,
  });

  /// Enhance's image from the cleaned base's preview copy; [autoPath]
  /// caches the Auto result Colour Boost and Grayscale build on.
  Future<String> renderLookFromClean(
    String cleanPreviewPath,
    PageEdits edits, {
    required String outputPath,
    String? autoPath,
    JobPriority priority = JobPriority.interactive,
    CancelToken? cancel,
  });

  /// An export page from its cleaned base: filter, sliders, signatures, at
  /// most [maxLongEdge] (null: the base's own size).
  Future<String> renderFromClean(
    String basePath,
    PageEdits edits, {
    required String outputPath,
    int? maxLongEdge,
    int jpegQuality,
    JobPriority priority,
    CancelToken? cancel,
  });

  /// Round 11h, P0-37: a page's finished result in ONE filter run, at the
  /// export size: the export JPEG ([exportOut], [longEdge] px, q
  /// [jpegQuality]), then from the same pixels, only shrunk, Enhance's
  /// 1200 px image ([lookOut], when given) and the 240 px thumbnail
  /// ([thumbOut]). A newer finish of the same page replaces a queued
  /// older one.
  Future<String> renderFinished(
    String basePath,
    PageEdits edits, {
    required int? longEdge,
    required int jpegQuality,
    required String exportOut,
    required String thumbOut,
    String? lookOut,
    JobPriority priority,
    CancelToken? cancel,
    String? pageId,
  });

  /// Round 11h, P0-37: a 240 px thumbnail of an already finished image,
  /// decoded at 1/2 – 1/8 straight from the JPEG (never in full).
  Future<String> thumbnail(
    String src, {
    required String outputPath,
    int longEdge,
    JobPriority priority,
    String? pageId,
  });

  /// An ID card / passport side from its cleaned base (see [renderCard]).
  Future<String> renderCardFromClean(
    String basePath,
    PageEdits edits, {
    required double widthMm,
    required double heightMm,
    required int dpi,
    required String outputPath,
  });

  /// Max file size (feature 2): finds the best [ShrinkStep] at which the
  /// [bases] (2000 px page renders) plus [overheadBytes] fit [targetBytes],
  /// and on a fit writes each page at that step to [outputs]. Background lane.
  Future<ShrinkOutcome> shrinkPages(
    List<String> bases, {
    required int targetBytes,
    required int overheadBytes,
    required bool grayscale,
    required List<String> outputs,
    int minEdge = ShrinkToFit.minEdge,
  });

  /// Round 11 (Reduce size): one picture as small as [maxBytes], at a pixel
  /// size ([boxW] × [boxH], [exact] or fitted; or [longSide]), in
  /// [outputPath]'s format, without metadata. Its size and whether it fits.
  Future<({int bytes, bool fits})> reduceImage(
    String src, {
    required String outputPath,
    required int maxBytes,
    int? boxW,
    int? boxH,
    bool exact = false,
    int? longSide,
  });

  /// A passport photo (feature 5) at its print size and [dpi]. Background.
  Future<String> renderPhoto(
    String originalPath,
    PageEdits edits, {
    required double widthMm,
    required double heightMm,
    required int dpi,
    required String outputPath,
  });

  /// Round 10, P1-8: the passport photo sheet as a JPEG at [dpi] (see
  /// `photoSheetImage` in the pipeline). [items] are in millimetres.
  Future<String> renderPhotoSheet({
    required List<String> photoPaths,
    required List<int> photoOf,
    required List<({double x, double y, double w, double h})> items,
    required double paperWidthMm,
    required double paperHeightMm,
    required bool cutLines,
    required String outputPath,
    int dpi = 300,
    String? footerPng,
  });

  /// Turns a fresh camera photo upright in place (P0-1: EXIF, then what
  /// [capture] says; null for imports). Interactive lane. Returns the
  /// `[orient]` line.
  Future<String> normalizeCapture(String path, CaptureMeta? capture);

  /// [src] at exactly [width] × [height] px (cover, centre crop) at
  /// [outputPath] (JPEG or PNG by extension). Background lane.
  Future<String> resizeExact(String src, int width, int height, {required String outputPath, int jpegQuality = 92});

  /// Round 11: [src] with a white strip under it holding the Flash Dox
  /// footer badge ([footerPng]). JPEG or PNG by [outputPath]'s extension.
  Future<String> stampFooter(
    String src, {
    required String footerPng,
    required String outputPath,
    int jpegQuality = 92,
  });

  /// Round 11j, P0-40: an imported picture ([sourcePath], JPEG, PNG or
  /// WebP) written as the page's original at [outputPath]: upright, at most
  /// 3264 px, a JPEG; decoded reduced on the worker, never on the UI.
  Future<void> importOriginal(String sourcePath, {required String outputPath, Object? perfPage, JobPriority priority = JobPriority.interactive});

  /// Round 11i, P0-38: each `source → target` JPEG turned [turns] quarter
  /// turns clockwise, at [jpegQuality]: a page that was only turned reuses
  /// its finished result instead of a second warp, clean-up and filter.
  Future<void> turnImages(
    Map<String, String> files, {
    required int turns,
    required int jpegQuality,
    JobPriority priority = JobPriority.background,
  });

  /// Writes 8-bit gray pixels as a PNG (a segmentation mask).
  Future<void> writeGrayImage(Uint8List data, int width, int height, String outputPath);

  /// The upright photo at preview size, enhanced ([enhance]) and with
  /// [background] behind the person ([maskPath]; without a mask only the
  /// enhancement applies), for the passport photo
  /// screen's live preview.
  Future<String> previewWithBackground(
    String photoPath,
    String? maskPath,
    PhotoBackground background, {
    required String outputPath,
    PhotoEnhance enhance = PhotoEnhance.off,
  });

  /// The upright photo's [region] at most [longEdge] px as a JPEG at
  /// [outputPath], for segmenting just the passport crop. Returns its size.
  Future<({int width, int height})> renderRegion(
    String photoPath,
    FracRect region, {
    required int longEdge,
    required String outputPath,
  });

  /// Writes a whole-photo person mask that is sharp inside [region]: [base]
  /// (the coarse whole-photo mask, or none) with [data] ([width] ×
  /// [height] gray, covering [region]) pasted over it.
  Future<void> composeMask(
    String? base,
    Uint8List data,
    int width,
    int height,
    FracRect region,
    String outputPath,
  );

  /// Scan from paper (feature 4): a photo of a signature → transparent PNG
  /// at [outputPath], made upright from [capture] first. Throws when no
  /// ink is found.
  Future<String> signatureFromPhoto(String photo, {required String outputPath, CaptureMeta? capture});

  /// All six filter thumbnails for one page in one job (240 px, the light
  /// worker). Round 11l, P0-45: from [cleanPreviewPath] (the page's cleaned
  /// copy, else its crop-only placeholder), a quick sketch of each filter;
  /// [finishedThumb] (the page's filter and its finished thumbnail) is used
  /// as it is; the Original one from [rawPath] when given.
  Future<void> renderFilterStrip(
    String cleanPreviewPath, {
    required Map<FilterType, String> outputs,
    String? rawPath,
    (FilterType, String)? finishedThumb,
    JobPriority priority = JobPriority.interactive,
    CancelToken? cancel,
  });

  /// R2-08 e: [photo] with [crop] drawn on it and [label] written on it
  /// (the light worker), for the hidden detection test files.
  Future<void> drawDetectionTest(String photo, Quad? crop, String label, {required String outputPath});

  /// The fast placeholder (P0-4): crop + rotate only, 600 px, no filter,
  /// interactive lane. Never the uncropped photo.
  Future<String> renderQuick(
    String originalPath,
    PageEdits edits, {
    required String outputPath,
    JobPriority priority,
  });

  /// Processed preview + thumbnail for the viewer, from one decode.
  Future<void> renderPageCaches(
    String originalPath,
    PageEdits edits, {
    required String processedOut,
    required String thumbOut,
  });

  /// Renders [edits] onto the original and writes a JPEG/PNG to [outputPath].
  /// Returns the output path. [cancel] drops the job if it hasn't started.
  Future<String> render(
    String originalPath,
    PageEdits edits, {
    required RenderSize size,
    required String outputPath,
    int jpegQuality,
    JobPriority priority,
    CancelToken? cancel,
  });

  /// v1.4 B21-1: the cropped page as [edits] turns it, gray, at most
  /// 1000 px long, into [outputPath], and the same turned 180° into
  /// [turnedPath]: text recognition reads its direction.
  Future<void> renderOrientProbe(
    String originalPath,
    PageEdits edits, {
    required String outputPath,
    required String turnedPath,
    JobPriority priority = JobPriority.interactive,
  });

  /// Full-resolution crop + rotate → gray → mild contrast → denoise, for text
  /// recognition. Ignores the filter and sliders in [edits].
  Future<String> renderForOcr(
    String originalPath,
    PageEdits edits, {
    required String outputPath,
  });

  /// One card side for print at real size and [dpi] (never above native),
  /// encoded once to [outputPath] (P1-9).
  Future<String> renderCard(
    String originalPath,
    PageEdits edits, {
    required double widthMm,
    required double heightMm,
    required int dpi,
    required String outputPath,
  });

  /// Round 11l, P1-25: the page candidates ingest found on the work copy at
  /// [previewPath], so [snapCandidates] doesn't look for them again.
  void noteCandidates(String previewPath, List<Quad> ranked);

  /// Candidate lines and corners for magnetic crop handles (P1-3), from the
  /// editor's base preview.
  Future<SnapCandidates> snapCandidates(
    String previewPath, {
    double? aspectHint,
  });

  /// Pixel size of an image without decoding it fully.
  Future<({int width, int height})> imageSize(String imagePath);
}

class AutoEditsResult {
  const AutoEditsResult({
    required this.edits,
    required this.detected,
    this.sharpness,
    this.cardSharpness,
    this.brightness,
    this.width,
    this.height,
    this.candidates = const [],
    this.orientation,
    this.blurry = false,
    this.detectLine = '',
    this.modelSrc,
    this.modelMs,
  });

  /// R2-08: the `[FD-DETECT]` line of this page's detection.
  final String detectLine;

  /// v1.4 B2-1: `models` / `fallback` / `slow` when the corner models ran
  /// for this page, else null (classic detection only).
  final String? modelSrc;

  /// v1.4 B2-1: A + B together (ms), for the time limit.
  final double? modelMs;

  /// The models found the page by themselves (no yellow dot in Magic).
  bool get byModels => modelSrc == 'models';

  final PageEdits edits;

  /// Round 6, P1-1: part of the page is much blurrier than the rest (the
  /// phone moved during the shot). Document camera shots only.
  final bool blurry;

  /// The `[orient]` line (P0-1), for the dev-build label on Adjust edges.
  final String? orientation;

  /// False when the crop is a fallback and the user should be told to drag
  /// the corners.
  final bool detected;

  /// Capture checks (see `CaptureChecks`). null when not measured.
  final double? sharpness;

  /// ID / passport: sharpness of the warped card itself (P0-2).
  final double? cardSharpness;
  final double? brightness;

  /// Original photo size in pixels (upright).
  final int? width;
  final int? height;

  /// Top detection candidates, best first (magnetic corners).
  final List<Quad> candidates;
}
