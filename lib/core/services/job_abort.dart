import 'dart:io';

/// Round 11n, P0-50: a job on the worker that was made outdated while it
/// ran (a newer look of the same page) stops at its next step instead of
/// finishing for nothing. The main isolate drops a marker file for the
/// running job ([path]); long jobs call [check] between steps.
abstract final class JobAbort {
  /// The running job's marker file (worker isolate), or null.
  static String? path;

  static bool get requested {
    final p = path;
    return p != null && File(p).existsSync();
  }

  /// Throws [JobAborted] at [at] when the running job is outdated. The
  /// caller frees its images first (see [requested]).
  static void check(String at) {
    if (requested) throw JobAborted(at);
  }
}

/// A running job stopped because it was outdated (see [JobAbort]).
class JobAborted implements Exception {
  const JobAborted(this.at);

  /// The step it stopped at.
  final String at;

  @override
  String toString() => 'JobAborted at $at';
}
