// Behavioural tests for the two new Student Panel finder screens.
//
// Everything runs against a MockClient, so the live backend is never contacted.
// Covered: the screens open from Home (the Campus Map tile opens the floor maps
// directly), the search term is sent to the backend, loading/empty/error states
// are distinct, a retry works, and a field the official records do not contain
// is shown as "Not available" rather than being invented.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:stryve/campus_map/campus_map_page.dart';
import 'package:stryve/faculty_finder_page.dart';
import 'package:stryve/home_page.dart';
import 'package:stryve/lab_finder_page.dart';
import 'package:stryve/student.dart';

const String kToken = 'student-finder-token-xyz';

Student testStudent() => Student(
  name: 'AAYUSH SHANTARAM TITAME',
  studentId: '71',
  rollNumber: '71',
  college: 'Test College',
  course: 'AI&DS',
  year: 1,
  division: 'D',
  batch: 'D-3',
  token: kToken,
);

http.Response jsonResponse(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// One faculty record exactly as `GET /faculty` returns it. Contact fields are
/// null unless the teacher saved them, and the finder must hide those rows.
Map<String, dynamic> facultyJson({
  int id = 1,
  String code = 'SMG',
  String? roleNote = 'Class Coordinator (Division D)',
  bool verified = true,
  String? displaySubject = 'M-1',
  String? location = 'Cabin: B-204',
  String? phone,
  String? gmail,
  String? cabinNumber = 'B-204',
}) => {
  'id': id,
  'short_code': code,
  'faculty_code': code,
  'display_name': code,
  'full_name': null,
  'department': null,
  'email': null,
  'office': null,
  'phone': phone,
  'gmail': gmail,
  'cabin_number': cabinNumber,
  'display_subject': displaySubject,
  'location': location,
  'role_note': roleNote,
  'is_verified': verified,
  'subjects': [
    {
      'name': 'Engineering Mathematics-I',
      'short_name': 'EMI',
      'code': 'BSC-101',
      'kind': 'theory',
      'faculty_code': code,
    },
  ],
};

Map<String, dynamic> labJson({
  int id = 1,
  String name = 'Division D Classroom',
  String? code = 'M308',
  String? room = 'M308',
  String? building = 'Block-11',
  String? floor,
}) => {
  'id': id,
  'name': name,
  'code': code,
  'room': room,
  'building': building,
  'floor': floor,
  'subject': null,
  'kind': 'classroom',
  'is_verified': true,
};

Future<void> pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  int maxFrames = 80,
  String? describing,
}) async {
  for (var i = 0; i < maxFrames; i++) {
    if (finder.evaluate().isNotEmpty) return;
    await tester.pump(const Duration(milliseconds: 20));
  }
  if (finder.evaluate().isEmpty) {
    fail(
      'Expected ${describing ?? 'the target widget'} to appear '
      'within $maxFrames frames, but it never did.',
    );
  }
}

void main() {
  group('Faculty Finder', () {
    testWidgets('shows the code as the heading and one short subject badge', (
      tester,
    ) async {
      final client = MockClient(
        (request) async => jsonResponse([
          facultyJson(),
          facultyJson(
            id: 2,
            code: 'SPG',
            roleNote: null,
            verified: false,
            displaySubject: 'PHYSICS',
          ),
        ]),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FacultyFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.text('SMG'));

      // The code is the heading (once), and the badge is the short name only.
      expect(find.text('SMG'), findsOneWidget);
      expect(find.text('M-1'), findsOneWidget);
      expect(find.text('PHYSICS'), findsOneWidget);
      expect(find.textContaining('BSC-101'), findsNothing);
      expect(find.textContaining('Engineering Mathematics-I'), findsNothing);

      // No name, department or login e-mail is rendered anywhere.
      expect(find.textContaining('Gangurde'), findsNothing);
      expect(find.text('Department'), findsNothing);
      expect(find.text('Email'), findsNothing);
      expect(find.text('Faculty code SMG'), findsNothing);

      // The search box is present and usable on a phone.
      expect(find.byType(TextField), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('only shows Phone and Gmail when the teacher saved them', (
      tester,
    ) async {
      final client = MockClient(
        (request) async => jsonResponse([
          facultyJson(
            id: 1,
            code: 'HBW',
            displaySubject: 'BEE',
            location: 'In Class: M308',
            phone: '+91 90000 00000',
            gmail: 'hbw@gmail.com',
          ),
          facultyJson(
            id: 2,
            code: 'SPG',
            roleNote: null,
            verified: false,
            displaySubject: 'PHYSICS',
            location: 'Not in cabin',
            cabinNumber: null,
          ),
        ]),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FacultyFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.text('HBW'));

      // Extended contact rows exist only for the teacher who saved them.
      expect(find.text('Phone'), findsOneWidget);
      expect(find.text('Gmail'), findsOneWidget);
      expect(find.text('+91 90000 00000'), findsOneWidget);
      expect(find.text('hbw@gmail.com'), findsOneWidget);

      // Location is always shown and comes from the backend, not "Office".
      expect(find.text('Location'), findsNWidgets(2));
      expect(find.text('In Class: M308'), findsOneWidget);
      expect(find.text('Not in cabin'), findsOneWidget);
      expect(find.text('Office'), findsNothing);
      expect(find.text('Full name'), findsNothing);
    });

    testWidgets('a teacher who hides their location shows no Location row', (
      tester,
    ) async {
      final client = MockClient(
        (request) async => jsonResponse([
          facultyJson(id: 1, code: 'SMG', location: 'B-204'),
          // The backend sends null when the teacher switched the location
          // off, so the student simply has no row to read.
          facultyJson(id: 2, code: 'SPG', roleNote: null, location: null),
        ]),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FacultyFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.text('SMG'));

      expect(find.text('B-204'), findsOneWidget);
      expect(find.text('Location'), findsOneWidget);
      expect(find.textContaining('Not available'), findsNothing);
    });

    testWidgets('the refresh action re-reads the directory', (tester) async {
      var location = 'B-204';
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        return jsonResponse([facultyJson(location: location)]);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: FacultyFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.text('B-204'));

      // The teacher saves a new room on their own phone; the student pulls the
      // directory again and sees it without leaving the screen.
      location = 'Block-11, M308';
      await tester.tap(find.byKey(const Key('faculty_refresh')));
      await tester.pumpAndSettle();

      expect(calls, greaterThanOrEqualTo(2));
      expect(find.text('Block-11, M308'), findsOneWidget);
      expect(find.text('B-204'), findsNothing);
    });

    testWidgets('sends the search term to the backend', (tester) async {
      final queries = <String>[];
      final client = MockClient((request) async {
        queries.add(request.url.queryParameters['q'] ?? '');
        final q = request.url.queryParameters['q'] ?? '';
        return jsonResponse(
          q.isEmpty
              ? [facultyJson()]
              : q.toLowerCase().contains('gangurde')
              ? [facultyJson()]
              : <Map<String, dynamic>>[],
        );
      });

      await tester.pumpWidget(
        MaterialApp(
          home: FacultyFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.text('SMG'));

      await tester.enterText(find.byType(TextField), 'gangurde');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(queries.last, 'gangurde');
      expect(find.text('SMG'), findsOneWidget);
    });

    testWidgets('an unmatched search shows an empty state, not an error', (
      tester,
    ) async {
      final client = MockClient(
        (request) async => jsonResponse(<Map<String, dynamic>>[]),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: FacultyFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(
        tester,
        find.textContaining('No faculty records available yet'),
      );

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(
        find.textContaining('No faculty member matches "zzz"'),
        findsOneWidget,
      );
      expect(find.text('Try Again'), findsNothing);
    });

    testWidgets('a failure shows an error with a working retry', (
      tester,
    ) async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        if (calls == 1) {
          return jsonResponse({'detail': 'boom'}, 500);
        }
        return jsonResponse([facultyJson()]);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: FacultyFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.textContaining('boom'));

      // An error is never rendered as an empty result.
      expect(find.textContaining('No faculty records'), findsNothing);

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      await pumpUntilFound(tester, find.text('SMG'));
      expect(calls, 2);
    });
  });

  group('Lab Finder', () {
    testWidgets('lists the recorded rooms from the official sheet', (
      tester,
    ) async {
      final client = MockClient((request) async => jsonResponse([labJson()]));

      await tester.pumpWidget(
        MaterialApp(
          home: LabFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.text('Division D Classroom'));

      expect(find.text('M308'), findsWidgets);
      expect(find.text('Block-11'), findsOneWidget);
      expect(find.text('Classroom'), findsOneWidget);
      // No floor is recorded anywhere, so none is shown.
      expect(find.text('Not available'), findsWidgets);
    });

    testWidgets('searching by room code works and unmatched codes stay empty', (
      tester,
    ) async {
      final queries = <String>[];
      final client = MockClient((request) async {
        final q = request.url.queryParameters['q'] ?? '';
        queries.add(q);
        if (q.isEmpty || 'm308'.contains(q.toLowerCase())) {
          return jsonResponse([labJson()]);
        }
        return jsonResponse(<Map<String, dynamic>>[]);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LabFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.text('Division D Classroom'));

      await tester.enterText(find.byType(TextField), 'm308');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(queries.last, 'm308');
      expect(find.text('Division D Classroom'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining('No room matches "zzz"'), findsOneWidget);
    });

    testWidgets('an empty directory explains what data is missing', (
      tester,
    ) async {
      final client = MockClient(
        (request) async => jsonResponse(<Map<String, dynamic>>[]),
      );

      await tester.pumpWidget(
        MaterialApp(
          home: LabFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(
        tester,
        find.textContaining('No laboratory locations recorded yet'),
      );

      expect(
        find.textContaining(
          'Room numbers, blocks and floors come from the department',
        ),
        findsOneWidget,
      );
    });

    testWidgets('a failure shows an error with a working retry', (
      tester,
    ) async {
      var calls = 0;
      final client = MockClient((request) async {
        calls++;
        if (calls == 1) {
          return jsonResponse({'detail': 'unavailable'}, 503);
        }
        return jsonResponse([labJson()]);
      });

      await tester.pumpWidget(
        MaterialApp(
          home: LabFinderPage(student: testStudent(), client: client),
        ),
      );
      await pumpUntilFound(tester, find.textContaining('unavailable'));
      expect(find.textContaining('No laboratory locations'), findsNothing);

      await tester.tap(find.text('Try Again'));
      await tester.pumpAndSettle();
      await pumpUntilFound(tester, find.text('Division D Classroom'));
      expect(calls, 2);
    });
  });

  group('Student home entry points', () {
    testWidgets('Home offers Faculty Finder and the Campus Map tile', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      // HomePage reads the timetable itself; in a widget test every live request
      // fails fast, which is exactly its error state - the quick-access cards
      // must still work.
      await tester.pumpWidget(
        MaterialApp(home: HomePage(student: testStudent())),
      );
      await tester.pump(const Duration(milliseconds: 50));

      await pumpUntilFound(tester, find.text('Faculty Finder'));
      // The old "Labs" tile is the Campus Map now, and nothing on Home is still
      // called Labs.
      expect(find.text('Campus Map'), findsOneWidget);
      expect(find.text('Labs'), findsNothing);

      await tester.tap(find.text('Faculty Finder'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(FacultyFinderPage), findsOneWidget);

      // Drain the finder's own (failing) request before the test ends.
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    testWidgets('the Campus Map tile opens the floor maps, never Lab Finder', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(home: HomePage(student: testStudent())),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await pumpUntilFound(
        tester,
        find.byKey(const Key('home_campus_map_card')),
      );

      await tester.tap(find.byKey(const Key('home_campus_map_card')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(CampusMapPage), findsOneWidget);
      // The direct route skips the finder and its single M308 card.
      expect(find.byType(LabFinderPage), findsNothing);
      expect(find.text('Lab Finder'), findsNothing);

      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    });
  });
}
