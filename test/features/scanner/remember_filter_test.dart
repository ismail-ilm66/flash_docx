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
  Future<double?> faceShareOnImage(String imagePath) async => share;

  @override
  Future<List<double>?> faceBoxOnImage(String imagePath) async => null;
}

class _Paths extends PathProviderPlatform with MockPlatformInterfaceMixin {
  _Paths(this.root);
  final Directory root;
  @override
  Future<String?> getApplicationDocumentsPath() async => p.join(root.path, 'docs');
  @override
  Future<String?> getTemporaryPath() async => p.join(root.path, 'tmp');
}

/// v1.4 B21-5 (replaces U2-22): new scans open with their mode's look:
/// Settings' default (Auto) for documents, ID colour for ID cards and
/// passports; a filter tapped on Enhance is that scan's only.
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

  test('B21-5: Settings sets the document default; cards stay ID colour', () async {
    await prefs.setDefaultFilter(FilterType.bwPrint.name);
    expect(prefs.defaultFilterChosen, isTrue);
    expect(await newPage(ScanMode.document), FilterType.bwPrint);
    expect(await newPage(ScanMode.idCard), FilterType.idColor);
    expect(await newPage(ScanMode.passport), FilterType.idColor);
  });

  test('B21-5: a default Enhance saved goes back to Auto once; a Settings choice stays', () async {
    SharedPreferences.setMockInitialValues({'default_filter': 'original', 'last_card_filter': 'grayscale'});
    final raw = await SharedPreferences.getInstance();
    final old = PrefsService(raw);
    await old.resetRememberedFilters();
    expect(old.defaultFilter, isNull);
    expect(raw.getString('last_card_filter'), isNull);
    // Once: a filter set in Settings afterwards is never reset.
    await old.setDefaultFilter(FilterType.grayscale.name);
    await old.resetRememberedFilters();
    expect(old.defaultFilter, FilterType.grayscale.name);

    SharedPreferences.setMockInitialValues({'default_filter': 'bwPrint', 'default_filter_chosen': true});
    final chosen = PrefsService(await SharedPreferences.getInstance());
    await chosen.resetRememberedFilters();
    expect(chosen.defaultFilter, 'bwPrint');
  });

  test('R2-16 §2a: no face check before Adjust edges; faceOnPage finds one at 1 % or more', () async {
    // The import no longer waits for a face check (R2-10 B moved to Enhance).
    expect(await newPage(ScanMode.document, using: withFace(0.03)), FilterType.auto);
    final crop = p.join(tmp.path, 'crop.jpg');
    expect(await withFace(0.03).faceOnPage('page1', crop), isTrue);
    expect(await withFace(0.004).faceOnPage('page1', crop), isFalse, reason: 'under 1 % of the page');
    expect(await withFace(null).faceOnPage('page1', crop), isFalse);
  });
}
