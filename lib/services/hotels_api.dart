import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';
import '../data/destination_info.dart';
import '../models/hotel.dart';
import '../models/trip.dart';

/// How to order hotel results.
enum HotelSort {
  relevance('relevance', 'Best match'),
  price('price', 'Lowest price'),
  rating('rating', 'Highest rated');

  const HotelSort(this.apiValue, this.label);
  final String apiValue;
  final String label;
}

/// "2026-11-06"
String _isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

class HotelsQuery {
  const HotelsQuery({
    required this.city,
    required this.checkIn,
    required this.checkOut,
    required this.adults,
    this.stateCode,
    this.countryCode,
    this.sort = HotelSort.relevance,
    this.currency = 'USD',
  });

  final String city;
  final String? stateCode;
  final String? countryCode;
  final DateTime checkIn;
  final DateTime checkOut;
  final int adults;
  final HotelSort sort;
  final String currency;

  /// Null when the trip has no dates yet (hotel prices need dates).
  static HotelsQuery? forTrip(Trip trip, {HotelSort sort = HotelSort.relevance}) {
    if (!trip.hasDates) return null;
    final parts = destinationPartsFor(trip.destination);
    final checkIn = trip.startDate!;
    // A same-day trip still needs one night to price a room.
    final checkOut = trip.dayCount <= 1
        ? DateTime(checkIn.year, checkIn.month, checkIn.day + 1)
        : trip.endDate!;
    return HotelsQuery(
      city: parts.city,
      stateCode: parts.stateCode,
      countryCode: parts.countryCode,
      checkIn: checkIn,
      checkOut: checkOut,
      adults: trip.travelers.clamp(1, 12),
      sort: sort,
    );
  }

  String get cacheKey => [
        city,
        stateCode ?? '',
        countryCode ?? '',
        _isoDate(checkIn),
        _isoDate(checkOut),
        adults,
        sort.apiValue,
        currency,
      ].join('|');

  Map<String, String> stayParams({int maxAdults = 12}) => {
        'checkIn': _isoDate(checkIn),
        'checkOut': _isoDate(checkOut),
        'adults': '${adults.clamp(1, maxAdults)}',
        'currency': currency,
      };

  Map<String, String> toParams({String? pageToken, int maxAdults = 12}) => {
        'city': city,
        if (stateCode != null) 'stateCode': stateCode!,
        if (countryCode != null) 'countryCode': countryCode!,
        ...stayParams(maxAdults: maxAdults),
        'sort': sort.apiValue,
        if (pageToken != null) 'pageToken': pageToken,
      };
}

class HotelsPage {
  const HotelsPage({required this.hotels, this.nextPageToken});
  final List<Hotel> hotels;
  final String? nextPageToken;
  bool get hasMore => nextPageToken != null && nextPageToken!.isNotEmpty;
}

/// A problem the user can understand. [message] is safe to show on screen.
class HotelsApiException implements Exception {
  const HotelsApiException(this.message);
  final String message;

  @override
  String toString() => 'HotelsApiException: $message';
}

/// Talks to GET /api/hotels and GET /api/hotels/rates on the jetayu backend.
///
/// Each call uses one search from the backend's monthly hotel-price
/// allowance, so results are kept in memory while the app is open and the
/// same search is never repeated.
class HotelsApi {
  HotelsApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 30);

  /// Google Hotels prices at most 6 guests per search.
  static const int _serpMaxAdults = 6;

  final Map<String, HotelsPage> _pages = {};
  final Map<String, Future<Hotel?>> _lookups = {};

  /// Vacation rentals (homes, apartments, cabins) for the trip, with the
  /// lowest price across sites such as Vrbo and Booking.com.
  Future<HotelsPage> searchRentals(HotelsQuery query, {bool refresh = false}) async {
    final key = '${query.cacheKey}|rentals';
    if (!refresh) {
      final hit = _pages[key];
      if (hit != null) return hit;
    }
    final body = await _get('/hotels', {
      ...query.toParams(maxAdults: _serpMaxAdults),
      'kind': 'rentals',
    });
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      final raw = json['hotels'] as List<dynamic>? ?? const [];
      final page = HotelsPage(
        hotels: [
          for (final h in raw)
            if (h is Map<String, dynamic>) Hotel.fromJson(h),
        ],
        nextPageToken: json['nextPageToken'] as String?,
      );
      _pages[key] = page;
      return page;
    } catch (_) {
      throw const HotelsApiException(
        'The hotels service sent a response the app could not read.',
      );
    }
  }

  /// Finds one hotel by name on Google Hotels, to compare a jetayu price
  /// with other booking sites. Null when it isn't listed there.
  Future<Hotel?> lookup(HotelsQuery query, String name) {
    final key = '${query.cacheKey}|name:$name';
    return _lookups.putIfAbsent(key, () async {
      try {
        final body = await _get('/hotels', {
          ...query.toParams(maxAdults: _serpMaxAdults),
          'sort': HotelSort.relevance.apiValue,
          'name': name,
        });
        final json = jsonDecode(body) as Map<String, dynamic>;
        final raw = json['hotels'] as List<dynamic>? ?? const [];
        // A hotel we can get every site's price for (token), or one whose
        // prices came back with the lookup itself.
        for (final h in raw) {
          if (h is Map<String, dynamic> &&
              (h['propertyToken'] is String ||
                  (h['prices'] is List && (h['prices'] as List).isNotEmpty))) {
            return Hotel.fromJson(h);
          }
        }
        return null;
      } catch (e) {
        _lookups.remove(key); // Let the user retry.
        if (e is HotelsApiException) rethrow;
        throw const HotelsApiException(
          'The hotels service sent a response the app could not read.',
        );
      }
    });
  }
  final Map<String, Future<HotelRates>> _rates = {};

  HotelsPage? cached(HotelsQuery query, {String? pageToken}) =>
      _pages['${query.cacheKey}|${pageToken ?? ''}'];

  Future<HotelsPage> search(
    HotelsQuery query, {
    String? pageToken,
    bool refresh = false,
  }) async {
    final key = '${query.cacheKey}|${pageToken ?? ''}';
    if (!refresh) {
      final hit = _pages[key];
      if (hit != null) return hit;
    }
    final body = await _get(
        '/hotels', query.toParams(pageToken: pageToken, maxAdults: _serpMaxAdults));
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      final raw = json['hotels'] as List<dynamic>? ?? const [];
      final page = HotelsPage(
        hotels: [
          for (final h in raw)
            if (h is Map<String, dynamic>) Hotel.fromJson(h),
        ],
        nextPageToken: json['nextPageToken'] as String?,
      );
      _pages[key] = page;
      return page;
    } catch (_) {
      throw const HotelsApiException(
        'The hotels service sent a response the app could not read.',
      );
    }
  }

  /// Every site's price for one hotel, cheapest first, with booking links.
  Future<HotelRates> rates(HotelsQuery query, String propertyToken) {
    final key = '${query.cacheKey}|$propertyToken';
    return _rates.putIfAbsent(key, () async {
      try {
        final body = await _get('/hotels/rates', {
          'propertyToken': propertyToken,
          ...query.stayParams(maxAdults: _serpMaxAdults),
        });
        final json = jsonDecode(body) as Map<String, dynamic>;
        final raw = json['rates'] as List<dynamic>? ?? const [];
        final list = [
          for (final r in raw)
            if (r is Map<String, dynamic>) HotelRate.fromJson(r),
        ]..sort((a, b) {
            final x = a.compareValue;
            final y = b.compareValue;
            if (x == null && y == null) return 0;
            if (x == null) return 1;
            if (y == null) return -1;
            return x.compareTo(y);
          });
        return HotelRates(
          rates: list,
          website: json['website'] as String?,
          currency: json['currency'] as String? ?? query.currency,
        );
      } catch (e) {
        _rates.remove(key); // Let the user retry.
        if (e is HotelsApiException) rethrow;
        throw const HotelsApiException(
          'The hotels service sent a response the app could not read.',
        );
      }
    });
  }

  Future<String> _get(String path, Map<String, String> params) async {
    if (!ApiConfig.isConfigured) {
      throw const HotelsApiException(
        'The app is missing its backend key. Run it with '
        '--dart-define-from-file=dart_defines.json',
      );
    }
    final uri =
        Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: params);

    final http.Response response;
    try {
      response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
          if (ApiConfig.functionKey.isNotEmpty)
            'x-functions-key': ApiConfig.functionKey,
          ...await authService.headers(),
        },
      ).timeout(_timeout);
    } on TimeoutException {
      throw const HotelsApiException(
        'The hotels service took too long to respond. Please try again.',
      );
    } on Exception {
      throw const HotelsApiException(
        "Couldn't reach the hotels service. Check your internet connection.",
      );
    }

    switch (response.statusCode) {
      case 200:
        return response.body;
      case 401:
      case 403:
        throw HotelsApiException(backendAuthMessage(response.body));
      case 404:
        throw HotelsApiException(
          _errorMessage(response.body) ??
              "Hotel prices aren't set up on the backend yet. Deploy the "
                  'hotels function to turn them on.',
        );
      case 429:
        throw HotelsApiException(
          _errorMessage(response.body) ??
              "This month's hotel price searches are used up.",
        );
      default:
        throw HotelsApiException(
          _errorMessage(response.body) ??
              'The hotels service had a problem (${response.statusCode}). '
                  'Please try again.',
        );
    }
  }

  String? _errorMessage(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map<String, dynamic> && json['error'] is String) {
        return json['error'] as String;
      }
    } catch (_) {
      // Not JSON.
    }
    return null;
  }
}

final hotelsApi = HotelsApi();
