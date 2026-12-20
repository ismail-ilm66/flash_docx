import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/shared/widgets/app_icon.dart';
import 'package:flash_dox/shared/widgets/app_icons.dart';
import 'package:flutter/material.dart';

/// Page thumbnail: white page with a hairline border inside a 2 px ring
/// that lights up when selected, plus a number badge that hangs off the
/// bottom edge. Used on the viewer strip.
class PageThumb extends StatelessWidget {
  const PageThumb({
    required this.path,
    super.key,
    this.number,
    this.selected = false,
    this.onTap,
    this.onLongPress,
    this.size = 52,
    this.aspect = 52 / 68,
    this.cacheKey,
    this.semanticLabel,
  });

  final String? path;
  final int? number;
  final bool selected;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double size;
  final double aspect;
  final String? semanticLabel;

  /// Changes when the file at [path] is rewritten, to bust the image cache.
  final Object? cacheKey;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: onTap != null,
      selected: selected,
      label: semanticLabel,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: SizedBox(
          width: size,
          height: size / aspect,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: AnimatedContainer(
                  duration: Motion.fast,
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: selected ? c.accent : Colors.transparent, width: 2),
                  ),
                  child: PageImage(path: path, cacheKey: cacheKey, cacheWidth: (size * 2.5).round()),
                ),
              ),
              if (number != null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: -8,
                  child: Center(
                    child: Container(
                      constraints: const BoxConstraints(minWidth: 18),
                      height: 18,
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: selected ? c.accent : c.chip,
                        borderRadius: Radii.pillR,
                      ),
                      child: Text(
                        '$number',
                        style: context.text.labelSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          height: 1,
                          color: selected ? c.onAccent : c.text,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A page image on white paper with a hairline border; falls back to a
/// blank sheet while the file is missing.
class PageImage extends StatelessWidget {
  const PageImage({
    required this.path,
    super.key,
    this.cacheKey,
    this.cacheWidth,
    this.radius = 4,
    this.fit = BoxFit.cover,
    this.border = true,
  });

  final String? path;
  final Object? cacheKey;
  final int? cacheWidth;
  final double radius;
  final BoxFit fit;
  final bool border;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final file = path == null ? null : File(path!);
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(radius),
        border: border ? Border.all(color: c.isDark ? c.border : c.borderStrong) : null,
      ),
      clipBehavior: Clip.antiAlias,
      child: file != null && file.existsSync()
          // Round 11c (A7/A8): no key on the path, so a new image (the
          // thumbnail replacing the preview) swaps in without a blank frame.
          ? Image.file(
              file,
              fit: fit,
              cacheWidth: cacheWidth,
              gaplessPlayback: true,
            )
          : const _BlankPage(),
    );
  }
}

/// A page whose image is still being made (round 11b, J2): white with a
/// small ring, never a placeholder drawing. R2-16 §6.4: the ring shows for
/// 10 s at most; after that a "missing" mark (the image, if it comes later,
/// replaces it).
class _BlankPage extends StatefulWidget {
  const _BlankPage();

  /// How long the ring may show.
  static const maxRing = Duration(seconds: 10);

  @override
  State<_BlankPage> createState() => _BlankPageState();
}

class _BlankPageState extends State<_BlankPage> {
  Timer? _timer;
  bool _missing = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer(_BlankPage.maxRing, () {
      if (mounted) setState(() => _missing = true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        if (!w.isFinite || w < 16) return const SizedBox.expand();
        final d = (w * 0.28).clamp(10.0, 22.0);
        final c = context.colors;
        if (_missing) {
          return Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AppIcon(AppIcons.image, size: d, color: c.muted),
                if (w >= 120) ...[
                  const SizedBox(height: Space.x2),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: Space.x2),
                    child: Text(
                      context.l10n.pageImageMissing,
                      textAlign: TextAlign.center,
                      style: context.text.labelSmall?.copyWith(color: c.muted),
                    ),
                  ),
                ],
              ],
            ),
          );
        }
        return Center(
          child: SizedBox(
            width: d,
            height: d,
            child: CircularProgressIndicator(strokeWidth: 1.6, color: c.accent),
          ),
        );
      },
    );
  }
}

/// R2-01: on a page whose images are being made again (its crop is shown
/// meanwhile). Text only: never a spinner that could run forever.
class PreparingChip extends StatelessWidget {
  const PreparingChip({required this.label, super.key});

  final String label;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: Space.x3, vertical: 4),
      decoration: BoxDecoration(color: c.chip, borderRadius: Radii.pillR),
      child: Text(label, style: context.text.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
    );
  }
}
