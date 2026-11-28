import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/entities/render_size.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/photo/domain/background_segmenter.dart';
import 'package:flash_dox/features/photo/domain/person_masker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:injectable/injectable.dart';

/// The person mask for a passport photo: the [PersonMasker] on an 800 px
/// copy of the whole photo, then (round 11f, P0-31) on the head and
/// shoulders around the face, pasted in. Every image step runs in the
/// worker isolate.
@LazySingleton(as: BackgroundSegmenter)
class MlKitBackgroundSegmenter implements BackgroundSegmenter {
  MlKitBackgroundSegmenter(this._processor, this._files, this._masker);

  final ImageProcessor _processor;
  final FileStore _files;
  final PersonMasker _masker;

  /// false after a failure that means "not on this phone".
  bool _available = true;

  /// The face box grown 1.6× wide and 2.2× tall about its centre, inside
  /// the photo (fractions).
  @visibleForTesting
  static FracRect headAndShoulders(List<double> face) {
    final (cx, cy) = ((face[0] + face[2]) / 2, (face[1] + face[3]) / 2);
    final (hw, hh) = ((face[2] - face[0]) * 1.6 / 2, (face[3] - face[1]) * 2.2 / 2);
    return (
      left: (cx - hw).clamp(0.0, 1.0),
      top: (cy - hh).clamp(0.0, 1.0),
      right: (cx + hw).clamp(0.0, 1.0),
      bottom: (cy + hh).clamp(0.0, 1.0),
    );
  }

  @override
  Future<({String? path, MaskOutcome outcome})> maskFor(String photoPath, {List<double>? face}) async {
    if (!_available) return (path: null, outcome: MaskOutcome.unavailable);
    final sw = Stopwatch()..start();
    final id = newId();
    try {
      // The whole photo: the person outside the head-and-shoulders crop.
      final whole = _files.newCapturePath('seg_$id');
      await _processor.render(
        photoPath,
        const PageEdits(filter: FilterType.original),
        size: RenderSize.mask,
        outputPath: whole,
        jpegQuality: 90,
      );
      final coarse = await _masker.mask(whole);
      if (coarse == null) return (path: null, outcome: MaskOutcome.notSeparated);
      final out = _files.newCapturePath('mask_$id').replaceAll('.jpg', '.png');
      final region = face == null || face.length != 4 ? null : headAndShoulders(face);
      var checked = coarse;
      if (region == null || region.right - region.left < 0.05 || region.bottom - region.top < 0.05) {
        await _processor.writeGrayImage(coarse.data, coarse.width, coarse.height, out);
      } else {
        final coarsePath = _files.newCapturePath('maskc_$id').replaceAll('.jpg', '.png');
        await _processor.writeGrayImage(coarse.data, coarse.width, coarse.height, coarsePath);
        final crop = _files.newCapturePath('segc_$id');
        await _processor.renderRegion(photoPath, region, longEdge: RenderSize.mask.longEdge!, outputPath: crop);
        final fine = await _masker.mask(crop);
        if (fine == null) return (path: null, outcome: MaskOutcome.notSeparated);
        checked = fine;
        await _processor.composeMask(coarsePath, fine.data, fine.width, fine.height, region, out);
      }
      final cover = checked.cover;
      PerfLog.step(
        'passport_bg',
        sw.elapsedMilliseconds,
        input: region == null ? 'whole' : 'head+shoulders',
        output: 'cover=${cover.toStringAsFixed(2)}',
        isolate: 'main',
      );
      debugPrint('[background] mask cover ${cover.toStringAsFixed(2)}${region == null ? '' : ' (head and shoulders)'}');
      if (cover < personMinCover || cover > personMaxCover) {
        return (path: null, outcome: MaskOutcome.notSeparated);
      }
      return (path: out, outcome: MaskOutcome.ready);
    } on MissingPluginException {
      _available = false;
      return (path: null, outcome: MaskOutcome.unavailable);
    } on Object catch (e) {
      debugPrint('[background] segmentation failed: $e');
      return (path: null, outcome: MaskOutcome.notSeparated);
    }
  }
}
