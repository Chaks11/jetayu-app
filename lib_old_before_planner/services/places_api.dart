import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../data/destination_info.dart';
import '../models/place.dart';
import '../models/trip.dart';

/// Results per search. Google returns at most 20 per request, and a request
/// costs the same however many it returns, so always ask for the maximum.
const int placesPageSize = 20;

/// Width of photos requested from Google. Cards show small thumbnails.
const int placePhotoWidth = 400;

/// What to search for: a place, a category, and who it's for.
class PlacesQuery {
  const PlacesQuery({
    required this.city,
    required this.category,
    this.stateCode,
    this.countryCode,
    this.audience = Audience.all,
    this.cuisine,
  });

  final String city;
  final String? stateCode;
  final String? countryCode;
  final PlaceCategory category;
  final Audience audience;

  /// Food only, e.g. "italian". Null for any cuisine.
  final String? cuisine;

  static PlacesQuery forTrip(
    Trip trip, {
    required PlaceCategory category,
    Audience audience = Audience.all,
    String? cuisine,
  }) {
    final parts = destinationPartsFor(trip.destination);
    return PlacesQuery(
      city: parts.city,
      stateCode: parts.stateCode,
      countryCode: parts.countryCode,
      category: category,
      // Nightlife has no kids' version, so fall back to everyone.
      audience: category.supports(audience) ? audience : Audience.all,
      cuisine: category == PlaceCategory.food ? cuisine : null,
    );
  }

  /// Changes whenever the search would return different results.
  String get cacheKey => [
        city,
        stateCode ?? '',
        countryCode ?? '',
        category.apiValue,
        audience.apiValue,
        cuisine ?? '',
      ].join('|');

  Map<String, String> toParams({String? pageToken}) => {
        'city': city,
        if (stateCode != null) 'stateCode': stateCode!,
        if (countryCode != null) 'countryCode': countryCode!,
        'category': category.apiValue,
        'audience': audience.apiValue,
        if (cuisine != null) 'cuisine': cuisine!,
        'size': '$placesPageSize',
        if (pageToken != null) 'pageToken': pageToken,
      };
}

/// One page of results.
class PlacesPage {
  const PlacesPage({required this.places, this.nextPageToken});

  final List<Place> places;

  /// Pass back to get the next page. Null when there are no more.
  final String? nextPageToken;

  bool get hasMore => nextPageToken != null && nextPageToken!.isNotEmpty;
}

/// A problem the user can understand. [message] is safe to show on screen.
class PlacesApiException implements Exception {
  const PlacesApiException(this.message) : isFinal = false;

  /// For errors that retrying today won't fix: the daily limit is used up,
  /// or the photo has expired.
  const PlacesApiException.finalError(this.message) : isFinal = true;

  final String message;
  final bool isFinal;

  @override
  String toString() => 'PlacesApiException: $message';
}

/// Talks to GET /api/places and GET /api/places/photo on the jetayu backend.
///
/// Every search and every photo is a billed Google request with a small daily
/// cap, so results are kept in memory for as long as the app is open and the
/// same search or photo is never requested twice. Nothing is saved to disk:
/// Google's terms don't allow storing its place content.
class PlacesApi {
  PlacesApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 20);
  static const int _maxCachedPages = 60;

  /// Map literals keep insertion order, so the first key is the oldest.
  final Map<String, PlacesPage> _pages = {};
  final Map<String, Future<String?>> _photoUrls = {};

  /// Results already loaded for [query], or null. Never calls the backend.
  PlacesPage? cached(PlacesQuery query, {String? pageToken}) =>
      _pages[_pageKey(query, pageToken)];

  Future<PlacesPage> search(
    PlacesQuery query, {
    String? pageToken,
    bool refresh = false,
  }) async {
    final key = _pageKey(query, pageToken);
    if (!refresh) {
      final hit = _pages[key];
      if (hit != null) return hit;
    }

    final response = await _get(
      '/places',
      query.toParams(pageToken: pageToken),
      what: 'places',
    );
    final page = _parsePage(response.body);

    _pages.remove(key);
    _pages[key] = page;
    while (_pages.length > _maxCachedPages) {
      _pages.remove(_pages.keys.first);
    }
    return page;
  }

  /// A direct image URL for [photo], or null if it can't be loaded
  /// (daily photo limit reached, photo expired, or no connection).
  ///
  /// The backend is asked for the URL as JSON, so the function key is only
  /// ever sent to our backend, never to Google's image servers.
  Future<String?> photoUrl(PlacePhotoRef photo, {int maxWidth = placePhotoWidth}) {
    final key = '${photo.name}|$maxWidth';
    return _photoUrls.putIfAbsent(key, () async {
      try {
        final response = await _get(
          '/places/photo',
          {'name': photo.name, 'maxWidth': '$maxWidth', 'format': 'json'},
          what: 'photo',
        );
        final json = jsonDecode(response.body);
        final uri = json is Map<String, dynamic> ? json['photoUri'] : null;
        return uri is String && uri.startsWith('https://') ? uri : null;
      } on PlacesApiException catch (e) {
        // Daily limit or expired photo: remember the failure for this session
        // so the app doesn't keep asking. Other errors can be retried later.
        if (!e.isFinal) _photoUrls.remove(key);
        return null;
      } catch (_) {
        _photoUrls.remove(key);
        return null;
      }
    });
  }

  String _pageKey(PlacesQuery query, String? pageToken) =>
      '${query.cacheKey}|${pageToken ?? ''}';

  Future<http.Response> _get(
    String path,
    Map<String, String> params, {
    required String what,
  }) async {
    if (!ApiConfig.isConfigured) {
      throw const PlacesApiException(
        'The app is missing its backend key. Run it with '
        '--dart-define-from-file=dart_defines.json',
      );
    }

    final uri = Uri.parse('${ApiConfig.baseUrl}$path')
        .replace(queryParameters: params);

    final http.Response response;
    try {
      response = await _client.get(
        uri,
        headers: {
          'Accept': 'application/json',
          if (ApiConfig.functionKey.isNotEmpty)
            'x-functions-key': ApiConfig.functionKey,
        },
      ).timeout(_timeout);
    } on TimeoutException {
      throw PlacesApiException(
        'The $what service took too long to respond. Please try again.',
      );
    } on Exception {
      // Covers no internet, DNS failures and refused connections.
      throw PlacesApiException(
        "Couldn't reach the $what service. Check your internet connection.",
      );
    }

    switch (response.statusCode) {
      case 200:
        return response;
      case 401:
      case 403:
        throw const PlacesApiException(
          'The backend rejected the app key. Check JETAYU_FUNCTION_KEY in '
          'dart_defines.json.',
        );
      case 404:
        throw PlacesApiException.finalError(
          _errorMessage(response.body) ?? 'Not found.',
        );
      case 429:
        throw PlacesApiException.finalError(
          _errorMessage(response.body) ??
              "Today's limit for places is used up. It resets tomorrow.",
        );
      default:
        throw PlacesApiException(
          _errorMessage(response.body) ??
              'The $what service had a problem (${response.statusCode}). '
                  'Please try again.',
        );
    }
  }

  PlacesPage _parsePage(String body) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      final rawPlaces = json['places'] as List<dynamic>? ?? const [];
      return PlacesPage(
        places: [
          for (final p in rawPlaces)
            if (p is Map<String, dynamic>) Place.fromJson(p),
        ],
        nextPageToken: json['nextPageToken'] as String?,
      );
    } catch (_) {
      throw const PlacesApiException(
        'The places service sent a response the app could not read.',
      );
    }
  }

  /// The backend returns errors as {"error": "..."}.
  String? _errorMessage(String body) {
    try {
      final json = jsonDecode(body);
      if (json is Map<String, dynamic> && json['error'] is String) {
        return json['error'] as String;
      }
    } catch (_) {
      // Not JSON; fall back to the generic message.
    }
    return null;
  }
}

/// One shared instance for the whole app, so results and photos loaded on
/// one screen are reused everywhere.
final placesApi = PlacesApi();
