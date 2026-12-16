import 'dart:ui' show PlatformDispatcher;

import 'package:intl/intl.dart';

abstract final class DateFmt {
  static final _time = DateFormat.jm();
  static final _day = DateFormat.MMMd();
  static final _full = DateFormat.yMMMd();
  static final _file = DateFormat('yyyyMMdd_HHmmss');

  /// "2:31 PM" today, "Oct 3" this year, "Oct 3, 2025" otherwise.
  static String relative(DateTime d) {
    final now = DateTime.now();
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return _time.format(d);
    }
    if (d.year == now.year) return _day.format(d);
    return _full.format(d);
  }

  /// "Oct 3" this year, "Oct 3, 2025" otherwise (today and yesterday are
  /// words the caller supplies).
  static String day(DateTime d) => d.year == DateTime.now().year ? _day.format(d) : _full.format(d);

  static String forFile(DateTime d) => _file.format(d);

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  /// The phone's 12 / 24 hour setting, where no BuildContext is at hand
  /// (widgets use `MediaQuery.alwaysUse24HourFormatOf`).
  static bool get phoneUses24h => PlatformDispatcher.instance.alwaysUse24HourFormat;

  /// "1:19 PM", or "13:19" with the 24-hour setting.
  static String clock(DateTime d, {required bool use24}) {
    final m = d.minute.toString().padLeft(2, '0');
    if (use24) return '${d.hour.toString().padLeft(2, '0')}:$m';
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  /// R2-06, Recent: "Today · 1:19 PM", "Yesterday · 9:30 PM", "10 Dec ·
  /// 9:30 PM" this year, "10 Dec 2025" before. [today] and [yesterday] are
  /// the caller's words.
  static String recent(DateTime d, {required bool use24, required String today, required String yesterday, DateTime? now}) {
    final n = now ?? DateTime.now();
    final day = DateTime(d.year, d.month, d.day);
    final todayStart = DateTime(n.year, n.month, n.day);
    final t = clock(d, use24: use24);
    if (day == todayStart) return '$today · $t';
    if (day == DateTime(n.year, n.month, n.day - 1)) return '$yesterday · $t';
    final dm = '${d.day} ${_months[d.month - 1]}';
    return d.year == n.year ? '$dm · $t' : '$dm ${d.year}';
  }

  /// R2-07, in file names: "10 Dec, 9.30 PM" or "10 Dec, 21.30". A dot,
  /// never ":" (it breaks file names on PCs and SD cards).
  static String fileStamp(DateTime d, {bool? use24}) {
    final t = clock(d, use24: use24 ?? phoneUses24h).replaceFirst(':', '.');
    return '${d.day} ${_months[d.month - 1]}, $t';
  }
}
