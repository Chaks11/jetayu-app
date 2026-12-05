import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import '../models/road_trip.dart';
import 'auth_service.dart';

class RoadTripException implements Exception {
  const RoadTripException(this.message);
  final String message;

  @override
  String toString() => 'RoadTripException: $message';
}

/// Talks to /api/roadtrip on the jetayu backend: the driving route, and the
/// gas, food, pharmacy... coming up along it.
class RoadTripApi {
  RoadTripApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, Future<RoadRoute>> _routes = {};

  Future<RoadRoute> route(String from, String to) {
    final key = '${from.toLowerCase().trim()}|${to.toLowerCase().trim()}';
    return _routes.putIfAbsent(key, () async {
      try {
        final json = await _send('GET', '/roadtrip/route', params: {'from': from, 'to': to});
        return RoadRoute.fromJson(json);
      } catch (e) {
        _routes.remove(key); // Let the user retry.
        rethrow;
      }
    });
  }

  /// What's within [windowMiles] ahead of mile [atMile] of the route.
  /// [food] is the user's preferred restaurant or cuisine ("Chick-fil-A",
  /// "Indian"), [custom] any other place ("Walmart").
  Future<RoadStops> stops(
    RoadRoute route, {
    required double atMile,
    required double windowMiles,
    required Set<StopKind> kinds,
    String? food,
    String? custom,
  }) async {
    final json = await _send('POST', '/roadtrip/stops', body: {
      'polyline': route.encodedPolyline,
      'atMile': atMile,
      'windowMiles': windowMiles,
      'categories': [
        for (final k in kinds)
          if (k != StopKind.custom || (custom != null && custom.trim().isNotEmpty))
            {
              'id': k.id,
              if (k == StopKind.food && food != null && food.trim().isNotEmpty) 'query': food.trim(),
              if (k == StopKind.custom) 'query': custom!.trim(),
            },
      ],
    });
    return RoadStops.fromJson(json);
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, String>? params,
    Map<String, dynamic>? body,
  }) async {
    if (!ApiConfig.isConfigured) {
      throw const RoadTripException(
        'The app is missing its backend key. Run it with --dart-define-from-file=dart_defines.json',
      );
    }
    final uri = Uri.parse('${ApiConfig.baseUrl}$path').replace(queryParameters: params);
    final headers = {
      'Accept': 'application/json',
      if (body != null) 'Content-Type': 'application/json',
      if (ApiConfig.functionKey.isNotEmpty) 'x-functions-key': ApiConfig.functionKey,
      ...await authService.headers(),
    };
    final http.Response response;
    try {
      response = await (method == 'GET'
              ? _client.get(uri, headers: headers)
              : _client.post(uri, headers: headers, body: jsonEncode(body)))
          .timeout(const Duration(seconds: 40));
    } on TimeoutException {
      throw const RoadTripException('The maps service is taking too long. Please try again.');
    } on Exception {
      throw const RoadTripException("Couldn't reach jetayu's servers. Check your internet connection.");
    }
    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {}
    if (response.statusCode == 200 && json != null) return json;
    if (response.statusCode == 404 && json == null) {
      throw const RoadTripException("Road trip maps aren't on the backend yet. Deploy roadtrip.py.");
    }
    final message = json?['error'];
    throw RoadTripException(
      message is String ? message : 'Something went wrong (${response.statusCode}). Please try again.',
    );
  }
}

final roadTripApi = RoadTripApi();
