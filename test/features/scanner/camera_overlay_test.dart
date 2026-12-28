import 'package:flash_dox/app/theme/app_theme.dart';
import 'package:flash_dox/features/documents/domain/entities/entities.dart';
import 'package:flash_dox/features/scanner/domain/entities/scan_mode_rules.dart';
import 'package:flash_dox/features/scanner/presentation/bloc/scan_session_bloc.dart' show CameraFlash;
import 'package:flash_dox/features/scanner/presentation/widgets/camera_overlay.dart';
import 'package:flash_dox/l10n/gen/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Round 10, P0-2: the camera screen while the camera starts.
void main() {
  var shots = 0;

  Future<void> pump(WidgetTester tester, {required bool ready}) async {
    tester.view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1
      ..padding = const FakeViewPadding(top: 24, bottom: 48);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CameraOverlay(
            preview: const ColoredBox(color: Colors.black),
            rules: ScanModeRules.of(ScanMode.document),
            title: 'Document',
            guide: 'Hold the phone flat over the page',
            captureCount: 0,
            canFinish: false,
            showModes: true,
            capturing: false,
            ready: ready,
            onClose: () {},
            onFlash: () {},
            onMode: (_) {},
            onShutter: () => shots++,
            onFinish: () {},
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Rect modeBar(WidgetTester tester) => tester.getRect(find.text('Document').last);

  testWidgets('starting: no spinner, the shutter is dimmed and ignores taps, nothing moves when ready', (tester) async {
    shots = 0;
    await pump(tester, ready: false);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    final shutter = find.bySemanticsLabel('Take photo');
    await tester.tap(shutter, warnIfMissed: false);
    expect(shots, 0);
    final before = (modeBar(tester), tester.getRect(shutter));

    await pump(tester, ready: true);
    await tester.tap(shutter);
    expect(shots, 1);
    expect((modeBar(tester), tester.getRect(shutter)), before, reason: 'the mode bar and shutter stay put');
  });

  testWidgets('round 11: A · HD · ⋮ on top, Undo and Done, Document in the middle of the strip, the outline', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var undos = 0;
    var finished = 0;
    ScanMode? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CameraOverlay(
            preview: const ColoredBox(color: Colors.black),
            rules: ScanModeRules.of(ScanMode.document),
            title: 'Document · 3 pages',
            guide: null,
            captureCount: 3,
            canFinish: true,
            showModes: true,
            capturing: false,
            onClose: () {},
            onFlash: () {},
            onMode: (m) => picked = m,
            onShutter: () {},
            onFinish: () => finished++,
            onUndo: () => undos++,
            onSettings: () {},
            onAutoCapture: () {},
            autoCapture: true,
            onHd: () {},
            outline: Quad.full(inset: 0.2),
            captureProgress: 0.5,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('A'), findsOneWidget);
    expect(find.text('HD'), findsOneWidget);
    expect(find.bySemanticsLabel('Camera settings'), findsOneWidget);
    // No hint (phone flat), "Page found · hold still" on the outline.
    expect(find.text('Page found · hold still'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Undo'));
    expect(undos, 1);
    await tester.tap(find.text('Done'));
    expect(finished, 1);
    // Document is centred; Passport · ID Card left, Passport photo right.
    final centre = tester.getCenter(find.text('Document')).dx;
    expect(centre, closeTo(180, 2));
    expect(tester.getCenter(find.text('ID card')).dx, lessThan(centre));
    expect(tester.getCenter(find.text('Passport photo')).dx, greaterThan(centre));
    await tester.tap(find.text('ID card'));
    await tester.pumpAndSettle();
    expect(picked, ScanMode.idCard);
    // Auto capture's ring on the shutter.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });

  testWidgets('v1.4 B21-3: ✦ Magic is a mode after Document; picked: gold shutter ring, the tip only when asked', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var magicPicks = 0;
    final picked = <ScanMode>[];
    Future<void> show({required bool magic, bool tip = false}) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: CameraOverlay(
            preview: const ColoredBox(color: Colors.black),
            rules: ScanModeRules.of(ScanMode.document),
            title: 'Document',
            guide: null,
            captureCount: 0,
            canFinish: false,
            showModes: true,
            capturing: false,
            ready: true,
            onClose: () {},
            onFlash: () {},
            onMode: picked.add,
            onShutter: () {},
            onFinish: () {},
            magic: magic,
            magicTip: tip,
            onMagic: () => magicPicks++,
          ),
        ),
      ),
    );
    await show(magic: false);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mode-magic')), findsOneWidget);
    expect(find.byKey(const ValueKey('shutter-gold')), findsNothing);
    expect(find.text('Flash Magic'), findsNothing, reason: 'no top-bar pill any more');

    await tester.tap(find.byKey(const ValueKey('mode-magic')));
    await tester.pumpAndSettle();
    expect(magicPicks, 1);
    expect(picked, isEmpty, reason: 'Magic is not a separate scan mode');

    await show(magic: true, tip: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shutter-gold')), findsOneWidget);
    expect(find.text('Flash Magic: crop, straighten and clean every page for you'), findsOneWidget);
    await show(magic: true);
    await tester.pumpAndSettle();
    expect(find.text('Flash Magic: crop, straighten and clean every page for you'), findsNothing);

    // Document from Magic: the Document entry.
    await tester.tap(find.text('Document').last);
    await tester.pumpAndSettle();
    expect(picked, [ScanMode.document]);
  });

  testWidgets('v1.4 B22-5: "Too dark · tap ⚡ for light" turns the light on; the flash shows each state; B22-3: Next works while a photo saves', (tester) async {
    tester.view
      ..physicalSize = const Size(360, 780)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var light = 0;
    var finished = 0;
    Future<void> show({required CameraFlash flash, VoidCallback? dark, bool shooting = false, bool finishing = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: CameraOverlay(
              preview: const ColoredBox(color: Colors.black),
              rules: ScanModeRules.of(ScanMode.document),
              title: 'Document',
              guide: 'Hold the phone flat over the page',
              captureCount: 0,
              canFinish: false,
              showModes: true,
              capturing: false,
              ready: true,
              flash: flash,
              onTooDark: dark,
              shooting: shooting,
              finishing: finishing,
              onClose: () {},
              onFlash: () {},
              onMode: (_) {},
              onShutter: () {},
              onFinish: () => finished++,
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));
    }

    await show(flash: CameraFlash.off);
    expect(find.byKey(const Key('too-dark')), findsNothing);
    expect(find.bySemanticsLabel('Flash off'), findsOneWidget);

    await show(flash: CameraFlash.off, dark: () => light++);
    expect(find.text('Too dark · tap ⚡ for light'), findsOneWidget);
    await tester.tap(find.byKey(const Key('too-dark')));
    expect(light, 1);

    await show(flash: CameraFlash.auto);
    expect(find.bySemanticsLabel('Flash auto'), findsOneWidget);
    await show(flash: CameraFlash.torch);
    expect(find.bySemanticsLabel('Light stays on'), findsOneWidget);

    // The first photo is still being written: the ring shows, Next waits for it.
    await show(flash: CameraFlash.off, shooting: true);
    expect(find.byKey(const Key('shot-saving')), findsOneWidget);
    await tester.tap(find.text('Done'));
    expect(finished, 1);
    await show(flash: CameraFlash.off, shooting: true, finishing: true);
    expect(find.text('Done'), findsNothing, reason: 'a small spinner while it waits');
    await tester.tap(find.byKey(const Key('shot-saving')), warnIfMissed: false);
    expect(finished, 1, reason: 'one Next only while it waits');
  });
}
