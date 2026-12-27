import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_colors.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/device_profile.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/documents/domain/usecases/document_usecases.dart';
import 'package:flash_dox/features/editor/data/services/page_finisher.dart';
import 'package:flash_dox/features/editor/data/services/page_render_service.dart';
import 'package:flash_dox/features/magic/domain/homography.dart';
import 'package:flash_dox/features/magic/presentation/magic_args.dart';
import 'package:flash_dox/features/magic/presentation/magic_cubit.dart';
import 'package:flash_dox/features/scanner/data/draft_service.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

const _bg = Color(0xFF0E0F11);
const _ink = Color(0xFFF3F3F1);
const _muted = Color(0xFF9A9CA1);
const _slot = Color(0xFF2A2C30);

/// v1.4 B2-2 / B21-2: Flash Magic's working screen. The real work on the
/// real first page: four yellow dots fly onto the page's corners and an
/// outline joins them ("Finding the page…"), the photo warps from its
/// tilted shape into the flat page while the table fades ("Straightening…"),
/// a light wipe brings in the cleaned page ("Cleaning up…"), and it shrinks
/// into the strip. Each stage is drawn only while its real step runs: it
/// holds until the step ends and never loops; a page already finished plays
/// fast (page 1 at most ~1 s) or, after page 1, simply pops into the strip.
/// Reduce Motion: captions and a cross-fade only.
class MagicPage extends StatelessWidget {
  const MagicPage({required this.args, super.key});

  final MagicArgs args;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => MagicRunCubit(
        args,
        finisher: getIt<PageFinisher>(),
        files: getIt<FileStore>(),
        create: getIt<CreateDocument>(),
        addPages: getIt<AddPages>(),
        render: getIt<PageRenderService>(),
        drafts: getIt<DraftService>(),
        device: getIt<DeviceProfile>(),
      ),
      child: const _MagicView(),
    );
  }
}

class _MagicView extends StatefulWidget {
  const _MagicView();

  @override
  State<_MagicView> createState() => _MagicViewState();
}

class _MagicViewState extends State<_MagicView> {
  /// The reveal of each page, completed by its card.
  final _revealed = <int, Completer<void>>{};
  bool _started = false;

  /// The card's stage now (0 find, 1 straighten, 2 clean): the caption.
  final _stage = ValueNotifier<int>(0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final cubit = context.read<MagicRunCubit>()
      ..reveal = (i, {required limit}) {
        // Never holds the run for long: a card that isn't drawn (the app
        // in the background) gives up after [limit].
        final done = _revealed.putIfAbsent(i, Completer.new);
        return done.future.timeout(limit, onTimeout: () {});
      };
    unawaited(cubit.start());
  }

  @override
  void dispose() {
    _stage.dispose();
    super.dispose();
  }

  void _cancel() {
    context.read<MagicRunCubit>().cancel();
    context.pop();
  }

  void _onState(BuildContext context, MagicState s) {
    if (s.phase == MagicPhase.failed) {
      context
        ..showSnack(context.l10n.errorGeneric, error: true)
        ..pop();
      return;
    }
    if (s.phase != MagicPhase.saved) return;
    final id = s.documentId!;
    final args = context.read<MagicRunCubit>().args;
    if (args.documentId != null) {
      // Added to a document: the camera pops back to its viewer.
      context.pop(s.openPageId ?? '');
      return;
    }
    final query = [
      if (s.openPageId != null) 'page=${s.openPageId}',
      if (s.notice) 'check=1',
    ].join('&');
    final router = GoRouter.of(context)..go(Routes.home);
    unawaited(router.push('${Routes.viewer(id)}${query.isEmpty ? '' : '?$query'}'));
  }

  /// In the strip: finished, and not still on the card.
  bool _joined(MagicState s, int i) {
    final m = s.items[i];
    if (m.dropped || m.step != MagicStep.done) return false;
    return i != s.current || (_revealed[i]?.isCompleted ?? false);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final still = MediaQuery.disableAnimationsOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && context.read<MagicRunCubit>().state.phase == MagicPhase.working) _cancel();
        },
        child: BlocConsumer<MagicRunCubit, MagicState>(
          listenWhen: (a, b) => a.phase != b.phase,
          listener: _onState,
          builder: (context, s) {
            final item = s.item;
            final saving = s.phase != MagicPhase.working;
            final joined = [for (var i = 0; i < s.total; i++) _joined(s, i)];
            final ready = joined.where((j) => j).length;
            return Scaffold(
              backgroundColor: _bg,
              body: Stack(
                children: [
                  // A warm glow behind the card.
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: RadialGradient(
                          center: Alignment(0, -0.3),
                          radius: 0.85,
                          colors: [Color(0x40FFC233), Color(0x0DFFC233), Color(0x00000000)],
                          stops: [0, 0.45, 1],
                        ),
                      ),
                    ),
                  ),
                  SafeArea(
                    child: Column(
                      children: [
                        const SizedBox(height: Space.x3),
                        const _MagicBadge(),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: Space.x8, vertical: Space.x5),
                            child: item == null || item.dropped || joined[s.current]
                                ? const SizedBox.expand()
                                : _MagicCard(
                                    key: ValueKey(s.current),
                                    item: item,
                                    first: s.current == 0,
                                    still: still,
                                    onStage: (v) => _stage.value = v,
                                    onRevealed: () {
                                      _revealed.putIfAbsent(s.current, Completer.new).complete();
                                      if (mounted) setState(() {});
                                    },
                                  ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.x6),
                          child: ValueListenableBuilder<int>(
                            valueListenable: _stage,
                            builder: (context, stage, _) {
                              final line = saving
                                  ? l.magicStepPdf
                                  : s.slow
                                  ? l.magicSlow
                                  : switch (stage) {
                                      0 => l.magicStepEdges,
                                      1 => l.magicStepStraighten,
                                      _ => l.magicStepClean,
                                    };
                              return AnimatedSwitcher(
                                duration: still ? Motion.normal : Motion.fast,
                                child: FittedBox(
                                  key: ValueKey(line),
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    line,
                                    maxLines: 1,
                                    style: context.text.headlineSmall?.copyWith(fontSize: 26, fontWeight: FontWeight.w800, color: _ink),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(height: Space.x5),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.x8),
                          child: _SegmentBar(joined: joined, still: still),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          l.magicReady(ready, s.total),
                          style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w600, color: _muted),
                        ),
                        const SizedBox(height: Space.x5),
                        _Strip(items: s.items, joined: joined, current: s.current, still: still),
                        const SizedBox(height: Space.x4),
                        AnimatedSwitcher(
                          duration: Motion.normal,
                          child: s.showNow && !saving
                              ? Padding(
                                  padding: const EdgeInsets.fromLTRB(Space.x6, 0, Space.x6, Space.x2),
                                  child: PrimaryButton(label: l.magicShowNow, onPressed: () => unawaited(context.read<MagicRunCubit>().showNow())),
                                )
                              : const SizedBox(width: double.infinity),
                        ),
                        TextButton(
                          onPressed: saving ? null : _cancel,
                          style: TextButton.styleFrom(foregroundColor: _muted, minimumSize: const Size(120, Sizes.tap)),
                          child: Text(l.commonCancel, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                        ),
                        const SizedBox(height: Space.x2),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _MagicBadge extends StatelessWidget {
  const _MagicBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: const Color(0x33FFC233),
        borderRadius: Radii.pillR,
        border: Border.all(color: const Color(0x80FFC233)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const AppIcon(AppIcons.sparkle, size: 15, color: AppColors.amber),
          const SizedBox(width: 6),
          Text(
            context.l10n.magicToggle,
            style: context.text.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w800, color: AppColors.amber),
          ),
        ],
      ),
    );
  }
}

/// One segment per page, full once the page is in the strip (a plain bar
/// past 24 pages).
class _SegmentBar extends StatelessWidget {
  const _SegmentBar({required this.joined, required this.still});

  final List<bool> joined;
  final bool still;

  @override
  Widget build(BuildContext context) {
    Widget seg(bool on) => AnimatedContainer(
      duration: still ? Duration.zero : Motion.fast,
      height: 4,
      decoration: BoxDecoration(color: on ? AppColors.amber : _slot, borderRadius: BorderRadius.circular(2)),
    );
    final total = joined.length;
    if (total > 24) {
      final f = total == 0 ? 0.0 : joined.where((j) => j).length / total;
      return ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: SizedBox(
          height: 4,
          child: Stack(
            fit: StackFit.expand,
            children: [
              const ColoredBox(color: _slot),
              AnimatedFractionallySizedBox(
                duration: still ? Duration.zero : Motion.fast,
                alignment: Alignment.centerLeft,
                widthFactor: f,
                child: const ColoredBox(color: AppColors.amber),
              ),
            ],
          ),
        ),
      );
    }
    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(child: seg(joined[i])),
        ],
      ],
    );
  }
}

/// The finished pages (their thumbnails), each popping in as it joins; the
/// page on the card outlined in yellow; the rest dark.
class _Strip extends StatefulWidget {
  const _Strip({required this.items, required this.joined, required this.current, required this.still});

  final List<MagicItem> items;
  final List<bool> joined;
  final int current;
  final bool still;

  @override
  State<_Strip> createState() => _StripState();
}

class _StripState extends State<_Strip> {
  final _ctrl = ScrollController();
  static const _w = 44.0;
  static const _gap = 8.0;

  @override
  void didUpdateWidget(_Strip old) {
    super.didUpdateWidget(old);
    if (old.current != widget.current && _ctrl.hasClients) {
      final target = (widget.current * (_w + _gap) - (_ctrl.position.viewportDimension - _w) / 2).clamp(0.0, _ctrl.position.maxScrollExtent);
      unawaited(_ctrl.animateTo(target, duration: Motion.normal, curve: Curves.easeOutCubic));
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return SizedBox(
      height: 60,
      child: Center(
        child: ListView.separated(
          controller: _ctrl,
          shrinkWrap: true,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Space.x6),
          itemCount: items.length,
          separatorBuilder: (_, _) => const SizedBox(width: _gap),
          itemBuilder: (context, i) {
            final m = items[i];
            final done = widget.joined[i];
            final current = i == widget.current && !done;
            final path = done ? (m.thumb ?? m.cleaned ?? m.photo) : null;
            final tile = Container(
              key: ValueKey('magic-strip-$i-${done ? 'done' : 'wait'}'),
              width: _w,
              height: 58,
              decoration: BoxDecoration(
                color: done ? Colors.white : _slot,
                borderRadius: BorderRadius.circular(6),
                border: current ? Border.all(color: AppColors.amber, width: 2) : null,
              ),
              clipBehavior: Clip.antiAlias,
              child: path == null ? null : Image.file(File(path), fit: BoxFit.cover, cacheWidth: 120, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox()),
            );
            if (!done || widget.still) return tile;
            // A small pop as the page joins.
            return TweenAnimationBuilder<double>(
              key: ValueKey('magic-pop-$i'),
              tween: Tween(begin: 0.55, end: 1),
              duration: const Duration(milliseconds: 280),
              curve: Curves.easeOutBack,
              builder: (context, k, child) => Transform.scale(scale: k, child: child),
              child: tile,
            );
          },
        ),
      ),
    );
  }
}

/// The large card for the page being worked on, playing its three real
/// stages and then shrinking into the strip.
class _MagicCard extends StatefulWidget {
  const _MagicCard({required this.item, required this.first, required this.still, required this.onStage, required this.onRevealed, super.key});

  final MagicItem item;

  /// The run's first page: its stages last ~0.6 s while the work runs
  /// (~0.33 s once done); later pages ~0.3 s.
  final bool first;
  final bool still;
  final ValueChanged<int> onStage;
  final VoidCallback onRevealed;

  @override
  State<_MagicCard> createState() => _MagicCardState();
}

class _MagicCardState extends State<_MagicCard> with TickerProviderStateMixin {
  late final _find = AnimationController(vsync: this);
  late final _straighten = AnimationController(vsync: this);
  late final _clean = AnimationController(vsync: this);
  late final _shrink = AnimationController(vsync: this);

  /// The sparkles twinkle (not with Reduce Motion).
  late final _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  late final List<AnimationController> _stages = [_find, _straighten, _clean];
  bool _busy = false;
  bool _revealed = false;
  bool _appeared = false;

  /// A stage whose step is still running stops here and waits.
  static const _hold = 0.85;

  @override
  void initState() {
    super.initState();
    if (!widget.still) unawaited(_loop.repeat(reverse: true));
    // A later page that was already finished is in the strip before this
    // shows: no flash of its card.
    Future<void>.delayed(widget.first ? Duration.zero : const Duration(milliseconds: 120), () {
      if (!mounted) return;
      setState(() => _appeared = true);
      _advance();
    });
  }

  @override
  void didUpdateWidget(_MagicCard old) {
    super.didUpdateWidget(old);
    _advance();
  }

  @override
  void dispose() {
    for (final c in [..._stages, _shrink, _loop]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The real step behind stage [k] has ended.
  bool _reached(int k) {
    final step = widget.item.step;
    return switch (k) {
      0 => step.index >= MagicStep.clean.index || (step == MagicStep.straighten && widget.item.photo != null),
      1 => step.index >= MagicStep.clean.index,
      _ => step == MagicStep.done,
    };
  }

  Duration _stageTime(bool reached) {
    if (widget.still) return Duration.zero;
    if (!widget.first) return const Duration(milliseconds: 300);
    return Duration(milliseconds: reached ? 330 : 600);
  }

  void _run(AnimationController c, double to, Duration d) {
    _busy = true;
    c.animateTo(to, duration: d, curve: Curves.linear).whenComplete(() {
      _busy = false;
      if (mounted) _advance();
    });
  }

  /// The next stage that may play: forward to its end once its step has
  /// ended, else up to [_hold] and wait there.
  void _advance() {
    if (_busy || !mounted || !_appeared) return;
    final it = widget.item;
    if (it.page == null || it.photo == null) return;
    for (var k = 0; k < _stages.length; k++) {
      final c = _stages[k];
      // Its value, not `isCompleted`: a stage waiting at [_hold] has ended
      // its animateTo, which Flutter also reports as completed.
      if (c.value >= 1) continue;
      widget.onStage(k);
      final reached = _reached(k);
      if (reached) {
        // From a hold: the rest, briefly.
        final from = c.value;
        final d = from >= _hold ? Duration(milliseconds: widget.still ? 0 : 140) : _stageTime(true) * (1 - from);
        _run(c, 1, d);
      } else if (c.value < _hold) {
        _run(c, _hold, _stageTime(false) * (_hold - c.value));
      }
      return;
    }
    if (_shrink.value < 1) {
      _run(_shrink, 1, widget.still ? Duration.zero : const Duration(milliseconds: 280));
      return;
    }
    if (!_revealed) {
      _revealed = true;
      widget.onRevealed();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_appeared) return const SizedBox.expand();
    return LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: Listenable.merge([..._stages, _shrink, _loop]),
        builder: (context, _) => widget.still ? _paintStill(Size(box.maxWidth, box.maxHeight)) : _paint(Size(box.maxWidth, box.maxHeight)),
      ),
    );
  }

  /// The geometry shared by both drawings: the photo in the card, the
  /// page's corners on it, and the straight page they become (turned as the
  /// page is turned).
  ({Rect photo, List<Offset> quad, Rect page, List<Offset> target}) _geometry(Size area) {
    final it = widget.item;
    final quad = it.page?.edits.crop ?? Quad.full();
    final turns = (it.page?.edits.quarterTurns ?? 0) % 4;
    final photoSize = it.photoSize ?? const Size(3, 4);
    const pad = 14.0;
    final inner = Rect.fromLTWH(pad, pad, area.width - 2 * pad, area.height - 2 * pad);
    final photoRect = _contain(photoSize, inner);
    final q = [for (final p in quad.points) Offset(photoRect.left + p.x * photoRect.width, photoRect.top + p.y * photoRect.height)];
    // The page's own shape, from its corners on the photo.
    final pw = math.max(((q[1] - q[0]).distance + (q[2] - q[3]).distance) / 2, 1.0);
    final ph = math.max(((q[3] - q[0]).distance + (q[2] - q[1]).distance) / 2, 1.0);
    final pageRect = _contain(turns.isOdd ? Size(ph, pw) : Size(pw, ph), inner);
    final r = [pageRect.topLeft, pageRect.topRight, pageRect.bottomRight, pageRect.bottomLeft];
    // A page turned clockwise once: its top-left corner ends top right.
    return (photo: photoRect, quad: q, page: pageRect, target: [for (var i = 0; i < 4; i++) r[(i + turns) % 4]]);
  }

  Widget _photo(Rect rect, {double opacity = 1}) {
    final path = widget.item.photo;
    return Positioned.fromRect(
      rect: rect,
      child: Opacity(
        opacity: opacity.clamp(0.0, 1.0),
        child: path == null
            ? const ColoredBox(color: _slot)
            : Image.file(File(path), fit: BoxFit.fill, cacheWidth: 700, gaplessPlayback: true, errorBuilder: (_, _, _) => const ColoredBox(color: _slot)),
      ),
    );
  }

  Widget _cleanedImage(Rect pageRect) => Image.file(
    File(widget.item.cleaned!),
    width: pageRect.width,
    height: pageRect.height,
    fit: BoxFit.fill,
    cacheWidth: 700,
    gaplessPlayback: true,
    errorBuilder: (_, _, _) => const ColoredBox(color: Colors.white),
  );

  /// Reduce Motion: the photo, then the cleaned page, cross-faded.
  Widget _paintStill(Size area) {
    final g = _geometry(area);
    final cleaned = widget.item.cleaned != null && _clean.value >= 1;
    return AnimatedSwitcher(
      duration: Motion.normal,
      child: cleaned
          ? Stack(key: const ValueKey('clean'), children: [Positioned.fromRect(rect: g.page, child: _cleanedImage(g.page))])
          : Stack(key: const ValueKey('photo'), children: [_photo(g.photo)]),
    );
  }

  Widget _paint(Size area) {
    final g = _geometry(area);
    final q = g.quad;
    final f = Curves.easeOutCubic.transform(_find.value);
    final s = Curves.easeInOutCubic.transform(_straighten.value);
    final w = Curves.easeInOut.transform(_clean.value);
    final k = Curves.easeInCubic.transform(_shrink.value);

    // Where the page's corners are now: the photo's quad, moving to the
    // straight page as it straightens.
    final now = [for (var i = 0; i < 4; i++) Offset.lerp(q[i], g.target[i], s)!];
    final transform = s == 0 ? null : homography(q, now);
    // The dots fly in from the card's corners and snap onto the page's.
    final card = Offset.zero & area;
    final from = [card.topLeft + const Offset(6, 6), card.topRight + const Offset(-6, 6), card.bottomRight + const Offset(-6, -6), card.bottomLeft + const Offset(6, -6)];
    final dots = _straighten.value > 0 ? now : [for (var i = 0; i < 4; i++) Offset.lerp(from[i], q[i], f)!];
    // The outline draws itself between the snapped dots.
    final outline = ((_find.value - 0.45) / 0.55).clamp(0.0, 1.0);
    final marks = (1 - w).clamp(0.0, 1.0);

    final content = Stack(
      children: [
        // The whole photo (table, hand), fading out as the page straightens.
        if (s < 1)
          Positioned.fill(
            child: Transform(
              transform: transform ?? Matrix4.identity(),
              child: Stack(children: [_photo(g.photo, opacity: 1 - s)]),
            ),
          ),
        // The page itself, clipped to its corners as they move.
        Positioned.fill(
          child: ClipPath(
            clipper: _QuadClip(now),
            child: Transform(
              transform: transform ?? Matrix4.identity(),
              child: Stack(children: [_photo(g.photo)]),
            ),
          ),
        ),
        // The cleaned page, wiped in behind a soft light.
        if (widget.item.cleaned != null && w > 0)
          Positioned.fromRect(
            rect: g.page,
            child: ClipRect(
              child: Align(alignment: Alignment.centerLeft, widthFactor: w, child: _cleanedImage(g.page)),
            ),
          ),
        if (widget.item.cleaned != null && w > 0 && w < 1)
          Positioned(
            left: g.page.left + g.page.width * w - 14,
            top: g.page.top,
            height: g.page.height,
            width: 28,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: [Color(0x00FFF4D6), Color(0xE6FFF4D6), Color(0x00FFF4D6)]),
                boxShadow: [BoxShadow(color: Color(0x66FFC233), blurRadius: 18)],
              ),
            ),
          ),
        if (marks > 0) Positioned.fill(child: CustomPaint(painter: _Dots(dots, outline: outline, opacity: marks))),
        ..._sparkles(area),
      ],
    );
    if (k == 0) return content;
    // The finished page shrinks down into the strip.
    return Opacity(
      opacity: (1 - k * k).clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, area.height * 0.62 * k),
        child: Transform.scale(scale: 1 - 0.86 * k, child: content),
      ),
    );
  }

  List<Widget> _sparkles(Size area) {
    final t = _loop.value;
    Widget star(double x, double y, double size, double phase) {
      final o = (0.35 + 0.65 * (0.5 + 0.5 * math.sin((t + phase) * math.pi * 2))).clamp(0.0, 1.0);
      return Positioned(
        left: x * area.width - size / 2,
        top: y * area.height - size / 2,
        child: Opacity(opacity: o, child: CustomPaint(size: Size.square(size), painter: const _Star())),
      );
    }

    return [star(0.93, 0.18, 14, 0), star(0.95, 0.52, 22, 0.35), star(0.1, 0.92, 12, 0.6), star(0.03, 0.3, 8, 0.15)];
  }

  static Rect _contain(Size content, Rect box) {
    final scale = math.min(box.width / content.width, box.height / content.height);
    final w = content.width * scale;
    final h = content.height * scale;
    return Rect.fromLTWH(box.left + (box.width - w) / 2, box.top + (box.height - h) / 2, w, h);
  }
}

class _QuadClip extends CustomClipper<Path> {
  _QuadClip(this.points);
  final List<Offset> points;

  @override
  Path getClip(Size size) => Path()..addPolygon(points, true);

  @override
  bool shouldReclip(_QuadClip old) => old.points != points;
}

/// The four yellow corner dots and the thin outline drawn between them
/// ([outline]: how much of it, 0..1).
class _Dots extends CustomPainter {
  _Dots(this.at, {required this.outline, required this.opacity});
  final List<Offset> at;
  final double outline;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final a = (opacity * 255).round();
    if (outline > 0) {
      final path = Path()..addPolygon(at, true);
      final line = Paint()
        ..color = AppColors.amber.withAlpha((a * 0.9).round())
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round;
      for (final m in path.computeMetrics()) {
        canvas.drawPath(m.extractPath(0, m.length * outline), line);
      }
    }
    final glow = Paint()
      ..color = AppColors.amber.withAlpha((a * 0.35).round())
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6);
    final dot = Paint()..color = AppColors.amber.withAlpha(a);
    final rim = Paint()
      ..color = Colors.white.withAlpha((a * 0.9).round())
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final p in at) {
      canvas
        ..drawCircle(p, 11, glow)
        ..drawCircle(p, 6.5, dot)
        ..drawCircle(p, 6.5, rim);
    }
  }

  @override
  bool shouldRepaint(_Dots old) => old.at != at || old.outline != outline || old.opacity != opacity;
}

/// A small four-point sparkle.
class _Star extends CustomPainter {
  const _Star();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.width / 2;
    final k = r * 0.18;
    final path = Path()
      ..moveTo(c.dx, c.dy - r)
      ..quadraticBezierTo(c.dx + k, c.dy - k, c.dx + r, c.dy)
      ..quadraticBezierTo(c.dx + k, c.dy + k, c.dx, c.dy + r)
      ..quadraticBezierTo(c.dx - k, c.dy + k, c.dx - r, c.dy)
      ..quadraticBezierTo(c.dx - k, c.dy - k, c.dx, c.dy - r)
      ..close();
    canvas.drawPath(path, Paint()..color = const Color(0xFFFFD45C));
  }

  @override
  bool shouldRepaint(_Star old) => false;
}
