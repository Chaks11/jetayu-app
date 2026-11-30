import 'package:flutter/material.dart';

import '../models/place.dart';
import '../models/trip.dart';
import '../services/places_api.dart';
import 'common.dart';
import 'place_card.dart';

/// How many cards in a list load their photo automatically. Each photo is a
/// billed Google request with a small daily cap, so the rest load on tap.
const int autoPhotoCount = 6;

/// Places for one search (category + audience + cuisine), with paging.
///
/// Give it a new [query] and it loads the new results. Results already
/// loaded this session come back instantly without a new Google request.
class PlacesSection extends StatefulWidget {
  const PlacesSection({
    super.key,
    required this.trip,
    required this.query,
    required this.title,
    this.limit,
    this.onSeeAll,
  });

  final Trip trip;
  final PlacesQuery query;
  final String title;

  /// Show only the first [limit] places (for previews), with [onSeeAll].
  final int? limit;
  final VoidCallback? onSeeAll;

  @override
  State<PlacesSection> createState() => _PlacesSectionState();
}

class _PlacesSectionState extends State<PlacesSection> {
  List<Place> _places = const [];
  String? _nextPageToken;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  /// Bumped on every new search so late responses from an old one are ignored.
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(PlacesSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.query.cacheKey != widget.query.cacheKey) _load();
  }

  /// Loads the first page: from memory if this search ran before.
  /// Called from initState/didUpdateWidget (before a build) or inside setState.
  void _load({bool refresh = false}) {
    final generation = ++_generation;
    final query = widget.query;

    final cached = refresh ? null : placesApi.cached(query);
    _places = cached?.places ?? const [];
    _nextPageToken = cached?.nextPageToken;
    _loading = cached == null;
    _loadingMore = false;
    _error = null;

    if (cached == null) _fetchFirstPage(query, generation, refresh: refresh);
  }

  Future<void> _fetchFirstPage(
    PlacesQuery query,
    int generation, {
    required bool refresh,
  }) async {
    try {
      final page = await placesApi.search(query, refresh: refresh);
      if (!mounted || generation != _generation) return;
      setState(() {
        _places = page.places;
        _nextPageToken = page.nextPageToken;
        _loading = false;
      });
    } on PlacesApiException catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  void _refresh() => setState(() => _load(refresh: true));

  Future<void> _loadMore() async {
    final token = _nextPageToken;
    if (token == null || _loadingMore) return;
    final generation = _generation;
    setState(() => _loadingMore = true);
    try {
      final page = await placesApi.search(widget.query, pageToken: token);
      if (!mounted || generation != _generation) return;
      // Google occasionally repeats a place across pages; show it once.
      final seen = {for (final p in _places) p.id};
      setState(() {
        _places = [
          ..._places,
          ...page.places.where((p) => seen.add(p.id)),
        ];
        _nextPageToken = page.nextPageToken;
        _loadingMore = false;
      });
    } on PlacesApiException catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(e.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);

    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: SectionTitle(widget.title)),
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _refresh,
          ),
        ),
      ],
    );

    if (_loading) {
      return Column(
        children: [
          header,
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 40),
            child: Center(child: CircularProgressIndicator()),
          ),
        ],
      );
    }

    if (_error != null) {
      return Column(
        children: [
          header,
          EmptyState(
            icon: Icons.cloud_off_outlined,
            message: _error!,
            actionLabel: 'Try again',
            onAction: _refresh,
          ),
        ],
      );
    }

    if (_places.isEmpty) {
      return Column(
        children: [
          header,
          EmptyState(
            icon: widget.query.category.icon,
            message:
                'No ${widget.query.category.label.toLowerCase()} found in ${widget.query.city}.',
          ),
        ],
      );
    }

    final limit = widget.limit;
    final shown = limit == null ? _places : _places.take(limit).toList();
    final hiddenCount = _places.length - shown.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        for (final (i, place) in shown.indexed)
          PlaceCard(
            key: ValueKey(place.id),
            place: place,
            trip: widget.trip,
            category: widget.query.category,
            autoLoadPhoto: i < autoPhotoCount,
          ),
        if (limit != null && widget.onSeeAll != null && hiddenCount > 0)
          Center(
            child: TextButton.icon(
              onPressed: widget.onSeeAll,
              icon: const Icon(Icons.arrow_forward),
              label: Text('See all ${widget.query.category.label.toLowerCase()}'),
            ),
          )
        else if (limit == null && _nextPageToken != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Center(
              child: _loadingMore
                  ? const SizedBox(
                      width: 28,
                      height: 28,
                      child: CircularProgressIndicator(strokeWidth: 3),
                    )
                  : OutlinedButton.icon(
                      onPressed: _loadMore,
                      icon: const Icon(Icons.expand_more),
                      label: const Text('Show more places'),
                    ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 4),
          // Google requires this credit wherever its place data is shown.
          child: Text('Google Maps', style: small),
        ),
      ],
    );
  }
}
