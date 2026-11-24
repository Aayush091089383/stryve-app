import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import '../config/environment.dart';
import '../student.dart';

/// Outcome of a forgot-password request or reset.
///
/// Deliberately coarse: the UI maps each value to one fixed sentence, so a
/// backend detail can never echo a code, a password or whether an account
/// exists.
enum PasswordResetOutcome {
  success,

  /// Wrong or expired code, or an unknown address (the backend answers both
  /// with the same generic 400).
  wrongCode,
  weakPassword,
  rateLimited,
  mailUnavailable,
  networkError,
  unknownError,
}

/// Outcome of asking the backend to email a registration code.
///
/// Same coarse style as [PasswordResetOutcome]: the UI owns the sentence, so a
/// backend detail can never surface here.
enum RegistrationOtpOutcome {
  success,
  rateLimited,
  mailUnavailable,
  networkError,

  /// Any other status (an unexpected 5xx, for example).
  unknownError,
}

/// What `POST /register` reported.
enum RegistrationOutcome {
  /// 200/201: the account request was created.
  registered,

  /// 400 from the code check: a wrong or expired code, or none at all.
  wrongCode,
  rateLimited,
  mailUnavailable,
  networkError,

  /// Any other refusal (duplicate roll number, ineligible student, ...).
  /// [RegistrationResult.message] carries the backend's own wording, which the
  /// registration form already shows.
  failed,
}

/// What `POST /register` reported, with the backend's own message for the
/// outcomes where the form shows it.
class RegistrationResult {
  const RegistrationResult(this.outcome, {this.message = ''});

  final RegistrationOutcome outcome;

  /// Backend `message`/`detail`; never a code or a password.
  final String message;
}

class AuthService {
  static const _storage = FlutterSecureStorage();

  /// Optional injected HTTP client (used by tests). Production code leaves
  /// this null so a short-lived client is created per validation call.
  final http.Client? client;

  AuthService({this.client});

  // Storage keys
  static const String _keyToken = 'auth_token';
  static const String _keyTokenExpiry = 'token_expiry';
  static const String _keyStudentId = 'student_id';
  static const String _keyName = 'name';
  static const String _keyEmail = 'email';
  static const String _keyRollNumber = 'roll_number';
  static const String _keyBranch = 'branch';
  static const String _keyYear = 'year';
  static const String _keyDivision = 'division';
  static const String _keyBatch = 'batch';
  static const String _keyCollege = 'college';
  static const String _keyPhotoPath = 'photo_path';

  /// Save authentication data after successful login
  Future<void> saveAuthData({
    required String token,
    required String tokenExpiresAt,
    required String studentId,
    required String name,
    required String email,
    required String rollNumber,
    required String branch,
    required int year,
    required String division,
    required String batch,
    String college = 'Your College',
  }) async {
    await Future.wait([
      _storage.write(key: _keyToken, value: token),
      _storage.write(key: _keyTokenExpiry, value: tokenExpiresAt),
      _storage.write(key: _keyStudentId, value: studentId),
      _storage.write(key: _keyName, value: name),
      _storage.write(key: _keyEmail, value: email),
      _storage.write(key: _keyRollNumber, value: rollNumber),
      _storage.write(key: _keyBranch, value: branch),
      _storage.write(key: _keyYear, value: year.toString()),
      _storage.write(key: _keyDivision, value: division),
      _storage.write(key: _keyBatch, value: batch),
      _storage.write(key: _keyCollege, value: college),
    ]);
  }

  /// Get stored authentication token
  Future<String?> getToken() async {
    final token = await _storage.read(key: _keyToken);

    // Check if token is expired
    if (token != null) {
      final expiryStr = await _storage.read(key: _keyTokenExpiry);
      if (expiryStr != null) {
        try {
          final expiry = DateTime.parse(expiryStr);
          if (DateTime.now().isAfter(expiry)) {
            // Token expired - clear it
            await clearAuthData();
            return null;
          }
        } catch (e) {
          // Invalid expiry format - clear it
          await clearAuthData();
          return null;
        }
      }
    }

    return token;
  }

  /// Check if user is authenticated with a valid token
  Future<bool> isAuthenticated() async {
    final token = await getToken();
    return token != null;
  }

  /// Get stored student data (if authenticated)
  Future<Student?> getStudent() async {
    // Quick check: token exists and not expired
    final tokenOnly = await _storage.read(key: _keyToken);
    if (tokenOnly == null) return null;

    final expiryStr = await _storage.read(key: _keyTokenExpiry);
    if (expiryStr != null) {
      try {
        final expiry = DateTime.parse(expiryStr);
        if (DateTime.now().isAfter(expiry)) {
          await clearAuthData();
          return null;
        }
      } catch (e) {
        await clearAuthData();
        return null;
      }
    }

    // Token valid, now load student data
    try {
      final studentId = await _storage.read(key: _keyStudentId);
      final name = await _storage.read(key: _keyName);
      final email = await _storage.read(key: _keyEmail);
      final rollNumber = await _storage.read(key: _keyRollNumber);
      final branch = await _storage.read(key: _keyBranch);
      final yearStr = await _storage.read(key: _keyYear);
      final division = await _storage.read(key: _keyDivision);
      final batch = await _storage.read(key: _keyBatch);
      final college = await _storage.read(key: _keyCollege);
      final photoPath = await _storage.read(key: _keyPhotoPath);

      if (studentId == null ||
          name == null ||
          email == null ||
          rollNumber == null ||
          branch == null ||
          yearStr == null ||
          division == null ||
          batch == null) {
        // Incomplete data - clear it
        await clearAuthData();
        return null;
      }

      final year = int.tryParse(yearStr);
      if (year == null) {
        await clearAuthData();
        return null;
      }

      return Student(
        name: name,
        studentId: studentId,
        rollNumber: rollNumber,
        college: college ?? 'Your College',
        course: branch,
        year: year,
        division: division,
        batch: batch,
        token: tokenOnly,
        photoPath: photoPath,
      );
    } catch (e) {
      // Error reading data - clear it
      await clearAuthData();
      return null;
    }
  }

  /// Clear only student authentication data (logout)
  /// Does not affect teacher/admin credentials which use separate keys.
  Future<void> clearAuthData() async {
    await Future.wait([
      _storage.delete(key: _keyToken),
      _storage.delete(key: _keyTokenExpiry),
      _storage.delete(key: _keyStudentId),
      _storage.delete(key: _keyName),
      _storage.delete(key: _keyEmail),
      _storage.delete(key: _keyRollNumber),
      _storage.delete(key: _keyBranch),
      _storage.delete(key: _keyYear),
      _storage.delete(key: _keyDivision),
      _storage.delete(key: _keyBatch),
      _storage.delete(key: _keyCollege),
      _storage.delete(key: _keyPhotoPath),
    ]);
  }

  /// Log out of the student session.
  ///
  /// Revokes the token on the backend (best effort) and then clears the local
  /// student credentials. The server call is best effort on purpose: if the
  /// backend is unreachable the user must still be signed out locally, and the
  /// token simply expires later. Teacher credentials are never touched.
  ///
  /// Returns true when the backend confirmed the token was invalidated.
  Future<bool> logout() async {
    final token = await getToken();
    var revoked = false;

    if (token != null) {
      final httpClient = client ?? http.Client();
      final shouldCloseClient = client == null;

      try {
        final response = await httpClient.post(
          Uri.parse('${Environment.backendUrl}/logout'),
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
        );
        revoked = response.statusCode == 200;
      } catch (e) {
        // Unreachable backend - fall through and sign out locally.
      } finally {
        if (shouldCloseClient) {
          httpClient.close();
        }
      }
    }

    await clearAuthData();
    return revoked;
  }

  // ==========================================================
  // PASSWORD RESET (email OTP)
  // ==========================================================
  //
  // Both routes are unauthenticated and neither returns a session: they only
  // report what happened. The code and the new password travel in the request
  // body and are never logged, stored or returned here.

  /// Ask the backend to email a 6-digit reset code.
  ///
  /// The backend answers 200 whether or not the address has an account, so the
  /// caller must show the same neutral message either way.
  Future<PasswordResetOutcome> requestPasswordReset(String email) {
    return _postPasswordReset('/auth/forgot-password/request', {
      'email': email.trim(),
    });
  }

  /// Finish the reset with the emailed [otp] and the new password.
  Future<PasswordResetOutcome> resetPassword(
    String email,
    String otp,
    String newPassword,
  ) {
    return _postPasswordReset('/auth/forgot-password/reset', {
      'email': email.trim(),
      'otp': otp.trim(),
      'new_password': newPassword,
    });
  }

  Future<PasswordResetOutcome> _postPasswordReset(
    String path,
    Map<String, dynamic> body,
  ) async {
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;

    try {
      final response = await httpClient.post(
        Uri.parse('${Environment.backendUrl}$path'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(body),
      );

      switch (response.statusCode) {
        case 200:
        case 201:
          return PasswordResetOutcome.success;
        case 400:
          return PasswordResetOutcome.wrongCode;
        case 422:
          return PasswordResetOutcome.weakPassword;
        case 429:
          return PasswordResetOutcome.rateLimited;
        case 503:
          return PasswordResetOutcome.mailUnavailable;
        default:
          return PasswordResetOutcome.unknownError;
      }
    } catch (e) {
      // Unreachable server, DNS failure or timeout. The exception text is not
      // surfaced: some HTTP client messages quote the request body.
      return PasswordResetOutcome.networkError;
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  // ==========================================================
  // REGISTRATION (email OTP)
  // ==========================================================
  //
  // The code is bound to the "register" purpose on the server and is spent
  // only by a registration that otherwise succeeds. It travels in the request
  // body and is never logged, stored or echoed here.

  /// Ask the backend to email a 6-digit code for [email] before registering.
  ///
  /// The route answers 200 whether or not the address is already registered,
  /// so success only means "a code may be on its way".
  Future<RegistrationOtpOutcome> requestRegistrationOtp(String email) async {
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;

    try {
      final response = await httpClient.post(
        Uri.parse('${Environment.backendUrl}/auth/register-otp/request'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'email': email.trim()}),
      );

      switch (response.statusCode) {
        case 200:
        case 201:
          return RegistrationOtpOutcome.success;
        case 429:
          return RegistrationOtpOutcome.rateLimited;
        case 503:
          return RegistrationOtpOutcome.mailUnavailable;
        default:
          return RegistrationOtpOutcome.unknownError;
      }
    } catch (e) {
      // Unreachable server, DNS failure or timeout. The exception text is not
      // surfaced: some HTTP client messages quote the request body.
      return RegistrationOtpOutcome.networkError;
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  /// `POST /register`, with the emailed [emailOtp] when the form collected
  /// one.
  ///
  /// The backend ignores the field while REQUIRE_EMAIL_OTP_ON_REGISTER is off
  /// and requires it when on, so the client always sends the code it has.
  Future<RegistrationResult> registerStudent({
    required String rollNumber,
    required String email,
    required String password,
    required String confirmPassword,
    String? emailOtp,
  }) async {
    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;

    try {
      final response = await httpClient.post(
        Uri.parse('${Environment.backendUrl}/register'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({
          'roll_number': rollNumber.trim(),
          'email': email.trim(),
          'password': password,
          'confirm_password': confirmPassword,
          if (emailOtp != null) 'email_otp': emailOtp.trim(),
        }),
      );

      final data = _decodeObject(response.body);
      final message = (data?['message'] ?? data?['detail'] ?? '').toString();

      switch (response.statusCode) {
        case 200:
        case 201:
          return RegistrationResult(
            RegistrationOutcome.registered,
            message: message,
          );
        case 400:
          // The code check runs last on the server and is the only 400 that
          // names a code; a password or eligibility 400 is a form problem.
          if (emailOtp != null && message.toLowerCase().contains('code')) {
            return const RegistrationResult(RegistrationOutcome.wrongCode);
          }
          return RegistrationResult(
            RegistrationOutcome.failed,
            message: message,
          );
        case 429:
          return const RegistrationResult(RegistrationOutcome.rateLimited);
        case 503:
          return const RegistrationResult(RegistrationOutcome.mailUnavailable);
        default:
          return RegistrationResult(
            RegistrationOutcome.failed,
            message: message,
          );
      }
    } catch (e) {
      return const RegistrationResult(RegistrationOutcome.networkError);
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }

  /// The JSON object a response carries, or null when the body is not one
  /// (a proxy page, an HTML error, an empty body).
  static Map<String, dynamic>? _decodeObject(String body) {
    if (body.isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (e) {
      return null;
    }
  }

  /// Save profile photo path
  Future<void> savePhotoPath(String path) async {
    await _storage.write(key: _keyPhotoPath, value: path);
  }

  /// Remove profile photo path
  Future<void> removePhotoPath() async {
    await _storage.delete(key: _keyPhotoPath);
  }

  /// Validate the stored student session with the backend.
  ///
  /// Returns:
  /// - `true` if session is valid and student is approved (can proceed to HomePage)
  /// - `false` if session is invalid (401/403) - credentials cleared
  /// - `null` if backend unreachable - credentials preserved for retry
  Future<bool?> validateSession() async {
    final token = await getToken();
    if (token == null) return false;

    final httpClient = client ?? http.Client();
    final shouldCloseClient = client == null;

    try {
      final response = await httpClient.get(
        Uri.parse('${Environment.backendUrl}/me'),
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $token',
        },
      );

      if (response.statusCode == 200) {
        jsonDecode(response.body); // Backend already checks status == "approved"
        // So 200 means approved
        return true;
      } else if (response.statusCode == 401 || response.statusCode == 403) {
        // Invalid/expired token or pending/rejected student
        await clearAuthData();
        return false;
      } else {
        // Other error (5xx, etc.) - treat as unreachable
        return null;
      }
    } catch (e) {
      // Network error - backend unreachable
      return null;
    } finally {
      if (shouldCloseClient) {
        httpClient.close();
      }
    }
  }
}
