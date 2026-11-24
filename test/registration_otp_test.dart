// Widget tests for the registration "Verify your email" dialog.
//
// A fake AuthService stands in for the network: no backend is contacted, no
// real account, code or password is involved, and the HTTP status mapping is
// covered separately by test/student_registration_lookup_test.dart (which runs
// the same flow through a MockClient).
//
// Pinned here:
//   * the code is requested before the dialog opens, and a refused request
//     keeps the student on the form with no dialog;
//   * the code field keeps digits only, six at most;
//   * "Resend code" is disabled for 60 seconds, then works;
//   * every code outcome keeps the dialog open with its own sentence;
//   * an unrelated registration refusal closes the dialog and shows the
//     backend's own message;
//   * success closes the dialog, shows the snackbar and returns to login.
//
// The countdown is a real periodic timer, so these tests pump explicit
// durations instead of pumpAndSettle and dispose the tree before finishing.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:stryve/login_page.dart';
import 'package:stryve/registration_otp_dialog.dart';
import 'package:stryve/services/auth_service.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const String kEmail = 'campus.csync.student7@gmail.com';
const String kPassword = 'Campus@2026';
const String kOtp = '123456';
const String kRegisteredMessage = 'Registration submitted for approval';

const String kRateLimitMessage =
    'Too many attempts. Please wait a minute and try again.';
const String kMailMessage = 'Email service is unavailable. Try again later.';
const String kNetworkMessage = "Can't reach the server. Check your connection.";
const String kWrongCodeMessage = 'That code is incorrect or expired.';

/// Answers from outcome tables instead of an HTTP call.
class FakeAuthService extends AuthService {
  FakeAuthService({
    this.otpOutcome = RegistrationOtpOutcome.success,
    this.registerResult = const RegistrationResult(
      RegistrationOutcome.registered,
      message: kRegisteredMessage,
    ),
  });

  RegistrationOtpOutcome otpOutcome;
  RegistrationResult registerResult;

  /// When set, a verify call waits for it (used to observe the in-flight
  /// state before the request finishes).
  Completer<RegistrationResult>? pendingRegister;

  int otpCalls = 0;
  int registerCalls = 0;
  String? lastEmail;
  String? lastOtp;
  String? lastRollNumber;

  @override
  Future<RegistrationOtpOutcome> requestRegistrationOtp(String email) async {
    otpCalls++;
    lastEmail = email;
    return otpOutcome;
  }

  @override
  Future<RegistrationResult> registerStudent({
    required String rollNumber,
    required String email,
    required String password,
    required String confirmPassword,
    String? emailOtp,
  }) {
    registerCalls++;
    lastEmail = email;
    lastOtp = emailOtp;
    lastRollNumber = rollNumber;

    final pending = pendingRegister;
    if (pending != null) return pending.future;

    return Future.value(registerResult);
  }
}

/// The lookup endpoint is still real HTTP, so the page gets a MockClient that
/// only knows how to answer it.
MockClient lookupClient() => MockClient(
  (request) async => http.Response(
    jsonEncode({
      'roll_number': '7',
      'masked_name': 'S****** S***** A****',
      'branch': 'Computer',
      'year': 1,
      'division': 'D',
      'batch': 'D-3',
    }),
    200,
    headers: {'content-type': 'application/json'},
  ),
);

/// Pushes the registration page from a launcher route, the way the login page
/// does, and fills the form so SUBMIT is ready to tap.
Future<void> pumpRegistration(
  WidgetTester tester,
  FakeAuthService service,
) async {
  tester.view.physicalSize = const Size(1200, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => StudentRegisterPage(
                  client: lookupClient(),
                  service: service,
                ),
              ),
            ),
            child: const Text('open register'),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open register'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400)); // route transition

  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), '7');
  await tester.pump(const Duration(milliseconds: 500)); // let the debounce fire
  await tester.pump();

  await tester.enterText(fields.at(1), kEmail);
  await tester.enterText(fields.at(2), kPassword);
  await tester.enterText(fields.at(3), kPassword);
}

/// Taps SUBMIT and lets the code request finish.
Future<void> submit(WidgetTester tester) async {
  await tester.tap(find.text('SUBMIT FOR APPROVAL'));
  await tester.pump(); // resolve the request
  await tester.pump(const Duration(milliseconds: 400)); // dialog transition
}

/// The dialog's own code field (the page's fields are still in the tree).
Finder otpField() => find.descendant(
  of: find.byType(RegistrationOtpDialog),
  matching: find.byType(TextField),
);

/// Types [otp] into the dialog and taps "Verify and register".
Future<void> verify(WidgetTester tester, {String otp = kOtp}) async {
  await tester.enterText(otpField(), otp);
  await tester.tap(find.text('Verify and register'));
  await tester.pump(); // resolve the registration
  await tester.pump(const Duration(milliseconds: 400)); // dialog transition
}

/// A message inside the registration page (a snackbar renders once per
/// registered Scaffold, and the launcher route is still built).
Finder pageMessage(String text) => find.descendant(
  of: find.byType(StudentRegisterPage),
  matching: find.text(text),
);

/// Tears the tree down so the countdown timer is cancelled.
Future<void> disposeTree(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
}

void main() {
  group('code request', () {
    testWidgets('a successful request opens the dialog with the address', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpRegistration(tester, service);

      await submit(tester);

      expect(service.otpCalls, 1);
      expect(service.lastEmail, kEmail);
      expect(service.registerCalls, 0, reason: 'nothing is sent before the code');
      expect(find.text('Verify your email'), findsOneWidget);
      expect(
        find.text('We sent a 6-digit code to $kEmail.'),
        findsOneWidget,
        reason: 'the student typed this address themselves, so showing it is fine',
      );

      await disposeTree(tester);
    });

    testWidgets('a rate-limited request keeps the form and opens no dialog', (
      tester,
    ) async {
      final service = FakeAuthService(
        otpOutcome: RegistrationOtpOutcome.rateLimited,
      );
      await pumpRegistration(tester, service);

      await submit(tester);

      expect(service.registerCalls, 0);
      expect(find.text('Verify your email'), findsNothing);
      expect(find.text('Create Student Account'), findsOneWidget);
      expect(pageMessage(kRateLimitMessage), findsOneWidget);
    });

    testWidgets('a 503 keeps the form and explains the mail problem', (
      tester,
    ) async {
      final service = FakeAuthService(
        otpOutcome: RegistrationOtpOutcome.mailUnavailable,
      );
      await pumpRegistration(tester, service);

      await submit(tester);

      expect(find.text('Verify your email'), findsNothing);
      expect(find.text('Create Student Account'), findsOneWidget);
      expect(pageMessage(kMailMessage), findsOneWidget);
    });

    testWidgets('a network failure keeps the form with the connection message', (
      tester,
    ) async {
      final service = FakeAuthService(
        otpOutcome: RegistrationOtpOutcome.networkError,
      );
      await pumpRegistration(tester, service);

      await submit(tester);

      expect(find.text('Verify your email'), findsNothing);
      expect(find.text('Create Student Account'), findsOneWidget);
      expect(pageMessage(kNetworkMessage), findsOneWidget);
    });
  });

  group('code entry', () {
    testWidgets('the code field keeps digits only, six at most', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpRegistration(tester, service);
      await submit(tester);

      await tester.enterText(otpField(), 'a1b2c3d4e5f6g7h8');
      await tester.pump();

      final widget = tester.widget<TextField>(otpField());
      expect(widget.controller!.text, kOtp);
      expect(service.registerCalls, 0);

      await disposeTree(tester);
    });

    testWidgets('an incomplete code is blocked before any request', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpRegistration(tester, service);
      await submit(tester);

      await verify(tester, otp: '123');

      expect(service.registerCalls, 0);
      expect(
        find.text('Enter the 6-digit code from your email.'),
        findsOneWidget,
      );
      expect(find.text('Verify your email'), findsOneWidget);

      await disposeTree(tester);
    });

    testWidgets('resend is disabled for 60 seconds, then works', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpRegistration(tester, service);
      await submit(tester);

      final resend = find.byKey(const Key('resend-code'));

      expect(find.text('Resend code (60s)'), findsOneWidget);
      expect(
        tester.widget<TextButton>(resend).onPressed,
        isNull,
        reason: 'the backend cooldown must be respected',
      );

      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Resend code (59s)'), findsOneWidget);

      await tester.pump(const Duration(seconds: 59));
      expect(find.text('Resend code'), findsOneWidget);
      expect(tester.widget<TextButton>(resend).onPressed, isNotNull);

      await tester.tap(resend);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(service.otpCalls, 2);
      expect(find.text('Resend code (60s)'), findsOneWidget);

      await disposeTree(tester);
    });

    testWidgets('both buttons are disabled while a registration is in flight', (
      tester,
    ) async {
      final service = FakeAuthService()
        ..pendingRegister = Completer<RegistrationResult>();
      await pumpRegistration(tester, service);
      await submit(tester);

      await tester.enterText(otpField(), kOtp);
      await tester.tap(find.text('Verify and register'));
      await tester.pump();

      expect(service.registerCalls, 1);
      expect(find.text('Verify and register'), findsNothing); // spinner instead
      expect(
        tester.widget<TextButton>(find.byKey(const Key('resend-code'))).onPressed,
        isNull,
      );

      service.pendingRegister!.complete(
        const RegistrationResult(
          RegistrationOutcome.registered,
          message: kRegisteredMessage,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(RegistrationOtpDialog), findsNothing);
      expect(service.registerCalls, 1, reason: 'a second tap must not resend');
    });
  });

  group('verification outcomes', () {
    Future<void> expectDialogError(
      WidgetTester tester,
      RegistrationResult result,
      String message,
    ) async {
      final service = FakeAuthService(registerResult: result);
      await pumpRegistration(tester, service);
      await submit(tester);

      await verify(tester);

      expect(service.registerCalls, 1);
      expect(service.lastOtp, kOtp);
      expect(find.text('Verify your email'), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(service.lastRollNumber, '7');

      await disposeTree(tester);
    }

    testWidgets('a wrong or expired code keeps the dialog open', (
      tester,
    ) async {
      await expectDialogError(
        tester,
        const RegistrationResult(RegistrationOutcome.wrongCode),
        kWrongCodeMessage,
      );
    });

    testWidgets('429 keeps the dialog open with the rate-limit message', (
      tester,
    ) async {
      await expectDialogError(
        tester,
        const RegistrationResult(RegistrationOutcome.rateLimited),
        kRateLimitMessage,
      );
    });

    testWidgets('503 keeps the dialog open with the mail message', (
      tester,
    ) async {
      await expectDialogError(
        tester,
        const RegistrationResult(RegistrationOutcome.mailUnavailable),
        kMailMessage,
      );
    });

    testWidgets('a network failure keeps the dialog open', (tester) async {
      await expectDialogError(
        tester,
        const RegistrationResult(RegistrationOutcome.networkError),
        kNetworkMessage,
      );
    });

    testWidgets('an unrelated refusal closes the dialog and shows its message', (
      tester,
    ) async {
      final service = FakeAuthService(
        registerResult: const RegistrationResult(
          RegistrationOutcome.failed,
          message: 'Roll number already registered',
        ),
      );
      await pumpRegistration(tester, service);
      await submit(tester);

      await verify(tester);

      expect(find.byType(RegistrationOtpDialog), findsNothing);
      expect(
        find.text('Create Student Account'),
        findsOneWidget,
        reason: 'the form stays so the student can fix the problem',
      );
      expect(pageMessage('Roll number already registered'), findsOneWidget);
    });

    testWidgets('a new code can be typed after a wrong one', (tester) async {
      final service = FakeAuthService(
        registerResult: const RegistrationResult(RegistrationOutcome.wrongCode),
      );
      await pumpRegistration(tester, service);
      await submit(tester);

      await verify(tester, otp: '111111');
      expect(find.text(kWrongCodeMessage), findsOneWidget);

      service.registerResult = const RegistrationResult(
        RegistrationOutcome.registered,
        message: kRegisteredMessage,
      );
      await verify(tester);

      expect(service.registerCalls, 2);
      expect(service.lastOtp, kOtp);
      expect(find.byType(RegistrationOtpDialog), findsNothing);
      expect(find.text(kRegisteredMessage), findsOneWidget);
    });
  });

  group('success and cancel', () {
    testWidgets('success shows the snackbar and returns to login', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpRegistration(tester, service);
      await submit(tester);

      await verify(tester);
      // The page pop is real; this SDK's route transition needs longer than
      // one 400 ms frame before the route is dropped from the tree.
      await tester.pump(const Duration(milliseconds: 500));

      expect(service.registerCalls, 1);
      expect(service.lastEmail, kEmail);
      expect(find.text(kRegisteredMessage), findsOneWidget);
      expect(find.byType(StudentRegisterPage), findsNothing);
      expect(find.text('open register'), findsOneWidget);
    });

    testWidgets('cancel closes the dialog and keeps the form', (tester) async {
      final service = FakeAuthService();
      await pumpRegistration(tester, service);
      await submit(tester);

      await tester.tap(find.byKey(const Key('cancel-registration-otp')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(RegistrationOtpDialog), findsNothing);
      expect(find.text('Create Student Account'), findsOneWidget);
      expect(service.registerCalls, 0);
    });
  });
}
