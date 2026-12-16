import 'dart:io';

import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/photo/domain/face_locator.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flash_dox/features/scanner/domain/usecases/prepare_pages.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Proc extends Mock implements ImageProcessor {}

class _Faces implements FaceLocator {
  _Faces(this.share);
  final double? share;
  @override
  Future<List<double>?> faceBox(String photoPath) async => null;
  @override
  Future<double?> faceShareOnPage(String original, PageEdits edits) async => share;
}

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.root);
  final Directory root;
  @override
  Future<String?> getApplicationDocumentsPath() async => p.join(root.path, 'docs');
  @override
  Future<String?> getTemporaryPath() async => p.join(root.path, 'tmp');
}

/// Update 2, U2-22: new scans open with the filter tapped last, kept apart
/// for documents and ID cards; Auto (documents) and ID colour (cards) the
/// first time.
void main() {
  late Directory tmp;
  late PrefsService prefs;
  late PreparePages prepare;
  late PreparePages Function(double? faceShare) withFace;

  setUpAll(() {
    registerFallbackValue(const PageEdits());
    registerFallbackValue(JobPriority.interactive);
    registerFallbackValue(FilterType.auto);
    registerFallbackValue(Quad.full());
    registerFallbackValue(const CaptureMeta(sensorOrientation: 90, deviceTurns: 0, frontCamera: false));
  });

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('remember_filter');
    PathProviderPlatform.instance = _Paths(tmp);
    final files = FileStore();
    await files.init();
    SharedPreferences.setMockInitialValues({});
    prefs = PrefsService(await SharedPreferences.getInstance());
    final proc = _Proc();
    when(
      () => proc.ingest(
        any(),
        previewOut: any(named: 'previewOut'),
        snapAspectRatio: any(named: 'snapAspectRatio'),
        guide: any(named: 'guide'),
        outputAspect: any(named: 'outputAspect'),
        filter: any(named: 'filter'),
        capture: any(named: 'capture'),
        live: any(named: 'live'),
        perfPage: any(named: 'perfPage'),
        priority: any(named: 'priority'),
      ),
    ).thenAnswer((inv) async => AutoEditsResult(edits: PageEdits(filter: inv.namedArguments[#filter] as FilterType), detected: true));
    prepare = PreparePages(proc, files, prefs);
    withFace = (share) => PreparePages(proc, files, prefs, null, null, _Faces(share));
  });

  tearDown(() => tmp.delete(recursive: true));

  Future<FilterType> newPage(ScanMode mode, {PreparePages? using}) async {
    final shot = p.join(tmp.path, 'shot_${DateTime.now().microsecondsSinceEpoch}.jpg');
    File(shot).writeAsBytesSync([0xFF, 0xD8]);
    final r = await (using ?? prepare)(
      [shot],
      mode: mode,
      captures: [const CaptureMeta(sensorOrientation: 90, deviceTurns: 0, frontCamera: false)],
      copySource: false,
    );
    return r.getOrElse((f) => throw StateError('$f')).single.edits.filter;
  }

  test('first time: Auto for documents, ID colour for cards', () async {
    expect(await newPage(ScanMode.document), FilterType.auto);
    expect(await newPage(ScanMode.idCard), FilterType.idColor);
  });

  test('the last tapped filter, per kind of scan', () async {
    await prefs.rememberFilter(card: false, filter: FilterType.bwPrint.name);
    await prefs.rememberFilter(card: true, filter: FilterType.grayscale.name);
    expect(await newPage(ScanMode.document), FilterType.bwPrint);
    expect(await newPage(ScanMode.idCard), FilterType.grayscale);
    expect(await newPage(ScanMode.passport), FilterType.grayscale);
    expect(prefs.defaultFilter, FilterType.bwPrint.name, reason: 'Settings shows the documents one');
  });

  test('R2-10 B: a face on a Document page opens it on ID colour, not Auto', () async {
    expect(await newPage(ScanMode.document, using: withFace(0.03)), FilterType.idColor);
    expect(await newPage(ScanMode.document, using: withFace(0.004)), FilterType.auto, reason: 'under 1 % of the page');
    expect(await newPage(ScanMode.document, using: withFace(null)), FilterType.auto);
    await prefs.rememberFilter(card: false, filter: FilterType.grayscale.name);
    expect(await newPage(ScanMode.document, using: withFace(0.03)), FilterType.grayscale, reason: 'only instead of Auto');
  });
}
