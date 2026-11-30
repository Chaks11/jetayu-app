import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';
import '../data/destination_info.dart';

/// Something special to buy at a destination, e.g. moonshine in Gatlinburg.
class ShopItem {
  const ShopItem({
    required this.id,
    required this.name,
    required this.category,
    required this.searchQuery,
    this.why,
    this.whereToBuy,
    this.priceMin,
    this.priceMax,
    this.ageRestricted = false,
    this.tip,
  });

  final String id;
  final String name;

  /// food, drink, craft, clothing, art or other.
  final String category;

  /// What to search on Google Maps to find shops selling it.
  final String searchQuery;
  final String? why;
  final String? whereToBuy;
  final double? priceMin;
  final double? priceMax;

  /// Alcohol or tobacco: 21+ in the US.
  final bool ageRestricted;
  final String? tip;

  /// Middle of the typical price range, for the budget.
  double? get typicalPrice {
    if (priceMin != null && priceMax != null) return (priceMin! + priceMax!) / 2;
    return priceMin ?? priceMax;
  }

  factory ShopItem.fromJson(Map<String, dynamic> j) => ShopItem(
        id: j['id'] as String? ?? (j['name'] as String? ?? 'item'),
        name: j['name'] as String? ?? 'Local specialty',
        category: j['category'] as String? ?? 'other',
        searchQuery: j['searchQuery'] as String? ?? (j['name'] as String? ?? ''),
        why: j['why'] as String?,
        whereToBuy: j['whereToBuy'] as String?,
        priceMin: (j['priceMin'] as num?)?.toDouble(),
        priceMax: (j['priceMax'] as num?)?.toDouble(),
        ageRestricted: j['ageRestricted'] as bool? ?? false,
        tip: j['tip'] as String?,
      );
}

class ShopList {
  const ShopList({required this.items, this.note, this.aiWritten = false});
  final List<ShopItem> items;
  final String? note;

  /// True when an AI model wrote the list (shown with a note).
  final bool aiWritten;
}

/// A shop that sells an item, from Google Places.
class ShopPlace {
  const ShopPlace({
    required this.name,
    this.id,
    this.address,
    this.latitude,
    this.longitude,
    this.rating,
    this.ratingCount,
    this.mapsUrl,
    this.isOutlet = false,
  });

  final String? id;
  final String name;
  final String? address;
  final double? latitude;
  final double? longitude;
  final double? rating;
  final int? ratingCount;
  final String? mapsUrl;

  /// An outlet mall (from the malls search).
  final bool isOutlet;

  factory ShopPlace.fromJson(Map<String, dynamic> j) => ShopPlace(
        id: j['id'] as String?,
        name: j['name'] as String? ?? 'Shop',
        address: j['address'] as String?,
        latitude: (j['latitude'] as num?)?.toDouble(),
        longitude: (j['longitude'] as num?)?.toDouble(),
        rating: (j['rating'] as num?)?.toDouble(),
        ratingCount: (j['ratingCount'] as num?)?.toInt(),
        mapsUrl: j['mapsUrl'] as String?,
        isOutlet: j['isOutlet'] as bool? ?? false,
      );
}

class ShopApiException implements Exception {
  const ShopApiException(this.message);
  final String message;

  @override
  String toString() => 'ShopApiException: $message';
}

/// Talks to GET /api/shop and /api/shop/where. Results are kept for the
/// session, so revisiting a city or an item costs no new requests.
class ShopApi {
  ShopApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, Future<ShopList>> _lists = {};
  final Map<String, Future<List<ShopPlace>>> _shops = {};
  final Map<String, Future<List<ShopPlace>>> _malls = {};

  /// The most popular malls and outlet malls in and around the destination.
  Future<List<ShopPlace>> mallsFor(String destination, {bool refresh = false}) {
    final params = _where(destination);
    final key = params.values.join('|').toLowerCase();
    if (refresh) _malls.remove(key);
    return _malls.putIfAbsent(key, () async {
      try {
        final json = await _get('/shop/malls', params, const Duration(seconds: 25));
        final raw = json['malls'];
        return raw is List
            ? [
                for (final m in raw)
                  if (m is Map<String, dynamic>) ShopPlace.fromJson(m),
              ]
            : <ShopPlace>[];
      } catch (_) {
        _malls.remove(key);
        rethrow;
      }
    });
  }

  Map<String, String> _where(String destination) {
    final parts = destinationPartsFor(destination);
    return {
      'city': parts.city,
      if (parts.stateCode != null) 'stateCode': parts.stateCode!,
      if (parts.countryCode != null) 'countryCode': parts.countryCode!,
    };
  }

  Future<ShopList> itemsFor(String destination, {bool refresh = false}) {
    final params = _where(destination);
    final key = params.values.join('|').toLowerCase();
    if (refresh) _lists.remove(key);
    return _lists.putIfAbsent(key, () async {
      try {
        final json = await _get('/shop', params, const Duration(seconds: 45));
        final raw = json['items'];
        return ShopList(
          items: raw is List
              ? [
                  for (final i in raw)
                    if (i is Map<String, dynamic>) ShopItem.fromJson(i),
                ]
              : const [],
          note: json['note'] as String?,
          aiWritten: json['source'] == 'ai',
        );
      } catch (_) {
        _lists.remove(key); // Allow a retry.
        rethrow;
      }
    });
  }

  Future<List<ShopPlace>> shopsFor(String destination, ShopItem item) {
    final params = {..._where(destination), 'q': item.searchQuery};
    final key = params.values.join('|').toLowerCase();
    return _shops.putIfAbsent(key, () async {
      try {
        final json = await _get('/shop/where', params, const Duration(seconds: 20));
        final raw = json['shops'];
        return raw is List
            ? [
                for (final s in raw)
                  if (s is Map<String, dynamic>) ShopPlace.fromJson(s),
              ]
            : <ShopPlace>[];
      } catch (_) {
        _shops.remove(key);
        rethrow;
      }
    });
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> params,
    Duration timeout,
  ) async {
    if (!ApiConfig.isConfigured) {
      throw const ShopApiException(
        'The app is missing its backend key. Run it with '
        '--dart-define-from-file=dart_defines.json',
      );
    }
    final uri =
        Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: params);
    final http.Response response;
    try {
      response = await _client.get(uri, headers: {
        'Accept': 'application/json',
        if (ApiConfig.functionKey.isNotEmpty)
          'x-functions-key': ApiConfig.functionKey,
        ...await authService.headers(),
      }).timeout(timeout);
    } on TimeoutException {
      throw const ShopApiException('This is taking too long. Please try again.');
    } on Exception {
      throw const ShopApiException(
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
      throw const ShopApiException(
        "Shop local isn't on the backend yet. Deploy shop.py to turn it on.",
      );
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw ShopApiException(backendAuthMessage(response.body));
    }
    final message = json?['error'];
    throw ShopApiException(
      message is String
          ? message
          : 'Something went wrong (${response.statusCode}). Please try again.',
    );
  }
}

final shopApi = ShopApi();
