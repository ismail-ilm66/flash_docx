import 'package:flash_dox/core/utils/date_format.dart';
import 'package:flutter_test/flutter_test.dart';

/// R2-06: the time on Recent files, in the phone's 12 / 24 hour setting.
void main() {
  final now = DateTime(2026, 12, 16, 15);
  String recent(DateTime d, {bool use24 = false}) => DateFmt.recent(d, use24: use24, today: 'Today', yesterday: 'Yesterday', now: now);

  test('today, yesterday, this year, older years', () {
    expect(recent(DateTime(2026, 12, 16, 13, 19)), 'Today · 1:19 PM');
    expect(recent(DateTime(2026, 12, 15, 21, 30)), 'Yesterday · 9:30 PM');
    expect(recent(DateTime(2026, 12, 10, 21, 30)), '10 Dec · 9:30 PM');
    expect(recent(DateTime(2025, 12, 10, 21, 30)), '10 Dec 2025');
    expect(recent(DateTime(2026, 12, 16, 0, 5)), 'Today · 12:05 AM');
  });

  test('24 hours', () {
    expect(recent(DateTime(2026, 12, 16, 13, 19), use24: true), 'Today · 13:19');
    expect(recent(DateTime(2026, 12, 10, 9, 5), use24: true), '10 Dec · 09:05');
  });

  test('yesterday across a month', () {
    final jan1 = DateTime(2027, 1, 1, 9);
    expect(DateFmt.recent(DateTime(2026, 12, 31, 20), use24: false, today: 'Today', yesterday: 'Yesterday', now: jan1), 'Yesterday · 8:00 PM');
  });
}
