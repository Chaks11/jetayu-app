import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/road_trip.dart';
import '../services/road_trip_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// Map tiles. OpenStreetMap's free tiles are fine for development; for the
/// public app, use a tile provider with a key (MapTiler, Stadia, Thunderforest...)
/// by adding to dart_defines.json:
///   "MAP_TILES_URL": "https://api.maptiler.com/maps/streets-v2/256/{z}/{x}/{y}.png?key=YOUR_KEY",
///   "MAP_TILES_ATTRIBUTION": "© MapTiler © OpenStreetMap contributors"
const _tilesUrl = String.fromEnvironment(
  'MAP_TILES_URL',
  defaultValue: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
);
const _tilesAttribution = String.fromEnvironment(
  'MAP_TILES_ATTRIBUTION',
  defaultValue: '© OpenStreetMap contributors',
);

/// Opens the road trip map to [to], from [from] or the user's home city.
/// Asks where they start from when neither is known.
Future<void> openRoadTrip(BuildContext context, {String? from, required String to}) async {
  var start = (from ?? tripStore.homeCity ?? '').trim();
  if (start.isEmpty) {
    final controller = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Where are you driving from?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'City or address, e.g. Atlanta, GA'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Show route')),
        ],
      ),
    );
    controller.dispose();
    start = (value ?? '').trim();
    if (start.isEmpty) return;
    tripStore.setHomeCity(start);
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(builder: (_) => RoadTripScreen(from: start, to: to)),
  );
}

/// The driving route on a map, with what's coming up in the next 10/25/50
/// miles: the user's preferred restaurant, gas, pharmacy, Costco and more.
class RoadTripScreen extends StatefulWidget {
  const RoadTripScreen({super.key, required this.from, required this.to});
  final String from;
  final String to;

  @override
  State<RoadTripScreen> createState() => _RoadTripScreenState();
}

class _RoadTripScreenState extends State<RoadTripScreen> {
  static const _prefsKey = 'jetayu.roadtrip.v1';
  static const _windows = [10.0, 25.0, 50.0];

  final _map = MapController();
  final _food = TextEditingController();
  final _custom = TextEditingController();

  late String _from = widget.from;
  late Future<RoadRoute> _route;
  RoadRoute? _loaded;
  List<double> _cum = const [];

  double _atMile = 0;
  double _window = 10;
  Set<StopKind> _kinds = {StopKind.food, StopKind.gas, StopKind.pharmacy, StopKind.costco};

  RoadStops? _stops;
  bool _searching = false;
  String? _stopsError;
  RoadStop? _selected;
  int _generation = 0;
  bool _mapReady = false;

  @override
  void initState() {
    super.initState();
    _route = _loadRoute();
    _restorePrefs();
  }

  @override
  void dispose() {
    _food.dispose();
    _custom.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ preferences
  Future<void> _restorePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final kinds = {
        for (final id in (j['kinds'] as List<dynamic>? ?? const []))
          if (StopKind.byId(id as String?) case final k?) k,
      };
      if (!mounted) return;
      setState(() {
        _food.text = j['food'] as String? ?? '';
        _custom.text = j['custom'] as String? ?? '';
        if (kinds.isNotEmpty) _kinds = kinds;
        final w = (j['window'] as num?)?.toDouble();
        if (w != null && _windows.contains(w)) _window = w;
      });
      if (_loaded != null) _searchStops();
    } catch (_) {
      // Defaults are fine.
    }
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'food': _food.text.trim(),
          'custom': _custom.text.trim(),
          'kinds': [for (final k in _kinds) k.id],
          'window': _window,
        }),
      );
    } catch (_) {}
  }

  // ------------------------------------------------------------ data
  Future<RoadRoute> _loadRoute() async {
    final route = await roadTripApi.route(_from, widget.to);
    if (!mounted) return route;
    final cum = <double>[0];
    const d = Distance();
    for (var i = 1; i < route.points.length; i++) {
      cum.add(cum.last + d.as(LengthUnit.Mile, route.points[i - 1], route.points[i]));
    }
    setState(() {
      _loaded = route;
      _cum = cum;
      _atMile = 0;
      _stops = null;
      _selected = null;
    });
    _searchStops();
    return route;
  }

  Future<void> _searchStops() async {
    final route = _loaded;
    if (route == null) return;
    if (_kinds.isEmpty) {
      setState(() {
        _stops = null;
        _stopsError = 'Pick at least one kind of stop.';
      });
      return;
    }
    final gen = ++_generation;
    setState(() {
      _searching = true;
      _stopsError = null;
    });
    _savePrefs();
    try {
      final stops = await roadTripApi.stops(
        route,
        atMile: _atMile,
        windowMiles: _window,
        kinds: _kinds,
        food: _food.text,
        custom: _custom.text,
      );
      if (!mounted || gen != _generation) return;
      setState(() {
        _stops = stops;
        _searching = false;
        _selected = null;
      });
      _fitWindow();
    } on RoadTripException catch (e) {
      if (!mounted || gen != _generation) return;
      setState(() {
        _searching = false;
        _stopsError = e.message;
      });
    }
  }

  /// The route from [_atMile] to [_atMile] + [_window].
  List<LatLng> _windowPoints() {
    final route = _loaded;
    if (route == null || route.points.length < 2) return const [];
    final end = _atMile + _window;
    return [
      _pointAt(_atMile),
      for (var i = 0; i < route.points.length; i++)
        if (_cum[i] > _atMile && _cum[i] < end) route.points[i],
      _pointAt(end),
    ];
  }

  LatLng _pointAt(double mile) {
    final pts = _loaded!.points;
    if (mile <= 0) return pts.first;
    for (var i = 1; i < pts.length; i++) {
      if (_cum[i] >= mile) {
        final span = (_cum[i] - _cum[i - 1]).abs() < 1e-9 ? 1e-9 : _cum[i] - _cum[i - 1];
        final t = (mile - _cum[i - 1]) / span;
        final a = pts[i - 1], b = pts[i];
        return LatLng(a.latitude + (b.latitude - a.latitude) * t, a.longitude + (b.longitude - a.longitude) * t);
      }
    }
    return pts.last;
  }

  void _fit(List<LatLng> points) {
    if (!_mapReady || points.length < 2) return;
    try {
      _map.fitCamera(CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(points),
        padding: const EdgeInsets.all(48),
      ));
    } catch (_) {
      // Map not laid out yet.
    }
  }

  void _fitWindow() => _fit([..._windowPoints(), ...?_stops?.all.map((s) => s.point)]);

  void _focus(RoadStop stop) {
    setState(() => _selected = stop);
    if (_mapReady) _map.move(stop.point, 14);
  }

  Future<void> _open(Uri uri) async {
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text("Couldn't open Maps.")));
    }
  }

  void _navigateTrip() => _open(Uri.https('www.google.com', '/maps/dir/', {
        'api': '1',
        'origin': _from,
        'destination': widget.to,
        'travelmode': 'driving',
      }));

  void _navigateTo(RoadStop s) {
    final here = _stops?.position;
    _open(Uri.https('www.google.com', '/maps/dir/', {
      'api': '1',
      if (here != null) 'origin': '${here.latitude},${here.longitude}',
      'destination': '${s.point.latitude},${s.point.longitude}',
      'travelmode': 'driving',
    }));
  }

  Future<void> _changeStart() async {
    final controller = TextEditingController(text: _from);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Starting from'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'City or address'),
          onSubmitted: (v) => Navigator.pop(context, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Use')),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty || value.trim() == _from) return;
    setState(() {
      _from = value.trim();
      _loaded = null;
      _route = _loadRoute();
    });
  }

  // ------------------------------------------------------------ UI
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Road trip to ${widget.to}')),
      body: FutureBuilder<RoadRoute>(
        future: _route,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final e = snapshot.error;
            return PageBody(children: [
              EmptyState(
                icon: Icons.wrong_location_outlined,
                message: e is RoadTripException ? e.message : "Couldn't load the route.",
                actionLabel: 'Change start',
                onAction: _changeStart,
              ),
            ]);
          }
          final route = _loaded;
          if (route == null) {
            return const Center(child: CircularProgressIndicator());
          }
          return LayoutBuilder(builder: (context, size) {
            final wide = size.maxWidth >= 900;
            final map = _mapView(context, route);
            final panel = _panel(context, route);
            if (wide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 3, child: map),
                  SizedBox(width: 420, child: panel),
                ],
              );
            }
            return Column(
              children: [
                SizedBox(height: size.maxHeight * 0.42, child: map),
                Expanded(child: panel),
              ],
            );
          });
        },
      ),
    );
  }

  Widget _mapView(BuildContext context, RoadRoute route) {
    final scheme = Theme.of(context).colorScheme;
    final stops = _stops?.all ?? const <RoadStop>[];
    final position = _pointAt(_atMile);

    Marker pin(LatLng at, IconData icon, Color color, {double size = 34, String? tip}) => Marker(
          point: at,
          width: size,
          height: size,
          child: Tooltip(
            message: tip ?? '',
            child: Container(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [BoxShadow(blurRadius: 4, color: Color(0x55000000))],
              ),
              child: Icon(icon, color: Colors.white, size: size * 0.55),
            ),
          ),
        );

    return FlutterMap(
      mapController: _map,
      options: MapOptions(
        initialCameraFit: CameraFit.bounds(
          bounds: LatLngBounds.fromPoints(route.points),
          padding: const EdgeInsets.all(40),
        ),
        onMapReady: () {
          _mapReady = true;
          if (_stops != null) _fitWindow();
        },
      ),
      children: [
        TileLayer(urlTemplate: _tilesUrl, userAgentPackageName: 'com.jetayu.app'),
        PolylineLayer(polylines: [
          Polyline(points: route.points, strokeWidth: 5, color: scheme.primary.withAlpha(150)),
          Polyline(points: _windowPoints(), strokeWidth: 8, color: scheme.tertiary),
        ]),
        MarkerLayer(markers: [
          pin(route.points.first, Icons.trip_origin, Colors.green.shade700, tip: _from),
          pin(route.points.last, Icons.flag, Colors.red.shade700, tip: widget.to),
          for (final s in stops)
            Marker(
              point: s.point,
              width: identical(s, _selected) ? 44 : 32,
              height: identical(s, _selected) ? 44 : 32,
              child: GestureDetector(
                onTap: () => _focus(s),
                child: Tooltip(
                  message: '${s.name} · ${s.milesAhead.toStringAsFixed(1)} mi ahead',
                  child: Container(
                    decoration: BoxDecoration(
                      color: s.kind.color,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: identical(s, _selected) ? 3 : 2),
                      boxShadow: const [BoxShadow(blurRadius: 4, color: Color(0x55000000))],
                    ),
                    child: Icon(s.kind.icon, color: Colors.white, size: identical(s, _selected) ? 24 : 17),
                  ),
                ),
              ),
            ),
          pin(position, Icons.navigation, Colors.blue.shade700, size: 30, tip: 'You (mile ${_atMile.round()})'),
        ]),
        RichAttributionWidget(attributions: [
          TextSourceAttribution(
            _tilesAttribution,
            onTap: () => _open(Uri.parse('https://www.openstreetmap.org/copyright')),
          ),
        ]),
      ],
    );
  }

  Widget _panel(BuildContext context, RoadRoute route) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final total = route.distanceMiles <= 0 ? (_cum.isEmpty ? 1.0 : _cum.last) : route.distanceMiles;
    final stops = _stops;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      children: [
        // Route summary
        Text('$_from → ${widget.to}', style: text.titleMedium),
        Text(
          '${route.distanceMiles.round()} mi · ${durationLabel(route.durationMinutes)} with traffic'
          '${route.summary == null ? '' : ' · via ${route.summary}'}',
          style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: _navigateTrip,
            icon: const Icon(Icons.navigation_outlined, size: 18),
            label: const Text('Start navigation'),
          ),
          OutlinedButton.icon(
            onPressed: _changeStart,
            icon: const Icon(Icons.edit_location_alt_outlined, size: 18),
            label: const Text('Change start'),
          ),
        ]),
        const Divider(height: 28),

        // Where on the route
        Text('Where are you on the route?', style: text.titleSmall),
        Row(children: [
          Expanded(
            child: Slider(
              value: _atMile.clamp(0.0, total).toDouble(),
              max: total,
              label: 'Mile ${_atMile.round()}',
              divisions: total > 1 ? total.round() : null,
              onChanged: (v) => setState(() => _atMile = v),
              onChangeEnd: (_) => _searchStops(),
            ),
          ),
          SizedBox(
            width: 92,
            child: Text(
              _atMile < 0.5 ? 'At the start' : 'Mile ${_atMile.round()}',
              textAlign: TextAlign.end,
            ),
          ),
        ]),
        Text('Show stops in the next', style: text.titleSmall),
        const SizedBox(height: 6),
        SegmentedButton<double>(
          segments: [
            for (final w in _windows) ButtonSegment(value: w, label: Text('${w.round()} mi')),
          ],
          selected: {_window},
          onSelectionChanged: (s) {
            setState(() => _window = s.first);
            _searchStops();
          },
        ),
        const SizedBox(height: 14),

        // What to look for
        Text('Look for', style: text.titleSmall),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final k in StopKind.values)
            if (k != StopKind.custom || _custom.text.trim().isNotEmpty)
              FilterChip(
                avatar: Icon(k.icon, size: 18, color: k.color),
                label: Text(k == StopKind.food && _food.text.trim().isNotEmpty
                    ? _food.text.trim()
                    : k == StopKind.custom
                        ? _custom.text.trim()
                        : k.label),
                selected: _kinds.contains(k),
                onSelected: (on) {
                  setState(() => on ? _kinds.add(k) : _kinds.remove(k));
                  _searchStops();
                },
              ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _food,
              decoration: const InputDecoration(
                labelText: 'Preferred restaurant or cuisine',
                hintText: 'e.g. Chick-fil-A, Indian, Starbucks',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (_) {
                setState(() => _kinds.add(StopKind.food));
                _searchStops();
              },
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _custom,
              decoration: const InputDecoration(
                labelText: 'Any other stop',
                hintText: 'e.g. Walmart, Buc-ee\'s',
                border: OutlineInputBorder(),
                isDense: true,
              ),
              onSubmitted: (v) {
                setState(() => v.trim().isEmpty ? _kinds.remove(StopKind.custom) : _kinds.add(StopKind.custom));
                _searchStops();
              },
            ),
          ),
        ]),
        const Divider(height: 28),

        // Results
        Row(children: [
          Expanded(
            child: Text(
              'Next ${_window.round()} miles${_atMile < 0.5 ? '' : ' from mile ${_atMile.round()}'}',
              style: text.titleMedium,
            ),
          ),
          if (_searching)
            const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
          else
            IconButton(
              tooltip: 'Search again',
              onPressed: _searchStops,
              icon: const Icon(Icons.refresh),
            ),
        ]),
        if (_stopsError != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(_stopsError!, style: TextStyle(color: scheme.error)),
          ),
        if (stops != null)
          for (final g in stops.groups) _group(context, g),
        if (stops == null && _searching)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('Finding stops along your route…')),
          ),
        const SizedBox(height: 8),
        Text(
          'Places from Google. "Off road" is the distance from the highway.',
          style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }

  Widget _group(BuildContext context, StopGroup g) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final next = g.stops.isEmpty ? null : g.stops.first;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 4, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: g.kind.color,
                child: Icon(g.kind.icon, size: 16, color: Colors.white),
              ),
              const SizedBox(width: 10),
              Expanded(child: Text(g.label, style: text.titleSmall)),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  next == null ? (g.failed ? "Couldn't search" : 'None') : 'Next: ${next.milesAhead.toStringAsFixed(1)} mi',
                  style: text.labelLarge?.copyWith(
                    color: next == null ? scheme.onSurfaceVariant : g.kind.color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ]),
            if (g.stops.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(38, 4, 8, 6),
                child: Text(
                  g.failed
                      ? 'The search failed. Tap refresh to try again.'
                      : _window < 50
                          ? 'Nothing in the next ${_window.round()} miles. Try a longer distance.'
                          : 'Nothing in the next ${_window.round()} miles.',
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              ),
            for (final s in g.stops)
              ListTile(
                dense: true,
                selected: identical(s, _selected),
                contentPadding: const EdgeInsets.only(left: 38, right: 0),
                title: Text(s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  [
                    '${s.milesAhead.toStringAsFixed(1)} mi ahead',
                    if (s.offRouteMiles >= 0.2) '${s.offRouteMiles.toStringAsFixed(1)} mi off road',
                    if (s.openNow == true) 'Open now',
                    if (s.openNow == false) 'Closed now',
                    if (s.rating != null) '★ ${s.rating!.toStringAsFixed(1)}',
                  ].join(' · '),
                ),
                onTap: () => _focus(s),
                trailing: IconButton(
                  tooltip: 'Directions',
                  icon: const Icon(Icons.directions_outlined),
                  onPressed: () => _navigateTo(s),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
