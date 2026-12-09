import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/shared/widgets/app_icon.dart';
import 'package:flash_dox/shared/widgets/app_icons.dart';
import 'package:flash_dox/shared/widgets/fit_text.dart';
import 'package:flutter/material.dart';

/// Home quick action: accent-tinted icon square over a label.
class QuickActionTile extends StatelessWidget {
  const QuickActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
    this.maxLines = 1,
  });

  final AppIcons icon;
  final String label;
  final VoidCallback onTap;

  /// Update 2, U2-08: the PDF hub's longer labels ("Remove password") take
  /// two lines; its rows keep their tiles the same height.
  final int maxLines;

  static final _radius = BorderRadius.circular(18);

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: c.surface,
        shape: RoundedRectangleBorder(
          borderRadius: _radius,
          side: BorderSide(color: c.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.x1,
              14,
              Space.x1,
              Space.x3,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: AppIcon(icon, size: 22, color: c.accentText),
                ),
                const SizedBox(height: Space.x2),
                // One line, shrunk to fit: a label wrapping at a large font
                // would put the four tiles out of line (round 5, P1-1).
                Builder(
                  builder: (context) {
                    final labelStyle = context.text.labelLarge?.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    );
                    final text = FitText(label, maxLines: maxLines, style: labelStyle);
                    if (maxLines == 1) return text;
                    // Room for [maxLines] lines however many the label takes.
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        Visibility(
                          visible: false,
                          maintainSize: true,
                          maintainAnimation: true,
                          maintainState: true,
                          child: Text(List.filled(maxLines, 'A').join('\n'), maxLines: maxLines, style: labelStyle),
                        ),
                        text,
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
