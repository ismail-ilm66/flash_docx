import 'dart:async';

import 'package:flash_dox/app/app.dart';
import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/flavor.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/perf/ui_watch.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/review_prompt.dart';
import 'package:flash_dox/features/documents/data/db/db_sync.dart';
import 'package:flash_dox/features/editor/data/services/edge_models_service.dart';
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
  // v1.4 B21-5: a default filter Enhance saved by itself goes back to Auto.
  await getIt<PrefsService>().resetRememberedFilters();
  await ReviewPrompt.init(getIt<PrefsService>());
  unawaited(_joinOtherCopies());
  _addModelLicences();

  // Round 11k, P0-43: freezes in the [FD-PERF] log (test build).
  UiWatch.install();
  unawaited(FirebaseServices.instance.start().then((_) => getIt<EdgeModelsService>().init()));
  runApp(const FlashDoxApp());
}

/// v1.4 B2-1: the two corner models' licences, in Settings → Licences.
void _addModelLicences() {
  LicenseRegistry.addLicense(() async* {
    for (final (pkg, file) in [('scanic (Flash Magic corner model A)', 'LICENSE_scanic.txt'), ('DocCornerNet (Flash Magic corner model B)', 'LICENSE_DocCornerNet.txt')]) {
      try {
        yield LicenseEntryWithLineBreaks([pkg], await rootBundle.loadString('assets/models/$file'));
      } on Object {
        // Not bundled (tests).
      }
    }
  });
}

/// v1.4 B11-1: Home hears saves made in an "Open with" copy of the app.
Future<void> _joinOtherCopies() async {
  var engine = 'main';
  try {
    engine = await const MethodChannel('com.swtnoa.flashdox/device').invokeMethod<String>('engine') ?? engine;
  } on Object {
    // Off Android: one copy.
  }
  await getIt<DbSync>().start(engine: engine);
}

class _LogObserver extends BlocObserver {
  @override
  void onError(BlocBase<dynamic> bloc, Object error, StackTrace stackTrace) {
    debugPrint('${bloc.runtimeType} error: $error');
    super.onError(bloc, error, stackTrace);
  }
}
