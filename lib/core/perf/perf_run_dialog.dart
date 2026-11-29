import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flash_dox/shared/widgets/app_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Round 11f, timing run (test build only): the scan's times on screen,
/// from the first shutter tap to the PDF being ready, with a Copy button,
/// for a phone that can't be connected to a computer.
class PerfRunDialog extends StatelessWidget {
  const PerfRunDialog({required this.report, super.key});

  final String report;

  static Future<void> show(BuildContext context, String report) => showDialog<void>(
        context: context,
        builder: (_) => PerfRunDialog(report: report),
      );

  static Future<void> copy(BuildContext context, String report) async {
    await Clipboard.setData(ClipboardData(text: report));
    if (context.mounted) context.showSnack(context.l10n.testRunCopied);
  }

  /// Round 11h: the run's report file and the whole log, as files (never
  /// cut short like a long text through the clipboard).
  static Future<void> shareFiles() async {
    final files = [
      if (PerfLog.lastRunFile case final f?) File(f),
      if (PerfLog.path case final p?) File(p),
    ].where((f) => f.existsSync()).toList();
    if (files.isEmpty) return;
    await getIt<ShareService>().shareFiles(files, subject: 'Flash Dox [FD-PERF]');
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AppDialog(
      title: l.testRunTitle,
      content: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
        child: SingleChildScrollView(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SelectableText(
              report,
              style: const TextStyle(fontFamily: 'monospace', fontSize: 11, height: 1.3),
            ),
          ),
        ),
      ),
      primaryLabel: l.testRunShare,
      onPrimary: () async {
        await shareFiles();
        if (context.mounted) Navigator.of(context).pop();
      },
      secondaryLabel: l.testRunCopy,
      onSecondary: () async {
        await copy(context, report);
        if (context.mounted) Navigator.of(context).pop();
      },
    );
  }
}

/// Shows each finished run's report over whatever screen is open.
class PerfRunListener extends StatefulWidget {
  const PerfRunListener({required this.navigatorKey, required this.child, super.key});

  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<PerfRunListener> createState() => _PerfRunListenerState();
}

class _PerfRunListenerState extends State<PerfRunListener> {
  @override
  void initState() {
    super.initState();
    PerfLog.lastRun.addListener(_show);
  }

  @override
  void dispose() {
    PerfLog.lastRun.removeListener(_show);
    super.dispose();
  }

  void _show() {
    final report = PerfLog.lastRun.value;
    final ctx = widget.navigatorKey.currentContext;
    if (report == null || ctx == null) return;
    // After the frame: the share sheet's own route may still be closing.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = widget.navigatorKey.currentContext;
      if (c != null && c.mounted) PerfRunDialog.show(c, report).ignore();
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
