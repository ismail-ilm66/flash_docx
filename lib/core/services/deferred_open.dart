import 'dart:async';
import 'dart:convert';

import 'package:flash_dox/core/services/firebase_services.dart';
import 'package:flash_dox/core/services/share_in_service.dart';
import 'package:flash_dox/core/services/shortcut_service.dart';
import 'package:flash_dox/features/pdf/data/pdf_inbox.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The source apps grant temporary URI access. Android has already copied the
/// files locally. Keep those paths across the process restart caused by Play.
abstract final class DeferredOpen {
  static const _shortcut = 'update_pending_shortcut';
  static const _pdf = 'update_pending_pdf';
  static const _images = 'update_pending_images';

  static Future<void> storeShortcut(String id) async {
    await (await SharedPreferences.getInstance()).setString(_shortcut, id);
  }

  static Future<void> storePdf(InboxDrop drop) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _pdf,
      jsonEncode({
        'merge': drop.merge,
        'files': [
          for (final f in drop.files)
            {'path': f.path, 'name': f.name, 'error': f.error?.name},
        ],
      }),
    );
  }

  static Future<void> storeImages(List<String> paths) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_images, [
      ...?prefs.getStringList(_images),
      ...paths,
    ]);
  }

  static Future<void> captureColdStart(ShareInService images) async {
    final shortcut = await ShortcutService.initial();
    if (shortcut != null) await storeShortcut(shortcut);
    final pdf = await PdfInbox.initial();
    if (pdf != null) await storePdf(pdf);
    final paths = await images.initialShare();
    if (paths.isNotEmpty) await storeImages(paths);
  }

  static Future<String?> takeShortcut() async {
    final prefs = await SharedPreferences.getInstance();
    final id = prefs.getString(_shortcut);
    if (id != null) await prefs.remove(_shortcut);
    return id;
  }

  static Future<InboxDrop?> takePdf() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_pdf);
    if (raw == null) return null;
    await prefs.remove(_pdf);
    final data = jsonDecode(raw) as Map<String, dynamic>;
    final files = (data['files'] as List).cast<Map<String, dynamic>>();
    return (
      merge: data['merge'] == true,
      files: [
        for (final f in files)
          (
            path: f['path'] as String,
            name: f['name'] as String,
            error: f['error'] == null
                ? null
                : PdfError.fromCode(f['error'] as String),
          ),
      ],
    );
  }

  static Future<List<String>> takeImages() async {
    final prefs = await SharedPreferences.getInstance();
    final files = prefs.getStringList(_images);
    if (files != null) await prefs.remove(_images);
    return files ?? const [];
  }

  static Future<void> waitForAccess() async {
    final services = FirebaseServices.instance;
    if (services.updateRequired) {
      final released = Completer<void>();
      void changed() {
        if (!services.updateRequired && !released.isCompleted) {
          released.complete();
        }
      }

      services.addListener(changed);
      await released.future;
      services.removeListener(changed);
    }
  }
}
