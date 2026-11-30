import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../data/destination_info.dart';
import '../models/event.dart';
import '../models/trip.dart';

/// Events per page. The backend allows up to 50.
const int eventsPageSize = 20;

/// Ticketmaster refuses results beyond (page + 1) * size = 1000.
const int _maxResultsDepth = 1000;

/// ISO country codes for the countries in data/cities.dart.
const Map<String, String> _countryCodes = {
  'United States': 'US',
  'Canada': 'CA',
  'Mexico': 'MX',
  'United Kingdom': 'GB',
  'Ireland': 'IE',
  'France': 'FR',
  'Monaco': 'MC',
  'Italy': 'IT',
  'Spain': 'ES',
  'Portugal': 'PT',
  'Germany': 'DE',
  'Netherlands': 'NL',
  'Belgium': 'BE',
  'Luxembourg': 'LU',
  'Switzerland': 'CH',
  'Austria': 'AT',
  'Czechia': 'CZ',
  'Hungary': 'HU',
  'Poland': 'PL',
  'Greece': 'GR',
  'Croatia': 'HR',
  'Montenegro': 'ME',
  'Slovenia': 'SI',
  'Denmark': 'DK',
  'Sweden': 'SE',
  'Norway': 'NO',
  'Finland': 'FI',
  'Iceland': 'IS',
  'Estonia': 'EE',
  'Latvia': 'LV',
  'Lithuania': 'LT',
  'Malta': 'MT',
  'Romania': 'RO',
  'Türkiye': 'TR',
};

/// Where our city names differ from the names Ticketmaster uses.
const Map<String, String> _ticketmasterCityNames = {
  'New York City': 'New York',
};

DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

String _ymd(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-'
    '${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// What to search for: a place and a date range.
class EventsQuery {
  const EventsQuery({
    required this.city,
    required this.startDate,
    required this.endDate,
    this.stateCode,
    this.countryCode,
  });

  final String city;
  final String? stateCode;
  final String? countryCode;
  final DateTime startDate;
  final DateTime endDate;

  /// Builds the search for a trip, or returns null if the trip has
  /// already ended (nothing upcoming to show).
  ///
  /// - Trip with dates: from today or the trip start (whichever is later)
  ///   to the trip end.
  /// - Trip without dates: the next two weeks.
  static EventsQuery? forTrip(Trip trip, {DateTime? now}) {
    final today = _dateOnly(now ?? DateTime.now());

    DateTime start;
    DateTime end;
    if (trip.hasDates) {
      final tripStart = _dateOnly(trip.startDate!);
      final tripEnd = _dateOnly(trip.endDate!);
      if (tripEnd.isBefore(today)) return null;
      start = tripStart.isBefore(today) ? today : tripStart;
      end = tripEnd;
    } else {
      start = today;
      end = DateTime(today.year, today.month, today.day + 14);
    }

    final known = cityForLabel(trip.destination);
    if (known != null) {
      return EventsQuery(
        city: _ticketmasterCityNames[known.name] ?? known.name,
        // Only US and Canadian cities carry a state/province code.
        stateCode: known.regionCode,
        countryCode: _countryCodes[known.country],
        startDate: start,
        endDate: end,
      );
    }

    // A destination the user typed themselves: search by the first part.
    return EventsQuery(
      city: trip.destination.split(',').first.trim(),
      startDate: start,
      endDate: end,
    );
  }

  /// Changes whenever the search would return different results.
  String get cacheKey =>
      '$city|${stateCode ?? ''}|${countryCode ?? ''}|${_ymd(startDate)}|${_ymd(endDate)}';

  Map<String, String> toParams({required int page, required int size}) => {
        'city': city,
        if (stateCode != null) 'stateCode': stateCode!,
        if (countryCode != null) 'countryCode': countryCode!,
        'startDate': _ymd(startDate),
        'endDate': _ymd(endDate),
        'size': '$size',
        'page': '$page',
      };
}

/// One page of results.
class EventsPage {
  const EventsPage({
    required this.events,
    required this.page,
    required this.totalPages,
    required this.totalElements,
  });

  final List<Event> events;
  final int page;
  final int totalPages;
  final int totalElements;

  /// Whether another page exists and Ticketmaster will serve it.
  bool get hasMore =>
      page + 1 < totalPages && (page + 2) * eventsPageSize <= _maxResultsDepth;
}

/// A problem the user can understand. [message] is safe to show on screen.
class EventsApiException implements Exception {
  const EventsApiException(this.message);
  final String message;

  @override
  String toString() => 'EventsApiException: $message';
}

/// Talks to GET /api/events on the jetayu backend.
class EventsApi {
  EventsApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 20);

  Future<EventsPage> search(EventsQuery query, {int page = 0}) async {
    if (!ApiConfig.isConfigured) {
      throw const EventsApiException(
        'The app is missing its backend key. Run it with '
        '--dart-define-from-file=dart_defines.json',
      );
    }

    final uri = Uri.parse('${ApiConfig.baseUrl}/events').replace(
      queryParameters: query.toParams(page: page, size: eventsPageSize),
    );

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
      throw const EventsApiException(
        'The events service took too long to respond. Please try again.',
      );
    } on Exception {
      // Covers no internet, DNS failures and refused connections.
      throw const EventsApiException(
        "Couldn't reach the events service. Check your internet connection.",
      );
    }

    switch (response.statusCode) {
      case 200:
        return _parsePage(response.body);
      case 400:
        throw EventsApiException(
          _errorMessage(response.body) ?? "Couldn't search events for this trip.",
        );
      case 401:
      case 403:
        throw const EventsApiException(
          'The backend rejected the app key. Check JETAYU_FUNCTION_KEY in '
          'dart_defines.json.',
        );
      case 429:
        throw const EventsApiException(
          'The events service is busy right now. Please try again in a moment.',
        );
      default:
        throw EventsApiException(
          _errorMessage(response.body) ??
              'The events service had a problem (${response.statusCode}). '
                  'Please try again.',
        );
    }
  }

  EventsPage _parsePage(String body) {
    try {
      final json = jsonDecode(body) as Map<String, dynamic>;
      final rawEvents = (json['events'] as List<dynamic>? ?? const []);
      final page = json['page'] as Map<String, dynamic>? ?? const {};
      return EventsPage(
        events: [
          for (final e in rawEvents)
            if (e is Map<String, dynamic>) Event.fromJson(e),
        ],
        page: (page['number'] as num?)?.toInt() ?? 0,
        totalPages: (page['totalPages'] as num?)?.toInt() ?? 0,
        totalElements: (page['totalElements'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      throw const EventsApiException(
        'The events service sent a response the app could not read.',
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

/// One shared instance for the whole app.
final eventsApi = EventsApi();
