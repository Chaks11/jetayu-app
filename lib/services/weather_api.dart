import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../config/api_config.dart';
import 'auth_service.dart';
import '../data/destination_info.dart';
import '../models/trip.dart';

/// One day of weather: a forecast, or typical weather for that date.
class WeatherDay {
  const WeatherDay({
    required this.date,
    required this.isForecast,
    this.code,
    this.highC,
    this.lowC,
    this.rainChance,
    this.rainMm,
    this.windKph,
  });

  final DateTime date;

  /// True for a real forecast; false for the 10-year average for this date.
  final bool isForecast;

  /// WMO weather code (0 clear ... 95 thunderstorm).
  final int? code;
  final double? highC;
  final double? lowC;

  /// Percent. For typical days: how often it rained on this date.
  final int? rainChance;
  final double? rainMm;
  final double? windKph;

  factory WeatherDay.fromJson(Map<String, dynamic> j) => WeatherDay(
        date: DateTime.parse(j['date'] as String),
        isForecast: j['source'] == 'forecast',
        code: (j['code'] as num?)?.toInt(),
        highC: (j['highC'] as num?)?.toDouble(),
        lowC: (j['lowC'] as num?)?.toDouble(),
        rainChance: (j['rainChance'] as num?)?.round(),
        rainMm: (j['rainMm'] as num?)?.toDouble(),
        windKph: (j['windKph'] as num?)?.toDouble(),
      );
}

/// A seasonal warning, e.g. hurricane season.
class WeatherAlert {
  const WeatherAlert(this.title, this.message);
  final String title;
  final String message;
}

class TripWeather {
  const TripWeather({
    required this.forecast,
    required this.tripDays,
    required this.alerts,
    this.typicalYears = 10,
  });

  /// The next 16 days at the destination.
  final List<WeatherDay> forecast;

  /// One entry per trip day (forecast when close, typical otherwise).
  final List<WeatherDay> tripDays;
  final List<WeatherAlert> alerts;
  final int typicalYears;

  WeatherDay? forDate(DateTime date) {
    for (final d in tripDays) {
      if (DateUtils.isSameDay(d.date, date)) return d;
    }
    return null;
  }
}

class WeatherApiException implements Exception {
  const WeatherApiException(this.message);
  final String message;

  @override
  String toString() => 'WeatherApiException: $message';
}

/// Talks to GET /api/weather. Answers are reused for an hour, so the
/// trip page and each day card share one request.
class WeatherApi {
  WeatherApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final Map<String, (DateTime, Future<TripWeather>)> _cache = {};

  Future<TripWeather> forTrip(Trip trip, {bool refresh = false}) {
    final parts = destinationPartsFor(trip.destination);
    final params = {
      'city': parts.city,
      if (parts.stateCode != null) 'stateCode': parts.stateCode!,
      if (parts.countryCode != null) 'countryCode': parts.countryCode!,
      if (trip.hasDates) 'start': _iso(trip.startDate!),
      if (trip.hasDates) 'end': _iso(trip.endDate!),
    };
    final key = params.values.join('|').toLowerCase();
    final hit = _cache[key];
    if (!refresh &&
        hit != null &&
        DateTime.now().difference(hit.$1) < const Duration(hours: 1)) {
      return hit.$2;
    }
    final future = _fetch(params).catchError((Object e) {
      _cache.remove(key); // Let the next build retry.
      throw e;
    });
    _cache[key] = (DateTime.now(), future);
    return future;
  }

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  Future<TripWeather> _fetch(Map<String, String> params) async {
    if (!ApiConfig.isConfigured) {
      throw const WeatherApiException('The app is missing its backend key.');
    }
    final uri =
        Uri.parse('${ApiConfig.baseUrl}/weather').replace(queryParameters: params);
    final http.Response response;
    try {
      response = await _client.get(uri, headers: {
        'Accept': 'application/json',
        if (ApiConfig.functionKey.isNotEmpty)
          'x-functions-key': ApiConfig.functionKey,
        ...await authService.headers(),
      }).timeout(const Duration(seconds: 35));
    } on TimeoutException {
      throw const WeatherApiException('The weather took too long to load.');
    } on Exception {
      throw const WeatherApiException("Couldn't reach the weather service.");
    }

    Map<String, dynamic>? json;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {
      // Not JSON.
    }
    if (response.statusCode == 404) {
      throw const WeatherApiException(
        "Weather isn't on the backend yet. Deploy weather.py to turn it on.",
      );
    }
    if (response.statusCode != 200 || json == null) {
      final message = json?['error'];
      throw WeatherApiException(
        message is String ? message : "Couldn't load the weather.",
      );
    }

    List<WeatherDay> days(Object? raw) => raw is List
        ? [
            for (final d in raw)
              if (d is Map<String, dynamic> && d['date'] is String) WeatherDay.fromJson(d),
          ]
        : const [];
    final alerts = json['alerts'];
    return TripWeather(
      forecast: days(json['forecast']),
      tripDays: days(json['trip']),
      typicalYears: (json['typicalYears'] as num?)?.toInt() ?? 10,
      alerts: alerts is List
          ? [
              for (final a in alerts)
                if (a is Map<String, dynamic>)
                  WeatherAlert(a['title'] as String? ?? 'Heads up', a['message'] as String? ?? ''),
            ]
          : const [],
    );
  }
}

final weatherApi = WeatherApi();

// --------------------------------------------------------------------------- //
// Display helpers
// --------------------------------------------------------------------------- //

/// Fahrenheit for US destinations (and ones we can't place), Celsius elsewhere.
bool usesFahrenheit(Trip trip) {
  final country = destinationPartsFor(trip.destination).countryCode;
  return country == null || country == 'US';
}

String tempLabel(double? celsius, {required bool fahrenheit}) {
  if (celsius == null) return '–';
  final value = fahrenheit ? celsius * 9 / 5 + 32 : celsius;
  return '${value.round()}°';
}

/// WMO weather codes grouped into what a traveler cares about.
(IconData, String) weatherLook(int? code) {
  if (code == null) return (Icons.help_outline, 'Unknown');
  if (code == 0) return (Icons.wb_sunny_outlined, 'Sunny');
  if (code == 1) return (Icons.wb_sunny_outlined, 'Mostly sunny');
  if (code == 2) return (Icons.wb_cloudy_outlined, 'Partly cloudy');
  if (code == 3) return (Icons.cloud_outlined, 'Cloudy');
  if (code == 45 || code == 48) return (Icons.cloud_outlined, 'Fog');
  if (code >= 51 && code <= 57) return (Icons.grain, 'Drizzle');
  if (code >= 61 && code <= 67) return (Icons.water_drop_outlined, 'Rain');
  if (code >= 71 && code <= 77) return (Icons.ac_unit, 'Snow');
  if (code >= 80 && code <= 82) return (Icons.umbrella_outlined, 'Showers');
  if (code == 85 || code == 86) return (Icons.ac_unit, 'Snow showers');
  if (code >= 95) return (Icons.flash_on, 'Thunderstorms');
  return (Icons.cloud_outlined, 'Cloudy');
}
