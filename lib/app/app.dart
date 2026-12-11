import 'dart:async';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/app_router.dart';
import 'package:flash_dox/app/router/open_shortcut.dart';
import 'package:flash_dox/app/theme/app_theme.dart';
import 'package:flash_dox/app/update_gate.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/perf/perf_run_dialog.dart';
import 'package:flash_dox/core/services/deferred_open.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/shortcut_service.dart';
import 'package:flash_dox/features/pdf/data/pdf_inbox.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_navigation.dart';
import 'package:flash_dox/features/settings/presentation/cubit/theme_cubit.dart';
import 'package:flash_dox/l10n/gen/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class FlashDoxApp extends StatefulWidget {
  const FlashDoxApp({super.key});

  @override
  State<FlashDoxApp> createState() => _FlashDoxAppState();
}

class _FlashDoxAppState extends State<FlashDoxApp> {
  late final GoRouter _router = buildRouter();

  @override
  void initState() {
    super.initState();
    // Update 2, U2-20: a launcher shortcut tapped while the app runs.
    ShortcutService.listen((id) async {
      if (FirebaseServices.instance.updateRequired) {
        await DeferredOpen.storeShortcut(id);
        await DeferredOpen.waitForAccess();
        if (!mounted || await DeferredOpen.takeShortcut() != id) return;
      }
      openShortcut(_router, id);
    });
    // Update 2, U2-06: a PDF from another app while Flash Dox runs.
    PdfInbox.listen((drop) async {
      if (FirebaseServices.instance.updateRequired) {
        await DeferredOpen.storePdf(drop);
        await DeferredOpen.waitForAccess();
        final pending = await DeferredOpen.takePdf();
        if (!mounted || pending == null) return;
        drop = pending;
      }
      final context = rootNavigatorKey.currentContext;
      if (context == null || !context.mounted) return;
      unawaited(openInboxDrop(_router, context, drop, coldStart: false));
    });
  }

  @override
  Widget build(BuildContext context) {
    return MultiBlocProvider(
      providers: [
        BlocProvider.value(value: getIt<ThemeCubit>()),
      ],
      child: BlocBuilder<ThemeCubit, ThemeMode>(
        builder: (context, mode) => MaterialApp.router(
          title: 'Flash Dox',
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light,
          darkTheme: AppTheme.dark,
          themeMode: mode,
          routerConfig: _router,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          // Round 11f: a test build shows each scan's times when its PDF
          // is ready.
          builder: (context, child) => UpdateGate(
            router: _router,
            child: PerfLog.enabled
                ? PerfRunListener(navigatorKey: rootNavigatorKey, child: child ?? const SizedBox.shrink())
                : child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }
}
