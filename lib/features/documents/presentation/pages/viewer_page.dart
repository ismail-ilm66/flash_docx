import 'dart:async';
import 'dart:io';
import 'dart:ui' show ImageFilter;

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/utils/date_format.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/watch_documents.dart';
import 'package:flash_dox/features/documents/presentation/cubit/viewer_cubit.dart';
import 'package:flash_dox/features/documents/presentation/widgets/document_menu.dart';
import 'package:flash_dox/features/documents/presentation/widgets/suggestion_banner.dart';
import 'package:flash_dox/features/editor/data/services/edge_models_service.dart';
import 'package:flash_dox/features/editor/presentation/editor_args.dart';
import 'package:flash_dox/features/editor/presentation/widgets/page_strip.dart';
import 'package:flash_dox/features/export/presentation/email_share.dart';
import 'package:flash_dox/features/export/presentation/share_sheet.dart';
import 'package:flash_dox/features/export/presentation/whatsapp_share.dart';
import 'package:flash_dox/features/feedback/send_feedback.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_viewer_page.dart';
import 'package:flash_dox/features/photo/domain/photo_frame.dart';
import 'package:flash_dox/features/photo/presentation/photo_crop_page.dart';
import 'package:flash_dox/features/scanner/presentation/add_pages.dart';
import 'package:flash_dox/features/scanner/presentation/pages/camera_page.dart';
import 'package:flash_dox/features/signature/presentation/pages/sign_document_page.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flash_dox/shared/widgets/zoomable_pages.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

class ViewerPage extends StatelessWidget {
  const ViewerPage({required this.documentId, super.key, this.initialPageId, this.checkNotice = false});

  final String documentId;

  /// v1.4 B2-2: the page to open on (Flash Magic: the first page to check),
  /// and whether to say "Page n may need a quick look · tap Edit".
  final String? initialPageId;
  final bool checkNotice;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => getIt<ViewerCubit>(param1: documentId),
      child: ReviewPromptSpot(child: _ViewerView(initialPageId: initialPageId, checkNotice: checkNotice)),
    );
  }
}

class _ViewerView extends StatefulWidget {
  const _ViewerView({this.initialPageId, this.checkNotice = false});

  final String? initialPageId;
  final bool checkNotice;

  @override
  State<_ViewerView> createState() => _ViewerViewState();
}

class _ViewerViewState extends State<_ViewerView> {
  final _pageCtrl = PageController();

  /// v1.4 B2-2: a page to show once it is in the list (the first page to
  /// check, or the first page "+" added), and the notice over it until the
  /// next swipe or Edit.
  late String? _openId = widget.initialPageId;
  late bool _notice = widget.checkNotice;

  void _openWhenListed(ViewerState s) {
    final id = _openId;
    if (id == null) return;
    final i = s.pages.indexWhere((p) => p.id == id);
    if (i < 0) return;
    _openId = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<ViewerCubit>().select(i);
      if (!_pageCtrl.hasClients) return;
      // Not a swipe: the notice stays.
      _opening = true;
      _pageCtrl.jumpToPage(i);
      WidgetsBinding.instance.addPostFrameCallback((_) => _opening = false);
    });
  }

  bool _opening = false;

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  /// Decode width for page images: the screen, in pixels (round 10, P0-3).
  int _decodeWidth(BuildContext context) =>
      (MediaQuery.sizeOf(context).width * MediaQuery.devicePixelRatioOf(context)).round();

  /// The pages either side of [i] are decoded ahead, so a swipe shows them
  /// at once.
  void _precacheAround(BuildContext context, ViewerState s, int i) {
    final w = _decodeWidth(context);
    for (final j in [i - 1, i + 1]) {
      if (j < 0 || j >= s.pages.length) continue;
      final img = s.imageFor(s.pages[j]);
      if (img == null || img.blurred) continue;
      precacheImage(ResizeImage(FileImage(File(img.path)), width: w), context).ignore();
    }
  }

  void _jump(int i) {
    if (!_pageCtrl.hasClients) return;
    _pageCtrl.animateToPage(
      i,
      duration: Motion.normal,
      curve: Curves.easeOutCubic,
    );
  }

  Future<void> _menu(BuildContext context, ViewerState s) async {
    final l = context.l10n;
    final cubit = context.read<ViewerCubit>();
    final doc = s.document!;
    final action = await AppBottomSheet.show<_ViewerAction>(
      context,
      builder: (ctx) => AppBottomSheet(
        title: doc.title,
        child: Column(
          children: [
            SheetAction(
              label: l.viewerRename,
              leading: const AppIcon(AppIcons.rename),
              onTap: () => Navigator.of(ctx).pop(_ViewerAction.rename),
            ),
            SheetAction(
              label: l.menuMoveToFolder,
              leading: const AppIcon(AppIcons.files),
              onTap: () => Navigator.of(ctx).pop(_ViewerAction.moveToFolder),
            ),
            if (doc.mode.supportsPrintLayout)
              SheetAction(
                label: l.viewerSign,
                leading: const AppIcon(AppIcons.signature),
                onTap: () => Navigator.of(ctx).pop(_ViewerAction.sign),
              ),
            if (doc.pages.length > 1)
              SheetAction(
                label: l.viewerDeletePage,
                leading: const AppIcon(AppIcons.delete),
                onTap: () => Navigator.of(ctx).pop(_ViewerAction.deletePage),
              ),
            if (s.current != null)
              SheetAction(
                label: l.reportPageProblem,
                leading: const AppIcon(AppIcons.feedback),
                onTap: () => Navigator.of(ctx).pop(_ViewerAction.report),
              ),
            SheetAction(
              label: l.viewerDelete,
              leading: const AppIcon(AppIcons.delete),
              destructive: true,
              onTap: () => Navigator.of(ctx).pop(_ViewerAction.delete),
            ),
          ],
        ),
      ),
    );
    if (action == null || !context.mounted) return;
    switch (action) {
      case _ViewerAction.rename:
        await renameDocumentFlow(context, doc, cubit.rename);
      case _ViewerAction.moveToFolder:
        await moveToFolderFlow(context, doc, cubit.moveTo);
      case _ViewerAction.sign:
        await openSignFlow(context, doc.id, pageId: s.current?.id);
      case _ViewerAction.report:
        await sendFeedback(context, page: s.current, mode: doc.mode);
      case _ViewerAction.deletePage:
        final ok = await AppDialog.confirm(
          context,
          title: l.deletePageTitle,
          body: l.deletePageBody,
          confirmLabel: l.commonDelete,
          destructive: true,
        );
        if (ok) await cubit.deleteCurrentPage();
      case _ViewerAction.delete:
        final done = await deleteDocumentFlow(context, doc, cubit.delete);
        if (done && context.mounted) context.pop();
    }
  }

  /// Round 11, P0-13: the selected pages to another document of the same
  /// kind, or a new one.
  Future<void> _moveSelected(BuildContext context, ScanDocument doc) async {
    final l = context.l10n;
    final cubit = context.read<ViewerCubit>();
    final count = cubit.state.selectedPages?.length ?? 0;
    final others = [
      for (final d in await getIt<WatchDocuments>()().first)
        if (d.id != doc.id && d.mode == doc.mode) d,
    ];
    if (!context.mounted) return;
    const newDoc = '';
    final target = await AppBottomSheet.show<String>(
      context,
      builder: (ctx) => AppBottomSheet(
        title: l.viewerMovePagesTo,
        child: Column(
          children: [
            SheetAction(
              label: l.viewerMoveNewDocument,
              leading: const AppIcon(AppIcons.addPage),
              onTap: () => Navigator.of(ctx).pop(newDoc),
            ),
            for (final d in others)
              SheetAction(
                label: d.title,
                leading: const AppIcon(AppIcons.files),
                onTap: () => Navigator.of(ctx).pop(d.id),
              ),
          ],
        ),
      ),
    );
    if (target == null || !context.mounted) return;
    final err = await cubit.moveSelectedPages(toDocumentId: target == newDoc ? null : target);
    if (!context.mounted) return;
    context.showSnack(err == null ? l.viewerPagesMoved(count) : l.errorGeneric, error: err != null);
  }

  /// Round 11b, J1: the trash icon. "Page 3 deleted · Undo" (5 s); the
  /// only page asks to delete the whole document first.
  Future<void> _deleteCurrent(BuildContext context) async {
    final l = context.l10n;
    final cubit = context.read<ViewerCubit>();
    final s = cubit.state;
    if (s.pages.length == 1) {
      final ok = await AppDialog.confirm(
        context,
        title: l.viewerDeleteWholeTitle,
        body: '',
        confirmLabel: l.commonDelete,
        destructive: true,
      );
      if (!ok || !context.mounted) return;
      await cubit.delete();
      if (context.mounted && context.canPop()) context.pop();
      return;
    }
    final number = s.index + 1;
    final id = cubit.hideCurrentPage();
    if (id == null) return;
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    final reason = await messenger
        .showSnackBar(
          SnackBar(
            content: Text(l.viewerPageDeleted(number)),
            duration: const Duration(seconds: 5),
            persist: false,
            behavior: SnackBarBehavior.floating,
            action: SnackBarAction(label: l.commonUndo, textColor: context.colors.accent, onPressed: () {}),
          ),
        )
        .closed;
    if (reason == SnackBarClosedReason.action) {
      cubit.undoHidePage(id);
    } else {
      await cubit.commitHiddenPage(id);
    }
  }

  Future<void> _deleteSelected(BuildContext context) async {
    final l = context.l10n;
    final cubit = context.read<ViewerCubit>();
    final n = cubit.state.selectedPages?.length ?? 0;
    final ok = await AppDialog.confirm(
      context,
      title: l.viewerDeletePagesTitle(n),
      body: l.viewerDeletePagesBody,
      confirmLabel: l.commonDelete,
      destructive: true,
    );
    if (!ok) return;
    final err = await cubit.deleteSelectedPages();
    if (err != null && context.mounted) context.showSnack(failureMessage(context, err), error: true);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    return BlocConsumer<ViewerCubit, ViewerState>(
      listenWhen: (a, b) => a.deleted != b.deleted,
      listener: (context, s) {
        if (s.deleted && context.canPop()) context.pop();
      },
      builder: (context, s) {
        final cubit = context.read<ViewerCubit>();
        final doc = s.document;
        if (s.loading) {
          return const AppScaffold(
            topBar: AppTopBar(),
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (doc == null) {
          return AppScaffold(
            topBar: const AppTopBar(),
            body: ErrorView(failure: s.failure),
          );
        }
        // Update 2, U2-07: a PDF file opens in the PDF viewer.
        if (doc.isPdfFile) return PdfViewerPage(key: ValueKey(doc.id), args: PdfViewerArgs(input: PdfInput.saved(doc)));
        final pages = s.pages;
        final cur = s.current;
        final multi = pages.length > 1;
        final photo = doc.mode == ScanMode.photo;
        _openWhenListed(s);
        // A passport photo is re-framed on its own crop screen.
        void edit() {
          if (_notice) setState(() => _notice = false);
          if (photo) {
            unawaited(context.push(Routes.photoCrop, extra: PhotoCropArgs(photoPath: cur!.originalPath, page: cur)));
            return;
          }
          unawaited(
            context.push(
              Routes.adjust,
              extra: EditorArgs(
                pages: pages,
                mode: doc.mode,
                documentId: doc.id,
                initialIndex: s.index,
                // v1.4 B2-2: Adjust edges → Next → back here, on this page.
                magic: doc.magic,
              ),
            ),
          );
        }

        Future<void> addPages() async {
          // v1.4 B2-2: "+" on a Magic document: the camera with Flash Magic
          // still on; the new pages go through the magic screen into this
          // document, and the viewer opens on the first of them.
          if (doc.magic && getIt<EdgeModelsService>().magicAvailable) {
            final first = await context.push<String>(
              Routes.camera,
              extra: CameraArgs(mode: doc.mode, addToDocumentId: doc.id, magic: true),
            );
            if (first != null && first.isNotEmpty && mounted) setState(() => _openId = first);
            return;
          }
          // Round 10, P1-8: "+ Add" on a passport photo puts another
          // person's photo on the same sheet.
          if (photo) {
            final e = pages.firstOrNull?.edits;
            return startPassportPhoto(
              context,
              addToDocumentId: doc.id,
              size: e?.photoWidthMm != null && e?.photoHeightMm != null ? PhotoSize(e!.photoWidthMm!, e.photoHeightMm!) : null,
            );
          }
          // Round 11, P0-11: new pages go through Adjust edges and Enhance
          // like a new scan (only they), starting with the document's
          // filter; Done comes back here on the first new page.
          final insertAfter = ValueNotifier(false);
          final openPage = s.current?.id;
          final added = await collectNewPages(context, mode: doc.mode, insertAfter: pages.length > 1 ? insertAfter : null);
          if (added == null || added.isEmpty || !context.mounted) return;
          final filter = ViewerCubit.documentFilter(pages);
          final saved = await context.push<bool>(
            Routes.adjust,
            extra: EditorArgs(
              pages: [
                for (final pg in added) filter == null ? pg : pg.withEdits(pg.edits.copyWith(filter: filter)),
              ],
              mode: doc.mode,
              documentId: doc.id,
              addingPages: true,
            ),
          );
          if (saved != true || !context.mounted) return;
          await cubit.placeNewPages([for (final pg in added) pg.id], after: insertAfter.value ? openPage : null);
        }

        final selecting = s.selectingPages;
        // Back leaves page selection first (round 11 standing rule).
        return PopScope(
          canPop: !selecting,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) cubit.clearPageSelection();
          },
          child: AppScaffold(
          topBar: selecting
              ? AppTopBar(
                  leading: TopBarLeading.close,
                  onLeading: cubit.clearPageSelection,
                  title: l.homeSelectedCount(s.selectedPages!.length),
                )
              : AppTopBar(
            centerTitle: false,
            titleWidget: _TitleButton(
              title: doc.title,
              // v1.4 B2-2: "✦ Flash Magic · 10 pages" until it's edited.
              magic: doc.magic,
              subtitle: doc.magic
                  ? l.magicSubtitle(pages.length)
                  : '${l.pagesCount(pages.length)} · ${_stamp(context, doc.updatedAt)}',
              onTap: () => renameDocumentFlow(context, doc, cubit.rename),
            ),
            actions: [
              // Round 11b, J1: delete the current page in one tap.
              if (pages.isNotEmpty)
                IconButton(
                  tooltip: l.viewerDeletePage,
                  onPressed: () => _deleteCurrent(context),
                  icon: AppIcon(AppIcons.delete, size: 20, color: c.text),
                ),
              IconButton(
                tooltip: l.commonMore,
                onPressed: () => _menu(context, s),
                icon: AppIcon(AppIcons.more, size: 20, color: c.text),
              ),
            ],
          ),
          body: Column(
            children: [
              Expanded(
                child: ColoredBox(
                  color: c.stage,
                  child: pages.isEmpty
                      ? EmptyState(title: l.homeEmptyTitle)
                      : _WithSuggestion(
                          document: doc,
                          onApply: cubit.applySuggestion,
                          onDismiss: cubit.dismissSuggestion,
                          child: Column(
                            children: [
                              // v1.4 B2-2: over the page Flash Magic wasn't
                              // sure about, until the next swipe or Edit.
                              if (_notice && cur != null && cur.needsCheck)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(Space.x4, Space.x3, Space.x4, 0),
                                  child: CheckNotice(text: l.magicCheckNotice(s.index + 1)),
                                ),
                              Expanded(
                                // P0-5: pinch / double-tap zoom that never fights
                                // the page swipe; zoomed content clips only at
                                // the edge of this area.
                                child: ZoomablePages(
                                  controller: _pageCtrl,
                                  itemCount: pages.length,
                                  onPageChanged: (i) {
                                    if (_notice && !_opening) setState(() => _notice = false);
                                    cubit.select(i);
                                    _precacheAround(context, s, i);
                                  },
                                  itemBuilder: (context, i) {
                                    final img = s.imageFor(pages[i]);
                                    if (i == s.index) _precacheAround(context, s, i);
                                    // Round 11c, section 0: Enhance Done → a
                                    // filtered page on screen.
                                    if (i == s.index && img != null && !img.blurred) PerfLog.end('viewer_open', page: i + 1);
                                    return Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        Space.x10,
                                        Space.x6,
                                        Space.x10,
                                        Space.x3,
                                      ),
                                      child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                      Center(
                                        child: DecoratedBox(
                                          decoration: BoxDecoration(
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            border: Border.all(color: c.border),
                                            boxShadow: const [
                                              BoxShadow(
                                                color: Color(0x40000000),
                                                blurRadius: 24,
                                                offset: Offset(0, 6),
                                              ),
                                            ],
                                          ),
                                          child: ClipRRect(
                                            borderRadius: BorderRadius.circular(
                                              4,
                                            ),
                                            child: img == null
                                                // Made in the background;
                                                // a blank page meanwhile.
                                                ? const SizedBox(
                                                    width: 240,
                                                    height: 340,
                                                    child: PageImage(path: null, border: false, radius: 0),
                                                  )
                                                : img.blurred
                                                // The thumbnail, stretched
                                                // and softened, until the
                                                // display image is saved.
                                                ? ImageFiltered(
                                                    imageFilter: ImageFilter.blur(sigmaX: 3, sigmaY: 3),
                                                    child: Image.file(
                                                      File(img.path),
                                                      gaplessPlayback: true,
                                                      width: 1000,
                                                      height: 1000,
                                                      fit: BoxFit.contain,
                                                    ),
                                                  )
                                                // Round 11c (A8): no key, so the
                                                // full page replaces the preview
                                                // without a blank frame.
                                                : Image.file(
                                                    File(img.path),
                                                    gaplessPlayback: true,
                                                    fit: BoxFit.contain,
                                                    cacheWidth: _decodeWidth(context),
                                                  ),
                                          ),
                                        ),
                                      ),
                                      // R2-01: the page's crop stands in
                                      // while its lost images are made.
                                      if (s.preparing(pages[i])) Positioned(top: Space.x3, child: PreparingChip(label: l.pagePreparing)),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                              // P1-6: a small chip under the page, not a bar.
                              Padding(
                                padding: const EdgeInsets.only(
                                  bottom: Space.x4,
                                ),
                                child: Container(
                                  height: 26,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: Space.x3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.chip,
                                    borderRadius: Radii.pillR,
                                  ),
                                  child: Center(
                                    widthFactor: 1,
                                    child: Text(
                                      l.viewerCounter(
                                        s.index + 1,
                                        pages.length,
                                      ),
                                      style: context.text.labelMedium?.copyWith(
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: Space.x3, bottom: Space.x1),
                child: Row(
                  children: [
                    Expanded(
                      child: PageStrip(
                        pages: pages,
                        index: s.index,
                        onSelect: selecting ? (i) => cubit.togglePage(pages[i].id) : _jump,
                        onReorder: multi ? cubit.reorder : null,
                        // Round 11, P0-13: hold a page to select pages.
                        onHold: (i) => cubit.startPageSelection(pages[i].id),
                        checkedOf: selecting ? (p) => s.selectedPages!.contains(p.id) : null,
                        dotOf: (p) => p.needsCheck,
                        busyOf: doc.magic ? (p) => p.thumbPath == null || s.preparing(p) : null,
                        pathOf: (p) => p.listImagePath ?? s.quick[p.id],
                        cacheKeyOf: (p) => p.thumbPath,
                        // Round 11b (G1, H2): only documents add pages.
                        trailing: selecting || doc.mode != ScanMode.document ? null : AddPageTile(onTap: addPages),
                      ),
                    ),
                    if (multi && !selecting)
                      Padding(
                        padding: const EdgeInsets.only(
                          right: Space.x4,
                          bottom: 12,
                        ),
                        child: Text(
                          l.viewerHoldToReorder,
                          style: context.text.labelSmall?.copyWith(
                            color: c.muted,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (selecting)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: SelectionActionBar(
                    actions: [
                      SelectionAction(
                        AppIcons.share,
                        l.viewerShare,
                        () => showShareSheet(context, doc, pageIds: {...s.selectedPages!}),
                      ),
                      SelectionAction(AppIcons.delete, l.commonDelete, () => _deleteSelected(context), danger: true),
                      SelectionAction(AppIcons.files, l.viewerMove, () => _moveSelected(context, doc)),
                    ],
                  ),
                )
              else
              Container(
                margin: const EdgeInsets.only(top: 10),
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: c.border)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      Space.x4,
                      14,
                      Space.x4,
                      18,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 10,
                          child: ToolbarAction(
                            icon: AppIcons.edit,
                            label: l.viewerEdit,
                            iconSize: 22,
                            onPressed: cur == null ? null : edit,
                          ),
                        ),
                        // Round 11b (G4, H2): ID cards, passports and passport
                        // photos: Edit · Print · Share.
                        if (doc.mode == ScanMode.document)
                          Expanded(
                            flex: 10,
                            child: ToolbarAction(
                              icon: AppIcons.text,
                              label: l.viewerText,
                              iconSize: 22,
                              onPressed: cur == null
                                  ? null
                                  : () => context.push(
                                      '${Routes.text(doc.id)}?page=${cur.id}',
                                    ),
                            ),
                          ),
                        if (doc.mode.supportsPrintLayout || photo)
                          Expanded(
                            flex: 10,
                            child: ToolbarAction(
                              icon: AppIcons.print,
                              label: l.viewerPrint,
                              iconSize: 22,
                              onPressed: () => context.push(
                                photo
                                    ? Routes.photoSheet(doc.id)
                                    : Routes.print(doc.id),
                              ),
                            ),
                          )
                        else
                          // Feature 4; ID docs have Sign in ⋮ instead.
                          Expanded(
                            flex: 10,
                            child: ToolbarAction(
                              icon: AppIcons.signature,
                              label: l.viewerSign,
                              iconSize: 22,
                              onPressed: cur == null
                                  ? null
                                  : () => openSignFlow(
                                      context,
                                      doc.id,
                                      pageId: cur.id,
                                    ),
                            ),
                          ),
                      ],
                    ),
                    // Update 2, U2-19 / V14-G: Email + WhatsApp + Share,
                    // equal pills under the tools.
                    const SizedBox(height: 12),
                    FutureBuilder<({bool whatsApp, bool email})>(
                      future: quickShareApps(),
                      builder: (context, apps) => SharePills(
                        whatsApp: apps.data?.whatsApp ?? false,
                        email: apps.data?.email ?? false,
                        onEmail: pages.isEmpty ? null : () => unawaited(shareToEmail(context, doc)),
                        onWhatsApp: pages.isEmpty ? null : () => unawaited(shareToWhatsApp(context, doc)),
                        onShare: pages.isEmpty ? null : () => showShareSheet(context, doc),
                      ),
                    ),
                      ],
                    ),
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

/// "Today, 10:42" / "Yesterday, 10:42" / "Oct 3, 10:42".
String _stamp(BuildContext context, DateTime d) {
  final l = context.l10n;
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final time = DateFormat.Hm().format(d);
  if (day == today) return l.dateTodayAt(time);
  if (day == today.subtract(const Duration(days: 1))) {
    return l.dateYesterdayAt(time);
  }
  return '${DateFmt.relative(d)}, $time';
}

/// Title + subtitle with a pencil: tap to rename.
class _TitleButton extends StatelessWidget {
  const _TitleButton({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.magic = false,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;

  /// v1.4 B2-2: a small sparkle before the subtitle.
  final bool magic;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: '${context.l10n.renameTitle}: $title',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: Radii.smR,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Sizes.tap),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.x1),
            child: Row(
              children: [
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FitText(
                        title,
                        maxLines: 1,
                        textAlign: TextAlign.start,
                        style: context.text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 1),
                      // Never cut (standing rule): shrinks to fit.
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (magic) ...[
                              AppIcon(AppIcons.sparkle, size: 12, color: c.accent),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              subtitle,
                              maxLines: 1,
                              style: context.text.bodySmall?.copyWith(color: c.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: Space.x2),
                AppIcon(AppIcons.rename, size: 16, color: c.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The page area with the smart-name banner over its top edge (feature 3).
class _WithSuggestion extends StatelessWidget {
  const _WithSuggestion({
    required this.document,
    required this.onApply,
    required this.onDismiss,
    required this.child,
  });

  final ScanDocument document;
  final Future<Object?> Function() onApply;
  final Future<Object?> Function() onDismiss;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final s = document.suggestion;
    final show = s != null && !s.dismissed;
    return Stack(
      children: [
        Positioned.fill(child: child),
        Positioned(
          left: Space.x3,
          right: Space.x3,
          top: Space.x3,
          child: AnimatedSwitcher(
            duration: Motion.normal,
            child: !show
                ? const SizedBox.shrink()
                : SuggestionBanner(
                    key: ValueKey(s.title),
                    suggestion: s,
                    onApply: () async {
                      final err = await onApply();
                      if (err != null && context.mounted) {
                        context.showSnack(
                          context.l10n.errorGeneric,
                          error: true,
                        );
                      }
                    },
                    onDismiss: onDismiss,
                  ),
          ),
        ),
      ],
    );
  }
}

enum _ViewerAction { rename, moveToFolder, sign, deletePage, report, delete }
