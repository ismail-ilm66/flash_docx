import 'dart:async';

import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A PDF copied into cache: `path`, and `name` (the file's own name, no
/// ".pdf"), or the `error` that stopped the copy.
typedef InboxFile = ({String path, String name, PdfError? error});

/// PDFs handed to the app: `merge` when several were shared at once.
typedef InboxDrop = ({List<InboxFile> files, bool merge});

/// Update 2, U2-05 / U2-06: PDFs coming in, through the system picker or
/// from other apps ("Open with", Share). Kotlin copies each to cache at
/// once; the URI is never kept.
abstract final class PdfInbox {
  static const _channel = MethodChannel('com.swtnoa.flashdox/pdf_files');

  /// A big file (over 50 MB) is being copied after the picker closed.
  static final copying = ValueNotifier<bool>(false);
  static void Function(InboxDrop drop)? _onOpen;

  static InboxDrop? _parse(Object? raw) {
    if (raw is! Map) return null;
    final files = <InboxFile>[
      for (final f in (raw['files'] as List? ?? const []).cast<Map<dynamic, dynamic>>())
        (
          path: f['path'] as String? ?? '',
          name: f['name'] as String? ?? 'Document',
          error: f['error'] == null ? null : PdfError.fromCode(f['error'] as String),
        ),
    ];
    if (raw['failed'] == true && files.isEmpty) return (files: const [(path: '', name: '', error: PdfError.damaged)], merge: false);
    return (files: files, merge: raw['merge'] == true);
  }

  /// The PDFs the app was opened with (cold start), once.
  static Future<InboxDrop?> initial() async {
    try {
      return _parse(await _channel.invokeMethod<Object>('initial'));
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// PDFs shared while the app runs.
  static void listen(void Function(InboxDrop drop) onOpen) {
    _onOpen = onOpen;
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'open':
          final drop = _parse(call.arguments);
          if (drop != null) _onOpen?.call(drop);
        case 'copying':
          copying.value = true;
      }
      return null;
    });
  }

  /// Back from a PDF another app opened: to that app (U2-06).
  static Future<void> leave() async {
    try {
      await _channel.invokeMethod<bool>('leave');
    } on MissingPluginException {
      // Tests.
    } on PlatformException {
      // Stay.
    }
  }

  /// U2-05: the system picker (several files for Merge). Null when the
  /// user backs out.
  static Future<List<InboxFile>?> pick({bool multiple = false}) async {
    try {
      final drop = _parse(await _channel.invokeMethod<Object>('pick', {'multiple': multiple}));
      return drop?.files;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } finally {
      copying.value = false;
    }
  }
}
