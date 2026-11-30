import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';

/// Where a travel time came from.
enum TravelSource {
  /// Google Routes with live or predicted traffic for the departure time.
  traffic,

  /// Google Routes, but without traffic (e.g. departure time already passed).
  route,

  /// The app's own estimate from straight-line distance. Used when the
  /// backend's travel-time endpoint isn't reachable.
  estimate,
}

/// Driving time and distance between two activities.
class TravelLeg {
  const TravelLeg({
    required this.minutes,
    required this.source,
    this.distanceMeters,
    this.noTrafficMinutes,
  });

  final int minutes;
  final TravelSource source;
  final int? distanceMeters;

  /// Same route without traffic, when Google reports it.
  final int? noTrafficMinutes;

  /// Extra minutes caused by traffic, or 0.
  int get trafficDelay =>
      noTrafficMinutes == null ? 0 : math.max(0, minutes - noTrafficMinutes!);
}

/// Talks to GET /api/travel-time on the jetayu backend, which asks the
/// Google Routes API for a traffic-aware driving time.
///
/// Results are kept in memory per origin, destination and 15-minute
/// departure window, so redrawing the itinerary doesn't cost new requests.
class TravelApi {
  TravelApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const Duration _timeout = Duration(seconds: 15);

  final Map<String, Future<TravelLeg>> _cache = {};

  /// Set when the backend doesn't have the endpoint yet (404), so the app
  /// stops asking for the rest of the session and uses estimates instead.
  bool _endpointMissing = false;

  Future<TravelLeg> drivingTime({
    required double fromLat,
    required double fromLng,
    required double toLat,
    required double toLng,
    required DateTime departAt,
  }) {
    final bucket = departAt.millisecondsSinceEpoch ~/ (15 * 60 * 1000);
    final key = [
      fromLat.toStringAsFixed(4),
      fromLng.toStringAsFixed(4),
      toLat.toStringAsFixed(4),
      toLng.toStringAsFixed(4),
      bucket,
    ].join('|');

    return _cache.putIfAbsent(key, () async {
      final estimate = estimateDriving(fromLat, fromLng, toLat, toLng);
      if (_endpointMissing || !ApiConfig.isConfigured) return estimate;
      try {
        return await _fetch(fromLat, fromLng, toLat, toLng, departAt);
      } catch (_) {
        // Don't keep a failed lookup: try the backend again next time.
        scheduleMicrotask(() => _cache.remove(key));
        return estimate;
      }
    });
  }

  Future<TravelLeg> _fetch(
    double fromLat,
    double fromLng,
    double toLat,
    double toLng,
    DateTime departAt,
  ) async {
    final uri = Uri.parse('${ApiConfig.baseUrl}/travel-time').replace(
      queryParameters: {
        'originLat': '$fromLat',
        'originLng': '$fromLng',
        'destLat': '$toLat',
        'destLng': '$toLng',
        'departAt': departAt.toUtc().toIso8601String(),
        'mode': 'drive',
      },
    );

    final response = await _client.get(
      uri,
      headers: {
        'Accept': 'application/json',
        if (ApiConfig.functionKey.isNotEmpty)
          'x-functions-key': ApiConfig.functionKey,
        ...await authService.headers(),
      },
    ).timeout(_timeout);

    if (response.statusCode == 404) {
      _endpointMissing = true;
      throw StateError('travel-time endpoint not deployed');
    }
    if (response.statusCode != 200) {
      throw StateError('travel-time failed: ${response.statusCode}');
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
    final minutes = (json['durationMinutes'] as num?)?.round();
    if (minutes == null) throw StateError('travel-time: no duration');
    return TravelLeg(
      minutes: minutes,
      distanceMeters: (json['distanceMeters'] as num?)?.round(),
      noTrafficMinutes: (json['staticDurationMinutes'] as num?)?.round(),
      source: json['trafficAware'] == true
          ? TravelSource.traffic
          : TravelSource.route,
    );
  }
}

/// A rough driving time from straight-line distance: roads are about 35%
/// longer than a straight line, city driving averages about 35 km/h, plus
/// 5 minutes to park. Good enough to flag obvious clashes offline.
TravelLeg estimateDriving(
  double fromLat,
  double fromLng,
  double toLat,
  double toLng,
) {
  final straight = _haversineMeters(fromLat, fromLng, toLat, toLng);
  final road = straight * 1.35;
  final minutes = straight < 150 ? 0 : (road / 1000 / 35 * 60).ceil() + 5;
  return TravelLeg(
    minutes: minutes,
    distanceMeters: road.round(),
    source: TravelSource.estimate,
  );
}

double _haversineMeters(double lat1, double lon1, double lat2, double lon2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLon = rad(lon2 - lon1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) *
          math.cos(rad(lat2)) *
          math.sin(dLon / 2) *
          math.sin(dLon / 2);
  return 2 * r * math.asin(math.sqrt(a));
}

/// One shared instance for the whole app.
final travelApi = TravelApi();
