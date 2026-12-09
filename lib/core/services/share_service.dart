import 'dart:io';

import 'package:flash_dox/core/error/failures.dart';
import 'package:flutter/services.dart';
import 'package:fpdart/fpdart.dart';
import 'package:injectable/injectable.dart';
import 'package:share_plus/share_plus.dart';

@lazySingleton
class ShareService {
  ShareService(this._share);

  final SharePlus _share;

  Future<Either<Failure, Unit>> shareFiles(
    List<File> files, {
    String? subject,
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
      return const Right(unit);
    } on PlatformException catch (e) {
      return Left(UnknownFailure(e.message));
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
