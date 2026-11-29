import 'package:intl/intl.dart';

/// Date utilities separating diary calendar day keys from exact UTC timestamps.
abstract final class MemoirDateFormats {
  static String toDayKey(DateTime date) {
    final local = date.toLocal();
    final y = local.year.toString().padLeft(4, '0');
    final m = local.month.toString().padLeft(2, '0');
    final d = local.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  /// Pure calendar-date key builder ignoring timezone conversions.
  static String dayKeyFromYmd(int year, int month, int day) {
    final y = year.toString().padLeft(4, '0');
    final m = month.toString().padLeft(2, '0');
    final d = day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static DateTime fromDayKey(String dayKey) {
    final parts = dayKey.split('-');
    if (parts.length != 3) return DateTime.now();
    return DateTime(
      int.parse(parts[0]),
      int.parse(parts[1]),
      int.parse(parts[2]),
    );
  }

  /// Returns a valid local DateTime in [targetYear] for [month]/[day],
  /// clamping Feb 29 to Feb 28 in non-leap years.
  static DateTime safeDateInYear(int targetYear, int month, int day) {
    final maxDay = DateTime(targetYear, month + 1, 0).day;
    return DateTime(targetYear, month, day > maxDay ? maxDay : day);
  }

  static String fullEditorialDate(DateTime date) =>
      DateFormat('EEEE, MMMM d').format(date);

  static String fullEditorialDateWithYear(DateTime date) =>
      DateFormat('EEEE, MMMM d, y').format(date);

  static String monthDay(DateTime date) => DateFormat('MMMM d').format(date);

  static String monthDayYear(DateTime date) =>
      DateFormat('MMMM d, y').format(date);

  static String shortMonthDay(DateTime date) =>
      DateFormat('MMM d').format(date);

  static String shortMonthDayYear(DateTime date) =>
      DateFormat('MMM d, y').format(date);

  static String timeShort(DateTime date) =>
      DateFormat('h:mm a').format(date.toLocal());

  static String monthYear(DateTime date) =>
      DateFormat('MMMM y').format(date);

  static String timeOfDayGreeting([DateTime? now]) {
    final hour = (now ?? DateTime.now()).hour;
    if (hour < 12) return 'Good morning.';
    if (hour < 17) return 'Good afternoon.';
    return 'Good evening.';
  }

  static String relativeSyncTime(DateTime? utcTime) {
    if (utcTime == null) return 'Never synced';
    final diff = DateTime.now().toUtc().difference(utcTime.toUtc());
    if (diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return DateFormat('MMM d, h:mm a').format(utcTime.toLocal());
  }

  static String relativeFutureDays(DateTime targetDay, [DateTime? now]) {
    final base = now ?? DateTime.now();
    final today = DateTime(base.year, base.month, base.day);
    final target = DateTime(targetDay.year, targetDay.month, targetDay.day);
    final days = target.difference(today).inDays;
    if (days == 0) return 'Today';
    if (days == 1) return 'Tomorrow';
    if (days == -1) return 'Yesterday';
    if (days > 1 && days < 14) return 'In $days days';
    if (days < -1 && days > -14) return '${-days} days ago';
    return shortMonthDayYear(target);
  }
}
