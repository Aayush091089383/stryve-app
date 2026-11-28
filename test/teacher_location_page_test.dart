// "My Location": the teacher-side half of the Faculty Finder live location.
//
// Covered here: the saved room is loaded, the "Show location to students"
// switch is sent with the save, clearing the room saves an empty location, and
// the screen hands the panel a `true` result so it can confirm the change.
//
// Everything runs against MockClient; the live backend is never contacted.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:stryve/teacher_location_page.dart';

String _futureExpiry() =>
    DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String();

Map<String, String> teacherStorage() => {
  'teacher_auth_token': 'teacher-location-token',
  'teacher_token_expiry': _futureExpiry(),
  'teacher_id': '5',
  'teacher_name': 'Mrs. S. M. Gangurde',
  'teacher_email': 'smg@campussync.edu',
  'teacher_role': 'teacher',
};

http.Response jsonResponse(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

/// Opens the screen the way the Teacher Panel does, so the popped result can be
/// observed exactly as the panel receives it.
Future<void> pumpLauncher(
  WidgetTester tester,
  http.Client client,
  void Function(bool? saved) onResult,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: ElevatedButton(
              onPressed: () async {
                final saved = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => TeacherLocationPage(client: client),
                  ),
                );
                onResult(saved);
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('loads the saved room and saves it with the switch', (
    tester,
  ) async {
    Map<String, dynamic>? saved;
    final client = MockClient((request) async {
      if (request.url.path == '/teacher/location' && request.method == 'GET') {
        return jsonResponse({
          'location': 'B-204',
          'show_location': true,
          'visible_location': 'B-204',
        });
      }
      if (request.url.path == '/teacher/location' && request.method == 'PUT') {
        saved = jsonDecode(request.body) as Map<String, dynamic>;
        return jsonResponse({
          'location': saved!['location'],
          'show_location': saved!['show_location'],
          'visible_location': saved!['show_location'] == true
              ? saved!['location']
              : null,
        });
      }
      return jsonResponse({'detail': 'unexpected ${request.url.path}'}, 404);
    });

    FlutterSecureStorage.setMockInitialValues(teacherStorage());

    bool? result;
    await pumpLauncher(tester, client, (saved) => result = saved);

    final field = tester.widget<TextField>(
      find.byKey(const Key('teacher_location_field')),
    );
    expect(field.controller?.text, 'B-204');

    // Hide the location, then save: the room is kept, only visibility changes.
    await tester.tap(find.byKey(const Key('teacher_location_show')));
    await tester.pumpAndSettle();
    expect(find.text('Your location is hidden from students.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('teacher_location_save')));
    await tester.pumpAndSettle();

    expect(saved, isNotNull, reason: 'the location was never saved');
    expect(saved!['location'], 'B-204');
    expect(saved!['show_location'], isFalse);
    expect(result, isTrue, reason: 'the panel was not told the save succeeded');
  });

  testWidgets('clearing the room saves an empty location', (tester) async {
    Map<String, dynamic>? saved;
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        return jsonResponse({
          'location': 'Block-11, M308',
          'show_location': true,
          'visible_location': 'Block-11, M308',
        });
      }
      saved = jsonDecode(request.body) as Map<String, dynamic>;
      return jsonResponse({
        'location': saved!['location'],
        'show_location': saved!['show_location'],
        'visible_location': null,
      });
    });

    FlutterSecureStorage.setMockInitialValues(teacherStorage());

    await pumpLauncher(tester, client, (_) {});

    await tester.enterText(
      find.byKey(const Key('teacher_location_field')),
      '   ',
    );
    await tester.tap(find.byKey(const Key('teacher_location_save')));
    await tester.pumpAndSettle();

    // Whitespace is not a room: the backend stores it as "no location".
    expect(saved, isNotNull);
    expect((saved!['location'] as String).trim(), isEmpty);
  });

  testWidgets('a refused save reports the backend message and stays open', (
    tester,
  ) async {
    final client = MockClient((request) async {
      if (request.method == 'GET') {
        return jsonResponse({
          'location': null,
          'show_location': true,
          'visible_location': null,
        });
      }
      return jsonResponse({
        'detail': 'Location must be 60 characters or fewer',
      }, 422);
    });

    FlutterSecureStorage.setMockInitialValues(teacherStorage());

    bool? result;
    await pumpLauncher(tester, client, (saved) => result = saved);

    await tester.enterText(
      find.byKey(const Key('teacher_location_field')),
      'B-204',
    );
    await tester.tap(find.byKey(const Key('teacher_location_save')));
    await tester.pumpAndSettle();

    expect(
      find.text('Location must be 60 characters or fewer'),
      findsOneWidget,
    );
    expect(result, isNull, reason: 'a refused save must not close the screen');
  });
}
