import 'package:flash_dox/shared/widgets/list_native_ads.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Positions (1-based) after which an ad goes in a list of `count` files.
  List<int> positions(int count, int every) => [
    for (var p = 1; p <= count; p++)
      if (ListNativeAds.slotFor(p, count, every) != null) p,
  ];

  test('first ad after the 3rd file, then every N, at most 3', () {
    expect(positions(20, 6), [3, 9, 15]);
    expect(positions(40, 6), [3, 9, 15]);
    expect(positions(20, 4), [3, 7, 11]);
    // The default: after the 3rd, 6th and 9th files.
    expect(positions(20, 3), [3, 6, 9]);
  });

  test('ads only go between files, never after the last one', () {
    expect(positions(3, 6), isEmpty);
    expect(positions(4, 6), [3]);
    expect(positions(9, 6), [3]);
    expect(positions(10, 6), [3, 9]);
  });

  test('0 turns them off', () {
    expect(positions(20, 0), isEmpty);
  });
}
