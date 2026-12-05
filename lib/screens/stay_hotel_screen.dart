import 'package:flutter/material.dart';

import '../models/hotel.dart';
import '../models/stay.dart';
import '../models/trip.dart';
import '../services/hotels_api.dart';
import '../services/auth_service.dart';
import '../services/plus_service.dart';
import '../services/stays_api.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/account_button.dart';
import '../widgets/price_check.dart';
import '../widgets/site_comparison.dart';
import 'hotel_rates_screen.dart';
import 'plus_screen.dart';
import 'sign_in_screen.dart';
import 'stay_checkout_screen.dart';
import 'stays_screen.dart';

/// One hotel: photos, details and every room you can book for the trip.
class StayHotelScreen extends StatefulWidget {
  const StayHotelScreen({
    super.key,
    required this.hotel,
    required this.trip,
    required this.query,
    required this.rooms,
  });

  final StayHotel hotel;
  final Trip trip;
  final HotelsQuery query;

  /// Rooms per booking for this group size.
  final int rooms;

  @override
  State<StayHotelScreen> createState() => _StayHotelScreenState();
}

class _StayHotelScreenState extends State<StayHotelScreen> {
  late Future<StayRooms> _rooms;
  bool _comparing = false;
  bool _showFullDescription = false;

  @override
  void initState() {
    super.initState();
    _load();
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

  /// Signing in or joining jetayu+ changes the prices: fetch them again.
  void _onAccountChanged() {
    if (!mounted) return;
    if (authService.uid == _pricedFor && plusService.isMember == _pricedAsMember) return;
    _pricedFor = authService.uid;
    _pricedAsMember = plusService.isMember;
    setState(_load);
  }

  void _load() {
    // Another site's price lets the backend price-match (single-room stays).
    _rooms = staysApi.rooms(widget.query, widget.hotel.id,
        matchTotal: widget.hotel.otherSites?.total);
  }

  void _say(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _reserve(StayOffer offer, bool sandbox) async {
    if (!await ensureSignedIn(context, reason: 'Sign in or create a free account to book this room.')) {
      return;
    }
    if (!mounted) return;
    final current = widget.trip.stay;
    if (current != null && current.isBooked && !current.isCancelled) {
      _say('This trip already has a booking at ${current.name}. Cancel it in '
          'Stays first, so you are not booked twice.');
      return;
    }
    final booked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => StayCheckoutScreen(
          hotel: widget.hotel,
          offer: offer,
          trip: widget.trip,
          query: widget.query,
          rooms: widget.rooms,
        ),
      ),
    );
    if (!mounted) return;
    if (booked == true) {
      Navigator.of(context).pop(); // Back to the Stays list.
    } else {
      // Offers expire; refresh so the next tap uses current ones.
      setState(_load);
    }
  }

  /// Looks the hotel up on Google Hotels and shows other sites' prices next
  /// to jetayu's, so you can see whether to ask for a price match.
  Future<void> _compare(double? jetayuTotal, String currency) async {
    setState(() => _comparing = true);
    try {
      // Matched on the Stays list already: open it directly (no lookup).
      final known = widget.hotel.otherSites;
      final found = known?.propertyToken != null
          ? Hotel(name: known!.name ?? widget.hotel.name, propertyToken: known.propertyToken)
          : await hotelsApi.lookup(widget.query, widget.hotel.name);
      if (!mounted) return;
      if (found == null) {
        _say("Couldn't find ${widget.hotel.name} on other booking sites.");
        return;
      }
      if (found.propertyToken == null) {
        _say('Every site\'s price is in "Compare prices" below.');
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => HotelRatesScreen(
            hotel: found,
            trip: widget.trip,
            query: widget.query,
            jetayuTotal: jetayuTotal,
            jetayuCurrency: currency,
          ),
        ),
      );
    } on HotelsApiException catch (e) {
      if (mounted) _say(e.message);
    } finally {
      if (mounted) setState(() => _comparing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.hotel;
    final q = widget.query;
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final nights = q.checkOut.difference(q.checkIn).inDays.clamp(1, 365);

    return Scaffold(
      appBar: AppBar(title: Text(h.name), actions: const [AccountButton()]),
      body: FutureBuilder<StayRooms>(
        future: _rooms,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 12),
                  Text('Loading rooms…'),
                ],
              ),
            );
          }
          if (snapshot.hasError) {
            final e = snapshot.error;
            return PageBody(
              children: [
                EmptyState(
                  icon: Icons.cloud_off_outlined,
                  message: e is StaysApiException
                      ? e.message
                      : "Couldn't load rooms for this hotel.",
                  actionLabel: 'Try again',
                  onAction: () => setState(_load),
                ),
              ],
            );
          }

          final info = snapshot.data!;
          final images = info.images.isNotEmpty
              ? info.images
              : [if (h.imageUrl != null) h.imageUrl!];
          final cheapest = info.offers.isEmpty ? null : info.offers.first;
          final description = info.description;

          return PageBody(
            children: [
              if (images.isNotEmpty)
                SizedBox(
                  height: 190,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: images.length,
                    separatorBuilder: (context, index) => const SizedBox(width: 8),
                    itemBuilder: (context, i) => ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 4 / 3,
                        child: Image.network(
                          images[i],
                          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                          fit: BoxFit.cover,
                          errorBuilder: (context, error, stackTrace) => Container(
                            color: scheme.primaryContainer,
                            child: Icon(Icons.hotel_outlined,
                                color: scheme.onPrimaryContainer),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 16),
              Text(info.name ?? h.name, style: text.headlineSmall),
              Text(
                [
                  if (starsLabel(info.stars ?? h.stars).isNotEmpty)
                    starsLabel(info.stars ?? h.stars),
                  if (h.rating != null) '${h.rating!.toStringAsFixed(1)}/10',
                  if (info.address ?? h.address case final address?) address,
                ].join('  ·  '),
                style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(
                '${dateRangeLabel(q.checkIn, q.checkOut)} · '
                '$nights ${nights == 1 ? 'night' : 'nights'} · '
                '${q.adults} ${q.adults == 1 ? 'adult' : 'adults'}'
                '${widget.rooms > 1 ? ' · ${widget.rooms} rooms' : ''}',
                style: text.bodyMedium,
              ),
              if (info.checkInTime != null || info.checkOutTime != null)
                Text(
                  [
                    if (info.checkInTime != null) 'Check-in from ${info.checkInTime}',
                    if (info.checkOutTime != null) 'check-out by ${info.checkOutTime}',
                  ].join(', '),
                  style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                ),
              if (description != null && description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  description,
                  maxLines: _showFullDescription ? null : 4,
                  overflow: _showFullDescription ? null : TextOverflow.ellipsis,
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(
                        () => _showFullDescription = !_showFullDescription),
                    child: Text(_showFullDescription ? 'Show less' : 'Read more'),
                  ),
                ),
              ],
              if (info.facilities.isNotEmpty)
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final f in info.facilities.take(12)) StayBadge(f),
                  ],
                ),
              const SizedBox(height: 16),
              PriceCheckCard(
                comparison: PriceComparison.forHotel(h, jetayuTotal: cheapest?.priceTotal),
                onSeeAllSites: _comparing
                    ? null
                    : () => _compare(cheapest?.priceTotal, cheapest?.currency ?? h.currency),
              ),
              const SizedBox(height: 12),
              SiteComparison(
                hotelName: h.name,
                query: q,
                propertyToken: h.otherSites?.propertyToken,
                jetayuTotal: cheapest?.priceTotal,
                currency: cheapest?.currency ?? h.currency,
                plusTotal: cheapest?.plusPrice,
                plusApplied: cheapest?.plusApplied ?? false,
                onJoinPlus: () => openPlus(
                  context,
                  savingOnThisStay: (cheapest?.priceTotal != null && cheapest?.plusPrice != null)
                      ? cheapest!.priceTotal! - cheapest!.plusPrice!
                      : null,
                  currency: cheapest?.currency,
                ),
              ),
              if (info.sandbox) ...[
                const SizedBox(height: 16),
                const TestModeBanner(),
              ],
              const SectionTitle('Rooms'),
              if (info.offers.isEmpty)
                const EmptyState(
                  icon: Icons.bed_outlined,
                  message: 'No rooms left for these dates.',
                )
              else
                for (final (i, o) in info.offers.indexed)
                  _OfferCard(
                    offer: o,
                    cheapest: i == 0,
                    onReserve: () => _reserve(o, info.sandbox),
                  ),
              const SizedBox(height: 8),
              Center(
                child: OutlinedButton.icon(
                  onPressed: _comparing
                      ? null
                      : () => _compare(
                            cheapest?.priceTotal,
                            cheapest?.currency ?? h.currency,
                          ),
                  icon: _comparing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.compare_arrows),
                  label: const Text('Compare with other sites'),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Checks Google Hotels for this hotel (uses one hotel price search).',
                textAlign: TextAlign.center,
                style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({
    required this.offer,
    required this.cheapest,
    required this.onReserve,
  });

  final StayOffer offer;
  final bool cheapest;
  final VoidCallback onReserve;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final o = offer;
    final deadline = o.freeCancellationUntil;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: cheapest
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: scheme.primary, width: 2),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(o.roomName, style: text.titleMedium),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      if (cheapest) const StayBadge('Lowest price'),
                      if (o.priceMatched) const StayBadge('Price matched', good: true),
                      if (o.plusApplied)
                        const StayBadge('jetayu+ price', good: true)
                      else if (o.plusPrice case final plus?)
                        StayBadge('jetayu+ ${moneyLabel(plus, currency: o.currency)}', good: true),
                      if (o.memberSavings != null) const StayBadge('Member price', good: true),
                      if (o.memberOnly)
                        StayBadge(
                          'Sign in for member price',
                          onTap: () => ensureSignedIn(
                            context,
                            reason: 'Create a free account to unlock member hotel prices.',
                          ),
                        ),
                      if (o.refundable)
                        const StayBadge('Free cancellation', good: true)
                      else
                        const StayBadge('Non-refundable'),
                      if (o.boardName != null) StayBadge(o.boardName!),
                      if (o.rooms > 1) StayBadge('${o.rooms} rooms'),
                    ],
                  ),
                  if (o.refundable && deadline != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Cancel free until ${dateTimeLabel(deadline)}',
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                  if (o.payAtHotel != null) ...[
                    const SizedBox(height: 2),
                    Text(
                      '+ ${moneyLabel(o.payAtHotel!, currency: o.currency)} '
                      'taxes/fees paid at the hotel',
                      style: text.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (o.priceTotal != null)
                  Text(
                    moneyLabel(o.priceTotal!, currency: o.currency),
                    style: text.titleLarge?.copyWith(
                      color: cheapest ? scheme.primary : null,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                if (o.pricePerNight != null)
                  Text(
                    '${moneyLabel(o.pricePerNight!, currency: o.currency)}/night',
                    style: text.bodySmall,
                  ),
                if (o.memberSavings != null && o.publicPrice != null)
                  Text(
                    moneyLabel(o.publicPrice!, currency: o.currency),
                    style: text.bodySmall?.copyWith(
                      decoration: TextDecoration.lineThrough,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                const SizedBox(height: 6),
                FilledButton(
                  onPressed: o.priceTotal == null ? null : onReserve,
                  child: const Text('Reserve'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
