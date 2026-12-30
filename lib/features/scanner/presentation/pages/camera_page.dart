import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:audioplayers/audioplayers.dart';
import 'package:camerawesome/camerawesome_plugin.dart' as aw;
import 'package:camerawesome/pigeon.dart' as awp;
import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/debug_switches.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/isolate_runner.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/save_service.dart';
import 'package:flash_dox/core/services/storage_service.dart';
import 'package:flash_dox/core/utils/exif_orientation.dart' show writeJpegOrientation;
import 'package:flash_dox/core/utils/id.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/documents/presentation/tools/tool_target.dart';
import 'package:flash_dox/features/editor/data/services/edge_models_service.dart';
import 'package:flash_dox/features/editor/data/services/scan_warmer.dart';
import 'package:flash_dox/features/editor/domain/services/image_processor.dart';
import 'package:flash_dox/features/editor/presentation/editor_args.dart';
import 'package:flash_dox/features/magic/presentation/magic_args.dart';
import 'package:flash_dox/features/photo/domain/photo_frame.dart';
import 'package:flash_dox/features/photo/presentation/photo_crop_page.dart';
import 'package:flash_dox/features/scanner/data/cam_state.dart';
import 'package:flash_dox/features/scanner/data/device_orientation_tracker.dart';
import 'package:flash_dox/features/scanner/data/draft_service.dart';
import 'package:flash_dox/features/scanner/data/import_service.dart';
import 'package:flash_dox/features/scanner/data/live_page_detector.dart';
import 'package:flash_dox/features/scanner/data/motion_monitor.dart';
import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:flash_dox/features/scanner/domain/entities/scan_mode_rules.dart';
import 'package:flash_dox/features/scanner/domain/live_frame_gate.dart';
import 'package:flash_dox/features/scanner/domain/live_outline.dart';
import 'package:flash_dox/features/scanner/presentation/add_pages.dart';
import 'package:flash_dox/features/scanner/presentation/bloc/scan_session_bloc.dart';
import 'package:flash_dox/features/scanner/presentation/widgets/camera_overlay.dart';
import 'package:flash_dox/features/scanner/presentation/widgets/preview_geometry.dart';
import 'package:flash_dox/l10n/gen/app_localizations.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// What a retake hands back to Adjust edges (P0-3).
class RetakeShot {
  const RetakeShot(this.path, {this.guide, this.capture});
  final String path;

  /// The ID / passport guide frame in photo coordinates (search area and
  /// fallback crop).
  final Quad? guide;

  /// What the camera knew at the shutter, for making it upright (P0-1).
  final CaptureMeta? capture;
}

/// The hint over the shutter, per entry point (round 5, P1-7). Without one,
/// it follows the scan mode.
enum CameraHint {
  document,
  idCard,
  passport,
  passportPhoto,
  signature,
  extractText,
}

class CameraArgs {
  const CameraArgs({
    this.mode,
    this.addToDocumentId,
    this.retake = false,
    this.retakeSide,
    this.returnPages = false,
    this.hint,
    this.tool,
    this.photoAddTo,
    this.photoSize,
    this.magic,
  });

  /// v1.4 B2-2: Flash Magic on (the Home card, "+" on a Magic document) or
  /// off for this scan; null: the camera's own switch (prefs).
  final bool? magic;

  /// [CameraHint.passportPhoto] opens in the Passport photo mode.
  final CameraHint? hint;

  /// v1.4 B1-1: a passport photo taken here goes to the crop screen for
  /// this sheet ("+ Add" another person's photo), at this size.
  final String? photoAddTo;
  final PhotoSize? photoSize;

  /// A scan made for a Home tool (P1-4), handed on to the editor.
  final ToolTarget? tool;

  final ScanMode? mode;

  /// When set, finished pages are appended to this document.
  final String? addToDocumentId;

  /// Single capture that pops with a [RetakeShot] (used by "Retake"). The
  /// camera opens in [mode] with the frame and label of [retakeSide].
  final bool retake;
  final CardSide? retakeSide;

  /// Pops with the prepared draft pages instead of opening Adjust edges
  /// (adding pages to a scan that is already being edited).
  final bool returnPages;
}

class CameraPage extends StatelessWidget {
  const CameraPage({super.key, this.args});

  final CameraArgs? args;

  @override
  Widget build(BuildContext context) {
    final a = args ?? const CameraArgs();
    final mode = a.mode ?? ScanMode.document;
    // Round 7, P0-3: only a new scan is kept as a draft.
    final draft =
        !a.retake &&
        !a.returnPages &&
        a.addToDocumentId == null &&
        a.tool == null;
    return BlocProvider(
      create: (_) => getIt<ScanSessionBloc>(param1: mode, param2: draft),
      child: _CameraView(args: a),
    );
  }
}

class _CameraView extends StatefulWidget {
  const _CameraView({required this.args});
  final CameraArgs args;

  @override
  State<_CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<_CameraView> with WidgetsBindingObserver {
  final DeviceOrientationTracker _orientation =
      getIt<DeviceOrientationTracker>();

  /// Round 11c, B1: camerawesome. Its widget owns the camera; [_cam] is its
  /// photo state once the preview runs. A new [_camKey] opens the camera
  /// again (lens flip, back from the background); [_camOn] false closes it.
  aw.PhotoCameraState? _cam;
  int _camKey = 0;
  bool _camOn = false;
  aw.SensorConfig? _sensorConfig;

  /// Where the next photo is written (camerawesome asks when it saves).
  String? _nextShot;

  bool _permissionDenied = false;
  bool _initializing = true;
  bool _capturing = false;

  /// Passport photo (P1-3.1): the lens in use, the 3 s self-timer and its
  /// countdown.
  bool _front = false;
  bool _timerOn = false;
  int? _countdown;

  /// v1.4 B1-1: Passport photo is a mode of this screen (selfie tools, no
  /// outline, 1×), not a second camera screen: opening a new camera route
  /// while the old one shut down left the preview black.
  late bool _photo = widget.args.hint == CameraHint.passportPhoto;

  /// The black-preview watchdog: frames from the analysis stream show the
  /// camera session is live. One reopen, then "Camera didn't start".
  DateTime _lastFrameAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _watchdog;
  Timer? _staleOutline;
  /// v1.4 B23-7: silent reopens since the preview was last seen live.
  int _reopens = 0;

  /// v1.4 B23-7: the session is restarting (photo size / HD): no watchdog.
  bool _restarting = false;
  bool _cameraFailed = false;

  // Feedback + focus state (P0-4 / P0-5).
  final GlobalKey _stackKey = GlobalKey();
  final AudioPlayer _shutterPlayer = AudioPlayer();
  Offset? _focusPoint; // fractions of the preview well
  int _flashTick = 0;
  int _flyTick = 0;
  Timer? _focusRingTimer;
  StorageLevel _storage = StorageLevel.ok;

  /// Round 7, P0-1: the gyroscope shows "Hold still" while the phone moves.
  /// v1.4 B11-3: a tap while it moves waits for a steady phone (at most
  /// 0.6 s). B21-4: it never moves the focus.
  final MotionMonitor _motion = MotionMonitor();
  StreamSubscription<GyroscopeEvent>? _gyro;
  bool _moving = false;


  // ---- round 11 (section G) ----
  final PrefsService _prefs = getIt<PrefsService>();

  /// Camera settings (⋮), saved.
  late bool _autoCapture = _prefs.autoCapture;
  late bool _hd = _prefs.hdPhotos;
  late bool _tiltGuide = _prefs.tiltGuide;
  late bool _grid = _prefs.grid;

  /// Round 11b, P0-15: the live outline (reference `LiveOutline`: eased,
  /// shown after 2 frames, hidden after 4 misses) and auto capture.
  LivePageDetector? _live;
  StreamSubscription<Quad?>? _liveSub;
  bool _streaming = false;
  Quad? _outline;

  /// How long the outline has held still, as a share of the auto-capture
  /// hold (0..1).
  double _outlineSteady = 0;
  double _autoProgress = 0;
  LiveOutline? _tracker;
  final Stopwatch _clock = Stopwatch()..start();

  /// R2-13: shape and steadiness checks before [_tracker]; can switch the
  /// live outline off for this camera opening.
  LiveFrameGate _gate = LiveFrameGate();

  /// R2-13: `[FD-FRAME]` for the first 3 frames of each opening, a bad
  /// frame logged once, and the "Save live frame" pictures (one every 2 s,
  /// up to 5 per opening).
  int _framesLogged = 0;
  bool _badFrameLogged = false;
  int _framesSaved = 0;
  DateTime _lastFrameSave = DateTime.fromMillisecondsSinceEpoch(0);
  static ({String model, int? sdk, int? sensor})? _cameraInfo;

  /// When a page was last seen (P0-16: "Hold the phone flat" only after
  /// 1 s without one).
  DateTime _lastPage = DateTime.fromMillisecondsSinceEpoch(0);

  /// P0-16: the one status line, and when it last changed (each message
  /// stays at least 1.5 s).
  String? _status;
  DateTime _statusSince = DateTime.fromMillisecondsSinceEpoch(0);

  /// P0-17: taps while a photo is being taken, shot right after it.
  int _queuedShots = 0;

  /// P1-5: how far from flat the phone is, in degrees.
  double _tilt = 0;
  StreamSubscription<AccelerometerEvent>? _accel;

  /// Portrait aspect (width / height) of the capture: the camera runs at
  /// 4:3 (round 11c).
  double get _photoAspect => PreviewGeometry.defaultPhotoAspect;

  /// The route's fade-in, while the camera waits for it (round 11k).
  Animation<double>? _routeIn;
  bool _startScheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_startScheduled) return;
    _startScheduled = true;
    final anim = ModalRoute.of(context)?.animation;
    if (anim == null || anim.status == AnimationStatus.completed) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startAfterOpen());
      return;
    }
    _routeIn = anim..addStatusListener(_onRouteIn);
  }

  void _onRouteIn(AnimationStatus s) {
    if (s != AnimationStatus.completed) return;
    _routeIn?.removeStatusListener(_onRouteIn);
    _routeIn = null;
    WidgetsBinding.instance.addPostFrameCallback((_) => _startAfterOpen());
  }

  /// Round 11k, P0-42: the screen is fully shown (dark preview area,
  /// "Starting camera…", the bars; Back and ✕ work): now the camera. The
  /// camera's set-up blocks Android's main thread for a while on a slow
  /// phone, which froze the fade-in half way when it ran during it.
  void _startAfterOpen() {
    if (!mounted || _leaving) return;
    PerfLog.since('camera_tap', 'route_shown');
    PerfLog.since(
      'camera_tap',
      'isolates_ready',
      output: 'worker=${getIt<IsolateRunner>().warm ? 'yes' : 'no'} live=${LivePageDetector.shared.ready ? 'yes' : 'no'}',
    );
    unawaited(_openCamera());
    unawaited(_checkStorage());
    unawaited(_loadShutterSound());
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // P1-4: the camera screen is portrait only; EXIF uprights the photos.
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _immersive(true);
    CamState.watch();
    // v1.5 P1-5: the short shutter (Remote Config, default on).
    unawaited(CamState.setShortShutter(FirebaseServices.instance.shortShutterEnabled));
    _orientation.start();
    // Round 11i, P1-22: camera-opening steps are timed from the Scan tap
    // (Home starts the clock; other ways in start it here).
    if (!PerfLog.hasClock('camera_tap')) PerfLog.clock('camera_tap');
    // Round 11k, P0-42: the camera starts once this screen has faded in
    // (didChangeDependencies), not during the transition.
    _gyro = gyroscopeEventStream(samplingPeriod: SensorInterval.uiInterval)
        .listen(
          (e) {
            // B11-3: when it arrived, so "steady for 150 ms" can be read
            // against the clock.
            if (_motion.add((x: e.x, y: e.y, z: e.z, at: DateTime.now())) &&
                mounted) {
              setState(() => _moving = _motion.isMoving);
            }
          },
          onError: (Object _) {}, // no gyroscope: no hint
          cancelOnError: true,
        );
    // v1.4 B23-3: no focus calls of our own: the camera's continuous
    // autofocus keeps the page sharp; only a tap focuses (3 s, then back).
    // P1-5: the tilt guide (angle between the screen and the floor).
    _accel = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval)
        .listen(
          (e) {
            final g = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
            if (g < 1) return;
            final tilt =
                math.acos((e.z.abs() / g).clamp(0.0, 1.0)) * 180 / math.pi;
            // Redraw only when it matters (the 20° line, the 8° green dot).
            if ((tilt > 20) != (_tilt > 20) || (tilt < 8) != (_tilt < 8)) {
              if (mounted) setState(() => _tilt = tilt);
            } else {
              _tilt = tilt;
            }
          },
          onError: (Object _) {},
          cancelOnError: true,
        );
    // v1.4 B2-2: Flash Magic's starting state (B21-3: the Magic mode).
    if (_magicAllowed) {
      final on = widget.args.magic ?? getIt<PrefsService>().flashMagicOn;
      if (on) {
        context.read<ScanSessionBloc>().add(const SessionMagicSet(on: true));
        _tipWhenReady = true;
      }
    }
  }

  /// v1.4 B21-3: "Flash Magic: crop, straighten and clean every page for
  /// you" under the mode row, once per camera session, for 3 s.
  bool _magicTip = false;
  bool _magicTipDone = false;
  Timer? _magicTipTimer;

  /// Opened in Magic: the tip waits for the preview (not behind the
  /// permission dialog).
  bool _tipWhenReady = false;

  void _showMagicTip() {
    if (_magicTipDone || !mounted) return;
    _magicTipDone = true;
    setState(() => _magicTip = true);
    _magicTipTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _magicTip = false);
    });
  }

  /// v1.4 B21-3: the ✦ Magic mode picked: a Document scan with Magic on
  /// (from Document the pages simply stay).
  Future<void> _onMagicMode() async {
    final bloc = context.read<ScanSessionBloc>();
    if (_countdown != null) return;
    await _shotsSettled();
    if (!mounted) return;
    if (bloc.state.magic && bloc.state.mode == ScanMode.document && !_photo) return;
    if (_photo || bloc.state.mode != ScanMode.document) {
      await _onMode(ScanMode.document);
      if (!mounted || _photo || bloc.state.mode != ScanMode.document) return;
    }
    bloc.add(const SessionMagicSet(on: true, remember: true));
    _showMagicTip();
  }

  /// A mode from the row: Document from Magic just turns Magic off.
  Future<void> _onModeEntry(ScanMode m) async {
    final bloc = context.read<ScanSessionBloc>();
    if (m == ScanMode.document && bloc.state.magic) {
      if (_countdown != null) return;
    await _shotsSettled();
    if (!mounted) return;
      if (_photo || bloc.state.mode != ScanMode.document) await _onMode(m);
      if (!mounted || _photo || bloc.state.mode != ScanMode.document) return;
      bloc.add(const SessionMagicSet(on: false, remember: true));
      return;
    }
    await _onMode(m);
  }

  /// v1.4 B2-2: Flash Magic can be used here: offered on this phone, and a
  /// new Document scan or pages added to a document (not a retake, a tool
  /// scan, pages for Adjust edges or a passport photo).
  late final bool _magicAllowed =
      getIt<EdgeModelsService>().magicAvailable &&
      !widget.args.retake &&
      !widget.args.returnPages &&
      widget.args.tool == null &&
      widget.args.hint == null &&
      (widget.args.mode ?? ScanMode.document) == ScanMode.document;

  bool _magicShown(ScanSessionState s) => _magicAllowed && !_photo && s.mode == ScanMode.document;

  /// Round 11b, C1: the live outline runs in Document mode only (in ID /
  /// passport it sat on the table or grabbed the document under the card;
  /// those keep the frame guide).
  bool get _outlineWanted =>
      DebugSwitches.liveOutline &&
      !_photo &&
      widget.args.hint != CameraHint.signature &&
      context.read<ScanSessionBloc>().state.mode == ScanMode.document;

  /// The analysis stream, in every mode (v1.4 B1-1: its frames tell the
  /// watchdog the camera is live); the live detector only when the outline
  /// is wanted.
  Future<void> _startOutline() async {
    final cam = _cam;
    if (cam == null || _leaving) return;
    // R2-13: switched off for this opening by the frame checks.
    if (_outlineWanted && !_gate.off && _live == null) {
      // Round 11k, P0-42: the app's one detector (started after Home), not
      // a new isolate per camera open.
      final live = _live = LivePageDetector.shared;
      await live.start();
      PerfLog.since('camera_tap', 'isolate_ready', output: 'live outline');
      _liveSub ??= live.quads.listen(_onOutline);
      live
        ..onBadFrame = _onBadFrame
        ..onFrameSaved = _onFrameSaved;
    }
    if (_streaming || !identical(cam, _cam)) return;
    try {
      await cam.analysisController?.start();
      _streaming = true;
      PerfLog.since('camera_tap', 'analysis_on');
    } catch (e) {
      debugPrint('[camera] no analysis stream: $e');
    }
  }

  Future<void> _stopOutline() async {
    final cam = _cam;
    if (!_streaming || cam == null) return;
    _streaming = false;
    try {
      await cam.analysisController?.stop();
    } catch (_) {}
  }

  /// Round 11c, B1: one small analysis frame (320 px, ~8 a second) to the
  /// live isolate; frames that come while one is being looked at are
  /// dropped there.
  Future<void> _onFrame(aw.AnalysisImage img) async {
    _lastFrameAt = DateTime.now();
    // v1.4 B1-1: no live outline without live frames.
    _staleOutline?.cancel();
    _staleOutline = Timer(const Duration(milliseconds: 500), _dropOutline);
    final live = _live;
    // v1.5: brightness (too dark) and glare are measured in every mode,
    // before the outline's early return: ID card and passport modes have no
    // live outline, so their frames never reached these checks.
    if (_streaming && !_leaving && !_capturing) {
      img.when(
        nv21: (f) => _measureDark(f.bytes, f.width, f.height, f.width, nv21: true),
        bgra8888: (f) => _measureDark(f.bytes, f.width, f.height, f.planes.isEmpty ? f.width * 4 : f.planes.first.bytesPerRow, nv21: false),
      );
    }
    // Round 11i, P1-21: no outline work from the shutter press until the
    // photo is saved (it competed with the capture and the worker).
    if (!_streaming || live == null || _leaving || _capturing || !_outlineWanted || _gate.off) return;
    if (_firstStreamFrame) {
      _firstStreamFrame = false;
      PerfLog.since('camera_tap', 'first_stream_frame', output: '${img.width}x${img.height}');
    }
    final sw = Stopwatch()..start();
    final reported = switch (img.rotation) {
      aw.InputAnalysisImageRotation.rotation90deg => 90,
      aw.InputAnalysisImageRotation.rotation180deg => 180,
      aw.InputAnalysisImageRotation.rotation270deg => 270,
      _ => 0,
    };
    // Round 11d: the patched camera keeps analysis frames portrait, so the
    // reported turn is always the one to the screen.
    final rotation = reported;
    final save = _frameSavePath();
    img.when(
      // R2-13: camerawesome's NV21 bytes are packed (CameraX
      // yuv_420_888toNv21), so their stride is the width; the planes'
      // bytesPerRow is the camera's own (padded) luma plane.
      nv21: (f) {
        _logFrame(img, f.bytes.length, f.width, f.planes.length, f.planes.isEmpty ? null : f.planes.first.bytesPerRow, rotation);
        live.offerFrame(f.bytes, w: f.width, h: f.height, stride: f.width, nv21: true, rotation: rotation, savePng: save);
      },
      bgra8888: (f) {
        final stride = f.planes.isEmpty ? f.width * 4 : f.planes.first.bytesPerRow;
        _logFrame(img, f.bytes.length, stride, f.planes.length, stride, rotation);
        live.offerFrame(f.bytes, w: f.width, h: f.height, stride: stride, nv21: false, rotation: rotation, savePng: save);
      },
    );
    PerfLog.step(
      'stream_frame',
      sw.elapsedMilliseconds,
      input: '${img.width}x${img.height}',
    );
  }

  static Future<void> _loadCameraInfo() async => _cameraInfo ??= await DeviceProfile.cameraInfo();

  /// R2-13, Step 1: `[FD-FRAME] w=… h=… stride=… bytes=… planes=N
  /// rotation=… sensor=… model=… android=…` for the first 3 frames.
  /// [stride] is the stride the frame is read with, [planeStride] the
  /// camera's own luma plane's.
  void _logFrame(aw.AnalysisImage img, int bytes, int stride, int planes, int? planeStride, int rotation) {
    if (_framesLogged >= 3) return;
    _framesLogged++;
    final info = _cameraInfo;
    final w = img.width;
    final h = img.height;
    PerfLog.tagged('FRAME', {
      'n': _framesLogged,
      'w': w,
      'h': h,
      'format': img.format.name,
      'stride': stride,
      'plane_stride': planeStride ?? '-',
      'bytes': bytes,
      'need': img.format == aw.InputAnalysisImageFormat.nv21 ? w * h * 3 ~/ 2 : h * stride,
      'planes': planes,
      'rotation': rotation,
      'portrait': h > w,
      'sensor': info?.sensor ?? '-',
      'model': info?.model.replaceAll(' ', '_') ?? '-',
      'android': info?.sdk ?? '-',
    }, isolate: 'main');
  }

  /// R2-13: a frame the detector couldn't read (logged once per opening).
  void _onBadFrame(String why) {
    if (_badFrameLogged) return;
    _badFrameLogged = true;
    PerfLog.tagged('FRAME', {'bad': why.replaceAll(' ', '_')}, isolate: 'live');
  }

  /// R2-13, Step 1: with "Save live frame" on, where to save this frame
  /// (every 2 s, up to 5 per opening), else null.
  String? _frameSavePath() {
    if (!_prefs.saveLiveFrames || _framesSaved >= 5) return null;
    final now = DateTime.now();
    if (now.difference(_lastFrameSave) < const Duration(seconds: 2)) return null;
    _lastFrameSave = now;
    _framesSaved++;
    final dir = Directory('${getIt<FileStore>().captureTemp.path}/live_frames')..createSync(recursive: true);
    return '${dir.path}/fd_live_${now.millisecondsSinceEpoch}.png';
  }

  /// The saved frame goes to Pictures/Flash Dox/fd_train.
  Future<void> _onFrameSaved(String path) async {
    final f = File(path);
    if (!f.existsSync()) return;
    await getIt<SaveService>().saveTestFiles([f], sub: 'fd_train');
    try {
      f.deleteSync();
    } catch (_) {}
  }

  /// Each frame's page through [LiveFrameGate] (R2-13) and [LiveOutline]:
  /// the eased outline, and auto capture once it has been steady for 0.8 s.
  void _onOutline(Quad? found) {
    if (!mounted || _leaving) return;
    final (fw, fh) = _live!.frameSize;
    final wasOff = _gate.off;
    final q = _gate.filter(found, _clock.elapsedMicroseconds / 1e6);
    PerfLog.step(
      'live_detect',
      _live!.sentAt.elapsedMilliseconds,
      input: '${fw}x$fh',
      output: found == null ? 'none' : (q == null ? '4pts dropped=${_gate.lastDrop}' : '4pts'),
      isolate: 'live',
    );
    if (_gate.off) {
      // R2-13, Step 3: 5 s of quads that can't be a page: this camera's
      // frames are read wrongly. No outline (and no auto capture) for this
      // opening; the shutter and the photo's own detection still work.
      if (!wasOff) {
        PerfLog.tagged('FRAME', {'live': 'off', 'reason': 'bad_quads_5s'}, isolate: 'main');
        setState(() {
          _outline = null;
          _outlineSteady = 0;
          _autoProgress = 0;
        });
      }
      return;
    }
    final tracker = _tracker ??= LiveOutline(fw.toDouble(), fh.toDouble());
    final s = tracker.update(
      q,
      _clock.elapsedMicroseconds / 1e6,
      phoneStill: !_moving,
    );
    if (q != null) _lastPage = DateTime.now();
    final auto =
        _autoCapture &&
        !_photo &&
        context.read<ScanSessionBloc>().state.mode == ScanMode.document &&
        _ready;
    // Round 11e, P0-28: from the analysis frame into the photo (a frame of
    // another shape is a centred part of the same view).
    final outline = s.outline;
    Pt toPhoto(Pt p) {
      final o = PreviewGeometry.frameToPhoto(Offset(p.x, p.y), frameAspect: fw / fh, photoAspect: _photoAspect);
      return Pt(o.dx, o.dy);
    }

    setState(() {
      _outline = outline == null
          ? null
          : Quad(tl: toPhoto(outline.tl), tr: toPhoto(outline.tr), br: toPhoto(outline.br), bl: toPhoto(outline.bl));
      _autoProgress = auto ? s.progress : 0;
      _outlineSteady = s.progress;
    });
    if (auto && s.capture && !_capturing) {
      tracker.shot();
      unawaited(_capture(auto: true));
    }
  }

  /// Preloaded so the click is heard with the flash, not after it.
  Future<void> _loadShutterSound() async {
    try {
      await _shutterPlayer.setReleaseMode(ReleaseMode.stop);
      // B21-7: on iOS the silent switch mutes it (ambient, mixes with music).
      if (Platform.isIOS) {
        await _shutterPlayer.setAudioContext(AudioContext(iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient)));
      }
      await _shutterPlayer.setSource(AssetSource('sounds/shutter.wav'));
      // v1.4 B21-7: a soft click, not loud.
      await _shutterPlayer.setVolume(0.7);
    } catch (e) {
      debugPrint('[capture] shutter sound: $e');
    }
  }

  /// How focus is set now, for `[FD-CAM] af=`: `continuous` (the camera's
  /// own, B23-3) or `tap` (for 3 s after a tap).
  String _focusMode = 'continuous';
  Timer? _tapFocusTimer;

  /// v1.4 B23-3: a tap focuses and meters at [photo] (fractions of the
  /// portrait photo) for 3 s, then CameraX goes back to continuous
  /// autofocus and its own metering. Nothing is ever locked (B23-4).
  Future<void> _focusAt(Offset photo) async {
    final cam = _cam;
    if (cam == null) return;
    const w = 1000.0;
    final h = w / _photoAspect;
    final size = awp.PreviewSize(width: w, height: h);
    _focusMode = 'tap';
    _tapFocusTimer?.cancel();
    _tapFocusTimer = Timer(const Duration(seconds: 3), () => _focusMode = 'continuous');
    PerfLog.tagged('CAM', {'af': 'tap'});
    await _trySet(
      () => cam.focusOnPoint(
        flutterPosition: Offset(photo.dx * w, photo.dy * h),
        pixelPreviewSize: size,
        flutterPreviewSize: size,
        androidFocusSettings: awp.AndroidFocusSettings(autoCancelDurationInMillis: 3000),
      ),
    );
  }

  /// v1.4 B23-3: the lens is moving right now (`passive_scan`): wait for it
  /// to settle, at most 300 ms; otherwise the shot goes at once.
  Future<({String af, String ae, int waitMs})> _afBeforeShot() async {
    final sw = Stopwatch()..start();
    // The camera pushes its AF / AE changes ([CamState.watch]): no round
    // trip here, so a still lens costs nothing.
    var st = CamState.latest;
    while (st != null && st.af == 'passive_scan' && sw.elapsedMilliseconds < 300) {
      st = await CamState.next(Duration(milliseconds: 300 - sw.elapsedMilliseconds)) ?? st;
      if (st.af == 'passive_scan' && sw.elapsedMilliseconds >= 300) break;
    }
    return (af: st?.af ?? '-', ae: st?.ae ?? '-', waitMs: sw.elapsedMilliseconds);
  }

  Future<void> _checkStorage() async {
    final level = await getIt<StorageService>().level();
    debugPrint('[capture] storage level $level');
    if (mounted) setState(() => _storage = level);
  }

  /// Round 11c, B1: asks for the camera permission, then mounts the
  /// camerawesome preview ([_preview]); [_onCameraState] finishes the
  /// set-up once it runs.
  Future<void> _openCamera() async {
    // Round 11n, P1-30: a slow `perm_ok` with the system dialog shown is
    // the user, not the app.
    if (await DeviceProfile.cameraGranted() == false) PerfLog.since('camera_tap', 'perm_request');
    try {
      final granted = await aw.CamerawesomePlugin.checkAndRequestPermissions(
        false,
        checkMicrophonePermissions: false,
      );
      if (!mounted) return;
      if (granted != null &&
          !granted.contains(awp.CamerAwesomePermission.camera)) {
        setState(() {
          _initializing = false;
          _permissionDenied = true;
        });
        return;
      }
    } catch (_) {
      // No permission API on this platform: let the camera ask.
    }
    if (!mounted || _leaving) return;
    PerfLog.since('camera_tap', 'perm_ok');
    _sensorConfig?.dispose();
    _sensorConfig = aw.SensorConfig.single(
      sensor: aw.Sensor.position(
        _front ? aw.SensorPosition.front : aw.SensorPosition.back,
      ),
      aspectRatio: aw.CameraAspectRatios.ratio_4_3,
      flashMode: aw.FlashMode.none,
    );
    _firstStreamFrame = true;
    _framesLogged = 0;
    _badFrameLogged = false;
    _framesSaved = 0;
    _gate = LiveFrameGate();
    if (PerfLog.enabled || _prefs.saveLiveFrames) unawaited(_loadCameraInfo());
    PerfLog.since('camera_tap', 'cam_init_start');
    setState(() {
      _cam = null;
      _camOn = true;
      _camKey++;
      _initializing = true;
      _cameraFailed = false;
      _aeWaiting = true;
    });
  }

  /// v1.4 B1-1: the old camera is closed first (about 300 ms for
  /// camerawesome to stop), then a new one opens: a late close of the old
  /// one stopped the new session.
  Future<void> _reopenCamera() async {
    _watchdog?.cancel();
    await _stopOutline();
    if (!mounted || _leaving) return;
    setState(() {
      _cam = null;
      _camOn = false;
      _initializing = true;
    });
    await Future<void>.delayed(const Duration(milliseconds: 300));
    if (mounted && !_leaving) await _openCamera();
  }

  /// v1.4 B23-7: the camera opened, or the mode or lens changed: if the
  /// preview (not the analysis stream, which the Huawei slows or pauses)
  /// shows no frame within 4 s, the camera is reopened silently, twice;
  /// still nothing: "Camera didn't start · Tap to retry". Not armed while
  /// the session restarts.
  void _armWatchdog() {
    _watchdog?.cancel();
    if (_restarting) return;
    final armed = DateTime.now();
    final cam = _cam;
    _watchdog = Timer(const Duration(seconds: 4), () async {
      if (!mounted || _leaving || !_camOn || _capturing || _restarting || !identical(cam, _cam)) return;
      final st = await CamState.read();
      // iOS (no state): the analysis frames, as before.
      final live = st != null ? st.frames > 0 : (!_streaming || _lastFrameAt.isAfter(armed));
      if (!mounted || _leaving || !identical(cam, _cam) || _restarting) return;
      if (live) {
        _reopens = 0;
        return;
      }
      final ms = DateTime.now().difference(armed).inMilliseconds;
      final mode = _photo ? ScanMode.photo : context.read<ScanSessionBloc>().state.mode;
      if (_reopens == 0) PerfLog.tagged('CAM', {'black_preview': 1, 'reason': 'no_preview', 'mode': mode.name, 'ms': ms}, isolate: 'main');
      if (_reopens >= 2) {
        PerfLog.tagged('CAM', {'black_preview': 1, 'reason': 'failed', 'mode': mode.name, 'ms': ms}, isolate: 'main');
        unawaited(_stopOutline());
        setState(() => _cameraFailed = true);
        return;
      }
      _reopens++;
      PerfLog.tagged('CAM', {'black_preview': 1, 'reason': 'reopen$_reopens', 'mode': mode.name, 'ms': ms}, isolate: 'main');
      unawaited(_reopenCamera());
    });
  }

  void _dropOutline() {
    if (!mounted || _outline == null) return;
    setState(() {
      _outline = null;
      _outlineSteady = 0;
      _autoProgress = 0;
    });
  }

  static bool _cameraxLogged = false;

  /// Round 11m, P0-47: `camerax_ready ms=… cameras=N` (the background
  /// warm-up at app start), once per app run.
  static Future<void> _logCameraxReady() async {
    if (_cameraxLogged || !PerfLog.enabled) return;
    final w = await DeviceProfile.cameraWarmup();
    if (w == null || w.readyMs < 0) return;
    _cameraxLogged = true;
    PerfLog.step('camerax_ready', w.readyMs, output: 'cameras=${w.cameras}, background thread at app start', isolate: 'main');
  }

  /// The next analysis frame is this opening's first (logged once).
  bool _firstStreamFrame = true;

  /// The camera is running: photo size, flash, the mode's zoom and focus,
  /// then the live outline. Once per opening.
  void _onCameraState(aw.CameraState state) {
    state.when(
      onPhotoMode: (photo) {
        if (identical(_cam, photo)) return;
        _cam = photo;
        unawaited(_waitAe(photo));
        PerfLog.since('camera_tap', 'cam_init_end');
        unawaited(_logCameraxReady());
        ScanWarmer.cameraOpen = true;
        WidgetsBinding.instance.addPostFrameCallback((_) async {
          if (!mounted || !identical(_cam, photo)) return;
          setState(() => _initializing = false);
          if (_tipWhenReady) {
            _tipWhenReady = false;
            _showMagicTip();
          }
          // The preview's first frame on screen (it fades in from here).
          WidgetsBinding.instance.addPostFrameCallback(
            (_) => PerfLog.since('camera_tap', 'first_preview_frame'),
          );
          // Round 11i, P1-22: Android starts at ~8.5 MP already (patched
          // camerawesome); setting it again here restarted the session.
          if (_hd || !Platform.isAndroid) {
            PerfLog.since('camera_tap', 'cam_restart', output: 'photo size');
            await _applyPhotoSize();
          }
          // A new camera starts at 1×: apply the mode again.
          _cameraMode = null;
          if (!mounted) return;
          final session = context.read<ScanSessionBloc>().state;
          await _applyFlash(session.flash);
          await _applyModeCamera(session.mode);
          await _startOutline();
          _armWatchdog();
        });
      },
    );
  }

  /// v1.4 B23-4: the preview stays black until the first preview frame and
  /// auto-exposure has CONVERGED, at most 500 ms; then `[FD-CAM]
  /// ae_state=` and (B23-5) the streams the camera actually got.
  bool _aeWaiting = true;

  Future<void> _waitAe(aw.PhotoCameraState cam) async {
    final sw = Stopwatch()..start();
    CamState? st;
    while (sw.elapsedMilliseconds < 500) {
      st = await CamState.read();
      if (st == null || (st.frames > 0 && st.aeSettled)) break;
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    if (!mounted || !identical(cam, _cam)) return;
    if (_aeWaiting) setState(() => _aeWaiting = false);
    if (st == null) return;
    PerfLog.tagged('CAM', {'open': 1, 'ae_state': st.ae, 'ae_wait_ms': sw.elapsedMilliseconds, 'first_frame_ms': st.firstFrameMs});
    PerfLog.tagged('CAM', {
      'hw': st.field('hw'),
      'preview': st.field('preview'),
      'capture': st.field('capture'),
      'analysis': st.field('analysis'),
      'zoom': _cardZoom.toStringAsFixed(1),
      'capture_mode': st.field('capture_mode'),
      'fps': st.field('fps'),
    });
  }

  /// Round 11c, B1: about 8 MP (the largest 4:3 size up to 8.5 MP); HD the
  /// sensor's largest. Needs the patched camerawesome on Android
  /// (packages/camerawesome/FLASHDOX_PATCH.md).
  Future<void> _applyPhotoSize() async {
    // B23-7: the session restarts: no watchdog until it's back.
    _restarting = true;
    _watchdog?.cancel();
    try {
      await _applyPhotoSize0();
    } finally {
      _restarting = false;
      if (mounted && _cam != null) _armWatchdog();
    }
  }

  Future<void> _applyPhotoSize0() async {
    try {
      final sizes = await aw.CamerawesomePlugin.getSizes();
      if (sizes.isEmpty) return;
      bool fourThree(Size s) =>
          ((s.longestSide / s.shortestSide) - 4 / 3).abs() < 0.02;
      final candidates = sizes.where(fourThree).toList()
        ..sort((a, b) => (b.width * b.height).compareTo(a.width * a.height));
      if (candidates.isEmpty) return;
      final pick = _hd
          ? candidates.first
          : candidates.firstWhere(
              (s) => s.width * s.height <= 8.5e6,
              orElse: () => candidates.last,
            );
      debugPrint(
        '[camera] photo size ${pick.width.toInt()}×${pick.height.toInt()}${_hd ? ' (HD)' : ''}',
      );
      await aw.CamerawesomePlugin.setPhotoSize(
        pick.width.toInt(),
        pick.height.toInt(),
      );
    } catch (e) {
      debugPrint('[camera] photo size: $e');
    }
  }

  /// P1-3.1: reopen the camera on the other lens.
  Future<void> _flip() async {
    if (_countdown != null) return;
    await _shotsSettled();
    if (!mounted) return;
    await _stopOutline();
    _front = !_front;
    if (mounted) await _openCamera();
  }

  /// The shutter: straight away, or after the 3 s self-timer (P1-3.1).
  Future<void> _shutter() async {
    if (_countdown != null) return;
    if (!_timerOn) return _capture();
    for (var left = 3; left > 0; left--) {
      if (!mounted) return;
      setState(() => _countdown = left);
      await Future<void>.delayed(const Duration(seconds: 1));
    }
    if (!mounted) return;
    setState(() => _countdown = null);
    await _capture();
  }

  Future<void> _trySet(Future<void> Function() f) async {
    try {
      await f();
    } catch (_) {
      // Not every device supports every control; ignore.
    }
  }

  /// Tap-to-focus: focus and exposure jump to the tapped point.
  Future<void> _onPreviewTap(Offset screen) async {
    if (_cameraFailed) {
      _reopens = 0;
      return _reopenCamera();
    }
    if (_cam == null) return;
    final photo = PreviewGeometry.viewportToPhoto(
      screen,
      photoAspect: _photoAspect,
      viewport: _layout.box.size,
    );
    setState(() => _focusPoint = screen);
    _focusRingTimer?.cancel();
    _focusRingTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _focusPoint = null);
    });
    // B23-3: at the tapped point, in every mode.
    await _focusAt(photo);
  }

  /// Sound, haptic and the white flash — before `takePicture()` (P0-C).
  void _captureFeedback() {
    unawaited(HapticFeedback.mediumImpact());
    if (getIt<PrefsService>().shutterSound) unawaited(_playShutter());
    // Round 11b, P0-17: a short flash and the thumbnail are the only
    // feedback; no "Hold still…" box, the shutter stays white.
    setState(() => _flashTick++);
  }

  /// v1.4 B21-7: the same click in every mode and for the timer shot, and
  /// only with the ringer on (silent / vibrate: none). On iOS the silent
  /// switch mutes the player (ambient audio, [_loadShutterSound]).
  Future<void> _playShutter() async {
    try {
      if (await DeviceProfile.ringerNormal() == false) return;
      await _shutterPlayer.seek(Duration.zero);
      await _shutterPlayer.resume();
    } catch (_) {}
  }

  ScanMode? _cameraMode;

  /// ID / passport zoom. Round 4 (P0-2) used 1.5× against blur; users had
  /// to hold the phone too far away, so 14 Nov 2026 it came down 20 %.
  /// v1.4 B23-5: 1.0×. CameraX's 1.2× is a digital crop (the main lens
  /// switches only at 2× and more), which softened the preview; the card
  /// is cut from the full photo at the guide frame.
  static const _cardZoom = 1.0;

  /// P0-2: [_cardZoom] in ID / passport (or the device maximum if lower) so
  /// the card fills more of the sensor; 1× for Document. Focus and exposure
  /// go to the frame centre.
  Future<void> _applyModeCamera(ScanMode mode) async {
    final cam = _cam;
    if (cam == null || mode == _cameraMode) return;
    _cameraMode = mode;
    final card = ScanModeRules.of(mode).aspectRatio != null;
    try {
      // camerawesome zooms linearly (0..1 of the field of view between 1×
      // and the maximum): 1.2× is 1 − 1/1.2 of the way to 1 − 1/max.
      final max = (await aw.CamerawesomePlugin.getMaxZoom()) ?? 1.0;
      final ratio = card ? math.min(_cardZoom, max) : 1.0;
      final linear = max <= 1
          ? 0.0
          : ((1 - 1 / ratio) / (1 - 1 / max)).clamp(0.0, 1.0);
      await cam.sensorConfig.setZoom(linear);
    } catch (_) {}
    // B23-4: no focus or metering point on a mode switch (the ID frame
    // over a dark table washed the picture out).
  }



  /// v1.4 B22-5: Off · Auto · On · Stay on (camerawesome's `always` is
  /// the torch). Closing the camera turns the torch off with it.
  Future<void> _applyFlash(CameraFlash f) async {
    final cam = _cam;
    if (cam == null) return;
    try {
      await cam.sensorConfig.setFlashMode(switch (f) {
        CameraFlash.off => aw.FlashMode.none,
        CameraFlash.auto => aw.FlashMode.auto,
        CameraFlash.on => aw.FlashMode.on,
        CameraFlash.torch => aw.FlashMode.always,
      });
    } catch (_) {}
  }

  // ---- v1.4 B22-5: "Too dark · tap ⚡ for light" ----

  /// When the page area's brightness first went under [_darkLuma] (null:
  /// it's bright enough).
  DateTime? _darkSince;
  bool _tooDark = false;
  static const _darkLuma = 70;

  /// The live frame's brightness in the middle 60 % (where the page is),
  /// every 4th pixel of the luma plane (NV21) or of the colours (BGRA).
  void _measureDark(Uint8List bytes, int w, int h, int stride, {required bool nv21}) {
    int at(int x, int y) {
      if (nv21) {
        final i = y * stride + x;
        return i < bytes.length ? bytes[i] : -1;
      }
      final i = y * stride + x * 4;
      return i + 2 < bytes.length ? (bytes[i] + bytes[i + 1] + bytes[i + 2]) ~/ 3 : -1;
    }

    var sum = 0;
    var n = 0;
    for (var y = (h * 0.2).toInt(); y < h * 0.8; y += 4) {
      for (var x = (w * 0.2).toInt(); x < w * 0.8; x += 4) {
        final v = at(x, y);
        if (v < 0) continue;
        sum += v;
        n++;
      }
    }
    if (n == 0) return;
    // v1.5: glare is measured on the card itself (its live outline, else
    // the on-screen card frame): a card shot from further away is a small
    // part of the frame, and its reflection was too small a share of it.
    final card = _glareArea();
    if (card != null) {
      // v1.5: relative to the card itself. Preview frames are toned down
      // from the saved photo: a reflection that burns the photo out may
      // peak at ~230 in the preview. A spot far brighter than the card's
      // own typical brightness is glare.
      final hist = List<int>.filled(256, 0);
      var cn = 0;
      final step = math.max(1, ((card.width * w) / 80).floor());
      for (var y = (card.top * h).floor(); y < card.bottom * h; y += step) {
        for (var x = (card.left * w).floor(); x < card.right * w; x += step) {
          final v = at(x, y);
          if (v < 0) continue;
          hist[v]++;
          cn++;
        }
      }
      if (cn > 0) {
        int pct(double q) {
          var acc = 0;
          for (var v = 0; v < 256; v++) {
            acc += hist[v];
            if (acc >= cn * q) return v;
          }
          return 255;
        }

        final median = pct(0.5);
        final cut = math.max(_glareMinLuma, median + ((255 - median) * 0.6).round());
        var burnt = 0;
        for (var v = cut; v < 256; v++) {
          burnt += hist[v];
        }
        _measureGlare(burnt / cn, median: median, p99: pct(0.99), cut: cut);
      } else {
        _measureGlare(0);
      }
    } else {
      _measureGlare(0);
    }
    final luma = sum / n;
    final now = DateTime.now();
    if (luma < _darkLuma) {
      _darkSince ??= now;
    } else {
      _darkSince = null;
    }
    final dark = _darkSince != null && now.difference(_darkSince!) >= const Duration(seconds: 1);
    if (dark != _tooDark && mounted) {
      setState(() => _tooDark = dark);
      if (dark) PerfLog.tagged('CAM', {'too_dark': luma.round()});
    }
  }

  // ---- v1.5: "Glare on the card · tilt it a little" ----

  /// A glare pixel is at least this bright, and far brighter than the
  /// card's median ([_measureDark]).
  static const _glareMinLuma = 215;

  /// Glare shows when at least [_glareOn] of the card is far brighter
  /// than its median and its brightest 1 % reach [_glarePeak] (a real
  /// reflection burns out; a card's own bright print doesn't), held for
  /// [_glareHold]; it goes once under [_glareOff] for as long. Owner's
  /// phone, 30 Dec: real reflections read 5–24 % with the top at 238–254;
  /// a bright card with none 0.3–2.6 % with the top at 219–230.
  static const _glareOn = 0.03;
  static const _glareOff = 0.015;
  static const _glarePeak = 235;
  static const _glareHold = Duration(milliseconds: 600);
  DateTime? _glareSince;
  DateTime? _glareGoneSince;
  bool _glare = false;

  /// Where glare is measured (photo / frame fractions): ID card and
  /// passport modes only (a plastic sleeve or laminate; a white page in
  /// Document mode is meant to be bright), on the card's live outline, else
  /// on the card frame shown on screen.
  Rect? _glareArea() {
    if (!mounted) return null;
    final guideAspect = context.read<ScanSessionBloc>().state.rules.aspectRatio;
    if (guideAspect == null) return null;
    final q = _outline ??
        PreviewGeometry.guideQuad(guideAspect, photoAspect: _photoAspect, viewport: _layout.box.size, area: _layout.guideArea);
    final xs = [for (final p in q.points) p.x];
    final ys = [for (final p in q.points) p.y];
    final r = Rect.fromLTRB(xs.reduce(math.min), ys.reduce(math.min), xs.reduce(math.max), ys.reduce(math.max));
    return r.intersect(const Rect.fromLTWH(0, 0, 1, 1));
  }

  DateTime? _glareLogged;

  void _measureGlare(double share, {int? median, int? p99, int? cut}) {
    final now = DateTime.now();
    // What the live frames really show on the card, every 2 s in card
    // modes, to tune the threshold from logs.
    if (median != null && (_glareLogged == null || now.difference(_glareLogged!) >= const Duration(seconds: 2))) {
      _glareLogged = now;
      PerfLog.tagged('CAM', {'glare_share': (share * 100).toStringAsFixed(2), 'card_median': median, 'card_p99': p99, 'glare_cut': cut});
    }
    final on = share >= _glareOn && (p99 ?? 0) >= _glarePeak;
    final off = share < _glareOff;
    _glareSince = on ? (_glareSince ?? now) : null;
    _glareGoneSince = off ? (_glareGoneSince ?? now) : null;
    var glare = _glare;
    if (!_glare && _glareSince != null && now.difference(_glareSince!) >= _glareHold) glare = true;
    if (_glare && _glareGoneSince != null && now.difference(_glareGoneSince!) >= _glareHold) glare = false;
    if (glare != _glare && mounted) {
      setState(() => _glare = glare);
      if (glare) PerfLog.tagged('CAM', {'glare': (share * 100).toStringAsFixed(1)});
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Round 11n, P1-30: the app going away while the camera opens.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.resumed) {
      PerfLog.since('camera_tap', 'app_${state.name}');
    }
    // Round 10, P0-2: released when the app is really in the background
    // (paused), not on every brief "inactive" (the notification shade, a
    // system dialog), which restarted the camera.
    if (state == AppLifecycleState.paused) {
      if (!_camOn) return;
      setState(() {
        _outline = null;
        _outlineSteady = 0;
      });
      unawaited(_shutDown(forGood: false));
    } else if (state == AppLifecycleState.resumed &&
        !_camOn &&
        !_permissionDenied &&
        !_leaving) {
      unawaited(_openCamera());
    }
    // B23-6: Android brings the status bar back after the app was away.
    if (state == AppLifecycleState.resumed && !_leaving) _immersive(true);
  }

  /// The preview is live: shutter enabled, hints shown.
  bool get _ready => !_initializing && _cam != null;

  @override
  void dispose() {
    _magicTipTimer?.cancel();
    _watchdog?.cancel();
    _staleOutline?.cancel();
    _routeIn?.removeStatusListener(_onRouteIn);
    PerfLog.stopClock('camera_tap');
    ScanWarmer.cameraOpen = false;
    WidgetsBinding.instance.removeObserver(this);
    _orientation.stop();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    _immersive(false);
    _focusRingTimer?.cancel();
    _tapFocusTimer?.cancel();
    unawaited(_gyro?.cancel());
    unawaited(_accel?.cancel());
    unawaited(_liveSub?.cancel());
    // Round 11k: the shared detector stays up for the next open.
    _live?.release();
    _shutterPlayer.dispose();
    _sensorConfig?.dispose();
    super.dispose();
  }

  /// Round 7, P0-1: the photo is taken the moment the shutter is tapped.
  /// No waiting for the phone to hold still and no focus call here (focus
  /// is kept on the page before the tap). Within a frame: white flash,
  /// sound, vibration, then "Hold still…" until the file is saved, then the
  /// page flies to the stack. Everything else runs in the session's
  /// background queue (P0-C).
  Future<void> _capture({bool auto = false, bool queued = false}) async {
    if (!auto && !queued) _tracker?.shot();
    // P0-17: the shutter is never blocked: a tap during a shot is taken
    // right after it. B22-3: its sound and haptic play on the tap.
    if (_capturing) {
      if (!auto) {
        _queuedShots++;
        _captureFeedback();
      }
      return;
    }
    final cam = _cam;
    final bloc = context.read<ScanSessionBloc>();
    if (cam == null ||
        _capturing ||
        _storage == StorageLevel.critical ||
        !bloc.state.canCapture) {
      _queuedShots = 0;
      _completeShots();
      return;
    }
    final total = Stopwatch()..start();
    // Round 11f, timing run: a new scan's first shot starts the report that
    // ends when its PDF is ready.
    if (bloc.state.count == 0 &&
        !_photo &&
        !widget.args.retake &&
        !widget.args.returnPages) {
      PerfLog.runStart('${bloc.state.mode.name} scan');
    }
    final shotPage = bloc.state.count + 1;
    // v1.4 B22-3: tap = shot now; nothing is awaited before takePhoto().
    setState(() => _capturing = true);
    if (_shotsDone == null || _shotsDone!.isCompleted) _shotsDone = Completer<void>();
    if (!queued) _captureFeedback();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      debugPrint(
        '[perf] shutter tap → flash on screen ${total.elapsedMilliseconds} ms',
      );
      PerfLog.step('shutter_flash', total.elapsedMilliseconds, page: shotPage);
    });
    try {
      // How the phone is held right now (round 5, P0-1): from the
      // accelerometer, since the plugin's orientation follows the UI, which
      // is locked to portrait. Applied with the sensor angle at ingest.
      // Round 11d, P0-27: camerawesome always captures portrait (patched);
      // how the phone was held comes from our own tracker, which keeps the
      // last pose while the phone is flat over a page (Android's listener
      // flipped photos upside down there).
      // B23-3: only while the lens is moving, at most 300 ms.
      final af = await _afBeforeShot();
      // v1.5 P1-3/4: the part of the photo the preview shows. Ingest cuts
      // the photo to it and maps the live outline and the guide (sent in
      // whole-photo fractions) into the cut when it really cuts.
      final shown = PreviewGeometry.shownPart(photoAspect: _photoAspect, viewport: _layout.box.size);
      // Round 11c, B2: the live outline at the shutter, the page's corners
      // if detection finds none. One that ran off the screen isn't used.
      final outlineAtShot = _outline;
      final live = outlineAtShot != null && PreviewGeometry.insidePart(outlineAtShot, shown) ? outlineAtShot : null;
      final capture = CaptureMeta(
        sensorOrientation: _front ? 270 : 90,
        deviceTurns: _orientation.turns,
        frontCamera: _front,
        // Round 11h, P0-37: the outline held still for a moment (a quarter
        // of the auto-capture hold, ~0.2 s). Round 11i, P1-21: or a page
        // seen in the last 0.5 s; ingest refines it at 800 px instead of
        // the full detector.
        liveLocked: live != null &&
            (_outlineSteady >= 0.25 || DateTime.now().difference(_lastPage) <= const Duration(milliseconds: 500)),
        focus: _focusMode,
        afState: af.af,
        aeState: af.ae,
        waitMs: af.waitMs,
        // v1.5 P1-3/4: the photo is cut to what the preview showed.
        shownAspect: _layout.box.width / _layout.box.height,
      );
      // v1.5 P1-5: tap → native takePhoto() (the rest is timed natively).
      final tapToCall = total.elapsedMilliseconds;
      final shot = await _takePhoto(cam);
      debugPrint(
        '[perf] shutter tap → photo saved ${total.elapsedMilliseconds} ms',
      );
      // v1.5 P1-5: when the exposure really started after the tap, and how
      // long it was (read after the save: never in the shutter's way).
      unawaited(CamState.read().then((st) {
        if (st == null) return;
        final start = (st.raw['shot_start_ms'] as num?)?.toInt() ?? -1;
        PerfLog.tagged('CAM', {
          'shot': shotPage,
          'tap_to_call_ms': tapToCall,
          // When the exposure began, counted from the finger's tap.
          'tap_to_exposure_ms': start < 0 ? -1 : tapToCall + start,
          ...st.shotFields,
        });
      }));
      PerfLog.step(
        'capture',
        total.elapsedMilliseconds,
        page: bloc.state.count + 1,
        output: '${(File(shot).lengthSync() / 1024).round()} KB',
      );
      // B22-4 (internal): a copy of the untouched photo for tuning Auto.
      if (_prefs.saveOriginals) await _keepOriginal(shot, capture);
      if (!mounted) return;
      // The guide frame in photo coordinates: searched first, and the
      // fallback crop if detection finds nothing (ID / passport only).
      final guideAspect = bloc.state.rules.aspectRatio;
      final layout = _layout;
      final guide = guideAspect == null
          ? null
          : PreviewGeometry.guideQuad(
              guideAspect,
              photoAspect: _photoAspect,
              viewport: layout.box.size,
              area: layout.guideArea,
            );
      if (widget.args.retake) {
        context.pop(RetakeShot(shot, guide: guide, capture: capture));
        return;
      }
      if (_photo) return await _toPhotoCrop(shot, capture);
      bloc.add(
        SessionCaptured(shot, guide: guide, capture: capture, live: live),
      );
      setState(() => _flyTick++);
      // ID card (2 sides) / passport (1 page) finish by themselves.
      if (bloc.state.isComplete) {
        bloc.add(SessionFinished(waitAll: widget.args.returnPages));
      }
    } catch (e) {
      debugPrint('[capture] failed: $e');
      PerfLog.tagged('CAM', {'shot': 'failed', 'page': shotPage});
      // B22-3: never silent.
      if (mounted) context.showSnack(context.l10n.cameraPhotoNotSaved, error: true);
    } finally {
      if (mounted) setState(() => _capturing = false);
      // A tap that came while this photo was being taken.
      if (mounted && _queuedShots > 0 && !_leaving) {
        _queuedShots--;
        unawaited(_capture(queued: true));
      } else {
        _queuedShots = 0;
        _completeShots();
      }
    }
  }

  /// "Save original photos": copied before ingest moves or turns the file,
  /// then saved to Pictures/Flash Dox/fd_originals in the background.
  Future<void> _keepOriginal(String shot, CaptureMeta capture) async {
    try {
      final copy = await File(shot).copy('${getIt<FileStore>().captureTemp.path}/fd_original_${DateTime.now().millisecondsSinceEpoch}.jpg');
      // B23-8: the camera's file says orientation 0 (the app turns it at
      // ingest, from how the phone was held), so the copy gets the tag that
      // shows it upright, the same turn ingest makes. Pixels untouched.
      final tag = originalOrientationTag(copy.path, capture);
      if (tag != null) writeJpegOrientation(copy.path, tag);
      unawaited(
        getIt<SaveService>().saveTestFiles([copy], sub: 'fd_originals').whenComplete(() {
          try {
            copy.deleteSync();
          } catch (_) {}
        }),
      );
    } catch (e) {
      debugPrint('[capture] original copy: $e');
    }
  }

  // ---- v1.4 B22-3c: no photo is ever lost ----

  /// Completes when the shot being taken and every tap queued behind it
  /// are done (saved or failed).
  Completer<void>? _shotsDone;

  /// Next is waiting for the shots: a small spinner on it.
  bool _finishing = false;

  void _completeShots() {
    final c = _shotsDone;
    if (c != null && !c.isCompleted) c.complete();
  }

  /// Before Next, Back, a mode switch, flip or HD: every shot in flight
  /// and queued is saved first (at most 3 s).
  /// B22-3: Next was tapped and is waiting for the shots in flight.
  bool _nextTapped = false;

  Future<void> _shotsSettled() async {
    final c = _shotsDone;
    if (c == null || c.isCompleted) return;
    final sw = Stopwatch()..start();
    if (mounted) setState(() => _finishing = true);
    try {
      await c.future.timeout(const Duration(seconds: 3), onTimeout: () {});
    } finally {
      if (mounted) setState(() => _finishing = false);
      PerfLog.tagged('CAM', {'shots_wait_ms': sw.elapsedMilliseconds});
    }
  }

  /// One photo to a new file; a phone that can't take one while the
  /// analysis stream runs gets a second try without it (P1-7).
  Future<String> _takePhoto(aw.PhotoCameraState cam) async {
    Future<String> once() async {
      // Round 11d, P0-26: a new scan's photo goes straight into the draft
      // folder (kept across a crash), not temp.
      final id = 'shot_${newId()}';
      final path = _nextShot = _keepsDraft ? getIt<FileStore>().newOriginalPath(id) : getIt<FileStore>().newCapturePath(id);
      Object? failure;
      await cam.takePhoto(onPhotoFailed: (e) => failure = e);
      final f = File(path);
      if (failure != null || !f.existsSync() || f.lengthSync() == 0) {
        throw StateError('photo failed: $failure');
      }
      return path;
    }

    try {
      return await once();
    } catch (e) {
      if (!_streaming) rethrow;
      debugPrint('[capture] retry without the outline stream: $e');
      PerfLog.since('camera_tap', 'cam_restart', output: 'photo retried without the outline');
      await _stopOutline();
      try {
        return await once();
      } finally {
        unawaited(_startOutline());
      }
    }
  }

  /// A new scan (not a retake, added pages or a tool scan): kept as a
  /// draft, and offered to keep when the user leaves it.
  bool get _keepsDraft =>
      !_photo &&
      !widget.args.retake &&
      !widget.args.returnPages &&
      widget.args.addToDocumentId == null &&
      widget.args.tool == null;

  /// v1.4 B1-1: a passport photo goes upright, then to its crop screen in
  /// place of the camera (what the separate passport photo camera did).
  Future<void> _toPhotoCrop(String shot, CaptureMeta capture) async {
    await getIt<ImageProcessor>().normalizeCapture(shot, capture);
    if (!mounted) return;
    await _shutDown();
    if (!mounted) return;
    context.pushReplacement(
      Routes.photoCrop,
      extra: PhotoCropArgs(photoPath: shot, addToDocumentId: widget.args.photoAddTo, size: widget.args.photoSize),
    );
  }

  /// Round 11d, P0-26: before a mode change, ✕ or Back with pages taken:
  /// "Keep your 5 pages?" Save as document (then Home has it) · Discard ·
  /// Cancel. True when the camera may go on.
  Future<bool> _settlePages() async {
    final bloc = context.read<ScanSessionBloc>();
    final n = bloc.state.count;
    if (n == 0) return true;
    if (!_keepsDraft) {
      if (!await confirmDiscardScan(context, n)) return false;
      bloc.add(const SessionReset());
      return true;
    }
    final choice = await askKeepPages(context, n);
    if (choice == null || !mounted) return false;
    if (choice == KeepPages.discard) {
      bloc.add(const SessionReset());
      return true;
    }
    final pages = await bloc.allPages();
    if (pages.isEmpty) {
      bloc.add(const SessionReset());
      return true;
    }
    final r = await getIt<CreateDocument>()(mode: bloc.state.mode, pages: pages);
    if (!mounted) return false;
    return r.fold(
      (f) {
        context.showSnack(failureMessage(context, f), error: true);
        return false;
      },
      (_) {
        unawaited(getIt<DraftService>().finished());
        bloc.add(const SessionCleared());
        context.showSnack(context.l10n.keepPagesSaved);
        return true;
      },
    );
  }

  /// Round 11b, P0-15.6: leaving the camera (Done, ✕, the app going to
  /// the background) stops everything: the image stream, the live isolate
  /// and the camera. No detection runs after this.
  bool _leaving = false;

  /// [forGood]: Done or ✕ (no restart); else the app went to the
  /// background and the camera comes back on resume.
  /// v1.4 B23-6: no status bar on the camera (like CamScanner); back to
  /// edge-to-edge (B1-3) when the camera goes.
  static void _immersive(bool on) =>
      unawaited(SystemChrome.setEnabledSystemUIMode(on ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge));

  Future<void> _shutDown({bool forGood = true}) async {
    if (forGood) {
      _leaving = true;
      _immersive(false);
    }
    _watchdog?.cancel();
    ScanWarmer.cameraOpen = false;
    await _stopOutline();
    // Round 11i, P1-22: the camera is released before the next screen (or
    // the next camera) asks for it.
    if (forGood) {
      try {
        await aw.CamerawesomePlugin.stop();
      } catch (_) {}
    }
    unawaited(_liveSub?.cancel());
    _liveSub = null;
    _live?.release();
    _live = null;
    _tracker = null;
    _cam = null;
    // Unmounting camerawesome's widget closes the camera.
    if (mounted) {
      setState(() {
        _camOn = false;
        _initializing = !forGood;
      });
    }
  }

  /// P0-16: one status line under the preview, by priority (tilted and no
  /// page for 1 s → page lost → page found); a new message stays at least
  /// 1.5 s. ID / passport show their hint; tools their own.
  String? _statusLine(AppLocalizations l, ScanSessionState s) {
    final hint = widget.args.hint;
    final given = _photo ? CameraHint.passportPhoto : (hint == CameraHint.passportPhoto ? null : hint);
    String? want;
    if (given != null) {
      want = cameraHintText(l, given);
    } else if (s.guide != GuideLabel.documentPage) {
      want = cameraHintText(
        l,
        s.guide == GuideLabel.passport
            ? CameraHint.passport
            : CameraHint.idCard,
      );
    } else if (!_ready) {
      want = null;
    } else if (_outline != null) {
      want = l.cameraPageFound;
    } else if (_tiltGuide &&
        _tilt > 20 &&
        DateTime.now().difference(_lastPage) > const Duration(seconds: 1)) {
      want = l.cameraHoldFlat;
    } else {
      want = l.cameraPointAtPage;
    }
    final now = DateTime.now();
    if (want != _status &&
        (_status == null ||
            now.difference(_statusSince) >=
                const Duration(milliseconds: 1500))) {
      _status = want;
      _statusSince = now;
    } else if (want != _status) {
      // Check again once the current message has had its time.
      Future<void>.delayed(
        const Duration(milliseconds: 1500) - now.difference(_statusSince),
        () {
          if (mounted) setState(() {});
        },
      );
    }
    return _status;
  }

  /// P1-9: HD on / off reopens the camera at the other resolution.
  Future<void> _setHd(bool on) async {
    if (on == _hd) return;
    await _shotsSettled();
    if (!mounted) return;
    // Round 11b, P0-20: once, on a phone with 4 GB or less.
    final ram = getIt<DeviceProfile>().totalBytes;
    if (on &&
        !_prefs.hdWarned &&
        (getIt<DeviceProfile>().isLowRam ||
            (ram != null && ram <= 4 * 1024 * 1024 * 1024 + (256 << 20)))) {
      unawaited(_prefs.setHdWarned());
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.l10n.cameraHdSlow),
            persist: false,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
    setState(() => _hd = on);
    unawaited(_prefs.setHdPhotos(on));
    // Only the photo size changes; the preview box stays as it is.
    await _applyPhotoSize();
  }

  void _setAutoCapture(bool on) {
    setState(() => _autoCapture = on);
    unawaited(_prefs.setAutoCapture(on));
  }

  /// P1-3: ↶ removes the last photo, "Page 4 removed" for 2 s.
  void _undo() {
    final bloc = context.read<ScanSessionBloc>();
    final n = bloc.state.count;
    if (n == 0) return;
    bloc.add(SessionCaptureRemoved(n - 1));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(context.l10n.cameraPageRemoved(n)),
          duration: const Duration(seconds: 2),
          persist: false,
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  /// P1-10: a mode from the strip (or a swipe). v1.4 B1-1: all four modes,
  /// Passport photo included, are this one screen: no route changes (Home
  /// flashed and a second camera went black).
  Future<void> _onMode(ScanMode m) async {
    final bloc = context.read<ScanSessionBloc>();
    if (_countdown != null) return;
    // B22-3: a shot being saved is kept in the mode it was taken in.
    await _shotsSettled();
    if (!mounted) return;
    if (m == (_photo ? ScanMode.photo : bloc.state.mode)) return;
    // Round 11d, P0-26: never lose the pages taken so far.
    if (!await _settlePages() || !mounted) return;
    if (m == ScanMode.photo) {
      // Selfie tools, no outline, 1× (the document mode's camera).
      setState(() {
        _photo = true;
        _outline = null;
        _outlineSteady = 0;
        _autoProgress = 0;
      });
      if (bloc.state.mode != ScanMode.document) bloc.add(const SessionModeChanged(ScanMode.document));
      await _applyModeCamera(ScanMode.document);
      await _startOutline();
      _armWatchdog();
      return;
    }
    final front = _front;
    setState(() {
      _photo = false;
      _timerOn = false;
      _front = false;
    });
    bloc.add(SessionModeChanged(m));
    // Scanning is on the back lens (the lens change reopens the camera).
    if (front) return _reopenCamera();
    await _applyModeCamera(m);
    // The outline (and its detector) for Document.
    await _startOutline();
    _armWatchdog();
  }

  void _onSwipe(int step) {
    final s = context.read<ScanSessionBloc>().state;
    // The mode row's order, ✦ Magic after Document when offered (B21-3).
    final entries = [
      (ScanMode.passport, false),
      (ScanMode.idCard, false),
      (ScanMode.document, false),
      if (_magicAllowed) (ScanMode.document, true),
      (ScanMode.photo, false),
    ];
    final now = _photo ? (ScanMode.photo, false) : (s.mode, s.mode == ScanMode.document && s.magic && _magicAllowed);
    final i = entries.indexOf(now) + step;
    if (i < 0 || i >= entries.length) return;
    final (m, magic) = entries[i];
    unawaited(magic ? _onMagicMode() : _onModeEntry(m));
  }

  /// P1-6 (artboard *CameraSettings*): toggles, all saved.
  Future<void> _openSettings() async {
    await AppBottomSheet.show<void>(
      context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final l = ctx.l10n;
          Widget toggle(
            String title,
            String hint,
            bool value,
            void Function(bool) onChanged,
          ) => SwitchListTile.adaptive(
            value: value,
            onChanged: (v) {
              onChanged(v);
              setSheet(() {});
            },
            title: Text(
              title,
              style: ctx.text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(hint),
            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
          );
          return AppBottomSheet(
            title: l.cameraSettings,
            child: Column(
              children: [
                toggle(
                  l.cameraAutoCapture,
                  l.cameraAutoCaptureHint,
                  _autoCapture,
                  _setAutoCapture,
                ),
                toggle(
                  l.cameraHdPhotos,
                  l.cameraHdPhotosHint,
                  _hd,
                  (v) => unawaited(_setHd(v)),
                ),
                toggle(l.cameraTiltGuide, l.cameraTiltGuideHint, _tiltGuide, (
                  v,
                ) {
                  setState(() => _tiltGuide = v);
                  unawaited(_prefs.setTiltGuide(v));
                }),
                toggle(l.cameraGrid, l.cameraGridHint, _grid, (v) {
                  setState(() => _grid = v);
                  unawaited(_prefs.setGrid(v));
                }),
                toggle(
                  l.cameraShutterSound,
                  l.cameraShutterSoundHint,
                  _prefs.shutterSound,
                  (v) => unawaited(_prefs.setShutterSound(v)),
                ),
                toggle(
                  l.cameraAutoCrop,
                  l.cameraAutoCropHint,
                  _prefs.autoCrop,
                  (v) => unawaited(_prefs.setAutoCrop(v)),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (mounted) setState(() {});
  }

  /// Where the preview box and the frame are (round 7, P0-2).
  /// Round 11b, C2: the box has the same size and place in every mode and
  /// setting (HD changes the photo's shape on some phones); the camera
  /// stream is cover-fitted into it.
  CameraLayout get _layout => CameraOverlay.layoutFor(
    MediaQuery.of(context),
    PreviewGeometry.defaultPhotoAspect,
    modes: _showModes,
  );

  /// The live outline (photo fractions) where it shows in the box.
  Quad? _outlineOnScreen() {
    final q = _outline;
    if (q == null) return null;
    final box = _layout.box.size;
    Pt map(Pt p) {
      final o = PreviewGeometry.photoToViewport(
        Offset(p.x, p.y),
        photoAspect: _photoAspect,
        viewport: box,
      );
      return Pt(o.dx, o.dy);
    }

    return Quad(tl: map(q.tl), tr: map(q.tr), br: map(q.br), bl: map(q.bl));
  }

  /// Round 11d, P1-15: the strip in every mode, the passport photo camera
  /// included (not for a Retake or pages added to a document).
  bool get _showModes =>
      !widget.args.retake &&
      !widget.args.returnPages &&
      widget.args.addToDocumentId == null &&
      widget.args.photoAddTo == null;

  Widget? _banner(BuildContext context, ScanSessionState s) {
    final l = context.l10n;
    final bloc = context.read<ScanSessionBloc>();
    final n = s.notice;
    if (n != null) {
      return switch (n.kind) {
        NoticeKind.unreadable => NoticeBanner(
          text: l.cameraUnreadable,
          icon: AppIcons.warning,
          actions: [
            (
              l.cameraRetake,
              () => bloc.add(SessionRetakeRequested(n.captureId)),
            ),
          ],
        ),
        NoticeKind.dark => NoticeBanner(
          text: l.cameraDark,
          icon: AppIcons.flashOn,
          actions: [
            (l.commonOk, () => bloc.add(const SessionNoticeDismissed())),
          ],
        ),
      };
    }
    return switch (_storage) {
      StorageLevel.critical => NoticeBanner(
        text: l.cameraStorageFull,
        icon: AppIcons.storage,
      ),
      StorageLevel.low => NoticeBanner(
        text: l.cameraStorageLow,
        icon: AppIcons.storage,
      ),
      StorageLevel.ok => null,
    };
  }

  /// "Import": Photos or Files, then the same pipeline as the camera.
  Future<void> _importFromSheet() async {
    final source = await pickPageSource(context, camera: false);
    if (source == null || !mounted) return;
    await _import(gallery: source == PageSource.photos);
  }

  Future<void> _import({required bool gallery}) async {
    final svc = getIt<ImportService>();
    final r = gallery ? await svc.fromGallery() : await svc.fromFiles();
    if (!mounted) return;
    r.fold(
      (f) {
        if (f is! CancelledFailure) {
          context.showSnack(failureMessage(context, f), error: true);
        }
      },
      (paths) => context.read<ScanSessionBloc>().add(SessionImported(paths)),
    );
  }

  Future<void> _onReady(BuildContext context, ScanSessionState s) async {
    final pages = s.result!;
    if (s.magic && _magicShown(s)) return _toMagic(context, s);
    if (widget.args.returnPages) {
      // The caller takes whole pages: imports still being prepared too.
      final more = await Future.wait([for (final p in s.pending) p.page]);
      if (!context.mounted) return;
      context.pop([
        ...pages,
        for (final r in more) ?r?.page,
      ]);
      return;
    }
    final args = EditorArgs(
      pages: pages,
      mode: s.mode,
      documentId: widget.args.addToDocumentId,
      addingPages: widget.args.addToDocumentId != null,
      tool: widget.args.tool,
      blurryPages: s.blurryPages,
      pending: s.pending,
      pendingPhotos: {
        for (final (i, c) in s.captures.indexed)
          if (c.page == null) i: c.path,
      },
    );
    context.pushReplacement(Routes.adjust, extra: args);
  }

  /// v1.4 B2-2: "Magic ›": the magic screen over the camera. It saves the
  /// document and opens the viewer; Cancel comes back here with every page
  /// kept, and the camera opens again. Pages added to a document come back
  /// with the first new page's id, for the viewer.
  Future<void> _toMagic(BuildContext context, ScanSessionState s) async {
    final bloc = context.read<ScanSessionBloc>();
    final router = GoRouter.of(context);
    final result = await router.push<String>(
      Routes.magic,
      extra: MagicArgs(
        pages: s.result!,
        pending: [for (final p in s.pending) (order: p.order, page: p.page.then((r) => r?.page))],
        mode: s.mode,
        documentId: widget.args.addToDocumentId,
        readyAtTap: s.captures.where((c) => c.status != CaptureStatus.processing).length,
      ),
    );
    if (!mounted) return;
    if (result != null) {
      // Added to a document: back to its viewer.
      router.pop(result);
      return;
    }
    bloc.add(const SessionResumed());
    _leaving = false;
    await _openCamera();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocConsumer<ScanSessionBloc, ScanSessionState>(
      listenWhen: (a, b) =>
          a.status != b.status || a.flash != b.flash || a.mode != b.mode,
      listener: (context, s) {
        if (s.status == SessionStatus.ready) unawaited(_onReady(context, s));
        if (s.status == SessionStatus.failed) {
          context.showSnack(failureMessage(context, s.failure), error: true);
        }
        unawaited(_applyFlash(s.flash));
        unawaited(_applyModeCamera(s.mode));
      },
      builder: (context, s) {
        // "Document · 3 pages"; ID cards name the side being taken.
        final side = widget.args.retake ? widget.args.retakeSide : s.nextSide;
        // B21-3: the Magic mode is named on top too.
        final modeName = s.magic && _magicShown(s) ? l.magicToggle : modeLabel(context, s.mode);
        final title = side != null
            ? '${modeLabel(context, s.mode)} · ${side == CardSide.back ? l.cameraGuideBack : l.cameraGuideFront}'
            : _photo && !widget.args.retake
            ? l.modePhoto
            : widget.args.retake
            ? l.adjustRetake
            : s.count == 0
            ? modeName
            : '$modeName · ${l.pagesCount(s.count)}';
        // B22-3: also while a shot is still being saved (it isn't counted
        // until its file exists), so Back waits for it.
        final guard =
            !widget.args.retake &&
            (s.count > 0 || _capturing || _queuedShots > 0) &&
            s.status != SessionStatus.ready;
        return DiscardScanGuard(
          guard: guard,
          pageCount: s.count,
          onDiscard: () {
            context.read<ScanSessionBloc>().add(const SessionReset());
            context.pop();
          },
          onBack: () async {
            final router = GoRouter.of(context);
            await _shotsSettled();
            if (!mounted || !await _settlePages() || !mounted) return;
            await _shutDown();
            router.pop();
          },
          child: AppScaffold(
            backgroundColor: Colors.black,
            body: Stack(
              fit: StackFit.expand,
              children: [
                CameraOverlay(
                  preview: _preview(context),
                  rules: s.rules,
                  title: title,
                  guide: _statusLine(l, s),
                  flash: s.flash,
                  captureCount: s.count,
                  // The cropped page once processed (P0-3); a placeholder before.
                  lastCapturePath: s.captures.lastOrNull?.thumb,
                  canFinish: s.canFinish && !widget.args.retake,
                  showModes: _showModes,
                  shownMode: _photo ? ScanMode.photo : null,
                  photoAspect: PreviewGeometry.defaultPhotoAspect,
                  ready: _ready,
                  // P0-17: never grey while a photo is being taken.
                  capturing:
                      s.status == SessionStatus.preparing ||
                      _storage == StorageLevel.critical,
                  onClose: () async {
                    final nav = Navigator.of(context);
                    await _shotsSettled();
                    if (mounted) await nav.maybePop();
                  },
                  onFlash: () => context.read<ScanSessionBloc>().add(
                    const SessionFlashToggled(),
                  ),
                  onMode: (m) => unawaited(_onModeEntry(m)),
                  onShutter: _shutter,
                  onFlip: _photo ? _flip : null,
                  onTimer: _photo
                      ? () => setState(() => _timerOn = !_timerOn)
                      : null,
                  timerOn: _timerOn,
                  countdown: _countdown,
                  onGallery: widget.args.retake || _photo ? null : _importFromSheet,
                  onFinish: () async {
                    PerfLog.begin('adjust_open');
                    PerfLog.begin('adjust_corners');
                    // P0-15.6: the camera and the live outline stop at once;
                    // round 11i, P1-22: released before Adjust edges opens.
                    final bloc = context.read<ScanSessionBloc>();
                    // B22-3: one Next at a time (a second tap in the same
                    // frame would otherwise finish twice).
                    if (_nextTapped) return;
                    _nextTapped = true;
                    // B22-3: the shots still being saved come along.
                    await _shotsSettled();
                    if (!mounted) return;
                    // Every shot failed (its snackbar said so): stay.
                    if (!bloc.state.canFinish) {
                      _nextTapped = false;
                      return;
                    }
                    await _shutDown();
                    _nextTapped = false;
                    bloc.add(SessionFinished(waitAll: widget.args.returnPages));
                  },
                  onRemoveLast: s.count == 0 ? null : _undo,
                  onUndo: widget.args.retake ? null : _undo,
                  onSettings: _photo ? null : _openSettings,
                  autoCapture: _autoCapture,
                  onAutoCapture:
                      s.mode == ScanMode.document && !widget.args.retake && !_photo
                      ? () => _setAutoCapture(!_autoCapture)
                      : null,
                  hd: _hd,
                  onHd: _photo ? null : () => unawaited(_setHd(!_hd)),
                  outline: _outlineWanted ? _outlineOnScreen() : null,
                  grid: _grid,
                  level: _status == l.cameraHoldFlat ? _tilt : null,
                  captureProgress: _autoCapture && s.mode == ScanMode.document && !_photo
                      ? _autoProgress
                      : 0,
                  preparing: s.status == SessionStatus.preparing,
                  shooting: _capturing && !_photo && !widget.args.retake,
                  finishing: _finishing,
                  onSwipe: _showModes ? _onSwipe : null,
                  magic: s.magic && _magicShown(s),
                  onMagic: _magicAllowed ? () => unawaited(_onMagicMode()) : null,
                  magicTip: _magicTip,
                  // B22-5: the torch gives the light; no extra wait.
                  glare: _glare && !_photo,
                  onTooDark: _tooDark && !_photo && s.flash != CameraFlash.torch
                      ? () => context.read<ScanSessionBloc>().add(const SessionFlashSet(CameraFlash.torch))
                      : null,
                  focusPoint: _focusPoint,
                  flashTick: _flashTick,
                  onPreviewTap: _onPreviewTap,
                  stackKey: _stackKey,
                  flyTick: _flyTick,
                  banner: _banner(context, s),
                ),
                // Round 11, P1-2: no box over the preview while the pages are
                // finished; a small spinner on the stack instead. (Imports,
                // with no stack yet, still say so.)
                if (s.status == SessionStatus.preparing && s.count == 0)
                  ProgressOverlay(label: l.sharePreparing),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _preview(BuildContext context) {
    final l = context.l10n;
    // Round 10, P0-2: while the camera starts, the box is plain black (no
    // spinner) and the preview fades in when it's live.
    // B1-1: never a black screen; a tap retries (_onPreviewTap).
    if (_cameraFailed) {
      return ColoredBox(
        color: const Color(0xFF1C1C1E),
        child: Center(
          child: Text(
            l.cameraNotStarted,
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(color: Colors.white),
          ),
        ),
      );
    }
    if (_permissionDenied || (!_camOn && !_initializing && !_leaving)) {
      return EmptyState(
        icon: AppIcons.camera,
        title: l.cameraPermissionTitle,
        body: l.cameraPermissionBody,
        action: SecondaryButton(
          label: l.cameraImportInstead,
          icon: AppIcons.gallery,
          expand: false,
          onPressed: () => _import(gallery: true),
        ),
      );
    }
    final config = _sensorConfig;
    // Round 7, P0-2: the whole preview in a box of its own shape (3:4, like
    // the photo), never cover-cropped: the photo shows what's on screen.
    // Round 11i, P1-22: never a plain black screen: a dark grey preview
    // area saying "Starting camera…" until the first frame, which fades in.
    final camera = !_camOn || config == null
        ? const SizedBox.expand()
        : AnimatedOpacity(
              // B23-4: and black until auto-exposure has settled (≤ 0.5 s),
              // so the first over-bright frames are never seen.
              opacity: _ready && !_aeWaiting ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: KeyedSubtree(
                key: ValueKey(_camKey),
                child: aw.CameraAwesomeBuilder.custom(
                  sensorConfig: config,
                  saveConfig: aw.SaveConfig.photo(
                    pathBuilder: (sensors) async =>
                        aw.SingleCaptureRequest(_nextShot, sensors.first),
                  ),
                  // v1.4 B23-6: the preview fills its box (a centred crop of
                  // the 4:3 stream); PreviewGeometry maps that crop.
                  previewFit: aw.CameraPreviewFit.cover,
                  progressIndicator: const SizedBox.expand(),
                  // Our own tap-to-focus and zoom (the overlay above it).
                  onPreviewTapBuilder: (_) =>
                      aw.OnPreviewTap(onTap: (_, _, _) {}, onTapPainter: null),
                  onPreviewScaleBuilder: (_) =>
                      aw.OnPreviewScale(onScale: (_) {}),
                  onImageForAnalysis: _onFrame,
                  imageAnalysisConfig: aw.AnalysisConfig(
                    androidOptions: const aw.AndroidAnalysisOptions.nv21(
                      width: LivePageDetector.liveSize,
                    ),
                    // Round 11i, P1-21: ~3 a second (a frame is skipped
                    // while the last one is still being looked at).
                    maxFramesPerSecond: 3,
                    autoStart: false,
                  ),
                  builder: (state, _) {
                    _onCameraState(state);
                    return const SizedBox.shrink();
                  },
                ),
              ),
            );
    return ColoredBox(
      color: const Color(0xFF1C1C1E),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (!_ready)
            Center(
              child: Text(
                context.l10n.cameraStarting,
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(color: Colors.white70),
              ),
            ),
          camera,
        ],
      ),
    );
  }
}

/// Storage, blur and low-light notices above the camera controls.
String cameraHintText(AppLocalizations l, CameraHint hint) => switch (hint) {
  CameraHint.document => l.cameraHintDocument,
  CameraHint.idCard => l.cameraHintCard,
  CameraHint.passport => l.cameraHintPassport,
  CameraHint.passportPhoto => l.cameraHintPassportPhoto,
  CameraHint.signature => l.cameraHintSignature,
  CameraHint.extractText => l.cameraHintExtractText,
};
