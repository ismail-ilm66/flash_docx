import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/editor/presentation/bloc/page_editor_bloc.dart';
import 'package:flash_dox/features/scanner/data/detect_test_files.dart';

/// At Next on Adjust edges, once per page:
/// * v1.4 B2-1: `detect_result` for a page the corner models ran on (`src`
///   models / fallback, and whether the user moved its corners);
/// * the hidden labelling export (the photo and its final corners).
void reportAdjustNext(PageEditorBloc bloc) {
  final labels = getIt<PrefsService>().saveLabelSamples;
  for (final page in bloc.state.pages) {
    if (!bloc.reportedAtNext.add(page.id)) continue;
    final src = page.detectSrc;
    if (src != null) {
      final moved = PageEditorBloc.cornersChanged(bloc.cropBefore(page), page.edits.crop);
      FirebaseServices.instance.event(UsageEvent.detectResult, {
        'src': src,
        'adjusted': moved ? 1 : 0,
        'magic': bloc.state.args.magic || page.needsCheck ? 1 : 0,
      });
    }
    final crop = page.edits.crop;
    if (labels && crop != null) getIt<DetectTestFiles>().saveLabel(original: page.originalPath, crop: crop, src: src).ignore();
  }
}
