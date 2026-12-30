import 'dart:async';

import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flutter/material.dart';

/// v1.5 Build 2.4.17: placeholder rows shaped like a DocumentTile
/// (thumbnail, title, meta line) with a soft light sweeping across them,
/// while Home's document list loads (it was blank). Reduce Motion: the
/// rows only, still.
class DocumentListSkeleton extends StatefulWidget {
  const DocumentListSkeleton({super.key, this.rows = 6});

  final int rows;

  @override
  State<DocumentListSkeleton> createState() => _DocumentListSkeletonState();
}

class _DocumentListSkeletonState extends State<DocumentListSkeleton> with SingleTickerProviderStateMixin {
  late final _t = AnimationController(vsync: this, duration: const Duration(milliseconds: 1300));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _t.stop();
    } else if (!_t.isAnimating) {
      unawaited(_t.repeat());
    }
  }

  @override
  void dispose() {
    _t.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final still = MediaQuery.disableAnimationsOf(context);
    final rows = Column(
      children: [
        for (var i = 0; i < widget.rows; i++) _SkeletonRow(index: i, fill: c.surface2, border: c.border),
      ],
    );
    return Semantics(
      label: context.l10n.homeLoading,
      liveRegion: true,
      child: ExcludeSemantics(
        child: still
            ? rows
            : AnimatedBuilder(
                animation: _t,
                child: rows,
                builder: (context, child) {
                  final x = _t.value;
                  return ShaderMask(
                    blendMode: BlendMode.srcATop,
                    shaderCallback: (rect) => LinearGradient(
                      begin: Alignment(-2.2 + 4.4 * x, -0.3),
                      end: Alignment(-1.2 + 4.4 * x, 0.3),
                      colors: [c.surface2, Color.lerp(c.surface2, c.bg, 0.65)!, c.surface2],
                      stops: const [0.2, 0.5, 0.8],
                    ).createShader(rect),
                    child: child,
                  );
                },
              ),
      ),
    );
  }
}

class _SkeletonRow extends StatelessWidget {
  const _SkeletonRow({required this.index, required this.fill, required this.border});

  final int index;
  final Color fill;
  final Color border;

  @override
  Widget build(BuildContext context) {
    // Titles of different lengths, so the rows don't look stamped.
    const titleWidths = [0.62, 0.48, 0.70, 0.55, 0.40, 0.66];
    final tw = titleWidths[index % titleWidths.length];
    Widget bar(double widthFactor, double height) => FractionallySizedBox(
      alignment: Alignment.centerLeft,
      widthFactor: widthFactor,
      child: Container(
        height: height,
        decoration: BoxDecoration(color: fill, borderRadius: BorderRadius.circular(height / 2)),
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: border))),
      child: Row(
        children: [
          Container(width: 52, height: 64, decoration: BoxDecoration(color: fill, borderRadius: Radii.smR)),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(tw, 13),
                const SizedBox(height: 10),
                bar(0.38, 10),
              ],
            ),
          ),
          const SizedBox(width: Space.x5),
        ],
      ),
    );
  }
}
