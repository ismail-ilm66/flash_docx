import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/editor/presentation/adjust_next_report.dart';
import 'package:flash_dox/features/editor/presentation/bloc/page_editor_bloc.dart';
import 'package:flash_dox/features/editor/presentation/editor_args.dart';
import 'package:flash_dox/features/editor/presentation/widgets/page_strip.dart';
import 'package:flash_dox/features/editor/presentation/widgets/quad_editor.dart';
import 'package:flash_dox/features/scanner/domain/capture_orientation_log.dart';
import 'package:flash_dox/features/scanner/presentation/add_pages.dart';
import 'package:flash_dox/features/scanner/presentation/pages/camera_page.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class AdjustEdgesPage extends StatelessWidget {
  const AdjustEdgesPage({required this.args, super.key});

  final EditorArgs args;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) =>
          getIt<PageEditorBloc>(param1: args)..add(EditorStarted(args)),
      child: const _AdjustView(),
    );
  }
}

class _AdjustView extends StatelessWidget {
  const _AdjustView();

  /// P0-3: retake opens the camera in the scan's mode with the page's side
  /// (ID front / back frame and label); the new photo replaces the page in
  /// place.
  Future<void> _retake(BuildContext context) async {
    final bloc = context.read<PageEditorBloc>();
    final page = bloc.state.current;
    final shot = await context.push<RetakeShot>(
      Routes.camera,
      extra: CameraArgs(
        retake: true,
        mode: bloc.state.args.mode,
        retakeSide: page?.side,
      ),
    );
    if (shot != null && context.mounted) {
      bloc.add(
        EditorPageRetaken(shot.path, guide: shot.guide, capture: shot.capture),
      );
    }
  }

  Future<void> _deletePage(BuildContext context, PageEditorState s) async {
    final l = context.l10n;
    final ok = await AppDialog.confirm(
      context,
      title: l.deletePageTitle,
      body: l.deletePageBody,
      confirmLabel: l.commonDelete,
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final bloc = context.read<PageEditorBloc>();
    bloc.add(const EditorPageDeleted());
    if (s.pages.length <= 1 && s.pendingPages == 0) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return BlocConsumer<PageEditorBloc, PageEditorState>(
      // v1.4 B2-2: a Flash Magic document's Next saves here; back to the
      // viewer on the page Edit was opened on.
      listenWhen: (a, b) => b.args.magic && a.status != b.status,
      listener: (context, s) {
        if (s.status == EditorStatus.saved) context.pop();
        if (s.status == EditorStatus.failed && s.failure != null) context.showSnack(failureMessage(context, s.failure), error: true);
      },
      builder: (context, s) {
        final bloc = context.read<PageEditorBloc>();
        final page = s.current;
        final base = s.basePreview;
        // Round 11n, P0-51: a photo still being prepared is shown at once
        // ("Finding edges…"); its corners come when detection ends.
        final waitingPhoto = page == null ? s.args.pendingPhotos[s.args.pending.firstOrNull?.order] : null;
        // Round 11c, section 0: Done → page 1 on screen (round 11n: or its
        // photo while it is being prepared); then with its corners.
        if ((page != null && base != null) || waitingPhoto != null) {
          PerfLog.end('adjust_open', page: s.index + 1, output: waitingPhoto != null ? 'photo, finding edges' : '${s.pages.length} ready, ${s.pendingPages} coming');
        }
        if (page != null && base != null) PerfLog.end('adjust_corners', page: s.index + 1);
        // Round 11b, P0-18: pages still being prepared count too.
        final total = s.pages.length + s.pendingPages;
        final multi = total > 1;
        // P1-8: "+ Add page" on every scan and every edit, in every mode, so
        // the strip is always shown.
        const showStrip = true;
        // P1-3: candidates are computed once per page, on demand.
        final magnetic = getIt<PrefsService>().magneticEdges;
        if (magnetic &&
            page != null &&
            base != null &&
            !s.snaps.containsKey(page.id)) {
          bloc.add(const EditorSnapsRequested());
        }
        final notFound = page != null && !page.edgesDetected;
        return DiscardScanGuard(
          guard: bloc.guardBack,
          pageCount: total,
          onDiscard: () {
            bloc.discardScan();
            context.pop();
          },
          child: AppScaffold(
            topBar: AppTopBar(
              title: l.adjustTitle,
              subtitle: notFound
                  ? l.adjustEdgesNotFound
                  : multi && page != null
                  ? l.pageOfTotal(s.index + 1, total)
                  : l.adjustHint,
              actions: [
                TopBarTextAction(
                  label: l.adjustNext,
                  // Round 11j follow-up: Next works as soon as this page is
                  // there; pages still being prepared (imports) join Enhance
                  // as they're ready, and Done waits for them.
                  onPressed: page == null || s.status == EditorStatus.saving
                      ? null
                      : () {
                          // R2-16 §4.3: a broken crop is never passed on
                          // silently.
                          final bad = bloc.firstBadCrop();
                          if (bad != null) {
                            bloc.add(EditorPageSelected(bad));
                            context.showSnack(l.adjustCheckCorners(bad + 1));
                            return;
                          }
                          reportAdjustNext(bloc);
                          // v1.4 B2-2: a Flash Magic document skips
                          // Enhance: saved, back to the viewer.
                          if (s.args.magic) {
                            bloc.add(const EditorSaveRequested());
                            return;
                          }
                          bloc.prepareEnhance();
                          PerfLog.begin('enhance_open');
                          PerfLog.begin('enhance_ready');
                          context.push(Routes.enhance, extra: bloc);
                        },
                ),
              ],
            ),
            body: Column(
              children: [
                Expanded(
                  child: ColoredBox(
                    color: Colors.black,
                    child: Stack(
                      children: [
                        Positioned.fill(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              Space.x6,
                              Space.x6,
                              Space.x6,
                              Space.x6,
                            ),
                            child: page == null || base == null
                                ? (s.status == EditorStatus.failed
                                      ? ErrorView(failure: s.failure)
                                      : waitingPhoto != null
                                      ? _FindingEdges(photo: waitingPhoto)
                                      : const Center(
                                          child: CircularProgressIndicator(),
                                        ))
                                : RotatedBox(
                                    quarterTurns: page.edits.normalizedTurns,
                                    child: QuadEditor(
                                      key: ValueKey(page.id),
                                      imagePath: base,
                                      quad: page.edits.crop ?? Quad.full(),
                                      onCornerMoved: (i, p) =>
                                          bloc.add(EditorCornerMoved(i, p)),
                                      onCropChanged: (q) =>
                                          bloc.add(EditorCropChanged(q)),
                                      onDragEnd: () => bloc.add(
                                        const EditorCornerDragEnded(),
                                      ),
                                      magnetic: magnetic,
                                      snaps: s.snaps[page.id],
                                    ),
                                  ),
                          ),
                        ),
                        // Round 7, P0-4: a blurry page, once, for 4 s; never
                        // a dialog.
                        if (s.currentBlurry)
                          Positioned(
                            left: Space.x3,
                            right: Space.x3,
                            top: Space.x3,
                            child: NoticeBanner(
                              text: l.adjustBlurry,
                              icon: AppIcons.warning,
                              actions: [(l.cameraRetake, () => _retake(context))],
                            ),
                          ),
                        // P0-1: how the photo was turned. Round 8, P2: debug
                        // builds only, never in a build testers get.
                        if (kDebugMode && page != null && CaptureOrientationLog.lineFor(page.id) != null)
                          Positioned(
                            left: Space.x2,
                            right: Space.x2,
                            bottom: 2,
                            child: IgnorePointer(
                              child: Text(
                                CaptureOrientationLog.lineFor(page.id)!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(color: Color(0xB3FFFFFF), fontSize: 10, height: 1.2),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (showStrip)
                  Padding(
                    padding: const EdgeInsets.only(top: Space.x3),
                    child: PageStrip(
                      pages: s.pages,
                      index: s.index,
                      onSelect: (i) => bloc.add(EditorPageSelected(i)),
                      // Crop-only previews, never the uncropped photo (P0-3).
                      pathOf: (p) => s.quickPreviews[p.id],
                      // Round 11b, G1: an ID card is exactly front and
                      // back, a passport one page: only documents add pages.
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < s.pendingPages; i++)
                            const Padding(
                              padding: EdgeInsets.only(right: Space.x2),
                              child: _PendingTile(),
                            ),
                          if (s.args.mode == ScanMode.document)
                            AddPageTile(
                              onTap: () async {
                                final added = await collectNewPages(
                                  context,
                                  mode: s.args.mode,
                                );
                                if (added != null && added.isNotEmpty) {
                                  bloc.add(EditorPagesAdded(added));
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                  ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.x1,
                      Space.x1,
                      Space.x1,
                      18,
                    ),
                    child: _Toolbar(
                      onAuto: () => bloc.add(const EditorAutoEdgesRequested()),
                      onRotateLeft: () =>
                          bloc.add(const EditorRotated(clockwise: false)),
                      onRotateRight: () =>
                          bloc.add(const EditorRotated(clockwise: true)),
                      onRetake: () => _retake(context),
                      onDelete: () => _deletePage(context, s),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.onAuto,
    required this.onRotateLeft,
    required this.onRotateRight,
    required this.onRetake,
    required this.onDelete,
  });

  final VoidCallback onAuto;
  final VoidCallback onRotateLeft;
  final VoidCallback onRotateRight;
  final VoidCallback onRetake;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Row(
      children: [
        Expanded(
          child: ToolbarAction(
            icon: AppIcons.rotateLeft,
            label: l.adjustRotateLeft,
            onPressed: onRotateLeft,
          ),
        ),
        Expanded(
          child: ToolbarAction(
            icon: AppIcons.rotateRight,
            label: l.adjustRotateRight,
            onPressed: onRotateRight,
          ),
        ),
        Expanded(
          child: ToolbarAction(
            icon: AppIcons.autoEdges,
            label: l.adjustAuto,
            onPressed: onAuto,
            active: true,
          ),
        ),
        Expanded(
          child: ToolbarAction(
            icon: AppIcons.retake,
            label: l.adjustRetake,
            onPressed: onRetake,
          ),
        ),
        Expanded(
          child: ToolbarAction(
            icon: AppIcons.delete,
            label: l.adjustDeletePage,
            onPressed: onDelete,
            destructive: true,
          ),
        ),
      ],
    );
  }
}

/// A page still being prepared (round 11b, P0-18): a small ring where its
/// thumbnail will be.
class _PendingTile extends StatelessWidget {
  const _PendingTile();

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      width: 52,
      height: 68,
      decoration: BoxDecoration(
        color: c.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.border),
      ),
      alignment: Alignment.center,
      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: c.muted)),
    );
  }
}

/// Round 11n, P0-51: the photo just taken, while its page is prepared
/// (work copy and corners), with a small "Finding edges…" chip.
class _FindingEdges extends StatelessWidget {
  const _FindingEdges({required this.photo});

  final String photo;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Stack(
      fit: StackFit.expand,
      children: [
        LayoutBuilder(
          builder: (context, box) => Image.file(
            File(photo),
            fit: BoxFit.contain,
            gaplessPlayback: true,
            // Decoded at screen size by Flutter's image threads, never the
            // full 8 MP on the UI.
            cacheWidth: (box.maxWidth * MediaQuery.devicePixelRatioOf(context)).round(),
          ),
        ),
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: Space.x2),
            child: DecoratedBox(
              decoration: ShapeDecoration(color: Colors.black.withValues(alpha: 0.78), shape: const StadiumBorder()),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: MediaQuery.withClampedTextScaling(
                  maxScaleFactor: 1.3,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(width: 12, height: 12, child: CircularProgressIndicator(strokeWidth: 2, color: c.accent)),
                      const SizedBox(width: Space.x2),
                      Text(
                        context.l10n.adjustFindingEdges,
                        maxLines: 1,
                        style: context.text.labelMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
