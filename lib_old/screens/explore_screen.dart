import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/sample_data.dart';
import '../models/event.dart';
import '../models/trip.dart';
import '../services/events_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/sample_note.dart';
import '../widgets/trip_selector.dart';

/// "8:00 PM"
String _timeLabel(DateTime t) {
  final hour = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final minute = t.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${t.hour < 12 ? 'AM' : 'PM'}';
}

/// 1686 -> "1,686"
String _withCommas(int n) => n
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// Which day of the trip a calendar date falls on, or null if outside it.
int? _dayIndexIn(Trip trip, DateTime when) {
  for (var i = 0; i < trip.dayCount; i++) {
    if (DateUtils.isSameDay(trip.dayDate(i), when)) return i;
  }
  return null;
}

void _say(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  /// Empty means show everything.
  final Set<ExploreCategory> _selected = {};

  bool _show(ExploreCategory c) => _selected.isEmpty || _selected.contains(c);

  // ---- Live events state ----

  /// Identifies the search currently shown. When the selected trip, its
  /// destination or its dates change, this changes and events reload.
  String? _loadedKey;
  EventsQuery? _query;

  List<Event> _events = const [];
  int _page = 0;
  int _totalElements = 0;
  bool _hasMore = false;
  bool _loading = false;
  bool _loadingMore = false;
  String? _error;

  /// Bumped on every new search so late responses from an old search
  /// (e.g. after switching trips) are ignored.
  int _generation = 0;

  /// Called during build. Starts a new search if the trip's search changed.
  void _syncWith(Trip trip) {
    final query = EventsQuery.forTrip(trip);
    final key = query?.cacheKey ?? 'ended:${trip.id}';
    if (key == _loadedKey) return;

    _loadedKey = key;
    _query = query;
    _generation++;
    _events = const [];
    _page = 0;
    _totalElements = 0;
    _hasMore = false;
    _error = null;
    _loadingMore = false;
    _loading = query != null;

    if (query != null) {
      final generation = _generation;
      // Can't call setState during build, so fetch right after this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _generation) {
          _fetch(query, page: 0, generation: generation);
        }
      });
    }
  }

  Future<void> _fetch(
    EventsQuery query, {
    required int page,
    required int generation,
  }) async {
    try {
      final result = await eventsApi.search(query, page: page);
      if (!mounted || generation != _generation) return;
      final fresh = result.events.where((e) => !e.isCanceled).toList();
      setState(() {
        _events = page == 0 ? fresh : [..._events, ...fresh];
        _page = result.page;
        _totalElements = result.totalElements;
        _hasMore = result.hasMore;
        _loading = false;
        _loadingMore = false;
        _error = null;
      });
    } on EventsApiException catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        // A failed first page replaces the list with an error message.
        // A failed "load more" keeps what's already shown.
        if (page == 0) _error = e.message;
      });
      if (page > 0) _say(context, e.message);
    }
  }

  Future<void> _refresh() async {
    final query = _query;
    if (query == null) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    await _fetch(query, page: 0, generation: generation);
  }

  void _loadMore() {
    final query = _query;
    if (query == null || _loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    _fetch(query, page: _page + 1, generation: _generation);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: tripStore,
      builder: (context, _) {
        final trip = tripStore.selectedTrip;
        if (trip == null) {
          return const PageBody(
            children: [
              PageHeading(
                'Explore',
                subtitle: 'Events and things to do at your destination.',
              ),
              NoTripState(
                message:
                    'Add a trip in Plan to see events and things to do there.',
              ),
            ],
          );
        }

        _syncWith(trip);

        // "Things to do" stays on sample data until a places API is connected.
        final things = exploreItemsFor(trip)
            .where((i) => !i.isEvent && _show(i.category))
            .toList();

        return RefreshIndicator(
          onRefresh: _refresh,
          child: PageBody(
            children: [
              PageHeading(
                'Explore',
                subtitle: 'Events and things to do in ${cityNameOf(trip)}.',
              ),
              TripSelector(trip: trip),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in ExploreCategory.values)
                    FilterChip(
                      avatar: Icon(c.icon, size: 18),
                      showCheckmark: false,
                      label: Text(c.label),
                      selected: _selected.contains(c),
                      onSelected: (on) => setState(
                        () => on ? _selected.add(c) : _selected.remove(c),
                      ),
                    ),
                ],
              ),
              if (_show(ExploreCategory.events)) ..._eventsSection(trip),
              if (things.isNotEmpty) ...[
                const SectionTitle('Things to do'),
                const SampleDataNote(),
                const SizedBox(height: 12),
                for (final t in things) _ThingCard(item: t, trip: trip),
              ],
            ],
          ),
        );
      },
    );
  }

  List<Widget> _eventsSection(Trip trip) {
    final header = _EventsHeader(
      title: trip.hasDates ? 'Events during your trip' : 'Upcoming events',
      onRefresh: (_query == null || _loading) ? null : _refresh,
    );

    final query = _query;
    if (query == null) {
      return [
        header,
        const EmptyState(
          icon: Icons.event_busy_outlined,
          message: "This trip's dates have passed, so there are no "
              'upcoming events to show.',
        ),
      ];
    }

    if (_loading) return [header, const _LoadingBox()];

    if (_error != null) {
      return [
        header,
        EmptyState(
          icon: Icons.cloud_off_outlined,
          message: _error!,
          actionLabel: 'Try again',
          onAction: _refresh,
        ),
      ];
    }

    if (_events.isEmpty) {
      return [
        header,
        EmptyState(
          icon: Icons.event_outlined,
          message: 'No events found in ${query.city} for these dates.',
        ),
      ];
    }

    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);

    return [
      header,
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Text(
          'Showing ${_events.length} of ${_withCommas(_totalElements)}',
          style: small,
        ),
      ),
      for (final e in _events) _EventCard(event: e, trip: trip),
      if (_hasMore)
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
                    label: const Text('Load more events'),
                  ),
          ),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text('Event listings from Ticketmaster', style: small),
      ),
    ];
  }
}

/// Section title with a refresh button (handy on Windows, where there's
/// no pull-to-refresh gesture with a mouse).
class _EventsHeader extends StatelessWidget {
  const _EventsHeader({required this.title, required this.onRefresh});

  final String title;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: SectionTitle(title)),
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: IconButton(
            tooltip: 'Refresh events',
            icon: const Icon(Icons.refresh),
            onPressed: onRefresh,
          ),
        ),
      ],
    );
  }
}

class _LoadingBox extends StatelessWidget {
  const _LoadingBox();

  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.symmetric(vertical: 40),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

class _EventCard extends StatelessWidget {
  const _EventCard({required this.event, required this.trip});

  final Event event;
  final Trip trip;

  Future<void> _openTickets(BuildContext context) async {
    final url = event.url;
    if (url == null) return;
    final opened = await launchUrl(
      Uri.parse(url),
      mode: LaunchMode.externalApplication,
    );
    if (!opened && context.mounted) {
      _say(context, "Couldn't open the ticket page.");
    }
  }

  void _addToPlan(BuildContext context) {
    if (!trip.hasDates) {
      _say(context, 'Set dates for this trip first, then add activities to a day.');
      return;
    }
    final date = event.date;
    if (date == null) {
      _say(context, "This event doesn't have a date yet.");
      return;
    }
    final day = _dayIndexIn(trip, date);
    if (day == null) {
      _say(context, 'This event is outside your trip dates.');
      return;
    }
    final time = event.hasTime ? _timeLabel(event.startsAt!) : 'time TBA';
    tripStore.addActivity(trip, day, '${event.name} ($time)');
    _say(context, 'Added to day ${day + 1}.');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    final date = event.date;
    final when = date == null
        ? 'Date TBA'
        : '${dayLabel(date)}, '
            '${event.hasTime ? _timeLabel(event.startsAt!) : 'Time TBA'}';

    final details = [event.genre ?? event.category, event.priceLabel]
        .whereType<String>()
        .join('  ·  ');
    final status = event.statusLabel;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _EventImage(url: event.imageUrl),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    event.name,
                    style: text.titleMedium,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$when  ·  ${event.venue.place}',
                    style:
                        text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  if (details.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      details,
                      style: text.bodyMedium?.copyWith(
                        color: scheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (status != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      status,
                      style: text.labelMedium?.copyWith(color: scheme.error),
                    ),
                  ],
                  Align(
                    alignment: Alignment.centerRight,
                    child: Wrap(
                      spacing: 4,
                      children: [
                        if (event.url != null)
                          TextButton.icon(
                            onPressed: () => _openTickets(context),
                            icon: const Icon(Icons.open_in_new, size: 18),
                            label: Text(
                              event.priceLabel == null ? 'See tickets' : 'Tickets',
                            ),
                          ),
                        TextButton.icon(
                          onPressed: () => _addToPlan(context),
                          icon: const Icon(Icons.add, size: 18),
                          label: const Text('Add to plan'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Event photo, with the category icon as a fallback.
class _EventImage extends StatelessWidget {
  const _EventImage({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      color: scheme.primaryContainer,
      child: Icon(
        ExploreCategory.events.icon,
        color: scheme.onPrimaryContainer,
      ),
    );

    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 64,
        height: 64,
        child: url == null
            ? fallback
            : Image.network(
                url!,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallback,
              ),
      ),
    );
  }
}

/// Sample "things to do" card (unchanged behavior from before).
class _ThingCard extends StatelessWidget {
  const _ThingCard({required this.item, required this.trip});

  final ExploreItem item;
  final Trip trip;

  Future<void> _addToPlan(BuildContext context) async {
    if (!trip.hasDates) {
      _say(context, 'Set dates for this trip first, then add activities to a day.');
      return;
    }

    final day = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Add to which day?'),
        children: [
          for (var i = 0; i < trip.dayCount; i++)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text('Day ${i + 1}: ${dayLabel(trip.dayDate(i))}'),
              ),
            ),
        ],
      ),
    );
    if (day == null) return;

    tripStore.addActivity(trip, day, item.title);
    if (context.mounted) _say(context, 'Added to day ${day + 1}.');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 8, 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: scheme.primaryContainer,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(item.category.icon, color: scheme.onPrimaryContainer),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(item.title, style: text.titleMedium),
                  const SizedBox(height: 2),
                  Text(
                    '${item.duration ?? ''}  ·  ${item.place}',
                    style:
                        text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    item.price,
                    style: text.bodyMedium?.copyWith(
                      color: scheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => _addToPlan(context),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Add to plan'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
