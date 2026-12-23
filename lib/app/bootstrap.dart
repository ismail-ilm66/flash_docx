import 'dart:async';

import 'package:flash_dox/app/app.dart';
import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/flavor.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/perf/ui_watch.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/review_prompt.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_native_splash/flutter_native_splash.dart';

Future<void> bootstrap(Flavor flavor) async {
  final binding = WidgetsFlutterBinding.ensureInitialized();
  FlutterNativeSplash.preserve(widgetsBinding: binding);
  FlavorConfig.set(flavor);

  // No log output in release ([perf], [ingest], [shrink], [smart]…). Profile
  // builds keep them for timing runs on the test phones.
  if (kReleaseMode) debugPrint = (message, {wrapWidth}) {};

  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  // v1.4 B1-3: edge-to-edge on every Android version, as Android 15+ does
  // anyway; every screen keeps its controls inside the system bars.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  if (flavor == Flavor.dev) {
    Bloc.observer = _LogObserver();
  }

  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    ReviewPrompt.sessionError();
    FirebaseServices.instance.error(details.exception, details.stack ?? StackTrace.current, fatal: true);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    ReviewPrompt.sessionError();
    FirebaseServices.instance.error(error, stack, fatal: true);
    debugPrint('Uncaught: $error\n$stack');
    return true;
  };

  await configureDependencies();
  PerfLog.on = getIt<PrefsService>().perfLog;
  await ReviewPrompt.init(getIt<PrefsService>());

  // Round 11k, P0-43: freezes in the [FD-PERF] log (test build).
  UiWatch.install();
  unawaited(FirebaseServices.instance.start());
  runApp(const FlashDoxApp());
}

class _LogObserver extends BlocObserver {
  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    debugPrint('${bloc.runtimeType} error: $error');
    super.onError(bloc, error, stackTrace);
  }
}
