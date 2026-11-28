import 'package:intl/intl.dart';

/// The civil (12-hour) form of a clock time, formatted with `intl`.
///
/// `"10:15" -> "10:15 AM"`, `"14:00" -> "2:00 PM"`, `"12:15" -> "12:15 PM"`,
/// `"00:30" -> "12:30 AM"`. The official sheet prints 24-hour times and that is
/// what the API stores, so the conversion belongs to the display layer - and
/// anything that is not a plain `HH:mm` string comes back untouched, so a
/// malformed value can never blank out a row.
String formatClock(String value) {
  final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(value.trim());
  if (match == null) return value;

  final hour = int.parse(match.group(1)!);
  final minute = int.parse(match.group(2)!);
  // 24:00 and 10:15:00 are not clock times this app can render; leave them.
  if (hour > 23 || minute > 59) return value;

  return _clock12h.format(DateTime(2000, 1, 1, hour, minute));
}

final DateFormat _clock12h = DateFormat('h:mm a');

/// A backend timestamp as a UTC [DateTime], or null when it is unparseable.
///
/// The API stores UTC and serialises it **without a zone marker**
/// (`"2026-11-28T20:42:11.123456"`). `DateTime.parse` reads such a string as
/// *local* time, which is why a 2:12 AM IST post showed up as 20:42 on the
/// previous day. Reading it as UTC and converting at the display layer is what
/// fixes the date. A value that already carries a zone is respected as-is.
DateTime? parseBackendTimestamp(String? raw) {
  final text = (raw ?? '').trim();
  if (text.isEmpty) return null;

  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  if (parsed.isUtc) return parsed;

  return DateTime.utc(
    parsed.year,
    parsed.month,
    parsed.day,
    parsed.hour,
    parsed.minute,
    parsed.second,
    parsed.millisecond,
    parsed.microsecond,
  );
}

/// A backend timestamp on the device clock, e.g. `"29 Nov 2026, 2:12 AM"`.
///
/// One formatter for every feed that shows when something happened, so the
/// student and teacher bells cannot word the same moment differently.
String formatBackendTimestamp(String? raw) {
  final parsed = parseBackendTimestamp(raw);
  if (parsed == null) return (raw ?? '').trim();
  return _timestamp12h.format(parsed.toLocal());
}

final DateFormat _timestamp12h = DateFormat('d MMM yyyy, h:mm a');
