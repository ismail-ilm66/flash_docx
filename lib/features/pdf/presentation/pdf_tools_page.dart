import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/utils/bytes.dart';
import 'package:flash_dox/features/pdf/domain/pdf_input.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_navigation.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';

/// Update 2, U2-08: the PDF tools hub. "Open a PDF" on top (or the file
/// the viewer opened it with), then Organise · Protect & sign · Convert.
/// Every tool makes a new file.
class PdfToolsPage extends StatelessWidget {
  const PdfToolsPage({super.key, this.input});

  /// From the viewer's Tools: this file is already chosen.
  final PdfInput? input;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    Widget grid(List<(PdfTool, AppIcons, String)> tools) => LayoutBuilder(
          builder: (context, box) {
            // Three across, two at the largest font or a narrow screen.
            final cols = box.maxWidth < 330 || MediaQuery.textScalerOf(context).scale(1) > 1.4 ? 2 : 3;
            final w = (box.maxWidth - (cols - 1) * Space.x3) / cols;
            Widget tile((PdfTool, AppIcons, String) t) =>
                QuickActionTile(icon: t.$2, label: t.$3, maxLines: 2, onTap: () => openPdfTool(context, t.$1, input));
            return Column(
              children: [
                for (var r = 0; r < tools.length; r += cols)
                  Padding(
                    padding: EdgeInsets.only(top: r == 0 ? 0 : Space.x3),
                    child: IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = r; i < r + cols; i++) ...[
                            if (i > r) const SizedBox(width: Space.x3),
                            SizedBox(width: w, child: i < tools.length ? tile(tools[i]) : null),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        );
    final file = input;
    return AppScaffold(
      topBar: AppTopBar(title: l.pdfToolsTitle),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(Space.x4, Space.x2, Space.x4, Space.x8),
        children: [
          if (file == null)
            _Card(
              icon: AppIcons.fileOpen,
              title: l.pdfOpenCardTitle,
              body: l.pdfOpenCardBody,
              onTap: () => openPdfFromPhone(context),
            )
          else
            _Card(
              icon: AppIcons.pdf,
              title: file.name,
              body: file.pages > 0 ? l.pdfPagesAndSize(file.pages, formatBytes(file.size)) : l.pdfMetaPdf,
            ),
          const SizedBox(height: Space.x6),
          SectionLabel(l.pdfSectionOrganise, padding: const EdgeInsets.only(bottom: Space.x3)),
          grid([
            (PdfTool.merge, AppIcons.merge, l.pdfToolMerge),
            (PdfTool.split, AppIcons.split, l.pdfToolSplit),
            (PdfTool.pages, AppIcons.pages, l.pdfToolPageManager),
            (PdfTool.pageSize, AppIcons.pageSize, l.pdfToolPageSize),
          ]),
          const SizedBox(height: Space.x6),
          SectionLabel(l.pdfSectionProtect, padding: const EdgeInsets.only(bottom: Space.x3)),
          grid([
            (PdfTool.addPassword, AppIcons.lock, l.pdfToolAddPassword),
            (PdfTool.removePassword, AppIcons.unlock, l.pdfToolRemovePassword),
            (PdfTool.sign, AppIcons.signature, l.pdfToolSignPdf),
          ]),
          const SizedBox(height: Space.x6),
          SectionLabel(l.pdfSectionConvert, padding: const EdgeInsets.only(bottom: Space.x3)),
          grid([
            (PdfTool.toImages, AppIcons.image, l.pdfToolToImages),
            (PdfTool.toText, AppIcons.text, l.pdfToolToText),
            if (file == null) (PdfTool.imagesToPdf, AppIcons.gallery, l.pdfToolImagesToPdf),
          ]),
          const SizedBox(height: Space.x6),
          Text(l.pdfToolsFooter, textAlign: TextAlign.center, style: context.text.bodySmall?.copyWith(color: c.muted)),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.icon, required this.title, required this.body, this.onTap});

  final AppIcons icon;
  final String title;
  final String body;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Material(
      color: onTap == null ? c.surface : c.accentSoft,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.border)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(Space.x4),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: c.surface, borderRadius: BorderRadius.circular(12)),
                alignment: Alignment.center,
                child: AppIcon(icon, size: 24, color: c.accentText),
              ),
              const SizedBox(width: Space.x3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.text.titleMedium),
                    const SizedBox(height: 2),
                    Text(body, style: context.text.bodySmall?.copyWith(color: c.muted)),
                  ],
                ),
              ),
              if (onTap != null) AppIcon(AppIcons.chevronRight, color: c.muted),
            ],
          ),
        ),
      ),
    );
  }
}
