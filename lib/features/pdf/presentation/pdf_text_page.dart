import 'dart:io';

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/core/services/file_store.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PdfTextArgs {
  const PdfTextArgs({required this.title, required this.text});

  final String title;
  final String text;
}

/// Update 2, U2-15: a PDF's text, as on the scan Text screen: read-only
/// until Edit, then Copy all or share as .txt.
class PdfTextPage extends StatefulWidget {
  const PdfTextPage({required this.args, super.key});

  final PdfTextArgs args;

  @override
  State<PdfTextPage> createState() => _PdfTextPageState();
}

class _PdfTextPageState extends State<PdfTextPage> {
  late final _ctrl = TextEditingController(text: widget.args.text);
  final _focus = FocusNode();
  bool _editing = false;

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _edit() {
    setState(() => _editing = !_editing);
    _editing ? _focus.requestFocus() : _focus.unfocus();
  }

  Future<void> _copyAll() async {
    await Clipboard.setData(ClipboardData(text: _ctrl.text));
    if (mounted) context.showSnack(context.l10n.ocrCopied);
  }

  Future<void> _shareTxt() async {
    final f = File(getIt<FileStore>().exportPath('${PdfLibrary.safeName(widget.args.title)}.txt'));
    await f.writeAsString(_ctrl.text);
    await getIt<ShareService>().shareFiles([f], subject: widget.args.title);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final c = context.colors;
    final empty = _ctrl.text.trim().isEmpty;
    return AppScaffold(
      topBar: AppTopBar(title: l.ocrTitle, subtitle: widget.args.title),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Container(
              margin: const EdgeInsets.fromLTRB(Space.x5, Space.x2, Space.x5, 0),
              decoration: BoxDecoration(color: c.surface, borderRadius: Radii.lgR, border: Border.all(color: c.border)),
              padding: const EdgeInsets.symmetric(horizontal: Space.x4, vertical: 18),
              child: TextField(
                controller: _ctrl,
                focusNode: _focus,
                readOnly: !_editing,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: context.text.bodyLarge?.copyWith(fontSize: 15, height: 1.7),
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                  hintText: empty ? l.toTextEmpty : null,
                ),
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(Space.x5, 14, Space.x5, Space.x5),
              child: Row(
                children: [
                  Expanded(
                    child: SecondaryButton(
                      label: _editing ? l.commonDone : l.ocrEdit,
                      icon: AppIcons.edit,
                      height: 48,
                      dense: true,
                      filled: true,
                      onPressed: empty && !_editing ? null : _edit,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Semantics(
                      label: l.ocrShareTxt,
                      excludeSemantics: true,
                      button: true,
                      child: SecondaryButton(
                        label: l.ocrTxt,
                        icon: AppIcons.share,
                        height: 48,
                        dense: true,
                        filled: true,
                        onPressed: empty ? null : _shareTxt,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: PrimaryButton(label: l.ocrCopyAll, icon: AppIcons.copy, height: 48, dense: true, onPressed: empty ? null : _copyAll),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
