import 'dart:async';
import 'dart:io';

import 'package:flash_dox/app/router/routes.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/features/editor/presentation/editor_args.dart';
import 'package:flash_dox/features/scanner/data/draft_service.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// "You have 5 unsaved pages · Open · Discard" (round 7 P0-3, round 11d
/// P0-26): a scan the app was closed, killed or crashed on. Shown on Home until it's continued or
/// discarded.
class DraftCard extends StatelessWidget {
  const DraftCard({required this.drafts, super.key});

  final DraftService drafts;

  Future<void> _continue(BuildContext context) async {
    final d = drafts.takePending();
    if (d == null) return;
    await context.push(Routes.adjust, extra: EditorArgs(pages: d.pages, mode: d.mode));
  }

  Future<void> _discard(BuildContext context, int count) async {
    if (await confirmDiscardScan(context, count)) unawaited(drafts.discard());
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ScanDraft?>(
      valueListenable: drafts.pending,
      builder: (context, draft, _) {
        if (draft == null) return const SizedBox.shrink();
        final c = context.colors;
        final l = context.l10n;
        final n = draft.pages.length;
        final first = draft.pages.isEmpty ? null : File(draft.pages.first.originalPath);
        // v1.5 (owner, 30 Dec: the round "Open" button looked odd): the first
        // page small on the left, the title and a line, then Discard and
        // Continue side by side at equal width, as Home's other cards.
        return Padding(
          padding: const EdgeInsets.only(bottom: Space.x4),
          child: Material(
            key: const ValueKey('draft-card'),
            color: c.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.border)),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.all(Space.x3),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 50,
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: c.border),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: first != null && first.existsSync()
                            ? Image.file(first, fit: BoxFit.cover, cacheWidth: 120, gaplessPlayback: true)
                            : Center(child: AppIcon(AppIcons.document, size: 18, color: c.accentText)),
                      ),
                      const SizedBox(width: Space.x3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              l.homeDraftTitle(n),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.titleSmall?.copyWith(fontWeight: FontWeight.w700, height: 1.2),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              l.homeDraftSubtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.text.bodySmall?.copyWith(color: c.muted),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Space.x3),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          key: const ValueKey('draft-discard'),
                          onPressed: () => _discard(context, n),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: c.danger,
                            side: BorderSide(color: c.border),
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            textStyle: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          child: FitText(l.discardScan, maxLines: 1),
                        ),
                      ),
                      const SizedBox(width: Space.x2),
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('draft-continue'),
                          onPressed: () => _continue(context),
                          style: FilledButton.styleFrom(
                            backgroundColor: c.accent,
                            foregroundColor: c.onAccent,
                            minimumSize: const Size(0, 44),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            textStyle: context.text.labelLarge?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          child: FitText(l.homeDraftContinue, maxLines: 1),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
