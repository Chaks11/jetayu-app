import 'package:flutter/material.dart';

import '../data/destination_info.dart';
import '../models/budget.dart';
import '../models/stay.dart';
import '../models/trip.dart';
import '../services/auth_service.dart';
import '../services/hotels_api.dart';
import '../services/plus_service.dart';
import '../services/stays_api.dart';
import '../state/trip_store.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/price_check.dart';
import '../widgets/trip_selector.dart';
import '../widgets/vacation_rentals_section.dart';
import 'sign_in_screen.dart';
import 'stay_hotel_screen.dart';

void _say(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Asks to confirm, then cancels the trip's jetayu booking.
Future<void> cancelStayBooking(BuildContext context, Trip trip) async {
  final stay = trip.stay;
  final bookingId = stay?.bookingId;
  if (stay == null || bookingId == null) return;

  final deadline = stay.freeCancellationUntil;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Cancel ${stay.name}?'),
      content: Text(
        stay.canCancelFree
            ? 'This booking has free cancellation'
                '${deadline == null ? '' : ' until ${dateTimeLabel(deadline)}'}'
                '. You should get a full refund.'
            : "This booking may not be refundable. If the hotel charges a "
                "cancellation fee, you'll see it after cancelling.",
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Keep booking'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Cancel booking'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  try {
    final result = await staysApi.cancel(bookingId);
    tripStore.setStay(trip, stay.withStatus(result.status ?? 'CANCELLED'));
    if (!context.mounted) return;
    final refund = result.refundAmount;
    _say(
      context,
      refund != null && refund > 0
          ? 'Booking cancelled. Refund: '
              '${moneyLabel(refund, currency: result.currency ?? stay.currency)}.'
          : 'Booking cancelled.',
    );
  } on StaysApiException catch (e) {
    if (context.mounted) _say(context, e.message);
  }
}

/// Hotels at the trip's destination that can be booked inside jetayu,
/// each with its cheapest room for the trip's dates.
class StaysScreen extends StatefulWidget {
  const StaysScreen({super.key});

  @override
  State<StaysScreen> createState() => _StaysScreenState();
}

class _StaysScreenState extends State<StaysScreen> {
  HotelSort _sort = HotelSort.relevance;

  /// false = hotels (book in jetayu), true = vacation rentals (book on site).
  bool _rentals = false;

  String? _loadedKey;

  @override
  void initState() {
    super.initState();
    authService.addListener(_onAccountChanged);
    plusService.addListener(_onAccountChanged);
  }

  @override
  void dispose() {
    authService.removeListener(_onAccountChanged);
    plusService.removeListener(_onAccountChanged);
    super.dispose();
  }

  String? _pricedFor = authService.uid;
  bool _pricedAsMember = plusService.isMember;

  /// Signing in or joining jetayu+ changes the prices: search again.
  void _onAccountChanged() {
    if (!mounted) return;
    if (authService.uid == _pricedFor && plusService.isMember == _pricedAsMember) return;
    _pricedFor = authService.uid;
    _pricedAsMember = plusService.isMember;
    setState(() => _loadedKey = null);
  }

  HotelsQuery? _query;
  StaysPage? _page;
  bool _loading = false;
  String? _error;
  int _generation = 0;

  /// Called during build. Starts a search when the trip, its dates,
  /// travelers or the sort order changed.
  void _syncWith(Trip trip) {
    final query = HotelsQuery.forTrip(trip, sort: _sort);
    final key = query?.cacheKey ?? 'nodates:${trip.id}';
    if (key == _loadedKey) return;

    _loadedKey = key;
    _query = query;
    _generation++;
    _error = null;
    _page = query == null ? null : staysApi.cached(query);
    _loading = query != null && _page == null;

    if (_loading) {
      final generation = _generation;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && generation == _generation) _fetch(query!, generation);
      });
    }
  }

  Future<void> _fetch(HotelsQuery query, int generation, {bool refresh = false}) async {
    try {
      final page = await staysApi.search(query, refresh: refresh);
      if (!mounted || generation != _generation) return;
      setState(() {
        _page = page;
        _loading = false;
      });
    } on StaysApiException catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  void _refresh() {
    final query = _query;
    if (query == null) return;
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    _fetch(query, generation, refresh: true);
  }

  void _setSort(HotelSort sort) {
    if (sort == _sort) return;
    setState(() => _sort = sort); // _syncWith picks up the new search.
  }

  Future<void> _open(Trip trip, HotelsQuery query, StayHotel hotel, StaysPage page) {
    return Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StayHotelScreen(
          hotel: hotel,
          trip: trip,
          query: query,
          rooms: page.rooms,
        ),
      ),
    );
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
              PageHeading('Stays', subtitle: 'Find and book hotels for your trip.'),
              NoTripState(message: 'Add a trip in Plan to find hotels for it.'),
            ],
          );
        }

        _syncWith(trip);
        final city = destinationPartsFor(trip.destination).city;
        final query = _query;

        return PageBody(
          children: [
            PageHeading(
              'Stays',
              subtitle: 'Hotels in $city you can book right here in jetayu.',
            ),
            TripSelector(trip: trip),
            if (trip.stay != null) ...[
              const SizedBox(height: 12),
              _CurrentStay(trip: trip),
            ],
            if (query == null) ...[
              const SizedBox(height: 16),
              const EmptyState(
                icon: Icons.date_range_outlined,
                message: 'Set dates for this trip in Plan to see hotel prices. '
                    'Prices depend on the nights you stay.',
              ),
            ] else ...[
              const SizedBox(height: 12),
              Text(
                [
                  '${trip.nightCount} ${trip.nightCount == 1 ? 'night' : 'nights'}',
                  '${query.adults} ${query.adults == 1 ? 'adult' : 'adults'}',
                  if ((_page?.rooms ?? 1) > 1) '${_page!.rooms} rooms',
                ].join(' · '),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.hotel_outlined),
                    label: Text('Hotels'),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.cottage_outlined),
                    label: Text('Vacation rentals'),
                  ),
                ],
                selected: {_rentals},
                onSelectionChanged: (s) => setState(() => _rentals = s.first),
              ),
              if (_rentals)
                VacationRentalsSection(trip: trip, query: query)
              else ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final s in HotelSort.values)
                      ChoiceChip(
                        label: Text(s.label),
                        selected: _sort == s,
                        onSelected: (_) => _setSort(s),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                const MemberPriceNudge(),
                const MembershipChips(),
                ..._results(trip, query),
              ],
            ],
          ],
        );
      },
    );
  }

  List<Widget> _results(Trip trip, HotelsQuery query) {
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        const Expanded(child: SectionTitle('Hotels')),
        Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: IconButton(
            tooltip: 'Refresh prices',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _refresh,
          ),
        ),
      ],
    );

    if (_loading) {
      return [
        header,
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 40),
          child: Center(
            child: Column(
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 12),
                Text('Checking room availability…'),
              ],
            ),
          ),
        ),
      ];
    }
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
    final page = _page;
    if (page == null || page.hotels.isEmpty) {
      return [
        header,
        EmptyState(
          icon: Icons.hotel_outlined,
          message: 'No rooms available in ${query.city} for these dates.',
        ),
      ];
    }

    // Everything except the hotel, to show how each hotel fits the budget.
    final planned = budgetFor(trip);
    final withoutStay = planned.total - planned.stay;

    return [
      if (page.sandbox) ...[
        const SizedBox(height: 12),
        const TestModeBanner(),
      ],
      header,
      for (final h in page.hotels)
        _StayCard(
          key: ValueKey(h.id),
          hotel: h,
          budgetLeft: trip.budget == null || h.priceTotal == null
              ? null
              : trip.budget! - withoutStay - h.priceTotal!,
          onTap: () => _open(trip, query, h, page),
        ),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          'Prices are for the whole stay and include taxes and fees unless '
          'a room says some are paid at the hotel.'
          '${page.compared ? ' Other sites\' prices are from Google Hotels.' : page.rooms == 1 ? ' Comparison with other sites is not available right now.' : ''}',
          style: Theme.of(context)
              .textTheme
              .bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      ),
    ];
  }
}

/// Shown while the backend uses a LiteAPI sandbox key.
class TestModeBanner extends StatelessWidget {
  const TestModeBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: scheme.tertiaryContainer,
      child: ListTile(
        leading: Icon(Icons.science_outlined, color: scheme.onTertiaryContainer),
        title: Text(
          'Test mode',
          style: TextStyle(color: scheme.onTertiaryContainer),
        ),
        subtitle: Text(
          'Bookings are simulated: no card is charged and no real '
          'reservation is made.',
          style: TextStyle(color: scheme.onTertiaryContainer),
        ),
      ),
    );
  }
}

class _CurrentStay extends StatelessWidget {
  const _CurrentStay({required this.trip});
  final Trip trip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final stay = trip.stay!;
    final deadline = stay.freeCancellationUntil;

    final lines = [
      if (stay.isBooked)
        stay.isCancelled
            ? 'Cancelled'
            : 'Booked${stay.testBooking ? ' (test)' : ''}'
                '${stay.confirmationCode == null ? '' : ' · Confirmation ${stay.confirmationCode}'}',
      if (stay.roomName != null) stay.roomName!,
      [
        if (stay.priceTotal != null)
          '${moneyLabel(stay.priceTotal!, currency: stay.currency)} total'
        else if (stay.pricePerNight != null)
          '${moneyLabel(stay.pricePerNight!, currency: stay.currency)}/night',
        if (stay.source != null) 'via ${stay.source}',
      ].join(' · '),
      if (stay.isBooked && !stay.isCancelled)
        stay.canCancelFree
            ? 'Free cancellation${deadline == null ? '' : ' until ${dateTimeLabel(deadline)}'}'
            : 'Non-refundable',
      if (stay.bookingId != null) 'Booking ID ${stay.bookingId}',
    ].where((l) => l.isNotEmpty).toList();

    return Card(
      margin: EdgeInsets.zero,
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                stay.isBooked && !stay.isCancelled
                    ? Icons.verified_outlined
                    : Icons.hotel,
                color: scheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Your stay: ${stay.name}', style: text.titleMedium),
                  for (final l in lines)
                    Text(l,
                        style: text.bodyMedium
                            ?.copyWith(color: scheme.onSecondaryContainer)),
                  if (stay.isBooked && !stay.isCancelled)
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () => cancelStayBooking(context, trip),
                        child: const Text('Cancel booking'),
                      ),
                    ),
                ],
              ),
            ),
            if (!stay.isBooked || stay.isCancelled)
              IconButton(
                tooltip: 'Remove stay',
                icon: const Icon(Icons.close),
                onPressed: () => tripStore.setStay(trip, null),
              ),
          ],
        ),
      ),
    );
  }
}

/// "★★★★" for 4 stars; half stars are rounded down.
String starsLabel(double? stars) =>
    stars == null || stars < 1 ? '' : '★' * stars.floor();

class _StayCard extends StatelessWidget {
  const _StayCard({
    super.key,
    required this.hotel,
    required this.onTap,
    this.budgetLeft,
  });

  final StayHotel hotel;
  final VoidCallback onTap;

  /// Money left in the trip budget if this hotel is chosen (negative when
  /// it would go over). Null without a budget.
  final double? budgetLeft;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final h = hotel;

    final details = [
      if (starsLabel(h.stars).isNotEmpty) starsLabel(h.stars),
      if (h.rating != null)
        '${h.rating!.toStringAsFixed(1)}/10'
            '${h.reviewCount == null ? '' : ' (${h.reviewCount} reviews)'}',
    ].join('  ·  ');

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 104,
                  height: 104,
                  child: h.imageUrl == null
                      ? _placeholder(scheme)
                      : Image.network(
                          h.imageUrl!,
                          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) =>
                              _placeholder(scheme),
                        ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      h.name,
                      style: text.titleMedium,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (details.isNotEmpty)
                      Text(details,
                          style: text.bodyMedium
                              ?.copyWith(color: scheme.onSurfaceVariant)),
                    if (h.address != null)
                      Text(
                        h.address!,
                        style: text.bodySmall
                            ?.copyWith(color: scheme.onSurfaceVariant),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    const SizedBox(height: 6),
                    if (h.pricePerNight != null)
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: moneyLabel(h.pricePerNight!, currency: h.currency),
                              style: text.titleLarge?.copyWith(
                                color: scheme.primary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const TextSpan(text: ' /night'),
                            if (h.priceTotal != null)
                              TextSpan(
                                text:
                                    '  ·  ${moneyLabel(h.priceTotal!, currency: h.currency)} total',
                                style: text.bodyMedium
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                          ],
                        ),
                      ),
                    PriceCheckLines(comparison: PriceComparison.forHotel(h)),
                    if (budgetLeft case final left?)
                      Text(
                        left >= 0
                            ? 'Fits your budget with ${moneyLabel(left)} to spare'
                            : '${moneyLabel(-left)} over your trip budget',
                        style: text.bodySmall?.copyWith(
                          color: left >= 0 ? Colors.green.shade800 : scheme.error,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        if (h.plusApplied)
                          const StayBadge('jetayu+ price', good: true)
                        else if (h.plusPrice case final plus?)
                          StayBadge('jetayu+ ${moneyLabel(plus, currency: h.currency)}', good: true),
                        if (h.memberSavings case final save?)
                          StayBadge('Member price · save ${moneyLabel(save, currency: h.currency)}',
                              good: true),
                        if (h.memberOnly)
                          StayBadge(
                            'Sign in for member price',
                            onTap: () => ensureSignedIn(
                              context,
                              reason: 'Create a free account to unlock member hotel prices.',
                            ),
                          ),
                        if (h.refundable)
                          const StayBadge('Free cancellation', good: true),
                        if (h.boardName != null &&
                            h.boardName!.toLowerCase() != 'room only')
                          StayBadge(h.boardName!),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _placeholder(ColorScheme scheme) => Container(
        color: scheme.primaryContainer,
        child: Icon(Icons.hotel_outlined, color: scheme.onPrimaryContainer),
      );
}

/// A small rounded label, e.g. "Free cancellation".
class StayBadge extends StatelessWidget {
  const StayBadge(this.label, {super.key, this.good = false, this.onTap});

  final String label;

  /// Makes the badge a button (e.g. "Sign in for member price").
  final VoidCallback? onTap;

  /// Green for good news (free cancellation).
  final bool good;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background = good ? Colors.green.shade50 : scheme.surfaceContainerHighest;
    final foreground = good ? Colors.green.shade800 : scheme.onSurfaceVariant;
    final badge = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: onTap == null ? background : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: onTap == null ? foreground : scheme.onSecondaryContainer,
              fontWeight: FontWeight.w600,
              decoration: onTap == null ? null : TextDecoration.underline,
            ),
      ),
    );
    if (onTap == null) return badge;
    return InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: badge,
    );
  }
}

/// For signed-out users: member prices are below the public rate and need
/// a (free) account. Shown above hotel results.
class MemberPriceNudge extends StatelessWidget {
  const MemberPriceNudge({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: authService,
      builder: (context, _) {
        if (!authService.enabled || authService.signedIn) return const SizedBox.shrink();
        final scheme = Theme.of(context).colorScheme;
        return Card(
          margin: const EdgeInsets.only(bottom: 12),
          color: scheme.secondaryContainer,
          child: ListTile(
            leading: Icon(Icons.sell_outlined, color: scheme.onSecondaryContainer),
            title: Text(
              'Member prices',
              style: TextStyle(color: scheme.onSecondaryContainer, fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Sign in free to see lower member rates on many hotels.',
              style: TextStyle(color: scheme.onSecondaryContainer),
            ),
            trailing: TextButton(
              onPressed: () => ensureSignedIn(
                context,
                reason: 'Create a free account to unlock member hotel prices.',
              ),
              child: const Text('Sign in'),
            ),
          ),
        );
      },
    );
  }
}
