import 'package:flash_dox/shared/widgets/ad_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('with no ad the frame shows only its child and keeps the bottom inset', (tester) async {
    double? inset;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(360, 740), padding: EdgeInsets.only(bottom: 24)),
          child: AdBannerFrame(
            child: Builder(
              builder: (context) {
                inset = MediaQuery.paddingOf(context).bottom;
                return const Text('home');
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('home'), findsOneWidget);
    expect(inset, 24);
    // No space is reserved for a banner that never loaded.
    expect(tester.getSize(find.byType(Expanded)), tester.getSize(find.byType(AdBannerFrame)));
  });
}
