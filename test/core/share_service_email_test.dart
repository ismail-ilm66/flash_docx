import 'dart:io';

import 'package:flash_dox/core/error/failures.dart';
import 'package:flash_dox/core/services/share_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:share_plus/share_plus.dart';

class _Share extends Mock implements SharePlus {}

class _Params extends Fake implements ShareParams {}

/// v1.4 B1-2: where Share-sheet picks go, and email never a dead end.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const apps = MethodChannel('com.swtnoa.flashdox/apps');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(() => registerFallbackValue(_Params()));
  tearDown(() => messenger.setMockMethodCallHandler(apps, null));

  test('app_group: email apps, WhatsApp, Drive, other', () {
    const mail = ['com.google.android.gm', 'com.microsoft.office.outlook'];
    expect(ShareService.appGroup('com.google.android.gm', mail), 'email');
    expect(ShareService.appGroup('com.microsoft.office.outlook', mail), 'email');
    expect(ShareService.appGroup('com.whatsapp', mail), 'whatsapp');
    expect(ShareService.appGroup('com.whatsapp.w4b', mail), 'whatsapp');
    expect(ShareService.appGroup('com.google.android.apps.docs', mail), 'drive');
    expect(ShareService.appGroup('org.telegram.messenger', mail), 'other');
  });

  test('no email app opens: the notice gets the real error, then the Share sheet opens with the same files', () async {
    messenger.setMockMethodCallHandler(apps, (call) async => switch (call.method) {
      'email' => {'ok': false, 'step': 'start', 'files': 1, 'bytes': 10, 'err': 'ActivityNotFoundException: no activity'},
      'emailApps' => <String>[],
      _ => null,
    });
    final share = _Share();
    when(() => share.share(any())).thenAnswer((_) async => const ShareResult('com.whatsapp/com.whatsapp.ContactPicker', ShareResultStatus.success));
    final file = File('${Directory.systemTemp.path}/b1_2.pdf')..writeAsBytesSync([1, 2, 3]);
    addTearDown(file.deleteSync);
    String? notice;
    final r = await ShareService(share).sendToEmail([file], subject: 'Lease', onFallback: (e) => notice = e);
    expect(r.isRight(), isTrue);
    expect(notice, startsWith('ActivityNotFoundException'));
    final params = verify(() => share.share(captureAny())).captured.single as ShareParams;
    expect(params.files!.single.path, file.path);
    expect(params.subject, 'Lease');
  });

  test('the Share sheet closed after the fallback is a cancel, never "Something went wrong"', () async {
    messenger.setMockMethodCallHandler(apps, (call) async => call.method == 'email' ? {'ok': false, 'step': 'apps', 'err': 'no email app'} : null);
    final share = _Share();
    when(() => share.share(any())).thenAnswer((_) async => const ShareResult('', ShareResultStatus.dismissed));
    final r = await ShareService(share).sendToEmail([File('x.pdf')], onFallback: (_) {});
    expect(r.getLeft().toNullable(), isA<CancelledFailure>());
  });

  test('the email app opened: no fallback', () async {
    messenger.setMockMethodCallHandler(apps, (call) async => call.method == 'email' ? {'ok': true} : null);
    final share = _Share();
    var fellBack = false;
    final r = await ShareService(share).sendToEmail([File('x.pdf')], onFallback: (_) => fellBack = true);
    expect(r.isRight(), isTrue);
    expect(fellBack, isFalse);
    verifyNever(() => share.share(any()));
  });
}
