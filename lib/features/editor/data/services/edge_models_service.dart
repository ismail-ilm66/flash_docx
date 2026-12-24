import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:injectable/injectable.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

/// v1.4 B2-1: whether a page runs the two corner models, and where they
/// are. Main isolate; the worker gets an [EdgeModelsSpec] per page.
///
/// Nothing is loaded or copied until a page asks for the models (Flash
/// Magic, or normal scanning with `edge_model_normal_flow`), so a user who
/// never uses Magic pays nothing.
@lazySingleton
class EdgeModelsService {
  EdgeModelsService(this._prefs, this._device);

  final PrefsService _prefs;
  final DeviceProfile _device;
  FirebaseServices get _remote => FirebaseServices.instance;

  static const assetA = 'assets/models/fd_corners_a_lean224.tflite';
  static const assetB = 'assets/models/fd_corners_b_mnv2_256.tflite';

  /// The B2-1 time limit for A + B together (median of the first 5 pages).
  static const slowMs = 150;

  Future<EdgeModelsSpec>? _files;

  /// The models may run on this phone: Remote Config allows them, the
  /// phone is in the rollout, and it isn't a low-RAM phone (B2-1: only
  /// model A would run there, so nothing could ever agree). The hidden test
  /// switch skips Remote Config and the rollout.
  bool get available {
    if (_device.isLowRam) return false;
    if (_prefs.flashMagicTest) return true;
    return _remote.edgeModelEnabled && inRollout;
  }

  /// `hash(app instance id) % 100 < edge_model_rollout_percent`.
  bool get inRollout => bucketOf(_installId) < _remote.edgeModelRolloutPercent;

  /// B2-2: Flash Magic is offered (Home card, camera switch).
  bool get magicAvailable => available && (_prefs.flashMagicTest || _remote.flashMagicEnabled);

  String get _installId {
    final known = _prefs.edgeInstallId;
    if (known != null) return known;
    final id = const Uuid().v4();
    _prefs.setEdgeInstallId(id).ignore();
    return id;
  }

  /// Takes Firebase's app instance id for the bucket when it's first known
  /// (a random id stands in until then, and stays if Firebase never gives
  /// one).
  Future<void> init() async {
    if (_prefs.edgeInstallId != null) return;
    final id = await _remote.appInstanceId();
    await _prefs.setEdgeInstallId(id ?? const Uuid().v4());
  }

  /// 0..99 from [id]: FNV-1a (stable across runs and Dart versions).
  @visibleForTesting
  static int bucketOf(String id) {
    var h = 0x811c9dc5;
    for (final b in utf8.encode(id)) {
      h ^= b;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h % 100;
  }

  /// The models for a page scanned with Flash Magic ([magic]) or normally;
  /// null when that page keeps the classic detection.
  Future<EdgeModelsSpec?> specFor({required bool magic}) async {
    if (!available) return null;
    if (!magic && !_remote.edgeModelNormalFlow) return null;
    try {
      final files = await (_files ??= _copyModels());
      return EdgeModelsSpec(pathA: files.pathA, pathB: files.pathB, onlyA: _prefs.edgeModelsSlow);
    } on Object catch (e) {
      _files = null;
      debugPrint('[FD-DETECT] models_error=${e.runtimeType}');
      return null;
    }
  }

  /// The models out of the APK into the app's files once (the worker opens
  /// them by path); copied again when the bundled file changes size.
  Future<EdgeModelsSpec> _copyModels() async {
    final dir = Directory(p.join((await getApplicationSupportDirectory()).path, 'models'));
    await dir.create(recursive: true);
    Future<String> copy(String asset) async {
      final out = File(p.join(dir.path, p.basename(asset)));
      final data = await rootBundle.load(asset);
      if (!out.existsSync() || out.lengthSync() != data.lengthInBytes) {
        final tmp = File('${out.path}.part');
        await tmp.writeAsBytes(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), flush: true);
        await tmp.rename(out.path);
      }
      return out.path;
    }

    return EdgeModelsSpec(pathA: await copy(assetA), pathB: await copy(assetB));
  }

  /// B2-1 time limit: A + B of each page ([ms]) until 5 are known; a median
  /// over [slowMs] makes this phone run model A only from then on.
  Future<void> recordTiming(double? ms) async {
    if (ms == null || _prefs.edgeModelsSlow) return;
    final times = _prefs.edgeModelTimes;
    if (times.length >= 5) return;
    final next = [...times, ms.round()];
    await _prefs.setEdgeModelTimes(next);
    if (next.length < 5) return;
    final sorted = [...next]..sort();
    final median = sorted[2];
    if (median > slowMs) {
      await _prefs.setEdgeModelsSlow();
      PerfLog.tagged('DETECT', {'models_slow': 1, 'median_ms': median});
      debugPrint('[FD-DETECT] models_slow=1 median_ms=$median');
    } else {
      PerfLog.tagged('DETECT', {'models_slow': 0, 'median_ms': median, 'max_ms': next.reduce(math.max)});
    }
  }
}
