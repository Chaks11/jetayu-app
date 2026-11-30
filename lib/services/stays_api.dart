import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';
import 'plus_service.dart';
import '../models/stay.dart';
import 'hotels_api.dart';

/// A problem the user can understand. [message] is safe to show on screen.
class StaysApiException implements Exception {
  const StaysApiException(this.message, {this.statusCode, this.code});
  final String message;
  final int? statusCode;

  /// Machine-readable reason from the backend, e.g. "verify_email",
  /// "sign_in", "booking_limit", "daily_limit".
  final String? code;

  /// The room or price is gone; the user should pick again.
  bool get offerExpired => statusCode == 410;

  bool get needsVerifiedEmail => code == 'verify_email';
  bool get needsSignIn => code == 'sign_in';

  @override
  String toString() => 'StaysApiException($statusCode): $message';
}

/// Talks to /api/stays on the jetayu backend: bookable hotels from LiteAPI,
/// checkout with LiteAPI's secure payment page, receipts and cancel.
class StaysApi {
  StaysApi({http.Client? client}) : _client = client ?? http.Client() {
    // Signed-in users see member prices: don't reuse signed-out results.
    authService.addListener(() {
      if (authService.uid != _cachedFor) {
        _cachedFor = authService.uid;
        _pages.clear();
      }
    });
    // Joining or leaving jetayu+ changes every price.
    plusService.addListener(() {
      if (plusService.isMember != _cachedPlus) {
        _cachedPlus = plusService.isMember;
        _pages.clear();
      }
    });
  }

  bool _cachedPlus = false;

  String? _cachedFor = authService.uid;

  final http.Client _client;
  final Map<String, StaysPage> _pages = {};

  StaysPage? cached(HotelsQuery query) => _pages[query.cacheKey];

  Future<StaysPage> search(HotelsQuery query, {bool refresh = false}) async {
    if (!refresh) {
      final hit = _pages[query.cacheKey];
      if (hit != null) return hit;
    }
    final json = await _send('GET', '/stays',
        params: query.toParams(), timeout: const Duration(seconds: 45));
    final raw = json['hotels'];
    final page = StaysPage(
      hotels: raw is List
          ? [
              for (final h in raw)
                if (h is Map<String, dynamic> && h['id'] is String)
                  StayHotel.fromJson(h),
            ]
          : const [],
      rooms: (json['rooms'] as num?)?.toInt() ?? 1,
      sandbox: json['sandbox'] as bool? ?? false,
      compared: json['compared'] as bool? ?? false,
    );
    _pages[query.cacheKey] = page;
    return page;
  }

  /// Hotel details and every room offer. Always fresh: offers expire.
  ///
  /// [matchTotal] is the cheapest price for the same stay on another site;
  /// the backend lowers jetayu's commission (within limits) to match it.
  Future<StayRooms> rooms(HotelsQuery query, String hotelId, {double? matchTotal}) async {
    final json = await _send('GET', '/stays/rooms',
        params: {
          'hotelId': hotelId,
          ...query.stayParams(),
          if (matchTotal != null) 'matchTotal': matchTotal.toStringAsFixed(2),
        },
        timeout: const Duration(seconds: 45));
    return StayRooms.fromJson(json);
  }

  /// Holds the room at a confirmed price and opens a checkout. Pay at
  /// [StayCheckout.payUrl], then wait with [checkoutStatus].
  Future<StayCheckout> startCheckout({
    required String offerId,
    required String firstName,
    required String lastName,
    required String email,
    required int rooms,
    String? remarks,
    String? hotelName,
    String? hotelImage,
    String? hotelAddress,
  }) async {
    final json = await _send(
      'POST',
      '/stays/checkout',
      body: {
        'offerId': offerId,
        'holder': {'firstName': firstName, 'lastName': lastName, 'email': email},
        'rooms': rooms,
        if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
        'hotel': {
          if (hotelName != null) 'name': hotelName,
          if (hotelImage != null) 'image': hotelImage,
          if (hotelAddress != null) 'address': hotelAddress,
        },
      },
      timeout: const Duration(seconds: 60),
    );
    return StayCheckout.fromJson(json);
  }

  /// Where a checkout stands (cheap: doesn't contact the hotel).
  Future<StayCheckout> checkoutStatus(String sessionId) async {
    final json = await _send('GET', '/stays/checkout/${Uri.encodeComponent(sessionId)}',
        timeout: const Duration(seconds: 20));
    return StayCheckout.fromJson(json);
  }

  /// "I've paid": confirms the booking now if the payment went through.
  Future<StayCheckout> completeCheckout(String sessionId) async {
    final json = await _send(
      'POST',
      '/stays/checkout/${Uri.encodeComponent(sessionId)}/complete',
      // Booking waits on the hotel's system; give it time.
      timeout: const Duration(seconds: 75),
    );
    return StayCheckout.fromJson(json);
  }

  /// A one-time link (15 minutes) to the booking's receipt and invoice.
  Future<String> receiptUrl(String bookingId) async {
    final json = await _send(
      'POST',
      '/stays/bookings/${Uri.encodeComponent(bookingId)}/receipt',
      timeout: const Duration(seconds: 20),
    );
    final url = json['url'];
    if (url is! String) {
      throw const StaysApiException('The receipt link could not be created.');
    }
    return url;
  }

  Future<StayCancellation> cancel(String bookingId) async {
    final json = await _send(
      'POST',
      '/stays/bookings/${Uri.encodeComponent(bookingId)}/cancel',
      timeout: const Duration(seconds: 45),
    );
    return StayCancellation.fromJson(json);
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? params,
    Map<String, dynamic>? body,
    required Duration timeout,
  }) async {
    if (!ApiConfig.isConfigured) {
      throw const StaysApiException(
        'The app is missing its backend key. Run it with '
        '--dart-define-from-file=dart_defines.json',
      );
    }
    final uri = Uri.parse('${ApiConfig.baseUrl}$path')
        .replace(queryParameters: params);
    final headers = {
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (ApiConfig.functionKey.isNotEmpty)
        'x-functions-key': ApiConfig.functionKey,
      ...await authService.headers(),
    };

    final http.Response response;
    try {
      response = await (method == 'GET'
              ? _client.get(uri, headers: headers)
              : _client.post(uri,
                  headers: headers,
                  body: body == null ? null : jsonEncode(body)))
          .timeout(timeout);
    } on TimeoutException {
      throw const StaysApiException(
        'The booking service took too long to respond. Please try again.',
      );
    } on Exception {
      throw const StaysApiException(
        "Couldn't reach the booking service. Check your internet connection.",
      );
    }

    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {
      // Not JSON (e.g. Azure's empty 404).
    }

    if (response.statusCode == 200 && json != null) return json;

    final message = json?['error'] is String ? json!['error'] as String : null;
    switch (response.statusCode) {
      case 200:
        throw const StaysApiException(
          'The booking service sent a response the app could not read.',
        );
      case 401:
      case 403:
        throw StaysApiException(
          backendAuthMessage(response.body),
          statusCode: response.statusCode,
          code: json?['code'] as String?,
        );
      case 404:
        throw const StaysApiException(
          "In-app booking isn't set up on the backend yet. Deploy stays.py "
          'to turn it on.',
          statusCode: 404,
        );
      default:
        throw StaysApiException(
          message ??
              'The booking service had a problem (${response.statusCode}). '
                  'Please try again.',
          statusCode: response.statusCode,
          code: json?['code'] as String?,
        );
    }
  }
}

final staysApi = StaysApi();
