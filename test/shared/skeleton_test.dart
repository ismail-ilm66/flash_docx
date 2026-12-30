import 'package:flash_dox/shared/widgets/skeleton.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/pump_app.dart';

/// v1.5 Build 2.4.17: Home's loading rows.
void main() {
  testWidgets('six rows with a moving shimmer, labelled for screen readers', (tester) async {
    await tester.pumpApp(const SingleChildScrollView(child: DocumentListSkeleton()));
    expect(find.byType(ShaderMask), findsOneWidget);
    expect(find.bySemanticsLabel('Loading your documents'), findsOneWidget);
    // Six 52 x 64 thumbnail boxes.
    final boxes = find.byWidgetPredicate((w) => w is Container && w.constraints?.maxWidth == 52 && w.constraints?.maxHeight == 64);
    expect(boxes, findsNWidgets(6));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  });

  testWidgets('Reduce Motion: the rows stay still (no shimmer)', (tester) async {
    await tester.pumpApp(
      const MediaQuery(data: MediaQueryData(disableAnimations: true), child: SingleChildScrollView(child: DocumentListSkeleton())),
    );
    expect(find.byType(ShaderMask), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('dark theme renders', (tester) async {
    await tester.pumpApp(const SingleChildScrollView(child: DocumentListSkeleton()), dark: true);
    expect(tester.takeException(), isNull);
  });
}
