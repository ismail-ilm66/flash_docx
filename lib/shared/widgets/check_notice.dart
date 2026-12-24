import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/shared/widgets/app_icon.dart';
import 'package:flash_dox/shared/widgets/app_icons.dart';
import 'package:flutter/material.dart';

/// v1.4 B2-2: "Page 8 may need a quick look · tap Edit": one line on a
/// soft amber pill, shrinking (never cut) to fit.
class CheckNotice extends StatelessWidget {
  const CheckNotice({required this.text, super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: Space.x4, vertical: 9),
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: 0.16),
          borderRadius: Radii.pillR,
          border: Border.all(color: c.accent.withValues(alpha: 0.35)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(AppIcons.info, size: 16, color: c.accentText),
              const SizedBox(width: Space.x2),
              Text(
                text,
                maxLines: 1,
                style: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700, color: c.accentText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
