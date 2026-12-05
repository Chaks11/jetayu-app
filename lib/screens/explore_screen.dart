import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/destination_info.dart';
import '../models/activity.dart';
import '../models/event.dart';
import '../models/place.dart';
import '../models/trip.dart';
import '../models/trip_type.dart';
import '../services/events_api.dart';
import '../services/places_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/activity_pick.dart';
import '../widgets/common.dart';
import '../widgets/places_section.dart';
import '../widgets/schedule_activity.dart';
import '../widgets/shop_local_section.dart';
import '../widgets/themed_section.dart';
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

/// The chips across the top of Explore.
enum ExploreView {
  topPicks('Top picks', Icons.auto_awesome_outlined, null),
  events('Events', Icons.confirmation_number_outlined, null),
  attractions('Attractions', Icons.attractions, PlaceCategory.attractions),
  food('Food', Icons.restaurant_outlined, PlaceCategory.food),
  culture('Culture', Icons.museum_outlined, PlaceCategory.culture),
  outdoors('Outdoors', Icons.park_outlined, PlaceCategory.outdoors),
  nightlife('Nightlife', Icons.nightlife_outlined, PlaceCategory.nightlife),
  shopLocal('Shop local', Icons.shopping_bag_outlined, null);

  const ExploreView(this.label, this.icon, this.category);
  final String label;
  final IconData icon;

  /// The places category this chip shows, or null for Top picks, Events
  /// and Shop local.
  final PlaceCategory? category;
}

/// How many events and attractions Top picks shows before "See all".
const int _topPicksEvents = 3;
const int _topPicksPlaces = 6;

class ExploreScreen extends StatefulWidget {
  const ExploreScreen({super.key});

  @override
  State<ExploreScreen> createState() => _ExploreScreenState();
}

class _ExploreScreenState extends State<ExploreScreen> {
  ExploreView _view = ExploreView.topPicks;
  Audience _audience = Audience.all;

  /// Food only. Null means any cuisine.
  String? _cuisine;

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

  void _show(ExploreView view) => setState(() => _view = view);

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
                subtitle: 'Events, attractions and places to eat at your destination.',
              ),
              NoTripState(
                message:
                    'Add a trip in Plan to see events and things to do there.',
              ),
            ],
          );
        }

        _syncWith(trip);
        final city = destinationPartsFor(trip.destination).city;
        final pick = ActivityPick.maybeOf(context);

        return RefreshIndicator(
          onRefresh: _refresh,
          child: PageBody(
            children: [
              if (pick == null) ...[
                PageHeading(
                  'Explore',
                  subtitle: 'Events, attractions, food and local finds in $city.',
                ),
                TripSelector(trip: trip),
              ] else
                _PickBanner(city: city, day: pick.day),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final v in ExploreView.values)
                    ChoiceChip(
                      avatar: Icon(v.icon, size: 18),
                      showCheckmark: false,
                      label: Text(v.label),
                      selected: _view == v,
                      onSelected: (_) => _show(v),
                    ),
                ],
              ),
              if (_view.category != null || _view == ExploreView.topPicks)
                ..._audiencePicker(),
              if (_view == ExploreView.food) ..._cuisinePicker(),
              ..._content(trip),
            ],
          ),
        );
      },
    );
  }

  /// "For: Everyone · Kids · Adults · Seniors"
  List<Widget> _audiencePicker() {
    final category = _view.category ?? PlaceCategory.attractions;
    // Nightlife has no kids' version; its results are for everyone.
    final effective = category.supports(_audience) ? _audience : Audience.all;
    return [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('For', style: Theme.of(context).textTheme.labelLarge),
          for (final a in Audience.values)
            ChoiceChip(
              label: Text(a.label),
              selected: effective == a,
              onSelected: category.supports(a)
                  ? (_) => setState(() => _audience = a)
                  : null,
            ),
        ],
      ),
    ];
  }

  List<Widget> _cuisinePicker() {
    return [
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (value, label) in cuisineChoices)
            ChoiceChip(
              label: Text(label),
              selected: _cuisine == value,
              onSelected: (_) => setState(() => _cuisine = value),
            ),
        ],
      ),
    ];
  }

  List<Widget> _content(Trip trip) {
    return switch (_view) {
      ExploreView.topPicks => [
          // A beach trip shows beaches first, a pilgrimage temples, and so on.
          if (trip.type != TripType.all) ThemedSection(trip: trip),
          ..._eventsSection(trip, limit: _topPicksEvents),
          PlacesSection(
            trip: trip,
            title: 'Top attractions',
            query: PlacesQuery.forTrip(
              trip,
              category: PlaceCategory.attractions,
              audience: _audience,
            ),
            limit: _topPicksPlaces,
            onSeeAll: () => _show(ExploreView.attractions),
          ),
        ],
      ExploreView.events => _eventsSection(trip),
      ExploreView.shopLocal => [ShopLocalSection(trip: trip)],
      // Every other chip is a places category.
      _ => [
          PlacesSection(
            trip: trip,
            title: _view.category!.label,
            query: PlacesQuery.forTrip(
              trip,
              category: _view.category!,
              audience: _audience,
              cuisine: _cuisine,
            ),
          ),
        ],
    };
  }

  /// The events list. With [limit], shows a short preview and "See all".
  List<Widget> _eventsSection(Trip trip, {int? limit}) {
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
          message: 'No events found around ${query.city} for these dates.',
        ),
      ];
    }

    final scheme = Theme.of(context).colorScheme;
    final small = Theme.of(context)
        .textTheme
        .bodySmall
        ?.copyWith(color: scheme.onSurfaceVariant);

    final shown = limit == null ? _events : _events.take(limit).toList();

    return [
      header,
      if (limit == null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            'Showing ${_events.length} of ${_withCommas(_totalElements)}',
            style: small,
          ),
        ),
      for (final e in shown) _EventCard(event: e, trip: trip),
      if (limit != null && _totalElements > shown.length)
        Center(
          child: TextButton.icon(
            onPressed: () => _show(ExploreView.events),
            icon: const Icon(Icons.arrow_forward),
            label: Text('See all ${_withCommas(_totalElements)} events'),
          ),
        )
      else if (limit == null && _hasMore)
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

  /// This event as a new activity. Events with a set time keep it.
  Activity _draft() => Activity(
        id: tripStore.newActivityId(),
        title: event.name,
        kind: ActivityKind.event,
        startMinutes: event.hasTime ? event.hour! * 60 + event.minute! : null,
        durationMinutes: defaultDurationFor(null, ActivityKind.event),
        address: event.venue.name ?? event.venue.address,
        latitude: event.venue.latitude,
        longitude: event.venue.longitude,
        category: event.genre ?? event.category,
        // Ticketmaster's lowest listed price, per person.
        cost: event.priceMin ?? event.priceMax,
        costEstimated: event.priceMin != null || event.priceMax != null,
      );

  Future<void> _addToPlan(BuildContext context) async {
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
    final added = await planActivity(context, trip: trip, day: day, draft: _draft());
    if (added && context.mounted) _say(context, 'Added to day ${day + 1}.');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final pick = ActivityPick.maybeOf(context);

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
                        if (pick == null)
                          TextButton.icon(
                            onPressed: () => _addToPlan(context),
                            icon: const Icon(Icons.add, size: 18),
                            label: const Text('Add to plan'),
                          )
                        else if (date != null &&
                            DateUtils.isSameDay(date, pick.date))
                          FilledButton.icon(
                            onPressed: () => pick.onPicked(_draft()),
                            icon: const Icon(Icons.check, size: 18),
                            label: const Text('Choose'),
                          )
                        else
                          Tooltip(
                            message: 'This event is on a different day of your trip.',
                            child: TextButton.icon(
                              onPressed: null,
                              icon: const Icon(Icons.event_busy, size: 18),
                              label: Text(
                                date == null ? 'Date TBA' : 'On ${shortDate(date)}',
                              ),
                            ),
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

/// Event photo, with the events icon as a fallback.
class _EventImage extends StatelessWidget {
  const _EventImage({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fallback = Container(
      color: scheme.primaryContainer,
      child: Icon(
        ExploreView.events.icon,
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
                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallback,
              ),
      ),
    );
  }
}

/// Shown at the top of Explore when choosing something for one day.
class _PickBanner extends StatelessWidget {
  const _PickBanner({required this.city, required this.day});

  final String city;
  final int day;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.secondaryContainer,
      child: ListTile(
        leading: Icon(Icons.touch_app_outlined, color: scheme.onSecondaryContainer),
        title: Text('Choose something to do on day ${day + 1}'),
        subtitle: Text(
          'Places and events in $city. You\'ll pick the time next, and '
          'jetayu checks travel time to your other plans.',
        ),
      ),
    );
  }
}
