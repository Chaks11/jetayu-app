import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

enum Access {
  /// Not checked yet, or checking.
  checking,

  /// On the invite list (or the backend isn't in private beta).
  allowed,

  /// Signed in, but not on the invite list.
  notInvited,

  /// Signed in, but the email isn't verified yet.
  needsVerifiedEmail,

  /// Couldn't reach the backend: let the app open, screens show errors.
  unknown,
}

/// Private beta: asks GET /api/me whether the signed-in user is invited.
class AccessService extends ChangeNotifier {
  AccessService({http.Client? client}) : _client = client ?? http.Client() {
    authService.addListener(_onAuth);
    // Already signed in before this service existed: check right away.
    scheduleMicrotask(_onAuth);
  }

  final http.Client _client;
  Access _access = Access.checking;
  String? _checkedFor;

  Access get access => _access;

  void _onAuth() {
    if (!authService.signedIn) {
      _checkedFor = null;
      _set(Access.checking);
    } else if (authService.uid != _checkedFor) {
      check();
    }
  }

  void _set(Access a) {
    if (_access == a) return;
    _access = a;
    notifyListeners();
  }

  Future<Access> check() async {
    if (!authService.signedIn) return _access;
    _checkedFor = authService.uid;
    _set(Access.checking);
    try {
      final response = await _client.get(
        Uri.parse('${ApiConfig.baseUrl}/me'),
        headers: {
          'Accept': 'application/json',
          if (ApiConfig.functionKey.isNotEmpty) 'x-functions-key': ApiConfig.functionKey,
          ...await authService.headers(),
        },
      ).timeout(const Duration(seconds: 20));
      String? code;
      try {
        final v = jsonDecode(response.body);
        if (v is Map && v['code'] is String) code = v['code'] as String;
      } catch (_) {}
      if (response.statusCode == 200) {
        _set(Access.allowed);
      } else if (code == 'invite_only') {
        _set(Access.notInvited);
      } else if (code == 'verify_email') {
        _set(Access.needsVerifiedEmail);
      } else if (response.statusCode == 404) {
        _set(Access.allowed); // Backend without /me: no private beta there.
      } else {
        _set(Access.unknown);
      }
    } catch (_) {
      _set(Access.unknown);
    }
    return _access;
  }
}

final accessService = AccessService();
