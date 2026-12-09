import 'dart:async';

import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';

/// Update 2, U2-03: the plain message for [error].
String pdfErrorMessage(BuildContext context, PdfError error) {
  final l = context.l10n;
  return switch (error) {
    PdfError.damaged || PdfError.cancelled => l.pdfErrDamaged,
    PdfError.password => l.pdfErrPassword,
    PdfError.notPdf => l.pdfErrNotPdf,
    PdfError.noSpace => l.pdfErrNoSpace,
    PdfError.tooLarge => l.pdfErrTooLarge,
    PdfError.notLocked => l.pdfErrNotLocked,
  };
}

/// What a job's sheet says: "Merging… page 14 of 37".
typedef ProgressLabel = String Function(BuildContext context, int done, int total);

/// The outcome of [runPdfJob]: the value, or why not (cancelled included).
typedef JobOutcome<T> = ({T? value, PdfError? error});

/// Update 2, U2-03: waits for [job]; past ~300 ms a sheet shows its
/// progress with Cancel. Back asks "Stop and discard?". Cancel stops at the
/// next page; the engine deletes the half-written file. Errors are shown
/// as a snack here, so callers only act on a value.
Future<JobOutcome<T>> runPdfJob<T>(
  BuildContext context,
  PdfJob<T> job, {
  required ProgressLabel label,
  bool showError = true,
}) =>
    runPdfTask<T>(context, job.result, label: label, progress: job.progress, cancel: job.cancel, showError: showError);

/// [runPdfJob] for any future (a chain of jobs, a scan's PDF…): [progress]
/// and [cancel] when it has them.
Future<JobOutcome<T>> runPdfTask<T>(
  BuildContext context,
  Future<T> work, {
  required ProgressLabel label,
  Stream<PdfProgress>? progress,
  Future<void> Function()? cancel,
  bool showError = true,
}) async {
  final state = _JobState(progress);
  var sheetOpen = false;
  var finished = false;
  final nav = Navigator.of(context, rootNavigator: true);
  final timer = Timer(const Duration(milliseconds: 300), () {
    if (finished || !context.mounted) return;
    sheetOpen = true;
    unawaited(
      showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isDismissible: false,
        enableDrag: false,
        builder: (_) => _JobSheet(state: state, label: label, cancel: cancel),
      ).whenComplete(() => sheetOpen = false),
    );
  });
  try {
    final value = await work;
    return (value: value, error: null);
  } on PdfException catch (e) {
    if (showError && e.error != PdfError.cancelled && context.mounted) {
      context.showSnack(pdfErrorMessage(context, e.error), error: true);
    }
    return (value: null, error: e.error);
  } finally {
    finished = true;
    timer.cancel();
    state.dispose();
    if (sheetOpen && nav.mounted) nav.pop();
  }
}

class _JobState extends ChangeNotifier {
  _JobState(Stream<PdfProgress>? progress) {
    _sub = progress?.listen((p) {
      done = p.done;
      total = p.total;
      notifyListeners();
    });
  }

  StreamSubscription<PdfProgress>? _sub;
  int done = 0;
  int total = 0;
  bool stopping = false;

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }
}

class _JobSheet extends StatelessWidget {
  const _JobSheet({required this.state, required this.label, this.cancel});

  final _JobState state;
  final ProgressLabel label;
  final Future<void> Function()? cancel;

  Future<void> _stop(BuildContext context) async {
    if (state.stopping || cancel == null) return;
    state.stopping = true;
    await cancel!();
  }

  Future<void> _back(BuildContext context) async {
    if (cancel == null) return;
    final l = context.l10n;
    final stop = await AppDialog.confirm(
      context,
      title: l.pdfStopTitle,
      body: l.pdfStopBody,
      confirmLabel: l.pdfStop,
      cancelLabel: l.pdfKeepGoing,
      destructive: true,
    );
    if (stop && context.mounted) await _stop(context);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_back(context));
      },
      child: AppBottomSheet(
        child: ListenableBuilder(
          listenable: state,
          builder: (context, _) {
            final known = state.total > 0;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  known ? label(context, state.done.clamp(1, state.total), state.total) : l.pdfProgressWorking,
                  style: context.text.titleMedium,
                ),
                const SizedBox(height: Space.x4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(Radii.pill),
                  child: LinearProgressIndicator(
                    minHeight: 6,
                    value: known ? state.done / state.total : null,
                    backgroundColor: context.colors.surface2,
                    color: context.colors.accent,
                  ),
                ),
                if (cancel != null) ...[
                  const SizedBox(height: Space.x5),
                  SecondaryButton(
                    label: l.commonCancel,
                    loading: state.stopping,
                    onPressed: state.stopping ? null : () => _stop(context),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
