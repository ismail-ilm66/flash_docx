import 'dart:async';
import 'dart:math' as math;

import 'package:flash_dox/app/di/injection.dart';
import 'package:flash_dox/app/theme/app_tokens.dart';
import 'package:flash_dox/core/extensions/context_ext.dart';
import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flash_dox/features/pdf/presentation/pdf_job_sheet.dart';
import 'package:flash_dox/shared/widgets/widgets.dart';
import 'package:flutter/material.dart';

/// Update 2, U2-06 / U2-14: asks for [path]'s password and checks it with
/// the engine. A wrong one shakes the field and keeps the keyboard up.
/// Null when the user backs out. The password is never stored or logged.
Future<String?> askPdfPassword(
  BuildContext context,
  String path, {
  String? title,
  String? body,
  String? action,
}) {
  return AppBottomSheet.show<String>(
    context,
    builder: (_) => _PasswordSheet(path: path, title: title, body: body, action: action),
  );
}

class _PasswordSheet extends StatefulWidget {
  const _PasswordSheet({required this.path, this.title, this.body, this.action});

  final String path;
  final String? title;
  final String? body;
  final String? action;

  @override
  State<_PasswordSheet> createState() => _PasswordSheetState();
}

class _PasswordSheetState extends State<_PasswordSheet> with SingleTickerProviderStateMixin {
  final _field = TextEditingController();
  final _focus = FocusNode();
  late final _shake = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  bool _checking = false;
  String? _error;

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    _shake.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final pw = _field.text;
    if (pw.isEmpty || _checking) return;
    setState(() {
      _checking = true;
      _error = null;
    });
    try {
      await getIt<PdfEngine>().info(widget.path, password: pw);
      if (mounted) Navigator.of(context).pop(pw);
    } on PdfException catch (e) {
      if (!mounted) return;
      setState(() {
        _checking = false;
        _error = pdfErrorMessage(context, e.error);
      });
      if (e.error == PdfError.password) {
        unawaited(_shake.forward(from: 0));
        _field.selection = TextSelection(baseOffset: 0, extentOffset: _field.text.length);
        _focus.requestFocus();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AppBottomSheet(
      title: widget.title ?? l.pdfLockedTitle,
      subtitle: widget.body ?? l.pdfLockedBody,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AnimatedBuilder(
            animation: _shake,
            builder: (context, child) => Transform.translate(
              offset: Offset(math.sin(_shake.value * math.pi * 6) * 10 * (1 - _shake.value), 0),
              child: child,
            ),
            child: PasswordField(
              controller: _field,
              focusNode: _focus,
              autofocus: true,
              hint: l.pdfPasswordHint,
              error: _error,
              onSubmitted: (_) => _open(),
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
          ),
          const SizedBox(height: Space.x5),
          PrimaryButton(label: widget.action ?? l.pdfOpen, loading: _checking, onPressed: _open),
        ],
      ),
    );
  }
}

/// Update 2, U2-13: a new password, typed twice (at least 4 characters).
/// Null when the user backs out.
Future<String?> askNewPdfPassword(BuildContext context, {String? title, String? action}) {
  return AppBottomSheet.show<String>(context, builder: (_) => _NewPasswordSheet(title: title, action: action));
}

class _NewPasswordSheet extends StatefulWidget {
  const _NewPasswordSheet({this.title, this.action});

  final String? title;
  final String? action;

  @override
  State<_NewPasswordSheet> createState() => _NewPasswordSheetState();
}

class _NewPasswordSheetState extends State<_NewPasswordSheet> {
  final _a = TextEditingController();
  final _b = TextEditingController();
  bool _tried = false;

  @override
  void dispose() {
    _a.dispose();
    _b.dispose();
    super.dispose();
  }

  String? get _errorA => _tried && _a.text.length < 4 ? context.l10n.pdfPasswordTooShort : null;
  String? get _errorB => _tried && _a.text.length >= 4 && _a.text != _b.text ? context.l10n.pdfPasswordsDontMatch : null;

  void _done() {
    setState(() => _tried = true);
    if (_errorA != null || _errorB != null) return;
    Navigator.of(context).pop(_a.text);
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return AppBottomSheet(
      title: widget.title ?? l.pdfAddPasswordTitle,
      subtitle: l.pdfAddPasswordBody,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PasswordField(
            controller: _a,
            autofocus: true,
            hint: l.pdfPasswordHint,
            error: _errorA,
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.x3),
          PasswordField(
            controller: _b,
            hint: l.pdfConfirmPasswordHint,
            error: _errorB,
            onSubmitted: (_) => _done(),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: Space.x3),
          Text(l.pdfPasswordNote, style: context.text.bodySmall?.copyWith(color: context.colors.muted)),
          const SizedBox(height: Space.x5),
          PrimaryButton(label: widget.action ?? l.pdfAddPasswordTitle, onPressed: _done),
        ],
      ),
    );
  }
}

/// A password text field with a show / hide eye.
class PasswordField extends StatefulWidget {
  const PasswordField({
    required this.controller,
    required this.hint,
    super.key,
    this.focusNode,
    this.error,
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hint;
  final String? error;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _shown = false;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return TextField(
      controller: widget.controller,
      focusNode: widget.focusNode,
      autofocus: widget.autofocus,
      obscureText: !_shown,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: TextInputType.visiblePassword,
      textInputAction: TextInputAction.done,
      onSubmitted: widget.onSubmitted,
      onChanged: widget.onChanged,
      decoration: InputDecoration(
        hintText: widget.hint,
        errorText: widget.error,
        errorMaxLines: 2,
        suffixIcon: IconButton(
          tooltip: _shown ? l.pdfHidePassword : l.pdfShowPassword,
          icon: Icon(_shown ? Icons.visibility_off_rounded : Icons.visibility_rounded),
          onPressed: () => setState(() => _shown = !_shown),
        ),
      ),
    );
  }
}
