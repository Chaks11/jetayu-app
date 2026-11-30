import 'package:flutter/material.dart';

import '../models/place.dart';
import '../models/trip.dart';
import '../models/trip_type.dart';
import '../services/ideas_api.dart';
import 'common.dart';
import 'place_card.dart';

/// Top of Explore for a trip with a type: beaches for a beach trip,
/// trails for trekking, places of worship for a pilgrimage...
class ThemedSection extends StatefulWidget {
  const ThemedSection({super.key, required this.trip});
  final Trip trip;

  @override
  State<ThemedSection> createState() => _ThemedSectionState();
}

class _ThemedSectionState extends State<ThemedSection> {
  late Future<List<Place>> _places;
  late String _key;
  bool _showAll = false;

  String get _currentKey => '${widget.trip.type.apiValue}|${widget.trip.destination}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ThemedSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_currentKey != _key) _load();
  }

  void _load() {
    _key = _currentKey;
    _showAll = false;
    _places = ideasApi.themedPlaces(widget.trip.type, widget.trip.destination);
  }

  @override
  Widget build(BuildContext context) {
    final type = widget.trip.type;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return FutureBuilder<List<Place>>(
      future: _places,
      builder: (context, snapshot) {
        final title = SectionTitle('For your ${type.tripNoun}: ${type.exploreHeading}');
        if (snapshot.connectionState != ConnectionState.done) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              ),
            ],
          );
        }
        if (snapshot.hasError) {
          final e = snapshot.error;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              EmptyState(
                icon: type.icon,
                message: e is IdeasApiException ? e.message : "Couldn't load suggestions.",
                actionLabel: 'Try again',
                onAction: () => setState(_load),
              ),
            ],
          );
        }
        final places = snapshot.data!;
        if (places.isEmpty) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              Text(
                'Nothing found for a ${type.tripNoun} here. Try the other chips '
                'below, or change the trip type on the trip page.',
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          );
        }
        final shown = _showAll ? places : places.take(4).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            title,
            for (final (i, p) in shown.indexed)
              PlaceCard(
                key: ValueKey('themed_${p.id}'),
                place: p,
                trip: widget.trip,
                category: type.placeCategory,
                autoLoadPhoto: i < 3,
              ),
            if (places.length > shown.length)
              Center(
                child: TextButton.icon(
                  onPressed: () => setState(() => _showAll = true),
                  icon: const Icon(Icons.expand_more),
                  label: Text('Show ${places.length - shown.length} more'),
                ),
              ),
          ],
        );
      },
    );
  }
}
