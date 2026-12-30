import 'dart:async';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/deferred_open.dart';
import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/prefs_service.dart';
import 'package:flash_dox/core/services/share_in_service.dart';
import 'package:flash_dox/core/services/shortcut_service.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/presentation/cubit/home_cubit.dart';
import 'package:flash_dox/features/documents/presentation/tools/tool_target.dart';
import 'package:flash_dox/features/documents/presentation/widgets/document_menu.dart';
import 'package:flash_dox/features/documents/presentation/widgets/draft_card.dart';
import 'package:flash_dox/features/documents/presentation/widgets/folder_chips.dart';
import 'package:flash_dox/features/documents/presentation/widgets/pick_document_sheet.dart';
import 'package:flash_dox/features/documents/presentation/widgets/tools_row.dart';
import 'package:flash_dox/features/editor/data/services/edge_models_service.dart';
import 'package:flash_dox/features/editor/presentation/editor_args.dart';
import 'package:flash_dox/features/export/domain/usecases/export_document.dart';
import 'package:flash_dox/features/export/presentation/bloc/export_bloc.dart';
import 'package:flash_dox/features/export/presentation/share_sheet.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_navigation.dart';
import 'package:flash_dox/features/photo/presentation/photo_crop_page.dart';
import 'package:flash_dox/features/reduce/presentation/reduce_size_page.dart';
import 'package:flash_dox/features/scanner/data/draft_service.dart';
import 'package:flash_dox/features/scanner/data/import_pipeline.dart';
import 'package:flash_dox/features/scanner/data/import_service.dart';
import 'package:flash_dox/features/scanner/presentation/pages/camera_page.dart';
import 'package:flash_dox/shared/widgets/list_native_ads.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => getIt<HomeCubit>(),
      child: const ReviewPromptSpot(child: _HomeView()),
    );
  }
}

class _HomeView extends StatefulWidget {
  const _HomeView();

  @override
  State<_HomeView> createState() => _HomeViewState();
}

/// Home, round 11 redesign (artboards *HomeV11*, *HomeSelect*,
/// *HomeSearch*): a fixed header (logo · search · settings), then one
/// scrolling list (round 11e, P1-17: no greeting; the scan card 16 dp under
/// the header): the Scan a document card with ID Card ·
/// Passport · Import, Tools, folder pills and the documents. A floating
/// camera button sits bottom right; no bottom navigation.
class _HomeViewState extends State<_HomeView> with WidgetsBindingObserver {
  StreamSubscription<List<String>>? _shareSub;
  bool _importing = false;
  bool _searching = false;
  bool _scrolled = false;
  final _searchCtrl = TextEditingController();
  final _scroll = ScrollController();
  // Native ads between Recent rows (Remote Config `recent_ad_every`).
  final ListNativeAds _listAds = ListNativeAds();

  /// v1.4 R3, V14-K: the PDF just saved ([PdfLibrary.saved]), tinted for
  /// 2 s once Home is on screen; [_toLog] until its row is listed.
  String? _highlight;
  ({String id, DateTime at})? _toLog;
  Timer? _highlightTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    PdfLibrary.saved.addListener(_onPdfSaved);
    _listAds.addListener(_onListAds);
    final shareIn = getIt<ShareInService>();
    unawaited(_initialImages(shareIn));
    _shareSub = shareIn.shares.listen(_onSharedIn);
    // Update 2, U2-20: the "Import photos" launcher shortcut.
    ShortcutService.importRequests.addListener(_onImportShortcut);
    if (ShortcutService.importPending) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _onImportShortcut());
    }
    _scroll.addListener(() {
      final scrolled = _scroll.hasClients && _scroll.offset > 0;
      if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    PdfLibrary.saved.removeListener(_onPdfSaved);
    _highlightTimer?.cancel();
    ShortcutService.importRequests.removeListener(_onImportShortcut);
    LeaveAppGuard.interceptor = null;
    _shareSub?.cancel();
    _searchCtrl.dispose();
    _scroll.dispose();
    _listAds
      ..removeListener(_onListAds)
      ..dispose();
    super.dispose();
  }

  void _onListAds() {
    if (mounted) setState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // V14-K: a PDF saved by an "Open with" copy of the app (its own
    // database connection) shows when the user comes back.
    if (state == AppLifecycleState.resumed) context.read<HomeCubit>().refresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Home is on screen again (or opened after the save): show the saved PDF.
    if ((ModalRoute.of(context)?.isCurrent ?? true) && PdfLibrary.saved.value != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _showSaved();
      });
    }
  }

  /// V14-K: a PDF was saved (viewer or a tool): Home goes to All and
  /// search ends, so nothing filters it out.
  void _onPdfSaved() {
    final saved = PdfLibrary.saved.value;
    if (saved == null || !mounted) return;
    _toLog = saved;
    context.read<HomeCubit>().setFolder(null);
    if (_searching) _closeSearch();
    _logSaved(context.read<HomeCubit>().state);
    if (ModalRoute.of(context)?.isCurrent ?? false) _showSaved();
  }

  /// `[FD-PERF] step=pdf_save_home`: Save tapped → the row is in the list.
  void _logSaved(HomeState s) {
    final saved = _toLog;
    if (saved == null || !s.documents.any((d) => d.id == saved.id)) return;
    _toLog = null;
    PerfLog.tagged('PERF', {
      'step': 'pdf_save_home',
      'doc': PerfLog.shortId(saved.id),
      'in_list_ms': DateTime.now().difference(saved.at).inMilliseconds,
    });
  }

  /// The saved PDF at the top of Recent, tinted for 2 s.
  void _showSaved() {
    final saved = PdfLibrary.saved.value;
    if (saved == null) return;
    _toLog ??= saved;
    final cubit = context.read<HomeCubit>();
    if (cubit.state.folder != null) cubit.setFolder(null);
    _logSaved(cubit.state);
    if (_scroll.hasClients) unawaited(_scroll.animateTo(0, duration: Motion.slow, curve: Curves.easeOut));
    PdfLibrary.saved.value = null;
    _highlightTimer?.cancel();
    setState(() => _highlight = saved.id);
    _highlightTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _highlight = null);
    });
  }

  /// V14-K: pull to refresh subscribes to the list again.
  Future<void> _pullRefresh() async {
    final cubit = context.read<HomeCubit>();
    final next = cubit.stream.first;
    cubit.refresh();
    await next.timeout(const Duration(seconds: 3), onTimeout: () => cubit.state);
  }

  void _onImportShortcut() {
    if (!ShortcutService.importPending || !mounted) return;
    ShortcutService.importPending = false;
    unawaited(_importFrom(gallery: true));
  }

  Future<void> _initialImages(ShareInService service) async {
    final initial = await service.initialShare();
    final saved = await DeferredOpen.takeImages();
    if (mounted) await _onSharedIn([...saved, ...initial]);
  }

  Future<void> _onSharedIn(List<String> paths) async {
    if (paths.isEmpty) return;
    if (FirebaseServices.instance.updateRequired) {
      await DeferredOpen.storeImages(paths);
      await DeferredOpen.waitForAccess();
      if (!mounted) return;
      final pending = await DeferredOpen.takeImages();
      if (!mounted || pending.isEmpty) return;
      return _startImport(pending, copySource: false);
    }
    await _startImport(paths, copySource: false);
  }

  Future<void> _importFrom({required bool gallery, ToolTarget? tool}) async {
    final svc = getIt<ImportService>();
    final r = gallery ? await svc.fromGallery() : await svc.fromFiles();
    if (!mounted) return;
    await r.fold(
      (f) async {
        if (f is! CancelledFailure) context.showSnack(failureMessage(context, f), error: true);
      },
      (paths) => _startImport(paths, tool: tool),
    );
  }

  /// Round 11b, P0-19: imports take the camera's path: Adjust edges opens
  /// at once and each picture joins it as it's ready.
  Future<void> _startImport(List<String> paths, {bool copySource = true, ToolTarget? tool}) async {
    if (paths.isEmpty) return;
    const mode = ScanMode.document;
    // Round 11j, P0-40: the camera's pipeline, finished in the background.
    final jobs = getIt<ImportPipeline>().start(paths, mode: mode, copySource: copySource);
    await context.push(
      Routes.adjust,
      extra: EditorArgs(
        pages: const [],
        mode: mode,
        tool: tool,
        pending: [
          for (final (i, j) in jobs.indexed) (order: i, page: j.then((p) => p == null ? null : (page: p, blurry: false))),
        ],
      ),
    );
  }

  Future<void> _pickImportSource() async {
    final l = context.l10n;
    final gallery = await AppBottomSheet.show<bool>(
      context,
      builder: (ctx) => AppBottomSheet(
        title: l.homeImport,
        padding: const EdgeInsets.fromLTRB(Space.x2, 0, Space.x2, Space.x4),
        child: Column(
          children: [
            SheetAction(
              label: l.homeImportGallery,
              leading: const AppIcon(AppIcons.gallery),
              onTap: () => Navigator.of(ctx).pop(true),
            ),
            SheetAction(
              label: l.homeImportFiles,
              leading: const AppIcon(AppIcons.files),
              onTap: () => Navigator.of(ctx).pop(false),
            ),
          ],
        ),
      ),
    );
    if (gallery == null || !mounted) return;
    await _importFrom(gallery: gallery);
  }

  Future<void> _pickSort(BuildContext context, HomeSort current) async {
    final cubit = context.read<HomeCubit>();
    final picked = await showChoiceSheet<HomeSort>(
      context,
      title: context.l10n.homeSortBy,
      values: HomeSort.values,
      selected: current,
      labelOf: (v) => _sortLabel(context, v),
    );
    if (picked != null) cubit.setSort(picked);
  }

  /// P1-1: search mode (back arrow + field; results right under it, above
  /// the keyboard).
  void _openSearch() {
    setState(() => _searching = true);
    _syncBack();
  }

  void _closeSearch() {
    _searchCtrl.clear();
    context.read<HomeCubit>().search('');
    setState(() => _searching = false);
    _syncBack();
  }

  /// Back leaves search or selection mode first, then (Home) the app.
  void _syncBack() {
    final cubit = context.read<HomeCubit>();
    LeaveAppGuard.interceptor = cubit.state.selecting
        ? cubit.clearSelection
        : _searching
        ? _closeSearch
        : null;
  }

  static const _passportBadge = 'badge_passport_photo';

  /// Home › Tools (Update 2, U2-18): Passport photo (NEW), Merge PDFs,
  /// Reduce size, Extract text; "All tools ›" opens the PDF tools hub.
  List<HomeTool> _tools(BuildContext context) {
    final l = context.l10n;
    final prefs = getIt<PrefsService>();
    return [
      HomeTool(
        icon: AppIcons.portrait,
        label: l.toolPassportPhoto,
        badge: prefs.showNewBadge(_passportBadge, DateTime.now()) ? l.badgeNew : null,
        onTap: () {
          unawaited(prefs.setFlag(_passportBadge));
          setState(() {});
          startPassportPhoto(context);
        },
      ),
      HomeTool(icon: AppIcons.merge, label: l.toolMergePdfs, onTap: () => openPdfTool(context, PdfTool.merge, null)),
      HomeTool(icon: AppIcons.shrink, label: l.toolReduceSize, onTap: () => startReduceSize(context)),
      HomeTool(icon: AppIcons.text, label: l.toolExtractText, onTap: () => _runTool(context, ToolTarget.extractText)),
    ];
  }

  /// A Home tool (P1-4): pick a document, or scan / import a new one that
  /// goes straight to the tool after Done.
  Future<void> _runTool(BuildContext context, ToolTarget tool) async {
    final pick = await showPickDocumentSheet(context, tool: tool);
    if (pick == null || !context.mounted) return;
    switch (pick) {
      case PickedDocument(:final document):
        await openTool(context, tool, document);
      case PickScanNew():
        await context.push(
          Routes.camera,
          extra: CameraArgs(
            mode: ScanMode.document,
            tool: tool,
            hint: tool == ToolTarget.extractText ? CameraHint.extractText : null,
          ),
        );
      case PickFromPhotos():
        await _importFrom(gallery: true, tool: tool);
    }
  }

  void _scan(BuildContext context, ScanMode mode, {bool? magic}) {
    // Round 11i, P1-22: the camera's opening steps are timed from here.
    PerfLog.clock('camera_tap');
    PerfLog.step('camera_tap', 0, output: mode.name);
    context.push(Routes.camera, extra: CameraArgs(mode: mode, magic: magic));
  }

  Future<void> _onMore(BuildContext context, ScanDocument doc) async {
    final cubit = context.read<HomeCubit>();
    final action = await showDocumentMenu(context, doc);
    if (action == null || !context.mounted) return;
    switch (action) {
      case DocumentMenuAction.rename:
        await renameDocumentFlow(context, doc, (t) => cubit.rename(doc.id, t));
      case DocumentMenuAction.moveToFolder:
        await moveToFolderFlow(context, doc, (f) => cubit.moveTo(doc.id, f));
      case DocumentMenuAction.share:
        if (doc.pdf case final pdf?) {
          await sharePdfFile(context, pdf.path, doc.title);
        } else {
          await showShareSheet(context, doc);
        }
      case DocumentMenuAction.delete:
        await deleteDocumentFlow(context, doc, () => cubit.delete(doc.id));
    }
  }

  // ---- several documents at once (round 10, P1-5; round 11, P0-1–P0-3) ----

  Future<void> _deleteSelected(BuildContext context) async {
    final l = context.l10n;
    final c = context.colors;
    final cubit = context.read<HomeCubit>();
    final n = cubit.state.selected.length;
    final ok = await AppDialog.confirm(
      context,
      title: l.homeDeleteManyTitle(n),
      body: l.homeDeleteManyBody,
      confirmLabel: l.commonDelete,
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    final ids = cubit.hideSelected();
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    // P0-3: closes by itself after 5 s (a snackbar with an action stays
    // until dismissed unless told otherwise), floats above the camera
    // button, Undo in amber.
    final reason = await messenger
        .showSnackBar(
          SnackBar(
            content: Text(l.homeDeletedMany(ids.length)),
            duration: const Duration(seconds: 5),
            persist: false,
            behavior: SnackBarBehavior.floating,
            margin: const EdgeInsets.fromLTRB(Space.x4, 0, Space.x4, 96),
            action: SnackBarAction(label: l.commonUndo, textColor: c.accent, onPressed: () {}),
          ),
        )
        .closed;
    // The files go only once Undo is no longer possible.
    if (reason == SnackBarClosedReason.action) {
      cubit.undoDelete(ids);
    } else {
      await cubit.commitDelete(ids);
    }
  }

  Future<void> _shareSelected(BuildContext context) async {
    final cubit = context.read<HomeCubit>();
    final docs = cubit.state.selectedDocuments;
    cubit.clearSelection();
    setState(() => _importing = true);
    final prefs = getIt<PrefsService>();
    final r = await getIt<ExportDocument>().shareMany(docs, (d) => ExportBloc.defaultsFor(prefs, d));
    if (!mounted) return;
    setState(() => _importing = false);
    r.fold(
      (f) {
        if (f is! CancelledFailure && context.mounted) context.showSnack(failureMessage(context, f), error: true);
      },
      (_) {},
    );
  }

  Future<void> _moveSelected(BuildContext context) async {
    final l = context.l10n;
    final cubit = context.read<HomeCubit>();
    final picked = await showChoiceSheet<DocFolder>(
      context,
      title: l.menuMoveToFolder,
      values: FolderChips.order,
      labelOf: (f) => folderLabel(context, f),
    );
    if (picked == null || !context.mounted) return;
    final err = await cubit.moveSelected(picked);
    if (!context.mounted) return;
    context.showSnack(err != null ? l.errorGeneric : l.movedToFolder(folderLabel(context, picked)), error: err != null);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    return BlocConsumer<HomeCubit, HomeState>(
      listenWhen: (a, b) => a.selecting != b.selecting || a.all != b.all,
      listener: (context, s) {
        _syncBack();
        _logSaved(s);
      },
      builder: (context, s) {
        final cubit = context.read<HomeCubit>();
        final showEmpty = !s.loading && s.all.isEmpty && s.search.isEmpty;
        final plain = !_searching && !s.selecting;
        final bottomPad = MediaQuery.paddingOf(context).bottom;
        // Recent rows: a document index, or -1 - slot for a loaded native ad.
        // No ads in search results. They stay while selecting so rows don't
        // jump under the finger.
        final rows = <int>[];
        for (var i = 0; i < s.documents.length; i++) {
          rows.add(i);
          final slot = _searching ? null : _listAds.slotAfter(i + 1, s.documents.length);
          if (slot != null && _listAds.adFor(slot) != null) rows.add(-1 - slot);
        }
        if (!_searching && s.documents.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _listAds.ensure(context, s.documents.length);
          });
        }

        final list = <Widget>[
          if (!_searching) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(Space.x5, Space.x4, Space.x5, 0),
              sliver: SliverList.list(
                children: [
                  DraftCard(drafts: getIt<DraftService>()),
                  // v1.5 P4-10: where Flash Magic is offered, Scan and Magic
                  // share one row of equal cards (Scan the wider, amber one;
                  // Magic beside it) instead of two stacked bars. Elsewhere
                  // the Scan card as before.
                  if (getIt<EdgeModelsService>().magicAvailable)
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(flex: 3, child: _ScanTile(onTap: () => _scan(context, ScanMode.document))),
                          const SizedBox(width: 10),
                          Expanded(
                            flex: 2,
                            child: _MagicTile(
                              fresh: getIt<PrefsService>().showMagicNew(DateTime.now()),
                              onTap: () => _scan(context, ScanMode.document, magic: true),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    _ScanCard(onTap: () => _scan(context, ScanMode.document)),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      for (final (i, a) in [
                        (AppIcons.idCard, l.homeIdCard, () => _scan(context, ScanMode.idCard)),
                        (AppIcons.passport, l.modePassport, () => _scan(context, ScanMode.passport)),
                        (AppIcons.gallery, l.homeImport, _pickImportSource),
                      ].indexed) ...[
                        if (i > 0) const SizedBox(width: Space.x2),
                        Expanded(child: _QuickAction(icon: a.$1, label: a.$2, onTap: a.$3)),
                      ],
                    ],
                  ),
                  const SizedBox(height: Space.x5),
                  ToolsRow(tools: _tools(context), onAll: () => openPdfToolsHub(context)),
                ],
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.x5, Space.x5, Space.x3, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(l.homeRecent, style: context.text.titleLarge?.copyWith(fontSize: 17)),
                    ),
                    if (!showEmpty)
                      TextButton(
                        onPressed: () => _pickSort(context, s.sort),
                        style: TextButton.styleFrom(
                          foregroundColor: c.muted,
                          minimumSize: const Size(Sizes.tap, Sizes.tap),
                          padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                          textStyle: context.text.labelLarge?.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_sortLabel(context, s.sort)),
                            const SizedBox(width: Space.x1),
                            AppIcon(AppIcons.chevronDown, size: 16, color: c.muted),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (!showEmpty && s.all.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: Space.x2),
                  child: FolderChips(counts: s.counts, selected: s.folder, onSelected: cubit.setFolder),
                ),
              ),
          ] else
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(Space.x5, Space.x2, Space.x5, Space.x2),
                child: Text(
                  l.homeResultsCount(s.documents.length),
                  style: context.text.labelLarge?.copyWith(color: c.muted, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          if (showEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: EmptyState(title: l.homeEmptyTitle, body: l.homeEmptyBody),
            )
          else if (s.failure != null)
            SliverFillRemaining(hasScrollBody: false, child: ErrorView(failure: s.failure))
          // v1.5 Build 2.4.17: shimmer rows while the list loads (was blank).
          else if (s.loading && s.documents.isEmpty)
            const SliverPadding(
              padding: EdgeInsets.fromLTRB(Space.x5, 0, Space.x2, 96),
              sliver: SliverToBoxAdapter(child: DocumentListSkeleton()),
            )
          else if (!s.loading && s.documents.isEmpty && !_searching)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: Space.x8),
                child: s.folder != null && s.all.isNotEmpty
                    ? EmptyState(icon: AppIcons.files, title: l.folderEmpty(folderLabel(context, s.folder!)))
                    : EmptyState(icon: AppIcons.search, title: l.homeNoResults),
              ),
            )
          else
            SliverPadding(
              // Room under the last row for the camera button / action bar.
              padding: const EdgeInsets.fromLTRB(Space.x5, 0, Space.x2, 96),
              sliver: SliverList.builder(
                itemCount: rows.length,
                itemBuilder: (context, r) {
                  final i = rows[r];
                  if (i < 0) return NativeAdRow(ad: _listAds.adFor(-1 - i)!);
                  final d = s.documents[i];
                  return DocumentTile(
                    document: d,
                    selecting: s.selecting,
                    selected: s.selected.contains(d.id),
                    highlight: d.id == _highlight,
                    onTap: s.selecting ? () => cubit.toggleSelected(d.id) : () => context.push(Routes.viewer(d.id)),
                    onLongPress: s.selecting || _searching ? null : () => cubit.startSelection(d.id),
                    onMore: () => _onMore(context, d),
                  );
                },
              ),
            ),
        ];

        return AppScaffold(
          body: SafeArea(
            bottom: false,
            child: Stack(
              children: [
                Column(
                  children: [
                    if (s.selecting)
                      _SelectionBar(
                        count: s.selected.length,
                        all: s.documents.isNotEmpty && s.selected.length == s.documents.length,
                        onClose: cubit.clearSelection,
                        onSelectAll: cubit.selectAll,
                        onDeselectAll: cubit.selectNone,
                      )
                    else if (_searching)
                      _SearchBar(controller: _searchCtrl, onChanged: cubit.search, onBack: _closeSearch)
                    else
                      _Header(
                        divider: _scrolled,
                        onSearch: _openSearch,
                        onSettings: () => context.push(Routes.settings),
                      ),
                    Expanded(
                      child: RefreshIndicator(
                        onRefresh: _pullRefresh,
                        color: c.accent,
                        child: CustomScrollView(
                          controller: _scroll,
                          // Pull to refresh works on a short list too.
                          physics: const AlwaysScrollableScrollPhysics(),
                          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                          slivers: list,
                        ),
                      ),
                    ),
                  ],
                ),
                if (plain)
                  Positioned(
                    right: 20,
                    bottom: 24 + bottomPad,
                    child: ScanFab(onPressed: () => _scan(context, ScanMode.document)),
                  ),
                if (s.selecting)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SelectionActionBar(
                      enabled: s.selected.isNotEmpty,
                      actions: [
                        SelectionAction(AppIcons.delete, l.commonDelete, () => _deleteSelected(context), danger: true),
                        SelectionAction(AppIcons.share, l.viewerShare, () => _shareSelected(context)),
                        SelectionAction(AppIcons.files, l.viewerMove, () => _moveSelected(context)),
                      ],
                    ),
                  ),
                if (_importing) ProgressOverlay(label: l.sharePreparing),
              ],
            ),
          ),
        );
      },
    );
  }
}

String _sortLabel(BuildContext context, HomeSort s) {
  final l = context.l10n;
  return switch (s) {
    HomeSort.latest => l.homeSortLatest,
    HomeSort.oldest => l.homeSortOldest,
    HomeSort.name => l.homeSortName,
  };
}

/// Logo + FLASH DOX, search and settings on the right. Gets the page
/// background and a 1 px divider once the list scrolls under it (P1-2).
class _Header extends StatelessWidget {
  const _Header({required this.divider, required this.onSearch, required this.onSettings});

  final bool divider;
  final VoidCallback onSearch;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: c.bg,
        border: Border(bottom: BorderSide(color: divider ? c.border : Colors.transparent)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.x5, Space.x3, Space.x2, Space.x2),
        child: Row(
          children: [
            const BrandMark(),
            const SizedBox(width: 10),
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  l.appName.toUpperCase(),
                  maxLines: 1,
                  style: context.text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1),
                ),
              ),
            ),
            IconButton(
              tooltip: l.homeSearchHint,
              onPressed: onSearch,
              icon: AppIcon(AppIcons.search, size: 22, color: c.text),
            ),
            IconButton(
              tooltip: l.navSettings,
              onPressed: onSettings,
              icon: Icon(Icons.settings_outlined, size: 23, color: c.text),
            ),
          ],
        ),
      ),
    );
  }
}

/// P1-1 (artboard *HomeSearch*): back arrow + search field.
class _SearchBar extends StatelessWidget {
  const _SearchBar({required this.controller, required this.onChanged, required this.onBack});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = context.l10n;
    return DecoratedBox(
      decoration: BoxDecoration(color: c.bg, border: Border(bottom: BorderSide(color: c.border))),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.x1, Space.x2, Space.x4, Space.x2),
        child: Row(
          children: [
            IconButton(
              tooltip: l.commonBack,
              onPressed: onBack,
              icon: AppIcon(AppIcons.back, size: 22, color: c.text),
            ),
            Expanded(
              child: TextField(
                controller: controller,
                autofocus: true,
                onChanged: onChanged,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: l.homeSearchHint,
                  prefixIcon: AppIcon(AppIcons.search, size: 20, color: c.muted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Selection mode's top bar (P0-2, artboard *HomeSelect*): a light amber
/// band with ✕, "3 selected" and an outlined "Select all" / "Deselect all".
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({
    required this.count,
    required this.all,
    required this.onClose,
    required this.onSelectAll,
    required this.onDeselectAll,
  });

  final int count;
  final bool all;
  final VoidCallback onClose;
  final VoidCallback onSelectAll;
  final VoidCallback onDeselectAll;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final band = c.isDark ? const Color(0xFF2A2410) : const Color(0xFFFFF3D1);
    final ink = c.isDark ? const Color(0xFFF3F3F1) : const Color(0xFF15171A);
    return ColoredBox(
      color: band,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.x1, Space.x2, Space.x4, Space.x2),
        child: Row(
          children: [
            IconButton(
              tooltip: l.commonClose,
              onPressed: onClose,
              icon: AppIcon(AppIcons.close, size: 22, color: ink),
            ),
            const SizedBox(width: Space.x1),
            Expanded(
              child: FitText(
                l.homeSelectedCount(count),
                maxLines: 1,
                textAlign: TextAlign.start,
                style: context.text.titleLarge?.copyWith(fontWeight: FontWeight.w800, color: ink),
              ),
            ),
            const SizedBox(width: Space.x2),
            OutlinedButton.icon(
              onPressed: all ? onDeselectAll : onSelectAll,
              style: OutlinedButton.styleFrom(
                foregroundColor: ink,
                side: BorderSide(color: ink.withValues(alpha: 0.6)),
                minimumSize: const Size(0, 40),
                padding: const EdgeInsets.symmetric(horizontal: Space.x3),
                textStyle: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              icon: Icon(all ? Icons.check_box_outline_blank_rounded : Icons.check_box_outlined, size: 18, color: ink),
              label: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Text(all ? l.homeDeselectAll : l.homeSelectAll, maxLines: 1),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The big amber "Scan a document" card with the page illustration on the
/// right; tapping anywhere opens the camera in Document mode.
class _ScanCard extends StatelessWidget {
  const _ScanCard({required this.onTap});

  final VoidCallback onTap;

  static const _ink = Color(0xFF15171A);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = context.l10n;
    return Semantics(
      button: true,
      label: l.homeScanTitle,
      excludeSemantics: true,
      child: Material(
        color: c.accent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          // Round 11b (design HomeV11): 96 dp, title and subtitle on one
          // line each at any font size, a small page illustration.
          child: SizedBox(
            height: 96,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.x5, 0, Space.x4, 0),
              child: Row(
                children: [
                  Expanded(
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              l.homeScanTitle,
                              maxLines: 1,
                              style: context.text.headlineSmall?.copyWith(fontSize: 20, fontWeight: FontWeight.w800, color: _ink, height: 1.15),
                            ),
                          ),
                          const SizedBox(height: 4),
                          LayoutBuilder(
                            builder: (context, box) {
                              TextStyle? style(double size) =>
                                  context.text.bodySmall?.copyWith(fontSize: size, fontWeight: FontWeight.w600, color: _ink.withValues(alpha: 0.75));
                              // 13 sp; 12 sp if that would wrap.
                              final tp = TextPainter(
                                text: TextSpan(text: l.homeScanSubtitle, style: style(13)),
                                textScaler: MediaQuery.textScalerOf(context),
                                textDirection: Directionality.of(context),
                                maxLines: 1,
                              )..layout(maxWidth: box.maxWidth);
                              final size = tp.didExceedMaxLines ? 12.0 : 13.0;
                              tp.dispose();
                              return FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(l.homeScanSubtitle, maxLines: 1, style: style(size)),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: Space.x3),
                  const SizedBox(width: 56, height: 64, child: CustomPaint(painter: _ScanIllustration())),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// v1.5 P4-10: one card of the Scan · Magic row: an icon tile on top, then
/// the title and a short line; 116 dp, text scaled down rather than cut.
class _HeroTile extends StatelessWidget {
  const _HeroTile({
    required this.onTap,
    required this.semantics,
    required this.color,
    required this.icon,
    required this.title,
    required this.titleColor,
    required this.line,
    required this.lineColor,
    this.side,
    this.badge,
    this.materialKey,
  });

  final VoidCallback onTap;
  final String semantics;
  final Color color;
  final BorderSide? side;
  final Widget icon;
  final String title;
  final Color titleColor;
  final String line;
  final Color lineColor;
  final Widget? badge;
  final Key? materialKey;

  static const double height = 116;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: Material(
        key: materialKey,
        color: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: side ?? BorderSide.none),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.x4, 14, Space.x3, 14),
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: 1.3,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [icon, const Spacer(), ?badge],
                    ),
                    const Spacer(),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        title,
                        maxLines: 1,
                        style: context.text.titleMedium?.copyWith(fontSize: 18, fontWeight: FontWeight.w800, color: titleColor, height: 1.15),
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        line,
                        maxLines: 1,
                        style: context.text.bodySmall?.copyWith(fontSize: 12.5, fontWeight: FontWeight.w600, color: lineColor),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// v1.5 P4-10: "Scan a document" in the Scan · Magic row: amber, the page
/// illustration as its icon. The main action, so the wider card.
class _ScanTile extends StatelessWidget {
  const _ScanTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return _HeroTile(
      onTap: onTap,
      semantics: l.homeScanTitle,
      color: context.colors.accent,
      icon: const SizedBox(width: 34, height: 40, child: CustomPaint(painter: _ScanIllustration())),
      title: l.homeScanTitle,
      titleColor: _ScanCard._ink,
      line: l.homeScanSubtitle,
      lineColor: _ScanCard._ink.withValues(alpha: 0.75),
    );
  }
}

/// v1.5 P4-10 (replaces B2-2's dark bar with a glow): Flash Magic beside
/// Scan: the theme's card colour with a thin amber border, the sparkle in
/// an amber tile, NEW for 14 days in the corner, "Let AI scan it for you".
class _MagicTile extends StatelessWidget {
  const _MagicTile({required this.onTap, required this.fresh});

  final VoidCallback onTap;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final l = context.l10n;
    return _HeroTile(
      materialKey: const ValueKey('home-magic-card'),
      onTap: onTap,
      semantics: '${l.magicToggle}${fresh ? ', ${l.badgeNew}' : ''}. ${l.magicCardLine}',
      color: c.surface,
      side: BorderSide(color: c.accent.withValues(alpha: 0.6), width: 1.2),
      icon: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(color: c.accent.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(11)),
        alignment: Alignment.center,
        child: AppIcon(AppIcons.sparkle, size: 20, color: c.accentText),
      ),
      badge: fresh
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: c.accent, borderRadius: Radii.pillR),
              child: Text(
                l.badgeNew,
                style: context.text.labelSmall?.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: c.onAccent, letterSpacing: 0.4),
              ),
            )
          : null,
      title: l.magicToggle,
      titleColor: c.text,
      line: l.magicCardLine,
      lineColor: c.muted,
    );
  }
}

/// A black page with yellow lines inside scan corners (vector); no
/// scanning line (the owner asked for it to go).
class _ScanIllustration extends CustomPainter {
  const _ScanIllustration();

  @override
  void paint(Canvas canvas, Size size) {
    const ink = Color(0xFF15171A);
    const yellow = Color(0xFFFFC233);
    final page = Rect.fromLTWH(size.width * 0.16, size.height * 0.12, size.width * 0.68, size.height * 0.76);
    canvas.drawRRect(RRect.fromRectAndRadius(page, const Radius.circular(5)), Paint()..color = ink);
    final line = Paint()
      ..color = yellow
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    final left = page.left + page.width * 0.2;
    for (final (i, w) in [0.5, 0.6, 0.55, 0.35].indexed) {
      final y = page.top + page.height * (0.25 + i * 0.17);
      canvas.drawLine(Offset(left, y), Offset(left + page.width * w, y), line);
    }
    final corner = Paint()
      ..color = ink
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final r = page.inflate(4);
    const k = 9.0;
    for (final (o, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas
        ..drawLine(o, o + Offset(k * dx, 0), corner)
        ..drawLine(o, o + Offset(0, k * dy), corner);
    }
  }

  @override
  bool shouldRepaint(_ScanIllustration old) => false;
}

/// ID Card · Passport · Import: icon and label on one line, 48 dp high.
class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.onTap});

  final AppIcons icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 48,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: Space.x2),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(icon, size: 18, color: c.accentText),
                  const SizedBox(width: 6),
                  Flexible(
                    child: FitText(
                      label,
                      maxLines: 1,
                      style: context.text.labelLarge?.copyWith(fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
