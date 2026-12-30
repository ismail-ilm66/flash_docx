import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// v1.4 B23-3/4/5/7: what the camera is doing, from the patched
/// camerawesome (`FlashDoxCamState.kt`, read only). Null off Android, or
/// before the camera has bound.
class CamState {
  const CamState(this.raw);

  final Map<String, Object?> raw;

  static const _channel = MethodChannel('com.swtnoa.flashdox/camstate');
  static const _events = EventChannel('com.swtnoa.flashdox/camstate/events');

  /// Tests set this instead of the platform channel.
  static Future<CamState?> Function()? readForTests;

  /// The last state pushed by the camera (AF / AE changes, the first
  /// preview frame): read at the shutter with no round trip.
  static CamState? latest;
  // For the app's lifetime (the camera's pushes are tiny and rare).
  // ignore: cancel_subscriptions
  static StreamSubscription<Object?>? _sub;
  static final _changes = StreamController<CamState>.broadcast();

  /// Starts listening to the camera's pushes (once per app run).
  static void watch() {
    if (_sub != null || !Platform.isAndroid) return;
    _sub = _events.receiveBroadcastStream().listen((e) {
      if (e is Map) {
        final s = CamState(e.cast<String, Object?>());
        latest = s;
        _changes.add(s);
      }
    }, onError: (Object _) {});
  }

  /// The next pushed state (null after [timeout]).
  static Future<CamState?> next(Duration timeout) =>
      _changes.stream.first.then<CamState?>((s) => s).timeout(timeout, onTimeout: () => null);

  /// Asks the camera now (a round trip: not for the shutter).
  static Future<CamState?> read() async {
    final t = readForTests;
    if (t != null) return t();
    if (!Platform.isAndroid) return null;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('state');
      return m == null ? null : CamState(m);
    } on Object {
      return null;
    }
  }

  /// CONTROL_AF_STATE: `passive_scan` while the lens is moving.
  String get af => '${raw['af'] ?? 'none'}';

  /// CONTROL_AE_STATE: `converged` once exposure has settled.
  String get ae => '${raw['ae'] ?? 'none'}';

  /// Preview frames since the camera was last bound.
  int get frames => (raw['frames'] as num?)?.toInt() ?? 0;

  int get firstFrameMs => (raw['first_frame_ms'] as num?)?.toInt() ?? -1;

  /// Auto-exposure has settled (or can't settle without the flash).
  bool get aeSettled => ae == 'converged' || ae == 'flash_required' || ae == 'locked';

  String field(String k) => '${raw[k] ?? '?'}';

  /// v1.5 P1-5: Remote Config `short_shutter_enabled`: the camera may take
  /// the photo at ~1/60 s when auto-exposure is slower (more ISO, same
  /// brightness).
  static Future<void> setShortShutter(bool on) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setShortShutter', on);
    } on Object {
      // An older camera plugin: nothing to set.
    }
  }

  /// v1.5 P1-5, the last photo, for the `[FD-CAM]` shot line: the native
  /// takePhoto() call → exposure start (`shot_start_ms`) and → file saved,
  /// the short shutter (`on`, or why not: `fast_enough`, `flash`,
  /// `no_manual`, `off`…), and the exposure / ISO at exposure start.
  Map<String, Object?> get shotFields => {
    'shot_start_ms': raw['shot_start_ms'],
    'shot_saved_ms': raw['shot_saved_ms'],
    'short_shutter': raw['shot_short'],
    'exp_us': raw['shot_exp_us'],
    'iso': raw['shot_iso'],
    'short_wait_ms': raw['shot_wait_ms'],
  };
}
