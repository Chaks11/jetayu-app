import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';
import '../data/destination_info.dart';
import '../models/place.dart';
import '../models/trip_type.dart';

/// A destination suggested for a trip type.
class TripIdea {
  const TripIdea({
    required this.name,
    required this.label,
    this.why,
    this.highlights = const [],
    this.seasonNote,
    this.goodNow = true,
    this.driveHours,
    this.distanceMiles,
  });

  final String name;

  /// What becomes the trip destination, e.g. "Destin, FL".
  final String label;
  final String? why;
  final List<String> highlights;

  /// e.g. "Best months: Apr–Oct." or "Manatees gather here November to March."
  final String? seasonNote;

  /// Whether the chosen month is a good time to go.
  final bool goodNow;

  /// Rough driving time from home, when that makes sense.
  final double? driveHours;
  final int? distanceMiles;

  factory TripIdea.fromJson(Map<String, dynamic> j) {
    final highlights = j['highlights'];
    return TripIdea(
      name: j['name'] as String? ?? 'Destination',
      label: j['label'] as String? ?? (j['name'] as String? ?? ''),
      why: j['why'] as String?,
      highlights: highlights is List
          ? [for (final h in highlights) if (h is String) h]
          : const [],
      seasonNote: j['seasonNote'] as String?,
      goodNow: j['goodNow'] as bool? ?? true,
      driveHours: (j['driveHours'] as num?)?.toDouble(),
      distanceMiles: (j['distanceMiles'] as num?)?.toInt(),
    );
  }
}

class TripIdeas {
  const TripIdeas({required this.ideas, this.note, this.fromLabel});
  final List<TripIdea> ideas;
  final String? note;

  /// How the backend understood the home city, e.g. "Atlanta, GA, USA".
  final String? fromLabel;
}

class IdeasApiException implements Exception {
  const IdeasApiException(this.message);
  final String message;

  @override
  String toString() => 'IdeasApiException: $message';
}

/// Talks to GET /api/ideas and GET /api/themed. Answers are kept for the
/// session.
class IdeasApi {
  IdeasApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, Future<TripIdeas>> _ideas = {};
  final Map<String, Future<List<Place>>> _themed = {};

  Future<TripIdeas> ideas({
    required TripType type,
    required TripRange range,
    required int month,
    String? home,
  }) {
    final params = {
      'type': type.apiValue,
      'range': range.apiValue,
      'month': '$month',
      if (home != null && home.isNotEmpty) 'from': home,
    };
    final key = params.values.join('|').toLowerCase();
    return _ideas.putIfAbsent(key, () async {
      try {
        final json = await _get('/ideas', params, const Duration(seconds: 50));
        final raw = json['ideas'];
        final from = json['from'];
        return TripIdeas(
          ideas: raw is List
              ? [
                  for (final i in raw)
                    if (i is Map<String, dynamic>) TripIdea.fromJson(i),
                ]
              : const [],
          note: json['note'] as String?,
          fromLabel: from is Map<String, dynamic> ? from['label'] as String? : null,
        );
      } catch (_) {
        _ideas.remove(key);
        rethrow;
      }
    });
  }

  /// Places that suit [type] at a destination: beaches, trails, temples...
  Future<List<Place>> themedPlaces(TripType type, String destination) {
    final parts = destinationPartsFor(destination);
    final params = {
      'type': type.apiValue,
      'city': parts.city,
      if (parts.stateCode != null) 'stateCode': parts.stateCode!,
      if (parts.countryCode != null) 'countryCode': parts.countryCode!,
    };
    final key = params.values.join('|').toLowerCase();
    return _themed.putIfAbsent(key, () async {
      try {
        final json = await _get('/themed', params, const Duration(seconds: 25));
        final raw = json['places'];
        return raw is List
            ? [
                for (final p in raw)
                  if (p is Map<String, dynamic>) Place.fromJson(p),
              ]
            : <Place>[];
      } catch (_) {
        _themed.remove(key);
        rethrow;
      }
    });
  }

  final Map<String, Future<VisitTime?>> _visitTimes = {};

  /// How long people usually spend at a place, from jetayu's AI. Null when
  /// it isn't known (the app then keeps its own estimate). Never throws.
  Future<VisitTime?> visitTime(String name, {String? placeType, String? near}) {
    final key = '${name.toLowerCase()}|${placeType ?? ''}|${near ?? ''}';
    return _visitTimes.putIfAbsent(key, () async {
      try {
        final json = await _get(
          '/visit-time',
          {
            'name': name,
            if (placeType != null) 'type': placeType,
            if (near != null) 'near': near,
          },
          const Duration(seconds: 15),
        );
        final minutes = json['minutes'];
        if (minutes is! num || minutes <= 0) return null;
        return VisitTime(
          minutes: minutes.round(),
          range: json['range'] as String?,
          note: json['note'] as String?,
        );
      } catch (_) {
        _visitTimes.remove(key); // Try again next time.
        return null;
      }
    });
  }

  Future<Map<String, dynamic>> _get(
    String path,
    Map<String, String> params,
    Duration timeout,
  ) async {
    if (!ApiConfig.isConfigured) {
      throw const IdeasApiException(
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
      throw const IdeasApiException('This is taking too long. Please try again.');
    } on Exception {
      throw const IdeasApiException(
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
      throw const IdeasApiException(
        "Trip ideas aren't on the backend yet. Deploy ideas.py to turn them on.",
      );
    }
    final message = json?['error'];
    throw IdeasApiException(
      message is String
          ? message
          : 'Something went wrong (${response.statusCode}). Please try again.',
    );
  }
}

final ideasApi = IdeasApi();

/// Typical time spent at a place, e.g. 60 minutes, "1-1.5 h".
class VisitTime {
  const VisitTime({required this.minutes, this.range, this.note});
  final int minutes;
  final String? range;
  final String? note;
}
