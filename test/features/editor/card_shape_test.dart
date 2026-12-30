import 'package:flash_dox/features/editor/presentation/bloc/page_editor_bloc.dart';
import 'package:flutter_test/flutter_test.dart';

/// v1.5 Build 2.4.19 (owner's phone, 31 Dec): a Document page cropped to a
/// card's shape opens on Card, so the back of an ID card (no face) is not
/// bleached by Auto.
void main() {
  test('the owner\'s ID card pages are card-shaped, in either orientation', () {
    expect(PageEditorBloc.cardShaped(1600, 1023), isTrue);
    expect(PageEditorBloc.cardShaped(1600, 1019), isTrue);
    expect(PageEditorBloc.cardShaped(1019, 1600), isTrue);
    // ISO ID-1 exactly, at the 600 px crop size.
    expect(PageEditorBloc.cardShaped(600, 378), isTrue);
  });

  test('boxes, text pages, A4 landscape and US business cards are not', () {
    expect(PageEditorBloc.cardShaped(1072, 1600), isFalse, reason: 'box 1.49');
    expect(PageEditorBloc.cardShaped(1150, 1600), isFalse, reason: 'box 1.39');
    expect(PageEditorBloc.cardShaped(1210, 1600), isFalse, reason: 'card invitation 1.32');
    expect(PageEditorBloc.cardShaped(1600, 1131), isFalse, reason: 'A4 landscape 1.414');
    expect(PageEditorBloc.cardShaped(1750, 1000), isFalse, reason: 'US business card 1.75');
    expect(PageEditorBloc.cardShaped(0, 100), isFalse);
  });
}
