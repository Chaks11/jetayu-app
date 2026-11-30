import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';
import '../models/transport.dart';

class TransportApiException implements Exception {
  const TransportApiException(this.message, {this.statusCode});
  final String message;
  final int? statusCode;

  /// The fare or car is gone; search again.
  bool get expired => statusCode == 410;

  /// The feature isn't switched on for the backend's Duffel account.
  bool get notEnabled => statusCode == 503;

  @override
  String toString() => 'TransportApiException($statusCode): $message';
}

/// Talks to /api/flights and /api/cars on the jetayu backend (Duffel).
class TransportApi {
  TransportApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, Future<List<FlightPlace>>> _places = {};

  static String isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<List<FlightPlace>> places(String query) {
    final q = query.trim().toLowerCase();
    if (q.length < 2) return Future.value(const []);
    return _places.putIfAbsent(q, () async {
      try {
        final json = await _send('GET', '/flights/places', params: {'q': q},
            timeout: const Duration(seconds: 15));
        final raw = json['places'];
        return raw is List
            ? [
                for (final p in raw)
                  if (p is Map<String, dynamic> && p['code'] is String)
                    FlightPlace.fromJson(p),
              ]
            : <FlightPlace>[];
      } catch (_) {
        _places.remove(q);
        rethrow;
      }
    });
  }

  Future<FlightSearchResult> searchFlights({
    required String origin,
    required String destination,
    required DateTime departDate,
    DateTime? returnDate,
    required int adults,
    String cabin = 'economy',
  }) async {
    final json = await _send('POST', '/flights/search',
        body: {
          'origin': origin,
          'destination': destination,
          'departDate': isoDate(departDate),
          if (returnDate != null) 'returnDate': isoDate(returnDate),
          'adults': adults,
          'cabin': cabin,
        },
        timeout: const Duration(seconds: 60));
    final offers = json['offers'];
    final ids = json['passengerIds'];
    return FlightSearchResult(
      offers: offers is List
          ? [
              for (final o in offers)
                if (o is Map<String, dynamic> && o['id'] is String) FlightOffer.fromJson(o),
            ]
          : const [],
      passengerIds: ids is List ? [for (final i in ids) if (i is String) i] : const [],
      testMode: json['testMode'] as bool? ?? false,
    );
  }

  /// [passengers]: one map per traveler with id, title, gender, givenName,
  /// familyName, bornOn (yyyy-mm-dd), email and phone (+countrycode...).
  Future<FlightBooking> bookFlight(String offerId, List<Map<String, String>> passengers) async {
    final json = await _send('POST', '/flights/book',
        body: {'offerId': offerId, 'passengers': passengers},
        timeout: const Duration(seconds: 90));
    return FlightBooking.fromJson(json);
  }

  /// Returns the refund amount (or null) once cancelled.
  Future<(double?, String?)> cancelFlight(String orderId) async {
    final json = await _send('POST', '/flights/orders/${Uri.encodeComponent(orderId)}/cancel',
        timeout: const Duration(seconds: 60));
    return ((json['refundAmount'] as num?)?.toDouble(), json['refundCurrency'] as String?);
  }

  Future<(List<CarRate>, bool)> searchCars({
    required String place,
    required DateTime pickupDate,
    required DateTime dropoffDate,
    String pickupTime = '10:00',
    String dropoffTime = '10:00',
    int driverAge = 30,
  }) async {
    final json = await _send('POST', '/cars/search',
        body: {
          'place': place,
          'pickupDate': isoDate(pickupDate),
          'dropoffDate': isoDate(dropoffDate),
          'pickupTime': pickupTime,
          'dropoffTime': dropoffTime,
          'driverAge': driverAge,
        },
        timeout: const Duration(seconds: 60));
    final rates = json['rates'];
    return (
      rates is List
          ? [
              for (final r in rates)
                if (r is Map<String, dynamic>) CarRate.fromJson(r),
            ]
          : <CarRate>[],
      json['testMode'] as bool? ?? false,
    );
  }

  Future<CarBooking> bookCar(CarRate rate, Map<String, String> driver) async {
    final json = await _send('POST', '/cars/book',
        body: {'rateId': rate.rateId, 'driver': driver},
        timeout: const Duration(seconds: 90));
    return CarBooking.fromJson(json, rate);
  }

  Future<void> cancelCar(String bookingId) async {
    await _send('POST', '/cars/bookings/${Uri.encodeComponent(bookingId)}/cancel',
        timeout: const Duration(seconds: 45));
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? params,
    Map<String, dynamic>? body,
    required Duration timeout,
  }) async {
    if (!ApiConfig.isConfigured) {
      throw const TransportApiException('The app is missing its backend key.');
    }
    final uri =
        Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: params);
    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (ApiConfig.functionKey.isNotEmpty) 'x-functions-key': ApiConfig.functionKey,
      ...await authService.headers(),
    };
    final http.Response response;
    try {
      response = await (method == 'GET'
              ? _client.get(uri, headers: headers)
              : _client.post(uri, headers: headers, body: jsonEncode(body ?? const {})))
          .timeout(timeout);
    } on TimeoutException {
      throw const TransportApiException('This is taking too long. Please try again.');
    } on Exception {
      throw const TransportApiException(
        "Couldn't reach jetayu's servers. Check your internet connection.",
      );
    }

    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {
      // Not JSON.
    }
    if (response.statusCode == 200 && json != null) return json;
    if (response.statusCode == 404) {
      throw const TransportApiException(
        "Flights and cars aren't on the backend yet. Deploy flights.py and cars.py.",
        statusCode: 404,
      );
    }
    final message = json?['error'];
    throw TransportApiException(
      message is String ? message : 'Something went wrong (${response.statusCode}).',
      statusCode: response.statusCode,
    );
  }
}

final transportApi = TransportApi();
