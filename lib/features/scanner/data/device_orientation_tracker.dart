import 'dart:async';

import 'package:flash_dox/features/scanner/domain/entities/capture_meta.dart';
import 'package:injectable/injectable.dart';
import 'package:sensors_plus/sensors_plus.dart';

/// How the phone is held, from the accelerometer (round 5, P0-1). The camera
/// UI is locked to portrait, so the camera plugin's orientation is always
/// portrait; gravity isn't. No permission is needed. Flat over a page keeps
/// the last confident pose (portrait until there is one).
///
/// v1.4 B21-1, layer 1: a pose counts only while the phone is tilted more
/// than ~25° from flat ([tilted]; was ~18°), and each camera opening starts
/// on portrait (the app's screens are portrait, so a page usually is too).
@lazySingleton
class DeviceOrientationTracker {
  StreamSubscription<AccelerometerEvent>? _sub;
  int _users = 0;
  int _turns = 0;

  /// Clockwise quarter turns that bring a portrait capture upright.
  int get turns => _turns;

  /// Gravity across the screen (m/s²) above which the phone counts as
  /// tilted: 9.81 × sin 25°.
  static const tilted = 4.15;

  void start() {
    if (_users++ > 0) return;
    _turns = 0;
    try {
      _sub = accelerometerEventStream(samplingPeriod: SensorInterval.uiInterval).listen(
        (e) => _turns = classifyGravity(e.x, e.y, _turns, flat: tilted),
        // No sensor: stay on the last pose.
        onError: (Object _) {},
      );
    } on Object {
      _sub = null;
    }
  }

  void stop() {
    if (_users == 0 || --_users > 0) return;
    unawaited(_sub?.cancel());
    _sub = null;
  }
}
