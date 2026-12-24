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
const _tick = Color(0xFF34C47C);

/// v1.4 B2-2: Flash Magic's working screen. Each page plays its real steps:
/// the corner brackets glide onto the corners found, the photo straightens
/// (the real quad to the page, on the GPU), a glowing line wipes the
/// cleaned page in, and it flies down into the strip. At most 0.3 s per page
/// once its work is done; Reduce Motion: pages simply switch.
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final cubit = context.read<MagicRunCubit>()
      ..reveal = (i) {
        // Never waits long: a card that isn't drawn (the app in the
        // background) doesn't hold the run.
        final done = _revealed.putIfAbsent(i, Completer.new);
        return done.future.timeout(const Duration(milliseconds: 450), onTimeout: () {});
      };
    unawaited(cubit.start());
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
            final step = item?.step ?? MagicStep.edges;
            final line = saving
                ? l.magicStepPdf
                : s.slow
                ? l.magicSlow
                : switch (step) {
                    MagicStep.edges => l.magicStepEdges,
                    MagicStep.straighten => l.magicStepStraighten,
                    MagicStep.clean || MagicStep.done => l.magicStepClean(s.current + 1),
                  };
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
                            child: item == null
                                ? const SizedBox.expand()
                                : _MagicCard(
                                    key: ValueKey(s.current),
                                    item: item,
                                    still: still,
                                    onRevealed: () => _revealed.putIfAbsent(s.current, Completer.new).complete(),
                                  ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.x6),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              line,
                              maxLines: 1,
                              style: context.text.headlineSmall?.copyWith(fontSize: 26, fontWeight: FontWeight.w800, color: _ink),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        SizedBox(
                          height: 20,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              if (!saving && step.index >= MagicStep.straighten.index) _Tick(l.magicTickEdges),
                              if (!saving && step.index >= MagicStep.clean.index) ...[
                                const SizedBox(width: Space.x4),
                                _Tick(l.magicTickStraight),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: Space.x5),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: Space.x8),
                          child: _SegmentBar(total: s.total, current: s.current, fill: saving ? 1 : _fillOf(step), still: still),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          l.magicPageOf(math.min(s.current + 1, s.total), s.total),
                          style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w600, color: _muted),
                        ),
                        const SizedBox(height: Space.x5),
                        _Strip(items: s.items, current: s.current),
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

  static double _fillOf(MagicStep s) => switch (s) {
    MagicStep.edges => 0.1,
    MagicStep.straighten => 0.4,
    MagicStep.clean => 0.7,
    MagicStep.done => 1,
  };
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

class _Tick extends StatelessWidget {
  const _Tick(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      const AppIcon(AppIcons.check, size: 14, color: _tick),
      const SizedBox(width: 5),
      Text(text, style: context.text.bodySmall?.copyWith(fontWeight: FontWeight.w600, color: _muted)),
    ],
  );
}

/// One segment per page (a plain bar past 24 pages); the current one fills
/// from its step.
class _SegmentBar extends StatelessWidget {
  const _SegmentBar({required this.total, required this.current, required this.fill, required this.still});

  final int total;
  final int current;
  final double fill;
  final bool still;

  @override
  Widget build(BuildContext context) {
    Widget seg(double f) => ClipRRect(
      borderRadius: BorderRadius.circular(2),
      child: SizedBox(
        height: 4,
        child: Stack(
          fit: StackFit.expand,
          children: [
            const ColoredBox(color: _slot),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: f.clamp(0, 1),
              child: const ColoredBox(color: AppColors.amber),
            ),
          ],
        ),
      ),
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: fill),
      duration: still ? Duration.zero : Motion.fast,
      builder: (context, f, _) {
        if (total > 24) return seg((current + f) / total);
        return Row(
          children: [
            for (var i = 0; i < total; i++) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(child: seg(i < current ? 1 : i == current ? f : 0)),
            ],
          ],
        );
      },
    );
  }
}

/// Done pages white (their thumbnails), the current one outlined in yellow,
/// the rest dark.
class _Strip extends StatefulWidget {
  const _Strip({required this.items, required this.current});

  final List<MagicItem> items;
  final int current;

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
            final current = i == widget.current;
            final done = i < widget.current && !m.dropped;
            final path = done ? (m.thumb ?? m.cleaned) : current ? m.photo : null;
            return AnimatedContainer(
              duration: Motion.fast,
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
          },
        ),
      ),
    );
  }
}

/// The large page card and its brackets for one page. Its four short
/// animations follow the real steps; together at most 0.3 s.
class _MagicCard extends StatefulWidget {
  const _MagicCard({required this.item, required this.still, required this.onRevealed, super.key});

  final MagicItem item;
  final bool still;
  final VoidCallback onRevealed;

  @override
  State<_MagicCard> createState() => _MagicCardState();
}

class _MagicCardState extends State<_MagicCard> with TickerProviderStateMixin {
  late final _glide = AnimationController(vsync: this, duration: _d(70));
  late final _straighten = AnimationController(vsync: this, duration: _d(80));
  late final _wipe = AnimationController(vsync: this, duration: _d(100));
  late final _fly = AnimationController(vsync: this, duration: _d(50));

  /// The brackets breathe and the sparkles twinkle (not with Reduce
  /// Motion).
  late final _loop = AnimationController(vsync: this, duration: const Duration(milliseconds: 1600));

  bool _busy = false;
  bool _revealed = false;

  Duration _d(int ms) => widget.still ? Duration.zero : Duration(milliseconds: ms);

  @override
  void initState() {
    super.initState();
    if (!widget.still) unawaited(_loop.repeat(reverse: true));
    WidgetsBinding.instance.addPostFrameCallback((_) => _advance());
  }

  @override
  void didUpdateWidget(_MagicCard old) {
    super.didUpdateWidget(old);
    _advance();
  }

  @override
  void dispose() {
    for (final c in [_glide, _straighten, _wipe, _fly, _loop]) {
      c.dispose();
    }
    super.dispose();
  }

  void _play(AnimationController c) {
    _busy = true;
    c.forward().whenComplete(() {
      _busy = false;
      if (mounted) _advance();
    });
  }

  /// The next animation whose step has really ended.
  void _advance() {
    if (_busy || !mounted) return;
    final it = widget.item;
    final step = it.step.index;
    if (!_glide.isCompleted) {
      if (step >= MagicStep.straighten.index && it.page != null) _play(_glide);
      return;
    }
    if (!_straighten.isCompleted) {
      if (step >= MagicStep.clean.index) _play(_straighten);
      return;
    }
    if (!_wipe.isCompleted) {
      if (it.step != MagicStep.done) return;
      if (it.cleaned == null || widget.still) {
        _wipe.value = 1;
      } else {
        _play(_wipe);
        return;
      }
    }
    if (!_fly.isCompleted) {
      if (widget.still) {
        _fly.value = 1;
      } else {
        _play(_fly);
        return;
      }
    }
    if (!_revealed) {
      _revealed = true;
      widget.onRevealed();
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: Listenable.merge([_glide, _straighten, _wipe, _fly, _loop]),
        builder: (context, _) => _paint(Size(box.maxWidth, box.maxHeight)),
      ),
    );
  }

  Widget _paint(Size area) {
    final it = widget.item;
    final page = it.page;
    final quad = page?.edits.crop ?? Quad.full();
    final photoSize = it.photoSize ?? const Size(3, 4);
    // Room for the brackets around the card.
    const pad = 22.0;
    final inner = Rect.fromLTWH(pad, pad, area.width - 2 * pad, area.height - 2 * pad);
    final photoRect = _contain(photoSize, inner);
    final q = [for (final p in quad.points) Offset(photoRect.left + p.x * photoRect.width, photoRect.top + p.y * photoRect.height)];
    // The page's own shape, from its corners on the photo.
    final pw = ((q[1] - q[0]).distance + (q[2] - q[3]).distance) / 2;
    final ph = ((q[3] - q[0]).distance + (q[2] - q[1]).distance) / 2;
    final pageRect = _contain(Size(math.max(pw, 1), math.max(ph, 1)), inner);
    final r = [pageRect.topLeft, pageRect.topRight, pageRect.bottomRight, pageRect.bottomLeft];

    final g = Curves.easeOutCubic.transform(_glide.value);
    final s = Curves.easeInOutCubic.transform(_straighten.value);
    final w = Curves.easeInOut.transform(_wipe.value);
    final f = Curves.easeInCubic.transform(_fly.value);
    final turned = (page?.edits.quarterTurns ?? 0) % 4 != 0;

    // Where the page's corners are now: the photo's quad, moving to the
    // page rectangle as it straightens.
    final now = [for (var i = 0; i < 4; i++) Offset.lerp(q[i], r[i], turned ? 1 : s)!];
    final transform = turned || s == 0 ? null : homography(q, now);
    // The brackets: from the card's corners onto the corners found, then
    // with the page.
    final breathe = widget.still ? 0.0 : _loop.value * 3;
    final out = 10 + breathe;
    final cardCorners = [for (var i = 0; i < 4; i++) r[i] + _outward(i) * out];
    final bracketAt = [for (var i = 0; i < 4; i++) Offset.lerp(cardCorners[i], _straighten.value > 0 ? now[i] + _outward(i) * (out * s) : q[i], _straighten.value > 0 ? 1 : g)!];

    Widget photo(double opacity) => Positioned.fromRect(
      rect: photoRect,
      child: Opacity(
        opacity: opacity,
        child: it.photo == null ? const ColoredBox(color: _slot) : Image.file(File(it.photo!), fit: BoxFit.fill, cacheWidth: 600, gaplessPlayback: true, errorBuilder: (_, _, _) => const ColoredBox(color: _slot)),
      ),
    );

    final straightened = s >= 1 || turned;
    final card = Stack(
      children: [
        // The photo around the page, fading as the page straightens.
        if (!straightened && page != null)
          Positioned.fill(
            child: Transform(
              transform: transform ?? Matrix4.identity(),
              child: Stack(children: [photo(0.35 * (1 - s))]),
            ),
          ),
        // The page itself (clipped to its corners as they move).
        if (page != null)
          Positioned.fill(
            child: ClipPath(
              clipper: _QuadClip(now),
              child: turned
                  ? Stack(children: [Positioned.fromRect(rect: pageRect, child: const ColoredBox(color: Colors.white))])
                  : Transform(
                      transform: transform ?? Matrix4.identity(),
                      child: Stack(children: [photo(1)]),
                    ),
            ),
          )
        else
          Positioned.fromRect(rect: pageRect, child: DecoratedBox(decoration: BoxDecoration(color: _slot, borderRadius: BorderRadius.circular(4)))),
        // The cleaned page, wiped in behind a glowing line.
        if (it.cleaned != null && w > 0)
          Positioned.fromRect(
            rect: pageRect,
            child: ClipRect(
              child: Align(
                alignment: Alignment.centerLeft,
                widthFactor: w,
                child: Image.file(File(it.cleaned!), width: pageRect.width, height: pageRect.height, fit: BoxFit.fill, cacheWidth: 600, gaplessPlayback: true),
              ),
            ),
          ),
        if (it.cleaned != null && w > 0 && w < 1)
          Positioned(
            left: pageRect.left + pageRect.width * w - 1.5,
            top: pageRect.top - 6,
            height: pageRect.height + 12,
            width: 3,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                color: Color(0xFFFFE9A8),
                boxShadow: [BoxShadow(color: Color(0xCCFFC233), blurRadius: 14, spreadRadius: 2)],
              ),
            ),
          ),
        // The four yellow corner brackets of the FD logo.
        Positioned.fill(child: CustomPaint(painter: _Brackets(bracketAt))),
        if (!widget.still) ..._sparkles(area),
      ],
    );
    if (f == 0) return card;
    // The finished page flies down into the strip.
    return Opacity(
      opacity: 1 - f,
      child: Transform.translate(
        offset: Offset(0, area.height * 0.55 * f),
        child: Transform.scale(scale: 1 - 0.8 * f, child: card),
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

  static Offset _outward(int corner) => switch (corner) {
    0 => const Offset(-1, -1),
    1 => const Offset(1, -1),
    2 => const Offset(1, 1),
    _ => const Offset(-1, 1),
  };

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

/// L-shaped brackets at the four corners, opening inward.
class _Brackets extends CustomPainter {
  _Brackets(this.at);
  final List<Offset> at;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xC7FFC233)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const arm = 34.0;
    const dirs = [(1.0, 1.0), (-1.0, 1.0), (-1.0, -1.0), (1.0, -1.0)];
    for (var i = 0; i < 4; i++) {
      final p = at[i];
      final (dx, dy) = dirs[i];
      canvas.drawPath(
        Path()
          ..moveTo(p.dx + dx * arm, p.dy)
          ..lineTo(p.dx, p.dy)
          ..lineTo(p.dx, p.dy + dy * arm),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Brackets old) => old.at != at;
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
