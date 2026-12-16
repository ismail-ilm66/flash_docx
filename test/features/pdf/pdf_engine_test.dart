import 'package:flash_dox/features/pdf/data/pdf_engine.dart';
import 'package:flash_dox/features/pdf/data/pdf_library.dart';
import 'package:flash_dox/features/pdf/domain/pdf_error.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Update 2, U2-01 / U2-02 / U2-03: the Dart side of the PDF engine (the
/// Kotlin side runs in tool/pdf_selftest on a device).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.swtnoa.flashdox/pdf');
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      final path = (call.arguments as Map)['path'];
      return switch (call.method) {
        'info' when path == 'locked.pdf' && (call.arguments as Map)['password'] == 'bad' => throw PlatformException(code: 'password'),
        'info' => {'pages': 12, 'locked': path == 'locked.pdf', 'restricted': false, 'size': 2048},
        'merge' => throw PlatformException(code: 'cancelled'),
        'split' => throw PlatformException(code: 'noSpace', message: 'ENOSPC'),
        'text' => ['one', 'two'],
        _ => throw PlatformException(code: 'weird'),
      };
    });
  });

  tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));

  test('info, and a wrong password is PdfError.password', () async {
    final e = PdfEngine();
    final info = await e.info('locked.pdf');
    expect(info.pages, 12);
    expect(info.locked, isTrue);
    expect(info.size, 2048);
    await expectLater(e.info('locked.pdf', password: 'bad'), throwsA(isA<PdfException>().having((x) => x.error, 'error', PdfError.password)));
  });

  test('jobs carry an id; cancel, no space and unknown codes map to PdfError', () async {
    final e = PdfEngine();
    await expectLater(
      e.merge([(path: 'a.pdf', password: null)], out: 'o.pdf').result,
      throwsA(isA<PdfException>().having((x) => x.error, 'error', PdfError.cancelled)),
    );
    expect((calls.last.arguments as Map)['job'], isA<String>());
    await expectLater(
      e.split('a.pdf', groups: [[0]], outs: ['o.pdf']).result,
      throwsA(isA<PdfException>().having((x) => x.error, 'error', PdfError.noSpace)),
    );
    await expectLater(e.decrypt('a.pdf', password: 'x', out: 'o.pdf'), throwsA(isA<PdfException>().having((x) => x.error, 'error', PdfError.damaged)));
    expect(await e.text('a.pdf').result, ['one', 'two']);
  });

  test('U2-02 / R2-07 names', () {
    expect(PdfLibrary.rangesOf([5, 0, 1, 2]), '1-3, 6');
    expect(PdfLibrary.splitName('Rent agreement', [0, 1, 2, 5]), 'Rent agreement – Split (1-3, 6)');
    expect(PdfLibrary.splitName('Rent agreement', [3]), 'Rent agreement – Split (p. 4)');
    expect(PdfLibrary.withSuffix('Rent agreement', 'A4'), 'Rent agreement – A4');
    expect(PdfLibrary.mergedName(DateTime(2026, 12, 10, 21, 30), use24: false), 'FD Scanner – Merged – 10 Dec, 9.30 PM');
    expect(PdfLibrary.safeName('a/b:c'), 'a_b_c');
    expect(PdfLibrary.safeName('  '), 'Document');
  });
}
