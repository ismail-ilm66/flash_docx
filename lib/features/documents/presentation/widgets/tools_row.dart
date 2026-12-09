import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';

/// One Home › Tools entry.
class HomeTool {
  const HomeTool({required this.icon, required this.label, required this.onTap, this.badge});

  final AppIcons icon;
  final String label;
  final VoidCallback onTap;

  /// Update 2, U2-18: "NEW", on the tile's corner.
  final String? badge;
}

/// Home › Tools (round 4, feature 1): a 2-column grid of compact tiles.
class ToolsRow extends StatelessWidget {
  const ToolsRow({required this.tools, super.key, this.onAll});

  final List<HomeTool> tools;

  /// Update 2, U2-18: "All tools ›" on the title's line.
  final VoidCallback? onAll;

  @override
  Widget build(BuildContext context) {
    final rows = <List<HomeTool>>[
      for (var i = 0; i < tools.length; i += 2) tools.sublist(i, (i + 2).clamp(0, tools.length)),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: Text(context.l10n.homeTools, style: context.text.titleLarge?.copyWith(fontSize: 17))),
            if (onAll != null)
              TextButton(
                onPressed: onAll,
                style: TextButton.styleFrom(minimumSize: const Size(Sizes.tap, Sizes.tap), padding: const EdgeInsets.symmetric(horizontal: Space.x2)),
                child: Text('${context.l10n.homeAllTools} ›'),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _ToolTile(tool: row[0])),
              const SizedBox(width: 10),
              Expanded(child: row.length > 1 ? _ToolTile(tool: row[1]) : const SizedBox()),
            ],
          ),
        ],
      ],
    );
  }
}

class _ToolTile extends StatelessWidget {
  const _ToolTile({required this.tool});

  final HomeTool tool;

  static final _radius = BorderRadius.circular(14);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tile = Semantics(
      button: true,
      label: tool.badge == null ? tool.label : '${tool.label}, ${tool.badge}',
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(borderRadius: _radius, side: BorderSide(color: c.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tool.onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: Space.x2),
              child: Row(
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: c.accentSoft, borderRadius: BorderRadius.circular(10)),
                    alignment: Alignment.center,
                    child: AppIcon(tool.icon, size: 18, color: c.accentText),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FitText(
                      tool.label,
                      textAlign: TextAlign.start,
                      style: context.text.labelLarge?.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                  ),

                ],
              ),
            ),
          ),
        ),
      ),
    );
    final badge = tool.badge;
    if (badge == null) return tile;
    // Update 2, U2-18: on the corner, so the label keeps its width at the
    // largest font.
    return Stack(
      clipBehavior: Clip.none,
      children: [
        tile,
        Positioned(
          top: -6,
          right: 8,
          child: ExcludeSemantics(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              decoration: BoxDecoration(color: c.accent, borderRadius: BorderRadius.circular(6)),
              child: Text(
                badge,
                textScaler: TextScaler.noScaling,
                style: context.text.labelSmall?.copyWith(fontSize: 10, fontWeight: FontWeight.w800, color: c.onAccent, letterSpacing: 0.4),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
