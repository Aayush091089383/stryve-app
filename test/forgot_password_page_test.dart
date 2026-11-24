// Widget tests for the student "Forgot password?" screen.
//
// A fake AuthService stands in for the network: no backend is contacted, no
// real account, code or password is involved, and the production
// AuthService/HTTP mapping is covered separately by its own status-code table.
//
// Pinned here:
//   * the Gmail validator blocks a request before anything is sent;
//   * a successful request always shows the neutral notice and moves to step 2;
//   * the code field keeps digits only, six at most;
//   * "Resend code" is disabled for 60 seconds, then works;
//   * every backend outcome maps to its own sentence;
//   * success shows "Password changed. Please log in." and returns to login.
//
// The countdown is a real periodic timer, so these tests pump explicit
// durations instead of pumpAndSettle and dispose the page before finishing.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:stryve/forgot_password_page.dart';
import 'package:stryve/services/auth_service.dart';

// ---------------------------------------------------------------------------
// Fixtures
// ---------------------------------------------------------------------------

const String kEmail = 'campus.csync.student7@gmail.com';
const String kOtp = '123456';
const String kPassword = 'Campus@2026';

const String kNeutralNotice =
    "If an account exists for this email, we've sent a code.";

/// Answers from the outcome table instead of an HTTP call.
class FakeAuthService extends AuthService {
  FakeAuthService({
    this.requestOutcome = PasswordResetOutcome.success,
    this.resetOutcome = PasswordResetOutcome.success,
  });

  PasswordResetOutcome requestOutcome;
  PasswordResetOutcome resetOutcome;

  int requestCalls = 0;
  int resetCalls = 0;
  String? lastEmail;
  String? lastOtp;
  String? lastPassword;

  @override
  Future<PasswordResetOutcome> requestPasswordReset(String email) async {
    requestCalls++;
    lastEmail = email;
    return requestOutcome;
  }

  @override
  Future<PasswordResetOutcome> resetPassword(
    String email,
    String otp,
    String newPassword,
  ) async {
    resetCalls++;
    lastEmail = email;
    lastOtp = otp;
    lastPassword = newPassword;
    return resetOutcome;
  }
}

/// Pushes the page from a launcher route, the way the login page does, so the
/// success path can assert that we end up back on the launcher.
Future<void> pumpForgotPassword(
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
                builder: (_) => ForgotPasswordPage(service: service),
              ),
            ),
            child: const Text('open forgot password'),
          ),
        ),
      ),
    ),
  );

  await tester.tap(find.text('open forgot password'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400)); // route transition
}

/// One frame for the request, one for the setState that follows it.
Future<void> letRequestFinish(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
}

/// Step 1 -> step 2 with a successful request.
Future<void> reachStepTwo(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).first, kEmail);
  await tester.tap(find.text('Send code'));
  await letRequestFinish(tester);
}

Future<void> fillResetForm(
  WidgetTester tester, {
  String otp = kOtp,
  String password = kPassword,
  String? confirm,
}) async {
  final fields = find.byType(TextField);
  await tester.enterText(fields.at(0), otp);
  await tester.enterText(fields.at(1), password);
  await tester.enterText(fields.at(2), confirm ?? password);
}

/// Tears the tree down so the countdown timer is cancelled.
Future<void> disposePage(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
}

/// A snackbar message inside the forgot-password screen.
///
/// [ScaffoldMessenger] renders one SnackBar per registered Scaffold, and the
/// launcher route below this page is still built, so the message also exists
/// outside the page. Scoping the finder to the page pins the copy the user
/// actually looks at.
Finder pageMessage(String text) => find.descendant(
  of: find.byType(ForgotPasswordPage),
  matching: find.text(text),
);

void main() {
  group('step 1 - email', () {
    testWidgets('an empty email is rejected before any request', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);

      await tester.tap(find.text('Send code'));
      await letRequestFinish(tester);

      expect(pageMessage('Please enter your Gmail address.'), findsOneWidget);
      expect(service.requestCalls, 0);
      expect(find.text('Step 1 of 2'), findsOneWidget);
    });

    testWidgets('a non-Gmail address is rejected before any request', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);

      await tester.enterText(find.byType(TextField).first, 'student@yahoo.com');
      await tester.tap(find.text('Send code'));
      await letRequestFinish(tester);

      expect(pageMessage('Please enter a valid Gmail address.'), findsOneWidget);
      expect(service.requestCalls, 0);
      expect(find.text('Step 1 of 2'), findsOneWidget);
    });

    testWidgets('a rate-limited request stays on step 1 with the 429 message', (
      tester,
    ) async {
      final service = FakeAuthService(
        requestOutcome: PasswordResetOutcome.rateLimited,
      );
      await pumpForgotPassword(tester, service);

      await tester.enterText(find.byType(TextField).first, kEmail);
      await tester.tap(find.text('Send code'));
      await letRequestFinish(tester);

      expect(
        pageMessage('Too many attempts. Please wait a minute and try again.'),
        findsOneWidget,
      );
      expect(find.text('Step 1 of 2'), findsOneWidget);
      expect(find.text(kNeutralNotice), findsNothing);
    });
  });

  group('step 2 - code and new password', () {
    testWidgets('a successful request shows the neutral notice and step 2', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);

      await reachStepTwo(tester);

      expect(service.requestCalls, 1);
      expect(service.lastEmail, kEmail);
      expect(find.text(kNeutralNotice), findsOneWidget);
      expect(find.text('Step 2 of 2'), findsOneWidget);
      expect(find.text('Send code'), findsNothing);

      // The address itself is never confirmed to exist.
      expect(find.textContaining('sent to'), findsNothing);

      await disposePage(tester);
    });

    testWidgets('the code field keeps digits only, six at most', (tester) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);
      await reachStepTwo(tester);

      final otpField = find.byType(TextField).at(0);
      await tester.enterText(otpField, 'a1b2c3d4e5f6g7h8');
      await tester.pump();

      final widget = tester.widget<TextField>(otpField);
      expect(widget.controller!.text, '123456');

      await disposePage(tester);
    });

    testWidgets('resend is disabled for 60 seconds, then works', (tester) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);
      await reachStepTwo(tester);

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
      await letRequestFinish(tester);

      expect(service.requestCalls, 2);
      expect(find.text('Resend code (60s)'), findsOneWidget);

      await disposePage(tester);
    });

    testWidgets('a short password is blocked before any request', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);
      await reachStepTwo(tester);

      await fillResetForm(tester, password: 'abc');
      await tester.tap(find.text('Reset password'));
      await letRequestFinish(tester);

      expect(
        pageMessage('Password must be at least 6 characters.'),
        findsOneWidget,
      );
      expect(service.resetCalls, 0);

      await disposePage(tester);
    });

    testWidgets('mismatched passwords are blocked before any request', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);
      await reachStepTwo(tester);

      await fillResetForm(tester, confirm: 'Different@2026');
      await tester.tap(find.text('Reset password'));
      await letRequestFinish(tester);

      expect(pageMessage('Passwords do not match.'), findsOneWidget);
      expect(service.resetCalls, 0);

      await disposePage(tester);
    });

    testWidgets('an incomplete code is blocked before any request', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);
      await reachStepTwo(tester);

      await fillResetForm(tester, otp: '123');
      await tester.tap(find.text('Reset password'));
      await letRequestFinish(tester);

      expect(
        pageMessage('Enter the 6-digit code from your email.'),
        findsOneWidget,
      );
      expect(service.resetCalls, 0);

      await disposePage(tester);
    });
  });

  group('backend outcomes', () {
    Future<void> expectResetMessage(
      WidgetTester tester,
      PasswordResetOutcome outcome,
      String message,
    ) async {
      final service = FakeAuthService(resetOutcome: outcome);
      await pumpForgotPassword(tester, service);
      await reachStepTwo(tester);

      await fillResetForm(tester);
      await tester.tap(find.text('Reset password'));
      await letRequestFinish(tester);

      expect(service.resetCalls, 1);
      expect(service.lastOtp, kOtp);
      expect(service.lastPassword, kPassword);
      expect(pageMessage(message), findsOneWidget);
      expect(find.text('Step 2 of 2'), findsOneWidget);

      await disposePage(tester);
    }

    testWidgets('a wrong or expired code maps to the code message', (
      tester,
    ) async {
      await expectResetMessage(
        tester,
        PasswordResetOutcome.wrongCode,
        'That code is incorrect or expired.',
      );
    });

    testWidgets('a weak password maps to the password rule', (tester) async {
      await expectResetMessage(
        tester,
        PasswordResetOutcome.weakPassword,
        'Password must be at least 6 characters.',
      );
    });

    testWidgets('429 maps to the rate-limit message', (tester) async {
      await expectResetMessage(
        tester,
        PasswordResetOutcome.rateLimited,
        'Too many attempts. Please wait a minute and try again.',
      );
    });

    testWidgets('503 maps to the mail-unavailable message', (tester) async {
      await expectResetMessage(
        tester,
        PasswordResetOutcome.mailUnavailable,
        'Email service is unavailable. Try again later.',
      );
    });

    testWidgets('a network failure maps to the connection message', (
      tester,
    ) async {
      await expectResetMessage(
        tester,
        PasswordResetOutcome.networkError,
        "Can't reach the server. Check your connection.",
      );
    });
  });

  group('success', () {
    testWidgets('shows the login snackbar and returns to the launcher', (
      tester,
    ) async {
      final service = FakeAuthService();
      await pumpForgotPassword(tester, service);
      await reachStepTwo(tester);

      await fillResetForm(tester);
      await tester.tap(find.text('Reset password'));
      await letRequestFinish(tester);
      // The pop is real; this SDK's route transition needs longer than one
      // 400 ms frame before the route is dropped from the tree.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));

      expect(service.resetCalls, 1);
      expect(service.lastEmail, kEmail);
      expect(find.text('Password changed. Please log in.'), findsOneWidget);
      expect(find.byType(ForgotPasswordPage), findsNothing);
      expect(find.text('open forgot password'), findsOneWidget);
    });
  });
}
