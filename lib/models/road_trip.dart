import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

/// A kind of stop to look for along the road.
enum StopKind {
  food('food', 'Food', Icons.restaurant, Color(0xFFD84315)),
  gas('gas', 'Gas', Icons.local_gas_station, Color(0xFFEF6C00)),
  ev('ev', 'EV charging', Icons.ev_station, Color(0xFF2E7D32)),
  coffee('coffee', 'Coffee', Icons.local_cafe, Color(0xFF6D4C41)),
  pharmacy('pharmacy', 'Pharmacy', Icons.local_pharmacy, Color(0xFF00897B)),
  costco('costco', 'Costco', Icons.shopping_cart_outlined, Color(0xFF1565C0)),
  grocery('grocery', 'Groceries', Icons.local_grocery_store, Color(0xFF558B2F)),
  rest('rest', 'Rest area', Icons.wc, Color(0xFF5E35B1)),
  hotel('hotel', 'Hotels', Icons.hotel_outlined, Color(0xFFAD1457)),
  custom('custom', 'Your stop', Icons.push_pin_outlined, Color(0xFF37474F));

  const StopKind(this.id, this.label, this.icon, this.color);
  final String id;
  final String label;
  final IconData icon;
  final Color color;

  static StopKind? byId(String? id) {
    for (final k in values) {
      if (k.id == id) return k;
    }
    return null;
  }
}

/// The driving route between two places, from GET /api/roadtrip/route.
class RoadRoute {
  const RoadRoute({
    required this.from,
    required this.to,
    required this.distanceMiles,
    required this.durationMinutes,
    required this.encodedPolyline,
    required this.points,
    this.summary,
  });

  final String from;
  final String to;
  final double distanceMiles;
  final int durationMinutes;

  /// e.g. "I-75 N"
  final String? summary;
  final String encodedPolyline;
  final List<LatLng> points;

  factory RoadRoute.fromJson(Map<String, dynamic> j) {
    final encoded = j['polyline'] as String? ?? '';
    return RoadRoute(
      from: j['from'] as String? ?? '',
      to: j['to'] as String? ?? '',
      distanceMiles: (j['distanceMiles'] as num?)?.toDouble() ?? 0,
      durationMinutes: (j['durationMinutes'] as num?)?.round() ?? 0,
      summary: j['summary'] as String?,
      encodedPolyline: encoded,
      points: decodePolyline(encoded),
    );
  }
}

/// One place along the road.
class RoadStop {
  const RoadStop({
    required this.kind,
    required this.name,
    required this.point,
    required this.milesAhead,
    required this.offRouteMiles,
    this.address,
    this.rating,
    this.ratingCount,
    this.openNow,
    this.mapsUrl,
    this.driveMinutes,
  });

  final StopKind kind;
  final String name;
  final LatLng point;

  /// How far ahead along the route, from the chosen position.
  final double milesAhead;

  /// How far off the road it is.
  final double offRouteMiles;
  final String? address;
  final double? rating;
  final int? ratingCount;
  final bool? openNow;
  final String? mapsUrl;

  /// Driving time from the chosen position to the stop.
  final int? driveMinutes;

  factory RoadStop.fromJson(StopKind kind, Map<String, dynamic> j) => RoadStop(
        kind: kind,
        name: j['name'] as String? ?? 'Unnamed',
        point: LatLng((j['lat'] as num).toDouble(), (j['lng'] as num).toDouble()),
        milesAhead: (j['milesAhead'] as num?)?.toDouble() ?? 0,
        offRouteMiles: (j['offRouteMiles'] as num?)?.toDouble() ?? 0,
        address: j['address'] as String?,
        rating: (j['rating'] as num?)?.toDouble(),
        ratingCount: (j['ratingCount'] as num?)?.round(),
        openNow: j['openNow'] as bool?,
        mapsUrl: j['mapsUrl'] as String?,
        driveMinutes: (j['driveMinutes'] as num?)?.round(),
      );
}

/// What's ahead in one category, e.g. the next gas stations.
class StopGroup {
  const StopGroup({required this.kind, required this.label, required this.stops, this.failed = false});
  final StopKind kind;
  final String label;
  final List<RoadStop> stops;
  final bool failed;
}

/// Stops ahead from one position on the route, from POST /api/roadtrip/stops.
class RoadStops {
  const RoadStops({
    required this.atMile,
    required this.windowMiles,
    required this.position,
    required this.groups,
  });

  final double atMile;
  final double windowMiles;
  final LatLng position;
  final List<StopGroup> groups;

  List<RoadStop> get all => [for (final g in groups) ...g.stops];

  factory RoadStops.fromJson(Map<String, dynamic> j) {
    final pos = j['position'] as Map<String, dynamic>? ?? const {};
    return RoadStops(
      atMile: (j['atMile'] as num?)?.toDouble() ?? 0,
      windowMiles: (j['windowMiles'] as num?)?.toDouble() ?? 10,
      position: LatLng((pos['lat'] as num?)?.toDouble() ?? 0, (pos['lng'] as num?)?.toDouble() ?? 0),
      groups: [
        for (final c in (j['categories'] as List<dynamic>? ?? const []))
          if (c is Map<String, dynamic>)
            if (StopKind.byId(c['id'] as String?) case final kind?)
              StopGroup(
                kind: kind,
                label: c['label'] as String? ?? kind.label,
                failed: c['error'] == true,
                stops: [
                  for (final s in (c['stops'] as List<dynamic>? ?? const []))
                    if (s is Map<String, dynamic> && s['lat'] is num) RoadStop.fromJson(kind, s),
                ],
              ),
      ],
    );
  }
}

/// Google's encoded polyline format to points.
List<LatLng> decodePolyline(String encoded) {
  final points = <LatLng>[];
  var index = 0, lat = 0, lng = 0;
  while (index < encoded.length) {
    for (var part = 0; part < 2; part++) {
      var shift = 0, result = 0, b = 0;
      do {
        b = encoded.codeUnitAt(index++) - 63;
        result |= (b & 0x1f) << shift;
        shift += 5;
      } while (b >= 0x20 && index < encoded.length);
      final delta = (result & 1) != 0 ? ~(result >> 1) : (result >> 1);
      if (part == 0) {
        lat += delta;
      } else {
        lng += delta;
      }
    }
    points.add(LatLng(lat / 1e5, lng / 1e5));
  }
  return points;
}
