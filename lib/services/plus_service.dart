import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

/// The user's jetayu+ membership, from GET /api/plus.
class PlusStatus {
  const PlusStatus({
    this.active = false,
    this.available = false,
    this.price = 29.99,
    this.currency = 'USD',
    this.savingsPercent,
    this.renewsOn,
    this.cancelAtPeriodEnd = false,
    this.canManage = false,
    this.testMode = false,
  });

  final bool active;

  /// jetayu+ is set up on the server (Stripe key present).
  final bool available;
  final double price;
  final String currency;

  /// About how much less members pay on hotels, e.g. 8.0.
  final double? savingsPercent;
  final DateTime? renewsOn;

  /// Cancelled: stays a member until [renewsOn], then ends.
  final bool cancelAtPeriodEnd;
  final bool canManage;
  final bool testMode;

  factory PlusStatus.fromJson(Map<String, dynamic> j) => PlusStatus(
        active: j['active'] == true,
        available: j['available'] == true,
        price: (j['price'] as num?)?.toDouble() ?? 29.99,
        currency: j['currency'] as String? ?? 'USD',
        savingsPercent: (j['savingsPercent'] as num?)?.toDouble(),
        renewsOn: j['renewsOn'] is String ? DateTime.tryParse(j['renewsOn'] as String) : null,
        cancelAtPeriodEnd: j['cancelAtPeriodEnd'] == true,
        canManage: j['canManage'] == true,
        testMode: j['testMode'] == true,
      );
}

class PlusException implements Exception {
  const PlusException(this.message, {this.code});
  final String message;
  final String? code;

  bool get needsVerifiedEmail => code == 'verify_email';

  @override
  String toString() => 'PlusException: $message';
}

/// jetayu+ membership: status, join (Stripe Checkout) and manage (Stripe
/// billing portal). Listen to it to update prices when someone joins.
class PlusService extends ChangeNotifier {
  PlusService({http.Client? client}) : _client = client ?? http.Client() {
    authService.addListener(_onAuth);
  }

  final http.Client _client;
  PlusStatus _status = const PlusStatus();
  String? _for;
  bool _loaded = false;

  PlusStatus get status => _status;
  bool get isMember => _status.active;
  bool get loaded => _loaded;

  void _onAuth() {
    if (authService.uid != _for) {
      _for = authService.uid;
      refresh();
    }
  }

  /// Fetches the membership again (after joining or managing it).
  Future<PlusStatus> refresh() async {
    try {
      final json = await _send('GET', '/plus');
      final next = PlusStatus.fromJson(json);
      _status = next;
      _loaded = true;
      notifyListeners();
    } on PlusException {
      // Keep what we had; the screen shows its own errors.
    }
    return _status;
  }

  /// Stripe's page to join; open it in the browser.
  Future<String> joinUrl() async {
    final json = await _send('POST', '/plus/checkout');
    final url = json['url'];
    if (url is! String) throw const PlusException('Could not start the payment.');
    return url;
  }

  /// Stripe's page to change the card or cancel.
  Future<String> manageUrl() async {
    final json = await _send('POST', '/plus/manage');
    final url = json['url'];
    if (url is! String) throw const PlusException('Could not open membership settings.');
    return url;
  }

  Future<Map<String, dynamic>> _send(String method, String path) async {
    if (!ApiConfig.isConfigured) {
      throw const PlusException('The app is missing its backend key.');
    }
    final uri = Uri.parse('${ApiConfig.baseUrl}$path');
    final headers = {
      'Accept': 'application/json',
      if (ApiConfig.functionKey.isNotEmpty) 'x-functions-key': ApiConfig.functionKey,
      ...await authService.headers(),
    };
    final http.Response response;
    try {
      response = await (method == 'GET'
              ? _client.get(uri, headers: headers)
              : _client.post(uri, headers: headers))
          .timeout(const Duration(seconds: 30));
    } on TimeoutException {
      throw const PlusException('This is taking too long. Please try again.');
    } on Exception {
      throw const PlusException("Couldn't reach jetayu. Check your internet connection.");
    }
    Map<String, dynamic>? json;
    try {
      final v = jsonDecode(response.body);
      if (v is Map<String, dynamic>) json = v;
    } catch (_) {}
    if (response.statusCode == 200 && json != null) return json;
    if (response.statusCode == 404 && json == null) {
      throw const PlusException("jetayu+ isn't on the backend yet. Deploy plus.py.");
    }
    final message = json?['error'];
    throw PlusException(
      message is String ? message : 'Something went wrong (${response.statusCode}).',
      code: json?['code'] as String?,
    );
  }
}

final plusService = PlusService();
