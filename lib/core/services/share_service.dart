import 'dart:io';

import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/perf/perf_log.dart';
import 'package:flash_dox/core/services/review_prompt.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:fpdart/fpdart.dart';
import 'package:injectable/injectable.dart';
import 'package:share_plus/share_plus.dart';

@lazySingleton
class ShareService {
  ShareService(this._share);

  final SharePlus _share;

  /// [counts]: a document shared by the user (V14-J), not a log file.
  Future<Either<Failure, Unit>> shareFiles(
    List<File> files, {
    String? subject,
    bool counts = true,
  }) async {
    try {
      final r = await _share.share(
        ShareParams(
          files: files.map((f) => XFile(f.path)).toList(),
          subject: subject,
        ),
      );
      if (r.status == ShareResultStatus.dismissed) {
        return const Left(CancelledFailure());
      }
      if (counts) {
        // v1.4 B1-2: the app picked in the sheet (Android reports it as
        // "package/activity"); only the package is logged.
        final app = r.raw.split('/').first.trim();
        ReviewPrompt.shareSucceeded(
          ShareTarget.share,
          app: app.isEmpty ? null : app,
          appGroup: app.isEmpty ? null : appGroup(app, await emailApps()),
        );
      }
      return const Right(unit);
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }

  static const _apps = MethodChannel('com.swtnoa.flashdox/apps');

  String? _whatsApp;
  bool _checked = false;

  /// Update 2, U2-19: WhatsApp's package (or WhatsApp Business'), or null
  /// when neither is installed (the button is hidden). Android only.
  Future<String?> whatsApp() async {
    if (_checked) return _whatsApp;
    try {
      _whatsApp = await _apps.invokeMethod<String>('whatsapp');
    } on MissingPluginException {
      _whatsApp = null;
    } on PlatformException {
      _whatsApp = null;
    }
    _checked = true;
    return _whatsApp;
  }

  /// Update 2, U2-19: [files] straight into WhatsApp's chat picker.
  Future<Either<Failure, Unit>> sendToWhatsApp(List<File> files, {String mime = 'application/pdf'}) async {
    final pkg = await whatsApp();
    if (pkg == null) return const Left(UnknownFailure('WhatsApp is not installed'));
    try {
      await _apps.invokeMethod<bool>('sendTo', {'paths': [for (final f in files) f.path], 'package': pkg, 'mime': mime});
      ReviewPrompt.shareSucceeded(ShareTarget.whatsapp);
      return const Right(unit);
    } on PlatformException catch (e) {
      return Left(UnknownFailure(e.message));
    }
  }

  bool? _email;
  List<String>? _emailApps;

  /// Ask the platform again (tests change the installed apps).
  @visibleForTesting
  void resetForTests() {
    _checked = false;
    _whatsApp = null;
    _email = null;
    _emailApps = null;
  }

  /// v1.4 B1-2: the packages that answer `SENDTO mailto:`; asked once.
  Future<List<String>> emailApps() async {
    if (_emailApps case final known?) return known;
    try {
      return _emailApps = await _apps.invokeListMethod<String>('emailApps') ?? const [];
    } on MissingPluginException {
      return _emailApps = const [];
    } on PlatformException {
      return _emailApps = const [];
    }
  }

  /// v1.4 B1-2: the `app_group` of a package picked in the Share sheet.
  static String appGroup(String app, List<String> emailApps) => switch (app) {
    _ when emailApps.contains(app) => 'email',
    'com.whatsapp' || 'com.whatsapp.w4b' => 'whatsapp',
    'com.google.android.apps.docs' => 'drive',
    _ => 'other',
  };

  /// v1.4 R3, V14-G: an email app is installed (the Email button is hidden
  /// otherwise). Android only; asked once.
  Future<bool> email() async {
    if (_email case final known?) return known;
    try {
      _email = await _apps.invokeMethod<bool>('emailApp') ?? false;
    } on MissingPluginException {
      _email = false;
    } on PlatformException {
      _email = false;
    }
    return _email!;
  }

  /// V14-G: [files] attached in the user's email app, [subject] (the
  /// document's name) filled in and the body left empty: nothing about the
  /// app, so the email looks like the user wrote it.
  ///
  /// v1.4 B1-2: never a dead end. When no email app opens, [onFallback]
  /// gets the real error (for the snackbar) and the Share sheet opens with
  /// the same files; a closed sheet is a cancel.
  Future<Either<Failure, Unit>> sendToEmail(
    List<File> files, {
    String mime = 'application/pdf',
    String? subject,
    void Function(String? error)? onFallback,
  }) async {
    final sent = await _sendEmail(files: files, mime: mime, subject: subject);
    if (sent.ok) {
      ReviewPrompt.shareSucceeded(ShareTarget.email);
      return const Right(unit);
    }
    onFallback?.call(sent.error);
    final r = await shareFiles(files, subject: subject);
    return r.fold((_) => const Left(CancelledFailure()), Right.new);
  }

  /// V14-I: a new email to [to] (feedback), with [files] (a page the user
  /// chose to attach). False when no email app took it.
  Future<bool> composeEmail({required String to, required String subject, required String body, List<File> files = const []}) async =>
      (await _sendEmail(files: files, mime: 'image/jpeg', to: [to], subject: subject, body: body)).ok;

  /// B1-2: a failure is logged with its step and the real exception:
  /// `[FD-EMAIL] step=<apps|uris|start> files=<n> bytes=<total> err=<Class: message>`.
  Future<({bool ok, String? error})> _sendEmail({
    required List<File> files,
    required String mime,
    List<String> to = const [],
    String? subject,
    String? body,
  }) async {
    Map<String, Object?>? r;
    try {
      r = await _apps.invokeMapMethod<String, Object?>('email', {
        'paths': [for (final f in files) f.path],
        'mime': mime,
        'to': to,
        'subject': ?subject,
        'body': ?body,
      });
    } on MissingPluginException catch (e) {
      r = {'step': 'start', 'err': 'MissingPluginException: ${e.message}'};
    } on PlatformException catch (e) {
      r = {'step': 'start', 'err': 'PlatformException: ${e.code} ${e.message}'};
    }
    if (r?['ok'] == true) return (ok: true, error: null);
    final error = r?['err'] as String?;
    PerfLog.tagged('EMAIL', {
      'step': r?['step'] ?? 'start',
      'files': files.length,
      'bytes': r?['bytes'] ?? files.fold<int>(0, (n, f) => n + (f.existsSync() ? f.lengthSync() : 0)),
      'err': error ?? 'none',
    });
    return (ok: false, error: error);
  }

  /// V14-I: the phone for the feedback email ("Samsung SM-S938B",
  /// "15 (API 35)"); null off Android.
  Future<({String model, String android})?> phone() async {
    try {
      final m = await _apps.invokeMapMethod<String, Object?>('phone');
      if (m == null) return null;
      return (model: '${m['maker'] ?? ''} ${m['model'] ?? ''}'.trim(), android: '${m['release'] ?? '?'} (API ${m['sdk'] ?? '?'})');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  Future<Either<Failure, Unit>> shareText(String text, {String? subject}) async {
    try {
      await _share.share(ShareParams(text: text, subject: subject));
      return const Right(unit);
    } catch (e) {
      return Left(UnknownFailure(e.toString()));
    }
  }
}
