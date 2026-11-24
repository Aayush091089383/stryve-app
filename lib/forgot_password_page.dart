import 'dart:async';

import 'package:flutter/material.dart';

import 'services/auth_service.dart';
import 'utils/glass_container.dart';
import 'utils/validators.dart';

// ============================================================
// STUDENT FORGOT PASSWORD PAGE
// ============================================================
//
// One screen, two steps:
//   1. ask the backend to email a 6-digit code;
//   2. enter that code plus a new password.
//
// Both calls go through [AuthService], which maps HTTP status codes to a
// [PasswordResetOutcome]. Nothing on this page logs, stores or echoes the code
// or the password: the fields are plain controllers and every message shown to
// the user comes from the fixed strings below.
//
// Glass look: the shared faux-glass widgets paint the depth (no BackdropFilter),
// so this screen scrolls at the same frame budget as the rest of the app.

class ForgotPasswordPage extends StatefulWidget {
  const ForgotPasswordPage({super.key, this.service});

  /// Optional injected service (tests); defaults to the real one.
  final AuthService? service;

  /// The backend allows one new code per 60 seconds, so "Resend code" waits
  /// the same amount of time as well.
  static const int resendCooldownSeconds = 60;

  /// Same minimum the registration form enforces.
  static const int minPasswordLength = 6;

  @override
  State<ForgotPasswordPage> createState() => _ForgotPasswordPageState();
}

class _ForgotPasswordPageState extends State<ForgotPasswordPage> {
  /// Shown whatever the server says, so the screen never reveals whether an
  /// address has an account.
  static const String neutralNotice =
      "If an account exists for this email, we've sent a code.";

  static const String passwordRuleMessage =
      'Password must be at least 6 characters.';

  final TextEditingController _emailController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _confirmPasswordController =
      TextEditingController();

  AuthService? _ownedService;

  AuthService get _service =>
      widget.service ?? (_ownedService ??= AuthService());

  Timer? _countdown;

  /// 1 = request a code, 2 = enter the code and a new password.
  int _step = 1;

  /// Seconds still left before "Resend code" is allowed again (0 = ready).
  int _secondsLeft = 0;

  bool _isBusy = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;

  @override
  void dispose() {
    _countdown?.cancel();
    _emailController.dispose();
    _otpController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  // ==========================================================
  // HELPERS
  // ==========================================================

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  /// One fixed sentence per outcome. Keeping the mapping here (instead of
  /// showing the backend's `detail`) guarantees a code or a password can never
  /// end up in a message.
  String _messageFor(PasswordResetOutcome outcome) {
    switch (outcome) {
      case PasswordResetOutcome.success:
        return '';
      case PasswordResetOutcome.wrongCode:
        return 'That code is incorrect or expired.';
      case PasswordResetOutcome.weakPassword:
        return passwordRuleMessage;
      case PasswordResetOutcome.rateLimited:
        return 'Too many attempts. Please wait a minute and try again.';
      case PasswordResetOutcome.mailUnavailable:
        return 'Email service is unavailable. Try again later.';
      case PasswordResetOutcome.networkError:
        return "Can't reach the server. Check your connection.";
      case PasswordResetOutcome.unknownError:
        return 'Something went wrong. Please try again.';
    }
  }

  /// Digits only, at most six, without changing the shared text field widget.
  void _onOtpChanged(String value) {
    final digits = value.replaceAll(RegExp(r'[^0-9]'), '');
    final limited = digits.length > 6 ? digits.substring(0, 6) : digits;
    if (limited == value) return;

    _otpController.value = TextEditingValue(
      text: limited,
      selection: TextSelection.collapsed(offset: limited.length),
    );
  }

  void _startCountdown() {
    _countdown?.cancel();
    setState(() {
      _secondsLeft = ForgotPasswordPage.resendCooldownSeconds;
    });

    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() {
        _secondsLeft--;
        if (_secondsLeft <= 0) {
          _secondsLeft = 0;
          timer.cancel();
        }
      });
    });
  }

  // ==========================================================
  // STEP 1 - ASK FOR A CODE
  // ==========================================================

  Future<void> _sendCode() async {
    final email = _emailController.text.trim();

    final emailError = validateGmail(email);
    if (emailError != null) {
      _showMessage(emailError);
      return;
    }

    setState(() {
      _isBusy = true;
    });

    final outcome = await _service.requestPasswordReset(email);
    if (!mounted) return;

    setState(() {
      _isBusy = false;
    });

    if (outcome != PasswordResetOutcome.success) {
      // Stay on step 1: the code was never sent, so the next step would only
      // strand the user.
      _showMessage(_messageFor(outcome));
      return;
    }

    setState(() {
      _step = 2;
    });
    _startCountdown();
  }

  // ==========================================================
  // STEP 2 - SET A NEW PASSWORD
  // ==========================================================

  Future<void> _resendCode() async {
    if (_isBusy || _secondsLeft > 0) return;

    setState(() {
      _isBusy = true;
    });

    final outcome = await _service.requestPasswordReset(
      _emailController.text.trim(),
    );
    if (!mounted) return;

    setState(() {
      _isBusy = false;
    });

    if (outcome != PasswordResetOutcome.success) {
      _showMessage(_messageFor(outcome));
      return;
    }

    // Inside the server's cooldown a 200 means no new email was sent, so the
    // countdown restarts in both cases.
    _startCountdown();
  }

  Future<void> _resetPassword() async {
    final password = _passwordController.text;
    final confirmPassword = _confirmPasswordController.text;

    if (_otpController.text.trim().length != 6) {
      _showMessage('Enter the 6-digit code from your email.');
      return;
    }

    if (password.length < ForgotPasswordPage.minPasswordLength) {
      _showMessage(passwordRuleMessage);
      return;
    }

    if (password != confirmPassword) {
      _showMessage('Passwords do not match.');
      return;
    }

    setState(() {
      _isBusy = true;
    });

    final outcome = await _service.resetPassword(
      _emailController.text.trim(),
      _otpController.text.trim(),
      password,
    );
    if (!mounted) return;

    setState(() {
      _isBusy = false;
    });

    if (outcome != PasswordResetOutcome.success) {
      _showMessage(_messageFor(outcome));
      return;
    }

    _countdown?.cancel();
    _showMessage('Password changed. Please log in.');

    // This page is pushed from the student login page, so popping returns the
    // student there. The messenger lives above the navigator, so the snackbar
    // survives the pop.
    final navigator = Navigator.of(context);
    if (navigator.canPop()) {
      navigator.pop();
    }
  }

  // ==========================================================
  // UI
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Forgot Password')),
      body: GlassBackground(
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const SizedBox(height: 24),

                GlassContainer(
                  width: 90,
                  height: 90,
                  borderRadius: 24,
                  blurStrength: 25,
                  opacity: 0.8,
                  borderOpacity: 0.5,
                  padding: const EdgeInsets.all(20),
                  child: const Icon(
                    Icons.lock_reset_rounded,
                    size: 44,
                    color: GlassColors.primaryBlue,
                  ),
                ),

                const SizedBox(height: 18),

                Text(
                  _step == 1 ? 'Forgot your password?' : 'Check your email',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: GlassColors.headingOf(context),
                    letterSpacing: -0.5,
                  ),
                ),

                const SizedBox(height: 8),

                Text(
                  'Step $_step of 2',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: GlassColors.secondaryTextOf(context),
                  ),
                ),

                const SizedBox(height: 28),

                if (_step == 1)
                  ..._buildRequestStep(context)
                else
                  ..._buildResetStep(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildRequestStep(BuildContext context) {
    return [
      Text(
        'Enter the Gmail address on your account and we will email you a '
        '6-digit code.',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 15,
          height: 1.5,
          color: GlassColors.secondaryTextOf(context),
        ),
      ),

      const SizedBox(height: 24),

      GlassTextField(
        controller: _emailController,
        keyboardType: TextInputType.emailAddress,
        labelText: 'Gmail',
        hintText: 'example@gmail.com',
        prefixIcon: const Icon(Icons.email_rounded),
        enabled: !_isBusy,
      ),

      const SizedBox(height: 28),

      GlassButton(
        onPressed: _isBusy ? null : _sendCode,
        isLoading: _isBusy,
        height: 56,
        borderRadius: 16,
        color: GlassColors.primaryBlue,
        child: const Text(
          'Send code',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
            color: Colors.white,
          ),
        ),
      ),
    ];
  }

  List<Widget> _buildResetStep(BuildContext context) {
    final canResend = !_isBusy && _secondsLeft == 0;

    return [
      Text(
        neutralNotice,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 14,
          height: 1.45,
          color: GlassColors.secondaryTextOf(context),
        ),
      ),

      const SizedBox(height: 24),

      // OTP
      GlassTextField(
        controller: _otpController,
        keyboardType: TextInputType.number,
        labelText: '6-digit code',
        hintText: '123456',
        prefixIcon: const Icon(Icons.pin_rounded),
        onChanged: _onOtpChanged,
        enabled: !_isBusy,
      ),

      const SizedBox(height: 16),

      // NEW PASSWORD
      GlassTextField(
        controller: _passwordController,
        obscureText: _obscurePassword,
        labelText: 'New password',
        hintText:
            'At least ${ForgotPasswordPage.minPasswordLength} characters',
        prefixIcon: const Icon(Icons.lock_rounded),
        enabled: !_isBusy,
        suffixIcon: IconButton(
          icon: Icon(
            _obscurePassword
                ? Icons.visibility_rounded
                : Icons.visibility_off_rounded,
            color: GlassColors.secondaryTextOf(context),
          ),
          onPressed: () {
            setState(() {
              _obscurePassword = !_obscurePassword;
            });
          },
        ),
      ),

      const SizedBox(height: 16),

      // CONFIRM NEW PASSWORD
      GlassTextField(
        controller: _confirmPasswordController,
        obscureText: _obscureConfirmPassword,
        labelText: 'Confirm new password',
        hintText: 'Repeat the new password',
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        enabled: !_isBusy,
        suffixIcon: IconButton(
          icon: Icon(
            _obscureConfirmPassword
                ? Icons.visibility_rounded
                : Icons.visibility_off_rounded,
            color: GlassColors.secondaryTextOf(context),
          ),
          onPressed: () {
            setState(() {
              _obscureConfirmPassword = !_obscureConfirmPassword;
            });
          },
        ),
      ),

      const SizedBox(height: 28),

      GlassButton(
        onPressed: _isBusy ? null : _resetPassword,
        isLoading: _isBusy,
        height: 56,
        borderRadius: 16,
        color: GlassColors.primaryBlue,
        child: const Text(
          'Reset password',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            letterSpacing: 0.5,
            color: Colors.white,
          ),
        ),
      ),

      const SizedBox(height: 6),

      TextButton(
        key: const Key('resend-code'),
        onPressed: canResend ? _resendCode : null,
        child: Text(
          _secondsLeft > 0 ? 'Resend code (${_secondsLeft}s)' : 'Resend code',
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: canResend
                ? GlassColors.primaryBlue
                : GlassColors.disabledOf(context),
          ),
        ),
      ),
    ];
  }
}
