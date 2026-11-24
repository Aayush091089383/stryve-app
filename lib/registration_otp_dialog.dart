import 'dart:async';

import 'package:flutter/material.dart';

import 'services/auth_service.dart';
import 'utils/glass_container.dart';

// ============================================================
// REGISTRATION EMAIL VERIFICATION DIALOG
// ============================================================
//
// Shown after the registration form validates and the backend has accepted a
// code request. It collects the 6-digit code, sends it with the registration
// and keeps the student here until the code is accepted or the server refuses
// for a reason the form already knows how to explain.
//
// Nothing on this screen logs, stores or echoes the code: the field is a plain
// controller and every message comes from the fixed strings below.
//
// Glass look: the shared faux-glass widgets paint the depth (no BackdropFilter),
// so the dialog costs the same per frame as the rest of the app.

class RegistrationOtpDialog extends StatefulWidget {
  const RegistrationOtpDialog({
    super.key,
    required this.email,
    required this.service,
    required this.onRegister,
  });

  /// The address the student typed. Unlike the forgot-password screen this may
  /// be shown: the student is registering that address themselves.
  final String email;

  /// Used for "Resend code".
  final AuthService service;

  /// Sends the registration with the collected code and reports what happened.
  final Future<RegistrationResult> Function(String otp) onRegister;

  /// The backend allows one new code per 60 seconds, so "Resend code" waits the
  /// same amount of time as well.
  static const int resendCooldownSeconds = 60;

  /// What the student sees when this dialog is still open after a code problem.
  static const String wrongCodeMessage = 'That code is incorrect or expired.';

  /// One fixed sentence per request outcome, shared with the registration page
  /// so the two screens can never disagree about what a failure means.
  static String messageFor(RegistrationOtpOutcome outcome) {
    switch (outcome) {
      case RegistrationOtpOutcome.success:
        return '';
      case RegistrationOtpOutcome.rateLimited:
        return 'Too many attempts. Please wait a minute and try again.';
      case RegistrationOtpOutcome.mailUnavailable:
        return 'Email service is unavailable. Try again later.';
      case RegistrationOtpOutcome.networkError:
        return "Can't reach the server. Check your connection.";
      case RegistrationOtpOutcome.unknownError:
        return 'Something went wrong. Please try again.';
    }
  }

  @override
  State<RegistrationOtpDialog> createState() => _RegistrationOtpDialogState();
}

class _RegistrationOtpDialogState extends State<RegistrationOtpDialog> {
  final TextEditingController _otpController = TextEditingController();

  Timer? _countdown;

  /// Seconds still left before "Resend code" is allowed again (0 = ready).
  int _secondsLeft = 0;

  bool _isBusy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // The page has just asked for a code, so the cooldown starts now.
    _startCountdown();
  }

  @override
  void dispose() {
    _countdown?.cancel();
    _otpController.dispose();
    super.dispose();
  }

  // ==========================================================
  // HELPERS
  // ==========================================================

  /// One fixed sentence per registration outcome. Keeping the mapping here
  /// (instead of showing the backend's `detail`) guarantees a code or a
  /// password can never end up in a message.
  String _messageFor(RegistrationOutcome outcome) {
    switch (outcome) {
      case RegistrationOutcome.registered:
        return '';
      case RegistrationOutcome.wrongCode:
        return RegistrationOtpDialog.wrongCodeMessage;
      case RegistrationOutcome.rateLimited:
        return 'Too many attempts. Please wait a minute and try again.';
      case RegistrationOutcome.mailUnavailable:
        return 'Email service is unavailable. Try again later.';
      case RegistrationOutcome.networkError:
        return "Can't reach the server. Check your connection.";
      case RegistrationOutcome.failed:
        return 'Something went wrong. Please try again.';
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() {
      _error = message;
    });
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
      _secondsLeft = RegistrationOtpDialog.resendCooldownSeconds;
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
  // ACTIONS
  // ==========================================================

  Future<void> _resendCode() async {
    if (_isBusy || _secondsLeft > 0) return;

    setState(() {
      _isBusy = true;
      _error = null;
    });

    final outcome = await widget.service.requestRegistrationOtp(widget.email);
    if (!mounted) return;

    setState(() {
      _isBusy = false;
    });

    if (outcome != RegistrationOtpOutcome.success) {
      _showError(RegistrationOtpDialog.messageFor(outcome));
      return;
    }

    // Inside the server's cooldown a 200 means no new email was sent, so the
    // countdown restarts in both cases.
    _startCountdown();
  }

  Future<void> _verifyAndRegister() async {
    if (_isBusy) return;

    final otp = _otpController.text.trim();
    if (otp.length != 6) {
      _showError('Enter the 6-digit code from your email.');
      return;
    }

    setState(() {
      _isBusy = true;
      _error = null;
    });

    final result = await widget.onRegister(otp);
    if (!mounted) return;

    switch (result.outcome) {
      case RegistrationOutcome.registered:
        setState(() {
          _isBusy = false;
        });
        Navigator.of(context).pop(result);
      case RegistrationOutcome.wrongCode:
      case RegistrationOutcome.rateLimited:
      case RegistrationOutcome.mailUnavailable:
      case RegistrationOutcome.networkError:
        // The dialog stays open: the student still needs to finish this step.
        setState(() {
          _isBusy = false;
          _error = _messageFor(result.outcome);
        });
      case RegistrationOutcome.failed:
        // Something the form already explains (duplicate roll number, an
        // ineligible student). Hand it back so the page shows its usual
        // message and the student can fix the form.
        setState(() {
          _isBusy = false;
        });
        Navigator.of(context).pop(result);
    }
  }

  // ==========================================================
  // UI
  // ==========================================================

  @override
  Widget build(BuildContext context) {
    final canResend = !_isBusy && _secondsLeft == 0;

    return Padding(
      // Keep the sheet above the on-screen keyboard.
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: GlassContainer(
          width: double.infinity,
          padding: const EdgeInsets.all(24),
          borderRadius: 24,
          blurStrength: 25,
          opacity: 0.9,
          borderOpacity: 0.5,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.mark_email_read_rounded,
                  size: 44,
                  color: GlassColors.primaryBlue,
                ),

                const SizedBox(height: 14),

                Text(
                  'Verify your email',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: GlassColors.headingOf(context),
                    letterSpacing: -0.5,
                  ),
                ),

                const SizedBox(height: 10),

                Text(
                  'We sent a 6-digit code to ${widget.email}.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.45,
                    color: GlassColors.secondaryTextOf(context),
                  ),
                ),

                const SizedBox(height: 20),

                GlassTextField(
                  controller: _otpController,
                  keyboardType: TextInputType.number,
                  labelText: '6-digit code',
                  hintText: '123456',
                  prefixIcon: const Icon(Icons.pin_rounded),
                  onChanged: _onOtpChanged,
                  enabled: !_isBusy,
                ),

                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    key: const Key('otp-error'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.4,
                      color: GlassColors.error,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],

                const SizedBox(height: 20),

                GlassButton(
                  onPressed: _isBusy ? null : _verifyAndRegister,
                  isLoading: _isBusy,
                  height: 52,
                  borderRadius: 16,
                  color: GlassColors.primaryBlue,
                  child: const Text(
                    'Verify and register',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                      color: Colors.white,
                    ),
                  ),
                ),

                const SizedBox(height: 4),

                TextButton(
                  key: const Key('resend-code'),
                  onPressed: canResend ? _resendCode : null,
                  child: Text(
                    _secondsLeft > 0
                        ? 'Resend code (${_secondsLeft}s)'
                        : 'Resend code',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: canResend
                          ? GlassColors.primaryBlue
                          : GlassColors.disabledOf(context),
                    ),
                  ),
                ),

                TextButton(
                  key: const Key('cancel-registration-otp'),
                  onPressed: _isBusy
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: GlassColors.secondaryTextOf(context),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
