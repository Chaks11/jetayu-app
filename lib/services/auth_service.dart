import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../config/api_config.dart';

/// A sign-in problem the user can understand. [message] is safe to show.
class AuthException implements Exception {
  const AuthException(this.message);
  final String message;

  @override
  String toString() => 'AuthException: $message';
}

enum AuthStatus { loading, signedOut, signedIn }

/// Email + password sign-in with Firebase Authentication, through its REST
/// API (works the same on Windows, Android, iOS and web; no plugin needed).
///
/// The backend checks the Firebase ID token on every call, so a copied
/// function key alone is no longer enough to use the jetayu backend.
///
/// The Firebase "Web API key" is not a secret (Firebase designs it to ship
/// inside apps); it goes in dart_defines.json as FIREBASE_API_KEY.
class AuthService extends ChangeNotifier {
  AuthService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _timeout = Duration(seconds: 20);
  static const _prefsKey = 'jetayu.auth.v1';

  AuthStatus _status = AuthStatus.loading;
  String? _uid;
  String? _email;
  bool _verified = false;
  String? _idToken;
  String? _refreshToken;
  DateTime _expires = DateTime.fromMillisecondsSinceEpoch(0);
  Future<void>? _refreshing;

  AuthStatus get status => _status;
  bool get signedIn => _status == AuthStatus.signedIn;
  String? get email => _email;
  String? get uid => _uid;

  /// Whether the email address has been confirmed (needed to book).
  bool get emailVerified => _verified;

  /// Sign-in is switched on when the app was built with FIREBASE_API_KEY.
  bool get enabled => ApiConfig.firebaseApiKey.isNotEmpty;

  /// Restores the last session. Call once at start-up.
  Future<void> init() async {
    if (!enabled) {
      _status = AuthStatus.signedOut;
      notifyListeners();
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null) {
        final saved = jsonDecode(raw) as Map<String, dynamic>;
        _refreshToken = saved['refreshToken'] as String?;
        _email = saved['email'] as String?;
        _uid = saved['uid'] as String?;
        if (_refreshToken != null) {
          await _refresh();
        }
      }
    } on AuthException {
      await _clear();
    } catch (_) {
      // Offline at start-up: keep the saved session and try again later.
      if (_refreshToken != null) {
        _status = AuthStatus.signedIn;
        notifyListeners();
        return;
      }
    }
    _status = _idToken != null ? AuthStatus.signedIn : AuthStatus.signedOut;
    notifyListeners();
  }

  Future<void> signIn(String email, String password) async {
    final json = await _identity('accounts:signInWithPassword', {
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });
    await _accept(json);
    await _lookup();
  }

  Future<void> signUp(String email, String password) async {
    final json = await _identity('accounts:signUp', {
      'email': email.trim(),
      'password': password,
      'returnSecureToken': true,
    });
    await _accept(json);
    await sendVerificationEmail();
  }

  Future<void> sendVerificationEmail() async {
    final token = _idToken;
    if (token == null) return;
    await _identity('accounts:sendOobCode', {
      'requestType': 'VERIFY_EMAIL',
      'idToken': token,
    });
  }

  Future<void> sendPasswordReset(String email) async {
    await _identity('accounts:sendOobCode', {
      'requestType': 'PASSWORD_RESET',
      'email': email.trim(),
    });
  }

  /// After the user taps the link in the verification email: gets a fresh
  /// token so the backend sees the verified address. Returns true if verified.
  Future<bool> checkVerified() async {
    if (_refreshToken == null) return false;
    await _refresh();
    return _verified;
  }

  Future<void> signOut() async {
    await _clear();
    notifyListeners();
  }

  /// Authorization header for backend calls. Never throws: if the token
  /// can't be refreshed, the call goes without it and the backend answers
  /// "please sign in".
  Future<Map<String, String>> headers() async {
    if (!enabled || _refreshToken == null) return const {};
    if (_idToken == null ||
        DateTime.now().isAfter(_expires.subtract(const Duration(minutes: 5)))) {
      try {
        await _refresh();
      } catch (_) {
        if (_idToken == null) return const {};
      }
    }
    final token = _idToken;
    return token == null ? const {} : {'Authorization': 'Bearer $token'};
  }

  /// The backend said the sign-in is no longer valid.
  void sessionRejected() {
    _expires = DateTime.fromMillisecondsSinceEpoch(0); // refresh on next call
  }

  // ------------------------------------------------------------------------
  Future<void> _refresh() {
    return _refreshing ??= () async {
      try {
        final response = await _client
            .post(
              Uri.parse('https://securetoken.googleapis.com/v1/token'
                  '?key=${ApiConfig.firebaseApiKey}'),
              headers: {'Content-Type': 'application/x-www-form-urlencoded'},
              body: {
                'grant_type': 'refresh_token',
                'refresh_token': _refreshToken ?? '',
              },
            )
            .timeout(_timeout);
        final json = _decode(response.body);
        if (response.statusCode != 200) {
          final code = _code(json);
          if (code.contains('TOKEN_EXPIRED') ||
              code.contains('USER_NOT_FOUND') ||
              code.contains('USER_DISABLED') ||
              code.contains('INVALID_REFRESH_TOKEN')) {
            await _clear();
            notifyListeners();
            throw const AuthException('Your sign-in expired. Please sign in again.');
          }
          throw AuthException(_friendly(code));
        }
        await _accept({
          'idToken': json['id_token'],
          'refreshToken': json['refresh_token'],
          'expiresIn': json['expires_in'],
          'localId': json['user_id'],
          'email': _email,
        });
      } finally {
        _refreshing = null;
      }
    }();
  }

  Future<void> _accept(Map<String, dynamic> json) async {
    final token = json['idToken'] as String?;
    if (token == null) {
      throw const AuthException('Sign-in failed. Please try again.');
    }
    _idToken = token;
    _refreshToken = json['refreshToken'] as String? ?? _refreshToken;
    _uid = json['localId'] as String? ?? _uid;
    final seconds = int.tryParse('${json['expiresIn'] ?? 3600}') ?? 3600;
    _expires = DateTime.now().add(Duration(seconds: seconds));
    final claims = _claims(token);
    _email = (claims['email'] as String?) ?? json['email'] as String? ?? _email;
    _verified = claims['email_verified'] == true;
    _status = AuthStatus.signedIn;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({'refreshToken': _refreshToken, 'email': _email, 'uid': _uid}),
      );
    } catch (_) {
      // Not saved: the user signs in again next time.
    }
    notifyListeners();
  }

  Future<void> _lookup() async {
    final token = _idToken;
    if (token == null) return;
    try {
      final json = await _identity('accounts:lookup', {'idToken': token});
      final users = json['users'];
      if (users is List && users.isNotEmpty && users.first is Map) {
        final verified = (users.first as Map)['emailVerified'] == true;
        if (verified && !_verified) {
          // The token predates verification: get one that says verified.
          await _refresh();
        }
      }
    } catch (_) {
      // Not important enough to fail sign-in.
    }
  }

  Future<void> _clear() async {
    _idToken = null;
    _refreshToken = null;
    _uid = null;
    _verified = false;
    _status = AuthStatus.signedOut;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_prefsKey);
    } catch (_) {}
  }

  Future<Map<String, dynamic>> _identity(String method, Map<String, dynamic> body) async {
    if (!enabled) {
      throw const AuthException(
        'Sign-in isn\'t set up in this build. Add FIREBASE_API_KEY to dart_defines.json.',
      );
    }
    final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse('https://identitytoolkit.googleapis.com/v1/$method'
                '?key=${ApiConfig.firebaseApiKey}'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(body),
          )
          .timeout(_timeout);
    } on TimeoutException {
      throw const AuthException('Sign-in is taking too long. Please try again.');
    } on Exception {
      throw const AuthException("Couldn't reach the sign-in service. Check your connection.");
    }
    final json = _decode(response.body);
    if (response.statusCode != 200) {
      throw AuthException(_friendly(_code(json)));
    }
    return json;
  }

  static Map<String, dynamic> _decode(String body) {
    try {
      final v = jsonDecode(body);
      return v is Map<String, dynamic> ? v : <String, dynamic>{};
    } catch (_) {
      return <String, dynamic>{};
    }
  }

  static String _code(Map<String, dynamic> json) {
    final error = json['error'];
    if (error is Map && error['message'] is String) return error['message'] as String;
    if (error is String) return error;
    return '';
  }

  static String _friendly(String code) {
    if (code.startsWith('WEAK_PASSWORD')) return 'Use a password of at least 8 characters.';
    switch (code.split(' ').first) {
      case 'EMAIL_EXISTS':
        return 'An account with this email already exists. Sign in instead.';
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'INVALID_PASSWORD':
      case 'EMAIL_NOT_FOUND':
        return 'Wrong email or password.';
      case 'INVALID_EMAIL':
        return 'Enter a valid email address.';
      case 'USER_DISABLED':
        return 'This account has been disabled. Contact support.';
      case 'TOO_MANY_ATTEMPTS_TRY_LATER':
        return 'Too many attempts. Wait a few minutes and try again.';
      case 'OPERATION_NOT_ALLOWED':
        return 'Email sign-in is turned off in the Firebase project.';
      case 'API_KEY_INVALID':
      case 'API key not valid. Please pass a valid API key.':
        return 'The app\'s FIREBASE_API_KEY is wrong. Check dart_defines.json.';
      default:
        return 'Sign-in failed. Please try again.';
    }
  }

  /// Reads the token's claims (no verification needed here: the backend
  /// verifies the signature; the app only reads its own token).
  static Map<String, dynamic> _claims(String token) {
    try {
      final parts = token.split('.');
      if (parts.length != 3) return const {};
      final payload = utf8.decode(base64Url.decode(base64Url.normalize(parts[1])));
      final v = jsonDecode(payload);
      return v is Map<String, dynamic> ? v : const {};
    } catch (_) {
      return const {};
    }
  }
}

final authService = AuthService();

/// The backend's message for a 401/403, or the old function-key hint.
String backendAuthMessage(String body) {
  try {
    final v = jsonDecode(body);
    if (v is Map && v['error'] is String) {
      if (v['code'] == 'sign_in') authService.sessionRejected();
      return v['error'] as String;
    }
  } catch (_) {}
  return 'The backend rejected the app key. Check JETAYU_FUNCTION_KEY in dart_defines.json.';
}
