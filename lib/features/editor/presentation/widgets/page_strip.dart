import 'dart:async';

import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';

/// Horizontal strip of numbered page thumbnails with the selected one
/// ringed. [trailing] sits after the last page (e.g. the "add pages" tile).
class PageStrip extends StatelessWidget {
  const PageStrip({
    required this.pages,
    required this.index,
    required this.onSelect,
    required this.pathOf,
    super.key,
    this.cacheKeyOf,
    this.onLongPress,
    this.onReorder,
    this.onHold,
    this.checkedOf,
    this.trailing,
    this.dotOf,
    this.busyOf,
    this.size = 52,
  });

  final List<ScanPage> pages;
  final int index;
  final ValueChanged<int> onSelect;
  final String? Function(ScanPage) pathOf;
  final Object? Function(ScanPage)? cacheKeyOf;
  final VoidCallback? onLongPress;

  /// When set, thumbnails can be long-pressed and dragged to reorder; the
  /// callback receives the page ids in their new order.
  final ValueChanged<List<String>>? onReorder;

  /// A page held without being dragged (round 11, P0-13: starts selecting).
  final ValueChanged<int>? onHold;

  /// Selecting: each page shows a check box, ticked when this is true; taps
  /// go to [onSelect] and nothing can be dragged.
  final bool Function(ScanPage)? checkedOf;

  /// v1.4 B2-2: a small yellow dot on a page Flash Magic wasn't sure about,
  /// and, on a page still being finished, a thin moving line along its
  /// bottom and a soft shimmer (v1.4 B21-2: no spinner).
  final bool Function(ScanPage)? dotOf;
  final bool Function(ScanPage)? busyOf;
  final Widget? trailing;
  final double size;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final h = size * 68 / 52;
    Widget thumb(int i, {VoidCallback? onLongPress}) {
      final t = PageThumb(
        path: pathOf(pages[i]),
        number: i + 1,
        selected: checkedOf == null && i == index,
        size: size,
        cacheKey: cacheKeyOf?.call(pages[i]),
        semanticLabel: l.pageOfTotal(i + 1, pages.length),
        onTap: () => onSelect(i),
        onLongPress: onLongPress,
      );
      final checked = checkedOf?.call(pages[i]);
      final c = context.colors;
      if (checked == null) {
        final dot = dotOf?.call(pages[i]) ?? false;
        final busy = busyOf?.call(pages[i]) ?? false;
        if (!dot && !busy) return t;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            t,
            if (busy)
              Positioned.fill(
                child: IgnorePointer(child: _Finishing(key: ValueKey('finishing-${pages[i].id}'), color: c.accent)),
              ),
            if (dot)
              Positioned(
                top: -3,
                right: -3,
                child: IgnorePointer(
                  child: Container(
                    key: ValueKey('check-dot-${pages[i].id}'),
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: c.accent,
                      border: Border.all(color: c.bg, width: 2),
                    ),
                  ),
                ),
              ),
          ],
        );
      }
      return Stack(
        clipBehavior: Clip.none,
        children: [
          t,
          Positioned(
            top: 3,
            right: 3,
            child: IgnorePointer(
              child: Container(
                width: 20,
                height: 20,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: checked ? c.accent : Colors.black.withValues(alpha: 0.35),
                  border: Border.all(color: checked ? c.accent : Colors.white, width: 1.5),
                ),
                child: checked ? Icon(Icons.check_rounded, size: 14, color: c.onAccent) : null,
              ),
            ),
          ),
        ],
      );
    }

    if (onReorder != null && pages.length > 1 && checkedOf == null) {
      return SizedBox(
        height: h + 12,
        child: ReorderableListView.builder(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: Space.x4),
          buildDefaultDragHandles: false,
          proxyDecorator: (child, _, __) => Material(color: Colors.transparent, child: child),
          footer: trailing == null
              ? null
              : Padding(
                  padding: const EdgeInsets.only(left: 10),
                  child: Align(alignment: Alignment.topCenter, child: trailing),
                ),
          itemCount: pages.length,
          onReorder: (o, n) {
            // Held but not moved: not a reorder.
            if (n == o || n == o + 1) {
              onHold?.call(o);
              return;
            }
            if (n > o) n--;
            final ids = pages.map((p) => p.id).toList();
            final id = ids.removeAt(o);
            ids.insert(n, id);
            onReorder!(ids);
          },
          itemBuilder: (context, i) => Padding(
            key: ValueKey(pages[i].id),
            padding: EdgeInsets.only(right: i == pages.length - 1 ? 0 : 10),
            child: ReorderableDelayedDragStartListener(
              index: i,
              child: Align(alignment: Alignment.topCenter, child: thumb(i)),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      // Room for the number badge hanging below each thumb.
      height: h + 12,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: Space.x4),
        itemCount: pages.length + (trailing == null ? 0 : 1),
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (context, i) {
          if (i == pages.length) return Align(alignment: Alignment.topCenter, child: trailing);
          return Align(
            alignment: Alignment.topCenter,
            child: thumb(i, onLongPress: onHold != null && checkedOf == null ? () => onHold!(i) : onLongPress),
          );
        },
      ),
    );
  }
}

/// v1.4 B21-2: a page still being finished: its cropped photo shows
/// through a soft moving shimmer, with a thin progress line at the bottom.
/// Reduce Motion: the line only, still.
class _Finishing extends StatefulWidget {
  const _Finishing({required this.color, super.key});

  final Color color;

  @override
  State<_Finishing> createState() => _FinishingState();
}

class _FinishingState extends State<_Finishing> with SingleTickerProviderStateMixin {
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
    final still = MediaQuery.disableAnimationsOf(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.sm),
      child: AnimatedBuilder(
        animation: _t,
        builder: (context, _) {
          final x = _t.value;
          return Stack(
            fit: StackFit.expand,
            children: [
              if (!still)
                DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment(-2 + 4 * x, -1),
                      end: Alignment(-1 + 4 * x, 1),
                      colors: const [Color(0x00FFFFFF), Color(0x59FFFFFF), Color(0x00FFFFFF)],
                    ),
                  ),
                ),
              Align(
                alignment: Alignment.bottomLeft,
                child: SizedBox(
                  height: 3,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final w = box.maxWidth * 0.4;
                      return Stack(
                        children: [
                          Container(color: widget.color.withAlpha(50)),
                          Positioned(
                            left: still ? 0 : -w + (box.maxWidth + w) * x,
                            width: still ? box.maxWidth * 0.5 : w,
                            top: 0,
                            bottom: 0,
                            child: ColoredBox(color: widget.color),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
