import 'package:flash_dox/features/pdf/domain/page_ranges.dart';
import 'package:flutter_test/flutter_test.dart';

/// Update 2, U2-10: the Split field.
void main() {
  test('"1-3, 6" and friends', () {
    expect((parsePageRanges('1-3, 6', 12) as RangeOk).pages, [0, 1, 2, 5]);
    expect((parsePageRanges(' 6,1-3 2 ', 12) as RangeOk).pages, [0, 1, 2, 5]);
    expect((parsePageRanges('3-1', 12) as RangeOk).pages, [0, 1, 2]);
    expect((parsePageRanges('4–5', 12) as RangeOk).pages, [3, 4]);
    expect((parsePageRanges('', 12) as RangeOk).pages, isEmpty);
  });

  test('a page past the end, and bad input', () {
    expect((parsePageRanges('1-3, 14', 12) as RangeMissingPage).page, 14);
    expect(parsePageRanges('1-', 12), isA<RangeBadInput>());
    expect(parsePageRanges('a', 12), isA<RangeBadInput>());
    expect(parsePageRanges('0', 12), isA<RangeBadInput>());
  });

  test('format and every N', () {
    expect(formatPageRanges([5, 0, 1, 2]), '1-3, 6');
    expect(formatPageRanges([3]), '4');
    expect(everyN(10, 4), [
      [0, 1, 2, 3],
      [4, 5, 6, 7],
      [8, 9],
    ]);
    expect(everyN(12, 4).length, 3);
  });
}
