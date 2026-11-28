// Tests for the Home "Latest Update" card (student-side free period claims).
//
// The contract:
// * today's claims from `GET /student/schedule-changes` are listed with their
//   time and either their subject or who claimed them;
// * an empty list keeps the original "No Schedule Changes" copy;
// * an unreachable/failed request is an error with a Retry, never "no changes" -
//   a student must not be told nothing changed when the app simply could not
//   ask.
//
// No live backend and no database: every request is answered by a MockClient.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:stryve/home_page.dart';
import 'package:stryve/services/api_cache.dart';
import 'package:stryve/services/notification_service.dart';
import 'package:stryve/student.dart';

/// Records what would have reached the Android tray.
class FakeTray implements SystemNotifications {
  final List<(String, String)> alerts = [];

  @override
  Future<void> show(String title, String body) async {
    alerts.add((title, body));
  }

  @override
  Future<void> showScheduleChange(String title, String body) async {
    alerts.add((title, body));
  }
}

Student scheduleStudent() => Student(
  name: 'AAYUSH SHANTARAM TITAME',
  studentId: '71',
  rollNumber: '71',
  college: 'Test College',
  course: 'AI&DS',
  year: 1,
  division: 'D',
  batch: 'D-3',
  token: 'schedule-changes-test-token',
);

const List<String> weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

String weekdayOf(DateTime day) => weekdays[day.weekday - 1];

String isoOf(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

Map<String, dynamic> changeJson({
  int id = 1,
  String? day,
  String? date,
  String time = '10:15 - 11:15',
  String? subject,
  String? cancelledSubject,
  String claimedBy = 'Teacher 1',
  String? claimedByCode,
}) => {
  'id': id,
  'date': date ?? isoOf(DateTime.now()),
  'day': day ?? weekdayOf(DateTime.now()),
  'time': time,
  'subject': subject,
  'cancelled_subject': cancelledSubject,
  'division': 'D',
  'batch': '',
  'claimed_by_name': claimedBy,
  'claimed_by_code': claimedByCode,
  'is_today': true,
};

http.Response jsonResponse(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

http.Response changesResponse(List<Map<String, dynamic>> changes) =>
    jsonResponse({
      'date': isoOf(DateTime.now()),
      'count': changes.length,
      'changes': changes,
      'message': changes.isEmpty
          ? 'No schedule changes today.'
          : '${changes.length} free periods claimed today.',
    });

/// Answers `/student/schedule-changes` through [onChanges]; every other
/// request (timetable, notifications) gets an empty, valid list.
http.Client scheduleClient(
  Future<http.Response> Function(http.Request request) onChanges,
) => MockClient((request) async {
  if (request.url.path == '/student/schedule-changes') {
    return onChanges(request);
  }
  return http.Response(
    '[]',
    200,
    headers: {'content-type': 'application/json'},
  );
});

Future<FakeTray> pumpHome(
  WidgetTester tester,
  http.Client client, {
  FakeTray? tray,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  // The tabs cache responses by token; keep each test independent.
  ApiCache.clear();

  final presenter = tray ?? FakeTray();
  await tester.pumpWidget(
    MaterialApp(
      home: HomePage(
        student: scheduleStudent(),
        client: client,
        systemNotifications: presenter,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  return presenter;
}

void main() {
  testWidgets('claimed free periods are listed with time and detail', (
    tester,
  ) async {
    await pumpHome(
      tester,
      scheduleClient(
        (_) async => changesResponse([
          changeJson(id: 1, claimedByCode: 'SMG'),
          changeJson(
            id: 2,
            time: '14:00 - 15:00',
            subject: 'EG',
            cancelledSubject: 'EG',
            claimedBy: 'Teacher 2',
            claimedByCode: 'SPK',
          ),
        ]),
      ),
    );

    expect(find.text('2 Schedule Changes'), findsOneWidget);
    // The cancelled class is the headline; the claimant and subject support it.
    expect(find.text('Free period claimed'), findsOneWidget);
    expect(find.text('Engineering Graphics is cancelled'), findsOneWidget);
    expect(find.text('10:15 AM - 11:15 AM · Claimed by SMG'), findsOneWidget);
    // The subject is named explicitly, and never presented as cancelled when
    // the claim is for a period that was already free ("FPL" is taught, not
    // cancelled).
    // The card reads the 12-hour clock; the API keeps its 24-hour value.
    expect(find.text('SPK claimed 2:00 PM - 3:00 PM for EG'), findsOneWidget);
    expect(find.text('EG — now free period'), findsNothing);
    expect(find.text('Free period (Teacher 1)'), findsNothing);
    expect(find.text('No Schedule Changes'), findsNothing);
  });

  testWidgets('an empty list keeps the honest "No Schedule Changes" copy', (
    tester,
  ) async {
    await pumpHome(
      tester,
      scheduleClient((_) async => changesResponse(const [])),
    );

    expect(find.text('No Schedule Changes'), findsOneWidget);
    expect(
      find.text('There are no free-period changes for your batch.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('home_schedule_changes')), findsNothing);
  });

  testWidgets('a failed load shows an error and Retry, never "no changes"', (
    tester,
  ) async {
    var calls = 0;
    await pumpHome(
      tester,
      scheduleClient((_) async {
        calls++;
        if (calls == 1) {
          return jsonResponse({'detail': 'boom'}, 500);
        }
        return changesResponse([changeJson()]);
      }),
    );

    expect(find.text('Could not load schedule updates.'), findsOneWidget);
    expect(find.text('No Schedule Changes'), findsNothing);

    final retry = find.byKey(const Key('home_schedule_changes_retry'));
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    await tester.tap(retry);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('1 Schedule Change'), findsOneWidget);
    expect(
      find.text('10:15 AM - 11:15 AM · Claimed by Teacher 1'),
      findsOneWidget,
    );
    expect(find.text('Could not load schedule updates.'), findsNothing);
  });

  testWidgets('an older payload falls back to its subject and account name', (
    tester,
  ) async {
    // `cancelled_subject`/`claimed_by_code` absent: the card must still name
    // the class from `subject` and the claimant from `claimed_by_name`.
    final legacy = changeJson(subject: 'EG', claimedBy: 'Teacher 2')
      ..remove('cancelled_subject')
      ..remove('claimed_by_code');
    await pumpHome(
      tester,
      scheduleClient((_) async => changesResponse([legacy])),
    );

    expect(find.text('Engineering Graphics is cancelled'), findsOneWidget);
    expect(
      find.text('Teacher 2 claimed 10:15 AM - 11:15 AM for EG'),
      findsOneWidget,
    );
  });

  testWidgets('a newly seen claim raises one alert naming subject and slot', (
    tester,
  ) async {
    final tray = await pumpHome(
      tester,
      scheduleClient(
        (_) async => changesResponse([
          changeJson(
            id: 7,
            time: '15:15 - 16:15',
            subject: 'FPL',
            claimedBy: 'S M Gangurde',
            claimedByCode: 'RVS',
          ),
        ]),
      ),
    );

    expect(tray.alerts, hasLength(1));
    expect(tray.alerts.single.$1, 'Schedule change');
    expect(
      tray.alerts.single.$2,
      'Free period claimed by RVS for FPL from 3:15 PM - 4:15 PM',
    );

    // Pull-to-refresh fetches the same claim again: it must not ring twice.
    await tester.fling(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();
    expect(tray.alerts, hasLength(1));
  });

  testWidgets('a change from an earlier day is history, never on the card', (
    tester,
  ) async {
    final now = DateTime.now();
    final yesterday = now.subtract(const Duration(days: 1));

    await pumpHome(
      tester,
      scheduleClient(
        (_) async => changesResponse([
          // Yesterday's date wins even when the weekday says today.
          changeJson(id: 1, day: weekdayOf(now), date: isoOf(yesterday)),
          // A weekday from another day is enough on its own.
          changeJson(id: 2, day: weekdayOf(yesterday), date: isoOf(now)),
        ]),
      ),
    );

    expect(find.text('No Schedule Changes'), findsOneWidget);
    expect(find.byKey(const Key('home_schedule_changes')), findsNothing);
    expect(find.text('1 Schedule Change'), findsNothing);
    expect(find.text('2 Schedule Changes'), findsNothing);
  });
}
