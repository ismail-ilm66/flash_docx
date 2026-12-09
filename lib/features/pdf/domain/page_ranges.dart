/// Update 2, U2-10: "1-3, 6" ↔ 0-based pages.
sealed class RangeResult {
  const RangeResult();
}

class RangeOk extends RangeResult {
  const RangeOk(this.pages);

  /// 0-based, ascending, no repeats.
  final List<int> pages;
}

/// A page past the end: "Page 14 doesn't exist (12 pages)".
class RangeMissingPage extends RangeResult {
  const RangeMissingPage(this.page);

  /// 1-based, as typed.
  final int page;
}

/// Not something like "1-3, 6".
class RangeBadInput extends RangeResult {
  const RangeBadInput();
}

/// Parses [text] for a file of [total] pages. Commas or spaces separate
/// parts; "3-1" counts as "1-3"; empty is no pages.
RangeResult parsePageRanges(String text, int total) {
  final pages = <int>{};
  final parts = text.split(RegExp(r'[,\s]+')).where((s) => s.isNotEmpty);
  for (final part in parts) {
    final m = RegExp(r'^(\d+)(?:[-–](\d+))?$').firstMatch(part);
    if (m == null) return const RangeBadInput();
    final a = int.parse(m[1]!);
    final b = m[2] == null ? a : int.parse(m[2]!);
    if (a < 1 || b < 1) return const RangeBadInput();
    final lo = a < b ? a : b;
    final hi = a < b ? b : a;
    if (hi > total) return RangeMissingPage(hi);
    for (var i = lo; i <= hi; i++) {
      pages.add(i - 1);
    }
  }
  return RangeOk(pages.toList()..sort());
}

/// [pages] (0-based) as "1-3, 6".
String formatPageRanges(Iterable<int> pages) {
  final sorted = pages.toSet().toList()..sort();
  final parts = <String>[];
  var i = 0;
  while (i < sorted.length) {
    var j = i;
    while (j + 1 < sorted.length && sorted[j + 1] == sorted[j] + 1) {
      j++;
    }
    parts.add(i == j ? '${sorted[i] + 1}' : '${sorted[i] + 1}-${sorted[j] + 1}');
    i = j + 1;
  }
  return parts.join(', ');
}

/// U2-10 "Every N pages": groups of [n]; the last takes the remainder.
List<List<int>> everyN(int total, int n) => [
      for (var s = 0; s < total; s += n) [for (var i = s; i < (s + n < total ? s + n : total); i++) i],
    ];
