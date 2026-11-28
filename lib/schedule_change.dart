import 'utils/clock_format.dart';

/// One claimed free period, from `GET /student/schedule-changes`.
///
/// The backend already scopes the list to today's claims for the student's own
/// division and batch (whole-division claims included). A list held in memory
/// can still outlive its day (a failed refresh keeps the last good list), so
/// [isForDay] lets the card drop a change that belongs to another date.
class ScheduleChange {
  const ScheduleChange({
    required this.id,
    this.date = '',
    required this.day,
    required this.time,
    this.subject,
    this.cancelledSubject,
    required this.division,
    required this.batch,
    required this.claimedByName,
    this.claimedByCode = '',
  });

  final int id;

  /// The claim's date on the college clock, `YYYY-MM-DD`. Empty when talking
  /// to a backend that predates the field.
  final String date;

  final String day;

  /// The printed pair, e.g. "10:15 - 11:15" (24-hour, as on the sheet).
  final String time;

  /// The subject the period was claimed in, when the claim names one.
  final String? subject;

  /// The class this period frees the student from. Falls back to [subject]
  /// when talking to a backend that predates the dedicated field.
  final String? cancelledSubject;

  final String division;

  /// Empty for a whole-division claim; otherwise the batch it applies to.
  final String batch;

  /// Who claimed the period.
  final String claimedByName;

  /// The claimant's faculty code ("SMG"), or empty when the account has none.
  final String claimedByCode;

  /// The code the timetable prints when known, otherwise the account name.
  String get claimedByLabel =>
      claimedByCode.trim().isEmpty ? claimedByName : claimedByCode.trim();

  /// [time] on the app's 12-hour clock ("2:15 PM - 3:15 PM").
  ///
  /// The raw 24-hour pair is kept in [time] because Home still compares it with
  /// the clock to decide whether a period has ended; only the display converts.
  String get timeLabel {
    final parts = time.split('-');
    if (parts.length != 2) return time;
    return '${formatClock(parts[0].trim())} - ${formatClock(parts[1].trim())}';
  }

  bool get hasCancelledSubject => (cancelledSubject ?? '').trim().isNotEmpty;

  bool get hasSubject => (subject ?? '').trim().isNotEmpty;

  bool get isWholeDivision => batch.trim().isEmpty;

  /// True when this change is for [weekday] ([isoDate], `YYYY-MM-DD`).
  ///
  /// A change whose recorded date or weekday is not today's is history and
  /// must not be advertised, however it reached the list. An absent value
  /// (older backend) is not held against it.
  bool isForDay(String weekday, String isoDate) {
    if (date.isNotEmpty && date != isoDate) return false;
    if (day.isNotEmpty && day != weekday) return false;
    return true;
  }

  factory ScheduleChange.fromJson(Map<String, dynamic> json) {
    final subject = (json['subject'] as String?)?.trim();
    final cancelled = (json['cancelled_subject'] as String?)?.trim();
    // A backend that predates `cancelled_subject` used `subject` for both, so
    // it is the fallback there. When the key is present - even as null - the
    // server has spoken: a claimed free period with nothing cancelled keeps a
    // null cancelled subject, and the card shows the class being taken instead.
    final hasCancelledField = json.containsKey('cancelled_subject');
    return ScheduleChange(
      id: (json['id'] as num?)?.toInt() ?? 0,
      date: (json['date'] as String?)?.trim() ?? '',
      day: (json['day'] as String?)?.trim() ?? '',
      time: (json['time'] as String?)?.trim() ?? '',
      subject: subject == null || subject.isEmpty ? null : subject,
      cancelledSubject: hasCancelledField
          ? (cancelled == null || cancelled.isEmpty ? null : cancelled)
          : (subject == null || subject.isEmpty ? null : subject),
      division: (json['division'] as String?)?.trim() ?? '',
      batch: (json['batch'] as String?)?.trim() ?? '',
      claimedByName: (json['claimed_by_name'] as String?)?.trim() ?? '',
      claimedByCode: (json['claimed_by_code'] as String?)?.trim() ?? '',
    );
  }
}
