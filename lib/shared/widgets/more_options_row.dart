import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/shared/widgets/app_icon.dart';
import 'package:flash_dox/shared/widgets/app_icons.dart';
import 'package:flutter/material.dart';

/// Round 11d (design ShareMore): "More options ›" with a one-line summary
/// of the current settings ("A4 · Standard quality · no size limit"). The
/// same row on every share and print screen; it opens a sheet.
class MoreOptionsRow extends StatelessWidget {
  const MoreOptionsRow({required this.summary, required this.onTap, super.key, this.title});

  final String summary;
  final VoidCallback onTap;

  /// Defaults to "More options".
  final String? title;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.fromLTRB(16, Space.x2, 12, Space.x2),
          decoration: BoxDecoration(
            border: Border.all(color: c.borderStrong),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title ?? context.l10n.shareMoreOptions, style: context.text.titleSmall?.copyWith(fontSize: 15, fontWeight: FontWeight.w800)),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: context.text.bodySmall?.copyWith(color: c.muted),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: Space.x2),
              AppIcon(AppIcons.chevronRight, size: 18, color: c.muted),
            ],
          ),
        ),
      ),
    );
  }
}
