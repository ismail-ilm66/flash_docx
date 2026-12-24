import 'dart:math' as math;

/// One gyroscope reading: rotation rates (rad/s) and when it was taken.
typedef GyroSample = ({double x, double y, double z, DateTime at});

/// Round 7, P0-1: the gyroscope drives a "Hold still" hint on the preview,
/// before the tap. v1.4 B11-3: a tap while the phone moves waits until it
/// is steady ([steadyNeed]), at most [steadyMax] (round 6 waited up to 1 s
/// with no sign; users moved the phone, thinking the photo was taken).
class MotionMonitor {
  /// B11-3: steady this long before the shot…
  static const Duration steadyNeed = Duration(milliseconds: 150);

  /// …waiting at most this long.
  static const Duration steadyMax = Duration(milliseconds: 600);

  static const Duration _poll = Duration(milliseconds: 15);

  /// No reading for this long: no gyroscope, so no waiting.
  static const Duration _stale = Duration(milliseconds: 500);

  /// Clearly moving: at or over this rotation rate…
  static const double movingRate = 0.3;

  /// …and still again once it stays under this one…
  static const double stillRate = 0.15;

  /// …for this long.
  static const Duration settle = Duration(milliseconds: 300);

  bool _moving = false;
  DateTime? _stillSince;
  bool _movedSinceFocus = true;
  DateTime? _lastAt;
  DateTime? _calmSince;

  /// The phone is moving: show the hint.
  bool get isMoving => _moving;

  /// Adds a reading; true when [isMoving] changed.
  bool add(GyroSample s) {
    final rate = math.sqrt(s.x * s.x + s.y * s.y + s.z * s.z);
    _lastAt = s.at;
    _calmSince = rate < stillRate ? (_calmSince ?? s.at) : null;
    if (rate >= movingRate) {
      _stillSince = null;
      _movedSinceFocus = true;
      if (_moving) return false;
      _moving = true;
      return true;
    }
    if (!_moving) return false;
    if (rate >= stillRate) {
      _stillSince = null;
      return false;
    }
    final since = _stillSince ??= s.at;
    if (s.at.difference(since) < settle) return false;
    _moving = false;
    _stillSince = null;
    return true;
  }

  /// B11-3: how long the phone has turned slower than [stillRate] at
  /// [now]; null when there is no recent reading (no gyroscope).
  Duration? steadyFor(DateTime now) {
    final last = _lastAt;
    if (last == null || now.difference(last) > _stale) return null;
    final calm = _calmSince;
    return calm == null ? Duration.zero : now.difference(calm);
  }

  /// B11-3: waits until the phone has been steady for [need], at most
  /// [max]; returns how long it waited.
  Future<Duration> untilSteady({Duration need = steadyNeed, Duration max = steadyMax}) async {
    final wait = Stopwatch()..start();
    while (true) {
      final steady = steadyFor(DateTime.now());
      final left = max - wait.elapsed;
      if (steady == null || steady >= need || left <= Duration.zero) return wait.elapsed;
      await Future<void>.delayed(left < _poll ? left : _poll);
    }
  }

  /// B11-3: the phone moved since focus was last set on the page.
  bool get movedSinceFocus => _movedSinceFocus;

  /// B11-3: focus was just set on the page.
  void markFocused() => _movedSinceFocus = false;

  /// Whether focus should go back to the page: the phone moved since the
  /// last time (or focus was never set) and it isn't moving now. Re-aiming
  /// a phone that hasn't moved only makes the lens hunt.
  bool takeFocusRefresh() {
    if (_moving || !_movedSinceFocus) return false;
    _movedSinceFocus = false;
    return true;
  }
}
